#Requires -Version 5.1
<#
    Pruebas de lib\Php.ps1: la consola del framework (86), los scripts de Composer
    (87), la Node del kit (81, 86 y 87), el registro en vivo (92) y el paquete para
    empezar un proyecto nuevo.

    Las demas de PHP, en los otros tests\Php*.Tests.ps1 (partidas por temas: con
    Run-Tests -Paralelo cada una va en su proceso); lo que comparten, en
    tests\Php.Comun.ps1.
#>

$RaizTmp = Join-Path ([IO.Path]::GetTempPath()) ("php-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $RaizTmp -Force | Out-Null
. (Join-Path $PSScriptRoot "Php.Comun.ps1")

Describe "PHP: el paquete para empezar un proyecto nuevo" {

    It "mapea cada framework conocido a su paquete de Composer" {
        Get-ComposerCreatePackage -Framework 'laravel' | Should Be 'laravel/laravel'
        Get-ComposerCreatePackage -Framework 'symfony' | Should Be 'symfony/skeleton'
        Get-ComposerCreatePackage -Framework 'slim'    | Should Be 'slim/slim-skeleton'
    }

    It "no distingue mayusculas ni espacios alrededor" {
        Get-ComposerCreatePackage -Framework '  Laravel ' | Should Be 'laravel/laravel'
    }

    It "un framework que no conoce da nulo (no se inventa un paquete)" {
        Get-ComposerCreatePackage -Framework 'django' | Should BeNullOrEmpty
    }
}

Describe "PHP: la consola del framework (artisan, bin/console; opcion 86)" {

    function Proyecto {
        param([string]$Nombre, [string[]]$Archivos = @(), [string[]]$Carpetas = @())
        $p = Join-Path $RaizTmp "consola-$Nombre"
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        foreach ($c in $Carpetas) { New-Item -ItemType Directory -Path (Join-Path $p $c) -Force | Out-Null }
        foreach ($a in $Archivos) { New-Item -ItemType Directory -Path (Split-Path -Parent (Join-Path $p $a)) -Force | Out-Null; [IO.File]::WriteAllText((Join-Path $p $a), '<?php') }
        return $p
    }
    # Ojo con el nombre: "Fw" es un alias de PowerShell (Format-Wide), y un alias
    # gana a una funcion.
    function Consola { param($P) $f = Get-PhpConsolaFramework -Proyecto $P; if ($f) { "$($f.Framework)|$($f.Script)" } else { 'ninguno' } }

    It "encuentra la consola de cada framework" {
        Consola (Proyecto 'laravel' -Archivos 'artisan') | Should Be 'Laravel|artisan'
        Consola (Proyecto 'symfony' -Archivos 'bin\console') | Should Be 'Symfony|bin\console'
        Consola (Proyecto 'ci4' -Archivos 'spark') | Should Be 'CodeIgniter 4|spark'
        Consola (Proyecto 'cake' -Archivos 'bin\cake', 'bin\cake.php') | Should Be 'CakePHP|bin\cake.php'
        Consola (Proyecto 'yii' -Archivos 'yii') | Should Be 'Yii 2|yii'
    }
    It "con varias, la primera (artisan); y nada que se le parezca sin serlo" {
        Consola (Proyecto 'dos' -Archivos 'artisan', 'bin\console') | Should Be 'Laravel|artisan'
        Consola (Proyecto 'carpeta' -Carpetas 'artisan', 'bin\console') | Should Be 'ninguno'
        Consola (Proyecto 'cake-bash' -Archivos 'bin\cake') | Should Be 'ninguno'
        Consola (Proyecto 'vacio') | Should Be 'ninguno'
    }

    Context "que es del kit y que es del framework" {
        function Op { param([string[]]$A) $r = Split-PhpConsolaArgs -Argumentos $A; "$($r.Path)|$($r.Version)|$($r.ConProxy)|$(@($r.Resto) -join ' ')|$($r.Error)" }

        It "las del kit al principio, en cualquier orden; lo demas, tal cual" {
            Op @('-Path', 'C:\p', '-Version', '8.3', '-ConProxy', 'migrate', '--seed', '-v') | Should Be 'C:\p|8.3|True|migrate --seed -v|'
            Op @('-ConProxy', '-path', 'C:\p', 'list') | Should Be 'C:\p||True|list|'
            Op @() | Should Be '||False||'
        }
        It "sin abreviaturas: el -v del framework no es -Version, ni -p es -Path" {
            Op @('-v', 'list') | Should Be '||False|-v list|'
            Op @('-p', 'x', 'migrate') | Should Be '||False|-p x migrate|'
        }
        It "solo al principio: despues del primer argumento del framework, todo es suyo" {
            Op @('migrate', '-Path', 'x', '-ConProxy') | Should Be '||False|migrate -Path x -ConProxy|'
        }
        It "-- corta (y no se pasa): para darle al framework algo que se llame igual" {
            Op @('-Path', 'C:\p', '--', '-Path', 'x') | Should Be 'C:\p||False|-Path x|'
        }
        It "una opcion del kit sin su valor es un error" {
            Op @('-Path') | Should Be '||False||Falta el valor de -Path.'
            Op @('-Version') | Should Match 'Falta el valor de -Version'
        }
    }

    It "lo que se escribe en el menu, partido como en la consola (con comillas para los espacios)" {
        (ConvertFrom-PhpConsolaTexto -Texto '  make:model "Factura Linea"  -m ') -join '|' | Should Be 'make:model|Factura Linea|-m'
        (ConvertFrom-PhpConsolaTexto -Texto 'migrate --seed --env=prod') -join '|' | Should Be 'migrate|--seed|--env=prod'
        @(ConvertFrom-PhpConsolaTexto -Texto '').Count | Should Be 0
    }

    It "el proxy a la app solo con -ConProxy, con NO_PROXY para localhost y sin pisar el del usuario" {
        $antes = $env:NO_PROXY
        try {
            $env:NO_PROXY = 'intranet.empresa'
            (Get-PhpConsolaEntorno -Proxy 'http://proxy.empresa:8080').Count | Should Be 0
            $e = Get-PhpConsolaEntorno -ConProxy -Proxy 'http://proxy.empresa:8080'
            "$($e['HTTP_PROXY'])|$($e['HTTPS_PROXY'])|$($e['NO_PROXY'])" | Should Be 'http://proxy.empresa:8080|http://proxy.empresa:8080|localhost,127.0.0.1,::1,intranet.empresa'
            (Get-PhpConsolaEntorno -ConProxy -Proxy '').Count | Should Be 0
        }
        finally { $env:NO_PROXY = $antes }
    }

    It "el comando: sin framework, o sin vendor, se dice antes de buscar PHP; y el -v no se lo come PowerShell" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Start-PhpConsole.ps1'
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path (Proyecto 'cmd-nada') -v 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match 'no hay consola de un framework'
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path (Proyecto 'cmd-sin-vendor' -Archivos 'artisan') migrate 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match 'Laravel no arranca sin sus dependencias'
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match 'Falta el valor de -Path'
    }
}

Describe "PHP: los scripts de Composer (opcion 87)" {

    $cj = @'
{
  "scripts": {
    "post-autoload-dump": "Illuminate\\Foundation\\ComposerScripts::postAutoloadDump",
    "test": "phpunit",
    "dev": ["Composer\\Config::disableProcessTimeout", "npx concurrently \"php artisan serve\" \"npm run dev\""],
    "post-install-cmd": "@php -r \"echo 1;\"",
    "lint": "php-cs-fixer fix --dry-run"
  },
  "scripts-descriptions": { "lint": "Revisa el estilo sin tocar nada" }
}
'@

    It "los scripts del proyecto primero (en su orden), con su descripcion o lo que lanzan; los eventos aparte" {
        $s = @(Get-ComposerScripts -Json $cj)
        ($s | ForEach-Object { "$($_.Nombre)=$($_.Evento)" }) -join ' ' | Should Be 'test=False dev=False lint=False post-autoload-dump=True post-install-cmd=True'
        ($s | Where-Object { $_.Nombre -eq 'lint' }).Descripcion | Should Be 'Revisa el estilo sin tocar nada'
        ($s | Where-Object { $_.Nombre -eq 'dev' }).Descripcion | Should Be 'Composer\Config::disableProcessTimeout && npx concurrently "php artisan serve" "npm run dev"'
    }
    It "sin scripts, o un composer.json que no se lee: ninguno" {
        @(Get-ComposerScripts -Json '{"require":{}}').Count | Should Be 0
        @(Get-ComposerScripts -Json '{ roto').Count | Should Be 0
        @(Get-ComposerScripts -Json '').Count | Should Be 0
        # Un script del proyecto que se llama casi como un evento no es un evento.
        (Get-ComposerScripts -Json '{"scripts":{"post-deploy":"x"}}').Evento | Should Be $false
    }

    # Con un NO_PROXY del usuario: la Feature 8 lo pisaba con solo localhost, y en
    # el trabajo lo de la intranet (un repositorio interno) se iba al proxy.
    It "el entorno de Composer: el del kit, y con proxy, NO_PROXY para localhost sin pisar el del usuario" {
        $antes = $env:NO_PROXY
        try {
            $env:NO_PROXY = 'satis.empresa.local'
            $e = Get-ComposerEntorno -PhpPath 'C:\k\Php\php-8.4' -Proxy 'http://proxy.empresa:8080'
            (@($e.Keys) -join ' ') | Should Be 'COMPOSER_HOME COMPOSER_CACHE_DIR COMPOSER_CAFILE HTTP_PROXY HTTPS_PROXY NO_PROXY'
            "$($e['COMPOSER_HOME'] -eq $ComposerHome)|$($e['COMPOSER_CAFILE'])|$($e['HTTPS_PROXY'])|$($e['NO_PROXY'])" |
                Should Be 'True|C:\k\Php\php-8.4\extras\ssl\cacert.pem|http://proxy.empresa:8080|localhost,127.0.0.1,::1,satis.empresa.local'
            (@((Get-ComposerEntorno -PhpPath 'C:\k\Php\php-8.4' -Proxy '').Keys) -join ' ') | Should Be 'COMPOSER_HOME COMPOSER_CACHE_DIR COMPOSER_CAFILE'
        }
        finally { $env:NO_PROXY = $antes }
    }
    It "el proxy se monta en un solo sitio (Get-PhpProxyVariables)" {
        # Todas las partes de lib\php (lib\Php.ps1 solo las carga).
        $partes = @(Get-ChildItem -LiteralPath (Join-Path $KitRoot 'lib\php') -Filter *.ps1)
        $partes.Count | Should BeGreaterThan 5
        $t = ($partes | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join "`n"
        ([regex]::Matches($t, "\['NO_PROXY'\]\s*=")).Count | Should Be 1
        ([regex]::Matches($t, "\['HTTPS_PROXY'\]\s*=")).Count | Should Be 1
        foreach ($f in 'Get-ComposerProxyLines', 'Get-PhpConsolaEntorno', 'Get-ComposerEntorno') {
            $cuerpo = [regex]::Match($t, "(?s)function $f \{.*?\r\n\}").Value
            $cuerpo | Should Match 'Get-PhpProxyVariables -Proxy \$Proxy'
        }
    }
    It "preparar (82) y revisar (83) llaman a Composer con el mismo entorno" {
        foreach ($n in 'Start-PhpProject.ps1', 'Start-PhpCheck.ps1', 'Start-PhpScript.ps1') {
            (Get-Content -LiteralPath (Resolve-KitScript -Nombre $n) -Raw) | Should Match 'Get-ComposerEntorno -PhpPath'
        }
    }

    It "como se lanza: run-script sin el limite de 5 minutos, desde el proyecto, y lo del script detras de --" {
        (Get-ComposerScriptArgs -Phar 'C:\k\composer.phar' -Carpeta 'C:\mis proy\app' -Nombre 'dev') -join '|' |
            Should Be 'C:\k\composer.phar|run-script|--timeout=0|--working-dir=C:\mis proy\app|dev'
        (Get-ComposerScriptArgs -Phar 'c.phar' -Carpeta 'C:\p' -Nombre 'test' -Argumentos @('--filter=Factura', '-v')) -join '|' |
            Should Be 'c.phar|run-script|--timeout=0|--working-dir=C:\p|test|--|--filter=Factura|-v'
    }

    Context "el comando, sin llegar a PHP" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Start-PhpScript.ps1'
        $p = Join-Path $RaizTmp 'scripts-cmd'
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $p 'composer.json'), $cj)

        It "sin nombre: la lista (no hace falta PHP) y sale con 0" {
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $o | Should Match 'lint\s+Revisa el estilo sin tocar nada'
            $o | Should Match '(?s)Los que Composer lanza solo.*post-autoload-dump'
        }
        It "un nombre que no esta (con mayusculas distintas tampoco): lo dice, ensena la lista y sale con 1" {
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p Test 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match "No hay ningun script 'Test'"
            $o | Should Match 'Scripts del composer\.json'
        }
        It "sin composer.json, o sin scripts" {
            $sin = Join-Path $RaizTmp 'scripts-sin'
            New-Item -ItemType Directory -Path $sin -Force | Out-Null
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $sin 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match 'No hay composer\.json'
            [IO.File]::WriteAllText((Join-Path $sin 'composer.json'), '{"require":{}}')
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $sin 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $o | Should Match 'no tiene scripts'
        }
    }
}

Describe "PHP: la Node del kit en el PATH (81, 86 y 87)" {

    . (Join-Path $PSScriptRoot 'Helpers.ps1')
    $WorkspaceRoot = Join-Path $RaizTmp 'ws-node'
    $n20 = New-NodeDePrueba -Workspace $WorkspaceRoot -Version '20.11.1'
    $n22 = New-NodeDePrueba -Workspace $WorkspaceRoot -Version '22.5.0'
    # La CA de la empresa, falsa: la de verdad vive en %LOCALAPPDATA%.
    $CorpCaPem = Join-Path $RaizTmp 'node-ca.pem'
    [IO.File]::WriteAllText($CorpCaPem, 'CA')
    $sistema = Join-Path $env:SystemRoot 'System32'
    $antes = @{ Path = $env:Path; Ca = $env:NODE_EXTRA_CA_CERTS }
    AfterEach { $env:Path = $antes.Path; $env:NODE_EXTRA_CA_CERTS = $antes.Ca }

    function NuevoProyecto {
        param([hashtable]$Archivos = @{})
        $d = Join-Path $RaizTmp ('node-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Path $d -Force | Out-Null
        foreach ($k in $Archivos.Keys) { [IO.File]::WriteAllText((Join-Path $d $k), $Archivos[$k]) }
        return $d
    }
    # Lo que devuelve (la carpeta) y lo que dice, por separado.
    function Pon {
        param([string]$P)
        $s = @(Add-KitNodeAlPath -Proyecto $P 6>&1)
        [PSCustomObject]@{ Carpeta = @($s | Where-Object { $_ -is [string] })[0]; Texto = (@($s | Where-Object { $_ -isnot [string] }) | Out-String).Trim() }
    }

    It "sin node en el PATH: pone delante la que pide el proyecto, con la CA de la empresa, y lo dice" {
        $env:Path = $sistema; $env:NODE_EXTRA_CA_CERTS = $null
        $r = Pon (NuevoProyecto @{ '.nvmrc' = '20' })
        $r.Carpeta | Should Be $n20
        ($env:Path -split ';') -join '|' | Should Be "$n20|$sistema"
        $env:NODE_EXTRA_CA_CERTS | Should Be $CorpCaPem
        $r.Texto | Should Be 'Node del kit en el PATH: node-20 (para npm y npx).'
        # Y lo que se lance desde aqui la encuentra.
        (& cmd.exe /c 'node --version') | Should Be 'v20.11.1'
    }
    It "sin proyecto (el shell, 81): la mas alta" {
        $env:Path = $sistema
        (Pon '').Carpeta | Should Be $n22
    }
    It "con un node ya en el PATH (aunque vaya entre comillas) no toca nada: manda el del usuario" {
        $env:Path = "$sistema;`"$n22`""
        $r = Pon (NuevoProyecto @{ '.nvmrc' = '20' })
        $r.Carpeta | Should BeNullOrEmpty
        $env:Path | Should Be "$sistema;`"$n22`""
        $r.Texto | Should Be ''
    }
    It "si la que pide no esta, pone la mas alta y avisa de como instalarla" {
        $env:Path = $sistema
        $r = Pon (NuevoProyecto @{ '.nvmrc' = '18' })
        $r.Carpeta | Should Be $n22
        $r.Texto | Should Match "node-22; \.nvmrc pide Node '18' y esa no esta\."
        $r.Texto | Should Match 'Setup-NodeEnv\.bat -NodeVersion 18'
        # La de antes ya la dejo en el PATH: sin quitarla, esta no haria nada.
        $env:Path = $sistema
        $r = Pon (NuevoProyecto @{ 'package.json' = '{ "engines": { "node": ">=24" } }' })
        $r.Texto | Should Match "package\.json \(engines\) pide Node '>=24' y ninguna del kit encaja\."
    }
    It "no pisa una NODE_EXTRA_CA_CERTS que ya hubiera" {
        $env:Path = $sistema; $env:NODE_EXTRA_CA_CERTS = 'C:\mia.pem'
        Pon '' | Out-Null
        $env:NODE_EXTRA_CA_CERTS | Should Be 'C:\mia.pem'
    }
    It "sin Node en el kit: con package.json lo avisa; sin el, nada; y el PATH como estaba" {
        $WorkspaceRoot = Join-Path $RaizTmp 'ws-sin-node'
        $env:Path = $sistema
        $r = Pon (NuevoProyecto @{ 'package.json' = '{}' })
        $r.Carpeta | Should BeNullOrEmpty
        $r.Texto | Should Match 'tiene package\.json y no hay Node'
        (Pon (NuevoProyecto @{ 'composer.json' = '{}' })).Texto | Should Be ''
        $env:Path | Should Be $sistema
    }
    It "81, 86 y 87 la ponen antes de lanzar (86 y 87, la del proyecto)" {
        foreach ($c in @(
            @{ S = 'Start-PhpEnv.ps1';     Lanza = 'Start-Process cmd';              Llamada = 'Add-KitNodeAlPath' },
            @{ S = 'Start-PhpConsole.ps1'; Lanza = '& $phpExe $fw.Script';           Llamada = 'Add-KitNodeAlPath -Proyecto $carpeta' },
            @{ S = 'Start-PhpScript.ps1';  Lanza = '& $phpExe @(Get-ComposerScript'; Llamada = 'Add-KitNodeAlPath -Proyecto $carpeta' })) {
            $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre $c.S) -Raw
            $i = $t.IndexOf($c.Llamada)
            "$($c.S) $($i -gt 0 -and $i -lt $t.IndexOf($c.Lanza))" | Should Be "$($c.S) True"
        }
    }
    $env:Path = $antes.Path; $env:NODE_EXTRA_CA_CERTS = $antes.Ca
}

Describe "PHP: el registro del proyecto en vivo (92)" {

    function ProyectoLog {
        param([string]$Consola, [hashtable]$Logs = @{})
        $p = Join-Path $RaizTmp ('log-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Path (Split-Path -Parent (Join-Path $p $Consola)) -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $p $Consola), '<?php')
        $i = 0
        foreach ($k in $Logs.Keys | Sort-Object) {
            $f = Join-Path $p $k
            New-Item -ItemType Directory -Path (Split-Path -Parent $f) -Force | Out-Null
            [IO.File]::WriteAllText($f, $Logs[$k])
            # El orden de los nombres es el de escritura: el ultimo, el mas reciente.
            (Get-Item -LiteralPath $f).LastWriteTimeUtc = [datetime]::UtcNow.AddMinutes(-10 + $i); $i++
        }
        return $p
    }

    It "el registro de cada framework: el .log escrito el ultimo; si aun no hay, el que se espera" {
        $p = ProyectoLog 'artisan' @{ 'storage\logs\laravel-2026-12-10.log' = 'a'; 'storage\logs\laravel-2026-12-11.log' = 'b' }
        $r = Get-PhpLogArchivo -Proyecto $p
        "$($r.Framework)|$(Split-Path -Leaf $r.Ruta)|$($r.Existe)" | Should Be 'Laravel|laravel-2026-12-11.log|True'
        "$(Split-Path -Leaf (Get-PhpLogArchivo -Proyecto (ProyectoLog 'bin\console' @{ 'var\log\dev.log' = 'x' })).Ruta)" | Should Be 'dev.log'
        $r = Get-PhpLogArchivo -Proyecto (ProyectoLog 'artisan')
        "$(Split-Path -Leaf $r.Ruta)|$($r.Existe)" | Should Be 'laravel.log|False'
        (Split-Path -Leaf (Get-PhpLogArchivo -Proyecto (ProyectoLog 'spark')).Ruta) | Should Be ('log-' + (Get-Date).ToString('yyyy-MM-dd') + '.log')
        $sin = Join-Path $RaizTmp 'log-sin-framework'; New-Item -ItemType Directory -Path $sin -Force | Out-Null
        Get-PhpLogArchivo -Proyecto $sin | Should BeNullOrEmpty
    }

    It "el nivel de cada formato; la traza de una excepcion no empieza entrada" {
        $casos = [ordered]@{
            '[2026-12-11 10:23:45] local.ERROR: Undefined variable $x {"exception":"[object] (ErrorException(code: 0): ...'   = 'error'
            '[2026-12-11T10:23:45.123456+01:00] request.WARNING: Deprecated: algo'                                        = 'warning'
            '[2026-12-11 10:23:45] production.INFO: Usuario 7 entro'                                                       = 'info'
            'CRITICAL - 2026-12-11 10:23:45 --> Error: Call to undefined function x()'                                   = 'critical'
            '2026-12-11 10:23:45 notice: algo'                                                                             = 'notice'
            '2026-12-11 10:23:45 [127.0.0.1][-][-][error][yii\base\ErrorException:8] Undefined index'                      = 'error'
            '2026-12-11 10:23:45 [127.0.0.1][5][abc][trace][yii\base\Application::bootstrap] Bootstrap'                    = 'debug'
            '[stacktrace]'                                                                                                  = ''
            '#0 C:\proyectos\tienda\vendor\laravel\framework\src\Illuminate\Foundation\Bootstrap\HandleExceptions.php(255): x' = ''
            '"} '                                                                                                           = ''
        }
        foreach ($k in $casos.Keys) { "$k => $(Get-PhpLogNivel -Linea $k)" | Should Be "$k => $($casos[$k])" }
    }

    # Una excepcion de Laravel tal cual, con su traza (3 de vendor, una del
    # proyecto, 2 de vendor), y una linea de info detras.
    $laravel = @(
        '[2026-12-11 10:23:45] local.ERROR: Division by zero {"exception":"[object] (DivisionByZeroError(code: 0): Division by zero at C:\\tienda\\app\\Http\\Controllers\\Caja.php:42)'
        '[stacktrace]'
        '#0 C:\tienda\vendor\laravel\framework\src\Illuminate\Routing\Controller.php(54): x'
        '#1 C:\tienda\vendor\laravel\framework\src\Illuminate\Routing\ControllerDispatcher.php(43): x'
        '#2 C:\tienda\vendor\laravel\framework\src\Illuminate\Routing\Route.php(260): x'
        '#3 C:\tienda\app\Http\Middleware\Caja.php(18): x'
        '#4 C:\tienda\vendor\laravel\framework\src\Illuminate\Pipeline\Pipeline.php(180): x'
        '#5 C:/tienda/vendor/laravel/framework/src/Illuminate/Pipeline/Pipeline.php(119): x'
        '"} '
        '[2026-12-11 10:23:46] local.INFO: Pedido 42 guardado'
    )
    function Ver { param([string[]]$L, [string]$Min = 'debug', [switch]$Completo, $Estado = (New-PhpLogEstado))
        @(ConvertTo-PhpLogSalida -Lineas $L -Estado $Estado -NivelMinimo $Min -Completo:$Completo) | ForEach-Object { "$($_.Color)|$($_.Texto)" } }

    It "colores por nivel, y de la traza lo de vendor\ en una linea (lo del proyecto, entero)" {
        $s = @(Ver $laravel)
        $s[0] | Should Match '^Red\|\[2026-12-11 10:23:45\] local\.ERROR'
        $s[1] | Should Be 'DarkRed|[stacktrace]'
        $s[2] | Should Be 'DarkGray|        ... 3 linea(s) de vendor\'
        $s[3] | Should Be 'DarkRed|#3 C:\tienda\app\Http\Middleware\Caja.php(18): x'
        $s[4] | Should Be 'DarkGray|        ... 2 linea(s) de vendor\'
        $s[5] | Should Be 'DarkRed|"} '
        $s[6] | Should Be 'Gray|[2026-12-11 10:23:46] local.INFO: Pedido 42 guardado'
        $s.Count | Should Be 7
        @(Ver $laravel -Completo).Count | Should Be 10
    }
    It "con un nivel minimo, lo de debajo no sale, ni su traza" {
        $s = @(Ver @('[2026-12-11 10:00:00] local.DEBUG: consulta', '  SELECT * FROM x', '[2026-12-11 10:00:01] local.WARNING: lento', '  1200 ms') -Min 'warning')
        ($s -join ' / ') | Should Be 'Yellow|[2026-12-11 10:00:01] local.WARNING: lento / DarkGray|  1200 ms'
        # Empezar a mirar a mitad de una entrada: sin saber su nivel, con minimo no sale.
        @(Ver @('#7 C:\tienda\app\x.php(1): y') -Min 'warning').Count | Should Be 0
    }
    It "una entrada partida entre dos lecturas sigue siendo la misma" {
        $e = New-PhpLogEstado
        $a = @(Ver $laravel[0..3] -Estado $e)
        $b = @(Ver $laravel[4..9] -Estado $e)
        # El resumen de vendor se suelta al final de cada lectura, para no retener lineas.
        ($a + $b)[0] | Should Match '^Red\|'
        ($b | Where-Object { $_ -like 'DarkRed|#3*' }).Count | Should Be 1
    }

    It "las ultimas lineas sin leer el archivo entero, aunque pase de un trozo" {
        $f = Join-Path $RaizTmp 'log-final\grande.log'
        New-Item -ItemType Directory -Path (Split-Path -Parent $f) -Force | Out-Null
        $sb = New-Object System.Text.StringBuilder
        for ($i = 1; $i -le 3000; $i++) { [void]$sb.Append("[2026-12-11 10:00:00] local.INFO: linea $i con relleno para que pese mas de un trozo de 64 KB`n") }
        [IO.File]::WriteAllText($f, $sb.ToString())
        (Get-Item -LiteralPath $f).Length | Should BeGreaterThan 200000
        $u = @(Read-PhpLogFinal -Ruta $f -Lineas 3)
        ($u | ForEach-Object { ($_ -split 'linea ')[1].Split(' ')[0] }) -join ',' | Should Be '2998,2999,3000'
        # Mil lineas no caben en un trozo de 64 KB: hay que leer hacia atras mas de uno.
        $mil = @(Read-PhpLogFinal -Ruta $f -Lineas 1000)
        "$($mil.Count)|$(($mil[0] -split 'linea ')[1].Split(' ')[0])" | Should Be '1000|2001'
        [IO.File]::WriteAllText($f, "uno`r`ndos`r`ntres sin salto")
        (@(Read-PhpLogFinal -Ruta $f -Lineas 2)) -join '|' | Should Be 'dos|tres sin salto'
        @(Read-PhpLogFinal -Ruta $f -Lineas 0).Count | Should Be 0
    }

    Context "el comando de verdad" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Start-PhpLog.ps1'

        It "-SinSeguir: las ultimas lineas y termina; sin framework, lo dice" {
            $p = ProyectoLog 'artisan' @{ 'storage\logs\laravel.log' = (($laravel -join "`n") + "`n") }
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -SinSeguir 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $o | Should Match 'Registro de Laravel: .*laravel\.log'
            $o | Should Match 'Division by zero'
            $o | Should Match '\.\.\. 3 linea\(s\) de vendor'
            $sin = Join-Path $RaizTmp 'log-cmd-sin'; New-Item -ItemType Directory -Path $sin -Force | Out-Null
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $sin -SinSeguir 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match 'no hay un framework con registro conocido'
        }

        # En otro proceso, como en el menu: se escribe en el registro mientras
        # mira, y despues empieza el archivo de otro dia.
        It "sigue lo que llega, y pasa solo al archivo del dia siguiente" {
            $p = ProyectoLog 'artisan' @{ 'storage\logs\laravel-2026-12-11.log' = "[2026-12-11 09:00:00] local.INFO: de antes`n" }
            $dia1 = Join-Path $p 'storage\logs\laravel-2026-12-11.log'
            $salida = Join-Path $RaizTmp ('log-salida-' + [Guid]::NewGuid().ToString('N').Substring(0, 6) + '.txt')
            $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', "`"$s`"", '-Path', "`"$p`"", '-Lineas', '0') -RedirectStandardOutput $salida -WindowStyle Hidden -PassThru
            try {
                Start-Sleep -Seconds 4
                [IO.File]::AppendAllText($dia1, "[2026-12-11 23:59:58] local.ERROR: algo fallo al cerrar caja`n")
                # Una linea que llega en dos veces (a medio escribir): sale entera.
                [IO.File]::AppendAllText($dia1, '[2026-12-11 23:59:59] local.WARNING: partida ')
                Start-Sleep -Seconds 2
                [IO.File]::AppendAllText($dia1, "en dos`n")
                Start-Sleep -Seconds 2
                $dia2 = Join-Path $p 'storage\logs\laravel-2026-12-12.log'
                [IO.File]::WriteAllText($dia2, "[2026-12-12 00:00:01] local.WARNING: dia nuevo`n")
                Start-Sleep -Seconds 7
            }
            finally { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue; $proc.WaitForExit(5000) | Out-Null }
            $o = [IO.File]::ReadAllText($salida)
            $o | Should Not Match 'de antes'
            $o | Should Match 'algo fallo al cerrar caja'
            $o | Should Match 'local\.WARNING: partida en dos'
            $o | Should Match 'Ahora en laravel-2026-12-12\.log'
            $o | Should Match 'dia nuevo'
        }
    }
}

# Como en las demas pruebas: la carpeta temporal se va al terminar. Sin esto se
# quedaba en %TEMP% una por ejecucion (250 en ocho meses, con las mutaciones).
Remove-Item -LiteralPath $RaizTmp -Recurse -Force -ErrorAction SilentlyContinue
