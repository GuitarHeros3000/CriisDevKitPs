#Requires -Version 5.1
<#
    Uninstall-Env -Everything y lo que el kit guarda en %LOCALAPPDATA%\CriisDevKit:
    que se borra al preguntar, que no se borra nunca, y que pregunta.

    Todo en carpetas temporales que se llaman CriisDevKit (como la de verdad): ni
    estas pruebas ni una mutacion pueden tocar la del usuario. Lo que pregunta
    sale de Uninstall-Env.ps1 tal cual (Get-TextoDeFunciones), con Read-Host de
    mentira.
#>

$KitRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $KitRoot "lib\Common.ps1")
. (Join-Path $PSScriptRoot "Helpers.ps1")
. ([scriptblock]::Create((Get-TextoDeFunciones -Script 'Uninstall-Env.ps1' -Nombres @('Invoke-DatosLocales'))))

$RaizTmp = Join-Path ([IO.Path]::GetTempPath()) ("uninstall-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $RaizTmp -Force | Out-Null
# La carpeta por defecto, dentro de la temporal.
$KitDatosDir = Join-Path $RaizTmp 'por-defecto\CriisDevKit'

# Una carpeta del kit de mentira, con un poco de todo. Devuelve su ruta. Lo tuyo
# (telefonos, bases de MariaDB, copias de antes del estilo) se puede dejar fuera
# con -Sin.
function Nueva-Base {
    param([string[]]$Sin = @())
    $b = Join-Path $RaizTmp ([Guid]::NewGuid().ToString('N').Substring(0, 6) + '\CriisDevKit')
    $archivos = [ordered]@{
        'descargas\aaa-node.zip' = 3000; 'logs\a.log' = 100; 'informes\doctor-20261201-120000.md' = 50; 'kit-anterior\lib\x.ps1' = 200
        'android-avd\kit-api34.avd\userdata.img' = 9000; 'android-keystore\kit-test.jks' = 100; 'path-backups\path-1.txt' = 10
        'autorun-previo.txt' = 20; 'activate.cmd' = 40; 'activate.ps1' = 40; 'active.json' = 30; 'corp-ca.pem' = 60
        'mariadb-datos\tienda\pedidos.ibd' = 700; 'estilo-copias\20261210-101500\src\Factura.php' = 300
    }
    foreach ($k in $archivos.Keys) {
        if ($Sin -contains ($k -split '\\')[0]) { continue }
        $f = Join-Path $b $k
        New-Item -ItemType Directory -Path (Split-Path -Parent $f) -Force | Out-Null
        [IO.File]::WriteAllBytes($f, (New-Object byte[] $archivos[$k]))
    }
    return $b
}
function Quedan { param([string]$Base) (@(Get-ChildItem -LiteralPath $Base -Force | ForEach-Object { $_.Name } | Sort-Object)) -join ' ' }
$Tuyo = @('android-avd', 'estilo-copias', 'adaptar-copias', 'mariadb-datos', 'mariadb-copias', 'env-copias', 'conexiones-copias')

# Un mariadbd.exe de mentira que se queda en marcha, para ver que no se borran
# unas bases en uso: el kit lo reconoce por el nombre y por el my.ini de su linea.
$MariaDbFalso = Join-Path $RaizTmp 'bin\mariadbd.exe'
New-Item -ItemType Directory -Path (Split-Path -Parent $MariaDbFalso) -Force | Out-Null
Add-Type -OutputAssembly $MariaDbFalso -OutputType ConsoleApplication -TypeDefinition 'public static class Servidor { public static void Main(string[] a) { System.Threading.Thread.Sleep(60000); } }'
function Start-MariaDbFalso { param([string]$Datos)
    Start-Process -FilePath $MariaDbFalso -ArgumentList "--defaults-file=`"$(Join-Path $Datos 'my.ini')`"" -WindowStyle Hidden -PassThru
}

Describe "Desinstalar: lo que se borra de %LOCALAPPDATA%\CriisDevKit" {

    It "solo en una carpeta que se llame CriisDevKit: en otra, ni se empieza" {
        $otra = Join-Path $RaizTmp 'Documentos'
        New-Item -ItemType Directory -Path $otra -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $otra 'tesis.docx'), 'x')
        { Remove-KitDatosLocales -Base $otra -Resto -Aparte $Tuyo } | Should Throw 'No es la carpeta del kit'
        Test-Path -LiteralPath (Join-Path $otra 'tesis.docx') | Should Be $true
    }

    It "lo demas: todo menos lo que se queda siempre y lo tuyo (telefonos, bases de MariaDB, copias de antes del estilo)" {
        $b = Nueva-Base
        $r = Remove-KitDatosLocales -Base $b -Resto
        Quedan $b | Should Be 'android-avd android-keystore autorun-previo.txt estilo-copias mariadb-datos path-backups'
        "$($r.Liberados)|$(@($r.NoSePudo).Count)" | Should Be '3520|0'
    }

    It "lo tuyo, aparte: solo lo que se nombra" {
        $b = Nueva-Base
        (Remove-KitDatosLocales -Base $b -Aparte 'android-avd').Liberados | Should Be 9000
        Quedan $b | Should Not Match 'android-avd'
        Quedan $b | Should Match 'descargas.*estilo-copias.*logs.*mariadb-datos'
        (Remove-KitDatosLocales -Base $b -Aparte 'mariadb-datos', 'estilo-copias').Liberados | Should Be 1000
        Quedan $b | Should Not Match 'mariadb|estilo'
        Quedan $b | Should Match 'descargas.*logs'
    }

    It "las filas de lo tuyo son justo esas, y cada una con su pregunta" {
        (@($KitDatosLocales | Where-Object { $_.Aparte } | ForEach-Object { $_.Nombre }) -join ' ') | Should Be ($Tuyo -join ' ')
        @($KitDatosLocales | Where-Object { $_.Aparte -and $_.Aparte -notmatch '\{0\}' }).Count | Should Be 0
    }

    It "con Use-Env todavia en el AutoRun de cmd, sus archivos se quedan (si no, cada consola daria un error)" {
        $b = Nueva-Base
        [void](Remove-KitDatosLocales -Base $b -Resto -Aparte $Tuyo -UseEnvEnCmd)
        Quedan $b | Should Be 'activate.cmd activate.ps1 active.json android-keystore autorun-previo.txt path-backups'
    }

    It "con MariaDB en marcha, sus bases ni se intentan borrar (quedarian a medias), y lo dice" {
        $b = Nueva-Base
        $datos = Join-Path $b 'mariadb-datos'
        $p = Start-MariaDbFalso -Datos $datos
        try {
            Start-Sleep -Milliseconds 300
            # Solo el de esos datos: el de otra carpeta no cuenta.
            "$(@(Get-KitMariaDbEnMarcha -Datos $datos) -join ',')|$(@(Get-KitMariaDbEnMarcha -Datos (Join-Path $RaizTmp 'otra\mariadb-datos')).Count)" | Should Be "$($p.Id)|0"
            $r = Remove-KitDatosLocales -Base $b -Resto -Aparte $Tuyo
            (@($r.NoSePudo) -join ' ') | Should Be 'mariadb-datos'
            Test-Path -LiteralPath (Join-Path $datos 'tienda\pedidos.ibd') | Should Be $true
        }
        finally { if (-not $p.HasExited) { $p.Kill(); $p.WaitForExit() } }
        @(Get-KitMariaDbEnMarcha -Datos $datos).Count | Should Be 0
        [void](Remove-KitDatosLocales -Base $b -Aparte 'mariadb-datos')
        Quedan $b | Should Not Match 'mariadb'
    }

    It "lo que esta en uso (el registro de esta misma ejecucion) se queda, y lo dice" {
        $b = Nueva-Base
        $abierto = [IO.File]::Open((Join-Path $b 'logs\a.log'), 'Open', 'ReadWrite', 'ReadWrite')
        try { $r = Remove-KitDatosLocales -Base $b -Resto }
        finally { $abierto.Dispose() }
        (@($r.NoSePudo) -join ' ') | Should Be 'logs'
        Test-Path -LiteralPath (Join-Path $b 'descargas') | Should Be $false
    }

    It "un enlace no se sigue: lo de fuera no se borra" {
        $b = Nueva-Base
        $fuera = Join-Path $RaizTmp ('fuera-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
        New-Item -ItemType Directory -Path $fuera -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $fuera 'importante.txt'), 'x')
        cmd /c mklink /J "$(Join-Path $b 'enlace')" "$fuera" | Out-Null
        [void](Remove-KitDatosLocales -Base $b -Resto -Aparte $Tuyo)
        Test-Path -LiteralPath (Join-Path $fuera 'importante.txt') | Should Be $true
        cmd /c rmdir "$(Join-Path $b 'enlace')" | Out-Null
    }

    It "Use-Env esta en cmd si su AutoRun llama al activate.cmd de esa carpeta" {
        "$(Test-KitUseEnvEnCmd -Base 'C:\U\AppData\Local\CriisDevKit' -AutoRun '"C:\u\appdata\local\criisdevkit\activate.cmd"')|$(Test-KitUseEnvEnCmd -Base 'C:\U\AppData\Local\CriisDevKit' -AutoRun 'doskey /macrofile=x & "C:\U\AppData\Local\CriisDevKit\activate.cmd"')" | Should Be 'True|True'
        "$(Test-KitUseEnvEnCmd -Base 'C:\U\AppData\Local\CriisDevKit' -AutoRun '')|$(Test-KitUseEnvEnCmd -Base 'C:\U\AppData\Local\CriisDevKit' -AutoRun 'doskey /macrofile=x')" | Should Be 'False|False'
        (Get-KitAutoRunCmd) -is [string] | Should Be $true
    }
}

Describe "Desinstalar todo: las preguntas" {

    $script:Respuestas = @(); $script:Preguntas = @(); $script:UseEnv = $false
    Mock Read-Host { $script:Preguntas += "$Prompt"; $r = @($script:Respuestas)[0]; $script:Respuestas = @($script:Respuestas | Select-Object -Skip 1); "$r" }
    Mock Write-Host { }
    Mock Write-Log { }
    Mock Test-KitUseEnvEnCmd { $script:UseEnv }
    function Preguntar { param([string]$Base, [string[]]$Contesta, [switch]$SoloMirar, [switch]$SinPreguntar)
        $script:Respuestas = $Contesta; $script:Preguntas = @()
        Invoke-DatosLocales -Base $Base -SoloMirar:$SoloMirar -SinPreguntar:$SinPreguntar
    }

    It "una pregunta para lo demas y otra por cada cosa tuya; con Intro en todas no se borra nada" {
        $b = Nueva-Base; $antes = Quedan $b
        Preguntar $b @('', '', '', '')
        $script:Preguntas.Count | Should Be 4
        # Con lo que ocuparia cada parte: sin lo que se queda siempre ni lo tuyo (3520 bytes), y cada cosa tuya.
        $script:Preguntas[0] | Should Match 'cache, el registro, los informes y lo demas \(4 KB\)\? \[s/N\]$'
        $script:Preguntas[1] | Should Match 'Borrar tambien los telefonos virtuales \(9 KB, con sus apps y sus datos\)\? \[s/N\]$'
        $script:Preguntas[2] | Should Match 'Borrar tambien las copias de tus archivos de antes de arreglar el estilo \(1 KB\)\? \[s/N\]$'
        $script:Preguntas[3] | Should Match 'Borrar tambien tus bases de datos de MariaDB \(1 KB; borradas no se recuperan\)\? \[s/N\]$'
        Quedan $b | Should Be $antes
    }

    It "si a lo demas y no a lo tuyo: tus bases de datos, tus telefonos y tus copias se quedan" {
        $b = Nueva-Base
        Preguntar $b @('s', '', '', '')
        Quedan $b | Should Be 'android-avd android-keystore autorun-previo.txt estilo-copias mariadb-datos path-backups'
    }

    It "solo los telefonos" {
        $b = Nueva-Base
        Preguntar $b @('n', 'SI', '', '')
        Quedan $b | Should Be 'activate.cmd activate.ps1 active.json android-keystore autorun-previo.txt corp-ca.pem descargas estilo-copias informes kit-anterior logs mariadb-datos path-backups'
    }

    It "solo las bases de MariaDB" {
        $b = Nueva-Base
        Preguntar $b @('', '', 'n', 's')
        Quedan $b | Should Be 'activate.cmd activate.ps1 active.json android-avd android-keystore autorun-previo.txt corp-ca.pem descargas estilo-copias informes kit-anterior logs path-backups'
    }

    It "todo: queda solo lo que se queda siempre; y con Use-Env en cmd, tambien lo suyo" {
        $b = Nueva-Base
        Preguntar $b @('si', 's', 's', 's')
        Quedan $b | Should Be 'android-keystore autorun-previo.txt path-backups'
        $script:UseEnv = $true
        try {
            $b = Nueva-Base
            Preguntar $b @('s', 's', 's', 's')
            Quedan $b | Should Be 'activate.cmd activate.ps1 active.json android-keystore autorun-previo.txt path-backups'
        }
        finally { $script:UseEnv = $false }
    }

    It "sin nada tuyo, solo la primera pregunta" {
        $b = Nueva-Base -Sin $Tuyo
        Preguntar $b @('', '', '', '')
        $script:Preguntas.Count | Should Be 1
    }

    It "con MariaDB en marcha no se pregunta por sus bases, se quedan, y dice como pararla" {
        Mock Get-KitMariaDbEnMarcha { 4321 }
        $b = Nueva-Base
        Preguntar $b @('s', 's', 's', 's')
        $script:Preguntas.Count | Should Be 3
        ($script:Preguntas -join ' ') | Should Not Match 'MariaDB'
        Quedan $b | Should Be 'android-keystore autorun-previo.txt mariadb-datos path-backups'
        Assert-MockCalled Write-Host -Scope It -ParameterFilter { "$Object" -match "MariaDB esta en marcha: sus bases de datos no se tocan\. Parala \(opcion 94, 'p'\)" }
    }

    It "con -WhatIf o -Force ni se pregunta ni se borra (esto no se borra sin preguntar)" {
        $b = Nueva-Base; $antes = Quedan $b
        Preguntar $b @('s', 's', 's', 's') -SoloMirar
        Preguntar $b @('s', 's', 's', 's') -SinPreguntar
        "$($script:Preguntas.Count)|$((Quedan $b) -eq $antes)" | Should Be '0|True'
    }

    It "sin nada en %LOCALAPPDATA%, ni se habla de ello" {
        Preguntar (Join-Path $RaizTmp 'no-existe\CriisDevKit') @('s', 's', 's', 's')
        $script:Preguntas.Count | Should Be 0
        Assert-MockCalled Write-Host -Scope It -Times 0 -Exactly
    }
}

Describe "Desinstalar: PHP, MariaDB y Android (con su propio -Quitar)" {

    # La 38 decia "Vacio = TODO" y estos tres se quedaban: no son del catalogo.
    . ([scriptblock]::Create((Get-TextoDeFunciones -Script 'Uninstall-Env.ps1' -Nombres @('Get-KitComponentes'))))
    $ws = Join-Path $RaizTmp ('ws-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
    $PhpRoot = Join-Path $ws 'Php'; $MariaDbRoot = Join-Path $ws 'MariaDB'; $AndroidRoot = Join-Path $ws 'Android'

    It "son esos tres; Android deja los telefonos (se preguntan aparte, al final)" {
        $c = @(Get-KitComponentes)
        ($c | ForEach-Object { $_.Nombre }) -join ' ' | Should Be 'Php MariaDB Android'
        @($c | Where-Object { $_.Todo.Quitar -and $_.Todo.Force }).Count | Should Be 3
        @($c | Where-Object { $_.Todo.DejarTelefonos } | ForEach-Object { $_.Nombre }) -join ' ' | Should Be 'Android'
    }

    It "lo que se le pasa a cada uno son parametros de verdad de su Setup, y -Runtime los admite" {
        $valores = @((Get-Command -Name (Resolve-KitScript -Nombre 'Uninstall-Env.ps1')).Parameters['Runtime'].Attributes | Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] })[0].ValidValues
        foreach ($c in @(Get-KitComponentes)) {
            $p = (Get-Command -Name (Resolve-KitScript -Nombre $c.Script)).Parameters
            foreach ($k in $c.Todo.Keys) { "$($c.Script) -$k : $($p.ContainsKey($k))" | Should Be "$($c.Script) -$k : True" }
            ($valores -contains $c.Nombre) | Should Be $true
        }
    }

    It "instalado, si esta su carpeta" {
        New-Item -ItemType Directory -Path $PhpRoot -Force | Out-Null
        (@(Get-KitComponentes | Where-Object { $_.Instalado } | ForEach-Object { $_.Nombre }) -join ' ') | Should Be 'Php'
    }

    It "Setup-AndroidEnv -Quitar -DejarTelefonos no borra los telefonos" {
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Setup-AndroidEnv.ps1') -Raw) |
            Should Match '\$borrar = @\(\$AndroidRoot\)\r?\n\s*if \(-not \$DejarTelefonos\) \{ \$borrar \+= \$AndroidAvdHome \}'
    }

    # De punta a punta, con una copia del kit (lib y scripts) en una carpeta de
    # trabajo temporal y PHP y MariaDB de mentira. Sin Android: su -Quitar toca el
    # ajuste del emulador en el registro del usuario, que es el de verdad.
    Context "de verdad, en una carpeta de trabajo temporal" {
        $ws2 = Join-Path $RaizTmp ('ws2-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
        $kit = Join-Path $ws2 'kit'
        New-Item -ItemType Directory -Path $kit -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $KitRoot 'lib'), (Join-Path $KitRoot 'scripts') -Destination $kit -Recurse
        $lad = Join-Path $ws2 'lad'
        function Preparar {
            foreach ($f in 'Php\php-8.4\php.exe', 'MariaDB\mariadb-11.8\bin\mariadbd.exe') {
                New-Item -ItemType Directory -Path (Split-Path -Parent (Join-Path $ws2 $f)) -Force | Out-Null
                [IO.File]::WriteAllText((Join-Path $ws2 $f), 'x')
            }
            New-Item -ItemType Directory -Path (Join-Path $lad 'CriisDevKit\mariadb-datos\tienda') -Force | Out-Null
        }
        function Desinstalar { param([string[]]$Argumentos)
            $antes = $env:LOCALAPPDATA
            try {
                $env:LOCALAPPDATA = $lad; $env:CRIISDEVKIT_NOLOG = '1'
                $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $kit 'scripts\env\Uninstall-Env.ps1') @Argumentos 2>&1 | Out-String
                [PSCustomObject]@{ Codigo = $LASTEXITCODE; Salida = $o }
            }
            finally { $env:LOCALAPPDATA = $antes }
        }

        It "-WhatIf: los dice, y no toca nada" {
            Preparar
            $r = Desinstalar @('-Everything', '-WhatIf')
            $r.Salida | Should Match ([regex]::Escape("PHP y Composer: $ws2\Php"))
            $r.Salida | Should Match ([regex]::Escape("MariaDB (los programas; tus bases se preguntan aparte): $ws2\MariaDB"))
            "$(Test-Path (Join-Path $ws2 'Php'))|$(Test-Path (Join-Path $ws2 'MariaDB'))" | Should Be 'True|True'
            (Desinstalar @('-Runtime', 'Php', '-WhatIf')).Salida | Should Match ([regex]::Escape("Se quitaria PHP y Composer: $ws2\Php"))
            Test-Path (Join-Path $ws2 'Php') | Should Be $true
        }

        It "todo: tambien PHP y MariaDB; las bases de MariaDB se quedan (con -Force no se pregunta por ellas)" {
            Preparar
            $r = Desinstalar @('-Everything', '-Force')
            "$($r.Codigo)" | Should Be '0'
            $r.Salida | Should Match 'Quitando PHP y Composer'
            $r.Salida | Should Match 'Quitando MariaDB'
            "$(Test-Path (Join-Path $ws2 'Php'))|$(Test-Path (Join-Path $ws2 'MariaDB'))" | Should Be 'False|False'
            Test-Path (Join-Path $lad 'CriisDevKit\mariadb-datos\tienda') | Should Be $true
        }

        It "uno solo: con su propio Setup" {
            Preparar
            $r = Desinstalar @('-Runtime', 'MariaDB', '-Force')
            "$($r.Codigo)" | Should Be '0'
            "$(Test-Path (Join-Path $ws2 'Php'))|$(Test-Path (Join-Path $ws2 'MariaDB'))" | Should Be 'True|False'
            Test-Path (Join-Path $lad 'CriisDevKit\mariadb-datos\tienda') | Should Be $true
        }
    }
}

Describe "Desinstalar todo: cuando se pregunta" {

    $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Uninstall-Env.ps1') -Raw

    It "con -Everything, al final de las tres salidas: sin nada instalado, con -WhatIf y despues de desinstalar" {
        ([regex]::Matches($t, '(?m)^\s*if \(\$Everything\) \{ Invoke-DatosLocales')).Count | Should Be 3
        $t | Should Match 'if \(\$Everything\) \{ Invoke-DatosLocales -SoloMirar:\$WhatIf -SinPreguntar:\$Force \}\r?\n\s*exit 0'
        $t | Should Match 'if \(\$WhatIf\) \{\r?\n\s*if \(\$Everything\) \{ Invoke-DatosLocales -SoloMirar \}'
        # Despues de quitar PHP, MariaDB y Android: MariaDB ya esta parada cuando se pregunta por sus bases.
        $t | Should Match 'Remove-CarpetasMadreVacias\r?\n\r?\n[^\r\n]*\r?\nforeach \(\$c in \$componentes\) \{[\s\S]*?\r?\n\}\r?\n\r?\n[^\r\n]*\r?\nif \(\$Everything\) \{ Invoke-DatosLocales -SinPreguntar:\$Force \}'
    }

    It "y si se cancela la desinstalacion, tampoco" {
        $t | Should Match 'Cancelado\. No se ha tocado nada\."[^\r\n]*\r?\n\s*exit 0'
    }
}

Remove-Item -LiteralPath $RaizTmp -Recurse -Force -ErrorAction SilentlyContinue
