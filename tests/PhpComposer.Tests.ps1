#Requires -Version 5.1
<#
    Pruebas de lib\Php.ps1: Composer. Lo que pide un composer.json (y el lector de
    JSON), su proxy y su cache, composer outdated y audit, las credenciales de los
    repositorios privados y probarlos (98), e instalar con una copia de paquetes (82).

    Las demas de PHP, en los otros tests\Php*.Tests.ps1 (partidas por temas: con
    Run-Tests -Paralelo cada una va en su proceso); lo que comparten, en
    tests\Php.Comun.ps1.
#>

$RaizTmp = Join-Path ([IO.Path]::GetTempPath()) ("php-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $RaizTmp -Force | Out-Null
. (Join-Path $PSScriptRoot "Php.Comun.ps1")

Describe "PHP: las extensiones que pide un composer.json" {

    # Un composer.json tipico: "php" y paquetes vendor/paquete (que NO son
    # extensiones) mezclados con las claves "ext-*" de require y require-dev.
    $json = @'
{
    "name": "acme/demo",
    "require": {
        "php": ">=8.1",
        "ext-intl": "*",
        "ext-GD": "*",
        "monolog/monolog": "^3.0"
    },
    "require-dev": {
        "ext-xdebug": "*",
        "phpunit/phpunit": "^10"
    }
}
'@

    It "saca solo las ext-*, sin el prefijo, en minusculas y de las dos secciones" {
        $ext = Get-ComposerRequiredExtensions -Json $json
        $ext -contains 'intl'            | Should Be $true
        $ext -contains 'gd'              | Should Be $true     # ext-GD -> gd
        $ext -contains 'xdebug'          | Should Be $true     # de require-dev
        $ext -contains 'php'             | Should Be $false    # no es una extension
        $ext -contains 'monolog/monolog' | Should Be $false    # es un paquete
        @($ext).Count                    | Should Be 3
    }

    It "sin ext-* no devuelve ninguna" {
        @(Get-ComposerRequiredExtensions -Json '{ "require": { "php": ">=8.1" } }').Count | Should Be 0
    }

    It "si el composer.json no es JSON valido devuelve nulo (no se confunde con 'ninguna')" {
        Get-ComposerRequiredExtensions -Json 'esto no es json {' | Should Be $null
    }

    It "se cruza con lo activo para saber que falta de verdad" {
        $necesita = Get-ComposerRequiredExtensions -Json $json          # intl, gd, xdebug
        $activas  = @('core', 'intl', 'curl')                           # falta gd y xdebug
        $faltan   = Get-PhpMissingExtensions -Activas $activas -Necesita $necesita
        $faltan -contains 'gd'     | Should Be $true
        $faltan -contains 'xdebug' | Should Be $true
        $faltan -contains 'intl'   | Should Be $false
        @($faltan).Count           | Should Be 2
    }
}

Describe "PHP: el proxy de Composer en el shell" {

    It "pone HTTP_PROXY y HTTPS_PROXY con usuario y clave en la URL (y NO_PROXY)" {
        $l = Get-ComposerProxyLines -Proxy "http://kituser:cl4ve@proxy.empresa:8080"
        @($l).Count | Should Be 4
        ($l -join "`n") | Should Match 'HTTP_PROXY=http://kituser:cl4ve@proxy\.empresa:8080'
        ($l -join "`n") | Should Match 'HTTPS_PROXY=http://kituser:cl4ve@proxy\.empresa:8080'
    }

    It "una clave con @ o : va escapada para no partir la direccion" {
        # El proxy guardado ya viene escapado; se desescapa y se vuelve a escapar.
        # En el .bat el % va duplicado, para que cmd no se lo coma.
        $l = Get-ComposerProxyLines -Proxy "http://u:P%40ss%3A1@proxy:8080"
        ($l -join "`n") | Should Match ([regex]::Escape('u:P%%40ss%%3A1@proxy:8080'))
    }

    # La prueba que importa: lo que ve cmd al ejecutar el .bat. Una cuenta de
    # dominio (DOMINIO\usuario -> %5C) y una clave con @ (-> %40): sin escapar el %,
    # cmd leia %5 y %4 como argumentos del script y al proxy le llegaba
    # "dominioCusuario:P0ss" (un 407 en la red del trabajo).
    It "cmd ve la URL del proxy intacta, con cuenta de dominio y clave con @" {
        $dir = Join-Path $RaizTmp 'proxy-cmd'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $bat = Join-Path $dir 'p.bat'
        $l = Get-ComposerProxyLines -Proxy 'http://dominio%5Cusuario:P%40ss@proxy.empresa:8080'
        [IO.File]::WriteAllText($bat, ((@('@echo off') + $l + @('echo [%HTTP_PROXY%]', 'echo [%HTTPS_PROXY%]')) -join "`r`n"), (New-Object System.Text.ASCIIEncoding))
        $out = @(& cmd /c "`"$bat`"")
        $out[0] | Should Be '[http://dominio%5Cusuario:P%40ss@proxy.empresa:8080]'
        $out[1] | Should Be '[http://dominio%5Cusuario:P%40ss@proxy.empresa:8080]'
    }

    # El NO_PROXY del shell, tambien por cmd: lo de esta maquina, y lo que el
    # usuario ya tenga al abrirlo (sin pisarlo).
    It "cmd pone NO_PROXY con lo de esta maquina, y le suma el que ya hubiera" {
        $dir = Join-Path $RaizTmp 'proxy-cmd-no'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        # El NO_PROXY de cuando se genera el shell NO se queda escrito en el: vale
        # el de cuando se abre.
        $antes = $env:NO_PROXY
        try { $env:NO_PROXY = 'de.cuando.se.genera'; $l = Get-ComposerProxyLines -Proxy 'http://proxy.empresa:8080' }
        finally { $env:NO_PROXY = $antes }
        foreach ($caso in @(@('set "NO_PROXY="', '[localhost,127.0.0.1,::1]'), @('set "NO_PROXY=intranet.empresa,*.local"', '[localhost,127.0.0.1,::1,intranet.empresa,*.local]'))) {
            $bat = Join-Path $dir 'n.bat'
            [IO.File]::WriteAllText($bat, ((@('@echo off', $caso[0]) + $l + @('echo [%NO_PROXY%]')) -join "`r`n"), (New-Object System.Text.ASCIIEncoding))
            @(& cmd /c "`"$bat`"")[0] | Should Be $caso[1]
        }
    }

    It "las variables del proxy, en un solo sitio: lo del usuario se suma, no se pisa" {
        $v = Get-PhpProxyVariables -Proxy 'http://proxy.empresa:8080' -NoProxyActual ' intranet.empresa, localhost ,*.local,'
        (@($v.Keys) -join ' ') | Should Be 'HTTP_PROXY HTTPS_PROXY NO_PROXY'
        "$($v['HTTP_PROXY'])|$($v['HTTPS_PROXY'])|$($v['NO_PROXY'])" | Should Be 'http://proxy.empresa:8080|http://proxy.empresa:8080|localhost,127.0.0.1,::1,intranet.empresa,*.local'
        (Get-PhpProxyVariables -Proxy 'http://proxy.empresa:8080' -NoProxyActual '')['NO_PROXY'] | Should Be 'localhost,127.0.0.1,::1'
        (Get-PhpProxyVariables -Proxy '' -NoProxyActual 'intranet.empresa').Count | Should Be 0
    }

    It "sin credenciales, la direccion va limpia y sin arroba" {
        $l = Get-ComposerProxyLines -Proxy "http://proxy.empresa:8080"
        ($l -join "`n") | Should Match 'HTTPS_PROXY=http://proxy\.empresa:8080'
        ($l -join "`n") | Should Not Match '@'
    }

    It "sin proxy no escribe ninguna variable" {
        @(Get-ComposerProxyLines -Proxy '').Count   | Should Be 0
        @(Get-ComposerProxyLines -Proxy $null).Count | Should Be 0
    }

    It "el shell lleva el proxy cuando lo hay, y no cuando no" {
        $php = Join-Path $RaizTmp 'php-shell-proxy'
        New-Item -ItemType Directory -Path $php -Force | Out-Null

        Mock Resolve-DownloadProxy { 'http://proxy.empresa:8080' }
        $f = Write-PhpShell -PhpPath $php -Version '8.4'
        (Get-Content -LiteralPath $f -Raw) | Should Match 'HTTPS_PROXY=http://proxy\.empresa:8080'

        Mock Resolve-DownloadProxy { $null }
        $f2 = Write-PhpShell -PhpPath $php -Version '8.4'
        (Get-Content -LiteralPath $f2 -Raw) | Should Not Match 'HTTP_PROXY'
    }
}

Describe "PHP: dependencias con version nueva (composer outdated)" {

    $json = @'
{
    "installed": [
        { "name": "monolog/monolog", "version": "3.5.0", "latest": "3.7.0", "latest-status": "semver-safe-update" },
        { "name": "phpunit/phpunit", "version": "10.5.0", "latest": "11.0.0", "latest-status": "update-possible" }
    ]
}
'@

    It "saca nombre, version actual y ultima de cada paquete del JSON" {
        $o = @(Get-ComposerOutdated -Json $json)
        $o.Count | Should Be 2
        $o[0].Nombre | Should Be 'monolog/monolog'
        $o[0].Actual | Should Be '3.5.0'
        $o[0].Ultima | Should Be '3.7.0'
        ($o | Where-Object { $_.Nombre -eq 'phpunit/phpunit' }).Ultima | Should Be '11.0.0'
    }

    It "sin nada que actualizar (o JSON ilegible) devuelve lista vacia" {
        @(Get-ComposerOutdated -Json '{ "installed": [] }').Count | Should Be 0
        @(Get-ComposerOutdated -Json 'no es json').Count | Should Be 0
        @(Get-ComposerOutdated -Json '').Count | Should Be 0
    }

    # La salida llega con la de errores mezclada: un aviso de Composer delante
    # o detras rompia el JSON, y se perdia todo.
    It "con un aviso de Composer delante y detras, el JSON se lee igual" {
        $sucio = "Composer is operating slower than normal because you have Xdebug enabled.`r`n$json`r`nA new version of Composer is available."
        @(Get-ComposerOutdated -Json $sucio).Count | Should Be 2
        (ConvertFrom-ComposerJsonSalida -Texto 'sin json por ningun lado') | Should BeNullOrEmpty
        (ConvertFrom-ComposerJsonSalida -Texto "{`n roto") | Should BeNullOrEmpty
    }
}

Describe "PHP: vulnerabilidades conocidas en las dependencias (composer audit, 83)" {

    # Como lo escribe "composer audit --format=json": una lista de avisos por
    # paquete, y los abandonados con su sustituto (o null).
    $auditJson = @'
{
    "advisories": {
        "symfony/http-kernel": [
            { "advisoryId": "PKSA-1", "packageName": "symfony/http-kernel", "affectedVersions": ">=6.0.0,<6.4.1", "title": "Cache poisoning in HttpCache", "cve": "CVE-2024-0001", "link": "https://symfony.com/cve-2024-0001" },
            { "advisoryId": "PKSA-2", "packageName": "symfony/http-kernel", "affectedVersions": "<6.3.8", "title": "CVE-2023-9999: Open redirect", "cve": "CVE-2023-9999", "link": "https://symfony.com/cve-2023-9999" }
        ],
        "guzzlehttp/psr7": [
            { "advisoryId": "PKSA-3", "packageName": "guzzlehttp/psr7", "affectedVersions": "<2.4.5", "title": "Improper header validation", "cve": null, "link": "https://github.com/advisories/GHSA-x" }
        ]
    },
    "abandoned": { "swiftmailer/swiftmailer": "symfony/mailer", "fzaninotto/faker": null }
}
'@

    It "lee los avisos de cada paquete y los abandonados" {
        $a = Get-ComposerAudit -Salida $auditJson
        $a.Ok | Should Be $true
        @($a.Avisos).Count | Should Be 3
        (@($a.Avisos | ForEach-Object { $_.Paquete } | Sort-Object -Unique) -join ',') | Should Be 'guzzlehttp/psr7,symfony/http-kernel'
        $k = @($a.Avisos | Where-Object { $_.Cve -eq 'CVE-2024-0001' })[0]
        "$($k.Titulo)|$($k.Afectadas)|$($k.Enlace)" | Should Be 'Cache poisoning in HttpCache|>=6.0.0,<6.4.1|https://symfony.com/cve-2024-0001'
        (@($a.Abandonados | ForEach-Object { "$($_.Paquete)=$($_.Sustituto)" } | Sort-Object) -join ' ') | Should Be 'fzaninotto/faker= swiftmailer/swiftmailer=symfony/mailer'
    }

    It "sin ninguno (listas vacias), con avisos como objeto, o sin poder leerlo" {
        $v = Get-ComposerAudit -Salida '{ "advisories": [], "abandoned": [] }'
        "$($v.Ok)|$(@($v.Avisos).Count)|$(@($v.Abandonados).Count)" | Should Be 'True|0|0'
        # Alguna version los escribe como objeto con claves "0", "1"...
        $o = Get-ComposerAudit -Salida '{ "advisories": { "a/b": { "0": { "title": "T", "cve": "CVE-1", "affectedVersions": "<1", "link": "L" } } } }'
        "$(@($o.Avisos).Count)|$($o.Avisos[0].Paquete)|$($o.Avisos[0].Titulo)" | Should Be '1|a/b|T'
        (Get-ComposerAudit -Salida 'curl error 6: Could not resolve host: repo.packagist.org').Ok | Should Be $false
    }

    Context "lo que se dice, y lo que cuenta como problema" {
        $script:Dicho = @()
        Mock Write-Host { $script:Dicho += "$Object" }

        It "cuenta los paquetes vulnerables (no los avisos), y los abandonados no cuentan" {
            $script:Dicho = @()
            Write-ComposerAudit -Resultado (Get-ComposerAudit -Salida $auditJson) | Should Be 2
            $t = $script:Dicho -join "`n"
            $t | Should Match '2 paquete\(s\) con vulnerabilidades conocidas'
            $t | Should Match 'symfony/http-kernel: Cache poisoning in HttpCache \(CVE-2024-0001\)'
            # El CVE que ya va en el titulo no se repite.
            $t | Should Match 'symfony/http-kernel: CVE-2023-9999: Open redirect\n'
            $t | Should Match 'composer update guzzlehttp/psr7 symfony/http-kernel'
            $t | Should Match 'Abandonado \(ya no se mantiene\): swiftmailer/swiftmailer; el sustituto es symfony/mailer'
        }

        It "sin ninguna, lo dice; y si no se pudo consultar, tampoco es un problema del proyecto" {
            $script:Dicho = @()
            Write-ComposerAudit -Resultado (Get-ComposerAudit -Salida '{ "advisories": [] }') | Should Be 0
            ($script:Dicho -join ' ') | Should Match 'Ninguna vulnerabilidad conocida'
            $script:Dicho = @()
            $sinRed = Get-ComposerAudit -Salida 'curl error 6: Could not resolve host'
            $sinRed | Add-Member -NotePropertyName Salida -NotePropertyValue 'curl error 6: Could not resolve host'
            Write-ComposerAudit -Resultado $sinRed | Should Be 0
            ($script:Dicho -join ' ') | Should Match 'No se pudo consultar.*Could not resolve host'
        }
    }

    It "la 83 con -Audit: sin composer.lock lo dice, y cada paquete vulnerable cuenta como problema" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpCheck.ps1') -Raw
        $t | Should Match "if \(-not \(Test-Path -LiteralPath \(Join-Path \`$carpeta 'composer\.lock'\)\)\)"
        $t | Should Match '\$problemas \+= Write-ComposerAudit -Resultado \(Invoke-ComposerAudit -Php \$exe -Phar \$phar -Carpeta \$carpeta\)'
    }

    Context "como se llama a Composer" {
        # Un php.exe de mentira: apunta con que argumentos lo llamaron, escribe
        # un aviso por la salida de errores y el JSON por la normal, como Composer.
        $exe = Join-Path $RaizTmp 'php-audit\php.exe'
        New-Item -ItemType Directory -Path (Split-Path -Parent $exe) -Force | Out-Null
        if (-not (Test-Path -LiteralPath $exe)) {
            Add-Type -OutputAssembly $exe -OutputType ConsoleApplication -TypeDefinition @'
public static class PhpAudit { public static int Main(string[] a) {
    System.IO.File.WriteAllText(System.Environment.GetEnvironmentVariable("PHP_AUDIT_ARGS"), string.Join("|", a));
    System.Console.Error.WriteLine("Composer is operating slower than normal because you have Xdebug enabled.");
    System.Console.WriteLine("{ \"advisories\": { \"a/b\": [ { \"title\": \"T\", \"cve\": \"CVE-1\", \"affectedVersions\": \"<1\", \"link\": \"L\" } ] } }");
    return 1; } }
'@
        }
        $argsArch = Join-Path $RaizTmp 'php-audit\args.txt'

        It "sobre el composer.lock (--locked), en JSON, desde la carpeta del proyecto; y el aviso no estorba" {
            $env:PHP_AUDIT_ARGS = $argsArch
            try { $r = Invoke-ComposerAudit -Php $exe -Phar 'C:\k\composer.phar' -Carpeta 'C:\mis proy\app' }
            finally { Remove-Item Env:\PHP_AUDIT_ARGS -ErrorAction SilentlyContinue }
            [IO.File]::ReadAllText($argsArch) | Should Be 'C:\k\composer.phar|audit|--locked|--format=json|--no-interaction|--working-dir|C:\mis proy\app'
            "$($r.Ok)|$(@($r.Avisos).Count)|$($r.Avisos[0].Paquete)" | Should Be 'True|1|a/b'
        }
    }
}

Describe "PHP: la version de PHP que pide el composer.json" {

    It "saca la clave 'php' de require (o require-dev), o nulo" {
        Get-ComposerPhpConstraint -Json '{ "require": { "php": ">=8.2", "ext-gd": "*" } }' | Should Be '>=8.2'
        Get-ComposerPhpConstraint -Json '{ "require-dev": { "php": "^8.1" } }' | Should Be '^8.1'
        Get-ComposerPhpConstraint -Json '{ "require": { "ext-gd": "*" } }' | Should BeNullOrEmpty
    }

    It "comparadores: >=, >, <=, <, =" {
        Test-PhpVersionSatisface -Version '8.4.3' -Restriccion '>=8.2'  | Should Be $true
        Test-PhpVersionSatisface -Version '8.1.0' -Restriccion '>=8.2'  | Should Be $false
        Test-PhpVersionSatisface -Version '8.4.3' -Restriccion '<8.0'   | Should Be $false
        Test-PhpVersionSatisface -Version '8.2.0' -Restriccion '=8.2.0' | Should Be $true
    }

    It "caret ^8.1 = >=8.1 <9.0" {
        Test-PhpVersionSatisface -Version '8.1.0' -Restriccion '^8.1' | Should Be $true
        Test-PhpVersionSatisface -Version '8.4.9' -Restriccion '^8.1' | Should Be $true
        Test-PhpVersionSatisface -Version '9.0.0' -Restriccion '^8.1' | Should Be $false
        Test-PhpVersionSatisface -Version '8.0.9' -Restriccion '^8.1' | Should Be $false
    }

    It "tilde ~8.3 = >=8.3 <9.0 ; ~8.3.2 = >=8.3.2 <8.4" {
        Test-PhpVersionSatisface -Version '8.5.0' -Restriccion '~8.3'   | Should Be $true
        Test-PhpVersionSatisface -Version '8.4.0' -Restriccion '~8.3.2' | Should Be $false
        Test-PhpVersionSatisface -Version '8.3.5' -Restriccion '~8.3.2' | Should Be $true
    }

    It "comodin 8.* y 8.2.*" {
        Test-PhpVersionSatisface -Version '8.4.0' -Restriccion '8.*'   | Should Be $true
        Test-PhpVersionSatisface -Version '9.0.0' -Restriccion '8.*'   | Should Be $false
        Test-PhpVersionSatisface -Version '8.2.9' -Restriccion '8.2.*' | Should Be $true
        Test-PhpVersionSatisface -Version '8.3.0' -Restriccion '8.2.*' | Should Be $false
    }

    It "AND (espacio) y OR (||)" {
        Test-PhpVersionSatisface -Version '8.2.0' -Restriccion '>=8.1 <8.3' | Should Be $true
        Test-PhpVersionSatisface -Version '8.4.0' -Restriccion '>=8.1 <8.3' | Should Be $false
        Test-PhpVersionSatisface -Version '7.4.0' -Restriccion '^7.4 || ^8.0' | Should Be $true
        Test-PhpVersionSatisface -Version '8.1.0' -Restriccion '^7.4 || ^8.0' | Should Be $true
        Test-PhpVersionSatisface -Version '9.0.0' -Restriccion '^7.4 || ^8.0' | Should Be $false
    }

    It "la coma tambien es Y (como el espacio): '>=8.1,<8.4' y '>=8.1, <8.4'" {
        Test-PhpVersionSatisface -Version '8.2.0' -Restriccion '>=8.1,<8.4'  | Should Be $true
        Test-PhpVersionSatisface -Version '8.4.0' -Restriccion '>=8.1,<8.4'  | Should Be $false
        Test-PhpVersionSatisface -Version '8.4.0' -Restriccion '>=8.1, <8.4' | Should Be $false
    }

    It "lo que no se sabe leer no avisa (devuelve cumple)" {
        Test-PhpVersionSatisface -Version '8.4.0' -Restriccion 'raro-no-parseable' | Should Be $true
    }
}

Describe "PHP: la cache de Composer compartida entre proyectos" {

    It "el shell fija COMPOSER_CACHE_DIR dentro del kit, aparte del home" {
        $php = Join-Path $RaizTmp 'php-cache-composer'
        New-Item -ItemType Directory -Path $php -Force | Out-Null
        Mock Resolve-DownloadProxy { $null }
        $t = Get-Content -LiteralPath (Write-PhpShell -PhpPath $php -Version '8.4') -Raw
        $t | Should Match 'COMPOSER_CACHE_DIR=.*Php\\composer-cache'
        $t | Should Match 'COMPOSER_HOME=.*Php\\composer-home'
    }
}

Describe "PHP: un solo lector de JSON (lib\php\Json.ps1), y el composer.json con una clave vacia" {

    It "lee un JSON como diccionarios, con la clave vacia y las que solo cambian en mayusculas tal cual" {
        $d = ConvertFrom-PhpJson -Texto '{"a":{"":"src/","B":1,"b":2},"l":["uno"]}'
        $d -is [System.Collections.IDictionary] | Should Be $true
        "$($d['a'][''])|$($d['a']['B'])|$($d['a']['b'])" | Should Be 'src/|1|2'
        "$($d['l'] -is [array])|$($d['l'].Count)" | Should Be 'True|1'
        $l = ConvertFrom-PhpJson -Texto '[1]'
        "$($l -is [array])|$(@($l).Count)" | Should Be 'True|1'
    }

    It "con -ComoObjeto, objetos como los de ConvertFrom-Json: la clave vacia es '(vacia)', de las de mayusculas queda la primera, y una lista sigue siendo lista" {
        $o = ConvertFrom-PhpJson -Texto '{"autoload":{"psr-4":{"":"src/","App\\":"app/"}},"x":{"B":1,"b":2},"l":["uno"],"v":[],"n":null,"num":3}' -ComoObjeto
        (@($o.autoload.'psr-4'.PSObject.Properties | ForEach-Object Name) -join ' ') | Should BeExactly '(vacia) App\'
        $o.autoload.'psr-4'.'(vacia)' | Should Be 'src/'
        (@($o.x.PSObject.Properties | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ' ') | Should BeExactly 'B=1'
        "$($o.l -is [array])|$(@($o.l).Count)|$($o.l[0])|$($o.v -is [array])|$(@($o.v).Count)|$($null -eq $o.n)|$($o.num)" | Should Be 'True|1|uno|True|0|True|3'
        $l = ConvertFrom-PhpJson -Texto ' [ {"a": 1} ] ' -ComoObjeto
        "$($l -is [array])|$(@($l).Count)|$($l[0].a)" | Should Be 'True|1|1'
    }

    It "nada, solo espacios o algo que no es JSON: `$null, sin fallar; y uno de mas de 2 MB (un composer.lock grande) se lee" {
        foreach ($t in '', '   ', '{ roto', 'texto', '{"a":1') {
            "[$t]=$($null -eq (ConvertFrom-PhpJson -Texto $t))|$($null -eq (ConvertFrom-PhpJson -Texto $t -ComoObjeto))" | Should Be "[$t]=True|True"
        }
        $null -eq (ConvertFrom-PhpJson -Texto $null) | Should Be $true
        (ConvertFrom-PhpJson -Texto ('{"a":"' + ('x' * 2200000) + '"}'))['a'].Length | Should Be 2200000
    }

    # Lo que fallaba: con ConvertFrom-Json, un composer.json asi no se leia, y el
    # kit no veia ni el PHP que pide, ni sus extensiones, scripts o repositorios.
    It "un composer.json con 'psr-4': {'': 'src/'} se lee entero: PHP, extensiones, paquetes, scripts, carpetas, repositorios privados, Phalcon; y su composer.lock" {
        $p = Join-Path $RaizTmp ('json-vacia-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
        New-Item -ItemType Directory -Path (Join-Path $p 'src') -Force | Out-Null
        $json = '{"require":{"php":">=8.1","ext-gd":"*","ext-phalcon":"^5.0","a/b":"^1.2"},"autoload":{"psr-4":{"":"src/"}},"scripts":{"test":"phpunit"},"repositories":[{"type":"composer","url":"https://nexus.ejemplo.com/repository/php/"}]}'
        [IO.File]::WriteAllText((Join-Path $p 'composer.json'), $json)
        $lock = '{"packages":[{"name":"c/d","require":{"php":">=7.4","ext-mbstring":"*"},"autoload":{"psr-4":{"":"lib/"}}}]}'
        [IO.File]::WriteAllText((Join-Path $p 'composer.lock'), $lock)

        Get-ComposerPhpConstraint -Json $json | Should Be '>=8.1'
        (@(Get-ComposerRequiredExtensions -Json $json) -join ' ') | Should Be 'gd phalcon'
        Get-ComposerPaqueteRestriccion -Json $json -Paquete 'a/b' | Should Be '^1.2'
        (@(Get-ComposerScripts -Json $json | ForEach-Object Nombre) -join ' ') | Should Be 'test'
        (@(Get-ComposerAutoloadRutas -Json $json -Proyecto $p) -join ' ') | Should Be 'src'
        (Get-PhpAnalisisPlan -Proyecto $p).SinVendor | Should Be $true
        (@(Get-ComposerRepositoriosPrivados -Proyecto $p | ForEach-Object Servidor) -join ' ') | Should Be 'nexus.ejemplo.com'
        (@((Get-PhpPhalconQuePide -Carpeta $p).Restricciones | ForEach-Object { "$($_.Paquete) $($_.Restriccion)" }) -join ';') | Should Be 'composer.json ^5.0'
        $req = Get-ComposerLockRequisitos -Json $lock
        "$(@($req.Extensiones | ForEach-Object { "$($_.Nombre) $($_.Paquete)" }) -join ';')|$(@($req.Php | ForEach-Object { "$($_.Paquete) $($_.Restriccion)" }) -join ';')" | Should Be 'mbstring c/d|c/d >=7.4'
        $n = Get-PhpProyectoNecesita -Carpeta $p
        "$($n.Error)|$(@($n.Extensiones | ForEach-Object Nombre) -join ' ')|$($n.Phalcon.Mayor)" | Should Be '|gd phalcon mbstring|5'
    }

    It "y en lo de PHP nadie mas lee JSON con ConvertFrom-Json: todo pasa por ConvertFrom-PhpJson" {
        $archivos = @(Get-ChildItem -LiteralPath (Join-Path $KitRoot 'lib\php') -Filter *.ps1) + @(Get-ChildItem -LiteralPath (Join-Path $KitRoot 'scripts') -Recurse -Filter *.ps1 | Where-Object { $_.Name -like '*Php*' -or $_.Name -like '*Composer*' })
        $archivos.Count | Should BeGreaterThan 20
        @($archivos | Where-Object { $_.Name -eq 'Start-PhpProject.ps1' }).Count | Should Be 1
        $usos = foreach ($f in $archivos) {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$null)
            $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.CommandAst] -and $args[0].GetCommandName() -eq 'ConvertFrom-Json' }, $true) | ForEach-Object { "$($f.Name):$($_.Extent.StartLineNumber)" }
        }
        (@($usos) -join ' ') | Should Be ''
    }
}

Describe "PHP: las credenciales de Composer para los repositorios privados (98)" {

    # Cifradas con la cuenta de Windows y fuera de Php\; a Composer le llegan en
    # memoria (COMPOSER_AUTH). (Aqui, el archivo es el de la temporal, ver la
    # cabecera; y el COMPOSER_HOME con su auth.json en claro, tambien.)
    $ComposerHome = Join-Path $RaizTmp 'composer-home'
    AfterEach {
        Remove-Item -LiteralPath $ComposerCredencialesArchivo -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $ComposerHome -Recurse -Force -ErrorAction SilentlyContinue
    }
    function Clave { param([string]$Texto) ConvertTo-SecureString -String $Texto -AsPlainText -Force }
    function AuthEnClaro { param([string]$Json)
        New-Item -ItemType Directory -Path $ComposerHome -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $ComposerHome 'auth.json'), $Json)
    }

    # Composer busca la credencial por el host de la URL tal cual (con sus mayusculas
    # y su puerto, aunque sea el 443): asi tiene que guardarse.
    It "el servidor, como lo busca Composer: el host y el puerto de la URL tal cual, sin el usuario" {
        $casos = [ordered]@{
            'https://Nexus.Ejemplo.com/repository/composer/' = 'Nexus.Ejemplo.com'
            'http://127.0.0.1:8813/'                         = '127.0.0.1:8813'
            'https://repo.ejemplo.com:443/x'                 = 'repo.ejemplo.com:443'
            'https://usuario:clave@repo.ejemplo.com/x'       = 'repo.ejemplo.com'
            ' "repo.ejemplo.com/" '                          = 'repo.ejemplo.com'
            'gitlab.ejemplo.com:8443'                        = 'gitlab.ejemplo.com:8443'
        }
        foreach ($k in $casos.Keys) { "$k=$(ConvertTo-ComposerServidor -Texto $k)" | Should BeExactly "$k=$($casos[$k])" }
        foreach ($k in '', 'no vale!', 'git@gitlab.ejemplo.com:g/r.git', 'repo..x/y') { "$k=$(ConvertTo-ComposerServidor -Texto $k)" | Should Be "$k=" }
    }

    It "una por servidor, cifrada (en el archivo no esta), se sustituye y se quita; sin ninguna, el archivo se va" {
        Set-ComposerCredencial -Servidor 'https://Nexus.Ejemplo.com/repository/x/' -Usuario 'mi.usuario' -Clave (Clave 'primera') | Should BeExactly 'Nexus.Ejemplo.com'
        [void](Set-ComposerCredencial -Servidor 'nexus.ejemplo.com' -Usuario ' otro ' -Clave (Clave 'segunda'))
        [void](Set-ComposerCredencial -Servidor 'github.com' -Tipo github -Usuario 'no-cuenta' -Clave (Clave 'ghp_token'))
        [IO.File]::ReadAllText($ComposerCredencialesArchivo) | Should Not Match 'primera|segunda|ghp_token'
        (@(Get-ComposerCredenciales) | ForEach-Object { "$($_.Tipo) $($_.Servidor) [$($_.Usuario)]" }) -join '|' | Should Be 'basic nexus.ejemplo.com [otro]|github github.com []'
        [void](Set-ComposerCredencial -Servidor 'NEXUS.ejemplo.com' -Quitar)
        (@(Get-ComposerCredenciales) | ForEach-Object { $_.Servidor }) -join '|' | Should Be 'github.com'
        [void](Set-ComposerCredencial -Servidor 'github.com' -Quitar)
        Test-Path -LiteralPath $ComposerCredencialesArchivo | Should Be $false
    }

    It "no guarda un servidor que no lo es, ni sin usuario (basic) ni sin clave" {
        { Set-ComposerCredencial -Servidor 'no vale!' -Usuario u -Clave (Clave 'x') } | Should Throw 'no es un servidor'
        { Set-ComposerCredencial -Servidor 'repo.ejemplo.com' -Clave (Clave 'x') } | Should Throw 'Falta el usuario'
        { Set-ComposerCredencial -Servidor 'repo.ejemplo.com' -Usuario u } | Should Throw 'Falta la clave'
        { Set-ComposerCredencial -Servidor 'repo.ejemplo.com' -Usuario u -Clave (New-Object Security.SecureString) } | Should Throw 'Falta la clave'
        { Set-ComposerCredencial -Servidor 'repo.ejemplo.com' -Usuario "u`tv" -Clave (Clave 'x') } | Should Throw 'tabuladores'
        Test-Path -LiteralPath $ComposerCredencialesArchivo | Should Be $false
    }

    It "COMPOSER_AUTH: el auth.json de Composer (http-basic y github-oauth), con la clave entera aunque lleve comillas" {
        [void](Set-ComposerCredencial -Servidor 'nexus.ejemplo.com' -Usuario 'mi.usuario' -Clave (Clave 'p@ss"w<o>rd\1'))
        [void](Set-ComposerCredencial -Servidor 'github.com' -Tipo github -Clave (Clave 'ghp_token'))
        $a = Get-ComposerAuth
        $j = $a.Json | ConvertFrom-Json
        "$($j.'http-basic'.'nexus.ejemplo.com'.username)|$($j.'http-basic'.'nexus.ejemplo.com'.password)|$($j.'github-oauth'.'github.com')" | Should Be 'mi.usuario|p@ss"w<o>rd\1|ghp_token'
        (@($j.PSObject.Properties) | ForEach-Object { $_.Name }) -join ',' | Should Be 'http-basic,github-oauth'
        "$(@($a.Servidores) -join ',')|$(@($a.Rotas).Count)" | Should Be 'nexus.ejemplo.com,github.com|0'
        # Sin ninguna, nada (y Composer no recibe un COMPOSER_AUTH vacio).
        Remove-Item -LiteralPath $ComposerCredencialesArchivo
        $null -eq (Get-ComposerAuth).Json | Should Be $true
    }

    It "la que no se puede descifrar (de otro usuario u otro equipo) no va, y se apunta" {
        [void](Set-ComposerCredencial -Servidor 'nexus.ejemplo.com' -Usuario 'mi.usuario' -Clave (Clave 'buena'))
        Add-Content -LiteralPath $ComposerCredencialesArchivo -Value "basic`trota.ejemplo.com`tu`tdpapi:0102abcd" -Encoding UTF8
        $a = Get-ComposerAuth
        "$(@($a.Servidores) -join ',')|$(@($a.Rotas) -join ',')|$($a.Json -match 'rota')" | Should Be 'nexus.ejemplo.com|rota.ejemplo.com|False'
    }

    Context "puestas en memoria (81, 82, 83 y 87)" {
        Mock Write-Host { }

        It "pone COMPOSER_AUTH en este proceso y dice los servidores, nunca las claves" {
            $antes = $env:COMPOSER_AUTH
            try {
                Remove-Item Env:\COMPOSER_AUTH -ErrorAction SilentlyContinue
                [void](Set-ComposerCredencial -Servidor 'nexus.ejemplo.com' -Usuario 'mi.usuario' -Clave (Clave 'muy-secreta'))
                (@(Use-ComposerCredenciales) -join ',') | Should Be 'nexus.ejemplo.com'
                ($env:COMPOSER_AUTH | ConvertFrom-Json).'http-basic'.'nexus.ejemplo.com'.password | Should Be 'muy-secreta'
                Assert-MockCalled Write-Host -Scope It -Times 1 -Exactly -ParameterFilter { "$Object" -eq 'Credenciales de Composer (98): nexus.ejemplo.com' }
                Assert-MockCalled Write-Host -Scope It -Times 0 -Exactly -ParameterFilter { "$Object" -match 'muy-secreta|mi.usuario' }
            }
            finally { $env:COMPOSER_AUTH = $antes }
        }

        It "si ya tienes tu COMPOSER_AUTH, manda el tuyo: no se toca, y se dice" {
            $antes = $env:COMPOSER_AUTH
            try {
                $env:COMPOSER_AUTH = '{"bearer":{"x":"y"}}'
                [void](Set-ComposerCredencial -Servidor 'nexus.ejemplo.com' -Usuario 'mi.usuario' -Clave (Clave 'muy-secreta'))
                @(Use-ComposerCredenciales).Count | Should Be 0
                $env:COMPOSER_AUTH | Should Be '{"bearer":{"x":"y"}}'
                Assert-MockCalled Write-Host -Scope It -ParameterFilter { "$Object" -match '^Ya tienes COMPOSER_AUTH puesto: manda el tuyo, sin las credenciales de la 98 \(nexus\.ejemplo\.com\)' }
            }
            finally { $env:COMPOSER_AUTH = $antes }
        }

        It "sin ninguna, ni pone ni dice nada; la que no se descifra, se dice" {
            $antes = $env:COMPOSER_AUTH
            try {
                Remove-Item Env:\COMPOSER_AUTH -ErrorAction SilentlyContinue
                @(Use-ComposerCredenciales).Count | Should Be 0
                Test-Path Env:\COMPOSER_AUTH | Should Be $false
                Assert-MockCalled Write-Host -Scope It -Times 0 -Exactly
                [IO.File]::WriteAllText($ComposerCredencialesArchivo, "basic`trota.ejemplo.com`tu`tdpapi:0102abcd`r`n")
                @(Use-ComposerCredenciales).Count | Should Be 0
                Assert-MockCalled Write-Host -Scope It -ParameterFilter { "$Object" -match '^No pude descifrar las credenciales de Composer de rota\.ejemplo\.com: .*la 98' }
            }
            finally { $env:COMPOSER_AUTH = $antes }
        }
    }

    It "las ponen la consola (81), preparar (82), revisar (83) y los scripts (87), antes de lanzar Composer" {
        $casos = [ordered]@{
            'Start-PhpEnv'     = 'Start-Process cmd'
            'Start-PhpProject' = "& `$phpExe `$phar 'create-project'"
            'Start-PhpCheck'   = 'Invoke-ComposerAudit -Php'
            'Start-PhpScript'  = '& $phpExe @(Get-ComposerScriptArgs'
        }
        foreach ($n in $casos.Keys) {
            $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre "$n.ps1") -Raw
            $pone = $t.IndexOf('$null = Use-ComposerCredenciales')
            "$n=$($pone -gt 0 -and $pone -lt $t.IndexOf($casos[$n]))" | Should Be "$n=True"
        }
    }

    It "las que guardo Composer EN CLARO en su auth.json se ven, y se pasan a cifradas (lo que no sabe guardar se queda)" {
        AuthEnClaro '{"http-basic":{"Nexus.Ejemplo.com":{"username":"u","password":"en-claro"},"sin-clave.com":{"username":"u"}},"github-oauth":{"github.com":"ghp_claro"},"gitlab-token":{"gitlab.ejemplo.com":"t"}}'
        (@(Get-ComposerAuthEnClaro) | ForEach-Object { "$($_.Tipo) $($_.Servidor)" }) -join '|' | Should Be 'http-basic Nexus.Ejemplo.com|http-basic sin-clave.com|github-oauth github.com|gitlab-token gitlab.ejemplo.com'
        (@(Import-ComposerAuthEnClaro) -join ',') | Should BeExactly 'Nexus.Ejemplo.com,github.com'
        (@(Get-ComposerCredenciales) | ForEach-Object { "$($_.Tipo) $($_.Servidor) [$($_.Usuario)]" }) -join '|' | Should BeExactly 'basic Nexus.Ejemplo.com [u]|github github.com []'
        $queda = [IO.File]::ReadAllText((Join-Path $ComposerHome 'auth.json'))
        $queda | Should Not Match 'en-claro|ghp_claro|github-oauth'
        (@(Get-ComposerAuthEnClaro) | ForEach-Object { $_.Servidor }) -join '|' | Should Be 'sin-clave.com|gitlab.ejemplo.com'
        (Get-ComposerAuth).Json | Should Match '"password":"en-claro"'
    }

    It "si no queda nada en el auth.json, se borra; sin auth.json (o roto), nada" {
        AuthEnClaro '{"http-basic":{"nexus.ejemplo.com":{"username":"u","password":"p"}}}'
        (@(Import-ComposerAuthEnClaro) -join ',') | Should Be 'nexus.ejemplo.com'
        Test-Path -LiteralPath (Join-Path $ComposerHome 'auth.json') | Should Be $false
        @(Import-ComposerAuthEnClaro).Count | Should Be 0
        AuthEnClaro '{ roto'
        @(Get-ComposerAuthEnClaro).Count | Should Be 0
    }

    It "los repositorios privados del proyecto: ni Packagist, ni carpetas, ni ssh; si van por http y si se leen con git" {
        $p = Join-Path $RaizTmp 'repos-privados'
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $p 'composer.json'), '{"repositories":[{"packagist":false},{"type":"composer","url":"https://Nexus.Ejemplo.com/repository/composer/"},{"type":"vcs","url":"https://gitlab.ejemplo.com/grupo/marco"},{"type":"vcs","url":"https://github.com/alguien/paquete"},{"type":"composer","url":"http://satis.ejemplo.com"},{"type":"path","url":"../local"},{"type":"path","url":"libs"},{"type":"vcs","url":"git@gitlab.ejemplo.com:g/r.git"},{"type":"vcs","url":"ssh://git@ssh.ejemplo.com/g/r.git"},{"type":"composer","url":"https://repo.packagist.org"},{"type":"composer","url":"https://nexus.ejemplo.com/otra/"}]}')
        (@(Get-ComposerRepositoriosPrivados -Proyecto $p) | ForEach-Object { "$($_.Tipo) $($_.Servidor) http=$($_.Http) git=$($_.Git)" }) -join '|' |
            Should BeExactly 'composer Nexus.Ejemplo.com http=False git=False|vcs gitlab.ejemplo.com http=False git=True|vcs github.com http=False git=False|composer satis.ejemplo.com http=True git=False'
        # "repositories" como objeto (nombre -> repositorio) tambien vale.
        [IO.File]::WriteAllText((Join-Path $p 'composer.json'), '{"repositories":{"marco":{"type":"vcs","url":"https://gitlab.ejemplo.com/g/m"}}}')
        (@(Get-ComposerRepositoriosPrivados -Proyecto $p) | ForEach-Object { $_.Servidor }) -join '|' | Should Be 'gitlab.ejemplo.com'
        [IO.File]::WriteAllText((Join-Path $p 'composer.json'), '{"require":{"php":">=8.1"}}')
        @(Get-ComposerRepositoriosPrivados -Proyecto $p).Count | Should Be 0
    }

    It "y con lo que tiene cada uno para entrar: cifrada, en claro o nada; si hay git, se mira una vez y solo si hace falta" {
        $p = Join-Path $RaizTmp 'repos-estado'
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $p 'composer.json'), '{"repositories":[{"type":"composer","url":"https://nexus.ejemplo.com/r/"},{"type":"vcs","url":"https://gitlab.ejemplo.com/g/a"},{"type":"vcs","url":"https://gitlab.ejemplo.com/g/b"},{"type":"composer","url":"https://satis.ejemplo.com"}]}')
        [void](Set-ComposerCredencial -Servidor 'nexus.ejemplo.com' -Usuario 'u' -Clave (Clave 'x'))
        AuthEnClaro '{"http-basic":{"Satis.Ejemplo.com":{"username":"u","password":"p"}}}'
        $script:VecesGit = 0
        $e = @(Get-ComposerRepositoriosEstado -Proyecto $p -HayGit { $script:VecesGit++; $false })
        ($e | ForEach-Object { "$($_.Servidor)=[$($_.Credencial)] git=$($_.Git)/$($_.HayGit)" }) -join '|' | Should Be 'nexus.ejemplo.com=[cifrada] git=False/|gitlab.ejemplo.com=[] git=True/False|satis.ejemplo.com=[en-claro] git=False/'
        $script:VecesGit | Should Be 1
        [IO.File]::WriteAllText((Join-Path $p 'composer.json'), '{"repositories":[{"type":"composer","url":"https://nexus.ejemplo.com/r/"}]}')
        [void](Get-ComposerRepositoriosEstado -Proyecto $p -HayGit { $script:VecesGit++; $true })
        $script:VecesGit | Should Be 1
    }

    It "la 83 los dice (sin git es un problema), y la 82 avisa antes de instalar y si Composer guardo alguna en claro" {
        $c = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpCheck.ps1') -Raw
        $c | Should Match '\$privados = @\(Get-ComposerRepositoriosEstado -Proyecto \$carpeta\)'
        $c | Should Match '(?s)if \(\$r\.Git -and -not \$r\.HayGit\) \{\s+\$problemas\+\+'
        $c | Should Match 'Set-ComposerAuth\.bat -Path'
        $p = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpProject.ps1') -Raw
        $antes = $p.IndexOf('Get-ComposerRepositoriosEstado -Proyecto $carpeta')
        "$($antes -gt 0)|$($antes -lt $p.IndexOf("& `$phpExe `$phar 'install'"))" | Should Be 'True|True'
        $p.IndexOf('$enClaro = @(Get-ComposerAuthEnClaro)') | Should BeGreaterThan $p.IndexOf("& `$phpExe `$phar 'install'")
    }

    It "el comando: lista, ensena lo que pide un proyecto y quita; nunca la clave, y en el %LOCALAPPDATA% que le toca" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Set-ComposerAuth.ps1'
        $lad = Join-Path $RaizTmp 'cred-lad'
        $p = Join-Path $RaizTmp 'cred-proy'
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $p 'composer.json'), '{"repositories":[{"type":"composer","url":"https://nexus.ejemplo.com/r/"}]}')
        [void](Set-ComposerCredencial -Servidor 'nexus.ejemplo.com' -Usuario 'mi.usuario' -Clave (Clave 'nadie-la-ve') -Archivo (Join-Path $lad 'CriisDevKit\composer-credenciales.txt'))
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = $lad
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Lista 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $o | Should Match 'nexus\.ejemplo\.com: usuario mi.usuario \(cifrada\)'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p 2>&1 | Out-String
            $o | Should Match 'nexus\.ejemplo\.com \(composer\): guardada \(cifrada\)'
            $o | Should Not Match 'nadie-la-ve'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Servidor 'no vale!' 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match "'no vale!' no es un servidor"
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Servidor 'https://NEXUS.ejemplo.com/r/' -Quitar 2>&1 | Out-String
            $o | Should Match 'Quitada la de nexus\.ejemplo\.com\.'
            Test-Path -LiteralPath (Join-Path $lad 'CriisDevKit\composer-credenciales.txt') | Should Be $false
        }
        finally { $env:LOCALAPPDATA = $antes }
    }
}

Describe "PHP: instalar con una copia de paquetes (82, -Copia) y los avisos de seguridad" {

    # Un paquete de una copia, como los da Get-ComposerCopiaPaquetes.
    function Paq {
        param([string]$N, [string]$V, [hashtable]$Req = @{}, [switch]$NoUsable)
        [PSCustomObject]@{ Nombre = $N; Version = $V; Carpeta = "C:\copia\vendor\$($N.ToLowerInvariant().Replace('/', '\'))"; Requiere = $Req; Usable = -not $NoUsable }
    }
    # Lo de la casa (casa/*) no esta en Packagist; lo demas, si. Cada pregunta se apunta.
    $script:Preguntas = @()
    $enPackagist = { param($n) $script:Preguntas += $n; $n -notlike 'casa/*' }
    # Dos copias: casa/marco en dos versiones; casa/rota sin composer.json; red/http
    # la piden dos (a Packagist se le pregunta una vez); casa/puerta pide una que
    # no encaja con lo que pide el proyecto y otra que no le vale a ella.
    $copia = @(
        (Paq 'Casa/Marco' '2.0.0' @{ 'red/http' = '^7.4'; 'casa/util' = '^1.0' })
        (Paq 'casa/marco' '1.5.0')
        (Paq 'casa/util' '1.3.0' @{ 'casa/hondo' = '^1'; 'red/http' = '^7' })
        (Paq 'casa/hondo' '1.0.0')
        (Paq 'red/http' '7.4.1')
        (Paq 'pub/log' '1.2.1')
        (Paq 'casa/vieja' '1.0.0')
        (Paq 'casa/puerta' '1.0.0' @{ 'casa/vieja' = '^1'; 'casa/lejos' = '^5' })
        (Paq 'casa/lejos' '1.0.0')
        (Paq 'casa/rota' '1.0.0' -NoUsable)
    )
    $proyecto = '{"name":"yo/app","require":{"php":">=8.1","ext-json":"*","casa/marco":"^2.0","pub/log":"^1.2"},"require-dev":{"nuevo/cosa":"^3","casa/rota":"^1"},"autoload":{"psr-4":{"":"src/"}},"config":{"secure-http":false},"repositories":[{"packagist":false},{"type":"composer","url":"https://nexus.ejemplo.com/r/"},{"type":"vcs","url":"https://gitlab.ejemplo.com/g/marco.git"},{"type":"path","url":"../libs/x"}]}'

    It "la copia es la carpeta vendor (con su composer\installed.json) o la que la tiene; entre comillas tambien" {
        $c = Join-Path $RaizTmp 'copia-resolver\otro proyecto'
        New-Item -ItemType Directory -Path (Join-Path $c 'vendor\composer') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $c 'vendor\composer\installed.json'), '{"packages":[]}')
        Resolve-ComposerCopia -Path "`"$c`"" | Should Be (Join-Path $c 'vendor')
        Resolve-ComposerCopia -Path ((Join-Path $c 'vendor') + '\') | Should Be (Join-Path $c 'vendor')
        Resolve-ComposerCopia -Path (Join-Path $RaizTmp 'copia-resolver') | Should BeNullOrEmpty
        Resolve-ComposerCopia -Path '' | Should BeNullOrEmpty
    }

    It "sus paquetes, del installed.json de Composer 2 (con install-path y claves vacias) o de Composer 1" {
        $r = Join-Path $RaizTmp 'copia-paquetes'
        $v = Join-Path $r 'vendor'
        foreach ($d in 'composer', 'casa\marco', 'casa\sin-json') { New-Item -ItemType Directory -Path (Join-Path $v $d) -Force | Out-Null }
        New-Item -ItemType Directory -Path (Join-Path $r 'libs\sitio') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $v 'casa\marco\composer.json'), '{"name":"casa/marco"}')
        [IO.File]::WriteAllText((Join-Path $r 'libs\sitio\composer.json'), '{"name":"otro/sitio"}')
        # El "" de psr-4: ConvertFrom-Json de PowerShell 5.1 no lo lee.
        [IO.File]::WriteAllText((Join-Path $v 'composer\installed.json'), '{"packages":[{"name":"Casa/Marco","version":"2.0.0","type":"library","require":{"php":">=8.0","ext-json":"*","Red/Http":"^7.4"},"autoload":{"psr-4":{"":"src/"}},"install-path":"../casa/marco"},{"name":"meta/todo","version":"1.0.0","type":"metapackage","install-path":null},{"name":"casa/sin-json","version":"0.1.0","type":"library","install-path":"../casa/sin-json"},{"name":"otro/sitio","version":"3.0.0","type":"library","install-path":"../../libs/sitio"}],"dev":true}')
        $p = @(Get-ComposerCopiaPaquetes -Vendor $v)
        ($p | ForEach-Object { "$($_.Nombre) $($_.Version) $($_.Usable)" }) -join '|' | Should BeExactly 'Casa/Marco 2.0.0 True|casa/sin-json 0.1.0 False|otro/sitio 3.0.0 True'
        $p[0].Carpeta | Should Be (Join-Path $v 'casa\marco')
        $p[2].Carpeta | Should Be (Join-Path $r 'libs\sitio')
        (@($p[0].Requiere.Keys) -join ',') | Should BeExactly 'red/http'
        $p[0].Requiere['red/http'] | Should Be '^7.4'
        # Composer 1: una lista, y la carpeta es vendor\<nombre>.
        [IO.File]::WriteAllText((Join-Path $v 'composer\installed.json'), '[{"name":"casa/marco","version":"1.0.0"}]')
        $p = @(Get-ComposerCopiaPaquetes -Vendor $v)
        "$($p.Count) $($p[0].Carpeta) $($p[0].Usable)" | Should Be "1 $(Join-Path $v 'casa\marco') True"
        [IO.File]::WriteAllText((Join-Path $v 'composer\installed.json'), '{ roto')
        @(Get-ComposerCopiaPaquetes -Vendor $v).Count | Should Be 0
    }

    It "si una version de la copia encaja: como Composer (una version suelta es esa; | y || son O; lo que no sabe leer, vale)" {
        $casos = @(
            @('2.0.0', '^2.0.0', $true), @('2.0.0', '^2.1.0', $false), @('0.2.20', '^1.0.0', $false),
            @('6.4.4', 'v6.8.0', $false), @('6.8.0', 'v6.8.0', $true), @('v8.0.17', '*', $true),
            @('1.0.0', '^2.0|^1.0', $true), @('3.0.0', '^1.0|^2.0', $false), @('3.0.0', '^1.0 || ^2.0', $false), @('1.2.3', '>=1.0 <2.0', $true),
            @('dev-master', '^2.0', $true), @('2.0.0', '', $true))
        foreach ($c in $casos) {
            "$($c[0]) $($c[1]) = $(Test-ComposerCopiaEncaja -Version $c[0] -Restriccion $c[1])" | Should Be "$($c[0]) $($c[1]) = $($c[2])"
        }
    }

    It "los repositorios: se quedan los locales; los de fuera y el 'packagist: false' no (en lista o en objeto)" {
        $r = Split-ComposerCopiaRepositorios -Composer (ConvertFrom-PhpJson -Texto '{"repositories":{"packagist.org":false,"casa":{"type":"composer","url":"https://nexus.ejemplo.com/r/"},"local":{"type":"path","url":"../x"},"pkg":{"type":"package","package":{"name":"a/b","version":"1.0"}},"oficial":{"type":"composer","url":"https://repo.packagist.org"}}}')
        "$($r.Quitados -join ',') $($r.PackagistApagado) $(@($r.Quedan | ForEach-Object { $_['type'] }) -join ',')" | Should Be 'https://nexus.ejemplo.com/r/ True path,package'
        $r = Split-ComposerCopiaRepositorios -Composer (ConvertFrom-PhpJson -Texto '{"repositories":[{"packagist":false},{"type":"vcs","url":"git@gitlab.ejemplo.com:g/r.git"},{"type":"artifact","url":"zips/"},{"type":"vcs"}]}')
        "$($r.Quitados -join ',') $($r.PackagistApagado) $(@($r.Quedan | ForEach-Object { $_['type'] }) -join ',')" | Should Be 'git@gitlab.ejemplo.com:g/r.git,(vcs) True artifact'
        $r = Split-ComposerCopiaRepositorios -Composer (ConvertFrom-PhpJson -Texto '{"name":"a/b"}')
        "$(@($r.Quitados).Count) $($r.PackagistApagado) $(@($r.Quedan).Count)" | Should Be '0 False 0'
    }

    It "de la copia, solo lo que no esta en Packagist (y lo que eso necesita); lo publico, de Packagist; una pregunta por nombre" {
        $script:Preguntas = @()
        $plan = Get-ComposerCopiaPlan -Json $proyecto -Paquetes $copia -EnPackagist $enPackagist
        ($plan.DeLaCopia | ForEach-Object { "$($_.Nombre) $($_.Version) [$($_.Pide)] <$($_.Por)> $($_.Forzada)" }) -join '|' |
            Should BeExactly 'Casa/Marco 2.0.0 [^2.0] <> False|casa/util 1.3.0 [] <Casa/Marco> False|casa/hondo 1.0.0 [] <casa/util> False'
        ($plan.DePackagist | ForEach-Object { "$($_.Nombre) $($_.EnLaCopia)" }) -join '|' | Should Be 'pub/log True|nuevo/cosa False|casa/rota False'
        "$(@($plan.NoEncajan).Count) $($plan.SinRed) $($plan.PackagistApagado) $($plan.Relevante)" | Should Be '0 False True True'
        $plan.Quitados -join ',' | Should Be 'https://nexus.ejemplo.com/r/,https://gitlab.ejemplo.com/g/marco.git'
        (@($script:Preguntas | Sort-Object) -join ',') | Should Be 'casa/hondo,casa/marco,casa/util,pub/log,red/http'
    }

    It "de cada nombre, la version mas alta que encaje; y la que no encaja no se usa, salvo -Forzar (sin preguntar a Packagist por ella)" {
        $plan = Get-ComposerCopiaPlan -Json '{"require":{"casa/marco":"^1.0"}}' -Paquetes $copia -EnPackagist $enPackagist
        ($plan.DeLaCopia | ForEach-Object { "$($_.Nombre) $($_.Version)" }) -join '|' | Should Be 'casa/marco 1.5.0'
        $plan = Get-ComposerCopiaPlan -Json '{"require":{"casa/marco":"^2.1"}}' -Paquetes $copia -EnPackagist $enPackagist
        "$(@($plan.DeLaCopia).Count) $($plan.Relevante)" | Should Be '0 True'
        ($plan.NoEncajan | ForEach-Object { "$($_.Nombre) [$($_.Trae)] $($_.Pide)" }) -join '|' | Should BeExactly 'Casa/Marco [2.0.0, 1.5.0] ^2.1'
        $script:Preguntas = @()
        $plan = Get-ComposerCopiaPlan -Json '{"require":{"casa/marco":"^2.1"}}' -Paquetes $copia -Forzar ' CASA/marco ', 'x/y' -EnPackagist $enPackagist
        ($plan.DeLaCopia | Where-Object { $_.Pide } | ForEach-Object { "$($_.Nombre) $($_.Version) $($_.Forzada)" }) -join '|' | Should Be 'Casa/Marco 2.0.0 True'
        "$(@($plan.NoEncajan).Count) $($plan.NoForzados -join ',')" | Should Be '0 x/y'
        $script:Preguntas -contains 'casa/marco' | Should Be $false
    }

    It "lo que no encaja no entra por detras: ni lo que pide el proyecto (aunque otro de la copia lo acepte) ni lo que no le vale a quien lo necesita" {
        $plan = Get-ComposerCopiaPlan -Json '{"require":{"casa/puerta":"^1","casa/vieja":"^2"}}' -Paquetes $copia -EnPackagist $enPackagist
        ($plan.DeLaCopia | ForEach-Object { $_.Nombre }) -join ',' | Should Be 'casa/puerta'
        ($plan.NoEncajan | ForEach-Object { $_.Nombre }) -join ',' | Should Be 'casa/vieja'
    }

    It "si esta en Packagist: 200 si, 404 no; sin respuesta (sin red, el proxy, un 500) no se sabe" {
        if (-not ('KitPruebaWebEx' -as [type])) {
            Add-Type -TypeDefinition 'public class KitPruebaRespuesta { public int StatusCode; } public class KitPruebaWebEx : System.Exception { public KitPruebaRespuesta Response; public KitPruebaWebEx(int c) : base("http " + c) { Response = new KitPruebaRespuesta(); Response.StatusCode = c; } }'
        }
        Mock Resolve-KitUrl { $Uri }
        Mock Invoke-WebRequest { }
        Test-ComposerEnPackagist -Nombre 'Pub/Log' | Should Be $true
        Assert-MockCalled Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter { $Uri -eq 'https://repo.packagist.org/p2/pub/log.json' -and $Method -eq 'Head' }
        Mock Invoke-WebRequest { throw (New-Object KitPruebaWebEx 404) }
        Test-ComposerEnPackagist -Nombre 'casa/marco' | Should Be $false
        Mock Invoke-WebRequest { throw (New-Object KitPruebaWebEx 500) }
        Test-ComposerEnPackagist -Nombre 'casa/marco' | Should BeNullOrEmpty
        Mock Invoke-WebRequest { throw 'sin red' }
        Test-ComposerEnPackagist -Nombre 'casa/marco' | Should BeNullOrEmpty
    }

    # Una por una, 30 paquetes eran 9,5 s; a la vez, 1,3 s (medido).
    It "a la vez (Test-ComposerEnPackagistVarios): una tanda, sin repetir y en minusculas; si esta, si; un 404, no; lo demas, no se sabe" {
        if (-not ('KitPruebaWebEx' -as [type])) {
            Add-Type -TypeDefinition 'public class KitPruebaRespuesta { public int StatusCode; } public class KitPruebaWebEx : System.Exception { public KitPruebaRespuesta Response; public KitPruebaWebEx(int c) : base("http " + c) { Response = new KitPruebaRespuesta(); Response.StatusCode = c; } }'
        }
        $tandas = New-Object System.Collections.ArrayList
        $probar = { param($Peticiones) [void]$tandas.Add(@($Peticiones | ForEach-Object { $_.Name }))
            foreach ($p in $Peticiones) {
                $e = switch ($p.Name) { 'pub/log' { $null } 'casa/marco' { [PSCustomObject]@{ Exception = (New-Object KitPruebaWebEx 404) } } default { [PSCustomObject]@{ Exception = (New-Object KitPruebaWebEx 500) } } }
                [PSCustomObject]@{ Name = $p.Name; Ok = ($null -eq $e); Error = $e }
            } }.GetNewClosure()
        $r = Test-ComposerEnPackagistVarios -Nombres @('Pub/Log', 'casa/marco', 'pub/log', 'red/http') -Probar $probar
        "$($tandas.Count)|$($tandas[0] -join ',')" | Should Be '1|pub/log,casa/marco,red/http'
        "$($r['pub/log'])|$($r['casa/marco'])|$($null -eq $r['red/http'])" | Should Be 'True|False|True'
        $p = New-ComposerPeticionPackagist -Nombre 'Pub/Log'
        "$($p.Method) $($p.Uri)" | Should Match '^Head .*/p2/pub/log\.json$'
        # A Packagist, el de $ComposerPackagistUrl (CRIISDEVKIT_PACKAGIST lo cambia: las pruebas no salen a la red).
        $ComposerPackagistUrl = 'http://pk.ejemplo.com'
        (New-ComposerPeticionPackagist -Nombre 'a/b').Uri | Should Be 'http://pk.ejemplo.com/p2/a/b.json'
        @((Test-ComposerEnPackagistVarios -Nombres @() -Probar { throw 'no' }).Keys).Count | Should Be 0
    }

    It "con -EnPackagistVarios, todo lo que puede preguntar de una vez (lo de la copia que pide el proyecto y lo que estos necesitan de ella), y el mismo plan; con -Respuestas, la segunda vez ni eso" {
        $uno = Get-ComposerCopiaPlan -Json $proyecto -Paquetes $copia -EnPackagist $enPackagist
        $tandas = New-Object System.Collections.ArrayList
        $varios = { param($ns) [void]$tandas.Add(@($ns | Sort-Object)); $h = @{}; foreach ($n in $ns) { $h[$n] = $n -notlike 'casa/*' }; $h }.GetNewClosure()
        $suelto = { param($n) throw "pregunto suelto por $n" }
        $resp = @{}
        $dos = Get-ComposerCopiaPlan -Json $proyecto -Paquetes $copia -EnPackagist $suelto -EnPackagistVarios $varios -Respuestas $resp
        $foto = { param($p) "$(@($p.DeLaCopia | ForEach-Object { "$($_.Nombre) $($_.Version) $($_.Forzada)" } | Sort-Object) -join ',')|$(@($p.DePackagist | ForEach-Object { $_.Nombre }) -join ',')|$(@($p.NoEncajan | ForEach-Object { $_.Nombre }) -join ',')|$($p.SinRed)" }
        (& $foto $dos) | Should Be (& $foto $uno)
        "$($tandas.Count)|$($tandas[0] -join ',')" | Should Be '1|casa/hondo,casa/marco,casa/util,pub/log,red/http'
        [void](Get-ComposerCopiaPlan -Json $proyecto -Paquetes $copia -EnPackagist $suelto -EnPackagistVarios $varios -Respuestas $resp)
        $tandas.Count | Should Be 1
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpProject.ps1') -Raw
        ([regex]::Matches($t, '-EnPackagistVarios \$varios -Respuestas \$respuestasPackagist')).Count | Should Be 2
    }

    It "si Packagist no responde: no se le vuelve a preguntar, y sale de la copia todo lo que tenga" {
        $script:Preguntas = @()
        $plan = Get-ComposerCopiaPlan -Json $proyecto -Paquetes $copia -EnPackagist { param($n) $script:Preguntas += $n; $null }
        @($script:Preguntas).Count | Should Be 1
        $plan.SinRed | Should Be $true
        (@($plan.DeLaCopia | ForEach-Object { "$($_.Nombre.ToLowerInvariant()) $($_.Version)" } | Sort-Object) -join ',') | Should Be 'casa/hondo 1.0.0,casa/marco 2.0.0,casa/util 1.3.0,pub/log 1.2.1,red/http 7.4.1'
        ($plan.DePackagist | ForEach-Object { $_.Nombre }) -join ',' | Should Be 'nuevo/cosa,casa/rota'
    }

    It "sin nada de la casa que pida el proyecto, la copia no pinta nada (Relevante); y un composer.json roto, nada" {
        $plan = Get-ComposerCopiaPlan -Json '{"require":{"pub/log":"^1"}}' -Paquetes $copia -EnPackagist $enPackagist
        "$($plan.Relevante) $(@($plan.DeLaCopia).Count)" | Should Be 'False 0'
        Get-ComposerCopiaPlan -Json '{ roto' -Paquetes $copia -EnPackagist $enPackagist | Should BeNullOrEmpty
    }

    # Estaba en el comando (la 82): con que composer.json temporal se instala.
    It "con que composer.json se instala: con la copia si aporta algo; si no, sin los que no responden (encendiendo Packagist si no queda ninguno); si no, el suyo" {
        $json = '{"require":{"pub/log":"^1.2"},"require-dev":{"casa/marco":"^2.1"},"repositories":[{"packagist":false},{"type":"composer","url":"https://nexus.ejemplo.com/r/"}]}'
        $plan = Get-ComposerCopiaPlan -Json $json -Paquetes $copia -Forzar 'casa/marco' -EnPackagist $enPackagist
        $c = Get-ComposerJsonTemporal -Json $json -Plan $plan -Muertos 'https://nexus.ejemplo.com/r/'
        $c.Con | Should Be 'copia'
        $c.Json | Should Be (ConvertTo-ComposerJsonConCopia -Json $json -Plan $plan)
        $nada = Get-ComposerCopiaPlan -Json '{"require":{"pub/log":"^1"}}' -Paquetes $copia -EnPackagist $enPackagist
        $s = Get-ComposerJsonTemporal -Json $json -Plan $nada -Muertos 'https://nexus.ejemplo.com/r/'
        "$($s.Con) $($s.PackagistEncendido) $($s.Json -match 'nexus')" | Should Be 'sin-muertos True False'
        $n = Get-ComposerJsonTemporal -Json $json -Plan $null
        "[$($n.Json)] [$($n.Con)] [$($n.Error)]" | Should Be '[] [] []'
        (Get-ComposerJsonTemporal -Json '{ roto' -Muertos 'https://x.ejemplo.com/').Error | Should Match 'no es JSON'
    }

    It "el composer.json temporal: primero la copia (path, copiada, con su version), los locales, nada de fuera; lo forzado en su version" {
        $json = '{"name":"yo/app","require":{"pub/log":"^1.2"},"require-dev":{"casa/marco":"^2.1"},"autoload":{"psr-4":{"":"src/"}},"config":{"secure-http":false},"repositories":[{"packagist":false},{"type":"composer","url":"https://nexus.ejemplo.com/r/"},{"type":"path","url":"../libs/x"}]}'
        $plan = Get-ComposerCopiaPlan -Json $json -Paquetes $copia -Forzar 'casa/marco' -EnPackagist $enPackagist
        $o = ConvertFrom-PhpJson -Texto (ConvertTo-ComposerJsonConCopia -Json $json -Plan $plan)
        (@($o['repositories']) | ForEach-Object { "$($_['type']) $($_['url'])" }) -join '|' |
            Should Be 'path C:/copia/vendor/casa/marco|path C:/copia/vendor/casa/util|path C:/copia/vendor/casa/hondo|path ../libs/x'
        $r = @($o['repositories'])[0]
        "$($r['options']['symlink']) $($r['options']['versions']['Casa/Marco'])" | Should Be 'False 2.0.0'
        "$($o['require-dev']['casa/marco']) $($o['require']['pub/log'])" | Should Be '2.0.0 ^1.2'
        "$($o['autoload']['psr-4']['']) $($o['config']['secure-http']) $($o['name'])" | Should Be 'src/ False yo/app'
        ConvertTo-ComposerJsonConCopia -Json '{ roto' -Plan $plan | Should BeNullOrEmpty
    }

    It "Composer lo lee por COMPOSER mientras dura, y despues se borra (con su .lock) y COMPOSER queda como estaba, aunque falle" {
        $p = Join-Path $RaizTmp 'copia-invoke'
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        $antes = $env:COMPOSER
        try {
            $env:COMPOSER = 'el-de-antes.json'
            Invoke-ComposerConCopia -Proyecto $p -Json '{"a":1}' -Comando {
                $script:Visto = "$env:COMPOSER|" + [IO.File]::ReadAllText((Join-Path $p $ComposerCopiaJson))
                [IO.File]::WriteAllText((Join-Path $p 'composer.criisdevkit-copia.lock'), 'x')
            }
            $script:Visto | Should Be 'composer.criisdevkit-copia.json|{"a":1}'
            @(Get-ChildItem -LiteralPath $p).Count | Should Be 0
            $env:COMPOSER | Should Be 'el-de-antes.json'
            Remove-Item -LiteralPath Env:\COMPOSER
            { Invoke-ComposerConCopia -Proyecto $p -Json '{}' -Comando { throw 'Composer se corto' } } | Should Throw 'Composer se corto'
            @(Get-ChildItem -LiteralPath $p).Count | Should Be 0
            Test-Path -LiteralPath Env:\COMPOSER | Should Be $false
        }
        finally { if ($null -eq $antes) { Remove-Item -LiteralPath Env:\COMPOSER -ErrorAction SilentlyContinue } else { $env:COMPOSER = $antes } }
    }

    It "las copias recordadas: la ultima la primera, sin repetir (ni por mayusculas ni por la barra final); y se olvidan" {
        $a = Join-Path $RaizTmp 'copias-recordadas\composer-copias.txt'
        Add-ComposerCopia -Vendor 'C:\uno\vendor\' -Archivo $a
        Add-ComposerCopia -Vendor 'C:\dos\vendor' -Archivo $a
        Add-ComposerCopia -Vendor 'c:\UNO\vendor' -Archivo $a
        (Get-ComposerCopias -Archivo $a) -join '|' | Should BeExactly 'c:\UNO\vendor|C:\dos\vendor'
        Add-ComposerCopia -Vendor 'C:\dos\vendor\' -Archivo $a
        (Get-ComposerCopias -Archivo $a) -join '|' | Should BeExactly 'C:\dos\vendor|c:\UNO\vendor'
        Clear-ComposerCopias -Archivo $a
        Test-Path -LiteralPath $a | Should Be $false
        @(Get-ComposerCopias -Archivo $a).Count | Should Be 0
    }

    It "los avisos de seguridad: que paquetes bloqueo Composer, leido de su salida (una vez cada uno); sin bloqueo, nada" {
        $salida = @"
Your requirements could not be resolved to an installable set of packages.

  Problem 1
    - Root composer.json requires pdf/hojas ^6.8.2, found pdf/hojas[6.8.2, ..., 6.11.4] but these were not loaded, because they are affected by security advisories ("PKSA-aaaa-1111-bbbb"). Go to https://packagist.org/security-advisories/ to find advisory details.
  Problem 2
    - casa/marco 2.0.0 requires red/http ^7.4 -> found red/http[7.4.1] but these were not loaded, because they are affected by security advisories ("PKSA-x", "PKSA-y").
  Problem 3
    - Root composer.json requires PDF/hojas ^6.8.2, found PDF/hojas[6.8.2] but these were not loaded, because they are affected by security advisories ("PKSA-aaaa-1111-bbbb").
  Problem 4
    - Root composer.json requires otro/paquete ^2, it could not be found in any version
"@
        (@(ConvertFrom-ComposerBloqueados -Salida $salida) | ForEach-Object { "$($_.Paquete) ($($_.Versiones))" }) -join '|' | Should BeExactly 'pdf/hojas (6.8.2, ..., 6.11.4)|red/http (7.4.1)'
        @(ConvertFrom-ComposerBloqueados -Salida '  Problem 1 - Root composer.json requires a/b ^2, it could not be found in any version').Count | Should Be 0
        @(ConvertFrom-ComposerBloqueados -Salida '').Count | Should Be 0
    }

    It "instalarlas igual: las dos variables (la de ahora y la de Composer 2.9), en este proceso" {
        $antes = @($env:COMPOSER_NO_BLOCKING, $env:COMPOSER_NO_SECURITY_BLOCKING)
        try {
            Remove-Item -LiteralPath Env:\COMPOSER_NO_BLOCKING, Env:\COMPOSER_NO_SECURITY_BLOCKING -ErrorAction SilentlyContinue
            Use-ComposerSinBloqueo
            "$env:COMPOSER_NO_BLOCKING $env:COMPOSER_NO_SECURITY_BLOCKING" | Should Be '1 1'
        }
        finally { $env:COMPOSER_NO_BLOCKING = $antes[0]; $env:COMPOSER_NO_SECURITY_BLOCKING = $antes[1] }
    }

    It "la 82: un solo install para los dos caminos; lo de los avisos, solo si falla, y sin bloqueo solo con -PermitirVulnerables o diciendo que si" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpProject.ps1') -Raw
        $t | Should Match 'if \(\$temporal\) \{ Invoke-ComposerConCopia -Proyecto \$carpeta -Json \$temporal -Comando \$instalar \}\s+else \{ & \$instalar \}'
        $i = $t.IndexOf('$instalar = {')
        $t.IndexOf('Get-ComposerBloqueados -PhpExe') | Should BeGreaterThan $t.IndexOf("& `$phpExe `$phar 'install'", $i)
        $t | Should Match 'if \(\$script:rcInstalar -eq 0 -or \$sinBloqueo\) \{ return \}'
        @([regex]::Matches($t, 'Use-ComposerSinBloqueo')).Count | Should Be 2
        $t | Should Match '\$sinBloqueo = \[bool\]\(\$PermitirVulnerables -or \$recordado\.Vulnerables\)'
        $t | Should Match 'if \(\$sinBloqueo\) \{\s+Use-ComposerSinBloqueo'
        $t | Should Match '(?s)if \(-not \(Read-KitSiNo "  Instalarlas igual, solo en este equipo \(se recuerda para este proyecto\)\? \[s/N\]"\)\) \{.*?return\s+\}\s+Add-ComposerRespuesta -Proyecto \$carpeta -Vulnerables\s+Use-ComposerSinBloqueo'
        $t | Should Match '\$sinCredenciales = @\(Get-ComposerSinCredenciales -Privados \$privados -Vivos \$vivos\)'
    }

    # Lo que se contesta en la 82 se recuerda por proyecto: no se vuelve a preguntar.
    It "lo contestado, por proyecto (sin la barra final ni mayusculas): los forzados sin repetir y en minusculas, y si se instalan las vulnerables; se olvida por proyecto" {
        $a = Join-Path $RaizTmp 'respuestas.txt'; Remove-Item -LiteralPath $a -Force -ErrorAction SilentlyContinue
        $r = Get-ComposerRespuestas -Proyecto 'C:\p\api' -Archivo $a
        "$(@($r.Forzar).Count) $($r.Vulnerables)" | Should Be '0 False'
        Add-ComposerRespuesta -Proyecto 'C:\p\api\' -Forzar 'Casa/Marco' -Archivo $a
        Add-ComposerRespuesta -Proyecto 'C:\P\API' -Forzar 'casa/marco' -Archivo $a
        Add-ComposerRespuesta -Proyecto 'C:\p\api' -Forzar 'casa/util' -Archivo $a
        Add-ComposerRespuesta -Proyecto 'C:\p\api' -Vulnerables -Archivo $a
        Add-ComposerRespuesta -Proyecto 'C:\p\otra' -Forzar 'casa/otra' -Archivo $a
        $r = Get-ComposerRespuestas -Proyecto 'c:\p\api' -Archivo $a
        "$($r.Forzar -join ',') $($r.Vulnerables)" | Should BeExactly 'casa/marco,casa/util True'
        @([IO.File]::ReadAllLines($a)).Count | Should Be 4
        Clear-ComposerRespuestas -Proyecto 'C:\p\api' -Archivo $a | Should Be $true
        Clear-ComposerRespuestas -Proyecto 'C:\p\api' -Archivo $a | Should Be $false
        "$((Get-ComposerRespuestas -Proyecto 'C:\p\api' -Archivo $a).Vulnerables) $((Get-ComposerRespuestas -Proyecto 'C:\p\otra' -Archivo $a).Forzar -join ',')" | Should Be 'False casa/otra'
        [void](Clear-ComposerRespuestas -Proyecto 'C:\p\otra' -Archivo $a)
        Test-Path -LiteralPath $a | Should Be $false
    }

    It "la 82: lo recordado se usa sin preguntar (y lo dice); lo que se contesta, se recuerda; -Preguntar lo olvida (en el %LOCALAPPDATA% que le toca)" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpProject.ps1') -Raw
        $t | Should Match '\$forzados = @\(@\(\$Forzar\) \+ @\(\$recordado\.Forzar\)'
        $t | Should Match 'Get-ComposerCopiaPlan -Json \$textoJson -Paquetes \$paquetes -Forzar \$forzados '
        $t | Should Match '\{ \$aceptados \+= \$x\.Nombre; Add-ComposerRespuesta -Proyecto \$carpeta -Forzar \$x\.Nombre \}'
        $t.IndexOf('$recordado = Get-ComposerRespuestas -Proyecto $carpeta') | Should BeLessThan $t.IndexOf('$sel = Select-KitPhp')
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Start-PhpProject.ps1'
        $p = Join-Path $RaizTmp 'respuestas-proyecto'; New-Item -ItemType Directory -Path $p -Force | Out-Null
        $lad = Join-Path $RaizTmp 'respuestas-lad'
        $arch = Join-Path $lad 'CriisDevKit\composer-respuestas.txt'
        Add-ComposerRespuesta -Proyecto $p -Vulnerables -Archivo $arch
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = $lad
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Preguntar 2>&1 | Out-String
            $o | Should Match 'Olvidado lo que contestaste la otra vez'
        }
        finally { $env:LOCALAPPDATA = $antes }
        (Get-ComposerRespuestas -Proyecto $p -Archivo $arch).Vulnerables | Should Be $false
    }

    # Los que no responden no se usan: no hace falta pedir sus credenciales.
    It "sin credenciales: los que responden y no las tienen (sin mirar la barra final ni mayusculas); los que no responden, no" {
        $privados = @(
            [PSCustomObject]@{ Servidor = 'a.ejemplo.com'; Url = 'https://a.ejemplo.com/r/'; Credencial = '' }
            [PSCustomObject]@{ Servidor = 'b.ejemplo.com'; Url = 'https://b.ejemplo.com/r'; Credencial = 'cifrada' }
            [PSCustomObject]@{ Servidor = 'c.ejemplo.com'; Url = 'https://c.ejemplo.com/r'; Credencial = '' })
        (@(Get-ComposerSinCredenciales -Privados $privados -Vivos @('https://A.ejemplo.com/r', 'https://b.ejemplo.com/r') | ForEach-Object { $_.Servidor }) -join ',') | Should Be 'a.ejemplo.com'
        @(Get-ComposerSinCredenciales -Privados $privados -Vivos @()).Count | Should Be 0
    }

    It "que copias se usan: solo si se dio una o alguno no responde (nunca con -SinCopia); las que ya no estan, aparte" {
        $arch = Join-Path $RaizTmp 'copias-usables.txt'; Remove-Item -LiteralPath $arch -Force -ErrorAction SilentlyContinue
        $buena = Join-Path $RaizTmp 'copia-usable\vendor'
        New-Item -ItemType Directory -Path (Join-Path $buena 'composer') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $buena 'composer\installed.json'), '{"packages":[]}')
        $perdida = Join-Path $RaizTmp 'copia-que-no-esta\vendor'
        Add-ComposerCopia -Vendor $perdida -Archivo $arch
        Add-ComposerCopia -Vendor $buena -Archivo $arch
        foreach ($caso in @(
            @{ Pide = @{}; Sale = '0|0' }
            @{ Pide = @{ Muertos = @('https://nexus.ejemplo.com/r/') }; Sale = '1|1' }
            @{ Pide = @{ Dada = $true }; Sale = '1|1' }
            @{ Pide = @{ Dada = $true; SinCopia = $true }; Sale = '0|0' })) {
            $pide = $caso.Pide
            $u = Get-ComposerCopiasUsables @pide -Archivo $arch
            "$(@($u.Usables).Count)|$(@($u.Perdidas).Count)" | Should Be $caso.Sale
        }
        $u = Get-ComposerCopiasUsables -Dada -Archivo $arch
        "$($u.Usables -join ',')|$($u.Perdidas -join ',')" | Should Be "$buena|$perdida"
    }

    It "el comando: olvida las copias; una carpeta que no es una copia, o con -Nuevo, no (y en el %LOCALAPPDATA% que le toca)" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Start-PhpProject.ps1'
        $lad = Join-Path $RaizTmp 'copia-lad'
        $arch = Join-Path $lad 'CriisDevKit\composer-copias.txt'
        Add-ComposerCopia -Vendor 'C:\una\vendor' -Archivo $arch
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = $lad
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -OlvidarCopias 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $o | Should Match 'Olvidadas las copias de paquetes'
            Test-Path -LiteralPath $arch | Should Be $false
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Copia (Join-Path $RaizTmp 'no-es-una-copia') -Path $RaizTmp 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match 'No es una copia de paquetes'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Copia $RaizTmp -Nuevo laravel -Path (Join-Path $RaizTmp 'nuevo') 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match 'no para empezar uno'
            Test-Path -LiteralPath $arch | Should Be $false
        }
        finally { $env:LOCALAPPDATA = $antes }
    }

    # Con un Composer de verdad: el php.exe de CRIISDEVKIT_PRUEBAS_PHP (o el del
    # PATH) con su composer.phar al lado, como los del kit. Sin red
    # (COMPOSER_DISABLE_NETWORK): si el repositorio privado siguiera en el
    # temporal, Composer fallaria al leerlo.
    $phpReal = $env:CRIISDEVKIT_PRUEBAS_PHP
    if (-not $phpReal) { $phpReal = @(Get-Command php.exe -CommandType Application -ErrorAction SilentlyContinue | ForEach-Object { $_.Source })[0] }
    $pharReal = if ($phpReal) { Join-Path (Split-Path -Parent $phpReal) 'composer.phar' } else { '' }
    $sinComposer = -not ($phpReal -and (Test-Path -LiteralPath $phpReal -PathType Leaf) -and (Test-Path -LiteralPath $pharReal -PathType Leaf))

    It "con un Composer de verdad: instala lo de la casa desde la copia (copiado, no enlazado), forzado, sin su repositorio, y no deja nada" -Skip:$sinComposer {
        $r = Join-Path $RaizTmp 'copia-composer'
        $v = Join-Path $r 'otro\vendor'
        $js = New-PhpJsonSerializer
        foreach ($d in @(@{ N = 'casa/marco'; C = 'Marco'; Req = @{ 'casa/util' = '^1.0' } }, @{ N = 'casa/util'; C = 'Util'; Req = @{} })) {
            $dir = Join-Path $v ($d.N.Replace('/', '\'))
            New-Item -ItemType Directory -Path (Join-Path $dir 'src') -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $dir 'composer.json'), $js.Serialize([ordered]@{ name = $d.N; require = $d.Req; autoload = @{ 'psr-4' = @{ "Casa\$($d.C)\" = 'src/' } } }))
            [IO.File]::WriteAllText((Join-Path $dir 'src\Hola.php'), "<?php namespace Casa\$($d.C); class Hola { static function di() { return '$($d.N)'; } }")
        }
        New-Item -ItemType Directory -Path (Join-Path $v 'composer') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $v 'composer\installed.json'), '{"packages":[{"name":"casa/marco","version":"2.0.0","require":{"casa/util":"^1.0"},"install-path":"../casa/marco"},{"name":"casa/util","version":"1.3.0","install-path":"../casa/util"}]}')
        $proy = Join-Path $r 'proyecto'
        New-Item -ItemType Directory -Path $proy -Force | Out-Null
        $json = '{"name":"yo/app","require":{"casa/marco":"^2.1"},"repositories":[{"packagist":false},{"type":"composer","url":"https://nexus.ejemplo.invalid/r/"}]}'
        [IO.File]::WriteAllText((Join-Path $proy 'composer.json'), $json)
        $plan = Get-ComposerCopiaPlan -Json $json -Paquetes @(Get-ComposerCopiaPaquetes -Vendor (Resolve-ComposerCopia -Path (Join-Path $r 'otro'))) -Forzar 'casa/marco' -EnPackagist { param($n) $false }
        $guardadas = @{}
        foreach ($k in 'COMPOSER_HOME', 'COMPOSER_CACHE_DIR', 'COMPOSER_DISABLE_NETWORK') { $guardadas[$k] = [Environment]::GetEnvironmentVariable($k, 'Process') }
        try {
            $env:COMPOSER_HOME = Join-Path $r 'home'; $env:COMPOSER_CACHE_DIR = Join-Path $r 'cache'; $env:COMPOSER_DISABLE_NETWORK = '1'
            Invoke-ComposerConCopia -Proyecto $proy -Json (ConvertTo-ComposerJsonConCopia -Json $json -Plan $plan) -Comando {
                $script:ComposerReal = Invoke-NativeCommand -FilePath $phpReal -Arguments @($pharReal, 'install', '--working-dir', $proy, '--no-interaction', '--no-progress') -Quiet
            }
        }
        finally { foreach ($k in $guardadas.Keys) { [Environment]::SetEnvironmentVariable($k, $guardadas[$k], 'Process') } }
        $script:ComposerReal.ExitCode | Should Be 0
        (@(Get-ChildItem -LiteralPath $proy -Name | Sort-Object) -join ',') | Should Be 'composer.json,vendor'
        [IO.File]::ReadAllText((Join-Path $proy 'composer.json')) | Should BeExactly $json
        ((Get-Item -LiteralPath (Join-Path $proy 'vendor\casa\marco')).Attributes -band [IO.FileAttributes]::ReparsePoint) | Should Be 0
        $autoload = (Join-Path $proy 'vendor\autoload.php').Replace('\', '/')
        (& $phpReal -r "require '$autoload'; echo Casa\Marco\Hola::di(), ' ', Casa\Util\Hola::di(), ' ', Composer\InstalledVersions::getPrettyVersion('casa/marco');") | Should Be 'casa/marco casa/util 2.0.0'
    }
}

Describe "PHP: probar los repositorios privados sin Composer (98, -Probar)" {

    # Un servidor de mentira en 127.0.0.1. Con -Rutas, contesta por HTTP a cada
    # ruta "codigo|cuerpo" (lo que no este, 404) y apunta en -Visto la cabecera
    # Authorization que le llega; sin -Rutas, corta cada conexion nada mas
    # aceptarla, como un tunel de acceso privado que no deja pasar.
    function ServidorFalso {
        param([hashtable]$Rutas, [hashtable]$Visto = [hashtable]::Synchronized(@{}))
        $l = New-Object System.Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0)
        $l.Start()
        $ps = [PowerShell]::Create()
        [void]$ps.AddScript({
            param($l, $rutas, $visto)
            while ($true) {
                try { $c = $l.AcceptTcpClient() } catch { break }
                try {
                    if (-not $rutas) { continue }
                    $s = $c.GetStream(); $s.ReadTimeout = 3000
                    $rd = New-Object IO.StreamReader($s)
                    $ruta = ($rd.ReadLine() -split ' ')[1]
                    $visto[$ruta] = ''
                    while ($h = $rd.ReadLine()) { if ($h -match '^Authorization:\s*(.+)$') { $visto[$ruta] = $Matches[1] } }
                    $resp = if ($rutas.ContainsKey($ruta)) { $rutas[$ruta] } else { '404|' }
                    $cod, $cuerpo = $resp -split '\|', 2
                    $b = [Text.Encoding]::UTF8.GetBytes($cuerpo)
                    $cab = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 $cod X`r`nContent-Type: application/json`r`nContent-Length: $($b.Length)`r`nConnection: close`r`n`r`n")
                    $s.Write($cab, 0, $cab.Length); $s.Write($b, 0, $b.Length); $s.Flush()
                }
                catch { }
                finally { $c.Close() }
            }
        }).AddArgument($l).AddArgument($Rutas).AddArgument($Visto)
        [void]$ps.BeginInvoke()
        return [PSCustomObject]@{ Puerto = $l.LocalEndpoint.Port; Listener = $l; Ps = $ps; Visto = $Visto }
    }
    function Parar { param($Srv) $Srv.Listener.Stop(); $Srv.Ps.Dispose() }

    It "por que no responde: por el Status (no por el texto, que va en el idioma de Windows)" {
        $casos = [ordered]@{ NameResolutionFailure = 'dns'; ProxyNameResolutionFailure = 'proxy'; ConnectFailure = 'conexion'; Timeout = 'tiempo'; TrustFailure = 'certificado'; SecureChannelFailure = 'tls'; SendFailure = 'tls'; ReceiveFailure = 'tls'; ConnectionClosed = 'tls'; KeepAliveFailure = 'otro' }
        foreach ($k in $casos.Keys) {
            "$k=$((Get-ComposerFalloDeRed -Excepcion (New-Object System.Net.WebException('x', [System.Net.WebExceptionStatus]$k))).Tipo)" | Should Be "$k=$($casos[$k])"
        }
        $f = Get-ComposerFalloDeRed -Excepcion (New-Object System.Exception('algo raro'))
        "$($f.Tipo) $($f.Que)" | Should Be 'otro algo raro'
    }

    It "credenciales: valen, no valen, faltan o no hacen falta; por http no se mandan (irian en claro)" {
        $script:Pedidas = @()
        $pedir = { param($u, $c) $script:Pedidas += "$u|$($c['Authorization'])"; if ($c['Authorization']) { [PSCustomObject]@{ Codigo = 200; Cuerpo = '{}' } } else { [PSCustomObject]@{ Codigo = 401; Cuerpo = '' } } }
        $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('mi.usuario:la clave'))
        (Test-ComposerRepositorio -Url 'https://nexus.ejemplo.com/r/' -Usuario 'mi.usuario' -Clave 'la clave' -Pedir $pedir).Credenciales | Should Be 'valen'
        $script:Pedidas[-1] | Should BeExactly "https://nexus.ejemplo.com/r/packages.json|Basic $b64"
        (Test-ComposerRepositorio -Url 'https://nexus.ejemplo.com/r/' -Pedir $pedir).Credenciales | Should Be 'faltan'
        $r = Test-ComposerRepositorio -Url 'http://satis.ejemplo.com' -Usuario 'u' -Clave 'c' -Pedir $pedir
        "$($r.Credenciales) $($script:Pedidas[-1])" | Should BeExactly 'sin-probar http://satis.ejemplo.com/packages.json|'
        $pedir401 = { param($u, $c) [PSCustomObject]@{ Codigo = 403; Cuerpo = '' } }
        (Test-ComposerRepositorio -Url 'https://nexus.ejemplo.com/r' -Usuario 'u' -Clave 'mala' -Pedir $pedir401).Credenciales | Should Be 'no-valen'
        (Test-ComposerRepositorio -Url 'https://nexus.ejemplo.com/r' -Pedir { param($u, $c) [PSCustomObject]@{ Codigo = 200; Cuerpo = '{}' } }).Credenciales | Should Be 'no-hacen-falta'
    }

    It "lo de la casa: por su metadata-url (en minusculas), por su lista de paquetes o sus available-packages; si no se puede, no se sabe" {
        $script:Pedidas = @()
        $pedir = { param($u, $c)
            $script:Pedidas += $u
            switch -CaseSensitive ($u) {
                'https://nexus.ejemplo.com/repo/c/packages.json' { [PSCustomObject]@{ Codigo = 200; Cuerpo = '{"metadata-url":"/repo/c/p2/%package%.json"}' } }
                'https://nexus.ejemplo.com/repo/c/p2/casa/marco.json' { [PSCustomObject]@{ Codigo = 200; Cuerpo = '{}' } }
                'https://nexus.ejemplo.com/repo/c/p2/casa/raro.json' { throw (New-Object System.Net.WebException('x', [System.Net.WebExceptionStatus]::Timeout)) }
                default { [PSCustomObject]@{ Codigo = 404; Cuerpo = '' } }
            } }
        $r = Test-ComposerRepositorio -Url 'https://nexus.ejemplo.com/repo/c/' -Paquetes 'Casa/Marco', 'casa/otro', 'casa/raro' -Pedir $pedir
        ($r.Paquetes | ForEach-Object { "$($_.Nombre)=$($_.Tiene)" }) -join ' ' | Should Be 'Casa/Marco=True casa/otro=False casa/raro='
        # Composer guarda los nombres en minusculas: la URL, tambien.
        $script:Pedidas -ccontains 'https://nexus.ejemplo.com/repo/c/p2/casa/marco.json' | Should Be $true
        $lista = { param($u, $c) [PSCustomObject]@{ Codigo = 200; Cuerpo = '{"packages":{"casa/marco":{"1.0.0":{}}}}' } }
        ((Test-ComposerRepositorio -Url 'https://satis.ejemplo.com' -Paquetes 'casa/marco', 'casa/otro' -Pedir $lista).Paquetes | ForEach-Object { "$($_.Tiene)" }) -join ' ' | Should Be 'True False'
        $script:Pedidas = @()
        $disponibles = { param($u, $c) $script:Pedidas += $u; [PSCustomObject]@{ Codigo = 200; Cuerpo = '{"available-packages":["casa/marco"],"metadata-url":"/p2/%package%.json"}' } }
        ((Test-ComposerRepositorio -Url 'https://r.ejemplo.com' -Paquetes 'casa/marco', 'casa/otro' -Pedir $disponibles).Paquetes | ForEach-Object { "$($_.Tiene)" }) -join ' ' | Should Be 'True False'
        @($script:Pedidas).Count | Should Be 1
        $proveedores = { param($u, $c) [PSCustomObject]@{ Codigo = 200; Cuerpo = '{"providers-url":"/p/%package%$%hash%.json"}' } }
        ((Test-ComposerRepositorio -Url 'https://r.ejemplo.com' -Paquetes 'casa/marco' -Pedir $proveedores).Paquetes | ForEach-Object { "[$($_.Tiene)]" }) -join ' ' | Should Be '[]'
    }

    It "un vcs se prueba como lo lee git; sin packages.json no es un repositorio de Composer; otro codigo, se dice" {
        $script:Pedidas = @()
        $r = Test-ComposerRepositorio -Url 'https://gitlab.ejemplo.com/g/marco.git' -Tipo vcs -Paquetes 'casa/marco' -Pedir { param($u, $c) $script:Pedidas += $u; [PSCustomObject]@{ Codigo = 200; Cuerpo = '' } }
        "$($script:Pedidas -join ',') $($r.Responde) $(@($r.Paquetes).Count)" | Should Be 'https://gitlab.ejemplo.com/g/marco.git/info/refs?service=git-upload-pack True 0'
        $r = Test-ComposerRepositorio -Url 'https://nexus.ejemplo.com/r' -Pedir { param($u, $c) [PSCustomObject]@{ Codigo = 404; Cuerpo = '' } }
        "$($r.Responde) $($r.Fallo.Tipo)" | Should Be 'True no-esta'
        (Test-ComposerRepositorio -Url 'https://nexus.ejemplo.com/r' -Pedir { param($u, $c) [PSCustomObject]@{ Codigo = 502; Cuerpo = '' } }).Fallo.Que | Should Be 'responde con un 502'
        $r = Test-ComposerRepositorio -Url 'https://nexus.ejemplo.com/r' -Pedir { param($u, $c) throw (New-Object System.Net.WebException('x', [System.Net.WebExceptionStatus]::NameResolutionFailure)) }
        "$($r.Responde) $($r.Fallo.Tipo)" | Should Be 'False dns'
    }

    It "de verdad, contra un servidor de mentira: un 401 no es un fallo de red, la clave llega por Basic, un puerto cerrado y una conexion segura que se corta" {
        $srv = ServidorFalso -Rutas @{ '/r/packages.json' = '200|{"metadata-url":"/r/p2/%package%.json"}'; '/r/p2/casa/marco.json' = '200|{}'; '/privado/packages.json' = '401|' }
        try {
            $p = Invoke-ComposerPeticion -Uri "http://127.0.0.1:$($srv.Puerto)/privado/packages.json"
            "$($p.Codigo)" | Should Be '401'
            $r = Test-ComposerRepositorio -Url "http://127.0.0.1:$($srv.Puerto)/r/" -Paquetes 'casa/marco', 'casa/otro'
            "$($r.Responde) $($r.Credenciales) $(($r.Paquetes | ForEach-Object { $_.Tiene }) -join ',')" | Should Be 'True no-hacen-falta True,False'
            # Por http la clave no se manda.
            [void](Test-ComposerRepositorio -Url "http://127.0.0.1:$($srv.Puerto)/privado/" -Usuario 'u' -Clave 'c')
            $srv.Visto['/privado/packages.json'] | Should BeExactly ''
            $p = Invoke-ComposerPeticion -Uri "http://127.0.0.1:$($srv.Puerto)/r/packages.json" -Cabeceras @{ Authorization = 'Basic eDp5' }
            "$($p.Codigo) $($srv.Visto['/r/packages.json'])" | Should BeExactly '200 Basic eDp5'
        }
        finally { Parar $srv }
        (Test-ComposerRepositorio -Url 'https://127.0.0.1:1/r/').Fallo.Tipo | Should Be 'conexion'
        $corta = ServidorFalso
        try { (Test-ComposerRepositorio -Url "https://127.0.0.1:$($corta.Puerto)/r/").Fallo.Tipo | Should Be 'tls' }
        finally { Parar $corta }
    }

    # Packagist de referencia: si tampoco llegas a el, no es solo el repositorio privado.
    It "que quiere decir: con Packagist y sin un repositorio, es ese servidor; sin ninguno, la salida de este equipo; todos responden, nada" {
        $bien = [PSCustomObject]@{ Responde = $true }
        $mal = [PSCustomObject]@{ Responde = $false; Fallo = [PSCustomObject]@{ Que = 'no encuentra ese nombre (DNS)' } }
        $vivo = [PSCustomObject]@{ Repo = [PSCustomObject]@{ Servidor = 'gitlab.ejemplo.com' }; Prueba = $bien; Muerto = $false }
        $caido = [PSCustomObject]@{ Repo = [PSCustomObject]@{ Servidor = 'nexus.ejemplo.com' }; Prueba = [PSCustomObject]@{ Responde = $false }; Muerto = $true }
        # Responde pero le falta algo (credenciales, un paquete): eso no es la red.
        $incompleto = [PSCustomObject]@{ Repo = [PSCustomObject]@{ Servidor = 'satis.ejemplo.com' }; Prueba = $bien; Muerto = $true }
        Get-ComposerDiagnosticoRed -Packagist $bien -Repos @($vivo, $caido, $incompleto) | Should Match '^Packagist responde: llegas a Internet\. Lo que falla es nexus\.ejemplo\.com o el camino'
        Get-ComposerDiagnosticoRed -Packagist $mal -Repos @($caido) | Should Match '^Tampoco llegas a Packagist \(no encuentra ese nombre \(DNS\)\): no es solo nexus\.ejemplo\.com, es la salida de este equipo'
        Get-ComposerDiagnosticoRed -Packagist $mal -Repos @($vivo) | Should Match '^Packagist no responde .*y los repositorios del proyecto si'
        Get-ComposerDiagnosticoRed -Packagist $bien -Repos @($vivo, $incompleto) | Should BeNullOrEmpty
    }

    It "lo que pide un composer.json: vendor/nombre de require y require-dev, sin php ni ext-*" {
        (Get-ComposerPaquetesPedidos -Json '{"require":{"php":">=8","ext-json":"*","casa/marco":"^2"},"require-dev":{"pub/log":"^1","casa/marco":"*"},"autoload":{"psr-4":{"":"src/"}}}') -join ',' | Should Be 'casa/marco,pub/log'
        @(Get-ComposerPaquetesPedidos -Json '{ roto').Count | Should Be 0
    }

    It "el comando: prueba cada uno y dice por que no responde; sin repositorios privados, nada (y en el %LOCALAPPDATA% que le toca)" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Set-ComposerAuth.ps1'
        $p = Join-Path $RaizTmp 'probar-proy'
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        # Packagist, de mentira tambien (CRIISDEVKIT_PACKAGIST): ninguna prueba sale a la red.
        $srv = ServidorFalso -Rutas @{ '/r/packages.json' = '200|{}'; '/pk/packages.json' = '200|{}' }
        $antes = $env:LOCALAPPDATA; $antesPk = $env:CRIISDEVKIT_PACKAGIST
        try {
            $env:LOCALAPPDATA = Join-Path $RaizTmp 'probar-lad'
            $env:CRIISDEVKIT_PACKAGIST = "http://127.0.0.1:$($srv.Puerto)/pk"
            [IO.File]::WriteAllText((Join-Path $p 'composer.json'), "{`"repositories`":[{`"type`":`"composer`",`"url`":`"http://127.0.0.1:$($srv.Puerto)/r/`"},{`"type`":`"composer`",`"url`":`"https://127.0.0.1:1/x/`"}]}")
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Probar 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match "Packagist \(127\.0\.0\.1:$($srv.Puerto)\): responde \(HTTP 200\)"
            $o | Should Match "(?s)127\.0\.0\.1:$($srv.Puerto) \(composer\).*?responde: si \(HTTP 200\).*?credenciales: no las pide"
            $o | Should Match '(?s)127\.0\.0\.1:1 \(composer\).*?responde: NO\. no acepta la conexion'
            $o | Should Match 'Packagist responde: llegas a Internet\. Lo que falla es 127\.0\.0\.1'
            # Sin Packagist tampoco: es la salida de este equipo.
            $env:CRIISDEVKIT_PACKAGIST = 'http://127.0.0.1:1/pk'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Probar 2>&1 | Out-String
            $o | Should Match 'Packagist \(127\.0\.0\.1:1\): NO responde'
            $o | Should Match 'Tampoco llegas a Packagist'
            # Los suyos responden y Packagist no: tambien es un problema (lo publico no se bajaria).
            [IO.File]::WriteAllText((Join-Path $p 'composer.json'), "{`"repositories`":[{`"type`":`"composer`",`"url`":`"http://127.0.0.1:$($srv.Puerto)/r/`"}]}")
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Probar 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match 'Packagist no responde .*y los repositorios del proyecto si'
            [IO.File]::WriteAllText((Join-Path $p 'composer.json'), '{"require":{"php":">=8"}}')
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Probar 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $o | Should Match 'no usa repositorios privados: nada que probar'
        }
        finally { $env:LOCALAPPDATA = $antes; $env:CRIISDEVKIT_PACKAGIST = $antesPk; Parar $srv }
    }
}

Describe "PHP: la 82 y la 83 prueban antes los repositorios privados, y la 82 se salta los que no responden" {

    $json = '{"name":"yo/app","require":{"casa/marco":"^2"},"autoload":{"psr-4":{"":"src/"}},"repositories":[{"packagist":false},{"type":"composer","url":"https://nexus.ejemplo.com/r/"},{"type":"vcs","url":"https://gitlab.ejemplo.com/g/m.git"},{"type":"path","url":"../x"}]}'
    function Repos { param($Texto) @((ConvertFrom-PhpJson -Texto $Texto)['repositories'] | ForEach-Object { if ($_.ContainsKey('url')) { "$($_['type']) $($_['url'])" } else { @($_.Keys)[0] + '=' + $_[@($_.Keys)[0]] } }) -join ' | ' }

    It "sin copia: fuera los que no responden (sin mirar mayusculas ni la barra final); lo demas, igual" {
        $r = ConvertTo-ComposerJsonSinMuertos -Json $json -Muertos 'https://GITLAB.ejemplo.com/g/m.git/'
        "$(Repos $r.Json) || $($r.PackagistEncendido)" | Should Be 'packagist=False | composer https://nexus.ejemplo.com/r/ | path ../x || False'
        $o = ConvertFrom-PhpJson -Texto $r.Json
        "$($o['require']['casa/marco']) $($o['autoload']['psr-4'][''])" | Should Be '^2 src/'
        ConvertTo-ComposerJsonSinMuertos -Json '{ roto' -Muertos 'x' | Should BeNullOrEmpty
    }

    It "si no queda ninguno de fuera y el proyecto apagaba Packagist, se enciende (en lista o en objeto)" {
        $r = ConvertTo-ComposerJsonSinMuertos -Json $json -Muertos 'https://nexus.ejemplo.com/r', 'https://gitlab.ejemplo.com/g/m.git'
        "$(Repos $r.Json) || $($r.PackagistEncendido)" | Should Be 'path ../x || True'
        $r = ConvertTo-ComposerJsonSinMuertos -Json '{"repositories":{"packagist.org":false,"casa":{"type":"composer","url":"https://nexus.ejemplo.com/r/"}}}' -Muertos 'https://nexus.ejemplo.com/r/'
        "$((ConvertFrom-PhpJson -Texto $r.Json).ContainsKey('repositories')) $($r.PackagistEncendido)" | Should Be 'False True'
        # Sin Packagist apagado no hay nada que encender.
        (ConvertTo-ComposerJsonSinMuertos -Json '{"repositories":[{"type":"vcs","url":"https://g.ejemplo.com/a"}]}' -Muertos 'https://g.ejemplo.com/a').PackagistEncendido | Should Be $false
    }

    It "con la copia, los que responden se quedan (y no salen como quitados)" {
        $copia = @([PSCustomObject]@{ Nombre = 'casa/marco'; Version = '2.0.0'; Carpeta = 'C:\c\casa\marco'; Requiere = @{}; Usable = $true })
        $plan = Get-ComposerCopiaPlan -Json $json -Paquetes $copia -EnPackagist { param($n) $false } -Vivos 'https://nexus.ejemplo.com/r'
        ($plan.Quitados -join ',') | Should Be 'https://gitlab.ejemplo.com/g/m.git'
        Repos (ConvertTo-ComposerJsonConCopia -Json $json -Plan $plan -Vivos 'https://nexus.ejemplo.com/r') | Should Be 'path C:/c/casa/marco | path ../x | composer https://nexus.ejemplo.com/r/'
        Repos (ConvertTo-ComposerJsonConCopia -Json $json -Plan $plan) | Should Be 'path C:/c/casa/marco | path ../x'
    }

    It "cada repositorio del proyecto, con su credencial guardada: muerto si no responde o no es lo que dice; la que no se descifra, se dice" {
        $p = Join-Path $RaizTmp 'avisar-proy'
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $p 'composer.json'), '{"repositories":[{"type":"composer","url":"https://nexus.ejemplo.com/r/"},{"type":"vcs","url":"https://gitlab.ejemplo.com/g/m.git"},{"type":"composer","url":"https://satis.ejemplo.com"},{"type":"composer","url":"https://otro.ejemplo.com"}]}')
        $a = Join-Path $RaizTmp 'avisar-credenciales.txt'
        [void](Set-ComposerCredencial -Servidor 'nexus.ejemplo.com' -Usuario 'mi.usuario' -Clave (ConvertTo-SecureString -String 'la clave' -AsPlainText -Force) -Archivo $a)
        Add-Content -LiteralPath $a -Value "basic`totro.ejemplo.com`tu`tdpapi:0102abcd" -Encoding UTF8
        $script:Pedidas = @()
        $pedir = { param($u, $c)
            $script:Pedidas += "$u|$($c['Authorization'])"
            switch -Wildcard ($u) {
                'https://nexus.*'  { [PSCustomObject]@{ Codigo = 200; Cuerpo = '{}' } }
                'https://gitlab.*' { throw (New-Object System.Net.WebException('x', [System.Net.WebExceptionStatus]::SendFailure)) }
                'https://satis.*'  { [PSCustomObject]@{ Codigo = 404; Cuerpo = '' } }
                default            { [PSCustomObject]@{ Codigo = 401; Cuerpo = '' } }
            } }
        $r = @(Test-ComposerRepositoriosDelProyecto -Proyecto $p -Archivo $a -Pedir $pedir)
        ($r | ForEach-Object { "$($_.Repo.Servidor) muerto=$($_.Muerto) [$($_.Usuario)] $($_.Prueba.Credenciales) nodesc=$($_.NoDescifrada)" }) -join ' | ' |
            Should Be 'nexus.ejemplo.com muerto=False [mi.usuario] valen nodesc=False | gitlab.ejemplo.com muerto=True []  nodesc=False | satis.ejemplo.com muerto=True []  nodesc=False | otro.ejemplo.com muerto=False [u] faltan nodesc=True'
        $script:Pedidas[0] | Should BeExactly ('https://nexus.ejemplo.com/r/packages.json|Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('mi.usuario:la clave')))
        $r[1].Prueba.Fallo.Tipo | Should Be 'tls'
    }

    It "la 82: prueba antes de decidir; la copia, solo si alguno no responde (o se da); sin copia, se salta los muertos" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpProject.ps1') -Raw
        $prueba = $t.IndexOf('Test-ComposerRepositoriosDelProyecto -Proyecto $carpeta')
        $usables = $t.IndexOf('$usables = Get-ComposerCopiasUsables -Dada:([bool]$Copia) -Muertos $muertos -SinCopia:$SinCopia')
        $temporal = $t.IndexOf('$tmp = Get-ComposerJsonTemporal -Json $textoJson -Plan $plan -Vivos $vivos -Muertos $muertos')
        "$($prueba -gt 0) $($prueba -lt $usables) $($usables -lt $temporal) $($temporal -lt $t.IndexOf('$instalar = {'))" | Should Be 'True True True True'
        $t | Should Match '\$temporal = \$tmp\.Json'
    }

    It "la 83: los que no responden, o con credenciales que no valen, cuentan como problema; con vendor\ ya instalado, solo se avisa" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpCheck.ps1') -Raw
        $t | Should Match "\`$conVendor = Test-Path -LiteralPath \(Join-Path \`$carpeta 'vendor\\autoload\.php'\) -PathType Leaf"
        $t | Should Match '(?s)if \(\$e -and \$e\.Muerto\) \{\s+\$hayMuertos = \$true\s+if \(-not \$conVendor\) \{ \$problemas\+\+ \}'
        $t | Should Match "(?s)if \(\`$e -and \`$e\.Prueba\.Credenciales -eq 'no-valen'\) \{\s+if \(-not \`$conVendor\) \{ \`$problemas\+\+ \}"
    }
}

# Como en las demas pruebas: la carpeta temporal se va al terminar. Sin esto se
# quedaba en %TEMP% una por ejecucion (250 en ocho meses, con las mutaciones).
Remove-Item -LiteralPath $RaizTmp -Recurse -Force -ErrorAction SilentlyContinue
