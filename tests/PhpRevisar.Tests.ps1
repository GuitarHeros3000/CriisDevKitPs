#Requires -Version 5.1
<#
    Pruebas de lib\Php.ps1: revisar un proyecto (88-91). El lint, las pruebas y su
    cobertura, el analisis estatico y el estilo, y Xdebug apagado en todo eso.

    Las demas de PHP, en los otros tests\Php*.Tests.ps1 (partidas por temas: con
    Run-Tests -Paralelo cada una va en su proceso); lo que comparten, en
    tests\Php.Comun.ps1.
#>

$RaizTmp = Join-Path ([IO.Path]::GetTempPath()) ("php-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $RaizTmp -Force | Out-Null
. (Join-Path $PSScriptRoot "Php.Comun.ps1")

Describe "PHP: Xdebug apagado en las pruebas, el lint, el analisis y el estilo (88-91)" {

    $antes = $env:XDEBUG_MODE
    AfterEach { $env:XDEBUG_MODE = $antes }

    # Un PHP con su php.ini: con el bloque de la 85, sin el, o con Xdebug comentado.
    function PhpConIni {
        param([string]$Nombre, [string]$Ini)
        $d = Join-Path $RaizTmp "xdebug-$Nombre"
        New-Item -ItemType Directory -Path $d -Force | Out-Null
        if ($null -ne $Ini) { [IO.File]::WriteAllText((Join-Path $d 'php.ini'), $Ini) }
        return $d
    }
    $con = PhpConIni 'con' (Add-PhpXdebugConfig -Texto "extension=mbstring`r`n" -DllPath 'C:\kit\Php\php-8.4\ext\php_xdebug.dll')
    $sin = PhpConIni 'sin' "extension=mbstring`r`n"
    $comentado = PhpConIni 'comentado' ";zend_extension=php_xdebug.dll`r`n"
    $sinIni = PhpConIni 'sin-ini' $null
    function Apaga { param($P) $s = @(Disable-PhpXdebug -PhpPath $P 6>&1); "$(@($s | Where-Object { $_ -is [string] })[0])|$(@($s | Where-Object { $_ -isnot [string] }) -join ' ')" }

    It "sin XDEBUG_MODE: lo pone a off, y lo dice solo si ese PHP carga Xdebug" {
        $env:XDEBUG_MODE = $null
        Apaga $con | Should Match '^off\|Xdebug apagado mientras dura.*set XDEBUG_MODE=debug'
        $env:XDEBUG_MODE | Should Be 'off'
        foreach ($p in $sin, $comentado, $sinIni) {
            $env:XDEBUG_MODE = $null
            Apaga $p | Should Be 'off|'
            $env:XDEBUG_MODE | Should Be 'off'
        }
    }
    It "con un XDEBUG_MODE tuyo (para depurar las pruebas) no lo toca, y avisa de que va mas lento" {
        $env:XDEBUG_MODE = 'debug'
        Apaga $con | Should Be "debug|Xdebug en modo 'debug' (tu XDEBUG_MODE): va mas lento que apagado."
        $env:XDEBUG_MODE | Should Be 'debug'
        Apaga $sin | Should Be 'debug|'
        $env:XDEBUG_MODE = 'off'
        Apaga $con | Should Be 'off|'
    }

    Context "lo heredan los php que se lanzan" {
        # Un php.exe que solo cuenta su XDEBUG_MODE (como un error de sintaxis,
        # para que el lint lo devuelva).
        $exe = Join-Path (PhpConIni 'exe' $null) 'php.exe'
        Add-Type -OutputAssembly $exe -OutputType ConsoleApplication -TypeDefinition @'
public static class PhpModoXdebug {
    public static int Main(string[] a) {
        System.Console.WriteLine("PHP Parse error: modo=" + System.Environment.GetEnvironmentVariable("XDEBUG_MODE"));
        return 255;
    }
}
'@
        It "los del lint, tambien en paralelo, y los de Invoke-PhpHerramienta (90 y 91)" {
            $env:XDEBUG_MODE = $null
            Disable-PhpXdebug -PhpPath $sin | Out-Null
            $r = @(Invoke-PhpLint -Php $exe -Archivos @('a.php', 'b.php', 'c.php') -Hilos 2)
            ($r | ForEach-Object { $_.Error }) -join '|' | Should Be 'Parse error: modo=off|Parse error: modo=off|Parse error: modo=off'
            (Invoke-PhpHerramienta -Php $exe -Argumentos @('x') -Carpeta $RaizTmp).Salida.Trim() | Should Be 'PHP Parse error: modo=off'
        }
    }

    It "88, 89, 90 y 91 lo apagan nada mas elegir el PHP, antes de lanzar nada" {
        foreach ($c in @(
            @{ S = 'Start-PhpTest.ps1';    Lanza = 'Invoke-NativeCommand -FilePath $phpExe' },
            @{ S = 'Start-PhpLint.ps1';    Lanza = 'Invoke-PhpLint -Php' },
            @{ S = 'Start-PhpAnalyze.ps1'; Lanza = 'Invoke-PhpHerramienta -Php' },
            @{ S = 'Start-PhpStyle.ps1';   Lanza = 'Resolve-PhpPharDelProyecto' })) {
            $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre $c.S) -Raw
            $i = $t.IndexOf('Disable-PhpXdebug -PhpPath')
            "$($c.S) $($i -gt $t.IndexOf('Select-KitPhp') -and $i -lt $t.IndexOf($c.Lanza))" | Should Be "$($c.S) True"
        }
    }
    $env:XDEBUG_MODE = $antes
}

Describe "PHP: que .php quedan fuera del lint" {

    It "excluye lo de vendor y node_modules, por segmento de ruta" {
        Test-PhpLintExcluida -Relativa 'vendor\monolog\src\Logger.php'  | Should Be $true
        Test-PhpLintExcluida -Relativa 'node_modules\x\y.php'          | Should Be $true
        Test-PhpLintExcluida -Relativa 'app\vendor\x.php'              | Should Be $true   # a cualquier nivel
        Test-PhpLintExcluida -Relativa 'src/Controllers/Home.php'      | Should Be $false  # barras / tambien
        Test-PhpLintExcluida -Relativa 'vendor-propio\x.php'           | Should Be $false  # no es el segmento 'vendor'
    }
}

Describe "PHP: leer el error de php -l" {

    It "saca el mensaje de Parse error, y nulo si la sintaxis es correcta" {
        $err = Get-PhpLintError -Salida "PHP Parse error:  syntax error, unexpected '}' in C:\x\foo.php on line 10`r`nErrors parsing C:\x\foo.php"
        $err | Should Match 'Parse error:'
        $err | Should Match "unexpected '}'"
        Get-PhpLintError -Salida 'No syntax errors detected in C:\x\foo.php' | Should BeNullOrEmpty
    }

    It "tambien los Fatal error de compilacion, que php -l caza igual" {
        Get-PhpLintError -Salida "PHP Fatal error:  Cannot redeclare f() (previously declared in C:\x\a.php:2) in C:\x\a.php on line 3`r`nErrors parsing C:\x\a.php" |
            Should Match '^Fatal error:  Cannot redeclare f\(\)'
    }
}

Describe "PHP: el lint, en serie o en paralelo" {

    # Un php de mentira (un .bat) que hace de "php -l": si el archivo dice ROTO,
    # un Parse error con codigo 255, como php; si no, "No syntax errors". El lento
    # ademas espera ~1 s sin gastar CPU (ping), para ver si van a la vez sin que
    # cuenten los nucleos de la maquina: la leccion de las pruebas en paralelo del
    # CI de 2 nucleos.
    $dir = Join-Path $RaizTmp 'lint'
    New-Item -ItemType Directory -Path (Join-Path $dir 'con espacio') -Force | Out-Null
    # RARO: falla sin decir que (solo "Errors parsing"), para el texto generico.
    $cuerpo = "findstr /c:`"ROTO`" `"%~2`" >nul`r`nif %errorlevel%==0 (`r`n  echo PHP Parse error:  syntax error, unexpected end of file in %~2 on line 3`r`n  exit /b 255`r`n)`r`n" +
              "findstr /c:`"RARO`" `"%~2`" >nul`r`nif %errorlevel%==0 (`r`n  echo Errors parsing %~2`r`n  exit /b 255`r`n)`r`n" +
              "echo No syntax errors detected in %~2`r`nexit /b 0`r`n"
    $php = Join-Path $dir 'php.bat'
    [IO.File]::WriteAllText($php, "@echo off`r`n$cuerpo")
    $phpLento = Join-Path $dir 'php-lento.bat'
    [IO.File]::WriteAllText($phpLento, "@echo off`r`nping -n 2 127.0.0.1 >nul`r`n$cuerpo")

    $archivos = @()
    foreach ($n in 'a', 'b', 'c', 'd', 'e', 'f', 'g') {
        $f = if ($n -eq 'e') { Join-Path $dir 'con espacio\e e.php' } else { Join-Path $dir "$n.php" }
        [IO.File]::WriteAllText($f, $(if ($n -in 'b', 'f') { '<?php ROTO' } else { '<?php echo 1;' }))
        $archivos += $f
    }
    function Resumen { param($R) (@($R) | ForEach-Object { '{0}={1}' -f (Split-Path -Leaf $_.Archivo), $(if ($_.Ok) { 'ok' } else { 'MAL' }) }) -join ',' }

    It "en serie: cada archivo en su orden, los rotos con el Parse error de php" {
        $r = @(Invoke-PhpLint -Php $php -Archivos $archivos)
        Resumen $r | Should Be 'a.php=ok,b.php=MAL,c.php=ok,d.php=ok,e e.php=ok,f.php=MAL,g.php=ok'
        $r[1].Error | Should Match '^Parse error: .*unexpected end of file'
        $r[0].Error | Should BeNullOrEmpty
    }

    It "en paralelo: exactamente lo mismo, en el mismo orden" {
        $serie = @(Invoke-PhpLint -Php $php -Archivos $archivos -Hilos 1)
        $par = @(Invoke-PhpLint -Php $php -Archivos $archivos -Hilos 3)
        Resumen $par | Should Be (Resumen $serie)
        (@($par | ForEach-Object { "$($_.Archivo)|$($_.Error)" }) -join "`n") | Should Be (@($serie | ForEach-Object { "$($_.Archivo)|$($_.Error)" }) -join "`n")
    }

    It "en paralelo van a la vez de verdad (4 de ~1 s: en serie serian 4 s)" {
        $cuatro = @($archivos[0], $archivos[1], $archivos[2], $archivos[3])
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $r = @(Invoke-PhpLint -Php $phpLento -Archivos $cuatro -Hilos 4)
        $sw.Stop()
        Resumen $r | Should Be 'a.php=ok,b.php=MAL,c.php=ok,d.php=ok'
        $sw.Elapsed.TotalSeconds | Should BeLessThan 3
    }

    It "si php no arranca, ningun archivo sale como correcto (en serie ni en paralelo)" {
        $nada = Join-Path $dir 'no-existe\php.exe'
        foreach ($h in 1, 3) {
            $r = @(Invoke-PhpLint -Php $nada -Archivos $archivos -Hilos $h)
            $r.Count | Should Be $archivos.Count
            @($r | Where-Object { $_.Ok }).Count | Should Be 0
            $r[0].Error | Should Match '^no se pudo revisar'
        }
    }

    It "un fallo que php no explica sale como error de sintaxis, no como correcto" {
        $raro = Join-Path $dir 'raro.php'
        [IO.File]::WriteAllText($raro, '<?php RARO')
        $r = @(Invoke-PhpLint -Php $php -Archivos @($raro))
        $r[0].Ok | Should Be $false
        $r[0].Error | Should Be 'error de sintaxis'
    }

    It "sin archivos no hace nada" {
        @(Invoke-PhpLint -Php $php -Archivos @() -Hilos 4).Count | Should Be 0
    }

    It "un archivo sin resultado (un hilo que se cayo) sale como fallo, y el orden es el de la lista" {
        $crudos = @(
            [PSCustomObject]@{ I = 2; Codigo = 0; Salida = ''; Arranco = $true }
            [PSCustomObject]@{ I = 0; Codigo = 0; Salida = ''; Arranco = $true }
        )
        $r = @(ConvertTo-PhpLintResultado -Archivos @('x.php', 'y.php', 'z.php') -Crudos $crudos)
        (@($r | ForEach-Object { "$($_.Archivo)=$($_.Ok)" }) -join ',') | Should Be 'x.php=True,y.php=False,z.php=True'
        $r[1].Error | Should Match '^no se pudo revisar'
    }

    It "los hilos: uno por nucleo, como mucho 8 y al menos 1" {
        Get-PhpLintHilos -Nucleos 4 | Should Be 4
        Get-PhpLintHilos -Nucleos 32 | Should Be 8
        Get-PhpLintHilos -Nucleos 0 | Should Be 1
    }

    It "Start-PhpLint va en serie salvo con -Paralelo, y usa esto" {
        $txt = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpLint.ps1') -Raw
        $txt | Should Match '\[switch\]\$Paralelo'
        $txt | Should Match '\$hilos = if \(\$Paralelo\) \{ Get-PhpLintHilos \} else \{ 1 \}'
        $txt | Should Match 'Invoke-PhpLint -Php \$phpExe -Archivos [^\r\n]*-Hilos \$hilos'
    }
}

Describe "PHP: detectar el runner de pruebas del proyecto" {

    It "prefiere Pest si esta, aunque tambien haya PHPUnit" {
        $proy = Join-Path $RaizTmp 'run-pest'
        New-Item -ItemType Directory -Path (Join-Path $proy 'vendor\bin') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $proy 'vendor\bin\pest'), 'x')
        [IO.File]::WriteAllText((Join-Path $proy 'vendor\bin\phpunit'), 'x')
        $r = Get-PhpTestRunner -Proyecto $proy
        $r.Runner | Should Be 'pest'
        $r.Script | Should Be 'vendor\bin\pest'
    }

    It "usa PHPUnit si no hay Pest" {
        $proy = Join-Path $RaizTmp 'run-phpunit'
        New-Item -ItemType Directory -Path (Join-Path $proy 'vendor\bin') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $proy 'vendor\bin\phpunit'), 'x')
        (Get-PhpTestRunner -Proyecto $proy).Runner | Should Be 'phpunit'
    }

    It "sin runner (falta composer install) devuelve nulo" {
        $proy = Join-Path $RaizTmp 'run-nada'
        New-Item -ItemType Directory -Path $proy -Force | Out-Null
        Get-PhpTestRunner -Proyecto $proy | Should BeNullOrEmpty
    }
}

Describe "PHP: resumir la salida de PHPUnit / Pest" {

    It "PHPUnit todo bien: OK (N tests)" {
        $s = Get-PhpTestSummary -Salida "....`r`nOK (5 tests, 9 assertions)`r`n"
        $s.Parseado | Should Be $true
        $s.Total  | Should Be 5
        $s.Pasan  | Should Be 5
        $s.Fallos | Should Be 0
    }

    It "PHPUnit 9 con fallos: Tests, Assertions, Failures, Errors" {
        $s = Get-PhpTestSummary -Salida "FAILURES!`r`nTests: 5, Assertions: 9, Failures: 2, Errors: 1."
        $s.Total  | Should Be 5
        $s.Fallos | Should Be 3     # 2 failures + 1 error
        $s.Pasan  | Should Be 2
    }

    It "Pest / PHPUnit 10: '2 failed, 3 passed, 1 skipped'" {
        $s = Get-PhpTestSummary -Salida "Tests:    2 failed, 3 passed, 1 skipped (12 assertions)"
        $s.Total  | Should Be 6     # 2 + 3 + 1
        $s.Pasan  | Should Be 3
        $s.Fallos | Should Be 2     # skipped no cuenta como fallo
    }

    It "si no reconoce la salida, Parseado es falso" {
        (Get-PhpTestSummary -Salida 'cualquier cosa sin recuento').Parseado | Should Be $false
    }
}

Describe "PHP: analisis estatico (PHPStan / Psalm, opcion 90)" {

    # Una release de la API de GitHub, con lo que se mira de ella.
    function Rel {
        param([string]$Tag, [string]$Digest, [switch]$Previa, [switch]$Borrador, [string]$Asset = 'phpstan.phar')
        [PSCustomObject]@{
            tag_name = $Tag; draft = [bool]$Borrador; prerelease = [bool]$Previa
            assets = @([PSCustomObject]@{ name = $Asset; browser_download_url = "https://github.com/phpstan/phpstan/releases/download/$Tag/$Asset"; digest = $Digest })
        }
    }
    $sha1 = 'A' * 64; $sha2 = 'b' * 64
    $releases = @(
        (Rel '2.5.0' "sha256:$sha2" -Borrador)
        (Rel '2.4.1-RC1' "sha256:$sha2" -Previa)
        (Rel '2.4.0' "sha256:$sha1")
        (Rel '2.3.9' $null)
        (Rel '2.3.8' 'sha256:corto')
        (Rel '1.12.34' "sha256:$sha2")
        (Rel '1.12.27' $null)
        (Rel '1.12.20' "sha256:$sha2" -Asset 'phpstan.phar.asc')
    )

    Context "que version de PHPStan" {
        It "la mas nueva estable con su SHA-256 publicado (ni borradores, ni previas, ni sin digest)" {
            $r = Select-PhpPharRelease -Releases $releases
            "$($r.Version)|$($r.Sha256)|$($r.Url)" | Should Be "2.4.0|$('a' * 64)|https://github.com/phpstan/phpstan/releases/download/2.4.0/phpstan.phar"
        }
        It "la que pide el composer.json, si la hay" {
            (Select-PhpPharRelease -Releases $releases -Restriccion '^1.12').Version | Should Be '1.12.34'
            (Select-PhpPharRelease -Releases $releases -Restriccion '~2.3.0') | Should BeNullOrEmpty
            (Select-PhpPharRelease -Releases $releases -Restriccion '1.12.27') | Should BeNullOrEmpty
            (Select-PhpPharRelease -Releases $releases -Restriccion '^3.0') | Should BeNullOrEmpty
        }
        It "una version suelta es esa exacta; lo que no se entiende no vale (no se baja otra rama)" {
            (Select-PhpPharRelease -Releases $releases -Restriccion '1.12.34').Version | Should Be '1.12.34'
            (Select-PhpPharRelease -Releases $releases -Restriccion '1.12.x-dev') | Should BeNullOrEmpty
            (Select-PhpPharRelease -Releases $releases -Restriccion 'dev-main') | Should BeNullOrEmpty
            (Select-PhpPharRelease -Releases $releases -Restriccion '^1.12 || ^2.0').Version | Should Be '2.4.0'
        }
        It "el modo estricto es solo para elegir: el de avisar sigue sin avisar en falso" {
            $casos = @(@('2.4.0', '1.12.27'), @('2.4.0', 'dev-main'), @('1.12.27', '1.12.27'), @('2.4.0', '^2.0 || dev-main'), @('8.2.27', 'v8.2.27'))
            ($casos | ForEach-Object { "$(Test-PhpVersionSatisface -Version $_[0] -Restriccion $_[1] -Estricto)/$(Test-PhpVersionSatisface -Version $_[0] -Restriccion $_[1])" }) -join ' ' |
                Should Be 'False/True False/True True/True True/True True/True'
        }
        It "por version, no por texto (2.10 va despues de 2.9)" {
            (Select-PhpPharRelease -Releases @((Rel '2.9.0' "sha256:$sha1"), (Rel '2.10.0' "sha256:$sha1"))).Version | Should Be '2.10.0'
        }
        It "la restriccion sale de require-dev o de require" {
            Get-ComposerPaqueteRestriccion -Json '{"require-dev":{"phpstan/phpstan":"^1.10"}}' -Paquete 'phpstan/phpstan' | Should Be '^1.10'
            Get-ComposerPaqueteRestriccion -Json '{"require":{"phpstan/phpstan":"2.*"}}' -Paquete 'phpstan/phpstan' | Should Be '2.*'
            Get-ComposerPaqueteRestriccion -Json '{"require":{"php":">=8.1"}}' -Paquete 'phpstan/phpstan' | Should BeNullOrEmpty
            Get-ComposerPaqueteRestriccion -Json '{ roto' -Paquete 'phpstan/phpstan' | Should BeNullOrEmpty
        }
    }

    Context "uno ya bajado, sin ir a la red" {
        $dir = Join-Path $RaizTmp 'herramientas-locales'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        foreach ($n in 'phpstan-2.4.0.phar', 'phpstan-1.12.34.phar', 'phpstan-2.10.0.phar', 'phpstan-x.phar', 'otro.txt') { [IO.File]::WriteAllText((Join-Path $dir $n), 'x') }
        $loc = @(Get-PhpPharLocales -Dir $dir)
        $ahora = [datetime]'2026-12-09 12:00'

        It "los que hay, el mas nuevo primero (por version)" {
            ($loc | ForEach-Object { $_.Version }) -join ' ' | Should Be '2.10.0 2.4.0 1.12.34'
        }
        It "con lo que pide el proyecto: el que lo cumpla, aunque haga mucho que no se pregunta" {
            (Select-PhpPharLocal -Locales $loc -Restriccion '^1.12' -Ahora $ahora).Version | Should Be '1.12.34'
            Select-PhpPharLocal -Locales $loc -Restriccion '^3.0' -Ahora $ahora | Should BeNullOrEmpty
        }
        It "sin restriccion: el mas nuevo si se pregunto hace menos de una semana" {
            (Select-PhpPharLocal -Locales $loc -Comprobado $ahora.AddDays(-3) -Ahora $ahora).Version | Should Be '2.10.0'
            Select-PhpPharLocal -Locales $loc -Comprobado $ahora.AddDays(-8) -Ahora $ahora | Should BeNullOrEmpty
            Select-PhpPharLocal -Locales $loc -Ahora $ahora | Should BeNullOrEmpty
            # Un reloj que fue para atras tampoco vale.
            Select-PhpPharLocal -Locales $loc -Comprobado $ahora.AddDays(1) -Ahora $ahora | Should BeNullOrEmpty
            Select-PhpPharLocal -Locales @() -Comprobado $ahora -Ahora $ahora | Should BeNullOrEmpty
        }
    }

    Context "bajarlo de GitHub" {
        # Como el Invoke-RestMethod de PS 5.1: la lista JSON llega como UN objeto.
        Mock Invoke-JsonApi { if ($Uri -match 'page=2') { return , @((Rel '1.12.34' "sha256:$sha2")) }; return , @($script:Pagina1) }
        Mock Invoke-Download { [IO.File]::WriteAllText($OutFile, 'phar'); $true }
        $ahora = [datetime]'2026-12-09 12:00'

        It "sin nada: pregunta, baja la ultima comprobando su SHA-256 y apunta cuando pregunto" {
            $d = Join-Path $RaizTmp 'stan-1'; $script:Pagina1 = $releases
            $r = Resolve-PhpPhar -Dir $d -Ahora $ahora
            "$($r.Origen)|$($r.Version)|$(Split-Path -Leaf $r.Ruta)" | Should Be 'bajado|2.4.0|phpstan-2.4.0.phar'
            Assert-MockCalled Invoke-Download -Scope It -Times 1 -Exactly -ParameterFilter { $Sha256 -eq ('a' * 64) -and $OutFile -like '*phpstan-2.4.0.phar' }
            [datetime]::Parse(([IO.File]::ReadAllText((Join-Path $d 'phpstan-comprobado.txt'))), $null, 'RoundtripKind') | Should Be $ahora
        }
        It "la segunda vez, el mismo dia: el que hay, sin preguntar" {
            $d = Join-Path $RaizTmp 'stan-1'
            $r = Resolve-PhpPhar -Dir $d -Ahora $ahora.AddHours(2)
            "$($r.Origen)|$($r.Version)" | Should Be 'local|2.4.0'
            Assert-MockCalled Invoke-JsonApi -Scope It -Times 0 -Exactly
        }
        It "una version de la rama vieja que no esta entre las 100 primeras: mira la pagina siguiente" {
            $d = Join-Path $RaizTmp 'stan-2'
            $script:Pagina1 = @(1..100 | ForEach-Object { Rel "2.0.$_" "sha256:$sha1" })
            $r = Resolve-PhpPhar -Dir $d -Restriccion '^1.12' -Ahora $ahora
            "$($r.Origen)|$($r.Version)" | Should Be 'bajado|1.12.34'
            Assert-MockCalled Invoke-JsonApi -Scope It -Times 1 -Exactly -ParameterFilter { $Uri -match 'page=2' }
        }
        It "si lo que pide el proyecto no tiene SHA-256: no lo baja, y dice que use el suyo (82)" {
            $d = Join-Path $RaizTmp 'stan-3'; $script:Pagina1 = $releases
            $r = Resolve-PhpPhar -Dir $d -Restriccion '1.12.27' -Ahora $ahora
            $r.Ruta | Should BeNullOrEmpty
            $r.Error | Should Match "'1\.12\.27'.*opcion 82"
            Assert-MockCalled Invoke-Download -Scope It -Times 0 -Exactly
        }
    }

    Context "sin red" {
        Mock Invoke-JsonApi { $null }
        Mock Invoke-Download { throw 'no deberia bajarse' }
        $ahora = [datetime]'2026-12-09 12:00'

        It "con uno ya bajado (aunque toque preguntar): ese, y lo dice" {
            $d = Join-Path $RaizTmp 'stan-4'; New-Item -ItemType Directory -Path $d -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $d 'phpstan-2.3.0.phar'), 'x')
            [IO.File]::WriteAllText((Join-Path $d 'phpstan-comprobado.txt'), $ahora.AddDays(-30).ToString('o'))
            $r = Resolve-PhpPhar -Dir $d -Ahora $ahora
            "$($r.Origen)|$($r.Version)|$([IO.File]::GetLastWriteTime($r.Ruta) -eq $ahora)" | Should Be 'sin-red|2.3.0|True'
        }
        It "sin ninguno: el error, para el usuario" {
            (Resolve-PhpPhar -Dir (Join-Path $RaizTmp 'stan-5') -Ahora $ahora).Error | Should Match 'api\.github\.com'
        }
    }

    Context "cuantas se guardan: las 3 usadas por ultima vez" {
        Mock Invoke-JsonApi { return , @($releases) }
        Mock Invoke-Download { [IO.File]::WriteAllText($OutFile, 'phar'); $true }
        $ahora = [datetime]'2026-12-09 12:00'
        # Un .phar por version, usado hace tantas horas.
        function Phars { param([string]$Dir, [hashtable]$HaceHoras)
            New-Item -ItemType Directory -Path $Dir -Force | Out-Null
            foreach ($v in $HaceHoras.Keys) { $f = Join-Path $Dir "phpstan-$v.phar"; [IO.File]::WriteAllText($f, 'x'); [IO.File]::SetLastWriteTime($f, $ahora.AddHours(-$HaceHoras[$v])) }
        }
        function Quedan { param([string]$Dir, [string]$H = 'phpstan') (@(Get-PhpPharLocales -Herramienta $H -Dir $Dir) | ForEach-Object { $_.Version }) -join ' ' }

        It "por uso y no por version: la mas alta se va si hace mas que no se usa; lo demas de la carpeta no se toca" {
            $d = Join-Path $RaizTmp 'guardar-1'
            Phars $d @{ '2.5.0' = 50; '2.4.0' = 2; '2.3.0' = 3; '1.12.34' = 1; '2.2.0' = 90 }
            [IO.File]::WriteAllText((Join-Path $d 'php-cs-fixer-3.95.33.phar'), 'x'); [IO.File]::WriteAllText((Join-Path $d 'phpstan-comprobado.txt'), 'x')
            (Remove-PhpPharViejos -Herramienta 'phpstan' -Dir $d -Dejar 3) -join ' ' | Should Be '2.5.0 2.2.0'
            Quedan $d | Should Be '2.4.0 2.3.0 1.12.34'
            "$(Quedan $d 'php-cs-fixer')|$(Test-Path -LiteralPath (Join-Path $d 'phpstan-comprobado.txt'))" | Should Be '3.95.33|True'
        }

        It "a la misma hora, las mas altas; y uno en uso (abierto en otra consola) se deja para la proxima" {
            $d = Join-Path $RaizTmp 'guardar-2'
            Phars $d @{ '2.1.0' = 5; '2.2.0' = 5; '2.3.0' = 5; '2.4.0' = 5; '2.0.0' = 5 }
            $abierto = [IO.File]::Open((Join-Path $d 'phpstan-2.0.0.phar'), 'Open', 'Read', 'Read')
            try { (Remove-PhpPharViejos -Herramienta 'phpstan' -Dir $d -Dejar 3) -join ' ' | Should Be '2.1.0' }
            finally { $abierto.Dispose() }
            Quedan $d | Should Be '2.4.0 2.3.0 2.2.0 2.0.0'
        }

        It "al bajar una nueva se queda con ella y las 2 usadas por ultima vez; usar una la marca como usada" {
            $d = Join-Path $RaizTmp 'guardar-3'
            Phars $d @{ '2.1.0' = 30; '2.2.0' = 20; '2.3.0' = 10 }
            $r = Resolve-PhpPhar -Dir $d -Ahora $ahora
            "$($r.Origen)|$($r.Version)|$([IO.File]::GetLastWriteTime($r.Ruta) -eq $ahora)" | Should Be 'bajado|2.4.0|True'
            Quedan $d | Should Be '2.4.0 2.3.0 2.2.0'
            # La segunda vez se usa la que hay, y queda apuntado.
            $r = Resolve-PhpPhar -Dir $d -Ahora $ahora.AddHours(5)
            "$($r.Origen)|$([IO.File]::GetLastWriteTime($r.Ruta) -eq $ahora.AddHours(5))" | Should Be 'local|True'
        }

        It "un proyecto que pide una version vieja no la baja cada vez: se la queda al bajarla y se usa despues" {
            $d = Join-Path $RaizTmp 'guardar-4'
            Phars $d @{ '2.4.0' = 1; '2.3.0' = 2; '2.2.0' = 3 }
            (Resolve-PhpPhar -Dir $d -Restriccion '^1.12' -Ahora $ahora).Origen | Should Be 'bajado'
            Quedan $d | Should Be '2.4.0 2.3.0 1.12.34'
            $r = Resolve-PhpPhar -Dir $d -Restriccion '^1.12' -Ahora $ahora.AddDays(1)
            "$($r.Origen)|$($r.Version)" | Should Be 'local|1.12.34'
        }

        It "si GitHub dice que la ultima es una que ya estaba, tambien queda como usada" {
            $d = Join-Path $RaizTmp 'guardar-5'
            Phars $d @{ '2.4.0' = 500 }
            [IO.File]::WriteAllText((Join-Path $d 'phpstan-comprobado.txt'), $ahora.AddDays(-30).ToString('o'))
            $r = Resolve-PhpPhar -Dir $d -Ahora $ahora
            "$($r.Origen)|$([IO.File]::GetLastWriteTime($r.Ruta) -eq $ahora)" | Should Be 'local|True'
            Assert-MockCalled Invoke-JsonApi -Scope It -Times 1 -Exactly
        }
    }

    Context "que analizador y que revisar" {
        function Proyecto {
            param([string]$Nombre, [string]$Composer, [string[]]$Archivos = @(), [string[]]$Carpetas = @())
            $p = Join-Path $RaizTmp "proy-$Nombre"
            New-Item -ItemType Directory -Path $p -Force | Out-Null
            if ($Composer) { [IO.File]::WriteAllText((Join-Path $p 'composer.json'), $Composer) }
            foreach ($c in $Carpetas) { New-Item -ItemType Directory -Path (Join-Path $p $c) -Force | Out-Null }
            foreach ($a in $Archivos) { New-Item -ItemType Directory -Path (Split-Path -Parent (Join-Path $p $a)) -Force | Out-Null; [IO.File]::WriteAllText((Join-Path $p $a), 'x') }
            return $p
        }

        It "el PHPStan del proyecto si lo trae; si no, el del kit" {
            (Get-PhpAnalisisPlan -Proyecto (Proyecto 'stan' -Archivos 'vendor\bin\phpstan', 'phpstan.neon')).Script | Should Be 'vendor\bin\phpstan'
            $p = Get-PhpAnalisisPlan -Proyecto (Proyecto 'kit' -Archivos 'phpstan.neon')
            "$($p.Herramienta)|$($p.Script)|$($p.Config)" | Should Be 'phpstan||phpstan.neon'
        }
        It "Psalm si es lo que trae el proyecto (con su psalm.xml); con los dos, PHPStan salvo que se pida" {
            $solo = Proyecto 'psalm' -Archivos 'vendor\bin\psalm', 'psalm.xml.dist'
            $p = Get-PhpAnalisisPlan -Proyecto $solo
            "$($p.Herramienta)|$($p.Script)|$($p.Config)|$($p.Error)" | Should Be 'psalm|vendor\bin\psalm|psalm.xml.dist|'
            $dos = Proyecto 'dos' -Archivos 'vendor\bin\psalm', 'vendor\bin\phpstan', 'psalm.xml', 'phpstan.neon'
            (Get-PhpAnalisisPlan -Proyecto $dos).Herramienta | Should Be 'phpstan'
            (Get-PhpAnalisisPlan -Proyecto $dos -Herramienta 'Psalm').Herramienta | Should Be 'psalm'
        }
        It "lo que no puede ser se dice: Psalm sin instalar, sin psalm.xml, o una herramienta que no existe" {
            (Get-PhpAnalisisPlan -Proyecto (Proyecto 'nada' -Carpetas 'src') -Herramienta psalm).Error | Should Match 'solo trae PHPStan'
            (Get-PhpAnalisisPlan -Proyecto (Proyecto 'psalm-sin-xml' -Archivos 'vendor\bin\psalm')).Error | Should Match 'psalm\.xml'
            (Get-PhpAnalisisPlan -Proyecto (Proyecto 'nada' -Carpetas 'src') -Herramienta phpcs).Error | Should Match "phpstan o psalm; no 'phpcs'"
        }
        It "la configuracion, en el orden en que la busca PHPStan" {
            (Get-PhpAnalisisPlan -Proyecto (Proyecto 'orden' -Archivos 'phpstan.neon.dist', 'phpstan.neon', 'phpstan.dist.neon')).Config | Should Be 'phpstan.neon'
            (Get-PhpAnalisisPlan -Proyecto (Proyecto 'dist' -Archivos 'phpstan.dist.neon')).Config | Should Be 'phpstan.dist.neon'
        }
        It "sin configuracion: las carpetas del autoload (no las de autoload-dev), solo las que existen" {
            $c = '{"autoload":{"psr-4":{"App\\":"src/","Lib\\":["lib/","no-existe/"]},"psr-0":{"Viejo_":"legacy"},"classmap":["database/","src/"]},"autoload-dev":{"psr-4":{"Tests\\":"tests/"}}}'
            $p = Get-PhpAnalisisPlan -Proyecto (Proyecto 'autoload' -Composer $c -Carpetas 'src', 'lib', 'legacy', 'database', 'tests')
            ($p.Rutas -join ' ') | Should Be 'src lib legacy database'
            $p.Config | Should BeNullOrEmpty
        }
        It "sin configuracion ni autoload: src, app o lib si estan" {
            (Get-PhpAnalisisPlan -Proyecto (Proyecto 'sueltas' -Composer '{"require":{}}' -Carpetas 'app', 'lib', 'public')).Rutas -join ' ' | Should Be 'app lib'
            @((Get-PhpAnalisisPlan -Proyecto (Proyecto 'vacio')).Rutas).Count | Should Be 0
        }
        It "avisa de que falta vendor solo si el proyecto usa paquetes (los de require)" {
            (Get-PhpAnalisisPlan -Proyecto (Proyecto 'con-paquetes' -Composer '{"require":{"php":">=8.1","monolog/monolog":"^3"}}' -Carpetas 'src')).SinVendor | Should Be $true
            (Get-PhpAnalisisPlan -Proyecto (Proyecto 'solo-php' -Composer '{"require":{"php":">=8.1","ext-json":"*"},"require-dev":{"phpunit/phpunit":"^11"}}' -Carpetas 'src')).SinVendor | Should Be $false
            (Get-PhpAnalisisPlan -Proyecto (Proyecto 'instalado' -Composer '{"require":{"monolog/monolog":"^3"}}' -Archivos 'vendor\autoload.php')).SinVendor | Should Be $false
        }
    }

    Context "como se le llama" {
        It "PHPStan: JSON, sin progreso, con memoria, y el nivel y las rutas si se dan" {
            (Get-PhpAnalisisArgs -Herramienta phpstan -Script 'C:\h\phpstan-2.4.0.phar' -Nivel '2' -Rutas @('src', 'lib')) -join ' ' |
                Should Be 'C:\h\phpstan-2.4.0.phar analyse --error-format=json --no-progress --no-interaction --memory-limit=1G --level 2 src lib'
            (Get-PhpAnalisisArgs -Herramienta phpstan -Script 'vendor\bin\phpstan' -Memoria '2G') -join ' ' |
                Should Be 'vendor\bin\phpstan analyse --error-format=json --no-progress --no-interaction --memory-limit=2G'
        }
        It "Psalm: JSON, sin progreso y sin colores (el nivel va en su psalm.xml)" {
            (Get-PhpAnalisisArgs -Herramienta psalm -Script 'vendor\bin\psalm' -Nivel '5') -join ' ' | Should Be 'vendor\bin\psalm --output-format=json --no-progress --monochrome'
        }
        It "el nivel: el pedido; si no, el del phpstan.neon (no se pasa); y si tampoco, el 2 del kit" {
            (Get-PhpStanNivel) | Should Be '2'
            (Get-PhpStanNivel -Nivel ' 5 ') | Should Be '5'
            (Get-PhpStanNivel -Config 'phpstan.neon') | Should BeNullOrEmpty
            (Get-PhpStanNivel -Nivel '0' -Config 'phpstan.neon') | Should Be '0'
        }
        It "los niveles que valen" {
            (@('0', '2', '10', 'max', 'MAX') | ForEach-Object { Test-PhpStanNivel $_ }) -join ' ' | Should Be 'True True True True True'
            (@('11', '-1', 'alto', '', '2.5') | ForEach-Object { Test-PhpStanNivel $_ }) -join ' ' | Should Be 'False False False False False'
        }
    }

    Context "leer lo que dicen" {
        $pr = 'C:\proyectos\app'
        # Lo que escribio PHPStan 2.4 de verdad (Windows: rutas absolutas con \).
        $stan = '{"totals":{"errors":1,"file_errors":3},"files":{"C:\\proyectos\\app\\src\\Servicio\\Saludo.php":{"errors":2,"messages":[{"message":"Call to an undefined method App\\Usuario::apellido().","line":11,"ignorable":true,"identifier":"method.notFound"},{"message":"Function strlen invoked with 2 parameters, 1 required.","line":11,"ignorable":true,"identifier":"arguments.count"}]},"D:\\otro\\Fuera.php":{"errors":1,"messages":[{"message":"Sin id.","line":3,"ignorable":true}]}},"errors":["Ignored error pattern #x# was not matched in reported errors."]}'

        It "PHPStan: cada error con su archivo (relativo al proyecto), linea, mensaje e id; y los generales" {
            $r = ConvertFrom-PhpStanJson -Salida $stan -Proyecto $pr
            $r.Leido | Should Be $true
            ($r.Errores | ForEach-Object { "$($_.Archivo):$($_.Linea):$($_.Id)" }) -join ' | ' | Should Be 'src\Servicio\Saludo.php:11:method.notFound | src\Servicio\Saludo.php:11:arguments.count | D:\otro\Fuera.php:3:'
            $r.Generales[0] | Should Match '^Ignored error pattern'
        }
        It "PHPStan: un aviso de PHP delante del JSON no lo estropea; algo que no es su JSON, no se da por leido" {
            (ConvertFrom-PhpStanJson -Salida ("PHP Deprecated:  algo en phar://x on line 3`n" + $stan) -Proyecto $pr).Errores.Count | Should Be 3
            (ConvertFrom-PhpStanJson -Salida 'Fatal error: Allowed memory size exhausted' -Proyecto $pr).Leido | Should Be $false
            (ConvertFrom-PhpStanJson -Salida '{"totals": roto' -Proyecto $pr).Leido | Should Be $false
        }
        It "Psalm: solo cuentan los de severidad error" {
            $psalm = '[{"link":"https://psalm.dev/022","severity":"error","line_from":7,"line_to":7,"type":"UndefinedMethod","message":"Method App\\Usuario::apellido does not exist","file_name":"src/Servicio/Saludo.php","file_path":"C:\\proyectos\\app\\src\\Servicio\\Saludo.php"},{"severity":"info","line_from":2,"type":"MissingReturnType","message":"falta","file_path":"C:\\proyectos\\app\\src\\X.php"}]'
            $r = ConvertFrom-PsalmJson -Salida $psalm -Proyecto $pr
            ($r.Errores | ForEach-Object { "$($_.Archivo):$($_.Linea):$($_.Id)" }) -join ' | ' | Should Be 'src\Servicio\Saludo.php:7:UndefinedMethod'
            $v = ConvertFrom-PsalmJson -Salida "[]`n" -Proyecto $pr
            "$($v.Leido)|$(@($v.Errores).Count)" | Should Be 'True|0'
            (ConvertFrom-PsalmJson -Salida 'Could not locate a config XML file' -Proyecto $pr).Leido | Should Be $false
        }
    }

    Context "el resumen" {
        $e = @(
            [PSCustomObject]@{ Archivo = 'src\B.php'; Linea = 9; Mensaje = 'tercero'; Id = 'method.notFound' }
            [PSCustomObject]@{ Archivo = 'src\A.php'; Linea = 30; Mensaje = 'segundo'; Id = 'method.notFound' }
            [PSCustomObject]@{ Archivo = 'src\A.php'; Linea = 4; Mensaje = 'primero'; Id = $null }
            [PSCustomObject]@{ Archivo = 'src\B.php'; Linea = 1; Mensaje = 'cuarto'; Id = 'argument.type' }
        )
        It "por archivo y por linea, con el id si lo hay" {
            (Format-PhpAnalisis -Errores $e) -join '|' | Should Be 'src\A.php|      4  primero|     30  segundo  [method.notFound]|src\B.php|      1  cuarto  [argument.type]|      9  tercero  [method.notFound]'
        }
        It "con muchos, corta y dice cuantos quedan" {
            (Format-PhpAnalisis -Errores $e -Max 3) -join '|' | Should Be 'src\A.php|      4  primero|     30  segundo  [method.notFound]|src\B.php|      1  cuarto  [argument.type]|... y 1 mas.'
        }
        It "el tope vale tambien entre archivos: no deja la cabecera de uno sin errores" {
            $tres = @('A', 'B', 'C') | ForEach-Object { [PSCustomObject]@{ Archivo = "$_.php"; Linea = 1; Mensaje = "en $_"; Id = $null } }
            (Format-PhpAnalisis -Errores $tres -Max 2) -join '|' | Should Be 'A.php|      1  en A|B.php|      1  en B|... y 1 mas.'
        }
        It "los que mas se repiten, solo si alguno se repite" {
            (Get-PhpAnalisisTop -Errores $e) -join ', ' | Should Be 'method.notFound (2)'
            @(Get-PhpAnalisisTop -Errores @($e[2], $e[3])).Count | Should Be 0
        }
    }

    Context "php de verdad: la salida y los errores por separado, en UTF-8 y desde el proyecto" {
        $exe = Join-Path $RaizTmp 'php-falso\php.exe'
        New-Item -ItemType Directory -Path (Split-Path -Parent $exe) -Force | Out-Null
        if (-not (Test-Path -LiteralPath $exe)) {
            Add-Type -OutputAssembly $exe -OutputType ConsoleApplication -TypeDefinition @'
public static class PhpFalso {
    public static int Main(string[] a) {
        var err = System.Console.OpenStandardError();
        var e = System.Text.Encoding.UTF8.GetBytes(" ! [NOTE] PHPStan runs without PHPStan Turbo." + new string(' ', 100000) + "\n");
        err.Write(e, 0, e.Length); err.Flush();
        var o = System.Console.OpenStandardOutput();
        var s = System.Text.Encoding.UTF8.GetBytes("{\"totals\":{},\"cwd\":\"" + System.IO.Directory.GetCurrentDirectory().Replace("\\", "/") + "\",\"m\":\"Configuraci\u00f3n\",\"args\":\"" + string.Join("|", a).Replace("\\", "/") + "\"}");
        o.Write(s, 0, s.Length); o.Flush();
        return 1;
    }
}
'@
        }
        It "el JSON sin el aviso de la salida de errores, con su tilde, y desde la carpeta del proyecto" {
            $pr = Join-Path $RaizTmp 'proy con espacios'
            New-Item -ItemType Directory -Path $pr -Force | Out-Null
            # La consola como en un Windows en castellano (850), y no en UTF-8 como
            # puede venir del terminal: sin decirle UTF-8, .NET leeria con ella y la
            # tilde llegaria rota.
            $antes = [Console]::OutputEncoding
            try { [Console]::OutputEncoding = [Text.Encoding]::GetEncoding(850) } catch { }
            try { $r = Invoke-PhpHerramienta -Php $exe -Argumentos @('C:\Mis cosas\phpstan.phar', 'analyse', 'src') -Carpeta $pr }
            finally { try { [Console]::OutputEncoding = $antes } catch { } }
            $r.Codigo | Should Be 1
            $j = $r.Salida | ConvertFrom-Json
            "$($j.m)|$($j.args)" | Should Be "Configuraci$([char]0xF3)n|C:/Mis cosas/phpstan.phar|analyse|src"
            # Solo el final: en el CI, Temp puede llegar con su nombre corto (RUNNER~1).
            Split-Path -Leaf (($j.cwd -replace '/', '\').TrimEnd('\')) | Should Be 'proy con espacios'
            $r.Errores | Should Match 'PHPStan Turbo'
        }
    }

    It "el comando: un nivel que no existe, o nada que revisar, se dice antes de buscar PHP" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Start-PhpAnalyze.ps1'
        $vacio = Join-Path $RaizTmp 'proy-sin-nada'
        New-Item -ItemType Directory -Path $vacio -Force | Out-Null
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $vacio -Nivel 11 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match "Nivel no valido: '11'"
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $vacio 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match 'No se sabe que revisar'
        $o | Should Match '-Rutas'
    }
}

Describe "PHP: estilo de codigo (PHP-CS-Fixer / Pint / PHPCS, opcion 91)" {

    function Proyecto {
        param([string]$Nombre, [string]$Composer, [string[]]$Archivos = @(), [string[]]$Carpetas = @())
        $p = Join-Path $RaizTmp "estilo-$Nombre"
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        if ($Composer) { [IO.File]::WriteAllText((Join-Path $p 'composer.json'), $Composer) }
        foreach ($c in $Carpetas) { New-Item -ItemType Directory -Path (Join-Path $p $c) -Force | Out-Null }
        foreach ($a in $Archivos) { New-Item -ItemType Directory -Path (Split-Path -Parent (Join-Path $p $a)) -Force | Out-Null; [IO.File]::WriteAllText((Join-Path $p $a), 'x') }
        return $p
    }
    function Plan { param($P) "$($P.Herramienta)|$($P.Script)|$($P.Corrector)|$($P.Config)|$(@($P.Rutas) -join ',')|$($P.Error)" }

    Context "con que se revisa" {
        It "el del proyecto, por orden: Pint, PHP-CS-Fixer, PHPCS" {
            $todos = Proyecto 'todos' -Archivos 'vendor\bin\pint', 'vendor\bin\php-cs-fixer', 'vendor\bin\phpcs', 'pint.json'
            Plan (Get-PhpEstiloPlan -Proyecto $todos) | Should Be 'pint|vendor\bin\pint||pint.json||'
            $fixer = Proyecto 'fixer' -Archivos 'vendor\bin\php-cs-fixer', 'vendor\bin\phpcs', '.php-cs-fixer.dist.php'
            Plan (Get-PhpEstiloPlan -Proyecto $fixer) | Should Be 'php-cs-fixer|vendor\bin\php-cs-fixer||.php-cs-fixer.dist.php||'
            $cs = Proyecto 'phpcs' -Archivos 'vendor\bin\phpcs', 'phpcs.xml.dist'
            Plan (Get-PhpEstiloPlan -Proyecto $cs) | Should Be 'phpcs|vendor\bin\phpcs|vendor\bin\phpcbf|phpcs.xml.dist||'
            (Get-PhpEstiloPlan -Proyecto $todos -Herramienta 'PHPCS').Herramienta | Should Be 'phpcs'
        }
        It "sin herramienta: el PHP-CS-Fixer del kit, con la configuracion del proyecto si la tiene" {
            Plan (Get-PhpEstiloPlan -Proyecto (Proyecto 'kit-cfg' -Archivos '.php-cs-fixer.php', '.php-cs-fixer.dist.php')) | Should Be 'php-cs-fixer|||.php-cs-fixer.php||'
        }
        It "sin herramienta ni configuracion: las carpetas del composer.json, tambien las de pruebas" {
            $c = '{"autoload":{"psr-4":{"App\\":"src/"}},"autoload-dev":{"psr-4":{"Tests\\":"tests/"},"classmap":["database/"]}}'
            Plan (Get-PhpEstiloPlan -Proyecto (Proyecto 'kit-rutas' -Composer $c -Carpetas 'src', 'tests', 'lib')) | Should Be 'php-cs-fixer||||src,tests|'
            Plan (Get-PhpEstiloPlan -Proyecto (Proyecto 'kit-sueltas' -Carpetas 'app', 'tests', 'public')) | Should Be 'php-cs-fixer||||app,tests|'
        }
        It "la configuracion de Pint o PHPCS sin la herramienta: no se cambia por PSR-12, se dice" {
            (Get-PhpEstiloPlan -Proyecto (Proyecto 'pint-sin' -Archivos 'pint.json')).Error | Should Match 'Laravel Pint \(pint\.json\).*opcion 82'
            (Get-PhpEstiloPlan -Proyecto (Proyecto 'phpcs-sin' -Archivos 'phpcs.xml')).Error | Should Match 'PHPCS \(phpcs\.xml\).*opcion 82'
            (Get-PhpEstiloPlan -Proyecto (Proyecto 'nada' -Carpetas 'src') -Herramienta 'phpcs').Error | Should Match 'PHPCS pero no esta'
            (Get-PhpEstiloPlan -Proyecto (Proyecto 'nada' -Carpetas 'src') -Herramienta 'prettier').Error | Should Match "no 'prettier'"
        }
        It "la configuracion, en el orden en que la buscan" {
            (Get-PhpEstiloPlan -Proyecto (Proyecto 'orden-cs' -Archivos 'vendor\bin\phpcs', 'phpcs.xml.dist', 'phpcs.xml', '.phpcs.xml')).Config | Should Be '.phpcs.xml'
            (Get-PhpEstiloPlan -Proyecto (Proyecto 'orden-cs2' -Archivos 'vendor\bin\phpcs', 'phpcs.xml.dist', 'phpcs.xml')).Config | Should Be 'phpcs.xml'
        }
        It "las rutas del composer.json: con -ConDev, tambien las de autoload-dev" {
            $c = '{"autoload":{"psr-4":{"App\\":"src/"}},"autoload-dev":{"psr-4":{"Tests\\":"tests/"}}}'
            $p = Proyecto 'condev' -Composer $c -Carpetas 'src', 'tests'
            (Get-ComposerAutoloadRutas -Json $c -Proyecto $p) -join ',' | Should Be 'src'
            (Get-ComposerAutoloadRutas -Json $c -Proyecto $p -ConDev) -join ',' | Should Be 'src,tests'
            (Get-ComposerAutoloadRutas -Json '{"autoload-dev":{"psr-4":{"Tests\\":"tests/"}}}' -Proyecto $p -ConDev) -join ',' | Should Be 'tests'
        }
    }

    Context "el salto de linea del proyecto" {
        $p = Join-Path $RaizTmp 'estilo-eol'
        New-Item -ItemType Directory -Path (Join-Path $p 'src\Sub'), (Join-Path $p 'tests') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $p 'src\A.php'), "<?php`r`n")
        [IO.File]::WriteAllText((Join-Path $p 'src\Sub\B.php'), "<?php`r`n")
        [IO.File]::WriteAllText((Join-Path $p 'src\C.php'), "<?php`n")
        [IO.File]::WriteAllText((Join-Path $p 'src\no.txt'), "a`nb`nc`n")
        [IO.File]::WriteAllText((Join-Path $p 'tests\T1.php'), "<?php`n")
        [IO.File]::WriteAllText((Join-Path $p 'tests\T2.php'), "<?php`n")
        [IO.File]::WriteAllText((Join-Path $p 'tests\T3.php'), "<?php`n")

        It "el de la mayoria de sus .php (CRLF, lo normal en Windows, o LF)" {
            (Get-PhpFinDeLinea -Proyecto $p -Rutas @('src')) | Should Be "`r`n"
            (Get-PhpFinDeLinea -Proyecto $p -Rutas @('src', 'tests')) | Should Be "`n"
            (Get-PhpFinDeLinea -Proyecto $p -Rutas @('src\A.php')) | Should Be "`r`n"
            (Get-PhpFinDeLinea -Proyecto $p -Rutas @()) | Should Be "`n"
        }
        It "mira como mucho -Max archivos" {
            # Los dos primeros son CRLF y detras van tres LF: con -Max 2 no llega a ellos.
            $r = @('src\A.php', 'src\Sub\B.php', 'tests')
            (Get-PhpFinDeLinea -Proyecto $p -Rutas $r -Max 2) | Should Be "`r`n"
            (Get-PhpFinDeLinea -Proyecto $p -Rutas $r) | Should Be "`n"
        }
    }

    It "la configuracion de PSR-12 que pone el kit: sus carpetas, sus archivos y su salto de linea" {
        $t = Get-PhpCsFixerConfigTexto -Carpetas @('C:\Mis proy\src', "C:\o'brien\tests") -Archivos @('C:\p\x.php') -FinDeLinea "`r`n"
        $t | Should Match ([regex]::Escape("->setRules(['@PSR12' => true])"))
        $t | Should Match ([regex]::Escape('->setUsingCache(false)'))
        $t | Should Match ([regex]::Escape('->setLineEnding("\r\n")'))
        $t | Should Match ([regex]::Escape("PhpCsFixer\Finder::create()->in(['C:/Mis proy/src', 'C:/o\'brien/tests'])->append(['C:/p/x.php'])"))
        $l = Get-PhpCsFixerConfigTexto -Carpetas @('C:\p\src')
        $l | Should Match ([regex]::Escape('->setLineEnding("\n")'))
        $l | Should Not Match 'append'
    }

    It "con -Cache, la cache de PHP-CS-Fixer en ese archivo (fuera del proyecto); sin el, sin cache" {
        $t = Get-PhpCsFixerConfigTexto -Carpetas @('C:\p\src') -Cache "C:\Users\o'brien\AppData\Local\CriisDevKit\estilo-cache\api-1a2b3c4d.cache"
        $t | Should Match ([regex]::Escape("    ->setUsingCache(true)`r`n    ->setCacheFile('C:/Users/o\'brien/AppData/Local/CriisDevKit/estilo-cache/api-1a2b3c4d.cache')`r`n"))
        $t | Should Not Match 'setUsingCache\(false\)'
        # El resto, igual que sin cache.
        $t | Should Match ([regex]::Escape("->setLineEnding(`"\n`")`r`n    ->setFinder(PhpCsFixer\Finder::create()->in(['C:/p/src']));"))
        (Get-PhpCsFixerConfigTexto -Carpetas @('C:\p\src')) | Should Not Match 'setCacheFile'
    }

    It "el archivo de cache: uno por proyecto, reconocible, y el mismo aunque cambien las mayusculas o la barra final" {
        $base = Join-Path $RaizTmp 'estilo-cache'
        $a = Get-PhpEstiloCacheArchivo -Proyecto 'C:\proyectos\mi-api' -Base $base
        Split-Path -Parent $a | Should Be $base
        Split-Path -Leaf $a | Should Match '^mi-api-[0-9a-f]{8}\.cache$'
        Get-PhpEstiloCacheArchivo -Proyecto 'C:\Proyectos\MI-API\' -Base $base | Should Be $a
        # Dos proyectos que se llaman igual, en sitios distintos: cada uno la suya.
        Get-PhpEstiloCacheArchivo -Proyecto 'D:\otros\mi-api' -Base $base | Should Not Be $a
        # Lo que no es letra, numero, punto o guion, fuera del nombre.
        Split-Path -Leaf (Get-PhpEstiloCacheArchivo -Proyecto 'C:\p\Mi tienda (v2)' -Base $base) | Should Match '^Mi_tienda__v2_-[0-9a-f]{8}\.cache$'
        # Por defecto, en la carpeta del kit, que el Doctor sabe que se puede vaciar.
        Split-Path -Parent (Get-PhpEstiloCacheArchivo -Proyecto 'C:\p\x') | Should Be (Join-Path $env:LOCALAPPDATA 'CriisDevKit\estilo-cache')
        @($KitDatosLocales | Where-Object { $_.Nombre -eq 'estilo-cache' -and $_.Regenerable }).Count | Should Be 1
    }

    It "la 91 le da la cache a su PSR-12, con la carpeta creada antes (PHP-CS-Fixer no la crea)" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpStyle.ps1') -Raw
        $crear = $t.IndexOf('New-Item -ItemType Directory -Path (Split-Path -Parent $cache)')
        $usar = [regex]::Match($t, 'Get-PhpCsFixerConfigTexto [^\r\n]*-Cache \$cache\b')
        "$($crear -gt 0) $($usar.Success) $($crear -lt $usar.Index)" | Should Be 'True True True'
        $t | Should Match '\$cache = Get-PhpEstiloCacheArchivo -Proyecto \$carpeta'
    }

    Context "como se le llama" {
        It "PHP-CS-Fixer: JSON, sin preguntar, con la configuracion; revisar es --dry-run --diff" {
            (Get-PhpEstiloArgs -Herramienta 'php-cs-fixer' -Script 'C:\h\php-cs-fixer-3.95.33.phar' -Config 'C:\t\cfg.php') -join ' ' |
                Should Be 'C:\h\php-cs-fixer-3.95.33.phar fix --format=json --no-interaction --show-progress=none --config=C:\t\cfg.php --dry-run --diff'
            (Get-PhpEstiloArgs -Herramienta 'php-cs-fixer' -Script 'vendor\bin\php-cs-fixer' -Config '.php-cs-fixer.php' -Solo @('src\A.php') -Arreglar) -join ' ' |
                Should Be 'vendor\bin\php-cs-fixer fix --format=json --no-interaction --show-progress=none --config=.php-cs-fixer.php --path-mode=intersection src\A.php'
        }
        It "Pint: JSON, y --test para revisar" {
            (Get-PhpEstiloArgs -Herramienta 'pint' -Script 'vendor\bin\pint' -Solo @('app')) -join ' ' | Should Be 'vendor\bin\pint --format=json --test app'
            (Get-PhpEstiloArgs -Herramienta 'pint' -Script 'vendor\bin\pint' -Arreglar) -join ' ' | Should Be 'vendor\bin\pint --format=json'
        }
        It "PHPCS: sin configuracion, PSR-12 sobre las rutas (sin la regla de LF si el proyecto es CRLF); phpcbf sin informe" {
            (Get-PhpEstiloArgs -Herramienta 'phpcs' -Script 'vendor\bin\phpcs' -Rutas @('src', 'tests') -SinFinDeLinea) -join ' ' |
                Should Be 'vendor\bin\phpcs -q --no-colors --report=json --standard=PSR12 --exclude=Generic.Files.LineEndings src tests'
            (Get-PhpEstiloArgs -Herramienta 'phpcs' -Script 'vendor\bin\phpcs' -Config 'phpcs.xml' -Rutas @('src')) -join ' ' | Should Be 'vendor\bin\phpcs -q --no-colors --report=json'
            (Get-PhpEstiloArgs -Herramienta 'phpcs' -Script 'vendor\bin\phpcs' -Config 'phpcs.xml' -Solo @('src\A.php')) -join ' ' | Should Be 'vendor\bin\phpcs -q --no-colors --report=json src\A.php'
            (Get-PhpEstiloArgs -Herramienta 'phpcs' -Script 'vendor\bin\phpcbf' -Rutas @('src') -Arreglar) -join ' ' | Should Be 'vendor\bin\phpcbf -q --no-colors --standard=PSR12 src'
        }
    }

    Context "leer lo que dicen" {
        $pr = 'C:\proyectos\app'
        It "PHP-CS-Fixer (lo que escribio la 3.95 de verdad): los archivos, relativos, con su diff" {
            $j = '{"about":"PHP CS Fixer 3.95.33 (f255e45) Adalbertus","files":[{"name":"src\\Mal.php","diff":"--- a\n+++ b\n@@ -1 +1 @@\n-x\n+y\n"},{"name":"tests\\MalTest.php"}],"time":{"total":0.013},"memory":20}'
            $r = ConvertFrom-PhpCsFixerJson -Salida $j -Proyecto $pr
            ($r.Archivos | ForEach-Object { "$($_.Archivo)=$([bool]$_.Diff)" }) -join ' ' | Should Be 'src\Mal.php=True tests\MalTest.php=False'
        }
        It "el de Pint, con / y rutas absolutas; sin nada que arreglar; y lo que no es su JSON" {
            $r = ConvertFrom-PhpCsFixerJson -Salida '{"files":[{"name":"C:/proyectos/app/app/Models/User.php"},{"name":"routes/web.php"}]}' -Proyecto $pr
            ($r.Archivos | ForEach-Object { $_.Archivo }) -join ' ' | Should Be 'app\Models\User.php routes\web.php'
            $v = ConvertFrom-PhpCsFixerJson -Salida '{"about":"x","files":[],"time":{}}' -Proyecto $pr
            "$($v.Leido)|$(@($v.Archivos).Count)" | Should Be 'True|0'
            (ConvertFrom-PhpCsFixerJson -Salida 'PHP needs to be a minimum version of PHP 7.4.0' -Proyecto $pr).Leido | Should Be $false
            (ConvertFrom-PhpCsFixerJson -Salida '{"otra":"cosa"}' -Proyecto $pr).Leido | Should Be $false
        }
        It "PHPCS (lo que escribio la 4.0 de verdad): solo los archivos con algo, cuantos y cuantos se arreglan solos" {
            $j = '{"totals":{"errors":2,"warnings":1,"fixable":1},"files":{"C:\\proyectos\\app\\src\\Bien.php":{"errors":0,"warnings":0,"messages":[]},"C:\\proyectos\\app\\src\\Mal.php":{"errors":2,"warnings":1,"messages":[{"message":"Opening brace of a class must be on the line after the definition","source":"PSR2.Classes.ClassDeclaration.OpenBraceNewLine","severity":5,"fixable":true,"type":"ERROR","line":3,"column":11},{"message":"Each class must be in a namespace","source":"PSR1.Classes.ClassDeclaration.MissingNamespace","severity":5,"fixable":false,"type":"ERROR","line":3,"column":1},{"message":"Line exceeds 120 characters","source":"Generic.Files.LineLength.TooLong","severity":5,"fixable":false,"type":"WARNING","line":9,"column":121}]}}}'
            $r = ConvertFrom-PhpcsJson -Salida $j -Proyecto $pr
            "$($r.Leido)|$(@($r.Archivos).Count)|$($r.Archivos[0].Archivo)|$($r.Total)|$($r.Arreglables)" | Should Be 'True|1|src\Mal.php|3|1'
            ($r.Archivos[0].Mensajes | ForEach-Object { "$($_.Linea):$($_.Tipo):$($_.Arreglable)" }) -join ' ' | Should Be '3:ERROR:True 3:ERROR:False 9:WARNING:False'
            (ConvertFrom-PhpcsJson -Salida 'ERROR: the "PSR13" coding standard is not installed.' -Proyecto $pr).Leido | Should Be $false
        }
    }

    Context "la copia antes de arreglar" {
        $p = Join-Path $RaizTmp 'estilo-copia\mi proyecto'
        New-Item -ItemType Directory -Path (Join-Path $p 'src\Sub') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $p 'src\A.php'), 'antes A')
        [IO.File]::WriteAllText((Join-Path $p 'src\Sub\B.php'), 'antes B')
        $base = Join-Path $RaizTmp 'estilo-copia\copias'

        It "copia los que se van a tocar, con sus carpetas, y dice donde" {
            $d = Backup-PhpEstilo -Proyecto $p -Archivos @('src\A.php', 'src\Sub\B.php', 'src\no-existe.php') -Base $base -Ahora ([datetime]'2026-12-09 10:00:00')
            Split-Path -Leaf $d | Should Be 'mi proyecto-20261209-100000'
            [IO.File]::ReadAllText((Join-Path $d 'src\Sub\B.php')) | Should Be 'antes B'
            @(Get-ChildItem -LiteralPath $d -Recurse -File).Count | Should Be 2
        }
        It "sin nada que copiar, nada (ni carpeta)" {
            Backup-PhpEstilo -Proyecto $p -Archivos @('src\no-existe.php') -Base $base -Ahora ([datetime]'2026-12-09 11:00:00') | Should BeNullOrEmpty
            Test-Path -LiteralPath (Join-Path $base 'mi proyecto-20261209-110000') | Should Be $false
        }
        It "deja solo las -Max mas nuevas" {
            $otra = Join-Path $RaizTmp 'estilo-copia\copias-max'
            foreach ($h in 1..3) {
                $d = Backup-PhpEstilo -Proyecto $p -Archivos @('src\A.php') -Base $otra -Max 2 -Ahora ([datetime]"2026-12-09 12:0$($h):00")
                # Como si se hubiera hecho hace unas horas, cada una despues de la anterior.
                (Get-Item -LiteralPath $d).LastWriteTimeUtc = [datetime]::UtcNow.AddHours(-10 + $h)
            }
            (@(Get-ChildItem -LiteralPath $otra -Directory | Sort-Object Name | ForEach-Object { $_.Name }) -join ' ') | Should Be 'mi proyecto-20261209-120200 mi proyecto-20261209-120300'
        }
        It "dos en el mismo segundo: la segunda en su propia carpeta, y la primera sigue con lo de antes" {
            $otra = Join-Path $RaizTmp 'estilo-copia\copias-segundo'
            $t = [datetime]'2026-12-17 10:00:00'
            $d1 = Backup-PhpEstilo -Proyecto $p -Archivos @('src\A.php') -Base $otra -Ahora $t
            [IO.File]::WriteAllText((Join-Path $p 'src\A.php'), 'arreglado A')
            try {
                $d2 = Backup-PhpEstilo -Proyecto $p -Archivos @('src\A.php') -Base $otra -Ahora $t
                "$(Split-Path -Leaf $d1)|$(Split-Path -Leaf $d2)" | Should Be 'mi proyecto-20261217-100000|mi proyecto-20261217-100000-002'
                [IO.File]::ReadAllText((Join-Path $d1 'src\A.php')) | Should Be 'antes A'
            }
            finally { [IO.File]::WriteAllText((Join-Path $p 'src\A.php'), 'antes A') }
        }
    }

    Context "el PHP-CS-Fixer del kit, por el mismo camino que PHPStan" {
        Mock Invoke-JsonApi {
            return , @([PSCustomObject]@{ tag_name = 'v3.95.33'; draft = $false; prerelease = $false; assets = @(
                [PSCustomObject]@{ name = 'php-cs-fixer.phar'; browser_download_url = 'https://github.com/PHP-CS-Fixer/PHP-CS-Fixer/releases/download/v3.95.33/php-cs-fixer.phar'; digest = 'sha256:' + ('c' * 64) }
                [PSCustomObject]@{ name = 'php-cs-fixer.phar.asc'; browser_download_url = 'x'; digest = 'sha256:' + ('d' * 64) }) })
        }
        Mock Invoke-Download { [IO.File]::WriteAllText($OutFile, 'phar'); $true }
        It "su repositorio, su .phar (con la v de sus etiquetas) y sus archivos; los de PHPStan no cuentan" {
            $d = Join-Path $RaizTmp 'fixer-kit'
            New-Item -ItemType Directory -Path $d -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $d 'phpstan-9.9.9.phar'), 'x')
            [IO.File]::WriteAllText((Join-Path $d 'phpstan-comprobado.txt'), (Get-Date).ToString('o'))
            $r = Resolve-PhpPhar -Herramienta 'php-cs-fixer' -Dir $d
            "$($r.Origen)|$($r.Version)|$(Split-Path -Leaf $r.Ruta)" | Should Be 'bajado|3.95.33|php-cs-fixer-3.95.33.phar'
            Assert-MockCalled Invoke-JsonApi -Scope It -ParameterFilter { $Uri -like 'https://api.github.com/repos/PHP-CS-Fixer/PHP-CS-Fixer/releases*' }
            Assert-MockCalled Invoke-Download -Scope It -Times 1 -Exactly -ParameterFilter { $Sha256 -eq ('c' * 64) }
            Test-Path -LiteralPath (Join-Path $d 'php-cs-fixer-comprobado.txt') | Should Be $true
            (@(Get-PhpPharLocales -Herramienta 'php-cs-fixer' -Dir $d) | ForEach-Object { $_.Version }) -join ' ' | Should Be '3.95.33'
        }
        It "una herramienta que el kit no trae es un error de programacion, no una descarga" {
            { Resolve-PhpPhar -Herramienta 'prettier' -Dir (Join-Path $RaizTmp 'fixer-kit') } | Should Throw
        }
    }

    Context "las variables de entorno solo para php" {
        $exe = Join-Path $RaizTmp 'php-entorno\php.exe'
        New-Item -ItemType Directory -Path (Split-Path -Parent $exe) -Force | Out-Null
        if (-not (Test-Path -LiteralPath $exe)) {
            Add-Type -OutputAssembly $exe -OutputType ConsoleApplication -TypeDefinition @'
public static class PhpEntorno { public static void Main() { System.Console.Write("[" + System.Environment.GetEnvironmentVariable("PHP_CS_FIXER_IGNORE_ENV") + "]"); } }
'@
        }
        It "le llega a php y no se queda en la sesion" {
            (Invoke-PhpHerramienta -Php $exe -Argumentos @('x') -Carpeta $RaizTmp -Entorno @{ 'PHP_CS_FIXER_IGNORE_ENV' = '1' }).Salida | Should Be '[1]'
            (Invoke-PhpHerramienta -Php $exe -Argumentos @('x') -Carpeta $RaizTmp).Salida | Should Be '[]'
            $env:PHP_CS_FIXER_IGNORE_ENV | Should BeNullOrEmpty
        }
    }

    It "el comando: una ruta que no existe, o una configuracion sin su herramienta, se dicen antes de buscar PHP" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Start-PhpStyle.ps1'
        $p = Proyecto 'cmd' -Carpetas 'src'
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Rutas 'src,no-esta' 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match 'No existe en el proyecto: no-esta'
        $q = Proyecto 'cmd-pint' -Archivos 'pint.json'
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $q 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match 'Laravel Pint'
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path (Proyecto 'cmd-vacio') 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match 'No se sabe que revisar'
    }
}

Describe "PHP: la cobertura de las pruebas (88, -Cobertura)" {

    $antesModo = $env:XDEBUG_MODE
    AfterEach { $env:XDEBUG_MODE = $antesModo }
    function Proy { param([hashtable]$A = @{})
        $p = Join-Path $RaizTmp ('cob-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        foreach ($k in $A.Keys) { [IO.File]::WriteAllText((Join-Path $p $k), $A[$k]) }
        return $p
    }

    It "el informe va fuera del proyecto, con el mismo nombre por proyecto que la cache del estilo" {
        $c = Get-PhpCoberturaCarpeta -Proyecto 'C:\proyectos\mi-api' -Base 'C:\base'
        $c | Should Match '^C:\\base\\mi-api-[0-9a-f]{8}$'
        (Split-Path -Leaf (Get-PhpEstiloCacheArchivo -Proyecto 'C:\proyectos\mi-api' -Base 'C:\b')) | Should Be ((Split-Path -Leaf $c) + '.cache')
        Split-Path -Parent (Get-PhpCoberturaCarpeta -Proyecto 'C:\p\x') | Should Be (Join-Path $env:LOCALAPPDATA 'CriisDevKit\php-cobertura')
        @($KitDatosLocales | Where-Object { $_.Nombre -eq 'php-cobertura' -and $_.Regenerable }).Count | Should Be 1
    }

    It "si el phpunit.xml dice que codigo medir: <source>, <coverage> con <include> o <filter>; lo comentado no" {
        Test-PhpUnitConFiltro -Proyecto (Proy @{ 'phpunit.xml' = '<phpunit><source><include><directory>app</directory></include></source></phpunit>' }) | Should Be $true
        Test-PhpUnitConFiltro -Proyecto (Proy @{ 'phpunit.xml.dist' = '<phpunit><coverage processUncoveredFiles="true"><include><directory suffix=".php">src</directory></include></coverage></phpunit>' }) | Should Be $true
        Test-PhpUnitConFiltro -Proyecto (Proy @{ 'phpunit.xml' = '<phpunit><filter><whitelist><directory>src</directory></whitelist></filter></phpunit>' }) | Should Be $true
        Test-PhpUnitConFiltro -Proyecto (Proy @{ 'phpunit.xml' = '<phpunit><coverage><report><html outputDirectory="x"/></report></coverage></phpunit>' }) | Should Be $false
        Test-PhpUnitConFiltro -Proyecto (Proy @{ 'phpunit.xml' = '<phpunit><!-- <source><include><directory>app</directory></include></source> --></phpunit>' }) | Should Be $false
        Test-PhpUnitConFiltro -Proyecto (Proy) | Should Be $false
    }

    It "como se le pide a PHPUnit o Pest: el HTML, el resumen a un archivo y, si hace falta, que medir" {
        (Get-PhpCoberturaArgs -Html 'C:\i' -Texto 'C:\i\c.txt') -join '|' | Should Be '--coverage-html|C:\i|--coverage-text=C:\i\c.txt'
        (Get-PhpCoberturaArgs -Html 'C:\i' -Texto 'C:\i\c.txt' -Filtros @('C:\p\app', 'C:\p\src')) -join '|' |
            Should Be '--coverage-html|C:\i|--coverage-text=C:\i\c.txt|--coverage-filter|C:\p\app|--coverage-filter|C:\p\src'
    }

    It "el resumen del informe de texto de PHPUnit (el Summary, no el de cada clase)" {
        $t = "`r`n`r`nCode Coverage Report:`r`n  2026-12-12 10:00:00`r`n`r`n Summary:`r`n  Classes: 50.00% (1/2)`r`n  Methods: 66.67% (2/3)`r`n  Lines:   45.12% (37/82)`r`n`r`nApp\Caja`r`n  Methods: 100.00% ( 2/ 2)   Lines: 100.00% ( 10/ 10)`r`n"
        $c = ConvertFrom-PhpCoberturaTexto -Texto $t
        "$($c.LineasCubiertas)|$($c.LineasTotal)" | Should Be '37|82'
        $c.Lineas | Should Be 45.12
        $c.Metodos | Should Be 66.67
        $c.Clases | Should Be 50
        ConvertFrom-PhpCoberturaTexto -Texto 'OK (3 tests, 5 assertions)' | Should BeNullOrEmpty
        # Sin el Summary, la linea de una clase no es el total.
        ConvertFrom-PhpCoberturaTexto -Texto "App\Caja`r`n  Methods: 100.00% ( 2/ 2)   Lines: 100.00% ( 10/ 10)`r`n" | Should BeNullOrEmpty
    }

    It "por que no salio el informe" {
        Get-PhpCoberturaPista -Salida 'Warning: No code coverage driver available' | Should Match 'Xdebug no llego a cargarse'
        Get-PhpCoberturaPista -Salida 'Warning: No filter is configured, code coverage will not be processed' | Should Match 'no dice que codigo medir'
        Get-PhpCoberturaPista -Salida 'OK (3 tests)' | Should BeNullOrEmpty
    }

    Context "Xdebug en modo cobertura, sin tocar el php.ini" {
        Mock Write-Log { }
        $script:Bajada = $null
        Mock Install-PhpXdebugDll { $script:Bajada }

        It "si el php.ini ya lo carga: solo XDEBUG_MODE=coverage (aunque hubiera otro modo puesto)" {
            $env:XDEBUG_MODE = 'debug'
            $php = Proy @{ 'php.ini' = "zend_extension=`"C:\x\ext\php_xdebug.dll`"`r`n" }
            $r = Enable-PhpXdebugCobertura -PhpPath $php
            "$(@($r.Argumentos).Count)|$($r.Error)|$env:XDEBUG_MODE" | Should Be '0||coverage'
            Assert-MockCalled Install-PhpXdebugDll -Scope It -Times 0
        }
        It "si no: lo carga para esta vez (-d zend_extension), con la DLL que haya o la que baje" {
            $php = Proy @{ 'php.ini' = "extension=mbstring`r`n" }
            $script:Bajada = Join-Path $php 'ext\php_xdebug.dll'
            $r = Enable-PhpXdebugCobertura -PhpPath $php
            ($r.Argumentos -join '|') | Should Be "-d|zend_extension=$($script:Bajada)"
            [IO.File]::ReadAllText((Join-Path $php 'php.ini')) | Should Be "extension=mbstring`r`n"
        }
        It "sin DLL ni forma de bajarla: lo dice" {
            $script:Bajada = $null
            (Enable-PhpXdebugCobertura -PhpPath (Proy)).Error | Should Match 'Sin Xdebug no se puede medir la cobertura'
        }
    }

    Context "la DLL de Xdebug, la misma para depurar (85) y para la cobertura" {
        Mock Write-Log { }
        Mock Get-WebText { throw 'no tenia que ir a la red' }

        It "si ya esta en ext\, esa, sin ir a la red; sin saber la build, nada" {
            $php = Proy
            New-Item -ItemType Directory -Path (Join-Path $php 'ext') -Force | Out-Null
            [IO.File]::WriteAllBytes((Join-Path $php 'ext\php_xdebug.dll'), [byte[]](1))
            Install-PhpXdebugDll -PhpPath $php | Should Be (Join-Path $php 'ext\php_xdebug.dll')
            Install-PhpXdebugDll -PhpPath (Proy) | Should BeNullOrEmpty
            Assert-MockCalled Get-WebText -Scope It -Times 0
        }
    }

    It "85 y 88 usan la misma descarga, y la 88 pone la cobertura antes de lanzar las pruebas" {
        $d = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpDebug.ps1') -Raw
        "$($d -match 'Install-PhpXdebugDll -PhpPath')|$($d -match 'Get-XdebugDllFromPage')" | Should Be 'True|False'
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpTest.ps1') -Raw
        $i = $t.IndexOf('Enable-PhpXdebugCobertura -PhpPath')
        $i -gt 0 -and $i -lt $t.IndexOf('Invoke-NativeCommand -FilePath $phpExe') | Should Be $true
        # El -d zend_extension va delante del script de pruebas, y lo de cobertura detras.
        $t | Should Match ([regex]::Escape('-Arguments (@($conXdebug) + @($script) + @($cobArgs))'))
    }
}

Describe "PHP: lo que comparten el analisis (90) y el estilo (91)" {

    Context "el .phar del kit con la version que pide el proyecto" {
        Mock Resolve-PhpPhar { [PSCustomObject]@{ Ruta = "C:\h\$Herramienta-1.0.0.phar"; Version = '1.0.0'; Origen = $script:Origen; Error = $null; Pidio = $Restriccion } }
        $p = Join-Path $RaizTmp 'comparten'
        New-Item -ItemType Directory -Path $p -Force | Out-Null

        It "lee del composer.json el paquete de esa herramienta, y lo dice" {
            [IO.File]::WriteAllText((Join-Path $p 'composer.json'), '{"require-dev":{"friendsofphp/php-cs-fixer":"^3.60","phpstan/phpstan":"^1.12"}}')
            $script:Origen = 'local'
            $r = Resolve-PhpPharDelProyecto -Herramienta 'php-cs-fixer' -Proyecto $p
            "$($r.Restriccion)|$($r.Quien)|$($r.Aviso)" | Should Be "^3.60|1.0.0, el del kit (el proyecto pide '^3.60')|"
            Assert-MockCalled Resolve-PhpPhar -Scope It -Times 1 -Exactly -ParameterFilter { $Herramienta -eq 'php-cs-fixer' -and $Restriccion -eq '^3.60' }
            (Resolve-PhpPharDelProyecto -Herramienta 'phpstan' -Proyecto $p).Restriccion | Should Be '^1.12'
        }
        It "sin red, avisa de que usa el que ya habia; sin composer.json, sin restriccion" {
            Remove-Item -LiteralPath (Join-Path $p 'composer.json') -Force
            $script:Origen = 'sin-red'
            $r = Resolve-PhpPharDelProyecto -Herramienta 'phpstan' -Proyecto $p
            "$($r.Restriccion)|$($r.Quien)|$($r.Aviso)" | Should Be '|1.0.0, el del kit|Sin respuesta de GitHub: se usa el PHPStan 1.0.0 que ya habia.'
        }
        It "una herramienta que el kit no trae es un error de programacion" {
            { Resolve-PhpPharDelProyecto -Herramienta 'prettier' -Proyecto $p } | Should Throw
        }
    }

    Context "si la descarga falla" {
        Mock Resolve-PhpPhar { [PSCustomObject]@{ Ruta = $null; Version = $null; Origen = $null; Error = 'sin red'; } }
        It "pasa el error y no dice de quien es" {
            $r = Resolve-PhpPharDelProyecto -Herramienta 'phpstan' -Proyecto $RaizTmp
            "$($r.Error)|$($r.Quien)|$($r.Aviso)" | Should Be 'sin red||'
        }
    }

    It "-Rutas: lo que llega de un .bat como un solo texto, en lista" {
        (ConvertTo-PhpRutas -Rutas @('src,tests', ' "lib" ', '', ' ,app\Http')) -join '|' | Should Be 'src|tests|lib|app\Http'
        @(ConvertTo-PhpRutas -Rutas @()).Count | Should Be 0
    }

    It "lo que dijo una herramienta que no dio resultados: lo ultimo, errores primero" {
        $c = [PSCustomObject]@{ Codigo = 255; Errores = "aviso 1`r`n`r`nFatal error: memoria"; Salida = "  `nsalida 1`nsalida 2" }
        (Get-PhpHerramientaDijo -Crudo $c) -join '|' | Should Be 'aviso 1|Fatal error: memoria|salida 1|salida 2'
        (Get-PhpHerramientaDijo -Crudo $c -Max 2) -join '|' | Should Be 'salida 1|salida 2'
    }

    It "los dos scripts usan lo comun, y no les queda su copia" {
        foreach ($n in 'Start-PhpAnalyze.ps1', 'Start-PhpStyle.ps1') {
            $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre $n) -Raw
            $t | Should Match 'Resolve-PhpPharDelProyecto -Herramienta'
            $t | Should Match 'Write-PhpHerramientaSinResultado -Nombre'
            $t | Should Match 'ConvertTo-PhpRutas -Rutas \$Rutas'
            $t | Should Not Match 'Get-ComposerPaqueteRestriccion|Select-Object -Last 25|"\$_"\.Split\('
        }
    }
}

# Como en las demas pruebas: la carpeta temporal se va al terminar. Sin esto se
# quedaba en %TEMP% una por ejecucion (250 en ocho meses, con las mutaciones).
Remove-Item -LiteralPath $RaizTmp -Recurse -Force -ErrorAction SilentlyContinue
