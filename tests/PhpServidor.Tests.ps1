#Requires -Version 5.1
<#
    Pruebas de lib\Php.ps1: el servidor de desarrollo (84: el puerto, el docroot, el
    .htaccess y su router, este con un PHP de verdad) y varios servicios a la vez, un
    sistema con su interfaz (99).

    Las demas de PHP, en los otros tests\Php*.Tests.ps1 (partidas por temas: con
    Run-Tests -Paralelo cada una va en su proceso); lo que comparten, en
    tests\Php.Comun.ps1.
#>

$RaizTmp = Join-Path ([IO.Path]::GetTempPath()) ("php-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $RaizTmp -Force | Out-Null
. (Join-Path $PSScriptRoot "Php.Comun.ps1")

Describe "PHP: elegir un puerto libre para el servidor" {

    It "devuelve el primero libre desde -Desde (predicado inyectado)" {
        # Ocupados el 8000, 8001 y 8002; libre el 8003.
        $ocupado = { param($p) $p -lt 8003 }
        Get-PuertoLibre -Desde 8000 -Ocupado $ocupado | Should Be 8003
    }

    It "si todos los del rango estan ocupados, devuelve nulo" {
        Get-PuertoLibre -Desde 8000 -Max 5 -Ocupado { param($p) $true } | Should BeNullOrEmpty
    }

    It "Test-PuertoOcupado: libre cuando no hay nada, ocupado cuando algo escucha" {
        # Un puerto efimero que reservamos nosotros: mientras escucha, ocupado.
        $l = New-Object System.Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0)
        $l.Start()
        $puerto = ([Net.IPEndPoint]$l.LocalEndpoint).Port
        try {
            Test-PuertoOcupado -Puerto $puerto | Should Be $true
        }
        finally { $l.Stop() }
        # Ya liberado: libre.
        Test-PuertoOcupado -Puerto $puerto | Should Be $false
    }
}

Describe "PHP: el docroot del servidor de desarrollo" {

    It "sirve la subcarpeta public si existe" {
        $proy = Join-Path $RaizTmp 'srv-public'
        New-Item -ItemType Directory -Path (Join-Path $proy 'public') -Force | Out-Null
        Get-PhpServerDocroot -Proyecto $proy | Should Be (Join-Path $proy 'public')
    }

    It "sin public, sirve la raiz del proyecto" {
        $proy = Join-Path $RaizTmp 'srv-plano'
        New-Item -ItemType Directory -Path $proy -Force | Out-Null
        Get-PhpServerDocroot -Proyecto $proy | Should Be $proy
    }

    It "un fichero 'public' (no carpeta) no cuenta: sirve la raiz" {
        $proy = Join-Path $RaizTmp 'srv-ficheropublic'
        New-Item -ItemType Directory -Path $proy -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $proy 'public'), 'x')   # un archivo, no una carpeta
        Get-PhpServerDocroot -Proyecto $proy | Should Be $proy
    }
}

Describe "PHP: el servidor (84) hace lo que haria Apache con el .htaccess" {

    $dir = Join-Path $RaizTmp 'htaccess'
    function Htaccess { param([string]$Nombre, [string]$Texto)
        $d = Join-Path $dir $Nombre
        New-Item -ItemType Directory -Path $d -Force | Out-Null
        if ($Texto) { [IO.File]::WriteAllText((Join-Path $d '.htaccess'), $Texto) }
        return $d
    }

    It "sin .htaccess, nada" {
        Get-PhpHtaccess -Docroot (Htaccess 'sin' '') | Should BeNullOrEmpty
    }

    It "el de Phalcon: todo a index.php con _url=/... y la consulta detras; lo que no deja servir; la cabecera Authorization ya la pasa php -S" {
        $h = Get-PhpHtaccess -Docroot (Htaccess 'phalcon' @'
RewriteCond %{HTTP:Authorization} ^(.*)
RewriteRule .* - [e=HTTP_AUTHORIZATION:%1]
<IfModule mod_rewrite.c>
    RewriteEngine On
    RewriteCond %{REQUEST_FILENAME} !-f
    RewriteRule ^((?s).*)$ index.php?_url=/$1 [QSA,L]
</IfModule>

<FilesMatch "(\.(bak|config|ini|log|json|sql)|~)$">
    RedirectMatch 404 $
</FilesMatch>
'@)
        $r = @($h.Reglas)
        $r.Count | Should Be 1
        "$($r[0].Patron)|$($r[0].Negado)|$($r[0].NoMayusculas)|$($r[0].Front)|$($r[0].Consulta)|$($r[0].Qsa)|$($r[0].NoCarpetas)" | Should Be '^((?s).*)$|False|False|index.php|_url=/$1|True|False'
        @($h.Bloqueos) -join ' ' | Should Be '(\.(bak|config|ini|log|json|sql)|~)$'
        "$(@($h.NoImitado).Count)|$($h.Variables.Count)|$($h.Ini.Count)" | Should Be '0|0|0'
    }

    It "el de Laravel: sin consulta y sin tocar las carpetas que existen; su redireccion de la barra final no se imita, y se dice" {
        $h = Get-PhpHtaccess -Docroot (Htaccess 'laravel' @'
<IfModule mod_rewrite.c>
    <IfModule mod_negotiation.c>
        Options -MultiViews -Indexes
    </IfModule>

    RewriteEngine On

    # Handle Authorization Header
    RewriteCond %{HTTP:Authorization} .
    RewriteRule .* - [E=HTTP_AUTHORIZATION:%{HTTP:Authorization}]

    # Redirect Trailing Slashes If Not A Folder...
    RewriteCond %{REQUEST_FILENAME} !-d
    RewriteCond %{REQUEST_URI} (.+)/$
    RewriteRule ^ %1 [L,R=301]

    # Send Requests To Front Controller...
    RewriteCond %{REQUEST_FILENAME} !-d
    RewriteCond %{REQUEST_FILENAME} !-f
    RewriteRule ^ index.php [L]
</IfModule>
'@)
        $r = @($h.Reglas)
        $r.Count | Should Be 1
        "$($r[0].Patron)|$($r[0].Front)|$($r[0].Consulta)|$($r[0].Qsa)|$($r[0].NoCarpetas)" | Should Be '^|index.php||False|True'
        @($h.NoImitado) -join ';' | Should Be 'RewriteRule ^ %1 [L,R=301]'
    }

    It "el de Symfony (%{ENV:BASE}/index.php), un patron negado con NC, y <Files> con comodines; una redireccion a un .php no es el front" {
        $h = Get-PhpHtaccess -Docroot (Htaccess 'varios' @'
RewriteRule ^viejo$ /nuevo.php [R=301,L]
RewriteRule !\.(js|css|png)$ %{ENV:BASE}/index.php [NC,L]
<Files ".env">
    Require all denied
</Files>
<Files "*.ini">
    Order allow,deny
    Deny from all
</Files>
<FilesMatch "\.(css|js)$">
    Header set Cache-Control "max-age=3600"
</FilesMatch>
'@)
        @($h.Reglas).Count | Should Be 1
        $r = @($h.Reglas)[0]
        "$($r.Patron)|$($r.Negado)|$($r.NoMayusculas)|$($r.Front)" | Should Be '\.(js|css|png)$|True|True|index.php'
        @($h.Bloqueos) -join ' ' | Should Be '^\.env$ ^.*\.ini$'
        @($h.NoImitado) -join ';' | Should Be 'RewriteRule ^viejo$ /nuevo.php [R=301,L];Header'
    }

    It "SetEnv y php_value / php_flag (on/off como 1/0); lo que no sabe hacer, se dice una vez" {
        $h = Get-PhpHtaccess -Docroot (Htaccess 'env' @'
SetEnv APP_ENV "desarrollo"
SetEnv APP_DEBUG
php_value memory_limit 512M
php_value error_log "C:\logs\app log.txt"
php_flag display_errors On
php_admin_flag log_errors off
Header set X-Uno 1
Header set X-Dos 2
ErrorDocument 404 /404.html
'@)
        (@($h.Variables.Keys) | ForEach-Object { "$_=$($h.Variables[$_])" }) -join '|' | Should Be 'APP_ENV=desarrollo|APP_DEBUG='
        (@($h.Ini.Keys) | ForEach-Object { "$_=$($h.Ini[$_])" }) -join '|' | Should Be 'memory_limit=512M|error_log=C:\logs\app log.txt|display_errors=1|log_errors=0'
        @($h.NoImitado) -join ';' | Should Be 'Header;ErrorDocument'
    }

    $h = [PSCustomObject]@{
        Reglas    = @([PSCustomObject]@{ Patron = '^(.*)$'; Negado = $false; NoMayusculas = $true; Front = 'index.php'; Consulta = 'r=$1'; Qsa = $true; NoCarpetas = $true })
        Bloqueos  = @('\.ini$', '^\.env$')
        Variables = [ordered]@{ APP_ENV = 'dev' }
        Ini       = [ordered]@{ memory_limit = '512M' }
        NoImitado = @('Header')
    }

    It "lo que recibe el router: nada sin .htaccess ni variables (php -S como siempre)" {
        Get-PhpServidorPlan -Htaccess $null -Variables @() | Should BeNullOrEmpty
        Get-PhpServidorPlan -Htaccess $null | Should BeNullOrEmpty
        ConvertTo-Json -InputObject (Get-PhpServidorPlan -Htaccess $null -Variables @('A_B', '')) -Compress | Should Be '{"reglas":[],"bloqueo":"","variables":["A_B"]}'
    }

    It "lo que recibe el router: las reglas en una lista aunque sea una, y los bloqueos en una sola expresion" {
        ConvertTo-Json -InputObject (Get-PhpServidorPlan -Htaccess $h -Variables @('X')) -Compress -Depth 5 |
            Should Be '{"reglas":[{"patron":"^(.*)$","negado":false,"nc":true,"front":"index.php","consulta":"r=$1","qsa":true,"noCarpetas":true}],"bloqueo":"(?:\\.ini$)|(?:^\\.env$)","variables":["X"]}'
    }

    It "al arrancar dice que hace y que no" {
        (Get-PhpHtaccessResumen -Htaccess $h) -join "`n" | Should Be (@(
            'lo que no es un archivo ni una carpeta va a index.php?r=$1  (^(.*)$)'
            'no sirve (404) los archivos que encajan con: \.ini$  ^\.env$'
            'no sirve nada que empiece por punto (.git, .env, el propio .htaccess)'
            'SetEnv: APP_ENV'
            'php_value: memory_limit=512M'
            'no se imita: Header') -join "`n")
    }

    It "Start-PhpServer: sus variables mandan sobre las SetEnv, los php_value van con -d, y el router solo si hace falta (-SinHtaccess, sin el .htaccess)" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpServer.ps1') -Raw
        $t | Should Match '\$ht = if \(\$SinHtaccess\) \{ \$null \} else \{ Get-PhpHtaccess -Docroot \$raiz \}'
        $t | Should Match 'if \(\$variables -contains \$k\) \{ continue \}'
        $t | Should Match "argsPhp \+= @\('-d', `"\`$k=\`$\(\`$ht\.Ini\[\`$k\]\)`"\)"
        $t | Should Match '(?s)\$plan = Get-PhpServidorPlan -Htaccess \$ht -Variables \$variables\s+if \(\$plan\) \{\s+\$env:CRIISDEVKIT_SERVIDOR = ConvertTo-Json -InputObject \$plan -Compress -Depth 5\s+\$argsPhp \+= \$PhpServidorRouter'
        $t | Should Match '& \$phpExe @argsPhp'
        Test-Path -LiteralPath $PhpServidorRouter | Should Be $true
        Split-Path -Parent $PhpServidorRouter | Should Be (Join-Path $KitRoot 'lib\php')
    }
}

Describe "PHP: el router del servidor (84), con un PHP de verdad" {

    # Lo que hace el router (lib\php\servidor-router.php) solo se prueba con un
    # php.exe: el de CRIISDEVKIT_PRUEBAS_PHP, o el del PATH. Sin ninguno, estas se
    # saltan, y Run-Tests lo dice (ver docs\desarrollo.md).
    $phpReal = $env:CRIISDEVKIT_PRUEBAS_PHP
    if (-not $phpReal) { $phpReal = @(Get-Command php.exe -CommandType Application -ErrorAction SilentlyContinue | ForEach-Object { $_.Source })[0] }
    $sin = -not ($phpReal -and (Test-Path -LiteralPath $phpReal -PathType Leaf))

    # Una app de las de Apache: index.php (front) que dice lo que ve, y lo que no
    # se debe servir nunca.
    $app = Join-Path $RaizTmp 'router-app'
    foreach ($d in 'lib', 'css', 'sub', '.git', '.well-known') { New-Item -ItemType Directory -Path (Join-Path $app $d) -Force | Out-Null }
    $ve = '"kit" => count(array_filter(array_keys(get_defined_vars()), function ($n) { return strpos($n, "__kit") === 0; }))'
    $archivos = @{
        'index.php'        = "<?php require_once './lib/x.php'; header('Content-Type: application/json'); echo json_encode(['app' => 'index', 'x' => X_OK, 'get' => `$_GET, 'script' => `$_SERVER['SCRIPT_NAME'], 'sf' => `$_SERVER['SCRIPT_FILENAME'], 'self' => `$_SERVER['PHP_SELF'], 'pi' => isset(`$_SERVER['PATH_INFO']) ? `$_SERVER['PATH_INFO'] : null, 'cwd' => basename(getcwd()), 'auth' => isset(`$_SERVER['HTTP_AUTHORIZATION']) ? `$_SERVER['HTTP_AUTHORIZATION'] : null, 'cfg' => isset(`$_SERVER['KITPRUEBA_CFG']) ? `$_SERVER['KITPRUEBA_CFG'] : null, $ve]);"
        'api.php'          = "<?php echo json_encode(['app' => 'api', 'get' => `$_GET, 'script' => `$_SERVER['SCRIPT_NAME']]);"
        'info.php'         = "<?php echo json_encode(['app' => 'info', 'cfg' => isset(`$_SERVER['KITPRUEBA_CFG']) ? `$_SERVER['KITPRUEBA_CFG'] : null, $ve]);"
        'lib\x.php'        = "<?php define('X_OK', true);"
        'sub\index.php'    = '<?php echo "SUB";'
        'css\estilo.css'   = 'body{color:red}'
        'config.json'      = '{"clave":"NO-DEBE-VERSE"}'
        'DATOS.JSON'       = '{"clave":"NO-DEBE-VERSE"}'
        '.env'             = 'DB_PASSWORD=NO-DEBE-VERSE'
        '.git\config'      = '[core] NO-DEBE-VERSE'
        '.well-known\x.txt' = 'conocido'
        '.htaccess'        = "RewriteCond %{REQUEST_FILENAME} !-f`r`nRewriteRule ^((?s).*)$ index.php?_url=/`$1 [QSA,L]`r`n<FilesMatch `"(\.(ini|log|json)|~)$`">`r`n    RedirectMatch 404 `$`r`n</FilesMatch>`r`n"
    }
    foreach ($k in $archivos.Keys) { [IO.File]::WriteAllText((Join-Path $app $k), $archivos[$k]) }

    # Dos servidores: el del .htaccess (como lo pone Start-PhpServer) y uno con
    # reglas a mano (NC, sin QSA, !-d, y una que no encaja con todo).
    $planA = Get-PhpServidorPlan -Htaccess (Get-PhpHtaccess -Docroot $app) -Variables @('KITPRUEBA_CFG')
    $planB = [ordered]@{
        reglas    = @(
            [ordered]@{ patron = '^api/(.*)$'; negado = $false; nc = $true; front = 'api.php'; consulta = 'r=$1'; qsa = $false; noCarpetas = $false }
            [ordered]@{ patron = '^([a-z/]*)$'; negado = $false; nc = $false; front = 'index.php'; consulta = ''; qsa = $false; noCarpetas = $true })
        bloqueo   = ''
        variables = @('KITPRUEBA_CFG')
    }
    $servidores = @{}
    if (-not $sin) {
        # Desde un puerto al azar: con dos copias de la suite a la vez (las
        # mutaciones), cada una habla con su servidor y no con el de la otra.
        $desde = Get-Random -Minimum 20000 -Maximum 60000
        foreach ($n in 'A', 'B') {
            $puerto = Get-PuertoLibre -Desde $desde -Max 200
            $desde = $puerto + 1
            $env:KITPRUEBA_CFG = 'C:\cfg\app.json'
            $env:CRIISDEVKIT_SERVIDOR = ConvertTo-Json -InputObject $(if ($n -eq 'A') { $planA } else { $planB }) -Compress -Depth 5
            try {
                $proc = Start-Process -FilePath $phpReal -ArgumentList @('-n', '-S', "127.0.0.1:$puerto", '-t', "`"$app`"", "`"$PhpServidorRouter`"") -PassThru -WindowStyle Hidden
            }
            finally { Remove-Item Env:\CRIISDEVKIT_SERVIDOR, Env:\KITPRUEBA_CFG -ErrorAction SilentlyContinue }
            $servidores[$n] = @{ Puerto = $puerto; Proc = $proc }
        }
        foreach ($s in $servidores.Values) {
            for ($i = 0; $i -lt 50 -and -not (Test-PuertoOcupado -Puerto $s.Puerto); $i++) { Start-Sleep -Milliseconds 100 }
        }
    }

    # La peticion tal cual, por un socket: sin proxy, y sin que .NET arregle la
    # ruta (quita el punto final, por ejemplo).
    function Pide { param([string]$Servidor, [string]$Ruta, [string[]]$Cabeceras = @())
        $c = New-Object Net.Sockets.TcpClient('127.0.0.1', $servidores[$Servidor].Puerto)
        try {
            $s = $c.GetStream()
            $b = [Text.Encoding]::ASCII.GetBytes("GET $Ruta HTTP/1.0`r`nHost: 127.0.0.1`r`n$((@($Cabeceras) | ForEach-Object { "$_`r`n" }) -join '')`r`n")
            $s.Write($b, 0, $b.Length)
            $r = (New-Object IO.StreamReader($s)).ReadToEnd()
        }
        finally { $c.Close() }
        $partes = $r -split "`r`n`r`n", 2
        return [PSCustomObject]@{ Estado = [int](($partes[0] -split ' ')[1]); Cuerpo = "$($partes[1])" }
    }
    function Json { param([string]$Servidor, [string]$Ruta, [string[]]$Cabeceras = @())
        $r = Pide $Servidor $Ruta $Cabeceras
        # Lo que suelte el Should no puede salir con el resultado: con un array,
        # $j.get seria el metodo Get del array y no la propiedad.
        $null = $r.Estado | Should Be 200
        return ($r.Cuerpo | ConvertFrom-Json)
    }

    It "lo que no es un archivo va a index.php con _url=/<ruta> y la consulta detras, como si lo hubieran pedido a el" -Skip:$sin {
        $j = Json 'A' '/api/v1/pedidos?pagina=2' @('Authorization: Bearer abc')
        "$($j.app)|$($j.get._url)|$($j.get.pagina)|$($j.script)|$($j.self)|$($j.pi)|$($j.cwd)|$($j.x)|$($j.auth)" | Should Be 'index|/api/v1/pedidos|2|/index.php|/index.php||router-app|True|Bearer abc'
        # Con la ruta de verdad (realpath): en el CI, %TEMP% viene con nombres cortos (RUNNER~1).
        "$($j.sf -match '\\router-app\\index\.php$')|$(Test-Path -LiteralPath $j.sf -PathType Leaf)" | Should Be 'True|True'
        # Una carpeta que existe tambien va al front (sin !-d), no a su index.php.
        "$((Json 'A' '/sub/').app)|$((Json 'A' '/sub/').get._url)|$((Json 'A' '/').get._url)" | Should Be 'index|/sub/|/'
    }

    It "lo que existe se sirve tal cual: un estatico, y un .php que no es el front" -Skip:$sin {
        $r = Pide 'A' '/css/estilo.css'
        "$($r.Estado)|$($r.Cuerpo)" | Should Be '200|body{color:red}'
        (Json 'A' '/info.php').app | Should Be 'info'
    }

    It "lo que su FilesMatch no deja servir da 404, se pida como se pida" -Skip:$sin {
        # DATOS.JSON se llama asi de verdad: su FilesMatch (\.json$) lo coge sin distinguir
        # mayusculas, que en Windows da igual como se escriba un nombre.
        $rutas = @('/config.json', '/CONFIG.JSON', '/./config.json', '/sub/../config.json', '/config.json::$DATA', '/config.json%3a%3a$DATA', '/DATOS.JSON', '/datos.json')
        $corto = (New-Object -ComObject Scripting.FileSystemObject).GetFile((Join-Path $app 'config.json')).ShortName
        if ($corto -ne 'config.json') { $rutas += "/$corto" }
        foreach ($ruta in $rutas) {
            $r = Pide 'A' $ruta
            "$ruta=$($r.Cuerpo -match 'NO-DEBE-VERSE')" | Should Be "$ruta=False"
        }
        (Pide 'A' '/config.json').Estado | Should Be 404
        (Pide 'A' '/CONFIG.JSON').Estado | Should Be 404
        # Uno que no existe no es un archivo: va a la app, como en Apache.
        (Json 'A' '/no/existe.json').get._url | Should Be '/no/existe.json'
    }

    It "nunca sirve lo que empieza por punto (.env, .git, el .htaccess); .well-known si" -Skip:$sin {
        foreach ($ruta in '/.env', '/.git/config', '/.htaccess', '/css/../.env', '/.ENV') {
            $r = Pide 'A' $ruta
            "$ruta=$($r.Estado)|$($r.Cuerpo -match 'NO-DEBE-VERSE|RewriteRule')" | Should Be "$ruta=404|False"
        }
        (Pide 'A' '/.well-known/x.txt').Cuerpo | Should Be 'conocido'
    }

    It "las variables del proyecto, tambien en `$_SERVER; y la app no ve nada del router" -Skip:$sin {
        $j = Json 'A' '/x'
        "$($j.cfg)|$($j.kit)" | Should Be 'C:\cfg\app.json|0'
        $i = Json 'A' '/info.php'
        "$($i.cfg)|$($i.kit)" | Should Be 'C:\cfg\app.json|0'
    }

    It "reglas a mano: NC; sin QSA la consulta original se va; sin consulta se queda; !-d deja la carpeta a php -S" -Skip:$sin {
        $a = Json 'B' '/API/uno?y=1'
        "$($a.app)|$($a.get.r)|$($a.get.y)|$($a.script)" | Should Be 'api|uno||/api.php'
        $o = Json 'B' '/otra/cosa?z=2'
        "$($o.app)|$($o.get.z)|$($o.get._url)" | Should Be 'index|2|'
        (Pide 'B' '/sub/').Cuerpo | Should Be 'SUB'
    }

    It "sin .htaccess que lo bloquee, el archivo se sirve; con ':' y sin regla que lo coja, 404 (no llega al disco)" -Skip:$sin {
        (Pide 'B' '/config.json').Cuerpo | Should Match 'NO-DEBE-VERSE'
        $r = Pide 'B' '/config.json::$DATA'
        "$($r.Estado)|$($r.Cuerpo -match 'NO-DEBE-VERSE')" | Should Be '404|False'
        (Json 'B' '/info.php').kit | Should Be 0
    }

    foreach ($s in $servidores.Values) { if ($s.Proc) { Stop-Process -Id $s.Proc.Id -Force -ErrorAction SilentlyContinue } }
}

Describe "PHP: varios servicios a la vez, un sistema (99)" {

    # La lista, en la temporal: nunca la de quien pasa las pruebas.
    $PhpServiciosArchivo = Join-Path $RaizTmp 'php-servicios.txt'
    AfterEach { Remove-Item -LiteralPath $PhpServiciosArchivo -Force -ErrorAction SilentlyContinue }
    $dir = Join-Path $RaizTmp 'servicios'
    $uno = Join-Path $dir 'api-uno'; $dos = Join-Path $dir 'api-dos'; $tres = Join-Path $dir 'api-tres'
    foreach ($d in $uno, $dos, $tres) { New-Item -ItemType Directory -Path $d -Force | Out-Null }

    It "se apuntan con su puerto (uno por carpeta), en un sistema; se sustituyen y se quitan" {
        Set-PhpServicio -Proyecto "$uno\" -Puerto 8081
        Set-PhpServicio -Proyecto $dos -Puerto 8082
        Set-PhpServicio -Proyecto $tres -Puerto 9000 -Sistema 'otro sistema'
        (@(Get-PhpServicios) | ForEach-Object { "$($_.Sistema)|$(Split-Path -Leaf $_.Proyecto)|$($_.Puerto)" }) -join ' ; ' | Should Be 'principal|api-uno|8081 ; principal|api-dos|8082 ; otro sistema|api-tres|9000'
        (@(Get-PhpServicios -Sistema 'principal') | ForEach-Object { $_.Puerto }) -join ',' | Should Be '8081,8082'
        # Otra vez la misma carpeta: se sustituye (puerto y sistema).
        Set-PhpServicio -Proyecto $uno -Puerto 9001 -Sistema 'otro sistema'
        (@(Get-PhpServicios -Sistema 'otro sistema') | ForEach-Object { "$(Split-Path -Leaf $_.Proyecto)=$($_.Puerto)" }) -join ',' | Should Be 'api-tres=9000,api-uno=9001'
        Set-PhpServicio -Proyecto $uno -Quitar
        Set-PhpServicio -Proyecto $dos -Quitar
        Set-PhpServicio -Proyecto $tres -Quitar
        Test-Path -LiteralPath $PhpServiciosArchivo | Should Be $false
    }

    It "dos del mismo sistema no van en el mismo puerto (de dos sistemas, si); puerto y nombre que no valen; lo mal escrito se ignora" {
        Set-PhpServicio -Proyecto $uno -Puerto 8081
        { Set-PhpServicio -Proyecto $dos -Puerto 8081 } | Should Throw 'El puerto 8081 ya es de'
        Set-PhpServicio -Proyecto $dos -Puerto 8081 -Sistema 'otro'
        { Set-PhpServicio -Proyecto $tres -Puerto 70000 } | Should Throw 'de 1 a 65535'
        { Set-PhpServicio -Proyecto $tres -Puerto 8083 -Sistema "con`ttab" } | Should Throw 'no vale como nombre de sistema'
        Add-Content -LiteralPath $PhpServiciosArchivo -Value "basura`r`nprincipal`tC:\x`tochenta`r`nprincipal`tC:\y`t0" -Encoding UTF8
        @(Get-PhpServicios).Count | Should Be 2
    }

    It "el plan: con que PHP ira cada uno, y si no puede (puerto ocupado, sin carpeta, sin PHP)" {
        Mock Select-KitPhp {
            switch (Split-Path -Leaf $Proyecto) {
                'api-uno' { [PSCustomObject]@{ Php = 'x'; Version = '7.4.33'; Error = $null; Fijada = '7.4' } }
                'api-dos' { [PSCustomObject]@{ Php = $null; Version = $null; Error = 'fijada-no-instalada'; Fijada = '7.4' } }
                default   { [PSCustomObject]@{ Php = 'y'; Version = '8.2.36'; Error = $null; Fijada = $null } }
            }
        }
        Set-PhpServicio -Proyecto $uno -Puerto 8081
        Set-PhpServicio -Proyecto $dos -Puerto 8082
        Set-PhpServicio -Proyecto $tres -Puerto 8083
        Set-PhpServicio -Proyecto (Join-Path $dir 'ya-no-esta') -Puerto 8084
        $plan = @(Get-PhpServiciosPlan -Sistema 'principal' -Ocupado { param($p) $p -eq 8083 })
        ($plan | ForEach-Object { "$($_.Puerto)=$($_.Estado)/$($_.Php)" }) -join ' ' | Should Be '8081=listo/7.4.33 8082=sin-php/ 8083=ocupado/8.2.36 8084=no-existe/'
        $plan[1].Error | Should Be 'tiene fijado PHP 7.4, que no esta instalado:  .\bin\setup\Setup-PhpEnv.bat -PhpVersion 7.4'
        @(Get-PhpServiciosPlan -Sistema 'no-hay').Count | Should Be 0
    }

    It "para parar: solo los php -S del kit en esos puertos, y la ventana de su Start-PhpServer" {
        $kitPhp = Join-Path $PhpRoot 'php-8.3\php.exe'
        $procesos = @(
            [PSCustomObject]@{ ProcessId = 10; ParentProcessId = 1;  Name = 'powershell.exe'; ExecutablePath = 'C:\Windows\powershell.exe'; CommandLine = 'powershell -NoExit -File "C:\kit\scripts\start\Start-PhpServer.ps1" -Path "C:\p\uno" -Puerto 8081' }
            [PSCustomObject]@{ ProcessId = 11; ParentProcessId = 10; Name = 'php.exe'; ExecutablePath = $kitPhp; CommandLine = "`"$kitPhp`" -S 127.0.0.1:8081 -t C:\p\uno C:\kit\lib\php\servidor-router.php" }
            [PSCustomObject]@{ ProcessId = 20; ParentProcessId = 2;  Name = 'powershell.exe'; ExecutablePath = 'C:\Windows\powershell.exe'; CommandLine = 'powershell -File Start-PhpServer.ps1 -Puerto 8082' }
            [PSCustomObject]@{ ProcessId = 21; ParentProcessId = 20; Name = 'php.exe'; ExecutablePath = $kitPhp; CommandLine = "`"$kitPhp`" -d memory_limit=1G -S `"0.0.0.0:8082`" -t C:\p\dos" }
            [PSCustomObject]@{ ProcessId = 30; ParentProcessId = 3;  Name = 'php.exe'; ExecutablePath = 'C:\xampp\php\php.exe'; CommandLine = 'C:\xampp\php\php.exe -S 127.0.0.1:8081' }
            [PSCustomObject]@{ ProcessId = 40; ParentProcessId = 4;  Name = 'php.exe'; ExecutablePath = $kitPhp; CommandLine = "`"$kitPhp`" -S 127.0.0.1:9000" }
            [PSCustomObject]@{ ProcessId = 50; ParentProcessId = 5;  Name = 'php.exe'; ExecutablePath = $kitPhp; CommandLine = "`"$kitPhp`" composer.phar install" }
            [PSCustomObject]@{ ProcessId = 60; ParentProcessId = 6;  Name = 'powershell.exe'; ExecutablePath = 'C:\Windows\powershell.exe'; CommandLine = 'powershell -File Otra.ps1' }
            # La 84 de otro servicio (el de :9000): su ventana no se cierra.
            [PSCustomObject]@{ ProcessId = 70; ParentProcessId = 7;  Name = 'powershell.exe'; ExecutablePath = 'C:\Windows\powershell.exe'; CommandLine = 'powershell -File Start-PhpServer.ps1 -Puerto 9000' })
        $procesos[5].ParentProcessId = 70
        $r = Get-PhpServidoresParaParar -Procesos $procesos -Puertos @(8081, 8082)
        "$(@($r.Php | ForEach-Object { $_.ProcessId }) -join ',')|$(@($r.Ventanas | ForEach-Object { $_.ProcessId }) -join ',')" | Should Be '11,21|10,20'
    }

    # Abrir la ventana no es que arranque: la 99 espera a que cada uno responda.
    It "despues de abrirlos, espera a que cada puerto escuche (-Segundos como mucho entre todos); el que responde ya no se vuelve a probar" {
        $veces = @{}
        $probar = { param($p) $veces[$p] = 1 + [int]$veces[$p]; $p -eq 9101 -and $veces[$p] -ge 2 }.GetNewClosure()
        # La pausa cuenta: con -Segundos 1 son unas 20; si no mirara -Segundos, no pararia.
        $esperas = New-Object System.Collections.ArrayList
        $esperar = { [void]$esperas.Add(1); if ($esperas.Count -gt 200) { throw 'no para: no mira -Segundos' }; Start-Sleep -Milliseconds 50 }.GetNewClosure()
        $r = @(Wait-PhpServicios -Puertos 9101, 9102 -Segundos 1 -Probar $probar -Esperar $esperar)
        (@($r | ForEach-Object { "$($_.Puerto):$($_.Responde)" }) -join ',') | Should Be '9101:True,9102:False'
        "$($veces[9101]) $($veces[9102] -gt 2)" | Should Be '2 True'
        @(Wait-PhpServicios -Puertos @() -Probar { throw 'no' }).Count | Should Be 0
        # Con uno de verdad: un puerto que escucha.
        $l = New-Object System.Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0); $l.Start()
        try { (@(Wait-PhpServicios -Puertos $l.LocalEndpoint.Port -Segundos 5))[0].Responde | Should Be $true }
        finally { $l.Stop() }
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpServicios.ps1') -Raw
        $t.IndexOf('Wait-PhpServicios -Puertos') | Should BeGreaterThan $t.IndexOf("Start-Process -FilePath 'powershell.exe'")
        $t | Should Match 'else \{ \$mal\+\+; Write-Log "NO responde: '
    }

    It "levantar: solo los que estan listos, cada uno en su ventana con la 84, que se queda abierta si no arranca; sin navegador, salvo la interfaz" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpServicios.ps1') -Raw
        $t | Should Match "(?s)if \(\`$e\.Estado -eq 'listo'\) \{.*?Start-Process -FilePath 'powershell\.exe' -ArgumentList \(Get-PhpServicioArgumentos -Servicio \`$e -Servidor \`$servidor\)"
        $t | Should Match "\`$servidor = Join-Path \`$PSScriptRoot 'Start-PhpServer\.ps1'"
        $api = Get-PhpServicioArgumentos -Servicio ([PSCustomObject]@{ Proyecto = 'C:\mi sis\api'; Puerto = 9101; Interfaz = $false }) -Servidor 'C:\kit\Start-PhpServer.ps1'
        ($api -join ' ') | Should BeExactly '-NoProfile -NoExit -ExecutionPolicy Bypass -File "C:\kit\Start-PhpServer.ps1" -Path "C:\mi sis\api" -Puerto 9101 -SinNavegador'
        $web = Get-PhpServicioArgumentos -Servicio ([PSCustomObject]@{ Proyecto = 'C:\mi sis\web'; Puerto = 9000; Interfaz = $true }) -Servidor 'C:\kit\Start-PhpServer.ps1'
        "$($web -contains '-SinNavegador') $($web[-1])" | Should Be 'False 9000'
    }

    # Estaba dos veces en el comando (al agregar y al levantarlos).
    It "el sistema si no se dice: el unico que hay; al agregar el primero, 'principal'; con varios, hay que decirlo" {
        (Resolve-PhpSistema -Nombre ' ventas ' -Sistemas @('a', 'b')).Nombre | Should Be 'ventas'
        (Resolve-PhpSistema -Nombre '' -Sistemas @('a')).Nombre | Should Be 'a'
        (Resolve-PhpSistema -Nombre '' -Sistemas @() -AlAgregar).Nombre | Should Be 'principal'
        (Resolve-PhpSistema -Nombre '' -Sistemas @()).Error | Should Match 'no hay servicios'
        $v = Resolve-PhpSistema -Nombre '' -Sistemas @('a', 'b') -AlAgregar
        "$($v.Nombre)|$($v.Error)" | Should Be '|Hay varios sistemas (a, b): di cual con  -Sistema <nombre>'
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpServicios.ps1') -Raw
        ([regex]::Matches($t, '\$cual = Resolve-PhpSistema -Nombre \$nombre -Sistemas \$sistemas')).Count | Should Be 2
    }

    It "la 84 titula su ventana con el puerto y el proyecto (y la deja como estaba)" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpServer.ps1') -Raw
        $t | Should Match '\$Host\.UI\.RawUI\.WindowTitle = "php -S :\$Puerto  \$\(Split-Path -Leaf \$carpeta\)"'
        $t | Should Match 'if \(\$tituloAntes\) \{ try \{ \$Host\.UI\.RawUI\.WindowTitle = \$tituloAntes \}'
    }

    # Para cambiar lo que el servidor lee al arrancar (variables, .htaccess, su PHP)
    # se bajaban todos y se volvian a levantar, y eso tarda.
    It "reiniciar uno: cual es (su numero, su puerto, su carpeta, su nombre, o un trozo que solo lleve uno)" {
        $plan = @(
            [PSCustomObject]@{ Proyecto = 'C:\s\api-uno'; Puerto = 8081 }
            [PSCustomObject]@{ Proyecto = 'C:\s\api-dos'; Puerto = 8082 }
            [PSCustomObject]@{ Proyecto = 'C:\s\web\dist'; Puerto = 8000 })
        foreach ($caso in @(
            @{ T = '1'; E = 'api-uno' }; @{ T = '8082'; E = 'api-dos' }; @{ T = 'C:\s\web\dist\'; E = 'dist' }
            @{ T = 'API-DOS'; E = 'api-dos' }; @{ T = ' "dist" '; E = 'dist' }; @{ T = 'uno'; E = 'api-uno' })) {
            $r = Resolve-PhpServicioElegido -Plan $plan -Texto $caso.T
            "$($caso.T)=$(Split-Path -Leaf $r.Servicio.Proyecto)|$($r.Error)" | Should BeExactly "$($caso.T)=$($caso.E)|"
        }
        (Resolve-PhpServicioElegido -Plan $plan -Texto 'api').Error | Should BeExactly "'api' lo llevan varios (api-uno, api-dos): di su numero o su puerto."
        (Resolve-PhpServicioElegido -Plan $plan -Texto 'nada').Error | Should BeExactly "Ninguno es 'nada'. Los que hay: api-uno, api-dos, dist."
        (Resolve-PhpServicioElegido -Plan $plan -Texto '7').Error | Should BeExactly 'Ninguno es el 7: ni su numero en la lista (del 1 al 3) ni su puerto.'
        (Resolve-PhpServicioElegido -Plan $plan -Texto '  ').Error | Should Match '^Di cual'
        $null -eq (Resolve-PhpServicioElegido -Plan $plan -Texto 'api').Servicio | Should Be $true
        # Su nombre entero manda sobre un trozo: 'web' es la de 'web', aunque 'web-viejo' tambien lo lleve.
        $dos = @([PSCustomObject]@{ Proyecto = 'C:\s\web-viejo'; Puerto = 1 }, [PSCustomObject]@{ Proyecto = 'C:\s\web'; Puerto = 2 })
        (Resolve-PhpServicioElegido -Plan $dos -Texto 'web').Servicio.Puerto | Should Be 2
    }

    # Parado con Ctrl+C, su ventana (-NoExit) se quedaba abierta, y al reiniciarlo habia una de mas.
    It "reiniciar uno: su ventana de antes, aunque su php ya no este; ni la de otro puerto ni una consola sin -NoExit" {
        $v = { param($Id, $Linea) [PSCustomObject]@{ ProcessId = $Id; ParentProcessId = 1; Name = 'powershell.exe'; ExecutablePath = 'C:\Windows\powershell.exe'; CommandLine = $Linea } }
        $procesos = @(
            (& $v 1 'powershell.exe -NoProfile -NoExit -ExecutionPolicy Bypass -File "C:\kit\scripts\start\Start-PhpServer.ps1" -Path "C:\p\uno" -Puerto 8081 -SinNavegador')
            (& $v 2 'powershell.exe -NoProfile -NoExit -ExecutionPolicy Bypass -File "C:\kit\scripts\start\Start-PhpServer.ps1" -Path "C:\p\dos" -Puerto 80810 -SinNavegador')
            (& $v 3 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\kit\scripts\start\Start-PhpServer.ps1" -Puerto 8081')
            (& $v 4 'powershell.exe -NoExit -File Otra.ps1 -Puerto 8081')
            (& $v 5 'powershell.exe -NoProfile -NoExit -ExecutionPolicy Bypass -File "C:\kit\scripts\start\Start-PhpServer.ps1" -Path "C:\web" -Puerto "8081"')
            [PSCustomObject]@{ ProcessId = 6; ParentProcessId = 1; Name = 'php.exe'; ExecutablePath = 'C:\x\php.exe'; CommandLine = 'php -NoExit Start-PhpServer.ps1 -Puerto 8081' })
        (@(Get-PhpVentanasDelPuerto -Procesos $procesos -Puerto 8081 | ForEach-Object { $_.ProcessId }) -join ',') | Should Be '1,5'
    }

    It "reiniciar uno, el comando: solo su puerto, espera a que lo suelte, lo levanta sin navegador y espera a que responda; uno de otro programa no se toca" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpServicios.ps1') -Raw
        $t | Should Match ("(?s)if \(\`$Reiniciar\) \{.*?\`$procesos = @\(Get-PhpProcesos\)\s+\`$enMarcha = Get-PhpServidoresParaParar -Procesos \`$procesos -Puertos @\(\[int\]\`$e\.Puerto\)" +
            "\s+if \(-not @\(\`$enMarcha\.Php\)\.Count -and \`$e\.Estado -eq 'ocupado'\) \{[^}]*exit 1 \}" +
            ".*?foreach \(\`$proceso in @\(\`$enMarcha\.Php\) \+ @\(\`$enMarcha\.Ventanas\) \+ @\(Get-PhpVentanasDelPuerto -Procesos \`$procesos -Puerto \(\[int\]\`$e\.Puerto\)\)\) \{\s+Stop-Process -Id \`$proceso\.ProcessId" +
            ".*?Test-PuertoOcupado -Puerto \(\[int\]\`$e\.Puerto\)" +
            ".*?if \(\`$argumentos -notcontains '-SinNavegador'\) \{ \`$argumentos \+= '-SinNavegador' \}" +
            ".*?Start-Process -FilePath 'powershell\.exe' -ArgumentList \`$argumentos" +
            ".*?Wait-PhpServicios -Puertos @\(\[int\]\`$e\.Puerto\)")
        # Antes de parar todos (y de levantarlos todos): no llega a ninguno de los dos.
        $t.IndexOf('if ($Reiniciar) {') | Should BeLessThan $t.IndexOf('if ($Parar) {')
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Start-PhpServicios.ps1'
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = Join-Path $RaizTmp 'reiniciar-lad'
            $null = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Agregar -Path $uno -Puerto 18281 2>&1
            $null = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Agregar -Path $dos -Puerto 18282 2>&1
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Reiniciar -Path 'nada' 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match "Ninguno es 'nada'\. Los que hay: api-uno, api-dos\."
            # Sin decir cual: la lista numerada, y la pregunta (sin nadie delante, nada).
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Reiniciar 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match ('(?s)  1  :18281 +' + [regex]::Escape($uno) + '.*  2  :18282 +' + [regex]::Escape($dos) + '.*Di cual')
            # Su carpeta ya no esta: no se levanta.
            $ido = Join-Path $RaizTmp 'reiniciar-ido'; New-Item -ItemType Directory -Path $ido -Force | Out-Null
            $null = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Agregar -Path $ido -Puerto 18283 2>&1
            Remove-Item -LiteralPath $ido -Recurse -Force
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Reiniciar -Path 3 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match 'No se puede levantar http://127\.0\.0\.1:18283  \(reiniciar-ido\): su carpeta ya no existe'
        }
        finally { $env:LOCALAPPDATA = $antes }
    }

    It "el comando: agrega, lista y quita en el %LOCALAPPDATA% que le toca; sin puerto no agrega" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Start-PhpServicios.ps1'
        $lad = Join-Path $RaizTmp 'servicios-lad'
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = $lad
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Lista 2>&1 | Out-String
            $o | Should Match 'Todavia no hay servicios apuntados'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Agregar -Path $uno 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match 'Falta su puerto'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Agregar -Path $uno -Puerto 8081 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $o | Should Match ([regex]::Escape("Agregado a 'principal': $uno, en el puerto 8081."))
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Agregar -Path $dos -Puerto 8081 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match 'El puerto 8081 ya es de'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Lista 2>&1 | Out-String
            $o | Should Match "Sistema 'principal':"
            $o | Should Match ([regex]::Escape(":8081   $uno"))
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Quitar -Path $uno 2>&1 | Out-String
            $o | Should Match 'Quitado:'
            Test-Path -LiteralPath (Join-Path $lad 'CriisDevKit\php-servicios.txt') | Should Be $false
        }
        finally { $env:LOCALAPPDATA = $antes }
    }
}

Describe "PHP: la interfaz de un sistema llama a sus APIs de este equipo (99, -Interfaz)" {

    It "los comentarios en JavaScript: # no lo es, y `...` es una cadena" {
        $l = @('x = 1; # no es comentario en js', 'var s = `a // b`; // c')
        ((Get-PhpComentarios -Lineas $l -Js) | ForEach-Object { ($_ | ForEach-Object { "$($_[0])-$($_[1])" }) -join ',' }) -join '|' | Should Be '|18-22'
        ((Get-PhpComentarios -Lineas $l) | ForEach-Object { ($_ | ForEach-Object { "$($_[0])-$($_[1])" }) -join ',' }) -join '|' | Should Be '7-31|11-22'
    }

    It "la interfaz se apunta como un servicio mas, marcada; las lineas de antes (sin marca) siguen valiendo" {
        $a = Join-Path $RaizTmp 'interfaz-servicios.txt'
        Remove-Item -LiteralPath $a -Force -ErrorAction SilentlyContinue
        Set-PhpServicio -Proyecto 'C:\sis\api-uno' -Puerto 8081 -Archivo $a
        Set-PhpServicio -Proyecto 'C:\sis\web\dist' -Puerto 8000 -Interfaz -Archivo $a
        Add-Content -LiteralPath $a -Value "principal`tC:\sis\otra`t8082`tno-se-que" -Encoding UTF8
        (@(Get-PhpServicios -Archivo $a) | ForEach-Object { "$($_.Proyecto):$($_.Puerto):$($_.Interfaz)" }) -join '|' | Should Be 'C:\sis\api-uno:8081:False|C:\sis\web\dist:8000:True|C:\sis\otra:8082:False'
        # Se vuelve a apuntar sin -Interfaz: deja de serlo; y la marca de los demas se conserva.
        Set-PhpServicio -Proyecto 'C:\sis\api-uno' -Puerto 8083 -Archivo $a
        (@(Get-PhpServicios -Archivo $a) | Where-Object { $_.Interfaz } | ForEach-Object { $_.Proyecto }) -join '|' | Should Be 'C:\sis\web\dist'
        Set-PhpServicio -Proyecto 'C:\sis\web\dist' -Puerto 8000 -Archivo $a
        @(Get-PhpServicios -Archivo $a | Where-Object { $_.Interfaz }).Count | Should Be 0
    }

    It "que cambia: las direcciones con el puerto de una API de este equipo, a 127.0.0.1 (y http); ni las demas, ni lo comentado, ni sus librerias" {
        $w = Join-Path $RaizTmp 'interfaz-web'
        if (Test-Path -LiteralPath $w) { Remove-Item -LiteralPath $w -Recurse -Force }
        foreach ($d in 'app', 'data', 'lib') { New-Item -ItemType Directory -Path (Join-Path $w $d) -Force | Out-Null }
        [IO.File]::WriteAllText((Join-Path $w 'app\apis.js'), (@(
            'var apis = {'
            "  api: 'http://10.0.0.5:9101/',"
            "  otra: 'http://10.0.0.5:9100/api/',"
            "  // vieja: 'http://10.0.0.9:9101/',"
            "  segura: 'https://srv.ejemplo.com:9102/api', ya: 'http://127.0.0.1:9103/api',"
            "  dos: `"http://a.ejemplo.com:9103/x`" + 'http://b.ejemplo.com:9101',"
            "  sinPuerto: 'http://srv.ejemplo.com/api', mas: 'http://10.0.0.5:91010/'"
            '};') -join "`r`n"))
        [IO.File]::WriteAllText((Join-Path $w 'data\conf.json'), '{"url": "http://h.ejemplo.com:9102/api"}')
        [IO.File]::WriteAllText((Join-Path $w 'lib\x.js'), "var u = 'http://10.0.0.5:9101/';")
        [IO.File]::WriteAllText((Join-Path $w 'notas.txt'), 'http://10.0.0.5:9101/')
        $servicios = @{ 9101 = 'api-uno'; 9102 = 'api-dos'; 9103 = 'api-tres' }
        $c = @(Get-PhpInterfazCambios -Carpeta $w -Servicios $servicios)
        ($c | ForEach-Object { "$($_.Archivo):$($_.Linea) $($_.Despues.Trim())" }) -join "`n" | Should BeExactly (@(
            "app\apis.js:2 api: 'http://127.0.0.1:9101/',"
            "app\apis.js:5 segura: 'http://127.0.0.1:9102/api', ya: 'http://127.0.0.1:9103/api',"
            "app\apis.js:6 dos: `"http://127.0.0.1:9103/x`" + 'http://127.0.0.1:9101',"
            'data\conf.json:1 {"url": "http://127.0.0.1:9102/api"}') -join "`n")
        $c[2].Que | Should Be 'a tu api-tres de este equipo (:9103); a tu api-uno de este equipo (:9101)'
        # La que ya llama a 127.0.0.1 (ya:) no es un cambio.
        $c[1].Que | Should Be 'a tu api-dos de este equipo (:9102)'
        @(Get-PhpInterfazCambios -Carpeta $w -Servicios @{}).Count | Should Be 0
        # Y se aplica y se deshace como lo de la 83.
        $base = Join-Path $RaizTmp 'interfaz-copias'
        $r = Invoke-PhpAdaptacion -Carpeta $w -Cambios $c -Base $base
        "$($r.Archivos -join ',')" | Should Be 'app\apis.js,data\conf.json'
        @(Get-PhpInterfazCambios -Carpeta $w -Servicios $servicios).Count | Should Be 0
        (Restore-PhpAdaptacion -Carpeta $w -Base $base).Restaurados.Count | Should Be 2
        [IO.File]::ReadAllText((Join-Path $w 'app\apis.js')) | Should Match "api: 'http://10\.0\.0\.5:9101/'"
    }

    It "las demas APIs: a que servidores van (solo las direcciones con puerto, sin las de este equipo ni lo comentado), y llevarlas a otro con su puerto y su http(s)" {
        $w = Join-Path $RaizTmp 'interfaz-servidores-web'
        if (Test-Path -LiteralPath $w) { Remove-Item -LiteralPath $w -Recurse -Force }
        New-Item -ItemType Directory -Path $w -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $w 'apis.js'), (@(
            'var apis = {'
            "  uno: 'http://10.0.0.5:9101/',"
            "  dos: 'http://10.0.0.5:9100/api/',"
            "  tres: 'https://SRV.ejemplo.com:9200/x', cuatro: 'http://10.0.0.5:9201/',"
            "  // cinco: 'http://otro.ejemplo.com:9300/',"
            "  sso: 'https://login.ejemplo.com/api/sso', yo: 'http://127.0.0.1:9400/'"
            '};') -join "`r`n"))
        (@(Get-PhpInterfazServidores -Carpeta $w -Puertos 9101) | ForEach-Object { "$($_.Host)=$($_.Direcciones)" }) -join ' ' | Should Be '10.0.0.5=2 srv.ejemplo.com=1'
        $c = @(Get-PhpInterfazCambios -Carpeta $w -Servicios @{ 9101 = 'api-uno' } -Servidores @{ '10.0.0.5' = '10.9.9.9'; 'SRV.ejemplo.com' = 'qa.ejemplo.com' })
        ($c | ForEach-Object { "$($_.Linea) $($_.Despues.Trim())" }) -join "`n" | Should BeExactly (@(
            "2 uno: 'http://127.0.0.1:9101/',"
            "3 dos: 'http://10.9.9.9:9100/api/',"
            "4 tres: 'https://qa.ejemplo.com:9200/x', cuatro: 'http://10.9.9.9:9201/',") -join "`n")
        $c[2].Que | Should Be 'al servidor qa.ejemplo.com (antes srv.ejemplo.com); al servidor 10.9.9.9 (antes 10.0.0.5)'
        # Al mismo servidor, nada.
        @(Get-PhpInterfazCambios -Carpeta $w -Servidores @{ '10.0.0.5' = '10.0.0.5' }).Count | Should Be 0
    }

    It "lo que se contesto se recuerda por interfaz (y el servidor nuevo ya no se pregunta); que es un servidor" {
        $a = Join-Path $RaizTmp 'interfaz-servidores-guardados.txt'
        Remove-Item -LiteralPath $a -Force -ErrorAction SilentlyContinue
        Set-PhpInterfazServidorGuardado -Interfaz 'C:\web\dist\' -Viejo '10.0.0.5' -Nuevo '10.9.9.9' -Archivo $a
        Set-PhpInterfazServidorGuardado -Interfaz 'C:\otra' -Viejo 'srv' -Nuevo 'srv' -Archivo $a
        $g = Get-PhpInterfazServidoresGuardados -Interfaz 'C:\web\dist' -Archivo $a
        (@($g.Keys | Sort-Object | ForEach-Object { "$_=$($g[$_])" }) -join ' ') | Should Be '10.0.0.5=10.9.9.9 10.9.9.9=10.9.9.9'
        Set-PhpInterfazServidorGuardado -Interfaz 'C:\web\dist' -Viejo '10.0.0.5' -Nuevo '10.0.0.5' -Archivo $a
        $g = Get-PhpInterfazServidoresGuardados -Interfaz 'C:\web\dist' -Archivo $a
        (@($g.Keys | Sort-Object | ForEach-Object { "$_=$($g[$_])" }) -join ' ') | Should Be '10.0.0.5=10.0.0.5 10.9.9.9=10.9.9.9'
        (Get-PhpInterfazServidoresGuardados -Interfaz 'C:\otra' -Archivo $a)['srv'] | Should Be 'srv'
        foreach ($caso in @(@('10.1.2.3', $true), @('qa.ejemplo.com', $true), @('http://x', $false), @('x:80', $false), @('', $false))) {
            "$($caso[0])=$(Test-PhpNombreServidor $caso[0])" | Should Be "$($caso[0])=$($caso[1])"
        }
    }

    # La 99 la leia y analizaba dos veces en cada arranque (servidores y cambios).
    It "la interfaz se lee una vez (Get-PhpInterfazDirecciones), sin lo comentado; de ahi salen sus servidores, lo que cambia y lo que se pregunta, sin volver a leerla" {
        $w = Join-Path $RaizTmp 'interfaz-una-lectura'; New-Item -ItemType Directory -Path $w -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $w 'apis.js'), "var a = 'http://10.0.0.5:9101/x', b = 'https://srv.ejemplo.com:9102/'; // c = 'http://10.0.0.9:9103/'`r`nvar d = 'http://localhost:9104/';")
        $d = @(Get-PhpInterfazDirecciones -Carpeta $w)
        (@($d | ForEach-Object { "$($_.Archivo):$($_.Linea):$($_.Indice):$($_.Esquema)://$($_.Host):$($_.Puerto)" }) -join '|') | Should Be 'apis.js:1:9:http://10.0.0.5:9101|apis.js:1:39:https://srv.ejemplo.com:9102|apis.js:2:9:http://localhost:9104'
        # Sin la carpeta, todo sale de lo ya leido.
        Remove-Item -LiteralPath $w -Recurse -Force
        (@(Get-PhpInterfazServidores -Carpeta $w -Puertos 9101 -Direcciones $d | ForEach-Object { "$($_.Host):$($_.Direcciones)" }) -join ',') | Should Be 'srv.ejemplo.com:1'
        $c = @(Get-PhpInterfazCambios -Carpeta $w -Servicios @{ 9101 = 'api-uno' } -Servidores @{ 'srv.ejemplo.com' = 'qa.ejemplo.com' } -Direcciones $d)
        "$($c.Count)|$($c[0].Linea)|$($c[0].Despues)|$($c[0].Que)" | Should BeExactly "1|1|var a = 'http://127.0.0.1:9101/x', b = 'https://qa.ejemplo.com:9102/'; // c = 'http://10.0.0.9:9103/'|a tu api-uno de este equipo (:9101); al servidor qa.ejemplo.com (antes srv.ejemplo.com)"
        $n = Resolve-PhpInterfazServidores -Interfaz $w -Puertos 9101 -Direcciones $d -Preguntar { 'otro.ejemplo.com' } -Archivo (Join-Path $RaizTmp 'interfaz-una-lectura.txt')
        $n['srv.ejemplo.com'] | Should Be 'otro.ejemplo.com'
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpServicios.ps1') -Raw
        $t | Should Match '\$direcciones = @\(Get-PhpInterfazDirecciones -Carpeta \$i\.Proyecto\)'
        ([regex]::Matches($t, '-Direcciones \$direcciones')).Count | Should Be 2
    }

    It "la 99: el servidor de las demas se pregunta la primera vez (o con -CambiarServidor) y se recuerda; con -Apuntar no se pregunta; lo que no es un servidor no vale" {
        $w = Join-Path $RaizTmp 'interfaz-servidores'
        New-Item -ItemType Directory -Path $w -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $w 'apis.js'), "var a = 'http://10.0.0.5:9101/', b = 'http://10.0.0.5:9200/x', c = 'http://otro.ejemplo.com:9300/y';")
        $arch = Join-Path $RaizTmp 'interfaz-servidores.txt'; Remove-Item -LiteralPath $arch -Force -ErrorAction SilentlyContinue
        $pregs = New-Object System.Collections.ArrayList
        $respuestas = @{ '10.0.0.5' = 'qa.ejemplo.com'; 'otro.ejemplo.com' = '' }
        $preguntar = { param($p) [void]$pregs.Add($p); $respuestas[[regex]::Match($p, ' van a ([^ ]+)\. A que').Groups[1].Value] }.GetNewClosure()
        # La primera vez se pregunta por cada uno (Intro = el mismo: no cambia).
        $n = Resolve-PhpInterfazServidores -Interfaz $w -Puertos 9101 -Preguntar $preguntar -Archivo $arch
        "$($pregs.Count)|$(@($n.Keys) -join ',')|$($n['10.0.0.5'])" | Should Be '2|10.0.0.5|qa.ejemplo.com'
        # Despues, lo recordado, sin preguntar.
        $n = Resolve-PhpInterfazServidores -Interfaz $w -Puertos 9101 -Preguntar $preguntar -Archivo $arch
        "$($pregs.Count)|$($n['10.0.0.5'])" | Should Be '2|qa.ejemplo.com'
        # Con -CambiarServidor, otra vez: Intro deja lo de antes.
        $respuestas['10.0.0.5'] = ''
        $n = Resolve-PhpInterfazServidores -Interfaz $w -Puertos 9101 -Preguntar $preguntar -Archivo $arch -CambiarServidor
        "$($pregs.Count)|$($n['10.0.0.5'])" | Should Be '4|qa.ejemplo.com'
        # Lo que no es un servidor no vale: se quedan donde estan.
        $respuestas['10.0.0.5'] = 'http://malo:80'
        $n = Resolve-PhpInterfazServidores -Interfaz $w -Puertos 9101 -Preguntar $preguntar -Archivo $arch -CambiarServidor
        "$($pregs.Count)|$($n.Count)" | Should Be '6|0'
        # Con -Apuntar no hay a quien preguntar: lo que no se sabe se queda donde esta.
        $n = Resolve-PhpInterfazServidores -Interfaz $w -Puertos 9101 -Preguntar $preguntar -Archivo (Join-Path $RaizTmp 'interfaz-servidores-nuevo.txt') -Apuntar
        "$($pregs.Count)|$($n.Count)" | Should Be '6|0'
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpServicios.ps1') -Raw
        $t | Should Match '\$servidoresNuevos = Resolve-PhpInterfazServidores -Interfaz \$i\.Proyecto -Puertos @\(\$locales\.Keys\) -CambiarServidor:\$CambiarServidor -Apuntar:\$Apuntar'
        $t | Should Match 'Get-PhpInterfazCambios -Carpeta \$i\.Proyecto -Servicios \$locales -Servidores \$servidoresNuevos'
        $t | Should Match '\$hechos = @\(Restore-PhpAdaptacionTodas -Carpeta \$i\.Proyecto\)'
    }

    It "la 99: al levantar, lo que cambia en la interfaz se ensena y se pregunta (salvo -Apuntar); -Desapuntar lo deja como estaba; la interfaz, en el navegador" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpServicios.ps1') -Raw
        # (El de levantarlos todos; el de reiniciar uno no toca la interfaz.)
        $t.IndexOf('Get-PhpInterfazCambios -Carpeta $i.Proyecto -Servicios $locales') | Should BeLessThan $t.IndexOf("Start-Process -FilePath 'powershell.exe' -ArgumentList (Get-PhpServicioArgumentos -Servicio `$e -Servidor `$servidor)")
        $t | Should Match '(?s)if \(\$Apuntar -or \(Read-KitSiNo .*?\)\) \{\s+\$res = Invoke-PhpAdaptacion -Carpeta \$i\.Proyecto -Cambios \$cambios'
        $t | Should Match '(?s)if \(\$Desapuntar\) \{.*?Restore-PhpAdaptacionTodas -Carpeta \$i\.Proyecto'
        $t | Should Match '\$locales = Get-PhpServiciosLocales -Plan \$plan'
        # Las APIs de este equipo, por su puerto: la interfaz no es una.
        $plan = @([PSCustomObject]@{ Proyecto = 'C:\sis\api-uno'; Puerto = 9101; Interfaz = $false }, [PSCustomObject]@{ Proyecto = 'C:\sis\web\dist'; Puerto = 9000; Interfaz = $true }, [PSCustomObject]@{ Proyecto = 'C:\sis\api-dos'; Puerto = '9102'; Interfaz = $false })
        $l = Get-PhpServiciosLocales -Plan $plan
        (@($l.Keys | Sort-Object | ForEach-Object { "$($_):$($l[$_])" }) -join ',') | Should Be '9101:api-uno,9102:api-dos'
        $l[9102] | Should Be 'api-dos'
    }

    It "en la lista de la 99, la interfaz son archivos estaticos: sin version de PHP (las APIs, con la suya)" {
        $casos = @(
            @{ S = @{ Proyecto = 'C:\sis\api-uno';  Puerto = 9101; Interfaz = $false; Php = '8.4'; Estado = 'listo' };     T = '  :9101   C:\sis\api-uno  (PHP 8.4)'; C = 'Gray' }
            @{ S = @{ Proyecto = 'C:\sis\api-uno';  Puerto = 9101; Interfaz = $false; Php = '7.4'; Estado = 'ocupado' };   T = '  :9101   C:\sis\api-uno  (PHP 7.4; su puerto ya esta ocupado (levantado))'; C = 'Green' }
            @{ S = @{ Proyecto = 'C:\sis\web\dist'; Puerto = 9000; Interfaz = $true;  Php = '8.4'; Estado = 'listo' };     T = '  :9000   C:\sis\web\dist  (archivos estaticos)  [interfaz]'; C = 'Gray' }
            @{ S = @{ Proyecto = 'C:\sis\web\dist'; Puerto = 9000; Interfaz = $true;  Php = '8.4'; Estado = 'ocupado' };   T = '  :9000   C:\sis\web\dist  (archivos estaticos; su puerto ya esta ocupado (levantado))  [interfaz]'; C = 'Green' }
            @{ S = @{ Proyecto = 'C:\sis\web\dist'; Puerto = 9000; Interfaz = $true;  Php = $null; Estado = 'no-existe' }; T = '  :9000   C:\sis\web\dist  (su carpeta ya no existe)  [interfaz]'; C = 'Red' }
            # Sin PHP tampoco se sirve la interfaz: el servidor es el de PHP.
            @{ S = @{ Proyecto = 'C:\sis\web\dist'; Puerto = 9000; Interfaz = $true;  Php = $null; Estado = 'sin-php'; Error = 'no hay ningun PHP instalado (la 80)' }; T = '  :9000   C:\sis\web\dist  (no hay ningun PHP instalado (la 80))  [interfaz]'; C = 'Red' }
        )
        foreach ($c in $casos) {
            $l = Format-PhpServicioLinea -Servicio ([PSCustomObject]$c.S)
            $l.Texto | Should BeExactly $c.T
            $l.Color | Should BeExactly $c.C
        }
        # Y es lo que escribe la 99.
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpServicios.ps1') -Raw
        $t | Should Match '\$l = Format-PhpServicioLinea -Servicio \$e\s+Write-Host \$l\.Texto -ForegroundColor \$l\.Color'
    }

    It "el comando: -Agregar -Interfaz la marca, -Lista la ensena; -Desapuntar sin interfaz lo dice (en el %LOCALAPPDATA% que le toca)" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Start-PhpServicios.ps1'
        $w = Join-Path $RaizTmp 'interfaz-cmd-web'; $api = Join-Path $RaizTmp 'interfaz-cmd-api'
        foreach ($d in $w, $api) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = Join-Path $RaizTmp 'interfaz-lad'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Agregar -Path $api -Puerto 18081 2>&1 | Out-String
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Desapuntar 2>&1 | Out-String
            $o | Should Match 'no tiene interfaz'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Agregar -Path $w -Puerto 18000 -Interfaz 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $o | Should Match 'como su interfaz'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Lista 2>&1 | Out-String
            $o | Should Match ':18000 .*\[interfaz\]'
            $o | Should Not Match ':18081 .*\[interfaz\]'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Desapuntar 2>&1 | Out-String
            $o | Should Match 'no tenia nada cambiado por el kit'
        }
        finally { $env:LOCALAPPDATA = $antes }
    }
}

Describe "PHP: el estado de un sistema, todo junto (99, -Estado)" {

    $base = Join-Path $RaizTmp 'estado'
    $PhpServiciosArchivo = Join-Path $base 'php-servicios.txt'
    $PhpAdaptarCopias = Join-Path $base 'copias'
    $PhpInterfazServidoresArchivo = Join-Path $base 'php-interfaz-servidores.txt'
    $ComposerCredencialesArchivo = Join-Path $base 'composer-credenciales.txt'
    function Set-Archivo { param($Ruta, $Texto) New-Item -ItemType Directory -Path (Split-Path -Parent $Ruta) -Force | Out-Null; [IO.File]::WriteAllText($Ruta, $Texto) }

    It "el vendor, contra su composer.lock: falta, al dia, distinto (le faltan o con otra version), sin lock; sin paquetes no hace falta" {
        $p = Join-Path $base 'vendor-casos'
        Get-ComposerVendorEstado -Proyecto $p | ForEach-Object { $_.Estado } | Should BeExactly 'no-hace-falta'
        Set-Archivo (Join-Path $p 'composer.json') '{ "require": { "php": ">=7.4", "ext-json": "*" } }'
        (Get-ComposerVendorEstado -Proyecto $p).Estado | Should BeExactly 'no-hace-falta'
        Set-Archivo (Join-Path $p 'composer.json') '{ "require": { "acme/uno": "^1.0" }, "require-dev": { "acme/prueba": "^3.0" } }'
        (Get-ComposerVendorEstado -Proyecto $p).Estado | Should BeExactly 'falta'
        Set-Archivo (Join-Path $p 'vendor\autoload.php') '<?php'
        Set-Archivo (Join-Path $p 'vendor\composer\installed.json') '{ "packages": [ { "name": "Acme/Uno", "version": "1.2.0", "install-path": "../acme/uno" }, { "name": "acme/prueba", "version": "3.1.0", "install-path": "../acme/prueba" } ] }'
        $v = Get-ComposerVendorEstado -Proyecto $p
        "$($v.Estado) $($v.Paquetes)" | Should BeExactly 'sin-lock 2'
        # Los de packages-dev cuentan; un metapaquete no esta en vendor y no falta.
        Set-Archivo (Join-Path $p 'composer.lock') '{ "packages": [ { "name": "acme/uno", "version": "1.2.0" }, { "name": "acme/todo", "version": "1.0.0", "type": "metapackage" } ], "packages-dev": [ { "name": "acme/prueba", "version": "3.1.0" } ] }'
        (Get-ComposerVendorEstado -Proyecto $p).Estado | Should BeExactly 'al-dia'
        Set-Archivo (Join-Path $p 'composer.lock') '{ "packages": [ { "name": "acme/uno", "version": "1.3.0" }, { "name": "acme/dos", "version": "2.0.0" } ], "packages-dev": [ { "name": "acme/prueba", "version": "3.2.0" } ] }'
        $v = Get-ComposerVendorEstado -Proyecto $p
        "$($v.Estado)|$($v.Faltan -join ',')|$(@($v.OtraVersion | ForEach-Object { "$($_.Nombre) $($_.EnLock)>$($_.Hay)" }) -join ',')" | Should BeExactly 'distinto|acme/dos|acme/uno 1.3.0>1.2.0,acme/prueba 3.2.0>3.1.0'
        Set-Archivo (Join-Path $p 'composer.lock') 'no es json'
        (Get-ComposerVendorEstado -Proyecto $p).Estado | Should BeExactly 'sin-lock'
    }

    # Un sistema entero: dos APIs con el mismo repositorio privado, su interfaz y
    # una carpeta que ya no esta.
    $uno = Join-Path $base 'sis\api-uno'; $dos = Join-Path $base 'sis\api-dos'; $web = Join-Path $base 'sis\web'
    $repo = '"repositories": [ { "type": "composer", "url": "https://repo.ejemplo.test/repository/php/" } ]'
    Set-Archivo (Join-Path $uno 'composer.json') "{ `"require`": { `"acme/uno`": `"^1.0`" }, $repo }"
    Set-Archivo (Join-Path $uno 'composer.lock') '{ "packages": [ { "name": "acme/uno", "version": "1.2.0" }, { "name": "acme/dos", "version": "2.0.0" } ] }'
    Set-Archivo (Join-Path $uno 'vendor\autoload.php') '<?php'
    Set-Archivo (Join-Path $uno 'vendor\composer\installed.json') '{ "packages": [ { "name": "acme/uno", "version": "1.2.0", "install-path": "../acme/uno" } ] }'
    Set-Archivo (Join-Path $uno 'config.json') '{ "db": { "host": "", "dbname": "ventas", "username": "app", "password": "" } }'
    Set-Archivo (Join-Path $uno 'index.php') '<?php $x = $config->historico->dbname;'
    Set-Archivo (Join-Path $dos 'composer.json') "{ `"require`": { `"acme/uno`": `"^1.0`" }, $repo }"
    Set-Archivo (Join-Path $dos 'composer.lock') '{ "packages": [ { "name": "acme/uno", "version": "1.2.0" } ] }'
    Set-Archivo (Join-Path $dos 'vendor\autoload.php') '<?php'
    Set-Archivo (Join-Path $dos 'vendor\composer\installed.json') '{ "packages": [ { "name": "acme/uno", "version": "1.2.0", "install-path": "../acme/uno" } ] }'
    Set-Archivo (Join-Path $dos 'config.json') '{ "db": { "host": "localhost", "dbname": "ventas", "username": "app", "password": "x" } }'
    # La 83 cambio su codigo y no se ha deshecho.
    $adaptado = Join-Path $PhpAdaptarCopias 'api-dos-20261217-103000\adaptacion.txt'
    Set-Archivo $adaptado "proyecto`t$dos`r`na.php`tABC`r`nb.php`tDEF`r`n"
    $fecha = Get-Date -Year 2026 -Month 12 -Day 17 -Hour 10 -Minute 30 -Second 0
    (Get-Item -LiteralPath $adaptado).LastWriteTime = $fecha
    # La interfaz: una a la api-uno que aun va a su servidor, una a la api-dos ya
    # cambiada a este equipo, dos a otro servidor, una a uno que se dijo cambiar y
    # una al que se dijo (ese se queda: no "pasa a" si mismo).
    Set-Archivo (Join-Path $web 'config.js') "var c = {`n a: 'http://servidor-apis:8081/api/',`n b: 'http://127.0.0.1:8082/api/',`n c: 'http://servidor-apis:9300/x', d: 'https://servidor-apis:9301/y',`n e: 'http://srv-viejo:9400/z', f: 'http://srv-nuevo:9500/w'`n};"
    Set-PhpInterfazServidorGuardado -Interfaz $web -Viejo 'srv-viejo' -Nuevo 'srv-nuevo'
    Set-PhpServicio -Proyecto $uno -Puerto 8081
    Set-PhpServicio -Proyecto $dos -Puerto 8082
    Set-PhpServicio -Proyecto $web -Puerto 8000 -Interfaz
    Set-PhpServicio -Proyecto (Join-Path $base 'sis\ya-no-esta') -Puerto 8083

    Mock Select-KitPhp {
        switch (Split-Path -Leaf $Proyecto) {
            'api-uno' { [PSCustomObject]@{ Php = 'x'; Version = '8.4.1'; Motivo = 'proyecto'; Restriccion = '^8.1'; Error = $null } }
            'api-dos' { [PSCustomObject]@{ Php = 'x'; Version = '7.4.33'; Motivo = 'fijada'; Restriccion = $null; Error = $null } }
            default   { [PSCustomObject]@{ Php = 'x'; Version = '8.4.1'; Motivo = 'mas-reciente'; Restriccion = $null; Error = $null } }
        }
    }
    # En :8081, el php -S del kit; en :8000, otro programa.
    $kitPhp = Join-Path $PhpRoot 'php-8.4\php.exe'
    $procesos = @([PSCustomObject]@{ ProcessId = 11; ParentProcessId = 10; Name = 'php.exe'; ExecutablePath = $kitPhp; CommandLine = "`"$kitPhp`" -S 127.0.0.1:8081 -t $uno" })
    $ocupado = { param($p) $p -in @(8081, 8000) }

    It "de cada servicio, todo: su PHP y por que, si esta levantado (el kit u otro), vendor, repositorios (cada uno una vez), conexiones, codigo adaptado y a donde llama la interfaz" {
        $pedidas = New-Object System.Collections.ArrayList
        $pedir = { param($u, $c) [void]$pedidas.Add($u); [PSCustomObject]@{ Codigo = 200; Cuerpo = '{}' } }.GetNewClosure()
        $e = @(Get-PhpSistemaEstado -Sistema 'principal' -Ocupado $ocupado -Procesos $procesos -Pedir $pedir)
        # Las dos APIs usan el mismo repositorio: se pide una vez.
        $pedidas.Count | Should Be 1
        $pedidas[0] | Should BeExactly 'https://repo.ejemplo.test/repository/php/packages.json'
        $l = (@(Format-PhpSistemaEstado -Servicios $e) | ForEach-Object { "$($_.Color): $($_.Texto)" }) -join "`n"
        $f = $fecha.ToString('dd/MM/yyyy HH:mm')
        $l | Should BeExactly (@(
            "White:   :8081   $uno"
            'Gray:          PHP 8.4.1, el que pide su composer.json (^8.1).'
            'Green:          Levantado (php -S del kit).'
            'Yellow:          vendor NO coincide con su composer.lock: le faltan 1 (acme/dos). Vuelve a instalar con la 82.'
            'Green:          Repositorio repo.ejemplo.test responde.'
            'Yellow:          Su codigo usa conexiones que su config.json no tiene: historico. La 97 y b.'
            'Yellow:          Conexiones sin datos en su config.json: db (host, password). La 97 y b.'
            "White:   :8082   $dos"
            'Gray:          PHP 7.4.33, el fijado para este proyecto (la 96).'
            'Gray:          Parado.'
            'Green:          vendor al dia con su composer.lock (1 paquetes).'
            'Green:          Repositorio repo.ejemplo.test responde.'
            'Green:          Conexiones: 1 en su config.json, con todos sus datos.'
            "Yellow:          Codigo adaptado por el kit el $f (2 archivos): no lo subas; la 83 y d lo deshace."
            "White:   :8000   $web  [interfaz]"
            'Gray:          Archivos estaticos (el servidor de PHP los sirve tal cual).'
            'Yellow:          Su puerto lo usa otro programa: la 99 no puede levantarlo ahi.'
            'Gray:          Llama a este equipo en 1 direcciones.'
            'Yellow:          1 direcciones de tus APIs de este equipo aun van a su servidor: al levantarla, la 99 las cambia.'
            'Gray:          Las demas APIs (2 direcciones) van a servidor-apis.'
            'Gray:          Las demas APIs (1 direcciones) van a srv-viejo; al levantarla pasan a srv-nuevo (lo dijiste en la 99).'
            'Gray:          Las demas APIs (1 direcciones) van a srv-nuevo.'
            "White:   :8083   $(Join-Path $base 'sis\ya-no-esta')"
            'Red:          Su carpeta ya no existe: quitalo con la 99 y q.'
        ) -join "`n")
    }

    It "un repositorio que no responde: se pide una vez y sale en las dos APIs, con el porque" {
        $pedidas = New-Object System.Collections.ArrayList
        $pedir = { param($u, $c) [void]$pedidas.Add($u); throw (New-Object System.Net.WebException('x', [System.Net.WebExceptionStatus]::NameResolutionFailure)) }.GetNewClosure()
        # Sin -Procesos: con nada ocupado no hace falta mirarlos.
        Mock Get-PhpProcesos { throw 'no tenia que mirar los procesos' }
        $e = @(Get-PhpSistemaEstado -Sistema 'principal' -Ocupado { param($p) $false } -Pedir $pedir)
        $pedidas.Count | Should Be 1
        $rojas = @(Format-PhpSistemaEstado -Servicios $e | Where-Object { $_.Texto -match 'Repositorio' })
        $rojas.Count | Should Be 2
        foreach ($r in $rojas) {
            $r.Color | Should BeExactly 'Red'
            $r.Texto | Should BeExactly '         Repositorio repo.ejemplo.test NO responde: ese nombre no existe (DNS): el servidor ya no esta, o solo se ve desde la red de la empresa (o con la VPN). La 98 y p lo mira.'
        }
        # Sin nada ocupado, no mira los procesos (ni Win32_Process).
        @($e | Where-Object { $_.Levantado }).Count | Should Be 0
    }

    It "las demas formas de cada cosa: sin PHP, ninguno encaja, el mas reciente, vendor sin lock o sin vendor, credenciales, un 404, config.json roto, interfaz cambiada o sin APIs" {
        $sinNada = @{ Adaptado = $null; Vendor = $null; Repos = @(); Conexiones = $null; ALocal = 0; SinCambiar = 0; Servidores = @(); Levantado = $null; Interfaz = $false; Restriccion = $null; Error = $null }
        function Nuevo { param([hashtable]$Con) $h = $sinNada.Clone(); foreach ($k in $Con.Keys) { $h[$k] = $Con[$k] }; [PSCustomObject]$h }
        function Repo { param($Prueba, [switch]$NoDescifrada) [PSCustomObject]@{ Repo = [PSCustomObject]@{ Servidor = 'repo.test' }; NoDescifrada = [bool]$NoDescifrada; Prueba = [PSCustomObject]$Prueba } }
        $s = @(
            Nuevo @{ Proyecto = 'C:\a'; Puerto = 1; Estado = 'sin-php'; Error = 'no hay ningun PHP instalado (la 80)'; Vendor = [PSCustomObject]@{ Estado = 'falta' } }
            Nuevo @{ Proyecto = 'C:\b'; Puerto = 2; Estado = 'listo'; Php = '8.4.1'; Motivo = 'ninguna-encaja'; Restriccion = '^7.2'; Vendor = [PSCustomObject]@{ Estado = 'sin-lock'; Paquetes = 5 }
                     Repos = @((Repo @{ Responde = $true; Credenciales = 'no-valen' } -NoDescifrada), (Repo @{ Responde = $true; Credenciales = 'faltan' }), (Repo @{ Responde = $true; Credenciales = 'sin-probar' }), (Repo @{ Responde = $true; Fallo = [PSCustomObject]@{ Que = 'ese repositorio no esta ahi (404)' } }))
                     Conexiones = [PSCustomObject]@{ Secciones = @(); Faltan = @(); Error = 'su config.json no es JSON valido' } }
            Nuevo @{ Proyecto = 'C:\c'; Puerto = 3; Estado = 'listo'; Php = '8.4.1'; Motivo = 'mas-reciente'; Vendor = [PSCustomObject]@{ Estado = 'no-hace-falta' }; Conexiones = [PSCustomObject]@{ Secciones = @(); Faltan = @(); Error = 'no tiene config.json' }
                     Adaptado = $null }
            Nuevo @{ Proyecto = 'C:\w'; Puerto = 4; Estado = 'listo'; Interfaz = $true; ALocal = 3; Adaptado = [PSCustomObject]@{ Fecha = $fecha; Archivos = @(1) } }
            Nuevo @{ Proyecto = 'C:\v'; Puerto = 5; Estado = 'listo'; Interfaz = $true }
            Nuevo @{ Proyecto = 'C:\d'; Puerto = 6; Estado = 'listo'; Php = '8.2.1'; Motivo = 'proyecto'; Restriccion = '^8.2'; Vendor = [PSCustomObject]@{ Estado = 'distinto'; Faltan = @('a/1', 'a/2', 'a/3', 'a/4'); OtraVersion = @([PSCustomObject]@{ Nombre = 'b/1'; EnLock = '2.0'; Hay = '1.0' }) } }
        )
        $f = $fecha.ToString('dd/MM/yyyy HH:mm')
        ((@(Format-PhpSistemaEstado -Servicios $s) | ForEach-Object { "$($_.Color): $($_.Texto)" }) -join "`n") | Should BeExactly (@(
            'White:   :1      C:\a'
            'Red:          Sin PHP: no hay ningun PHP instalado (la 80).'
            'Gray:          Parado.'
            'Yellow:          Sin vendor: instala sus paquetes con la 82.'
            'White:   :2      C:\b'
            'Yellow:          PHP 8.4.1: su composer.json pide ^7.2 y no tienes ninguno que encaje (la 80).'
            'Gray:          Parado.'
            'Gray:          vendor con 5 paquetes (sin composer.lock con que compararlo).'
            'Yellow:          Repositorio repo.test: su credencial guardada no se puede descifrar (es de otro usuario de Windows u otro equipo): vuelve a darla con la 98.'
            'Yellow:          Repositorio repo.test responde, pero tu credencial no vale: la 98.'
            'Yellow:          Repositorio repo.test responde y pide credenciales: dalas con la 98.'
            'Yellow:          Repositorio repo.test responde (va por http: tu credencial no se envia en claro).'
            'Red:          Repositorio repo.test: ese repositorio no esta ahi (404).'
            'Red:          Conexiones: su config.json no es JSON valido.'
            'White:   :3      C:\c'
            'Gray:          PHP 8.4.1, el mas reciente.'
            'Gray:          Parado.'
            'White:   :4      C:\w  [interfaz]'
            'Gray:          Archivos estaticos (el servidor de PHP los sirve tal cual).'
            'Gray:          Parado.'
            "Yellow:          Llama a tus APIs de este equipo (3 direcciones): lo cambio el kit el $f. No lo subas; la 99 y d la deja como estaba."
            'White:   :5      C:\v  [interfaz]'
            'Gray:          Archivos estaticos (el servidor de PHP los sirve tal cual).'
            'Gray:          Parado.'
            'Gray:          No llama a ninguna API con puerto (en sus .js y .json).'
            'White:   :6      C:\d'
            'Gray:          PHP 8.2.1, el que pide su composer.json (^8.2).'
            'Gray:          Parado.'
            'Yellow:          vendor NO coincide con su composer.lock: le faltan 4 (a/1, a/2, a/3...); 1 con otra version (b/1 1.0 y no 2.0). Vuelve a instalar con la 82.'
        ) -join "`n")
    }

    It "lo que lee su codigo de su config.json y no encaja: en rojo lo que no va a funcionar, en amarillo lo que falta" {
        $c = [PSCustomObject]@{ Secciones = @(); Faltan = @(); Error = $null
            ComoValor = @([PSCustomObject]@{ Nombre = 'urlServicio'; Campos = @('host', 'dbname'); Archivo = 'models\A.php'; Linea = 16 })
            NoEsSeccion = @([PSCustomObject]@{ Nombre = 'central'; Es = 'un texto'; Archivo = 'Module.php'; Linea = 9 })
            FaltanValores = @([PSCustomObject]@{ Nombre = 'rutas'; Archivo = 'Module.php'; Linea = 3 }, [PSCustomObject]@{ Nombre = 'app'; Archivo = 'B.php'; Linea = 1 }) }
        $s = [PSCustomObject]@{ Proyecto = 'C:\a'; Puerto = 1; Estado = 'listo'; Php = '8.2.1'; Motivo = 'mas-reciente'; Restriccion = $null; Error = $null; Levantado = $null; Interfaz = $false
            Adaptado = $null; Vendor = [PSCustomObject]@{ Estado = 'no-hace-falta' }; Repos = @(); Conexiones = $c; ALocal = 0; SinCambiar = 0; Servidores = @() }
        (@(Format-PhpSistemaEstado -Servicios @($s) | Select-Object -Skip 3 | ForEach-Object { "$($_.Color): $($_.Texto.Trim())" }) -join "`n") | Should BeExactly (@(
            "Red: En su config.json, 'urlServicio' es una conexion (host, dbname), y su codigo lo usa como un valor (models\A.php:16): pon ahi su valor (una URL, un texto) en vez de la conexion. La 97 b antigua creaba asi lo que no era una conexion."
            "Red: En su config.json, 'central' es un texto, y su codigo lee sus campos (Module.php:9): ahi va un objeto, { ... }."
            'Yellow: Su codigo lee de su config.json lo que no tiene: rutas (Module.php:3), app (B.php:1).') -join "`n")
    }

    It "el comando: -Estado de cada sistema, y la 99 lo escribe; sin servicios no es un error; un sistema que no hay, si" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpServicios.ps1') -Raw
        $t | Should Match '(?s)if \(\$Estado\) \{.*?Get-PhpSistemaEstado -Sistema \$s.*?Format-PhpSistemaEstado -Servicios \$servicios.*?Write-Host \$l\.Texto -ForegroundColor \$l\.Color'
        $t | Should Match 'Get-PhpServidoresParaParar -Procesos \(Get-PhpProcesos\)'
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Start-PhpServicios.ps1'
        $api = Join-Path $base 'cmd\api'; $w = Join-Path $base 'cmd\web'
        foreach ($d in $api, $w) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = Join-Path $base 'cmd-lad'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Estado 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $o | Should Match 'Todavia no hay servicios apuntados'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Agregar -Path $api -Puerto 18181 2>&1 | Out-String
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Agregar -Path $w -Puerto 18100 -Interfaz 2>&1 | Out-String
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Estado 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $o | Should Match "(?s)Sistema 'principal':.*:18181 .*:18100 .*\[interfaz\].*No llama a ninguna API con puerto"
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Estado -Sistema 'no-hay' 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match "No hay ningun servicio en 'no-hay'"
        }
        finally { $env:LOCALAPPDATA = $antes }
    }
}

# Como en las demas pruebas: la carpeta temporal se va al terminar. Sin esto se
# quedaba en %TEMP% una por ejecucion (250 en ocho meses, con las mutaciones).
Remove-Item -LiteralPath $RaizTmp -Recurse -Force -ErrorAction SilentlyContinue
