#Requires -Version 5.1
<#
    Pruebas de lib\TestRunner.ps1: sumar los resultados por archivo cuando la
    suite corre en paralelo, y en que orden arrancan. Lo de arrancar los procesos
    (Invoke-TestsEnParalelo) no se prueba aqui -lo comprueba la propia suite al
    ejecutarse en paralelo-; lo que se fija es que el conteo no se trague ningun
    fallo.
#>

$KitRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $KitRoot "lib\Common.ps1")
. (Join-Path $KitRoot "lib\TestRunner.ps1")

Describe "Merge-PesterResults" {

    It "suma passed y failed, y junta los nombres de los fallidos" {
        $r = @(
            [PSCustomObject]@{ Archivo = 'A'; Passed = 10; Failed = 0; Fallidos = @() }
            [PSCustomObject]@{ Archivo = 'B'; Passed = 5;  Failed = 2; Fallidos = @('B > uno', 'B > dos') }
            [PSCustomObject]@{ Archivo = 'C'; Passed = 3;  Failed = 1; Fallidos = @('C > tres') }
        )
        $m = Merge-PesterResults -Resultados $r
        $m.Passed | Should Be 18
        $m.Failed | Should Be 3
        @($m.Fallidos).Count | Should Be 3
        ($m.Fallidos -join '|') | Should Be 'B > uno|B > dos|C > tres'
    }

    It "sin resultados, todo a cero" {
        $m = Merge-PesterResults -Resultados @()
        $m.Passed | Should Be 0
        $m.Failed | Should Be 0
        @($m.Fallidos).Count | Should Be 0
    }

    It "un resultado nulo no cuenta ni rompe" {
        $m = Merge-PesterResults -Resultados @($null, [PSCustomObject]@{ Passed = 4; Failed = 0; Fallidos = @() })
        $m.Passed | Should Be 4
        $m.Failed | Should Be 0
    }

    # Las del router del servidor necesitan un php.exe: sin el se saltan, y
    # Run-Tests lo dice en vez de darlas por probadas.
    It "suma las saltadas, para que Run-Tests las diga" {
        $m = Merge-PesterResults -Resultados @(
            [PSCustomObject]@{ Passed = 4; Failed = 0; Fallidos = @(); Saltadas = 3 }
            [PSCustomObject]@{ Passed = 2; Failed = 0; Fallidos = @() }
            [PSCustomObject]@{ Passed = 1; Failed = 0; Fallidos = @(); Saltadas = 2 })
        $m.Saltadas | Should Be 5
        $m.Passed | Should Be 7
    }

    It "Run-Tests dice las saltadas, en paralelo y en serie" {
        $t = Get-Content -LiteralPath (Join-Path $KitRoot 'scripts\kit\Run-Tests.ps1') -Raw
        $t | Should Match '\$saltadas = \$agg\.Saltadas'
        $t | Should Match '\$saltadas = \[int\]\$resultado\.SkippedCount'
        $t | Should Match 'if \(\$saltadas -gt 0\)'
        $r = Get-Content -LiteralPath (Join-Path $KitRoot 'lib\TestRunner.ps1') -Raw
        ([regex]::Matches($r, 'Saltadas = \[int\]\$r\.SkippedCount')).Count | Should Be 2
    }

    # En el CI hay todo lo que piden (un PHP del kit): alli una saltada es un
    # fallo, y no "N pruebas OK" con 9 sin probar, como hasta la 2.12.
    It "con CRIISDEVKIT_SIN_SALTADAS, una saltada es un fallo (y se dice antes que el OK)" {
        $t = Get-Content -LiteralPath (Join-Path $KitRoot 'scripts\kit\Run-Tests.ps1') -Raw
        $t | Should Match '(?s)if \(\$saltadas -gt 0 -and \$env:CRIISDEVKIT_SIN_SALTADAS\) \{[^}]*SALTADA\(S\)[^}]*exit 1\s*\}'
        $t.IndexOf('$env:CRIISDEVKIT_SIN_SALTADAS') | Should BeGreaterThan $t.IndexOf('PRUEBA(S) FALLIDA(S)')
        $t.IndexOf('$env:CRIISDEVKIT_SIN_SALTADAS') | Should BeLessThan $t.IndexOf('Write-KitTitulo "$passed pruebas OK"')
    }

    It "los dos flujos de GitHub ponen el PHP del kit antes de la suite, y alli no se salta ninguna" {
        foreach ($f in 'pruebas.yml', 'publicar.yml') {
            $y = Get-Content -LiteralPath (Join-Path $KitRoot ".github\workflows\$f") -Raw
            $php = $y.IndexOf('uses: ./.github/actions/php-del-kit')
            $suite = $y.IndexOf('- name: Suite del kit')
            "$f $($php -ge 0) $($php -lt $suite)" | Should Be "$f True True"
            $y.Substring($suite) | Should Match '(?s)^- name: Suite del kit\s+shell: powershell\s+env:\s+(#[^\n]*\n\s+)*CRIISDEVKIT_SIN_SALTADAS: "1"'
        }
        # Con la 80, desde una copia fuera del repositorio (el resto de la suite
        # sigue sin ver PHP), sin dejar nada en el PATH de usuario.
        $a = Get-Content -LiteralPath (Join-Path $KitRoot '.github\actions\php-del-kit\action.yml') -Raw
        $a | Should Match ([regex]::Escape("`$base = Join-Path `$env:RUNNER_TEMP 'kit-php'"))
        $a | Should Match ([regex]::Escape("(Join-Path `$copia 'scripts\setup\Setup-PhpEnv.ps1')"))
        $a | Should Match ([regex]::Escape("Remove-UserPathEntry -UnderFolder (Join-Path `$base 'Php')"))
        $a | Should Match ([regex]::Escape("'composer.phar'"))
        $a | Should Match ([regex]::Escape('"CRIISDEVKIT_PRUEBAS_PHP=$($php.FullName)`n"'))
    }
}

Describe "El orden en que arrancan los archivos en paralelo" {

    # Por orden alfabetico, Menu.Tests (de los que mas tardan) caia el 15 de 36 en
    # la cola: arrancaba cuando los demas ya acababan y la suite entera lo esperaba.
    It "primero los mas grandes, y los que no existen al final" {
        $d = Join-Path $TestDrive 'orden'; New-Item -ItemType Directory -Path $d -Force | Out-Null
        foreach ($par in @(@('a', 10), @('b', 300), @('c', 50), @('d', 70))) { [IO.File]::WriteAllText((Join-Path $d "$($par[0]).Tests.ps1"), ('x' * $par[1])) }
        $orden = Get-PruebasEnOrden -Archivos @('a', 'falta', 'c', 'd', 'b' | ForEach-Object { Join-Path $d "$_.Tests.ps1" })
        (@($orden | ForEach-Object { Split-Path -Leaf $_ }) -join ' ') | Should Be 'b.Tests.ps1 d.Tests.ps1 c.Tests.ps1 a.Tests.ps1 falta.Tests.ps1'
    }

    It "y la cola del paralelo sale de ahi" {
        $t = Get-Content -LiteralPath (Join-Path $KitRoot 'lib\TestRunner.ps1') -Raw
        $t | Should Match 'foreach \(\$a in \(Get-PruebasEnOrden -Archivos \$Archivos\)\) \{ \$cola\.Enqueue\(\$a\) \}'
    }
}

Describe "Las pruebas no dejan nada en %TEMP%" {

    # Php.Tests.ps1 creaba su carpeta temporal y no la borraba: 250 en %TEMP% en
    # ocho meses, una por ejecucion. Todo archivo de pruebas que crea la suya al
    # empezar ($X = Join-Path ([IO.Path]::GetTempPath()) ...) la borra al final,
    # fuera de cualquier Describe.
    It "cada archivo que crea su carpeta temporal la borra al terminar" {
        $vistos = 0; $mal = @()
        foreach ($f in Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.Tests.ps1') {
            $t = [IO.File]::ReadAllText($f.FullName)
            foreach ($m in [regex]::Matches($t, '(?m)^\$(\w+)\s*=\s*Join-Path \(\[(?:System\.)?IO\.Path\]::GetTempPath\(\)\)')) {
                $vistos++
                $v = $m.Groups[1].Value
                if (-not [regex]::IsMatch($t, "(?m)^Remove-Item -LiteralPath \`$$v\b[^\r\n]*-Recurse")) { $mal += "$($f.Name) (`$$v)" }
            }
        }
        $vistos | Should BeGreaterThan 3
        ($mal -join ', ') | Should Be ''
    }
}

Describe "Las pruebas de PHP y de Android, partidas por temas" {

    # Php.Tests.ps1 y Android.Tests.ps1 llegaron a 5800 y 4500 lineas. Con
    # Run-Tests -Paralelo cada archivo va en su proceso, y el mas largo marcaba lo
    # que tardaba la suite entera. Se partieron por temas; lo que comparten esta en
    # Php.Comun.ps1 y Android.Comun.ps1 (no son *.Tests.ps1, como Helpers.ps1).
    It "ningun archivo de pruebas pasa de 2000 lineas (si crece, se parte por temas)" {
        $largos = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.Tests.ps1' | Where-Object { @([IO.File]::ReadAllLines($_.FullName)).Count -gt 2000 } | ForEach-Object { $_.Name })
        ($largos -join ', ') | Should Be ''
    }

    # Lo que comparten lleva a la carpeta temporal lo que el kit guarda de quien
    # pasa las pruebas (sus credenciales de Composer, sus conexiones, sus
    # informes...): un archivo que cargara la libreria por su cuenta los tocaria.
    It "cada archivo de PHP y de Android crea su carpeta temporal, despues carga lo que comparten, y no carga la libreria por su cuenta" {
        $vistos = 0; $mal = @()
        foreach ($f in @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.Tests.ps1' | Where-Object { $_.Name -like 'Php*' -or $_.Name -like 'Android*' })) {
            $vistos++
            $comun = if ($f.Name -like 'Php*') { 'Php.Comun.ps1' } else { 'Android.Comun.ps1' }
            $t = [IO.File]::ReadAllText($f.FullName)
            $tmp = [regex]::Match($t, '(?m)^\$RaizTmp = Join-Path \(\[IO\.Path\]::GetTempPath\(\)\)')
            $carga = [regex]::Match($t, '(?m)^\. \(Join-Path \$PSScriptRoot "' + [regex]::Escape($comun) + '"\)')
            if (-not $tmp.Success -or -not $carga.Success -or $carga.Index -lt $tmp.Index) { $mal += $f.Name }
            if ($t -match '(?m)^\s*\. .*lib\\(Php|Android)\.ps1') { $mal += "$($f.Name) (carga la libreria)" }
        }
        $vistos | Should BeGreaterThan 9
        ($mal -join ', ') | Should Be ''
    }

    It "y lo que comparten se niega a cargarse sin esa carpeta (las rutas de quien pasa las pruebas se quedarian sin cambiar)" {
        foreach ($c in 'Php.Comun.ps1', 'Android.Comun.ps1') {
            $ruta = Join-Path $PSScriptRoot $c
            $sal = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "try { . '$ruta'; 'SE CARGO' } catch { 'NO: ' + `$_.Exception.Message }"
            "$c=$sal" | Should Match ('^' + [regex]::Escape($c) + '=NO: .*RaizTmp')
        }
    }
}
