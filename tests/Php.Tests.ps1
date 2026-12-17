#Requires -Version 5.1
<#
    Pruebas de lib\Php.ps1: elegir la build de PHP y el Composer del indice, y
    preparar el php.ini (extensiones y la CA de la empresa).

    Sin red: indices fabricados con la forma de los de verdad
    (windows.php.net/releases.json y getcomposer.org/versions).
#>

$KitRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $KitRoot "lib\Common.ps1")
. (Join-Path $KitRoot "lib\Php.ps1")

$RaizTmp = Join-Path ([IO.Path]::GetTempPath()) ("php-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $RaizTmp -Force | Out-Null
# Las lineas de PHP fijadas por proyecto (Use-PhpVersion), en la temporal: Select-KitPhp
# las lee, y ninguna prueba debe ver (ni tocar) las de quien pasa las pruebas.
$PhpLineasProyectos = Join-Path $RaizTmp 'php-lineas.txt'
# Y las variables de entorno de cada proyecto (Set-PhpVariables), igual.
$PhpVariablesProyectos = Join-Path $RaizTmp 'php-variables.txt'
# Y las credenciales de Composer (Set-ComposerAuth).
$ComposerCredencialesArchivo = Join-Path $RaizTmp 'composer-credenciales.txt'
# Y las copias de paquetes recordadas (Start-PhpProject -Copia).
$ComposerCopiasArchivo = Join-Path $RaizTmp 'composer-copias.txt'
# Y las copias de antes de adaptar el codigo (Start-PhpCheck -Adaptar).
$PhpAdaptarCopias = Join-Path $RaizTmp 'adaptar-copias'
# Y a que servidor van las APIs de la interfaz de un sistema (99).
$PhpInterfazServidoresArchivo = Join-Path $RaizTmp 'php-interfaz-servidores.txt'
# Y las conexiones a base de datos de cada proyecto (97, b), y sus copias.
$PhpConexionesArchivo = Join-Path $RaizTmp 'php-conexiones.txt'
$PhpConexionesCopias = Join-Path $RaizTmp 'conexiones-copias'

Describe "PHP: elegir del indice" {

    # releases.json: por rama, version y una build por tipo. La clave del build
    # lleva el compilador (vs16/vs17...), que cambia por rama: por eso el kit no
    # la compone, la busca.
    $releases = @'
{
  "8.3": {
    "version": "8.3.37",
    "ts-vs16-x64":  { "zip": { "path": "php-8.3.37-Win32-vs16-x64.zip", "sha256": "bbb222" } },
    "nts-vs16-x64": { "zip": { "path": "php-8.3.37-nts-Win32-vs16-x64.zip", "sha256": "aaa111" } }
  },
  "8.4": {
    "version": "8.4.14",
    "nts-vs17-x64": { "zip": { "path": "php-8.4.14-nts-Win32-vs17-x64.zip", "sha256": "ccc333" } },
    "nts-vs17-x86": { "zip": { "path": "php-8.4.14-nts-Win32-vs17-x86.zip", "sha256": "ddd444" } }
  }
}
'@ | ConvertFrom-Json

    It "elige la build NTS x64 de la rama pedida, con su version, url y sha" {
        $b = Select-PhpWindowsBuild -Json $releases -Linea '8.4'
        $b.Version  | Should Be '8.4.14'
        $b.FileName | Should Be 'php-8.4.14-nts-Win32-vs17-x64.zip'
        $b.Sha256   | Should Be 'ccc333'
        $b.Url      | Should Be 'https://windows.php.net/downloads/releases/php-8.4.14-nts-Win32-vs17-x64.zip'
        # No la TS, aunque este antes en la rama.
        (Select-PhpWindowsBuild -Json $releases -Linea '8.3').FileName | Should Be 'php-8.3.37-nts-Win32-vs16-x64.zip'
        # Rama que no esta: nulo.
        Select-PhpWindowsBuild -Json $releases -Linea '9.9' | Should BeNullOrEmpty
    }

    It "del /versions de Composer saca el ultimo estable y su url" {
        $v = @'
{ "stable": [ { "path": "/download/2.11.3/composer.phar", "version": "2.11.3" },
              { "path": "/download/2.11.2/composer.phar", "version": "2.11.2" } ],
  "preview": [ { "path": "/download/2.12.0-RC1/composer.phar", "version": "2.12.0-RC1" } ] }
'@ | ConvertFrom-Json
        $c = Select-ComposerStable -Json $v
        $c.Version | Should Be '2.11.3'
        $c.Url     | Should Be 'https://getcomposer.org/download/2.11.3/composer.phar'
        $c.ShaUrl  | Should Be 'https://getcomposer.org/download/2.11.3/composer.phar.sha256sum'
    }
}

Describe "PHP: php.ini" {

    It "una directiva se pone descomentando la que hubiera, o anadiendo si no esta" {
        $ini = ";openssl.cafile=`r`nmemory_limit=128M`r`n"
        $r = Set-PhpIniDirective -Texto $ini -Clave 'openssl.cafile' -Valor '"C:\x\cacert.pem"'
        $r | Should Match '(?m)^openssl\.cafile="C:\\x\\cacert\.pem"\r?$'
        $r | Should Not Match '(?m)^;openssl\.cafile'
        # Lo que no tocaba, intacto.
        $r | Should Match 'memory_limit=128M'
        # El CRLF se conserva (no se queda a medias).
        $r | Should Match 'cacert\.pem"\r\n'
        # Si no estaba, se anade.
        (Set-PhpIniDirective -Texto 'x=1' -Clave 'curl.cainfo' -Valor 'y') | Should Match '(?m)^curl\.cainfo=y\r?$'
    }

    It "una extension se activa descomentando ';extension=curl'" {
        $ini = ";extension=curl`r`n;extension=gd`r`nextension=mbstring`r`n"
        $r = Enable-PhpExtension -Texto $ini -Nombre 'curl'
        $r | Should Match '(?m)^extension=curl\r?$'
        # gd sigue comentada (no se tocan otras).
        $r | Should Match '(?m)^;extension=gd\r?$'
        # Una que ya estaba activa se deja igual (no se duplica).
        (Enable-PhpExtension -Texto $ini -Nombre 'mbstring') | Should Be $ini
    }

    # Como el php.ini de PHP: mysqli sale en un ejemplo de la ayuda y en la
    # lista, y extension_dir comentada dos veces. [regex]::Replace(..., 1) (el 1
    # son las opciones, no "una vez") cambiaba todas: mysqli quedaba dos veces y
    # PHP avisaba en cada arranque "Module mysqli is already loaded".
    $oficial = "; For example:`r`n;`r`n;   extension=mysqli`r`n;`r`n;extension_dir = `"./`"`r`n; On windows:`r`n;extension_dir = `"ext`"`r`n;extension=curl`r`n;extension=mysqli`r`n;extension=openssl`r`n"

    It "una extension: UNA linea, la de la lista y no el ejemplo de la ayuda" {
        $r = Enable-PhpExtension -Texto $oficial -Nombre 'mysqli'
        ([regex]::Matches($r, '(?m)^extension=mysqli\r?$')).Count | Should Be 1
        $r | Should Match '(?m)^;   extension=mysqli\r?$'
        $r | Should Match ';extension=curl\r\nextension=mysqli\r\n;extension=openssl'
    }

    It "una directiva: UNA linea; la activa si la hay, y si no la primera comentada" {
        $r = Set-PhpIniDirective -Texto $oficial -Clave 'extension_dir' -Valor '"C:\php\ext"'
        ([regex]::Matches($r, '(?m)^extension_dir=')).Count | Should Be 1
        $r | Should Match '(?m)^extension_dir="C:\\php\\ext"\r\n; On windows:\r\n;extension_dir = "ext"'
        # Con una comentada antes y la activa despues, cambia la activa (es la que manda).
        $r2 = Set-PhpIniDirective -Texto ";memory_limit=64M`r`nmemory_limit=128M`r`n" -Clave 'memory_limit' -Valor '512M'
        $r2 | Should Be ";memory_limit=64M`r`nmemory_limit=512M`r`n"
    }

    It "activa en varias lineas (asi quedaba hasta la 2.11.0): se queda la ultima" {
        $doble = "extension=mysqli`r`nextension=curl`r`n  extension=mysqli`r`n"
        Get-PhpIniExtensionesRepetidas -Texto $doble | Should Be 'mysqli'
        $r = Enable-PhpExtension -Texto $doble -Nombre 'mysqli'
        $r | Should Be ";extension=mysqli`r`nextension=curl`r`n  extension=mysqli`r`n"
        @(Get-PhpIniExtensionesRepetidas -Texto $r).Count | Should Be 0
        (Enable-PhpExtension -Texto $r -Nombre 'mysqli') | Should Be $r
    }

    # Un PHP de mentira: su php.ini y, en ext\, las DLL que se le digan.
    function Nuevo-PhpConExt { param([string]$Nombre, [string]$Ini, [string[]]$Dll)
        $p = Join-Path $RaizTmp $Nombre
        New-Item -ItemType Directory -Path (Join-Path $p 'ext') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $p 'php.ini'), $Ini)
        foreach ($d in $Dll) { [IO.File]::WriteAllText((Join-Path $p "ext\php_$d.dll"), 'x') }
        return $p
    }

    It "las de las bases de datos estan en la lista del kit (sin ellas: could not find driver)" {
        ($PhpExtensionesBd -join ' ') | Should Be 'pdo_sqlite sqlite3 pdo_mysql mysqli'
    }

    It "activa las del kit que falten y cuya DLL este en ext\, una vez, sin tocar las demas" {
        $todas = @($PhpExtensiones + $PhpExtensionesBd)
        # sqlite3 sin su DLL: activarla haria que PHP avisara al arrancar.
        $p = Nuevo-PhpConExt 'ini-ext' "extension=curl`r`n;extension=pdo_sqlite`r`n;extension=gd`r`n" @($todas | Where-Object { $_ -ne 'sqlite3' })
        (@(Update-PhpIniExtensiones -PhpPath $p) -join ',') | Should Be 'openssl,mbstring,fileinfo,zip,pdo_sqlite,pdo_mysql,mysqli'
        $ini = [IO.File]::ReadAllText((Join-Path $p 'php.ini'))
        foreach ($n in 'curl', 'pdo_sqlite', 'pdo_mysql', 'mysqli') { $ini | Should Match "(?m)^extension=$n\r?$" }
        $ini | Should Not Match 'extension=sqlite3'
        $ini | Should Match '(?m)^;extension=gd\r?$'
        # La segunda vez no hay nada que activar, y el archivo queda igual.
        @(Update-PhpIniExtensiones -PhpPath $p).Count | Should Be 0
        [IO.File]::ReadAllText((Join-Path $p 'php.ini')) | Should Be $ini
    }

    It "y deja en una linea las que esten repetidas, aunque no sean del kit" {
        $p = Nuevo-PhpConExt 'ini-ext-dobles' "extension=gd`r`nextension=mysqli`r`nextension=gd`r`nextension=mysqli`r`n" @('mysqli', 'gd')
        (@(Update-PhpIniExtensiones -PhpPath $p -Nombres 'mysqli') -join ',') | Should Be 'gd,mysqli'
        @(Get-PhpIniExtensionesRepetidas -Texto ([IO.File]::ReadAllText((Join-Path $p 'php.ini')))).Count | Should Be 0
    }

    It "solo las que se le piden (-Nombres), y sin php.ini nada" {
        $p = Nuevo-PhpConExt 'ini-ext-nombres' "extension=curl`r`n" @('pdo_mysql', 'mysqli', 'pdo_sqlite')
        (@(Update-PhpIniExtensiones -PhpPath $p -Nombres 'pdo_mysql', 'mysqli') -join ',') | Should Be 'pdo_mysql,mysqli'
        [IO.File]::ReadAllText((Join-Path $p 'php.ini')) | Should Not Match 'sqlite'
        @(Update-PhpIniExtensiones -PhpPath (Join-Path $RaizTmp 'no-hay-php')).Count | Should Be 0
    }

    It "Setup-PhpEnv las activa en un php.ini nuevo y pone al dia uno de antes" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Setup-PhpEnv.ps1') -Raw
        $t | Should Match "\[IO\.File\]::WriteAllText\(\`$iniDestino[^\r\n]*\r?\n\s*\[void\]\(Update-PhpIniExtensiones -PhpPath \`$destino\)"
        $t | Should Match "else \{[^}]*\`$puestas = @\(Update-PhpIniExtensiones -PhpPath \`$destino\)"
        $t | Should Not Match 'foreach \(\$ext in \$PhpExtensiones\)'
    }
}

Describe "PHP: el Doctor, las extensiones que faltan y -Fix" {

    . (Join-Path $KitRoot "lib\Doctor.ps1")
    function Reset-Doctor { $script:JsonSections = @(); $script:ReportLines = @(); $script:Problems = 0; $script:Warnings = 0; $script:Fixes = @() }
    function Check { param([string]$Etiqueta) @(@($script:JsonSections | Where-Object { $_.titulo -eq 'PHP' })[0].comprobaciones | Where-Object { $_.etiqueta.Trim() -eq $Etiqueta })[0] }

    $p = Join-Path $RaizTmp 'doctor-php\php-8.4'
    New-Item -ItemType Directory -Path (Join-Path $p 'ext') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $p 'php.exe'), 'x')
    [IO.File]::WriteAllText((Join-Path $p 'php.ini'), "extension=curl`r`nextension=openssl`r`nextension=mbstring`r`nextension=fileinfo`r`nextension=zip`r`n;extension=pdo_mysql`r`n")
    foreach ($d in @($PhpExtensiones + $PhpExtensionesBd)) { [IO.File]::WriteAllText((Join-Path $p "ext\php_$d.dll"), 'x') }
    # Hermetico: sin la CA de la empresa del equipo, y "php -m" segun lo que diga su php.ini.
    $CorpCaFile = Join-Path $RaizTmp 'doctor-php\no-hay-ca.cer'
    Mock Write-Host { }
    Mock Get-InstalledPhp { @(Get-Item -LiteralPath $p) }
    Mock Invoke-NativeCommand { [PSCustomObject]@{ Output = '8.4.28'; ExitCode = 0 } } -ParameterFilter { $Arguments -contains '-r' }
    Mock Invoke-NativeCommand {
        $activas = @([regex]::Matches([IO.File]::ReadAllText((Join-Path (Split-Path -Parent $FilePath) 'php.ini')), '(?m)^extension=(\w+)') | ForEach-Object { $_.Groups[1].Value })
        [PSCustomObject]@{ Output = "[PHP Modules]`r`nCore`r`nPDO`r`n$($activas -join "`r`n")`r`n"; ExitCode = 0 }
    } -ParameterFilter { $Arguments -contains '-m' }

    It "sin las de las bases de datos: lo dice, y -Fix las activa en su php.ini" {
        Reset-Doctor
        Test-PhpInstall
        (Check 'extensiones').estado | Should Be 'ok'
        (Check 'bases de datos').estado | Should Be 'warn'
        (Check 'bases de datos').valor | Should Be 'faltan: pdo_sqlite, sqlite3, pdo_mysql, mysqli'
        ((Check 'bases de datos').detalles -join ' ') | Should Match 'could not find driver'
        $script:Fixes.Count | Should Be 1
        $script:Fixes[0].Description | Should Be 'poner al dia el php.ini de php-8.4: pdo_sqlite, sqlite3, pdo_mysql, mysqli'
        $f = $script:Fixes[0]; $a = $f.Arguments
        & $f.Action @a

        Reset-Doctor
        Test-PhpInstall
        (Check 'bases de datos').estado | Should Be 'ok'
        $script:Fixes.Count | Should Be 0
    }

    It "sin una de las que pide Composer, tambien se arregla con -Fix (y no reinstalando con -Force)" {
        [IO.File]::WriteAllText((Join-Path $p 'php.ini'), "extension=curl`r`nextension=openssl`r`nextension=mbstring`r`nextension=fileinfo`r`n" + (($PhpExtensionesBd | ForEach-Object { "extension=$_" }) -join "`r`n") + "`r`n")
        Reset-Doctor
        Test-PhpInstall
        (Check 'extensiones').valor | Should Be 'faltan: zip'
        ((Check 'extensiones').detalles -join ' ') | Should Not Match '-Force'
        $script:Fixes[0].Description | Should Be 'poner al dia el php.ini de php-8.4: zip'
    }

    It "mysqli activada dos veces: la version se lee igual (el aviso sale delante), lo dice, y -Fix la deja en una" {
        [IO.File]::WriteAllText((Join-Path $p 'php.ini'), "extension=mysqli`r`n" + ((@($PhpExtensiones + $PhpExtensionesBd) | ForEach-Object { "extension=$_" }) -join "`r`n") + "`r`n")
        Mock Invoke-NativeCommand { [PSCustomObject]@{ Output = "PHP Warning:  Module `"mysqli`" is already loaded in Unknown on line 0`n8.4.28"; ExitCode = 0 } } -ParameterFilter { $Arguments -contains '-r' }
        Reset-Doctor
        Test-PhpInstall
        (Check 'php-8.4').valor | Should Be 'PHP 8.4.28'
        (Check 'php.ini').estado | Should Be 'warn'
        (Check 'php.ini').valor | Should Be 'activadas dos veces: mysqli'
        (Check 'bases de datos').estado | Should Be 'ok'
        $script:Fixes[0].Description | Should Be 'poner al dia el php.ini de php-8.4: mysqli'
        $f = $script:Fixes[0]; $a = $f.Arguments
        & $f.Action @a
        Reset-Doctor
        Test-PhpInstall
        Check 'php.ini' | Should BeNullOrEmpty
        $script:Fixes.Count | Should Be 0
    }

    It "si PHP avisa al arrancar por otra cosa (una DLL que no esta), lo dice" {
        [IO.File]::WriteAllText((Join-Path $p 'php.ini'), (($PhpExtensiones + $PhpExtensionesBd | ForEach-Object { "extension=$_" }) -join "`r`n") + "`r`n")
        Mock Invoke-NativeCommand { [PSCustomObject]@{ Output = "PHP Warning:  PHP Startup: Unable to load dynamic library 'php_redis.dll'`n8.4.28"; ExitCode = 0 } } -ParameterFilter { $Arguments -contains '-r' }
        Reset-Doctor
        Test-PhpInstall
        (Check 'al arrancar').estado | Should Be 'warn'
        (Check 'al arrancar').valor | Should Be "avisa: PHP Warning:  PHP Startup: Unable to load dynamic library 'php_redis.dll'"
        (Check 'php-8.4').valor | Should Be 'PHP 8.4.28'
    }

    It "Xdebug en modo debug (la 85): lo dice, y como apagarlo; apagado, en verde; sin Xdebug, nada" {
        Mock Invoke-NativeCommand { [PSCustomObject]@{ Output = '8.4.28'; ExitCode = 0 } } -ParameterFilter { $Arguments -contains '-r' }
        $base = (($PhpExtensiones + $PhpExtensionesBd | ForEach-Object { "extension=$_" }) -join "`r`n") + "`r`n"
        Reset-Doctor
        [IO.File]::WriteAllText((Join-Path $p 'php.ini'), $base); Test-PhpInstall
        Check 'Xdebug' | Should BeNullOrEmpty
        $conXdebug = Add-PhpXdebugConfig -Texto $base -DllPath (Join-Path $p 'ext\php_xdebug.dll')
        # Como el PHP de verdad en modo debug: avisa en cada arranque de que no
        # encontro a VS Code. Eso lo explica la linea de Xdebug, no es otro aviso.
        Mock Invoke-NativeCommand { [PSCustomObject]@{ Output = "Xdebug: [Step Debug] Time-out connecting to debugging client, waited: 200 ms. Tried: localhost:9003.`n8.4.28"; ExitCode = 0 } } -ParameterFilter { $Arguments -contains '-r' }
        Reset-Doctor
        [IO.File]::WriteAllText((Join-Path $p 'php.ini'), $conXdebug); Test-PhpInstall
        (Check 'Xdebug').estado | Should Be 'info'
        (Check 'Xdebug').valor | Should Be 'en modo debug (depurar, la 85)'
        ((Check 'Xdebug').detalles -join ' ') | Should Match ([regex]::Escape('Start-PhpDebug.bat -Apagar -Version 8.4'))
        ((Check 'Xdebug').detalles -join ' ') | Should Match 'Time-out connecting to debugging client'
        Check 'al arrancar' | Should BeNullOrEmpty
        $script:Fixes.Count | Should Be 0
        Mock Invoke-NativeCommand { [PSCustomObject]@{ Output = '8.4.28'; ExitCode = 0 } } -ParameterFilter { $Arguments -contains '-r' }
        Reset-Doctor
        [IO.File]::WriteAllText((Join-Path $p 'php.ini'), (Set-PhpXdebugModo -Texto $conXdebug -Modo off)); Test-PhpInstall
        "$((Check 'Xdebug').estado)|$((Check 'Xdebug').valor)" | Should Be 'ok|instalado, apagado (la 85 lo enciende)'
    }

    # El driver de PHP de SQL Server carga sin el ODBC Driver de Microsoft, pero no
    # conecta, y el ODBC se instala con admin: el Doctor dice si esta y cual usara.
    It "con el driver de SQL Server activo: el ODBC Driver que usara; sin ninguno, que no podra conectar" {
        Mock Invoke-NativeCommand { [PSCustomObject]@{ Output = '8.4.28'; ExitCode = 0 } } -ParameterFilter { $Arguments -contains '-r' }
        $script:Odbc = @()
        Mock Get-SqlServerOdbcDrivers { $script:Odbc }
        $sin = ((@($PhpExtensiones + $PhpExtensionesBd) | ForEach-Object { "extension=$_" }) -join "`r`n") + "`r`n"
        [IO.File]::WriteAllText((Join-Path $p 'php.ini'), $sin)
        Reset-Doctor; Test-PhpInstall
        Check 'SQL Server' | Should BeNullOrEmpty
        [IO.File]::WriteAllText((Join-Path $p 'php.ini'), $sin + "extension=pdo_sqlsrv`r`n")
        Reset-Doctor; Test-PhpInstall
        "$((Check 'SQL Server').estado)|$((Check 'SQL Server').valor)" | Should Be 'fail|sin ODBC Driver: no podra conectar'
        ((Check 'SQL Server').detalles -join ' ') | Should Match "Pidele a IT el 'Microsoft ODBC Driver 18 for SQL Server'"
        $script:Odbc = @([PSCustomObject]@{ Nombre = 'ODBC Driver 18 for SQL Server'; Version = [version]'18.0' }, [PSCustomObject]@{ Nombre = 'ODBC Driver 17 for SQL Server'; Version = [version]'17.0' })
        Reset-Doctor; Test-PhpInstall
        "$((Check 'SQL Server').estado)|$((Check 'SQL Server').valor)" | Should Be 'ok|con el ODBC Driver 17 for SQL Server'
        $script:Odbc = @([PSCustomObject]@{ Nombre = 'ODBC Driver 18 for SQL Server'; Version = [version]'18.0' })
        Reset-Doctor; Test-PhpInstall
        (Check 'SQL Server').estado | Should Be 'warn'
        ((Check 'SQL Server').detalles -join ' ') | Should Match 'cifra la conexion por defecto'
    }
}

Describe "PHP: actualizar al ultimo parche sin perder el php.ini (Setup-PhpEnv -Actualizar)" {

    # Con -Force la carpeta se borraba entera: el php.ini (Xdebug, las
    # extensiones, tus cambios), la DLL de Xdebug, Composer y la CA.
    $w = Join-Path $RaizTmp ('actualizar-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
    function PhpDeMentira { param([string]$Carpeta, [string]$Marca)
        foreach ($f in 'php.exe', 'php.ini-production', 'ext\php_curl.dll') { New-Item -ItemType Directory -Path (Split-Path -Parent (Join-Path $Carpeta $f)) -Force | Out-Null; [IO.File]::WriteAllText((Join-Path $Carpeta $f), $Marca) }
    }

    It "lleva del de antes al nuevo lo tuyo: el php.ini, la DLL de Xdebug, Composer y la CA; y nada mas" {
        $viejo = Join-Path $w 'copiar\php-8.4'; $nuevo = Join-Path $w 'copiar\php-8.4.nuevo'
        PhpDeMentira $viejo 'viejo'; PhpDeMentira $nuevo 'nuevo'
        foreach ($f in 'php.ini', 'ext\php_xdebug.dll', 'composer.phar', 'composer.bat', 'extras\ssl\cacert.pem') { New-Item -ItemType Directory -Path (Split-Path -Parent (Join-Path $viejo $f)) -Force | Out-Null; [IO.File]::WriteAllText((Join-Path $viejo $f), "mio $f") }
        (@(Copy-PhpLoTuyo -De $viejo -A $nuevo) | Sort-Object) -join ',' | Should Be 'composer.bat,composer.phar,ext\php_xdebug.dll,extras\ssl\cacert.pem,php.ini'
        [IO.File]::ReadAllText((Join-Path $nuevo 'php.ini')) | Should Be 'mio php.ini'
        [IO.File]::ReadAllText((Join-Path $nuevo 'ext\php_xdebug.dll')) | Should Be 'mio ext\php_xdebug.dll'
        # Lo de PHP es el nuevo.
        [IO.File]::ReadAllText((Join-Path $nuevo 'php.exe')) | Should Be 'nuevo'
        [IO.File]::ReadAllText((Join-Path $nuevo 'ext\php_curl.dll')) | Should Be 'nuevo'
    }

    # Una extension que puso el kit (95) es de la linea: la de la 8.3.20 vale en
    # la 8.3.30. Sin llevarla, actualizar PHP dejaba el php.ini cargando una DLL
    # que ya no estaba, y PHP avisaba en cada comando.
    It "y las extensiones que puso el kit (las de su marcador, y el marcador); no las que trae PHP" {
        $viejo = Join-Path $w 'copiar-ext\php-8.3'; $nuevo = Join-Path $w 'copiar-ext\php-8.3.nuevo'
        PhpDeMentira $viejo 'viejo'; PhpDeMentira $nuevo 'nuevo'
        [IO.File]::WriteAllText((Join-Path $viejo 'ext\php_phalcon.dll'), 'mi phalcon')
        [IO.File]::WriteAllText((Join-Path $viejo 'ext\php_otra.dll'), 'no es del kit')
        Set-PhpExtensionesKit -PhpPath $viejo -Nombre 'phalcon' -Version '5.24.1' -Archivo 'php_phalcon-5.24.1-8.3-nts-vs16-x64.zip' -Sha256 'abc'
        $copiados = @(Copy-PhpLoTuyo -De $viejo -A $nuevo)
        ($copiados -contains 'ext\php_phalcon.dll') | Should Be $true
        ($copiados -contains $PhpExtensionesMarcador) | Should Be $true
        ($copiados -contains 'ext\php_otra.dll') | Should Be $false
        [IO.File]::ReadAllText((Join-Path $nuevo 'ext\php_phalcon.dll')) | Should Be 'mi phalcon'
        (@(Get-PhpExtensionesKit -PhpPath $nuevo) | ForEach-Object { "$($_.Nombre) $($_.Version)" }) -join ',' | Should Be 'phalcon 5.24.1'
        [IO.File]::ReadAllText((Join-Path $nuevo 'ext\php_curl.dll')) | Should Be 'nuevo'
    }

    It "cambia el nuevo por el de antes, con el mismo nombre (las rutas del php.ini siguen valiendo)" {
        $viejo = Join-Path $w 'cambiar\php-8.4'; $nuevo = Join-Path $w 'cambiar\php-8.4.nuevo'
        PhpDeMentira $viejo 'viejo'; PhpDeMentira $nuevo 'nuevo'
        Switch-PhpCarpeta -Destino $viejo -Nueva $nuevo | Should Be $true
        [IO.File]::ReadAllText((Join-Path $viejo 'php.exe')) | Should Be 'nuevo'
        (@(Get-ChildItem -LiteralPath (Join-Path $w 'cambiar') | ForEach-Object { $_.Name }) -join ',') | Should Be 'php-8.4'
    }

    It "si algo usa el de antes (el servidor en marcha), no cambia nada: el de antes sigue entero y el nuevo se va" {
        $viejo = Join-Path $w 'en-uso\php-8.4'; $nuevo = Join-Path $w 'en-uso\php-8.4.nuevo'
        PhpDeMentira $viejo 'viejo'; PhpDeMentira $nuevo 'nuevo'
        $abierto = [IO.File]::Open((Join-Path $viejo 'php.exe'), 'Open', 'Read', 'Read')
        try { Switch-PhpCarpeta -Destino $viejo -Nueva $nuevo | Should Be $false }
        finally { $abierto.Dispose() }
        [IO.File]::ReadAllText((Join-Path $viejo 'php.exe')) | Should Be 'viejo'
        (@(Get-ChildItem -LiteralPath (Join-Path $w 'en-uso') | ForEach-Object { $_.Name }) -join ',') | Should Be 'php-8.4'
    }

    It "si el que no se deja mover es el nuevo, el de antes vuelve a su sitio: nunca sin PHP" {
        $viejo = Join-Path $w 'nuevo-en-uso\php-8.4'; $nuevo = Join-Path $w 'nuevo-en-uso\php-8.4.nuevo'
        PhpDeMentira $viejo 'viejo'; PhpDeMentira $nuevo 'nuevo'
        $abierto = [IO.File]::Open((Join-Path $nuevo 'php.exe'), 'Open', 'Read', 'Read')
        try { Switch-PhpCarpeta -Destino $viejo -Nueva $nuevo | Should Be $false }
        finally { $abierto.Dispose() }
        [IO.File]::ReadAllText((Join-Path $viejo 'php.exe')) | Should Be 'viejo'
        Test-Path -LiteralPath "$viejo.viejo" | Should Be $false
    }

    Context "la version de Composer" {
        Mock Invoke-NativeCommand { [PSCustomObject]@{ Output = "Composer version 2.11.3 2026-11-20 10:00:00`nPHP version 8.4.28"; ExitCode = 0 } }
        It "la de su composer.phar, o nada si no lo tiene" {
            $p = Join-Path $w 'composer\php-8.4'; New-Item -ItemType Directory -Path $p -Force | Out-Null
            Get-ComposerVersion -PhpPath $p | Should BeNullOrEmpty
            [IO.File]::WriteAllText((Join-Path $p 'composer.phar'), 'x')
            Get-ComposerVersion -PhpPath $p | Should Be '2.11.3'
        }
    }

    It "Setup-PhpEnv -Actualizar: el nuevo aparte, lo tuyo dentro, y solo al final se cambian; y lo propone en vez de -Force" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Setup-PhpEnv.ps1') -Raw
        $t | Should Match '\[switch\]\$Actualizar'
        $t | Should Match '(?s)elseif \(\$Actualizar\) \{.*Expand-PhpBuild -En \$nueva.*Copy-PhpLoTuyo -De \$destino -A \$nueva.*Switch-PhpCarpeta -Destino \$destino -Nueva \$nueva'
        $t | Should Match 'Para actualizarlo \(conserva tu php\.ini y Xdebug\):  \.\\bin\\setup\\Setup-PhpEnv\.bat -PhpVersion \$linea -Actualizar'
        # Y Composer, si el que hay es de antes.
        $t | Should Match 'if \(-not \(Test-Path -LiteralPath \$phar\) -or \$Force -or \$composerViejo\)'
    }

    Remove-Item -LiteralPath $w -Recurse -Force -ErrorAction SilentlyContinue
}

Describe "PHP: Xdebug, apagarlo sin quitarlo (Start-PhpDebug -Apagar)" {

    $base = "extension=curl`r`nzend_extension=opcache`r`n"
    $con = Add-PhpXdebugConfig -Texto $base -DllPath 'C:\php\ext\php_xdebug.dll'

    It "el modo del php.ini: debug tras la 85; off tras apagarlo, con la DLL y lo demas igual; y otra vez debug" {
        Get-PhpXdebugModo -Texto $con | Should Be 'debug'
        $off = Set-PhpXdebugModo -Texto $con -Modo off
        Get-PhpXdebugModo -Texto $off | Should Be 'off'
        $off | Should Be ($con -replace 'xdebug\.mode=debug', 'xdebug.mode=off')
        Set-PhpXdebugModo -Texto $off -Modo debug | Should Be $con
        Get-PhpXdebugModo -Texto $base | Should BeNullOrEmpty
        # Como PHP: manda la ultima (la del bloque, que va al final).
        Get-PhpXdebugModo -Texto ("xdebug.mode=develop`r`n" + $off) | Should Be 'off'
    }

    It "sin el bloque del kit no se toca nada (Xdebug puesto a mano)" {
        $aMano = "zend_extension=xdebug`r`nxdebug.mode=debug`r`n"
        Set-PhpXdebugModo -Texto $aMano -Modo off | Should Be $aMano
    }

    It "Start-PhpDebug -Apagar: lo apaga con eso en el php.ini del PHP elegido, y sale sin tocar el launch.json" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpDebug.ps1') -Raw
        $t | Should Match '\[switch\]\$Apagar'
        $t | Should Match '(?s)if \(\$Apagar\) \{.*Set-PhpXdebugModo -Texto \$texto -Modo off.*WriteAllText\(\$ini, \$nuevo.*exit 0\r?\n\}\r?\n[\s\S]*Install-PhpXdebugDll'
    }
}

Describe "PHP: MariaDB, exportar e importar la base de un proyecto (94)" {

    $w = Join-Path $RaizTmp ('maria-sql-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
    New-Item -ItemType Directory -Path $w -Force | Out-Null

    It "la copia: con el nombre de la base y la fecha; la de antes de importar, con los datos del kit (no en Descargas)" {
        $t = [datetime]'2026-12-14T17:11:03'
        Get-MariaDbCopiaArchivo -Base 'tienda' -Ahora $t -Carpeta 'C:\x' | Should Be 'C:\x\tienda-20261214-171103.sql'
        Get-MariaDbCopiaArchivo -Base 'tienda' -Que 'antes-de-importar' -Ahora $t -Carpeta 'C:\x' | Should Be 'C:\x\tienda-antes-de-importar-20261214-171103.sql'
        (Split-Path -Parent (Get-MariaDbCopiaArchivo -Base 'tienda')) | Should Be ([IO.Path]::Combine((Get-KitCarpetaDescargas), 'CriisDevKit-MariaDB'))
        $MariaDbCopias.StartsWith($env:LOCALAPPDATA) | Should Be $true
        @($KitDatosLocales | Where-Object { $_.Nombre -eq 'mariadb-copias' -and $_.Aparte -and -not $_.Regenerable }).Count | Should Be 1
    }

    Context "exportar: mariadb-dump" {
        Mock Invoke-MariaDbPrograma { [PSCustomObject]@{ Codigo = 0; Salida = '' } }
        It "la base entera y coherente, directa al archivo, sin CREATE DATABASE (se carga en la que se quiera)" {
            $f = Join-Path $w 'sub\tienda.sql'
            [void](Export-MariaDbBase -Bin 'C:\m\bin' -Cnf 'C:\d\cliente.cnf' -Base 'tienda' -Archivo $f)
            Test-Path -LiteralPath (Join-Path $w 'sub') | Should Be $true
            Assert-MockCalled Invoke-MariaDbPrograma -Times 1 -Exactly -ParameterFilter {
                $Exe -eq 'C:\m\bin\mariadb-dump.exe' -and $Cnf -eq 'C:\d\cliente.cnf' -and
                ($Argumentos -join ' ') -eq "--single-transaction --routines --events --triggers --default-character-set=utf8mb4 --result-file=$f tienda" }
        }
    }

    It "importar: el .sql entero por la entrada, sin el BOM del Bloc de notas (y sin tocar lo demas)" {
        $exe = Join-Path $w 'bytes.exe'
        Add-Type -OutputAssembly $exe -OutputType ConsoleApplication -TypeDefinition @'
public static class Bytes { public static void Main() {
    var ms = new System.IO.MemoryStream(); System.Console.OpenStandardInput().CopyTo(ms); var b = ms.ToArray();
    System.Console.Write(b.Length + ":" + (b.Length > 0 ? b[0].ToString("X2") : "-"));
} }
'@
        $conBom = Join-Path $w 'con-bom.sql'; [IO.File]::WriteAllText($conBom, "SELECT 'Pena';", (New-Object Text.UTF8Encoding($true)))
        $sinBom = Join-Path $w 'sin-bom.sql'; [IO.File]::WriteAllText($sinBom, "SELECT 'Pena';", (New-Object Text.UTF8Encoding($false)))
        "$((Invoke-MariaDbPrograma -Exe $exe -Cnf 'C:\d\cliente.cnf' -ArchivoEntrada $conBom).Salida)|$((Invoke-MariaDbPrograma -Exe $exe -Cnf 'C:\d\cliente.cnf' -ArchivoEntrada $sinBom).Salida)" | Should Be '14:53|14:53'
        # Y uno grande (mas de lo que cabe en el buffer de la salida) llega entero.
        $grande = Join-Path $w 'grande.sql'; [IO.File]::WriteAllText($grande, ("INSERT INTO t VALUES (1);`n" * 40000))
        (Invoke-MariaDbPrograma -Exe $exe -Cnf 'C:\d\cliente.cnf' -ArchivoEntrada $grande).Salida | Should Be "$((Get-Item $grande).Length):49"
    }

    It "del error, lo que importa: sus lineas ERROR, no el marco de guiones con la sentencia" {
        Get-MariaDbError -Salida "--------------`r`nINSERT INTO no_existe VALUES (1)`r`n--------------`r`n`r`nERROR 1146 (42S02) at line 1: Table 'tienda.no_existe' doesn't exist" |
            Should Be "ERROR 1146 (42S02) at line 1: Table 'tienda.no_existe' doesn't exist"
        Get-MariaDbError -Salida "  algo raro  " | Should Be 'algo raro'
    }

    It "Start-MariaDB: crear, exportar e importar sacan la base igual; importar copia antes (si hay tablas) y dice como volver" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-MariaDB.ps1') -Raw
        ([regex]::Matches($t, '\$base = Resolve-Base; if \(-not \$base\) \{ exit 1 \}')).Count | Should Be 2
        $t | Should Match '(?s)if \(\$tablas\) \{\s*\$copia = Get-MariaDbCopiaArchivo -Base \$base -Que ''antes-de-importar'' -Carpeta \$MariaDbCopias.*Export-MariaDbBase.*exit 1 \}.*Remove-KitArchivosViejos -Carpeta \$MariaDbCopias.*-ArchivoEntrada \$origen'
        $t | Should Match 'Para dejarla como estaba:  \.\\bin\\start\\Start-MariaDB\.bat -Importar `"\$copia`" -Nombre \$base'
        $t | Should Match 'No hay ninguna base \$base\. Creala primero'
    }

    Remove-Item -LiteralPath $w -Recurse -Force -ErrorAction SilentlyContinue
}

Describe "PHP: MariaDB, la conexion en el .env del proyecto (94, -EscribirEnv)" {

    $w = Join-Path $RaizTmp ('maria-env-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
    $conexion = Get-MariaDbEnv -Nombre 'tienda' -Clave 'K123abc' -Puerto 3306 -Version '11.8.10'
    $copias = Join-Path $w 'lad\env-copias'
    function Proyecto { param([string]$Nombre, [string]$Consola, [hashtable]$Archivos = @{})
        $p = Join-Path $w $Nombre
        New-Item -ItemType Directory -Path (Split-Path -Parent (Join-Path $p $Consola)) -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $p $Consola), '<?php')
        foreach ($k in $Archivos.Keys) { [IO.File]::WriteAllText((Join-Path $p $k), $Archivos[$k]) }
        return $p
    }
    # El .env.example de Laravel 11: SQLite por defecto y las de MySQL comentadas.
    $laravel11 = "APP_NAME=Laravel`nAPP_KEY=`n`nDB_CONNECTION=sqlite`n# DB_HOST=127.0.0.1`n# DB_PORT=3306`n# DB_DATABASE=laravel`n# DB_USERNAME=root`n# DB_PASSWORD=`n`nSESSION_DRIVER=database`n"

    It "las lineas: la activa se cambia, la comentada (Laravel 11) se descomenta, la que falta se anade; lo demas igual" {
        $v = [ordered]@{ DB_CONNECTION = 'mysql'; DB_HOST = '127.0.0.1'; DB_DATABASE = 'tienda'; DB_PASSWORD = 'K123abc'; NUEVA = 'x' }
        Set-EnvValores -Texto $laravel11 -Valores $v |
            Should Be "APP_NAME=Laravel`nAPP_KEY=`n`nDB_CONNECTION=mysql`nDB_HOST=127.0.0.1`n# DB_PORT=3306`nDB_DATABASE=tienda`n# DB_USERNAME=root`nDB_PASSWORD=K123abc`n`nSESSION_DRIVER=database`nNUEVA=x`n"
        # Con CRLF, CRLF; sin salto al final, se le pone antes de anadir.
        Set-EnvValores -Texto "A=1`r`nB=2" -Valores ([ordered]@{ B = '3'; C = '4' }) | Should Be "A=1`r`nB=3`r`nC=4`r`n"
        Set-EnvValores -Texto '' -Valores ([ordered]@{ A = '1' }) | Should Be "A=1`n"
    }

    It "donde: Laravel, su .env; Symfony, su .env.local (el .env se sube al repositorio); otro, ninguno" {
        (Get-MariaDbEnvDestino -Proyecto (Proyecto 'd-laravel' 'artisan')).Archivo | Should Be (Join-Path $w 'd-laravel\.env')
        (Get-MariaDbEnvDestino -Proyecto (Proyecto 'd-symfony' 'bin\console')).Archivo | Should Be (Join-Path $w 'd-symfony\.env.local')
        Get-MariaDbEnvDestino -Proyecto (Proyecto 'd-otro' 'index.php') | Should BeNullOrEmpty
    }

    It "un Laravel con su .env: la conexion entera con su clave, y la copia del de antes FUERA del proyecto" {
        $p = Proyecto 'laravel' 'artisan' @{ '.env' = $laravel11 }
        $r = Write-MariaDbEnvProyecto -Proyecto $p -Conexion $conexion -Copias $copias -Ahora ([datetime]'2026-12-14T18:00:00')
        $t = [IO.File]::ReadAllText((Join-Path $p '.env'))
        foreach ($l in 'DB_CONNECTION=mysql', 'DB_HOST=127.0.0.1', 'DB_PORT=3306', 'DB_DATABASE=tienda', 'DB_USERNAME=tienda', 'DB_PASSWORD=K123abc', 'SESSION_DRIVER=database') { $t | Should Match "(?m)^$([regex]::Escape($l))$" }
        $r.Copia | Should Be (Join-Path $copias 'laravel-env-20261214-180000')
        [IO.File]::ReadAllText($r.Copia) | Should Be $laravel11
        $r.Copia.StartsWith($p) | Should Be $false
        @(Get-ChildItem -LiteralPath $p -Force | ForEach-Object { $_.Name } | Sort-Object) -join ' ' | Should Be '.env artisan'
    }

    It "un Laravel sin .env: lo hace desde .env.example (que no se toca) y avisa de su clave" {
        $p = Proyecto 'laravel-nuevo' 'artisan' @{ '.env.example' = $laravel11 }
        $r = Write-MariaDbEnvProyecto -Proyecto $p -Conexion $conexion -Copias $copias
        "$($r.DesdePlantilla)|$($null -eq $r.Copia)" | Should Be 'True|True'
        [IO.File]::ReadAllText((Join-Path $p '.env')) | Should Match '(?m)^DB_PASSWORD=K123abc$'
        [IO.File]::ReadAllText((Join-Path $p '.env.example')) | Should Be $laravel11
    }

    It "un Symfony: DATABASE_URL en su .env.local; un framework que no se sabe: nada" {
        $p = Proyecto 'symfony' 'bin\console' @{ '.env' = "DATABASE_URL=`"postgresql://app:!ChangeMe!@127.0.0.1:5432/app`"`n" }
        $r = Write-MariaDbEnvProyecto -Proyecto $p -Conexion $conexion -Copias $copias
        $r.Archivo | Should Be (Join-Path $p '.env.local')
        [IO.File]::ReadAllText((Join-Path $p '.env.local')) | Should Be "DATABASE_URL=`"mysql://tienda:K123abc@127.0.0.1:3306/tienda?serverVersion=11.8.10-MariaDB&charset=utf8mb4`"`n"
        [IO.File]::ReadAllText((Join-Path $p '.env')) | Should Match 'postgresql'
        $otro = Proyecto 'otro' 'index.php'
        Write-MariaDbEnvProyecto -Proyecto $otro -Conexion $conexion -Copias $copias | Should BeNullOrEmpty
        @(Get-ChildItem -LiteralPath $otro -Force).Count | Should Be 1
    }

    It "Start-MariaDB -CrearBase -EscribirEnv: en el proyecto de -Path, solo con una clave nueva; y que las copias son tuyas" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-MariaDB.ps1') -Raw
        $t | Should Match '(?s)if \(\$clave -and \$EscribirEnv\) \{.*Resolve-PhpProyecto -Path \$Path.*Write-MariaDbEnvProyecto -Proyecto \$carpeta -Conexion \$paraEnv'
        @($KitDatosLocales | Where-Object { $_.Nombre -eq 'env-copias' -and $_.Aparte }).Count | Should Be 1
        $EnvCopias.StartsWith($env:LOCALAPPDATA) | Should Be $true
    }

    Remove-Item -LiteralPath $w -Recurse -Force -ErrorAction SilentlyContinue
}

Describe "PHP: el Doctor de MariaDB" {

    . (Join-Path $KitRoot "lib\Doctor.ps1")
    function Reset-Doctor { $script:JsonSections = @(); $script:ReportLines = @(); $script:Problems = 0; $script:Warnings = 0; $script:Fixes = @() }
    function Seccion { @($script:JsonSections | Where-Object { $_.titulo -eq 'MariaDB' })[0] }
    function Check { param([string]$Etiqueta) @(@(Seccion).comprobaciones | Where-Object { $_.etiqueta.Trim() -eq $Etiqueta })[0] }
    Mock Write-Host { }

    $w = Join-Path $RaizTmp ('doctor-maria-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
    $MariaDbRoot = Join-Path $w 'MariaDB'; $MariaDbDatos = Join-Path $w 'lad\CriisDevKit\mariadb-datos'
    function Programas { param([string]$Version)
        $c = Join-Path $MariaDbRoot "mariadb-$((Get-MariaDbLinea $Version))"
        New-Item -ItemType Directory -Path (Join-Path $c 'bin') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $c 'bin\mariadbd.exe'), 'x')
        [IO.File]::WriteAllText((Join-Path $c '.criisdevkit-origen'), "downloads.mariadb.org mariadb-$Version-winx64.zip")
    }
    function Datos { param([string]$Version)
        New-Item -ItemType Directory -Path (Join-Path $MariaDbDatos 'mysql') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $MariaDbDatos 'criisdevkit-version.txt'), $Version)
    }
    function Limpiar { Remove-Item -LiteralPath $w -Recurse -Force -ErrorAction SilentlyContinue }

    Context "parada, con el puerto libre" {
        Mock Get-KitMariaDbEnMarcha { @() }
        Mock Test-PuertoOcupado { $false }

        It "sin MariaDB (ni programas ni datos), ni sale" {
            Limpiar; Reset-Doctor; Test-MariaDbInstall
            Seccion | Should BeNullOrEmpty
        }

        It "instalada y con sus datos de la misma version: en verde, y como arrancarla" {
            Limpiar; Programas '11.8.10'; Datos '11.8.10'; Reset-Doctor; Test-MariaDbInstall
            "$((Check 'mariadb-11.8').estado)|$((Check 'mariadb-11.8').valor)" | Should Be 'ok|MariaDB 11.8.10'
            (Check 'Datos').valor | Should Be "de la 11.8.10, en $MariaDbDatos"
            Check 'version' | Should BeNullOrEmpty
            "$((Check 'En marcha').estado)|$((Check 'En marcha').valor)" | Should Be 'info|no (se arranca con la 94)'
            $script:Problems + $script:Warnings | Should Be 0
        }

        It "datos de una mas nueva: no arrancaria (y que instalar); de una mas vieja: se ponen al dia" {
            Limpiar; Programas '11.8.10'; Datos '12.3.4'; Reset-Doctor; Test-MariaDbInstall
            (Check 'version').estado | Should Be 'fail'
            ((Check 'version').detalles -join ' ') | Should Match ([regex]::Escape('Setup-MariaDB.bat -Version 12.3'))
            Limpiar; Programas '12.3.4'; Datos '11.8.10'; Reset-Doctor; Test-MariaDbInstall
            (Check 'version').estado | Should Be 'info'
            (Check 'version').valor | Should Match 'mariadb-upgrade'
        }

        It "sin programas pero con datos, o al reves: lo dice" {
            Limpiar; Datos '11.8.10'; Reset-Doctor; Test-MariaDbInstall
            (Check 'Programas').estado | Should Be 'warn'
            Limpiar; Programas '11.8.10'; Reset-Doctor; Test-MariaDbInstall
            "$((Check 'Datos').estado)|$((Check 'Datos').valor)" | Should Be 'warn|sin preparar'
        }
    }

    Context "en marcha" {
        Mock Get-KitMariaDbEnMarcha { @(4321) }
        It "lo dice, con su puerto, y como pararla" {
            Limpiar; Programas '11.8.10'; Datos '11.8.10'; Reset-Doctor; Test-MariaDbInstall
            "$((Check 'En marcha').estado)|$((Check 'En marcha').valor)" | Should Be 'ok|si, en 127.0.0.1:3306'
            ((Check 'En marcha').detalles -join ' ') | Should Match 'Start-MariaDB\.bat -Parar'
        }
    }

    Context "parada, y otro programa en su puerto" {
        Mock Get-KitMariaDbEnMarcha { @() }
        Mock Test-PuertoOcupado { $true }
        It "no podria arrancar: lo dice, y como ver quien es" {
            Limpiar; Programas '11.8.10'; Datos '11.8.10'; Reset-Doctor; Test-MariaDbInstall
            (Check 'En marcha').estado | Should Be 'warn'
            ((Check 'En marcha').detalles -join ' ') | Should Match 'Find-Lock\.bat -Puerto 3306'
        }
    }

    Limpiar

    It "Doctor-Env la pasa, despues de PHP" {
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Doctor-Env.ps1') -Raw) | Should Match '(?m)^Test-PhpInstall\r?\nTest-MariaDbInstall\r?$'
    }
}

Describe "PHP: la CA de la empresa en el bundle" {

    $php = Join-Path $RaizTmp 'php-8.4'
    New-Item -ItemType Directory -Path (Join-Path $php 'extras\ssl') -Force | Out-Null
    $cafile = Join-Path $php 'extras\ssl\cacert.pem'
    [IO.File]::WriteAllText($cafile, "# raices publicas`r`n-----BEGIN CERTIFICATE-----`r`nPUBLICA==`r`n-----END CERTIFICATE-----`r`n")
    $pem = Join-Path $RaizTmp 'corp.pem'
    [IO.File]::WriteAllText($pem, "-----BEGIN CERTIFICATE-----`r`nEMPRESAXYZ==`r`n-----END CERTIFICATE-----`r`n")

    It "anade la CA de la empresa al bundle sin perder las raices, y no duplica" {
        Get-PhpCorpCa -PhpPath $php -PemPath $pem | Should Be $false
        Set-PhpCorpCa -PhpPath $php -PemPath $pem | Should Be $true
        $t = [IO.File]::ReadAllText($cafile)
        $t | Should Match 'PUBLICA=='      # las publicas siguen
        $t | Should Match 'EMPRESAXYZ=='   # y esta la de la empresa
        Get-PhpCorpCa -PhpPath $php -PemPath $pem | Should Be $true
        # Segunda vez: no la mete dos veces.
        Set-PhpCorpCa -PhpPath $php -PemPath $pem | Should Be $true
        ([regex]::Matches([IO.File]::ReadAllText($cafile), 'EMPRESAXYZ==')).Count | Should Be 1
    }

    It "sin PEM de la empresa, no hace nada" {
        Set-PhpCorpCa -PhpPath $php -PemPath (Join-Path $RaizTmp 'no-existe.pem') | Should Be $false
    }
}

Describe "PHP: las extensiones que lee el Doctor" {

    # Salida tipica de "php -m": dos secciones entre corchetes y una extension
    # por linea. El Doctor la compara con la lista que activa el php.ini.
    $salida = "[PHP Modules]`r`nCore`r`ncurl`r`nopenssl`r`nmbstring`r`n`r`n[Zend Modules]`r`nZend OPcache"

    It "saca las extensiones en minusculas y salta las cabeceras de seccion" {
        $ext = Get-PhpInstalledExtensions -Salida $salida
        $ext -contains 'curl'            | Should Be $true
        $ext -contains 'openssl'         | Should Be $true
        $ext -contains 'core'            | Should Be $true     # en minusculas
        $ext -contains '[php modules]'   | Should Be $false    # cabecera fuera
        $ext -contains '[zend modules]'  | Should Be $false
    }

    It "dice cuales de las que pide el kit no estan activas" {
        $activas = Get-PhpInstalledExtensions -Salida $salida   # curl, openssl, mbstring...
        $faltan  = Get-PhpMissingExtensions -Activas $activas -Necesita @('openssl', 'curl', 'mbstring', 'fileinfo', 'zip')
        # De las cinco que pide el kit, faltan fileinfo y zip (no estan en la salida).
        $faltan -contains 'fileinfo' | Should Be $true
        $faltan -contains 'zip'      | Should Be $true
        $faltan -contains 'curl'     | Should Be $false
        @($faltan).Count             | Should Be 2
    }

    It "si estan todas, no falta ninguna" {
        $activas = @('openssl', 'CURL', 'Mbstring')   # da igual mayus/minus
        @(Get-PhpMissingExtensions -Activas $activas -Necesita @('openssl', 'curl', 'mbstring')).Count | Should Be 0
    }
}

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

Describe "PHP: lo que necesita un proyecto aunque no lo declare (83)" {

    # El composer.json solo dice lo del proyecto. Un proyecto con Phalcon y
    # PostgreSQL no lo declaraba en ningun sitio: se veia al fallar.
    $p = Join-Path $RaizTmp ('necesita-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
    foreach ($d in 'controllers', 'models', 'vendor\algo\src', 'node_modules\x', 'storage\logs', 'tests') { New-Item -ItemType Directory -Path (Join-Path $p $d) -Force | Out-Null }
    [IO.File]::WriteAllText((Join-Path $p 'composer.json'), '{ "require": { "ext-intl": "*", "mpdf/mpdf": "*" } }')
    [IO.File]::WriteAllText((Join-Path $p 'composer.lock'), '{ "packages": [ { "name": "mpdf/mpdf", "require": { "php": "^7.4 || ^8.0", "ext-gd": "*", "ext-mbstring": "*" } }, { "name": "otro/sin-require" } ], "packages-dev": [ { "name": "phalcon/devtools", "require": { "php": ">=7.3", "ext-phalcon": ">4.0", "ext-PDO": "*" } } ] }')
    [IO.File]::WriteAllText((Join-Path $p 'Module.php'), "<?php`r`nnamespace App;`r`n`r`nuse phalcon\Di\Di;`r`n`r`nclass Module {`r`n  function a() { return new \PDO(`"pgsql:host=`$h;dbname=`$d`"); }`r`n  function b() { return new \PDO(`"sqlsrv:server=`$h`"); }`r`n}`r`n")
    [IO.File]::WriteAllText((Join-Path $p 'models\Img.php'), "<?php`r`n`$i = imagecreatetruecolor(10, 10);`r`n")
    # En vendor\, node_modules\ y storage\ no se mira: eso lo dice el composer.lock.
    [IO.File]::WriteAllText((Join-Path $p 'vendor\algo\src\A.php'), "<?php new SoapClient('x');")
    [IO.File]::WriteAllText((Join-Path $p 'node_modules\x\b.php'), "<?php ldap_connect('x');")
    [IO.File]::WriteAllText((Join-Path $p 'storage\logs\c.php'), "<?php new ZipArchive();")
    [IO.File]::WriteAllText((Join-Path $p '.env'), "APP_ENV=local`r`nDB_CONNECTION=mysql`r`n")
    [IO.File]::WriteAllText((Join-Path $p '.env.example'), "DATABASE_URL=`"postgresql://u:p@127.0.0.1/db`"`r`n")

    It "el composer.lock: las extensiones que piden las dependencias, y el PHP que acepta cada una" {
        $r = Get-ComposerLockRequisitos -Json ([IO.File]::ReadAllText((Join-Path $p 'composer.lock')))
        (@($r.Extensiones | ForEach-Object { "$($_.Nombre)<$($_.Paquete)" }) -join ',') | Should Be 'gd<mpdf/mpdf,mbstring<mpdf/mpdf,phalcon<phalcon/devtools,pdo<phalcon/devtools'
        (@($r.Php | ForEach-Object { "$($_.Paquete)=$($_.Restriccion)" }) -join ',') | Should Be 'mpdf/mpdf=^7.4 || ^8.0,phalcon/devtools=>=7.3'
        Get-ComposerLockRequisitos -Json '{ roto' | Should Be $null
        @((Get-ComposerLockRequisitos -Json '').Extensiones).Count | Should Be 0
    }

    It "los .php del proyecto, sin vendor\, node_modules\ ni storage\; y como mucho -Max" {
        (@(Get-PhpArchivosDelProyecto -Carpeta $p | ForEach-Object { $_.Substring($p.Length + 1) } | Sort-Object) -join ',') | Should Be 'models\Img.php,Module.php'
        @(Get-PhpArchivosDelProyecto -Carpeta $p -Max 1).Count | Should Be 1
    }

    It "el codigo y los .env: cada extension con donde se vio la primera vez (archivo y linea)" {
        $v = @(Get-PhpExtensionesDelCodigo -Carpeta $p)
        (@($v | ForEach-Object { "$($_.Nombre)=$($_.Archivo):$($_.Linea)" } | Sort-Object) -join ',') | Should Be 'gd=models\Img.php:2,pdo_mysql=.env:2,pdo_pgsql=Module.php:7,pdo_sqlsrv=Module.php:8,phalcon=Module.php:4'
    }

    It "todo junto, con su porque; y la version de PHP de cada dependencia" {
        $n = Get-PhpProyectoNecesita -Carpeta $p
        $n.Error | Should BeNullOrEmpty
        $por = @{}; foreach ($e in $n.Extensiones) { $por[$e.Nombre] = ($e.Motivos -join ' + ') }
        (@($por.Keys | Sort-Object) -join ',') | Should Be 'gd,intl,mbstring,pdo,pdo_mysql,pdo_pgsql,pdo_sqlsrv,phalcon'
        $por['intl'] | Should Be 'composer.json'
        $por['gd'] | Should Be 'mpdf/mpdf (composer.lock) + models\Img.php:2'
        $por['phalcon'] | Should Be 'phalcon/devtools (composer.lock) + Module.php:4'
        $por['pdo_pgsql'] | Should Be 'Module.php:7'
        @($n.PhpDependencias).Count | Should Be 2
    }

    # Un composer.json sin ext-* (lo normal): la 83 decia "no se pudo leer" y paraba,
    # porque una lista vacia que sale de una funcion llega como $null.
    It "sin composer.lock ni codigo que diga nada, y su composer.json sin ext-*: nada, sin error; un composer.lock roto, el error" {
        $q = Join-Path $RaizTmp ('necesita-vacio-' + [Guid]::NewGuid().ToString('N').Substring(0, 6)); New-Item -ItemType Directory -Path $q -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $q 'composer.json'), '{ "require": { "php": ">=8.1" } }')
        $n = Get-PhpProyectoNecesita -Carpeta $q
        "$(@($n.Extensiones).Count)|$(@($n.PhpDependencias).Count)|$($n.Error)" | Should Be '0|0|'
        [IO.File]::WriteAllText((Join-Path $q 'composer.lock'), '{ roto')
        (Get-PhpProyectoNecesita -Carpeta $q).Error | Should Match 'composer\.lock no se pudo leer'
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

Describe "PHP: leer la build de PHP del marcador de origen" {

    It "saca linea, compilador y arquitectura (x64 -> x86_64) de un NTS" {
        $b = Get-PhpBuildTokens -Origen 'windows.php.net php-8.4.3-nts-Win32-vs16-x64.zip'
        $b.PhpLine    | Should Be '8.4'
        $b.Compiler   | Should Be 'vs16'
        $b.Arch       | Should Be 'x86_64'
        $b.ThreadSafe | Should Be $false
    }

    It "un build thread-safe (sin -nts-) sale como ThreadSafe" {
        (Get-PhpBuildTokens -Origen 'php-8.3.10-Win32-vs16-x64.zip').ThreadSafe | Should Be $true
    }

    It "lo que no reconoce da nulo" {
        Get-PhpBuildTokens -Origen 'cualquier cosa' | Should BeNullOrEmpty
    }
}

Describe "PHP: encontrar la DLL de Xdebug en la pagina" {

    # Un trozo de HTML como el de xdebug.org: el enlace al .dll con su SHA-256 en
    # el title.
    $sha = 'a94d4fcfe4086a300b2decaf7c04e59f4981aa5e56992d48b55c5e49dfd9b9ee'
    $html = '<a href="/files/php_xdebug-3.5.3-8.4-nts-vs17-x86_64.dll" title="' + $sha + '">php_xdebug-3.5.3-8.4-nts-vs17-x86_64.dll</a>'

    It "coge el nombre del .dll y su SHA-256 para la build que encaja" {
        $r = Get-XdebugDllFromPage -Html $html -PhpLine '8.4' -Compiler 'vs17' -Arch 'x86_64'
        $r.FileName | Should Be 'php_xdebug-3.5.3-8.4-nts-vs17-x86_64.dll'
        $r.Sha256   | Should Be $sha
    }

    It "distingue NTS de TS: no da la NTS cuando se pide TS" {
        Get-XdebugDllFromPage -Html $html -PhpLine '8.4' -Compiler 'vs17' -Arch 'x86_64' -ThreadSafe | Should BeNullOrEmpty
    }

    It "si no hay DLL para esa build, nulo" {
        Get-XdebugDllFromPage -Html $html -PhpLine '8.3' -Compiler 'vs16' -Arch 'x86_64' | Should BeNullOrEmpty
    }

    # La pagina real trae la ultima estable y la ultima pre-release. No hay que
    # depender del orden: aunque la alpha salga PRIMERO, se coge la estable mas alta.
    It "ignora las pre-release (alpha/beta/RC) y coge la estable mas alta, salga donde salga" {
        $shaAlpha = '1111111111111111111111111111111111111111111111111111111111111111'
        $shaVieja = '2222222222222222222222222222222222222222222222222222222222222222'
        $pagina = @(
            '<a href="/files/php_xdebug-3.6.0alpha1-8.4-nts-vs17-x86_64.dll" title="' + $shaAlpha + '">alpha</a>'
            '<a href="/files/php_xdebug-3.4.0-8.4-nts-vs17-x86_64.dll" title="' + $shaVieja + '">vieja</a>'
            '<a href="/files/php_xdebug-3.5.3-8.4-nts-vs17-x86_64.dll" title="' + $sha + '">buena</a>'
        ) -join "`n"
        $r = Get-XdebugDllFromPage -Html $pagina -PhpLine '8.4' -Compiler 'vs17' -Arch 'x86_64'
        $r.FileName | Should Be 'php_xdebug-3.5.3-8.4-nts-vs17-x86_64.dll'
        $r.Sha256   | Should Be $sha
    }

    It "si para esa build solo hay pre-release, no baja nada (nulo)" {
        $soloAlpha = '<a href="/files/php_xdebug-3.6.0alpha1-8.6-nts-vs17-x86_64.dll" title="' + $sha + '">x</a>'
        Get-XdebugDllFromPage -Html $soloAlpha -PhpLine '8.6' -Compiler 'vs17' -Arch 'x86_64' | Should BeNullOrEmpty
    }
}

Describe "PHP: el launch.json de Xdebug y el bloque del php.ini" {

    It "el launch.json es 'Listen for Xdebug' en el 9003, tipo php" {
        $j = Get-XdebugLaunchJson
        $j | Should Match 'Listen for Xdebug'
        $j | Should Match '"type": "php"'
        $j | Should Match '"port": 9003'
        ($j | ConvertFrom-Json).configurations[0].port | Should Be 9003   # y es JSON valido
    }

    It "el bloque del php.ini carga la DLL y activa el modo debug, sin duplicar" {
        $t = Add-PhpXdebugConfig -Texto "zend_extension=php_opcache.dll`r`n" -DllPath 'C:\kit\Php\php-8.4\ext\php_xdebug.dll'
        $t | Should Match 'php_opcache\.dll'                 # no pisa opcache
        $t | Should Match 'zend_extension="C:\\kit\\Php\\php-8.4\\ext\\php_xdebug\.dll"'
        $t | Should Match 'xdebug.mode=debug'
        $t | Should Match 'xdebug.client_port=9003'
        # Idempotente: pasarlo otra vez no mete el bloque dos veces.
        $t2 = Add-PhpXdebugConfig -Texto $t -DllPath 'C:\kit\Php\php-8.4\ext\php_xdebug.dll'
        ([regex]::Matches($t2, 'xdebug.mode=debug')).Count | Should Be 1
    }

    # En php.ini, & ( ) ! ~ son operadores: una ruta con ellos sin comillas
    # rompia el archivo. La ruta tiene que ir entera dentro de las comillas.
    It "la ruta de la DLL va entre comillas, tambien con & y parentesis" {
        $ruta = 'C:\Marks & Spencer (x86)\Php\php-8.4\ext\php_xdebug.dll'
        $t = Add-PhpXdebugConfig -Texto '' -DllPath $ruta
        $t | Should Match ([regex]::Escape('zend_extension="' + $ruta + '"'))
    }
}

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

Describe "PHP: que PHP usa cada comando (el que pide el proyecto)" {

    # PHP instalados de mentira: la carpeta, su php.exe (no se ejecuta) y el
    # marcador de origen con la version completa, como lo deja Setup-PhpEnv.
    $raiz = Join-Path $RaizTmp 'elegir'
    function Instalado { param([string]$Linea, [string]$Completa)
        $d = Join-Path $raiz "php-$Linea"
        New-Item -ItemType Directory -Path $d -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $d 'php.exe'), 'x')
        if ($Completa) { [IO.File]::WriteAllText((Join-Path $d '.criisdevkit-origen'), "windows.php.net php-$Completa-nts-Win32-vs17-x64.zip`r`n") }
        Get-Item -LiteralPath $d
    }
    function Proyecto { param([string]$Nombre, [string]$Json)
        $d = Join-Path $raiz "proy-$Nombre"
        New-Item -ItemType Directory -Path $d -Force | Out-Null
        if ($null -ne $Json) { [IO.File]::WriteAllText((Join-Path $d 'composer.json'), $Json) }
        $d
    }
    # Desordenados a proposito: el orden lo pone Select-KitPhp.
    $p81 = Instalado '8.1' '8.1.31'
    $p84 = Instalado '8.4' '8.4.3'
    $p82 = Instalado '8.2' '8.2.27'
    $todos = @($p81, $p84, $p82)
    function Elegir { param([string]$Version, [string]$Proyecto) Select-KitPhp -Version $Version -Proyecto $Proyecto -Instalados $todos }

    Context "la version completa de cada PHP" {
        It "sale del marcador de origen, sin lanzar php" {
            Mock Invoke-NativeCommand { throw 'no deberia lanzarse' }
            Get-PhpFullVersion -Php $p82 | Should Be '8.2.27'
        }
    }

    Context "la version completa de un PHP sin marcador (instalacion de antes)" {
        $viejo = Instalado '8.0' $null
        It "se le pregunta a php" {
            Mock Invoke-NativeCommand { [PSCustomObject]@{ ExitCode = 0; Output = "8.0.30`r`n" } }
            Get-PhpFullVersion -Php $viejo | Should Be '8.0.30'
        }
    }

    Context "y si php tampoco contesta" {
        $viejo = Instalado '7.4' $null
        It "la linea de la carpeta" {
            Mock Invoke-NativeCommand { [PSCustomObject]@{ ExitCode = -1; Output = 'no arranca' } }
            Get-PhpFullVersion -Php $viejo | Should Be '7.4'
        }
    }

    Context "elegir" {
        It "un proyecto que pide '^8.1 <8.4': el mas alto que encaja (8.2), no el mas reciente" {
            $s = Elegir -Proyecto (Proyecto 'a' '{ "require": { "php": "^8.1 <8.4" } }')
            $s.Php.Name | Should Be 'php-8.2'
            $s.Version | Should Be '8.2.27'
            $s.Motivo | Should Be 'proyecto'
            $s.MasReciente.Name | Should Be 'php-8.4'
        }
        It "decide con la version completa: '>=8.2.5 <8.3' lo cumple el 8.2.27 (con '8.2' a secas no)" {
            (Elegir -Proyecto (Proyecto 'b' '{ "require": { "php": ">=8.2.5 <8.3" } }')).Php.Name | Should Be 'php-8.2'
        }
        It "si ninguno encaja, el mas reciente, y lo dice" {
            $s = Elegir -Proyecto (Proyecto 'c' '{ "require": { "php": "^7.4" } }')
            $s.Php.Name | Should Be 'php-8.4'
            $s.Motivo | Should Be 'ninguna-encaja'
        }
        It "sin restriccion de PHP, sin composer.json, sin proyecto o con un JSON roto: el mas reciente" {
            (Elegir -Proyecto (Proyecto 'd' '{ "require": { "monolog/monolog": "^3" } }')).Motivo | Should Be 'mas-reciente'
            (Elegir -Proyecto (Proyecto 'e' $null)).Php.Name | Should Be 'php-8.4'
            (Elegir).Php.Name | Should Be 'php-8.4'
            (Elegir -Proyecto (Proyecto 'f' '{ roto')).Php.Name | Should Be 'php-8.4'
        }
        It "-Version manda sobre el proyecto" {
            $s = Elegir -Version '8.1' -Proyecto (Proyecto 'g' '{ "require": { "php": "^8.4" } }')
            $s.Php.Name | Should Be 'php-8.1'
            $s.Motivo | Should Be 'pedida'
        }
        It "una -Version que no esta, o ningun PHP: error, sin elegir nada" {
            $s = Elegir -Version '7.0'
            $s.Error | Should Be 'no-instalada'
            $s.Php | Should BeNullOrEmpty
            (Select-KitPhp -Instalados @()).Error | Should Be 'sin-php'
        }
        It "ordena por version, no por texto: 8.10 va antes que 8.9" {
            $a = Instalado '8.9' '8.9.0'; $b = Instalado '8.10' '8.10.0'
            (Select-KitPhp -Instalados @($a, $b)).Php.Name | Should Be 'php-8.10'
            @((Select-KitPhp -Instalados @($a, $b)).Todos | ForEach-Object { $_.Name }) -join ',' | Should Be 'php-8.10,php-8.9'
        }
    }

    Context "lo que se dice" {
        Mock Write-Host { }

        It "los errores devuelven falso (el comando sale con 1) y dicen como instalar" {
            Write-KitPhpSeleccion -Seleccion (Elegir -Version '7.0') | Should Be $false
            Assert-MockCalled Write-Host -Scope It -ParameterFilter { "$Object" -match 'Setup-PhpEnv\.bat -PhpVersion 7\.0' }
            Write-KitPhpSeleccion -Seleccion (Select-KitPhp -Instalados @()) | Should Be $false
        }
        It "si el proyecto hizo elegir otro, cual y por que" {
            Write-KitPhpSeleccion -Seleccion (Elegir -Proyecto (Proyecto 'h' '{ "require": { "php": "^8.1 <8.4" } }')) | Should Be $true
            Assert-MockCalled Write-Host -Scope It -ParameterFilter { "$Object" -match "^PHP 8\.2\.27: el que pide el composer\.json \('\^8\.1 <8\.4'\); el 8\.4 no encaja" }
        }
        It "si ninguno encaja, el aviso" {
            Write-KitPhpSeleccion -Seleccion (Elegir -Proyecto (Proyecto 'i' '{ "require": { "php": "^7.4" } }')) | Should Be $true
            Assert-MockCalled Write-Host -Scope It -ParameterFilter { "$Object" -match "ninguno de los instalados encaja: se usa el 8\.4\.3" }
        }
        It "si es el de siempre (el mas reciente), no dice nada" {
            Write-KitPhpSeleccion -Seleccion (Elegir -Proyecto (Proyecto 'j' '{ "require": { "php": ">=8.1" } }')) | Should Be $true
            Write-KitPhpSeleccion -Seleccion (Elegir) | Should Be $true
            Assert-MockCalled Write-Host -Scope It -Times 0 -Exactly
        }
    }

    It "los 7 comandos de PHP eligen asi, y los de un proyecto le pasan su carpeta" {
        foreach ($n in 'Start-PhpLint', 'Start-PhpServer', 'Start-PhpTest', 'Start-PhpCheck', 'Start-PhpDebug', 'Start-PhpProject', 'Start-PhpEnv') {
            $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre "$n.ps1") -Raw
            "$n=$($t -match 'Select-KitPhp -Version \$Version' -and $t -match 'Write-KitPhpSeleccion -Seleccion \$sel' -and $t -notmatch 'Get-InstalledPhp')" | Should Be "$n=True"
        }
        foreach ($n in 'Start-PhpLint', 'Start-PhpServer', 'Start-PhpTest', 'Start-PhpCheck', 'Start-PhpDebug', 'Start-PhpProject') {
            $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre "$n.ps1") -Raw
            "$n=$($t -match 'Select-KitPhp -Version \$Version -Proyecto \$carpeta')" | Should Be "$n=True"
        }
    }

    It "Start-PhpDebug sabe el proyecto ANTES de elegir PHP (Xdebug va en el PHP del proyecto)" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpDebug.ps1') -Raw
        $t.IndexOf('$carpeta = Resolve-PhpProyecto') | Should BeLessThan $t.IndexOf('Select-KitPhp')
        $t.IndexOf('$carpeta = Resolve-PhpProyecto') | Should BeGreaterThan 0
    }

    # Un proyecto que no dice su version (o la dice mal) iba siempre con la mas
    # reciente. Use-PhpVersion (96) la fija, fuera del proyecto: su repositorio no
    # cambia. (Aqui, el archivo es el de la temporal: ver la cabecera.)
    Context "la linea fijada para un proyecto (Use-PhpVersion)" {
        AfterEach { Remove-Item -LiteralPath $PhpLineasProyectos -Force -ErrorAction SilentlyContinue }
        Mock Write-Host { }

        It "se guarda por carpeta (sin la barra del final, sin distinguir mayusculas) y se quita" {
            Set-PhpLineaFijada -Proyecto 'C:\proy\uno\' -Linea '8.3'
            Set-PhpLineaFijada -Proyecto 'C:\proy\dos' -Linea '8.2'
            Set-PhpLineaFijada -Proyecto 'C:\PROY\UNO' -Linea '8.1'
            "$(Get-PhpLineaFijada -Proyecto 'c:\proy\uno')|$(Get-PhpLineaFijada -Proyecto 'C:\proy\dos\')|$(Get-PhpLineaFijada -Proyecto 'C:\proy\tres')" | Should Be '8.1|8.2|'
            @(Get-PhpLineasFijadas).Count | Should Be 2
            Set-PhpLineaFijada -Proyecto 'C:\proy\uno' -Quitar
            "$(Get-PhpLineaFijada -Proyecto 'C:\proy\uno')|$(Get-PhpLineaFijada -Proyecto 'C:\proy\dos')" | Should Be '|8.2'
            # Sin ninguna, el archivo se va.
            Set-PhpLineaFijada -Proyecto 'C:\proy\dos' -Quitar
            Test-Path -LiteralPath $PhpLineasProyectos | Should Be $false
        }
        It "una carpeta con tildes sobrevive al archivo; lo que no tiene su forma se ignora" {
            Set-PhpLineaFijada -Proyecto "C:\proy\a$([char]0xF1)o" -Linea '8.3'
            Get-PhpLineaFijada -Proyecto "C:\proy\a$([char]0xF1)o" | Should Be '8.3'
            Add-Content -LiteralPath $PhpLineasProyectos -Value "basura`r`nC:\x`tocho" -Encoding UTF8
            @(Get-PhpLineasFijadas).Count | Should Be 1
        }
        It "manda sobre el composer.json y sobre la mas reciente; si no encaja con el composer.json, lo apunta" {
            $p = Proyecto 'fija' '{ "require": { "php": "^8.4" } }'
            Set-PhpLineaFijada -Proyecto $p -Linea '8.2'
            $s = Elegir -Proyecto $p
            "$($s.Php.Name)|$($s.Version)|$($s.Motivo)|$($s.Fijada)|$($s.FijadaNoEncaja)" | Should Be 'php-8.2|8.2.27|fijada|8.2|True'
            Set-PhpLineaFijada -Proyecto $p -Linea '8.4'
            (Elegir -Proyecto $p).FijadaNoEncaja | Should Be $false
        }
        It "-Version manda sobre la fijada (para una vez); sin proyecto, la fijada no cuenta" {
            $p = Proyecto 'fija-v' $null
            Set-PhpLineaFijada -Proyecto $p -Linea '8.2'
            "$((Elegir -Version '8.1' -Proyecto $p).Php.Name)|$((Elegir).Php.Name)" | Should Be 'php-8.1|php-8.4'
        }
        It "una fijada que no esta instalada: error, sin elegir otra a escondidas" {
            $p = Proyecto 'fija-no' $null
            Set-PhpLineaFijada -Proyecto $p -Linea '7.4'
            $s = Elegir -Proyecto $p
            "$($s.Error)|$($s.Fijada)|$($s.Php)" | Should Be 'fijada-no-instalada|7.4|'
        }
        It "se dice la fijada, siempre (aunque sea la mas reciente), y el aviso si no encaja con el composer.json" {
            $p = Proyecto 'fija-dice' '{ "require": { "php": "^8.4" } }'
            Set-PhpLineaFijada -Proyecto $p -Linea '8.2'
            Write-KitPhpSeleccion -Seleccion (Elegir -Proyecto $p) | Should Be $true
            Assert-MockCalled Write-Host -Scope It -ParameterFilter { "$Object" -match '^PHP 8\.2\.27: el fijado para este proyecto' }
            Assert-MockCalled Write-Host -Scope It -ParameterFilter { "$Object" -match "su composer\.json pide '\^8\.4', y el 8\.2 no encaja" }
            Set-PhpLineaFijada -Proyecto $p -Linea '8.4'
            Write-KitPhpSeleccion -Seleccion (Elegir -Proyecto $p) | Should Be $true
            Assert-MockCalled Write-Host -Scope It -ParameterFilter { "$Object" -match '^PHP 8\.4\.3: el fijado para este proyecto' }
        }
        It "la que no esta instalada: falso, como instalarla y como quitarla" {
            $p = Proyecto 'fija-dice-no' $null
            Set-PhpLineaFijada -Proyecto $p -Linea '7.4'
            Write-KitPhpSeleccion -Seleccion (Elegir -Proyecto $p) | Should Be $false
            Assert-MockCalled Write-Host -Scope It -ParameterFilter { "$Object" -match 'Setup-PhpEnv\.bat -PhpVersion 7\.4' }
            Assert-MockCalled Write-Host -Scope It -ParameterFilter { "$Object" -match 'Use-PhpVersion\.bat -Path <carpeta> -Quitar' }
        }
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

Describe "PHP: la ventana de frescura del cacert.pem" {

    It "dentro de la ventana es reciente; fuera, no" {
        $ahora = Get-Date
        Test-CacertEnVentana -Escrito $ahora.AddDays(-1)  -Ahora $ahora -Dias 7 | Should Be $true
        Test-CacertEnVentana -Escrito $ahora.AddDays(-30) -Ahora $ahora -Dias 7 | Should Be $false
        # Justo en el borde cuenta como pasado: a los 7 dias ya se re-baja.
        Test-CacertEnVentana -Escrito $ahora.AddDays(-7)  -Ahora $ahora -Dias 7 | Should Be $false
    }
}

Describe "PHP: la cache del cacert.pem del kit" {

    $pem = "# raices publicas de prueba`r`n-----BEGIN CERTIFICATE-----`r`nAAAA==`r`n-----END CERTIFICATE-----`r`n"

    It "guarda el bundle en la cache y lo copia de vuelta cuando es reciente" {
        $cache   = Join-Path $RaizTmp 'cache-ok\cacert.pem'
        $origen  = Join-Path $RaizTmp 'origen.pem'
        $destino = Join-Path $RaizTmp 'php-x\extras\ssl\cacert.pem'
        [IO.File]::WriteAllText($origen, $pem)

        Save-CacertToCache -Origen $origen -Cache $cache | Should Be $true
        Test-Path -LiteralPath $cache | Should Be $true

        # Recien guardado: es reciente, asi que se copia (no se baja nada).
        Get-CacertFromCache -Destino $destino -MaxDias 7 -Cache $cache | Should Be $true
        (Get-Content -LiteralPath $destino -Raw) | Should Match 'BEGIN CERTIFICATE'
    }

    It "si la cache esta pasada de fecha, no la usa" {
        $cache   = Join-Path $RaizTmp 'cache-vieja\cacert.pem'
        $destino = Join-Path $RaizTmp 'php-y\extras\ssl\cacert.pem'
        New-Item -ItemType Directory -Path (Split-Path -Parent $cache) -Force | Out-Null
        [IO.File]::WriteAllText($cache, $pem)
        (Get-Item -LiteralPath $cache).LastWriteTime = (Get-Date).AddDays(-30)

        Get-CacertFromCache -Destino $destino -MaxDias 7 -Cache $cache | Should Be $false
        Test-Path -LiteralPath $destino | Should Be $false
    }

    It "sin cache, no copia nada" {
        $cache   = Join-Path $RaizTmp 'no-existe\cacert.pem'
        $destino = Join-Path $RaizTmp 'php-z\extras\ssl\cacert.pem'
        Get-CacertFromCache -Destino $destino -MaxDias 7 -Cache $cache | Should Be $false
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

Describe "PHP: MariaDB portable (93 y 94)" {

    # Como contesta la API de mariadb.org (recortado).
    $lineas = @(
        [PSCustomObject]@{ release_id = '13.2'; release_status = 'RC';     release_support_type = 'Rolling' }
        [PSCustomObject]@{ release_id = '13.1'; release_status = 'Stable'; release_support_type = 'Rolling' }
        [PSCustomObject]@{ release_id = '12.3'; release_status = 'Stable'; release_support_type = 'Long Term Support' }
        [PSCustomObject]@{ release_id = '11.8'; release_status = 'Stable'; release_support_type = 'Long Term Support' }
        [PSCustomObject]@{ release_id = '10.11'; release_status = 'Stable'; release_support_type = 'Long Term Support' }
    )
    $ultima = '{"releases":{"12.3.4":{"release_id":"12.3.4","files":[' +
        '{"file_name":"mariadb-12.3.4-winx64-debugsymbols.zip","checksum":{"sha256sum":"aaa"}},' +
        '{"file_name":"mariadb-12.3.4-winx64.msi","checksum":{"sha256sum":"bbb"}},' +
        '{"file_name":"mariadb-12.3.4-winx64.zip","checksum":{"sha256sum":"178020ae"}},' +
        '{"file_name":"mariadb-12.3.4.tar.gz","checksum":{"sha256sum":"ccc"}}]}}}'

    It "la linea: la LTS estable mas alta (ni Rolling ni RC; 12.3 y no 10.11 por orden de texto), o la pedida" {
        Select-MariaDbLinea -Lineas $lineas | Should Be '12.3'
        Select-MariaDbLinea -Lineas $lineas -Version ' 11.8 ' | Should Be '11.8'
        Select-MariaDbLinea -Lineas $lineas -Version '9.9' | Should BeNullOrEmpty
        Select-MariaDbLinea -Lineas @($lineas[0], $lineas[1]) | Should BeNullOrEmpty
        # Como texto, '10.6' va antes que '10.11': por version, no.
        Select-MariaDbLinea -Lineas @([PSCustomObject]@{ release_id = '10.6'; release_status = 'Stable'; release_support_type = 'Long Term Support' }, $lineas[4]) | Should Be '10.11'
    }
    It "el zip de Windows (no el de simbolos ni el msi), por https y con su SHA-256" {
        $z = Get-MariaDbZip -Respuesta ($ultima | ConvertFrom-Json)
        "$($z.Version)|$($z.FileName)|$($z.Url)|$($z.Sha256)" | Should Be '12.3.4|mariadb-12.3.4-winx64.zip|https://downloads.mariadb.org/rest-api/mariadb/12.3.4/mariadb-12.3.4-winx64.zip|178020ae'
        Get-MariaDbZip -Respuesta ($ultima.Replace('"sha256sum":"178020ae"', '"md5sum":"x"') | ConvertFrom-Json) | Should BeNullOrEmpty
    }

    It "las instaladas, de la mas nueva a la mas vieja (solo las que tienen su mariadbd), y su version" {
        $raiz = Join-Path $RaizTmp 'maria-raiz'
        foreach ($v in '11.8', '12.3', '10.11') {
            $b = Join-Path $raiz "mariadb-$v\bin"; New-Item -ItemType Directory -Path $b -Force | Out-Null
            if ($v -ne '10.11') { [IO.File]::WriteAllText((Join-Path $b 'mariadbd.exe'), 'x') }
        }
        $i = @(Get-MariaDbInstaladas -Raiz $raiz)
        ($i | ForEach-Object { $_.Name }) -join ',' | Should Be 'mariadb-12.3,mariadb-11.8'
        [IO.File]::WriteAllText((Join-Path $i[0].FullName '.criisdevkit-origen'), "downloads.mariadb.org mariadb-12.3.4-winx64.zip`r`n")
        Get-MariaDbVersionDe -Carpeta $i[0] | Should Be '12.3.4'
        Get-MariaDbVersionDe -Carpeta $i[1] | Should Be '11.8'
    }

    It "la version de los datos: la que apunta el kit, si no la de MariaDB; y su linea" {
        $d = Join-Path $RaizTmp 'maria-datos-v'; New-Item -ItemType Directory -Path $d -Force | Out-Null
        Get-MariaDbVersionDatos -Datos $d | Should BeNullOrEmpty
        [IO.File]::WriteAllText((Join-Path $d 'mariadb_upgrade_info'), '11.8.10-MariaDB')
        Get-MariaDbVersionDatos -Datos $d | Should Be '11.8.10'
        Set-MariaDbVersionDatos -Version '12.3.4' -Datos $d
        Get-MariaDbVersionDatos -Datos $d | Should Be '12.3.4'
        Get-MariaDbLinea '12.3.4' | Should Be '12.3'
    }

    It "la clave: 24 letras y numeros sin los que se confunden, y cada vez otra" {
        $a = New-MariaDbClave; $b = New-MariaDbClave
        "$($a.Length)|$($a -cmatch '^[A-HJ-NP-Za-km-z2-9]+$')|$($a -ne $b)" | Should Be '24|True|True'
    }

    It "el my.ini: solo 127.0.0.1, el puerto, utf8mb4, los datos con / y el registro con nombre fijo" {
        $t = Get-MariaDbIni -Datos 'C:\Users\x\AppData\Local\CriisDevKit\mariadb-datos' -Puerto 3307
        foreach ($l in 'bind-address=127.0.0.1', 'port=3307', 'character-set-server=utf8mb4', 'datadir=C:/Users/x/AppData/Local/CriisDevKit/mariadb-datos', 'log-error=C:/Users/x/AppData/Local/CriisDevKit/mariadb-datos/mariadb.err') {
            ($t -split "`r`n") -contains $l | Should Be $true
        }
        $t | Should Not Match '\\'
        $d = Join-Path $RaizTmp 'maria-ini'; New-Item -ItemType Directory -Path $d -Force | Out-Null
        Get-MariaDbPuerto -Datos $d | Should Be 3306
        [IO.File]::WriteAllText((Join-Path $d 'my.ini'), $t)
        Get-MariaDbPuerto -Datos $d | Should Be 3307
        (Get-MariaDbClienteCnf -Clave 'abc' -Puerto 3307) | Should Be "[client]`r`nuser=root`r`npassword=abc`r`nhost=127.0.0.1`r`nport=3307`r`ndefault-character-set=utf8mb4`r`n"
    }

    It "el nombre de la base, de la carpeta del proyecto; y solo nombres que no rompen el SQL" {
        ConvertTo-MariaDbNombre 'Mi Tienda-2026' | Should Be 'mi_tienda_2026'
        ConvertTo-MariaDbNombre '2026app' | Should Be 'db_2026app'
        ConvertTo-MariaDbNombre '---' | Should BeNullOrEmpty
        (ConvertTo-MariaDbNombre ('a' * 40)).Length | Should Be 32
        foreach ($n in 'tienda', 'mi_tienda_2026', '_x') { "$n=$(Test-MariaDbNombre $n)" | Should Be "$n=True" }
        foreach ($n in "a';drop", 'Mayus', '1abc', ('a' * 33), '') { "$n=$(Test-MariaDbNombre $n)" | Should Be "$n=False" }
    }

    It "el SQL de la base: utf8mb4, el usuario desde 127.0.0.1 y localhost, permisos solo sobre ella; sin clave, el usuario no se toca" {
        $s = Get-MariaDbSqlCrearBase -Nombre 'tienda' -Clave 'K123'
        $s | Should Match ([regex]::Escape('CREATE DATABASE IF NOT EXISTS `tienda` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;'))
        foreach ($h in '127.0.0.1', 'localhost') {
            $s | Should Match ([regex]::Escape("CREATE USER IF NOT EXISTS 'tienda'@'$h' IDENTIFIED BY 'K123';"))
            $s | Should Match ([regex]::Escape("ALTER USER 'tienda'@'$h' IDENTIFIED BY 'K123';"))
            $s | Should Match ([regex]::Escape("GRANT ALL PRIVILEGES ON ``tienda``.* TO 'tienda'@'$h';"))
        }
        $s | Should Not Match 'ON \*\.\*'
        $sin = Get-MariaDbSqlCrearBase -Nombre 'tienda'
        "$($sin -match 'CREATE USER')|$($sin -match 'ALTER USER')|$($sin -match 'GRANT ALL')" | Should Be 'False|False|True'
        { Get-MariaDbSqlCrearBase -Nombre "x';drop" } | Should Throw
    }

    It "lo del .env: el de Laravel y el DATABASE_URL de Symfony" {
        $e = Get-MariaDbEnv -Nombre 'tienda' -Clave 'K123' -Puerto 3307 -Version '12.3.4'
        ($e.Laravel -join '|') | Should Be 'DB_CONNECTION=mysql|DB_HOST=127.0.0.1|DB_PORT=3307|DB_DATABASE=tienda|DB_USERNAME=tienda|DB_PASSWORD=K123'
        $e.Symfony | Should Be 'DATABASE_URL="mysql://tienda:K123@127.0.0.1:3307/tienda?serverVersion=12.3.4-MariaDB&charset=utf8mb4"'
    }

    It "los programas de MariaDB: el archivo de cliente el PRIMERO, y el SQL por la entrada (no en la linea de comandos)" {
        $d = Join-Path $RaizTmp 'maria-eco'; New-Item -ItemType Directory -Path $d -Force | Out-Null
        $exe = Join-Path $d 'eco.exe'
        Add-Type -OutputAssembly $exe -OutputType ConsoleApplication -TypeDefinition @'
public static class EcoMaria { public static int Main(string[] a) {
    System.Console.WriteLine("ARGS " + string.Join("|", a));
    System.Console.WriteLine("ENTRADA " + System.Console.In.ReadToEnd());
    return 3;
} }
'@
        $r = Invoke-MariaDbPrograma -Exe $exe -Cnf 'C:\d\cliente.cnf' -Argumentos @('--batch') -Entrada "SELECT 'clave';"
        $r.Codigo | Should Be 3
        $r.Salida | Should Match ([regex]::Escape("ARGS --defaults-extra-file=C:\d\cliente.cnf|--batch"))
        $r.Salida | Should Match ([regex]::Escape("ENTRADA SELECT 'clave';"))
    }

    It "pdo_mysql y mysqli en el php.ini de cada PHP del kit que no las tenga, una vez" {
        $PhpRoot = Join-Path $RaizTmp 'maria-php'
        $p = Join-Path $PhpRoot 'php-8.4'; New-Item -ItemType Directory -Path (Join-Path $p 'ext') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $p 'php.exe'), 'x')
        [IO.File]::WriteAllText((Join-Path $p 'php.ini'), "extension=openssl`r`n;extension=pdo_mysql`r`n")
        foreach ($d in 'pdo_mysql', 'mysqli', 'pdo_sqlite') { [IO.File]::WriteAllText((Join-Path $p "ext\php_$d.dll"), 'x') }
        @(Enable-PhpPdoMysql) -join ',' | Should Be 'php-8.4'
        $ini = [IO.File]::ReadAllText((Join-Path $p 'php.ini'))
        "$($ini -match '(?m)^extension=pdo_mysql')|$($ini -match '(?m)^extension=mysqli')|$($ini -match 'sqlite')" | Should Be 'True|True|False'
        @(Enable-PhpPdoMysql).Count | Should Be 0
    }

    It "los datos, fuera de la carpeta de trabajo (puede estar en OneDrive), y el Doctor no los vacia nunca" {
        $MariaDbDatos.StartsWith($env:LOCALAPPDATA) | Should Be $true
        $MariaDbDatos.StartsWith($WorkspaceRoot) | Should Be $false
        @($KitDatosLocales | Where-Object { $_.Nombre -eq 'mariadb-datos' -and -not $_.Regenerable }).Count | Should Be 1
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
Describe "PHP: la carpeta del proyecto, en un solo sitio" {

    $base = Join-Path $RaizTmp 'carpeta proy'
    New-Item -ItemType Directory -Path (Join-Path $base 'sub') -Force | Out-Null
    $archivo = Join-Path $base 'composer.json'
    [IO.File]::WriteAllText($archivo, '{}')

    It "la de -Path (con comillas o huecos), relativa o no, como ruta completa; sin -Path, la actual" {
        Resolve-PhpProyecto -Path " `"$base`" " | Should Be $base
        Push-Location -LiteralPath $base
        try {
            Resolve-PhpProyecto -Path '.\sub' | Should Be (Join-Path $base 'sub')
            Resolve-PhpProyecto | Should Be $base
        }
        finally { Pop-Location }
    }

    Context "lo que no es una carpeta" {
        Mock Write-Host { }
        It "una que no existe, o un archivo (revisar, la 83, lo aceptaba): lo dice y no devuelve nada" {
            Resolve-PhpProyecto -Path (Join-Path $base 'no-existe') | Should BeNullOrEmpty
            Resolve-PhpProyecto -Path $archivo | Should BeNullOrEmpty
            Assert-MockCalled Write-Host -Scope It -ParameterFilter { "$Object" -like 'No existe la carpeta:*' } -Times 2 -Exactly
        }
    }

    It "los 10 comandos de PHP de un proyecto la usan, y no les queda su copia" {
        foreach ($n in 'Analyze', 'Check', 'Console', 'Debug', 'Lint', 'Project', 'Script', 'Server', 'Style', 'Test') {
            $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre "Start-Php$n.ps1") -Raw
            "$n=$($t -match 'Resolve-PhpProyecto -Path \$(op\.)?Path; if \(-not \$carpeta\) \{ exit 1 \}')|$($t -match '\(Get-Location\)\.Path')" | Should Be "$n=True|False"
        }
    }

    It "revisar (83) con un archivo, y preparar (82) con una carpeta que no existe: lo dicen antes de buscar PHP" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-PhpCheck.ps1') -Path $archivo 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match 'No existe la carpeta:'
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-PhpProject.ps1') -Path (Join-Path $base 'no-existe') 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match 'No existe la carpeta:'
        # Sin llegar a elegir PHP: ni "No hay PHP instalado" ni "No esta Composer".
        $o | Should Not Match 'PHP instalado|no esta instalado|composer\.phar|Setup-PhpEnv'
    }
}
Describe "PHP: la libreria, por partes" {

    # Como lib\Android.ps1: lib\Php.ps1 solo carga las partes de lib\php\.
    It "carga todas las partes de lib\php, y solo esas" {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $KitRoot 'lib\Php.ps1'), [ref]$null, [ref]$null)
        $bucle = @($ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.ForEachStatementAst] })[0]
        $lista = @($bucle.Condition.FindAll({ $args[0] -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true) | ForEach-Object Value | Where-Object { $_ -like '*.ps1' })
        $hay = @(Get-ChildItem -LiteralPath (Join-Path $KitRoot 'lib\php') -Filter *.ps1 | ForEach-Object { $_.Name })
        $lista.Count | Should BeGreaterThan 5
        $lista[0] | Should Be 'Base.ps1'
        (@($lista | Sort-Object) -join ' ') | Should Be (@($hay | Sort-Object) -join ' ')
    }

    It "y no deja sus variables de paso en quien lo carga" {
        Test-Path variable:partePhp | Should Be $false
        Test-Path variable:rutaPhp | Should Be $false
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

Describe "PHP: el menu ofrece el proyecto de la ultima vez" {

    # Del menu, las funciones de verdad (las de lib\menu\; el script no se puede
    # cargar: es el bucle, y se queda preguntando).
    . (Join-Path $KitRoot 'lib\Menu.ps1')

    $dir  = Join-Path $RaizTmp 'menu'
    $arch = Join-Path $dir 'php-proyecto.txt'
    $proy = Join-Path $dir 'mi proyecto'
    New-Item -ItemType Directory -Path $proy -Force | Out-Null
    # Lo que se apuntaria con las funciones de AQUI y no con las que carga la
    # opcion: nunca en el %LOCALAPPDATA% de quien pasa las pruebas.
    $PhpUltimoProyecto = Join-Path $dir 'fuera.txt'

    It "la recuerda como ruta completa; una que no existe no quita la de antes; si la carpeta se va, no se ofrece" {
        Get-PhpLastProject -Archivo $arch | Should BeNullOrEmpty
        Push-Location -LiteralPath $dir
        try { Set-PhpLastProject -Ruta ' ".\mi proyecto" ' -Archivo $arch } finally { Pop-Location }
        Get-PhpLastProject -Archivo $arch | Should Be $proy
        Set-PhpLastProject -Ruta (Join-Path $dir 'no-existe') -Archivo $arch
        Get-PhpLastProject -Archivo $arch | Should Be $proy
        $seVa = Join-Path $dir 'se-va'
        New-Item -ItemType Directory -Path $seVa -Force | Out-Null
        Set-PhpLastProject -Ruta $seVa -Archivo $arch
        Remove-Item -LiteralPath $seVa -Recurse -Force
        Get-PhpLastProject -Archivo $arch | Should BeNullOrEmpty
    }

    It "las 16 opciones de PHP con proyecto preguntan la carpeta con Read-CarpetaPhp, y ninguna a su manera" {
        # La 80 (que version de PHP) y la 95 (que extension) preguntan, pero instalan en
        # PHP: no trabajan sobre un proyecto.
        $preguntan = @(Get-Opciones | Where-Object { $_.Grupo -eq 'PHP' -and $_.Argumentos -is [scriptblock] -and $_.Num -notin @(80, 95) })
        $preguntan.Count | Should Be 16
        foreach ($o in $preguntan) {
            $b = "$($o.Argumentos)"
            "$($o.Num)=$($b -match 'Read-CarpetaPhp')|$($b -match 'Read-(Texto|Ruta) -Prompt [''\x22]Carpeta del proyecto')" | Should Be "$($o.Num)=True|False"
        }
    }

    Context "la pregunta y la opcion entera" {
        # Lo que se contesta, en orden, y lo que se pregunto.
        $script:Respuestas = @(); $script:Preguntas = @()
        Mock Read-Host { $script:Preguntas += "$Prompt"; $r = @($script:Respuestas)[0]; $script:Respuestas = @($script:Respuestas | Select-Object -Skip 1); "$r" }
        Mock Write-Host { }

        # Un .bat de mentira en lugar del comando: dice que le llega y que habia
        # apuntado ANTES de ejecutarlo (el servidor se para con Ctrl+C), y crea
        # la carpeta de un proyecto nuevo, como create-project.
        $bat = Join-Path $dir 'eco.bat'
        [IO.File]::WriteAllText($bat, (@(
            '@echo off'
            'echo ARGS %*'
            'set "A=%LOCALAPPDATA%\CriisDevKit\php-proyecto.txt"'
            'if exist "%A%" for /f "usebackq delims=" %%l in ("%A%") do echo ANTES %%l'
            'if "%~1"=="-Nuevo" mkdir "%~4"'
        ) -join "`r`n"))
        Mock Resolve-KitCommand { $bat }
        $lad = Join-Path $dir 'lad'
        $apuntada = Join-Path $lad 'CriisDevKit\php-proyecto.txt'
        function Opcion { param([int]$Num, [string[]]$Contesta)
            $script:Respuestas = $Contesta; $script:Preguntas = @()
            $op = @(Get-Opciones | Where-Object { $_.Num -eq $Num })[0]
            $antes = $env:LOCALAPPDATA
            # lib\Php.ps1 se carga dentro de la opcion: con esto apunta aqui y no
            # en el %LOCALAPPDATA% de quien pasa las pruebas.
            try { $env:LOCALAPPDATA = $lad; @(Invoke-Opcion -Op $op -Estado @{}) -join "`n" } finally { $env:LOCALAPPDATA = $antes }
        }

        # Antes, vacio era "la carpeta actual", y desde el menu esa es la del kit.
        It "sin ultima vez: hay que darla (Intro no ejecuta nada) y no se apunta nada" {
            $o = Opcion 88 @('')
            $script:Preguntas[0] | Should Be '   Carpeta del proyecto'
            $o | Should Not Match 'ARGS'
            Test-Path -LiteralPath $apuntada | Should Be $false
        }

        It "lo escrito llega sin comillas ni huecos (al copiar una ruta del Explorador vienen con comillas)" {
            $script:Respuestas = @(' "C:\proyectos\mi api" ')
            (@(Read-CarpetaPhp) -join '|') | Should Be '-Path|C:\proyectos\mi api'
        }

        It "la carpeta de una opcion que no es de PHP (45, dejar listo un proyecto) no se apunta" {
            $o = Opcion 45 @($proy)
            $o | Should Match ([regex]::Escape("ARGS -Path `"$proy`""))
            "$(Test-Path -LiteralPath $apuntada)|$(Test-Path -LiteralPath $PhpUltimoProyecto)" | Should Be 'False|False'
        }

        It "la que se da se apunta ANTES de ejecutar, y la proxima vez basta con Intro" {
            $o = Opcion 88 @("`"$proy`"")
            $o | Should Match ([regex]::Escape("ANTES $proy"))
            $o = Opcion 90 @('', '')
            $script:Preguntas[0] | Should Be "   Carpeta del proyecto [$proy]"
            $o | Should Match ([regex]::Escape("ARGS -Path `"$proy`""))
        }

        It "una que no existe llega al comando (que lo dice) pero no quita la de antes" {
            $o = Opcion 84 @((Join-Path $dir 'no-existe'), '')
            $o | Should Match 'ARGS -Path .*no-existe'
            Get-PhpLastProject -Archivo $apuntada | Should Be $proy
        }

        It "un proyecto nuevo (82) se apunta al terminar, cuando ya existe" {
            $nuevo = Join-Path $dir 'blog nuevo'
            $o = Opcion 82 @('laravel', $nuevo)
            $o | Should Match ([regex]::Escape("ARGS -Nuevo laravel -Path `"$nuevo`""))
            $o | Should Match ([regex]::Escape("ANTES $proy"))
            Get-PhpLastProject -Archivo $apuntada | Should Be $nuevo
        }
    }
}

Describe "Llevar PHP y MariaDB a otra maquina (43 y 44)" {

    $llevar = Join-Path $RaizTmp 'llevar'
    $aqui = Join-Path $llevar 'origen'
    $alli = Join-Path $llevar 'destino'
    # El PHP de la maquina de origen, como lo deja Setup-PhpEnv: su php.ini con
    # rutas enteras, Xdebug, Composer, la CA de la empresa en el cacert.pem y su
    # shell (que puede llevar la clave del proxy).
    $php = Join-Path $aqui 'Php\php-8.4'
    function Nuevo { param([string]$Ruta, [string]$Texto = 'x') New-Item -ItemType Directory -Path (Split-Path -Parent $Ruta) -Force | Out-Null; [IO.File]::WriteAllText($Ruta, $Texto) }
    Nuevo (Join-Path $php 'php.exe')
    Nuevo (Join-Path $php 'ext\php_xdebug-3.5.3-8.4-nts-vs17-x86_64.dll')
    Nuevo (Join-Path $php 'composer.phar')
    Nuevo (Join-Path $php '.criisdevkit-origen') 'windows.php.net php-8.4.28-nts-Win32-vs17-x64.zip'
    Nuevo (Join-Path $php 'php84-shell.bat') 'set "HTTPS_PROXY=http://usuario:clave@proxy:8080"'
    Nuevo (Join-Path $php 'extras\ssl\cacert.pem') "-----BEGIN CERTIFICATE-----`r`nPUBLICA`r`n-----END CERTIFICATE-----`r`n`r`n# CriisDevKit: CA de la empresa`r`n-----BEGIN CERTIFICATE-----`r`nEMPRESA`r`n-----END CERTIFICATE-----`r`n"
    Nuevo (Join-Path $php 'php.ini') "extension_dir=`"$php\ext`"`r`nopenssl.cafile=`"$php\extras\ssl\cacert.pem`"`r`ncurl.cainfo=`"$php\extras\ssl\cacert.pem`"`r`nzend_extension=`"$php\ext\php_xdebug-3.5.3-8.4-nts-vs17-x86_64.dll`"`r`n"
    Nuevo (Join-Path $aqui 'Php\php-8.4x\php.exe')
    Nuevo (Join-Path $aqui 'Php\composer-home\auth.json') '{"github-oauth":{"github.com":"secreto"}}'
    $maria = Join-Path $aqui 'MariaDB\mariadb-11.8'
    Nuevo (Join-Path $maria 'bin\mariadbd.exe')
    Nuevo (Join-Path $maria 'bin\mariadb-install-db.exe')
    Nuevo (Join-Path $maria '.criisdevkit-origen') 'downloads.mariadb.org mariadb-11.8.10-winx64.zip'
    Nuevo (Join-Path $maria 'data\ibdata1') 'datos'

    # Un $ en la ruta de aqui vale en Windows, y en un reemplazo $& es "lo encontrado".
    It "ConvertTo-PhpIniRutas cambia la carpeta de origen entera por la de aqui, sin mirar mayusculas" {
        $t = "extension_dir=`"C:\A\Php\php-8.4\ext`"`r`nzend_extension=c:\a\php\PHP-8.4\ext\x.dll`r`nopenssl.cafile=`"C:\A\Php\php-8.4`"`r`ninclude_path=`"C:\A\Php\php-8.4x\lib`"`r`n"
        ConvertTo-PhpIniRutas -Texto $t -Origen 'C:\A\Php\php-8.4\' -Destino 'D:\kit$&\Php\php-8.4' |
            Should Be "extension_dir=`"D:\kit`$&\Php\php-8.4\ext`"`r`nzend_extension=D:\kit`$&\Php\php-8.4\ext\x.dll`r`nopenssl.cafile=`"D:\kit`$&\Php\php-8.4`"`r`ninclude_path=`"C:\A\Php\php-8.4x\lib`"`r`n"
    }

    It "Remove-PhpCorpCaTexto quita la CA de la empresa que anadio el kit, y deja lo demas" {
        Remove-PhpCorpCaTexto -Texto ([IO.File]::ReadAllText((Join-Path $php 'extras\ssl\cacert.pem'))) |
            Should Be "-----BEGIN CERTIFICATE-----`r`nPUBLICA`r`n-----END CERTIFICATE-----`r`n"
        Remove-PhpCorpCaTexto -Texto "solo publicas`r`n" | Should Be "solo publicas`r`n"
    }

    It "Get-PiezasParaLlevar: los PHP y las MariaDB instalados, con su version; -Runtime elige" {
        $p = @(Get-PiezasParaLlevar -PhpRaiz (Join-Path $aqui 'Php') -MariaDbRaiz (Join-Path $aqui 'MariaDB'))
        (@($p | ForEach-Object { "$($_.Tipo):$($_.Carpeta):$($_.Version)" }) -join ' ') | Should Be 'php:php-8.4:8.4.28 mariadb:mariadb-11.8:11.8.10'
        (@(Get-PiezasParaLlevar -Runtime MariaDB -PhpRaiz (Join-Path $aqui 'Php') -MariaDbRaiz (Join-Path $aqui 'MariaDB')) | ForEach-Object { $_.Tipo }) -join ' ' | Should Be 'mariadb'
    }

    $bundle = Join-Path $llevar 'bundle'
    $piezas = @(Get-PiezasParaLlevar -PhpRaiz (Join-Path $aqui 'Php') -MariaDbRaiz (Join-Path $aqui 'MariaDB'))
    $ePhp = Export-PiezaParaLlevar -Pieza $piezas[0] -Bundle $bundle -SinCa
    $eMaria = Export-PiezaParaLlevar -Pieza $piezas[1] -Bundle $bundle
    # Como llega al otro lado: el manifiesto pasa por JSON (sin @(): en 5.1,
    # ConvertFrom-Json da el array entero como un solo objeto).
    $manifiesto = ConvertFrom-Json (ConvertTo-Json -InputObject @($ePhp, $eMaria) -Depth 6)
    function Lista { param([string[]]$Rutas) (@($Rutas) | Sort-Object) -join ',' }

    It "Export-PiezaParaLlevar: sin el shell de PHP ni la carpeta data de MariaDB, y con -SinCa sin la CA de la empresa" {
        Lista @($ePhp.archivos | ForEach-Object { $_.ruta }) |
            Should Be (Lista @('.criisdevkit-origen', 'composer.phar', 'ext\php_xdebug-3.5.3-8.4-nts-vs17-x86_64.dll', 'extras\ssl\cacert.pem', 'php.exe', 'php.ini'))
        Lista @($eMaria.archivos | ForEach-Object { $_.ruta }) | Should Be (Lista @('.criisdevkit-origen', 'bin\mariadb-install-db.exe', 'bin\mariadbd.exe'))
        [IO.File]::ReadAllText((Join-Path $bundle 'componentes\php\php-8.4\extras\ssl\cacert.pem')) | Should Not MatchExactly 'EMPRESA'
        "$($ePhp.tipo)|$($ePhp.carpeta)|$($ePhp.version)|$($ePhp.origen)" | Should Be "php|php-8.4|8.4.28|$php"
        # El de aqui no se toca.
        [IO.File]::ReadAllText((Join-Path $php 'extras\ssl\cacert.pem')) | Should MatchExactly 'EMPRESA'
    }

    It "Test-PiezaLlevada: solo los tipos y las carpetas de siempre" {
        Test-PiezaLlevada -Pieza $manifiesto[0] | Should BeNullOrEmpty
        Test-PiezaLlevada -Pieza ([PSCustomObject]@{ tipo = 'php'; carpeta = '..\..\Windows' }) | Should Match 'no vale'
        Test-PiezaLlevada -Pieza ([PSCustomObject]@{ tipo = 'php'; carpeta = 'mariadb-11.8' }) | Should Match 'no vale'
        Test-PiezaLlevada -Pieza ([PSCustomObject]@{ tipo = 'php'; carpeta = 'PHP-8.4' }) | Should Match 'no vale'
        Test-PiezaLlevada -Pieza ([PSCustomObject]@{ tipo = 'node'; carpeta = 'node-22' }) | Should Match 'no conoce'
        Test-PiezaLlevada -Pieza $null | Should Match 'no conoce'
    }

    Context "en la otra maquina" {
        Mock Write-PhpShell { $script:ShellDe = $PhpPath; Join-Path $PhpPath 'php84-shell.bat' }
        $CorpCaPem = Join-Path $llevar 'no-hay-ca.pem'

        It "Import-PiezaLlevada pone PHP con las rutas de aqui en el php.ini, su shell rehecho y su carpeta para el PATH" {
            $r = Import-PiezaLlevada -Pieza $manifiesto[0] -Bundle $bundle -Raiz (Join-Path $alli 'Php')
            $dest = Join-Path $alli 'Php\php-8.4'
            "$($r.Ok)|$($r.Ruta)|$($r.Path)|$($script:ShellDe)" | Should Be "True|$dest|$dest|$dest"
            $ini = [IO.File]::ReadAllText((Join-Path $dest 'php.ini'))
            $ini | Should Not Match ([regex]::Escape($aqui))
            $ini | Should Match ([regex]::Escape("zend_extension=`"$dest\ext\php_xdebug"))
            Test-Path -LiteralPath (Join-Path $dest 'php84-shell.bat') | Should Be $false
        }

        It "una que ya esta se conserva, y se le rehace el shell" {
            [IO.File]::WriteAllText((Join-Path $alli 'Php\php-8.4\php.ini'), 'lo mio')
            $script:ShellDe = $null
            (Import-PiezaLlevada -Pieza $manifiesto[0] -Bundle $bundle -Raiz (Join-Path $alli 'Php')).Ok | Should Be $true
            [IO.File]::ReadAllText((Join-Path $alli 'Php\php-8.4\php.ini')) | Should Be 'lo mio'
            # Ni copiada dentro (Copy-Item sobre una carpeta que existe la mete dentro).
            Test-Path -LiteralPath (Join-Path $alli 'Php\php-8.4\php-8.4') | Should Be $false
            $script:ShellDe | Should Be (Join-Path $alli 'Php\php-8.4')
        }

        It "si aqui hay CA de la empresa, se la pone en su cacert.pem (el bundle la trajo sin ella)" {
            $CorpCaPem = Join-Path $llevar 'empresa-aqui.pem'
            [IO.File]::WriteAllText($CorpCaPem, "-----BEGIN CERTIFICATE-----`r`nDEAQUI`r`n-----END CERTIFICATE-----`r`n")
            (Import-PiezaLlevada -Pieza $manifiesto[0] -Bundle $bundle -Raiz (Join-Path $llevar 'con-ca')).Ok | Should Be $true
            $ca = [IO.File]::ReadAllText((Join-Path $llevar 'con-ca\php-8.4\extras\ssl\cacert.pem'))
            $ca | Should Match 'DEAQUI'
            $ca | Should Not MatchExactly 'EMPRESA'
        }

        It "MariaDB va a su carpeta y no al PATH" {
            $r = Import-PiezaLlevada -Pieza $manifiesto[1] -Bundle $bundle -Raiz (Join-Path $alli 'MariaDB')
            "$($r.Ok)|$($r.Path)" | Should Be 'True|'
            Test-Path -LiteralPath (Join-Path $alli 'MariaDB\mariadb-11.8\bin\mariadbd.exe') | Should Be $true
        }

        It "si un archivo no cuadra, falta o sobra, no pone nada" {
            $bin = Join-Path $bundle 'componentes\mariadb\mariadb-11.8\bin'
            $otra = Join-Path $llevar 'otra'
            [IO.File]::WriteAllText((Join-Path $bin 'colado.dll'), 'x')
            (Import-PiezaLlevada -Pieza $manifiesto[1] -Bundle $bundle -Raiz $otra).Ok | Should Be $false
            Remove-Item -LiteralPath (Join-Path $bin 'colado.dll')
            [IO.File]::WriteAllText((Join-Path $bin 'mariadbd.exe'), 'cambiado')
            (Import-PiezaLlevada -Pieza $manifiesto[1] -Bundle $bundle -Raiz $otra).Ok | Should Be $false
            Test-Path -LiteralPath $otra | Should Be $false
        }

        It "una pieza con una carpeta que no vale no se pone" {
            (Import-PiezaLlevada -Pieza ([PSCustomObject]@{ tipo = 'php'; carpeta = '..\fuera'; archivos = @() }) -Bundle $bundle -Raiz (Join-Path $alli 'Php')).Ok | Should Be $false
        }
    }

    It "Initialize-MariaDbTraida: con datos aqui, se quedan; sin ellos, se preparan con la mas nueva" {
        $datos = Join-Path $llevar 'datos'
        New-Item -ItemType Directory -Path (Join-Path $datos 'mysql') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $datos 'my.ini'), "[mysqld]`r`nport=3307`r`n")
        $p = @([PSCustomObject]@{ carpeta = 'mariadb-11.8'; version = '11.8.10' }, [PSCustomObject]@{ carpeta = 'mariadb-12.3'; version = '12.3.4' })
        $r = Initialize-MariaDbTraida -Piezas $p -Raiz 'C:\M' -Datos $datos
        "$($r.Estado)|$($r.Puerto)" | Should Be 'ya-habia|3307'
    }

    Context "preparar los datos" {
        $script:Llamadas = @()
        # Como el de verdad: si sale bien, deja la carpeta de los datos.
        Mock Invoke-NativeCommand {
            $script:Llamadas += ,(@($FilePath) + @($Arguments))
            $d = "$(@($Arguments) | Where-Object { $_ -like '--datadir=*' })" -replace '^--datadir=', ''
            if ($script:Codigo -eq 0) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
            [PSCustomObject]@{ ExitCode = $script:Codigo; Output = "uno`r`ndos`r`nfallo de verdad" }
        }
        $libre = { param($p) $p -eq 3306 }

        It "Initialize-MariaDbTraida usa la mas nueva de las traidas" {
            $script:Codigo = 0; $script:Llamadas = @()
            $datos = Join-Path $llevar 'datos-nuevos'
            $p = @([PSCustomObject]@{ carpeta = 'mariadb-11.8'; version = '11.8.10' }, [PSCustomObject]@{ carpeta = 'mariadb-12.3'; version = '12.3.4' })
            $r = Initialize-MariaDbTraida -Piezas $p -Raiz 'C:\M' -Datos $datos -Ocupado $libre
            "$($r.Estado)|$($r.Puerto)" | Should Be 'preparados|3307'
            $script:Llamadas[0][0] | Should Be 'C:\M\mariadb-12.3\bin\mariadb-install-db.exe'
            [IO.File]::ReadAllText((Join-Path $datos 'criisdevkit-version.txt')) | Should Be '12.3.4'
        }

        It "Initialize-MariaDbDatos deja el my.ini del kit, el cliente con la clave y la version" {
            $script:Codigo = 0; $script:Llamadas = @()
            $datos = Join-Path $llevar 'datos-setup'
            $r = Initialize-MariaDbDatos -Bin 'C:\M\bin' -Version '11.8.10' -Datos $datos -Ocupado { param($p) $false }
            "$($r.Ok)|$($r.Puerto)" | Should Be 'True|3306'
            $clave = [regex]::Match(($script:Llamadas[0] -join ' '), '--password=(\S+)').Groups[1].Value
            $clave.Length | Should Be 24
            [IO.File]::ReadAllText((Join-Path $datos 'cliente.cnf')) | Should Match "(?m)^password=$clave\r?$"
            [IO.File]::ReadAllText((Join-Path $datos 'my.ini')) | Should Match '(?m)^bind-address=127\.0\.0\.1'
            ($script:Llamadas[0] -join ' ') | Should Match ([regex]::Escape("--datadir=$datos"))
        }

        It "si mariadb-install-db falla, dice por que (sus ultimas lineas) y no deja nada" {
            $script:Codigo = 3
            $datos = Join-Path $llevar 'datos-fallo'
            $r = Initialize-MariaDbDatos -Bin 'C:\M\bin' -Version '11.8.10' -Datos $datos -Ocupado { param($p) $false }
            "$($r.Ok)" | Should Be 'False'
            $r.Detalle | Should Match '\(codigo 3\)'
            $r.Detalle | Should Match 'fallo de verdad'
            Test-Path -LiteralPath (Join-Path $datos 'cliente.cnf') | Should Be $false
        }

        It "sin un puerto libre, ni lo intenta" {
            $script:Llamadas = @()
            $r = Initialize-MariaDbDatos -Bin 'C:\M\bin' -Version '11.8.10' -Datos (Join-Path $llevar 'x') -Ocupado { param($p) $true }
            "$($r.Ok)|$($script:Llamadas.Count)" | Should Be 'False|0'
            $r.Detalle | Should Match 'puerto libre'
        }
    }

    # Export-Env e Import-Env de principio a fin necesitan red (los runtimes) y
    # escriben el PATH de verdad: se mira que usen las piezas.
    It "Export-Env mete PHP y MariaDB (formato 4) e Import-Env los pone tras la CA y prepara los datos de MariaDB" {
        $ex = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Export-Env.ps1') -Raw
        $ex | Should Match '\$piezas = @\(Get-PiezasParaLlevar -Runtime \$Runtime\)'
        $ex | Should Match 'Export-PiezaParaLlevar -Pieza \$c -Bundle \$staging -SinCa:\$SkipCert'
        $ex | Should Match '\[Math\]::Max\(\$manifest\.manifestVersion, 4\)'
        $im = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Import-Env.ps1') -Raw
        $im | Should Match '\$SupportedManifest = 4'
        $im.IndexOf('Import-PiezaLlevada') | Should BeGreaterThan $im.IndexOf('Write-CorpCaPem')
        $im | Should Match 'if \(\$r\.Path\) \{ \$pathsToAdd \+= \$r\.Path \}'
        $im | Should Match 'Initialize-MariaDbTraida -Piezas \$traidas -Raiz \$MariaDbRoot'
        # Del manifiesto, solo las que valen y las pedidas con -Runtime.
        $im | Should Match '\$no = Test-PiezaLlevada -Pieza \$c'
        $im | Should Match 'Test-RuntimeSelected -Name \$PiezasParaLlevar\[\$c\.tipo\]\.Runtime -Selected \$Runtime'
        foreach ($s in $ex, $im) { [regex]::Match($s, 'ValidateSet\(([^)]*)\)').Groups[1].Value | Should Match "'Php', 'MariaDB'" }
    }

    It "Setup-MariaDB prepara los datos con la misma funcion que Import-Env" {
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Setup-MariaDB.ps1') -Raw) | Should Match 'Initialize-MariaDbDatos -Bin \$bin -Version \$zip\.Version'
    }
}

Describe "PHP: extensiones que no vienen con PHP (Phalcon...) y las que vienen apagadas (95)" {

    . (Join-Path $PSScriptRoot 'Helpers.ps1')
    $w = Join-Path $RaizTmp ('ext-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))

    # Un PHP del kit de mentira: su php.ini, su ext\ con una que viene con PHP
    # (pdo_pgsql, apagada) y el marcador de origen de una build NTS x64 de la 8.3.
    function PhpDeMentira { param([string]$Nombre, [string]$Origen = 'windows.php.net php-8.3.37-nts-Win32-vs16-x64.zip')
        $p = Join-Path $w $Nombre
        New-Item -ItemType Directory -Path (Join-Path $p 'ext') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $p 'php.exe'), 'x')
        [IO.File]::WriteAllText((Join-Path $p 'php.ini'), "[PHP]`r`n;extension=pdo_pgsql`r`n;extension=gd`r`n")
        [IO.File]::WriteAllText((Join-Path $p 'ext\php_pdo_pgsql.dll'), 'de PHP')
        [IO.File]::WriteAllText((Join-Path $p '.criisdevkit-origen'), $Origen)
        return $p
    }
    # Una DLL de 64 bits con el recurso de version de las de downloads.php.net
    # (producto PHP, la version de PHP para la que esta hecha).
    # Se compila SIN cargarla: Add-Type la cargaba en este proceso y quedaba
    # bloqueada hasta el final, asi que la temporal de las pruebas no se podia
    # borrar (una carpeta en %TEMP% por ejecucion).
    function DllDePhp { param([string]$Ruta, [string]$ParaPhp)
        $cp = New-Object System.CodeDom.Compiler.CompilerParameters
        $cp.OutputAssembly = $Ruta; $cp.GenerateExecutable = $false; $cp.GenerateInMemory = $false; $cp.CompilerOptions = '/platform:x64'
        $r = (New-Object Microsoft.CSharp.CSharpCodeProvider).CompileAssemblyFromSource($cp, "[assembly: System.Reflection.AssemblyProduct(`"PHP`")]`r`n[assembly: System.Reflection.AssemblyFileVersion(`"$ParaPhp.0`")]`r`npublic static class ExtDePrueba { public static int Uno() { return 1; } }")
        if ($r.Errors.HasErrors) { throw "No compila la DLL de prueba: $(@($r.Errors) -join '; ')" }
    }

    It "el nombre: minusculas, numeros y _ (lo que admiten PECL y el php.ini)" {
        (@('phalcon', 'pdo_pgsql', 'apcu') | ForEach-Object { Test-PhpExtensionNombre -Nombre $_ }) -join ',' | Should Be 'True,True,True'
        (@('Phalcon', 'php-cs', '', '1abc', 'a b', 'pdo;rm') | ForEach-Object { Test-PhpExtensionNombre -Nombre $_ }) -join ',' | Should Be 'False,False,False,False,False,False'
    }

    It "de PECL, solo las versiones estables, de la mas nueva a la mas vieja" {
        # Una beta tambien puede tener un numero normal (5.30.0): cuenta lo que dice <s>.
        $xml = '<a><p>phalcon</p><r><v>5.9.3</v><s>stable</s></r><r><v>6.0.0alpha1</v><s>alpha</s></r><r><v>5.30.0</v><s>beta</s></r><r><v>5.24.1</v><s>stable</s></r><r><v>5.25.0RC1</v><s>beta</s></r><r><v>5.20.3</v><s>stable</s></r></a>'
        (Get-PeclVersionesEstables -Xml $xml) -join ',' | Should Be '5.24.1,5.20.3,5.9.3'
        @(Get-PeclVersionesEstables -Xml '').Count | Should Be 0
    }

    It "de su carpeta en downloads.php.net, solo las builds NTS de 64 bits" {
        $html = 'href="php_phalcon-5.24.1-8.3-nts-vs16-x64.zip" href="php_phalcon-5.24.1-8.3-ts-vs16-x64.zip" href="php_phalcon-5.24.1-8.3-nts-vs16-x86.zip" href="php_phalcon-5.24.1-8.4-nts-vs17-x64.zip" php_phalcon-5.24.1-8.4-nts-vs17-x64.zip'
        (@(Get-PeclBuildsWindows -Html $html -Paquete 'phalcon' -Version '5.24.1') | ForEach-Object { "$($_.Linea)/$($_.Compilador)" }) -join ',' | Should Be '8.3/vs16,8.4/vs17'
    }

    Context "elegir la build (Find-PeclBuild)" {
        $script:Xml = '<a><r><v>5.24.1</v><s>stable</s></r><r><v>5.20.3</v><s>stable</s></r><r><v>5.9.3</v><s>stable</s></r></a>'
        $script:Listados = @{
            '5.24.1' = 'php_phalcon-5.24.1-8.1-nts-vs16-x64.zip php_phalcon-5.24.1-8.3-nts-vs16-x64.zip php_phalcon-5.24.1-8.4-nts-vs17-x64.zip php_phalcon-5.24.1-8.6-nts-vs18-x64.zip'
            '5.9.3'  = 'php_phalcon-5.9.3-8.0-nts-vs16-x64.zip php_phalcon-5.9.3-8.3-nts-vs16-x64.zip'
        }
        $script:Pedidas = @()
        Mock Get-WebText {
            $script:Pedidas += $Uri
            if ($Uri -like '*allreleases.xml') { return $script:Xml }
            $v = [regex]::Match($Uri, '/phalcon/([^/]+)/$').Groups[1].Value
            return $script:Listados[$v]
        }

        It "la estable mas nueva que tenga build para esa linea y ese compilador, con su URL" {
            $b = Find-PeclBuild -Paquete 'phalcon' -Linea '8.3' -Compilador 'vs16'
            "$($b.Version)|$($b.Url)" | Should Be "5.24.1|$($PeclWindowsBase)phalcon/5.24.1/php_phalcon-5.24.1-8.3-nts-vs16-x64.zip"
        }
        # Una version sin builds para Windows (la 5.20.3 aqui) se salta; una linea
        # vieja solo la tienen versiones viejas.
        It "una linea vieja (8.0): la version de antes que la tenga, saltando las que no tienen builds" {
            $b = Find-PeclBuild -Paquete 'phalcon' -Linea '8.0' -Compilador 'vs16'
            "$($b.Version)|$($b.VersionMasNueva)|$($b.Error)" | Should Be '5.9.3|5.24.1|'
        }
        It "con otro compilador, o sin build para esa linea: dice para cuales si la hay" {
            $b = Find-PeclBuild -Paquete 'phalcon' -Linea '8.4' -Compilador 'vs16'
            "$($b.Error)|$($b.VersionMasNueva)|$($b.Lineas -join ' ')" | Should Be 'sin-build|5.24.1|8.1 8.3 8.4 8.6'
            (Find-PeclBuild -Paquete 'phalcon' -Linea '7.4' -Compilador 'vc15').Error | Should Be 'sin-build'
        }
        It "con -Version, solo esa, sin mirar el indice" {
            $script:Pedidas = @()
            (Find-PeclBuild -Paquete 'phalcon' -Linea '8.3' -Compilador 'vs16' -Version '5.9.3').Archivo | Should Be 'php_phalcon-5.9.3-8.3-nts-vs16-x64.zip'
            @($script:Pedidas | Where-Object { $_ -like '*allreleases.xml' }).Count | Should Be 0
            (Find-PeclBuild -Paquete 'phalcon' -Linea '8.3' -Compilador 'vs16' -Version '9.9.9').Error | Should Be 'sin-windows'
        }
        It "-Maxima: ninguna mas nueva que esa; con -Version, la pedida aunque lo sea" {
            (Find-PeclBuild -Paquete 'phalcon' -Linea '8.3' -Compilador 'vs16' -Maxima ([version]'5.20')).Version | Should Be '5.9.3'
            (Find-PeclBuild -Paquete 'phalcon' -Linea '8.3' -Compilador 'vs16' -Maxima ([version]'5.20') -Version '5.24.1').Version | Should Be '5.24.1'
        }
        It "-Minima: ninguna mas vieja que esa (un codigo de Phalcon 5 no se queda con una 4)" {
            (Find-PeclBuild -Paquete 'phalcon' -Linea '8.0' -Compilador 'vs16' -Minima ([version]'5.10')).Error | Should Be 'sin-build'
            (Find-PeclBuild -Paquete 'phalcon' -Linea '8.3' -Compilador 'vs16' -Minima ([version]'5.10')).Version | Should Be '5.24.1'
            (Find-PeclBuild -Paquete 'phalcon' -Linea '8.3' -Compilador 'vs16' -Minima ([version]'9.0')).Error | Should Be 'sin-versiones'
        }
        # Como Phalcon de verdad: muchas 5.x (desde PHP 8.0), y PHP 7.4 solo en la 4.x.
        # Una a una eran 57 carpetas a casi un segundo cada una.
        It "una linea mas vieja que las de las mas nuevas (7.4): hacia atras partiendo en dos, sin mirarlas todas" {
            $antesXml = $script:Xml; $antesListados = $script:Listados
            try {
                $cinco = @(for ($i = 19; $i -ge 0; $i--) { "5.$i.0" })
                $viejas = @('4.1.2', '4.1.0', '4.0.6', '3.4.5')
                $script:Xml = '<a>' + (($cinco + $viejas | ForEach-Object { "<r><v>$_</v><s>stable</s></r>" }) -join '') + '</a>'
                $script:Listados = @{}
                foreach ($v in $cinco) { $script:Listados[$v] = "php_phalcon-$v-8.0-nts-vs16-x64.zip php_phalcon-$v-8.3-nts-vs16-x64.zip" }
                $script:Listados['5.3.0'] = ''   # sin builds para Windows: se salta
                $script:Listados['4.1.2'] = 'php_phalcon-4.1.2-7.3-nts-vc15-x64.zip php_phalcon-4.1.2-7.4-nts-vc15-x64.zip'
                $script:Listados['4.1.0'] = 'php_phalcon-4.1.0-7.3-nts-vc15-x64.zip php_phalcon-4.1.0-7.4-nts-vc15-x64.zip'
                $script:Listados['4.0.6'] = 'php_phalcon-4.0.6-7.2-nts-vc15-x64.zip php_phalcon-4.0.6-7.4-nts-vc15-x64.zip'
                $script:Listados['3.4.5'] = 'php_phalcon-3.4.5-7.0-nts-vc14-x64.zip'
                $script:Pedidas = @()
                $b = Find-PeclBuild -Paquete 'phalcon' -Linea '7.4' -Compilador 'vc15'
                "$($b.Version)|$($b.Vieja)|$($b.Error)|$($b.Archivo)" | Should Be '4.1.2|True||php_phalcon-4.1.2-7.4-nts-vc15-x64.zip'
                $carpetas = @($script:Pedidas | Where-Object { $_ -notlike '*allreleases.xml' })
                # Las 15 de siempre y unas pocas mas: no las 24.
                $carpetas.Count | Should BeLessThan 21
                # Una que esta en las 15 de siempre no es "vieja".
                (Find-PeclBuild -Paquete 'phalcon' -Linea '8.3' -Compilador 'vs16').Vieja | Should Be $false
                # Mas nueva que todas (8.7), o mas vieja que todas (5.6): no hay, y para la mas
                # nueva no se va hacia atras.
                $script:Pedidas = @()
                (Find-PeclBuild -Paquete 'phalcon' -Linea '8.7' -Compilador 'vs17').Error | Should Be 'sin-build'
                @($script:Pedidas | Where-Object { $_ -notlike '*allreleases.xml' }).Count | Should Be 15
                (Find-PeclBuild -Paquete 'phalcon' -Linea '5.6' -Compilador 'vc11').Error | Should Be 'sin-build'
                # Con -Maxima, la busqueda hacia atras tambien la respeta.
                (Find-PeclBuild -Paquete 'phalcon' -Linea '7.4' -Compilador 'vc15' -Maxima ([version]'4.0.9999')).Version | Should Be '4.0.6'
                # Muchas seguidas sin builds para Windows (PECL dejo de hacerlas un tiempo):
                # se saltan hasta la siguiente con builds, sin tomarlas por buenas.
                foreach ($v in '5.4.0', '5.3.0', '5.2.0', '5.1.0', '5.0.0') { $script:Listados[$v] = '' }
                (Find-PeclBuild -Paquete 'phalcon' -Linea '7.4' -Compilador 'vc15').Version | Should Be '4.1.2'
                # Y la frontera es la buena: la de su linea con otro compilador, no vale.
                $script:Listados['4.1.2'] = 'php_phalcon-4.1.2-7.4-nts-vs16-x64.zip'
                (Find-PeclBuild -Paquete 'phalcon' -Linea '7.4' -Compilador 'vc15').Error | Should Be 'sin-build'
            }
            finally { $script:Xml = $antesXml; $script:Listados = $antesListados }
        }

        It "sin indice (no existe el paquete, o la red), o sin ninguna estable" {
            $script:Xml = $null
            (Find-PeclBuild -Paquete 'nada' -Linea '8.3' -Compilador 'vs16').Error | Should Be 'sin-indice'
            $script:Xml = '<a><r><v>1.0.0beta1</v><s>beta</s></r></a>'
            (Find-PeclBuild -Paquete 'nada' -Linea '8.3' -Compilador 'vs16').Error | Should Be 'sin-versiones'
        }
    }

    It "los ODBC Driver for SQL Server del equipo: solo esos, del mas nuevo al mas viejo" {
        $d = @(Get-SqlServerOdbcDrivers -Nombres @('SQL Server', 'ODBC Driver 17 for SQL Server', 'Microsoft Access Driver (*.mdb)', 'ODBC Driver 13.1 for SQL Server', 'ODBC Driver 18 for SQL Server'))
        (@($d | ForEach-Object { "$($_.Version)" }) -join ',') | Should Be '18.0,17.0,13.1'
        @(Get-SqlServerOdbcDrivers -Nombres @()).Count | Should Be 0
    }

    # El de PHP busca el 17, luego el 18, luego el 13 (Microsoft). El 18 cifra por
    # defecto; con solo el 13, el de PHP vale hasta su 5.12; sin ninguno, no conecta.
    It "que driver de PHP vale con cada ODBC Driver, y que se dice" {
        function Plan { param([string[]]$N) Get-SqlServerOdbcPlan -Drivers @(Get-SqlServerOdbcDrivers -Nombres $N) }
        $p = Plan 'ODBC Driver 18 for SQL Server', 'ODBC Driver 17 for SQL Server'
        "$($p.Usara)|$($p.Maxima)|$($p.Aviso)" | Should Be 'ODBC Driver 17 for SQL Server||'
        $p = Plan 'ODBC Driver 18 for SQL Server'
        "$($p.Usara)|$($p.Maxima)" | Should Be 'ODBC Driver 18 for SQL Server|'
        $p.Aviso | Should Match "cifra la conexion por defecto.*TrustServerCertificate=yes"
        $p = Plan 'ODBC Driver 13.1 for SQL Server'
        "$($p.Usara)|$($p.Maxima)" | Should Be 'ODBC Driver 13 for SQL Server|5.12.9999'
        $p.Aviso | Should Match 'hasta su 5\.12'
        $p = Plan 'ODBC Driver 11 for SQL Server'
        "$($p.Usara)|$($p.Maxima)" | Should Be '|'
        $p.Aviso | Should Match 'solo hay: ODBC Driver 11 for SQL Server.*no podra conectar.*Pidele a IT'
        (Plan @()).Aviso | Should Match '^No hay un ODBC Driver for SQL Server que sirva: '
    }

    It "lo que dice php --ri: cargada y su version, o el aviso de PHP al arrancar" {
        $r = ConvertFrom-PhpRiSalida -Nombre 'phalcon' -Salida "`r`nphalcon`r`n`r`nPhalcon is a full stack PHP framework`r`nphalcon => enabled`r`nVersion => 5.24.1`r`n"
        "$($r.Cargada)|$($r.Version)|$($r.Error)" | Should Be 'True|5.24.1|'
        # pdo_pgsql no tiene una linea "Version =>" suya (la de libpq no cuenta).
        $r = ConvertFrom-PhpRiSalida -Nombre 'pdo_pgsql' -Salida "pdo_pgsql`r`n`r`nPDO Driver for PostgreSQL => enabled`r`nPostgreSQL(libpq) Version => 16.3`r`n"
        "$($r.Cargada)|$($r.Version)" | Should Be 'True|'
        (ConvertFrom-PhpRiSalida -Nombre 'phalcon' -Salida "Extension 'phalcon' not present.`r`n").Error | Should Be "Extension 'phalcon' not present."
        $r = ConvertFrom-PhpRiSalida -Nombre 'phalcon' -Salida "PHP Warning:  PHP Startup: Unable to load dynamic library 'phalcon' (tried: C:\php\ext\phalcon) in Unknown on line 0`r`n`r`nExtension 'phalcon' not present.`r`n"
        "$($r.Cargada)|$($r.Error)" | Should Match "^False\|PHP Warning:  PHP Startup: Unable to load dynamic library 'phalcon'"
    }

    It "la DLL del zip: que este, que venga sola, de 64 bits y hecha para esa linea de PHP" {
        $z = Join-Path $w 'zip-bien'; New-Item -ItemType Directory -Path $z -Force | Out-Null
        [void](New-PeDePrueba -Ruta (Join-Path $z 'php_phalcon.dll') -Arch x64)
        (Get-PhpExtensionDeZip -Carpeta $z -Nombre 'phalcon' -Linea '8.3').Dll | Should Be (Join-Path $z 'php_phalcon.dll')
        (Get-PhpExtensionDeZip -Carpeta $z -Nombre 'redis' -Linea '8.3').Error | Should Be 'el zip no trae php_redis.dll'
        $z32 = Join-Path $w 'zip-32'; New-Item -ItemType Directory -Path $z32 -Force | Out-Null
        [void](New-PeDePrueba -Ruta (Join-Path $z32 'php_phalcon.dll') -Arch x86)
        (Get-PhpExtensionDeZip -Carpeta $z32 -Nombre 'phalcon' -Linea '8.3').Error | Should Be 'php_phalcon.dll no es una DLL de 64 bits'
        $zo = Join-Path $w 'zip-otras'; New-Item -ItemType Directory -Path $zo -Force | Out-Null
        [void](New-PeDePrueba -Ruta (Join-Path $zo 'php_imagick.dll') -Arch x64); [void](New-PeDePrueba -Ruta (Join-Path $zo 'CORE_RL_x.dll') -Arch x64)
        (Get-PhpExtensionDeZip -Carpeta $zo -Nombre 'imagick' -Linea '8.3').Error | Should Match 'trae otras DLL que necesita \(CORE_RL_x\.dll\)'
        # Hecha para otra linea de PHP (su recurso de version dice cual).
        $zv = Join-Path $w 'zip-version'; New-Item -ItemType Directory -Path $zv -Force | Out-Null
        DllDePhp -Ruta (Join-Path $zv 'php_phalcon.dll') -ParaPhp '8.2.1'
        (Get-PhpExtensionDeZip -Carpeta $zv -Nombre 'phalcon' -Linea '8.3').Error | Should Be 'php_phalcon.dll esta hecha para PHP 8.2.1.0, no para la 8.3'
        (Get-PhpExtensionDeZip -Carpeta $zv -Nombre 'phalcon' -Linea '8.2').Error | Should BeNullOrEmpty
    }

    It "apagar en el php.ini: las dos formas de escribirla, y ninguna otra" {
        $t = "extension=phalcon`r`nextension=php_phalcon.dll`r`nextension=phalcon_otra`r`n;extension=gd`r`n"
        Disable-PhpExtension -Texto $t -Nombre 'phalcon' | Should Be ";extension=phalcon`r`n;extension=php_phalcon.dll`r`nextension=phalcon_otra`r`n;extension=gd`r`n"
        Disable-PhpExtension -Texto ";extension=phalcon`r`n" -Nombre 'phalcon' | Should Be ";extension=phalcon`r`n"
    }

    Context "ponerla y quitarla (Install-PhpExtension, Uninstall-PhpExtension)" {
        Mock Write-Log { }
        $script:Busqueda = [PSCustomObject]@{ Version = '5.24.1'; Archivo = 'php_phalcon-5.24.1-8.3-nts-vs16-x64.zip'; Url = 'https://downloads.php.net/x.zip'; Error = $null; VersionMasNueva = '5.24.1'; Lineas = @('8.1', '8.3') }
        $script:ZipArch = 'x64'
        $script:Carga = [PSCustomObject]@{ Cargada = $true; Version = '5.24.1'; Error = $null }
        $script:Bajadas = 0
        Mock Find-PeclBuild { $script:Busqueda }
        # El "zip de downloads.php.net": una carpeta con la DLL, comprimida.
        Mock Invoke-Download {
            $script:Bajadas++
            $d = Join-Path $w ('zip-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
            New-Item -ItemType Directory -Path $d -Force | Out-Null
            [void](New-PeDePrueba -Ruta (Join-Path $d 'php_phalcon.dll') -Arch $script:ZipArch)
            [IO.File]::WriteAllText((Join-Path $d 'LICENSE.txt'), 'x')
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            [IO.Compression.ZipFile]::CreateFromDirectory($d, $OutFile)
            return $true
        }
        Mock Test-PhpExtensionCarga { $script:Carga }
        # El "php -m" con el que quitarla mira si otra la necesita: aqui, ninguna.
        Mock Invoke-NativeCommand { [PSCustomObject]@{ Output = "[PHP Modules]`r`nCore"; ExitCode = 0 } } -ParameterFilter { $Arguments -contains '-m' }

        It "una que ya viene con PHP (pdo_pgsql): solo la activa, sin bajar nada; la segunda vez, ya estaba" {
            $p = PhpDeMentira 'trae'; $script:Bajadas = 0
            $r = Install-PhpExtension -PhpPath $p -Nombre 'pdo_pgsql'
            "$($r.Ok)|$($r.Accion)" | Should Be 'True|activada'
            [IO.File]::ReadAllText((Join-Path $p 'php.ini')) | Should Match '(?m)^extension=pdo_pgsql\r?$'
            (Install-PhpExtension -PhpPath $p -Nombre 'pdo_pgsql').Accion | Should Be 'ya-estaba'
            $script:Bajadas | Should Be 0
            Test-Path -LiteralPath (Join-Path $p $PhpExtensionesMarcador) | Should Be $false
        }

        It "una que no viene con PHP: la baja, la deja en ext\, la activa y la apunta con su SHA-256" {
            $p = PhpDeMentira 'baja'
            $r = Install-PhpExtension -PhpPath $p -Nombre 'phalcon'
            "$($r.Ok)|$($r.Accion)|$($r.Version)" | Should Be 'True|instalada|5.24.1'
            Test-Path -LiteralPath (Join-Path $p 'ext\php_phalcon.dll') | Should Be $true
            [IO.File]::ReadAllText((Join-Path $p 'php.ini')) | Should Match '(?m)^extension=phalcon\r?$'
            $k = @(Get-PhpExtensionesKit -PhpPath $p)[0]
            "$($k.Nombre)|$($k.Version)|$($k.Archivo)" | Should Be 'phalcon|5.24.1|php_phalcon-5.24.1-8.3-nts-vs16-x64.zip'
            $k.Sha256 | Should Be (Get-FileSha256 -FilePath (Join-Path $p 'ext\php_phalcon.dll'))
        }

        It "si PHP no la carga, el php.ini y ext\ quedan como estaban, y dice por que" {
            $p = PhpDeMentira 'no-carga'; $ini = [IO.File]::ReadAllText((Join-Path $p 'php.ini'))
            $script:Carga = [PSCustomObject]@{ Cargada = $false; Version = $null; Error = "PHP Warning:  PHP Startup: Unable to load dynamic library 'phalcon'" }
            try {
                $r = Install-PhpExtension -PhpPath $p -Nombre 'phalcon'
                "$($r.Ok)|$($r.Error)" | Should Match "^False\|PHP no carga phalcon \(PHP Warning:.*\)\. Se deja como estaba\.$"
                [IO.File]::ReadAllText((Join-Path $p 'php.ini')) | Should Be $ini
                Test-Path -LiteralPath (Join-Path $p 'ext\php_phalcon.dll') | Should Be $false
                Test-Path -LiteralPath (Join-Path $p $PhpExtensionesMarcador) | Should Be $false
            }
            finally { $script:Carga = [PSCustomObject]@{ Cargada = $true; Version = '5.24.1'; Error = $null } }
        }

        It "y si ya habia una (-Force), vuelve la de antes" {
            $p = PhpDeMentira 'no-carga-antes'
            [IO.File]::WriteAllText((Join-Path $p 'ext\php_phalcon.dll'), 'la de antes')
            $script:Carga = [PSCustomObject]@{ Cargada = $false; Version = $null; Error = 'no' }
            try {
                (Install-PhpExtension -PhpPath $p -Nombre 'phalcon' -Force).Ok | Should Be $false
                [IO.File]::ReadAllText((Join-Path $p 'ext\php_phalcon.dll')) | Should Be 'la de antes'
                Test-Path -LiteralPath (Join-Path $p 'ext\php_phalcon.dll.anterior') | Should Be $false
            }
            finally { $script:Carga = [PSCustomObject]@{ Cargada = $true; Version = '5.24.1'; Error = $null } }
        }

        It "una DLL que no vale (de 32 bits) no se pone" {
            $p = PhpDeMentira 'x86'; $script:ZipArch = 'x86'
            try {
                (Install-PhpExtension -PhpPath $p -Nombre 'phalcon').Error | Should Match 'no es una DLL de 64 bits'
                Test-Path -LiteralPath (Join-Path $p 'ext\php_phalcon.dll') | Should Be $false
                [IO.File]::ReadAllText((Join-Path $p 'php.ini')) | Should Not Match 'extension=phalcon'
            }
            finally { $script:ZipArch = 'x64' }
        }

        It "sin build para su PHP: para que lineas si la hay, y que instalar" {
            $p = PhpDeMentira 'sin-build'
            $script:Busqueda = [PSCustomObject]@{ Version = $null; Archivo = $null; Url = $null; Error = 'sin-build'; VersionMasNueva = '5.24.1'; Lineas = @('8.1', '8.4') }
            try {
                (Install-PhpExtension -PhpPath $p -Nombre 'phalcon').Error | Should Be 'No hay phalcon para PHP 8.3 (vs16, NTS x64). La 5.24.1 la hay para PHP 8.1, 8.4: instala una de esas con  .\bin\setup\Setup-PhpEnv.bat -PhpVersion <x.y>'
            }
            finally { $script:Busqueda = [PSCustomObject]@{ Version = '5.24.1'; Archivo = 'php_phalcon-5.24.1-8.3-nts-vs16-x64.zip'; Url = 'https://downloads.php.net/x.zip'; Error = $null; VersionMasNueva = '5.24.1'; Lineas = @('8.1', '8.3') } }
        }

        It "una vieja (Phalcon 4.1.2 en PHP 7.4): lo dice, con para que lineas es la mas nueva" {
            $p = PhpDeMentira 'vieja'
            $antes = $script:Busqueda
            $script:Busqueda = [PSCustomObject]@{ Version = '4.1.2'; Archivo = 'php_phalcon-4.1.2-8.3-nts-vs16-x64.zip'; Url = 'https://downloads.php.net/x.zip'; Error = $null; VersionMasNueva = '5.24.1'; Lineas = @('8.1', '8.6'); Vieja = $true }
            try {
                (Install-PhpExtension -PhpPath $p -Nombre 'phalcon').Aviso | Should Be 'La mas nueva de phalcon para PHP 8.3 es la 4.1.2: las de despues ya no son para esa linea (la 5.24.1 es para PHP 8.1, 8.6).'
                $script:Busqueda = $antes
                (Install-PhpExtension -PhpPath (PhpDeMentira 'nueva') -Nombre 'phalcon').Aviso | Should BeNullOrEmpty
            }
            finally { $script:Busqueda = $antes }
        }

        It "lo que no se pone por aqui: Xdebug (85), opcache, un nombre que no vale y un PHP con hilos (TS)" {
            $p = PhpDeMentira 'no'
            (Install-PhpExtension -PhpPath $p -Nombre 'xdebug').Error | Should Match '85'
            (Install-PhpExtension -PhpPath $p -Nombre 'opcache').Error | Should Match 'zend_extension'
            (Install-PhpExtension -PhpPath $p -Nombre 'php-cs').Error | Should Match 'no es un nombre de extension'
            $ts = PhpDeMentira 'ts' 'windows.php.net php-8.3.37-Win32-vs16-x64.zip'
            (Install-PhpExtension -PhpPath $ts -Nombre 'phalcon').Error | Should Match 'NTS de 64 bits'
        }

        It "quitarla: la del kit, fuera su DLL y del marcador; la de PHP, solo se apaga; la que no estaba, nada" {
            $p = PhpDeMentira 'quitar'
            [void](Install-PhpExtension -PhpPath $p -Nombre 'phalcon'); [void](Install-PhpExtension -PhpPath $p -Nombre 'pdo_pgsql')
            (Uninstall-PhpExtension -PhpPath $p -Nombre 'phalcon').Accion | Should Be 'quitada'
            Test-Path -LiteralPath (Join-Path $p 'ext\php_phalcon.dll') | Should Be $false
            @(Get-PhpExtensionesKit -PhpPath $p).Count | Should Be 0
            (Uninstall-PhpExtension -PhpPath $p -Nombre 'pdo_pgsql').Accion | Should Be 'apagada'
            Test-Path -LiteralPath (Join-Path $p 'ext\php_pdo_pgsql.dll') | Should Be $true
            [IO.File]::ReadAllText((Join-Path $p 'php.ini')) | Should Not Match '(?m)^extension='
            (Uninstall-PhpExtension -PhpPath $p -Nombre 'gd').Accion | Should Be 'no-estaba'
        }

        # La ultima del Context: el Mock de los ODBC se queda hasta el final.
        It "la de SQL Server: su version segun el ODBC Driver (solo el 13: hasta la 5.12) y su aviso, se ponga o no" {
            Mock Get-SqlServerOdbcDrivers { @([PSCustomObject]@{ Nombre = 'ODBC Driver 13.1 for SQL Server'; Version = [version]'13.1' }) }
            $p = PhpDeMentira 'sqlsrv'
            $r = Install-PhpExtension -PhpPath $p -Nombre 'pdo_sqlsrv'
            Assert-MockCalled Find-PeclBuild -Scope It -Times 1 -Exactly -ParameterFilter { $Paquete -eq 'pdo_sqlsrv' -and $Maxima -eq [version]'5.12.9999' }
            $r.Aviso | Should Match 'Solo esta el ODBC Driver 13'
            # Las demas no miran el ODBC.
            [void](Install-PhpExtension -PhpPath $p -Nombre 'phalcon')
            Assert-MockCalled Find-PeclBuild -Scope It -Times 1 -Exactly -ParameterFilter { $Paquete -eq 'phalcon' -and $null -eq $Maxima }
            (Install-PhpExtension -PhpPath $p -Nombre 'pdo_pgsql').Aviso | Should BeNullOrEmpty
            # La minima y la maxima pedidas (la 83, para Phalcon) llegan a la busqueda; con
            # la del ODBC, la mas baja de las dos maximas.
            [void](Install-PhpExtension -PhpPath (PhpDeMentira 'acotada') -Nombre 'phalcon' -Minima ([version]'5.0') -Maxima ([version]'5.20'))
            Assert-MockCalled Find-PeclBuild -Scope It -Times 1 -Exactly -ParameterFilter { $Paquete -eq 'phalcon' -and $Minima -eq [version]'5.0' -and $Maxima -eq [version]'5.20' }
            [void](Install-PhpExtension -PhpPath (PhpDeMentira 'acotada-sql') -Nombre 'pdo_sqlsrv' -Maxima ([version]'5.20'))
            # La de arriba y esta: las dos, hasta la 5.12 del ODBC 13.
            Assert-MockCalled Find-PeclBuild -Scope It -Times 2 -Exactly -ParameterFilter { $Paquete -eq 'pdo_sqlsrv' -and $Maxima -eq [version]'5.12.9999' }
            [void](Install-PhpExtension -PhpPath (PhpDeMentira 'acotada-sql2') -Nombre 'pdo_sqlsrv' -Maxima ([version]'5.10'))
            Assert-MockCalled Find-PeclBuild -Scope It -Times 1 -Exactly -ParameterFilter { $Paquete -eq 'pdo_sqlsrv' -and $Maxima -eq [version]'5.10' }
        }
    }

    # Phalcon 4 necesita psr cargada antes (Phalcon 5 ya no). Lo dice PHP al
    # arrancar; los textos son los de PHP 7.4 de verdad.
    It "lo que dice PHP cuando a una le falta otra: cual le falta, y quien se queda sin ella" {
        $aviso = "PHP Warning:  Cannot load module 'phalcon' because required module 'psr' is not loaded in Unknown on line 0"
        Get-PhpExtensionRequerida -Texto $aviso -Nombre 'phalcon' | Should Be 'psr'
        Get-PhpExtensionRequerida -Texto 'PHP Warning:  Cannot load module "Phalcon" because required module "PSR" is not loaded' -Nombre 'phalcon' | Should BeExactly 'psr'
        Get-PhpExtensionRequerida -Texto $aviso -Nombre 'redis' | Should BeNullOrEmpty
        Get-PhpExtensionRequerida -Texto "PHP Warning:  PHP Startup: Unable to load dynamic library 'phalcon'" -Nombre 'phalcon' | Should BeNullOrEmpty
        (@(Get-PhpExtensionesQueLaNecesitan -Texto "$aviso`r`n$aviso`r`n[PHP Modules]" -Nombre 'psr') -join ',') | Should Be 'phalcon'
        @(Get-PhpExtensionesQueLaNecesitan -Texto "[PHP Modules]`r`npsr" -Nombre 'psr').Count | Should Be 0
        # Y es el aviso que se ensena si no carga (no la primera linea de lo que diga).
        (ConvertFrom-PhpRiSalida -Salida "Otra linea antes`r`n$aviso`r`n`r`nExtension 'phalcon' not present." -Nombre 'phalcon').Error | Should Be $aviso.Trim()
    }

    It "en el php.ini, la que necesita a otra queda detras de ella; si ya lo esta, o falta alguna, nada cambia" {
        Set-PhpExtensionDetras -Texto "[PHP]`r`nextension=phalcon`r`nextension=gd`r`nextension=psr`r`n" -Nombre 'phalcon' -Detras 'psr' | Should Be "[PHP]`r`nextension=gd`r`nextension=psr`r`nextension=phalcon`r`n"
        # La de detras en la ultima linea, sin salto.
        Set-PhpExtensionDetras -Texto "extension=phalcon`r`nextension=psr" -Nombre 'phalcon' -Detras 'psr' | Should Be "extension=psr`r`nextension=phalcon"
        Set-PhpExtensionDetras -Texto "extension=psr`r`nextension=phalcon`r`n" -Nombre 'phalcon' -Detras 'psr' | Should Be "extension=psr`r`nextension=phalcon`r`n"
        Set-PhpExtensionDetras -Texto "extension=phalcon`r`n;extension=psr`r`n" -Nombre 'phalcon' -Detras 'psr' | Should Be "extension=phalcon`r`n;extension=psr`r`n"
    }

    Context "una que necesita otra cargada antes (Phalcon 4 y psr)" {
        Mock Write-Log { }
        # Como PHP: phalcon carga solo si psr esta activa antes en el php.ini. Con
        # $script:PhalconRota no carga ni asi; con $script:PsrNecesita, psr
        # necesita a su vez otra.
        $script:PhalconRota = $false; $script:PsrNecesita = $null; $script:SinPsr = $false
        function Activas { param($Ini) @([regex]::Matches([IO.File]::ReadAllText($Ini), '(?m)^extension=(\w+)') | ForEach-Object { $_.Groups[1].Value }) }
        Mock Test-PhpExtensionCarga {
            $a = @(Activas (Join-Path $PhpPath 'php.ini'))
            if ($Nombre -eq 'psr' -and $script:PsrNecesita) { return [PSCustomObject]@{ Cargada = $false; Version = $null; Error = "PHP Warning:  Cannot load module 'psr' because required module '$($script:PsrNecesita)' is not loaded in Unknown on line 0" } }
            if ($Nombre -ne 'phalcon') { return [PSCustomObject]@{ Cargada = $true; Version = '1.2.0'; Error = $null } }
            $i = [array]::IndexOf($a, 'phalcon'); $j = [array]::IndexOf($a, 'psr')
            if ($j -lt 0 -or $j -gt $i) { return [PSCustomObject]@{ Cargada = $false; Version = $null; Error = "PHP Warning:  Cannot load module 'phalcon' because required module 'psr' is not loaded in Unknown on line 0" } }
            if ($script:PhalconRota) { return [PSCustomObject]@{ Cargada = $false; Version = $null; Error = 'PHP Warning:  PHP Startup: otra cosa' } }
            return [PSCustomObject]@{ Cargada = $true; Version = '4.1.2'; Error = $null }
        }
        Mock Invoke-NativeCommand {
            $a = @(Activas $Arguments[1])
            $i = [array]::IndexOf($a, 'phalcon'); $j = [array]::IndexOf($a, 'psr')
            $o = if ($i -ge 0 -and ($j -lt 0 -or $j -gt $i)) { "PHP Warning:  Cannot load module 'phalcon' because required module 'psr' is not loaded in Unknown on line 0`r`n" } else { '' }
            [PSCustomObject]@{ Output = "$o[PHP Modules]"; ExitCode = 0 }
        } -ParameterFilter { $Arguments -contains '-m' }
        Mock Find-PeclBuild {
            if ($Paquete -eq 'psr' -and $script:SinPsr) { return [PSCustomObject]@{ Version = $null; Archivo = $null; Url = $null; Error = 'sin-windows'; VersionMasNueva = $null; Lineas = @() } }
            $v = if ($Paquete -eq 'phalcon') { '4.1.2' } else { '1.2.0' }
            [PSCustomObject]@{ Version = $v; Archivo = "php_$Paquete-$v-7.4-nts-vc15-x64.zip"; Url = "https://downloads.php.net/$Paquete.zip"; Error = $null; VersionMasNueva = $v; Lineas = @('7.4') }
        }
        # El zip trae la DLL de la que se pide (la descripcion empieza por su nombre).
        Mock Invoke-Download {
            $d = Join-Path $w ('zip-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
            New-Item -ItemType Directory -Path $d -Force | Out-Null
            [void](New-PeDePrueba -Ruta (Join-Path $d "php_$(($Description -split ' ')[0]).dll") -Arch 'x64')
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            [IO.Compression.ZipFile]::CreateFromDirectory($d, $OutFile)
            return $true
        }
        function Php74 { param([string]$Nombre)
            $p = PhpDeMentira $Nombre 'windows.php.net php-7.4.33-nts-Win32-vc15-x64.zip'
            return $p
        }
        function IniDe { param($P) (@([regex]::Matches([IO.File]::ReadAllText((Join-Path $P 'php.ini')), '(?m)^;?extension=(psr|phalcon)') | ForEach-Object { $_.Value })) -join ' ' }

        It "sin psr: la pone, delante en el php.ini, y lo dice; las dos quedan apuntadas" {
            $p = Php74 'p4'
            $r = Install-PhpExtension -PhpPath $p -Nombre 'phalcon' -Version '4.1.2'
            "$($r.Ok)|$($r.Accion)|$($r.Version)|$($r.Tambien)" | Should Be 'True|instalada|4.1.2|psr 1.2.0'
            IniDe $p | Should Be 'extension=psr extension=phalcon'
            (@(Get-PhpExtensionesKit -PhpPath $p) | ForEach-Object { "$($_.Nombre) $($_.Version)" }) -join ',' | Should Be 'psr 1.2.0,phalcon 4.1.2'
        }

        It "con phalcon apagada delante (de una vez anterior): al activarla, va detras de psr" {
            $p = Php74 'p4-delante'
            Add-Content -LiteralPath (Join-Path $p 'php.ini') -Value ';extension=phalcon' -Encoding ASCII
            [IO.File]::WriteAllText((Join-Path $p 'php.ini'), ([IO.File]::ReadAllText((Join-Path $p 'php.ini')) + "memory_limit=512M`r`n"))
            (Install-PhpExtension -PhpPath $p -Nombre 'phalcon' -Version '4.1.2').Ok | Should Be $true
            IniDe $p | Should Be 'extension=psr extension=phalcon'
            [IO.File]::ReadAllText((Join-Path $p 'php.ini')) | Should Match 'memory_limit=512M'
        }

        It "si psr no se puede poner: phalcon tampoco, todo como estaba, y dice por que" {
            $p = Php74 'p4-sin-psr'; $ini = [IO.File]::ReadAllText((Join-Path $p 'php.ini'))
            $script:SinPsr = $true
            try {
                $r = Install-PhpExtension -PhpPath $p -Nombre 'phalcon' -Version '4.1.2'
                "$($r.Ok)|$($r.Tambien)" | Should Be 'False|'
                $r.Error | Should Match "^PHP no carga phalcon \(necesita psr, y no se pudo poner: 'psr' no tiene builds para Windows"
                [IO.File]::ReadAllText((Join-Path $p 'php.ini')) | Should Be $ini
                "$(Test-Path -LiteralPath (Join-Path $p 'ext\php_phalcon.dll'))|$(@(Get-PhpExtensionesKit -PhpPath $p).Count)" | Should Be 'False|0'
            }
            finally { $script:SinPsr = $false }
        }

        It "si con psr tampoco carga: fuera las dos (la psr que bajo para ella tambien)" {
            $p = Php74 'p4-rota'; $ini = [IO.File]::ReadAllText((Join-Path $p 'php.ini'))
            $script:PhalconRota = $true
            try {
                $r = Install-PhpExtension -PhpPath $p -Nombre 'phalcon' -Version '4.1.2'
                "$($r.Ok)|$($r.Error)" | Should Be 'False|PHP no carga phalcon (PHP Warning:  PHP Startup: otra cosa). Se deja como estaba.'
                [IO.File]::ReadAllText((Join-Path $p 'php.ini')) | Should Be $ini
                "$(Test-Path -LiteralPath (Join-Path $p 'ext\php_psr.dll'))|$(Test-Path -LiteralPath (Join-Path $p 'ext\php_phalcon.dll'))|$(@(Get-PhpExtensionesKit -PhpPath $p).Count)" | Should Be 'False|False|0'
            }
            finally { $script:PhalconRota = $false }
        }

        It "un solo nivel: si psr necesitara a su vez otra, no se va a por ella" {
            $p = Php74 'p4-nivel'
            $script:PsrNecesita = 'otra'
            try {
                $r = Install-PhpExtension -PhpPath $p -Nombre 'phalcon' -Version '4.1.2'
                $r.Error | Should Match "necesita psr, y no se pudo poner: PHP no carga psr \(.*required module 'otra'"
                Assert-MockCalled Find-PeclBuild -Scope It -Times 0 -Exactly -ParameterFilter { $Paquete -eq 'otra' }
                @(Get-PhpExtensionesKit -PhpPath $p).Count | Should Be 0
            }
            finally { $script:PsrNecesita = $null }
        }

        It "psr no se quita mientras phalcon 4 la necesite; quitada phalcon, si" {
            $p = Php74 'p4-quitar'
            [void](Install-PhpExtension -PhpPath $p -Nombre 'phalcon' -Version '4.1.2')
            $q = Uninstall-PhpExtension -PhpPath $p -Nombre 'psr'
            "$($q.Accion)|$(@($q.LaNecesitan) -join ',')" | Should Be 'la-necesitan|phalcon'
            IniDe $p | Should Be 'extension=psr extension=phalcon'
            Test-Path -LiteralPath (Join-Path $p 'ext\php_psr.dll') | Should Be $true
            (Uninstall-PhpExtension -PhpPath $p -Nombre 'phalcon').Accion | Should Be 'quitada'
            (Uninstall-PhpExtension -PhpPath $p -Nombre 'psr').Accion | Should Be 'quitada'
            IniDe $p | Should Be ';extension=psr ;extension=phalcon'
        }

        It "la 95 y la 83 dicen la que se puso tambien; la 95 no quita una que otra necesita" {
            $s = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Setup-PhpExtension.ps1') -Raw
            $s | Should Match 'if \(\$r\.Tambien\) \{ Write-Log "  Tambien \$\(\$r\.Tambien\)'
            $s | Should Match "'la-necesitan' \{\s+Write-Log [^\r\n]+ `"ERROR`"\s+exit 1\s+\}"
            (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpCheck.ps1') -Raw) | Should Match 'if \(\$r\.Tambien\) \{ "; y \$\(\$r\.Tambien\), que necesita cargada antes" \}'
        }
    }

    # La ultima: lo que deja se puede borrar. Con la DLL de prueba cargada en
    # este proceso no se podia, y la temporal se quedaba en %TEMP%.
    It "lo que deja se puede borrar: ninguna DLL de prueba queda cargada" {
        Remove-Item -LiteralPath $w -Recurse -Force -ErrorAction SilentlyContinue
        Test-Path -LiteralPath $w | Should Be $false
    }
}
Describe "PHP: las variables de entorno de un proyecto (97)" {

    # Lo que la app lee con getenv() (la ruta de su config, sus claves), guardado
    # fuera del proyecto. (Aqui, el archivo es el de la temporal: ver la cabecera.)
    AfterEach { Remove-Item -LiteralPath $PhpVariablesProyectos -Force -ErrorAction SilentlyContinue }

    It "el nombre: letras, numeros y _; ni PATH ni las del kit" {
        foreach ($n in 'APP_CONFIG', '_X', 'db_host2') { "$n=$(Test-PhpVariableNombre -Nombre $n)" | Should Be "$n=True" }
        foreach ($n in '', '2X', 'APP-CONFIG', 'A B', 'PATH', 'Path', 'CRIISDEVKIT_SERVIDOR', 'criisdevkit_x') { "$n=$(Test-PhpVariableNombre -Nombre $n)" | Should Be "$n=False" }
    }

    It "una clave se reconoce por un trozo de su nombre, o por ser una URL con usuario y clave" {
        foreach ($n in 'DB_PASSWORD', 'APP_KEY', 'API_TOKEN', 'MAIL_PASS', 'jwt_secret', 'CLAVE') { "$n=$(Test-PhpVariableSecreta -Nombre $n)" | Should Be "$n=True" }
        foreach ($n in 'APP_CONFIG', 'KEYBOARD', 'PASSPORT_URL', 'DB_HOST') { "$n=$(Test-PhpVariableSecreta -Nombre $n)" | Should Be "$n=False" }
        Test-PhpVariableSecreta -Nombre 'DATABASE_URL' -Valor 'pgsql://app:s3cr3t@db:5432/x' | Should Be $true
        Test-PhpVariableSecreta -Nombre 'DATABASE_URL' -Valor 'pgsql://db:5432/x' | Should Be $false
        Test-PhpVariableSecreta -Nombre 'APP_CONFIG' -Valor 'C:\config\app.json' | Should Be $false
    }

    It "se guarda por carpeta (sin la barra del final, sin distinguir mayusculas), se sustituye y se quita" {
        Set-PhpVariableDelProyecto -Proyecto 'C:\proy\uno\' -Nombre 'APP_CONFIG' -Valor 'C:\c\uno.json' | Should Be $false
        [void](Set-PhpVariableDelProyecto -Proyecto 'C:\proy\dos' -Nombre 'APP_CONFIG' -Valor 'C:\c\dos.json')
        [void](Set-PhpVariableDelProyecto -Proyecto 'C:\PROY\UNO' -Nombre 'app_config' -Valor 'C:\c\nuevo.json')
        [void](Set-PhpVariableDelProyecto -Proyecto 'C:\proy\uno' -Nombre 'APP_ENTORNO' -Valor 'desarrollo')
        (@(Get-PhpVariablesDelProyecto -Proyecto 'c:\proy\uno\') | ForEach-Object { "$($_.Nombre)=$($_.Guardado)" }) -join '|' | Should Be 'app_config=C:\c\nuevo.json|APP_ENTORNO=desarrollo'
        @(Get-PhpVariablesDelProyecto -Proyecto 'C:\proy\dos').Count | Should Be 1
        [void](Set-PhpVariableDelProyecto -Proyecto 'C:\proy\uno' -Nombre 'APP_CONFIG' -Quitar)
        (@(Get-PhpVariablesDelProyecto -Proyecto 'C:\proy\uno') | ForEach-Object { $_.Nombre }) -join '|' | Should Be 'APP_ENTORNO'
        # Sin -Nombre, todas las del proyecto; las de otro se quedan.
        [void](Set-PhpVariableDelProyecto -Proyecto 'C:\proy\uno' -Quitar)
        @(Get-PhpVariablesDelProyecto -Proyecto 'C:\proy\uno').Count | Should Be 0
        @(Get-PhpVariablesDelProyecto -Proyecto 'C:\proy\dos').Count | Should Be 1
        # Sin ninguna, el archivo se va.
        [void](Set-PhpVariableDelProyecto -Proyecto 'C:\proy\dos' -Quitar)
        Test-Path -LiteralPath $PhpVariablesProyectos | Should Be $false
    }

    It "una clave va cifrada (DPAPI): en el archivo no esta, y se descifra igual" {
        Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'DB_PASSWORD' -Valor 'S3cr3t+%x' | Should Be $true
        Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'MI_DATO' -Valor 'otro-secreto' -Secreta | Should Be $true
        Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'DATABASE_URL' -Valor 'pgsql://u:clave1@h/db' | Should Be $true
        Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'OTRA' -ValorSeguro (ConvertTo-SecureString 'tecleada' -AsPlainText -Force) | Should Be $true
        [IO.File]::ReadAllText($PhpVariablesProyectos) | Should Not Match 'S3cr3t|otro-secreto|clave1|tecleada'
        $v = @(Get-PhpVariablesDelProyecto -Proyecto 'C:\p')
        ($v | ForEach-Object { "$($_.Secreta)" }) -join '|' | Should Be 'True|True|True|True'
        ($v | ForEach-Object { Get-PhpVariableValor -Guardado $_.Guardado }) -join '|' | Should Be 'S3cr3t+%x|otro-secreto|pgsql://u:clave1@h/db|tecleada'
    }

    # La variable de config de un framework puede ser el JSON entero, con la clave
    # de la base dentro: por su nombre no lo parece, por su valor si.
    It "un valor que LLEVA una clave dentro tambien es una clave: un JSON con password, una cadena de conexion" {
        $json = '{"db":{"host":"10.0.0.1","username":"app","password":"x"},"auth":"http://a/b"}'
        foreach ($v in $json, '{"bodega":{"dbPassword": "x"}}', 'Server=x;Database=y;User Id=u;Password=p;', "{'pass': 1}", 'pwd=1', '{"api_key":"k"}', 'TOKEN: t') {
            "$v=$(Test-PhpVariableSecreta -Nombre 'APP_CONFIG' -Valor $v)" | Should Be "$v=True"
        }
        foreach ($v in '{"db":{"host":"10.0.0.1","dbname":"x"}}', 'C:\config\app.json', 'bypass=1', 'tokens: 3', 'compass=norte') {
            "$v=$(Test-PhpVariableSecreta -Nombre 'APP_CONFIG' -Valor $v)" | Should Be "$v=False"
        }
        Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'APP_CONFIG' -Valor $json | Should Be $true
        [IO.File]::ReadAllText($PhpVariablesProyectos) | Should Not Match '10\.0\.0\.1'
    }

    It "un JSON, en una linea sin cambiar nada de dentro de las cadenas; lo que no es JSON, null" {
        $varias = "{`r`n  `"db`": {`r`n    `"host`": `"a b`",`r`n    `"clave`": `"x\`"<y>' z`"`r`n  },`r`n  `"lista`": [ 1, 2 ],`r`n  `"nombre`": `"a$([char]0xF1)o`"`r`n}"
        ConvertTo-PhpJsonEnUnaLinea -Texto $varias | Should BeExactly "{`"db`":{`"host`":`"a b`",`"clave`":`"x\`"<y>' z`"},`"lista`":[1,2],`"nombre`":`"a$([char]0xF1)o`"}"
        ConvertTo-PhpJsonEnUnaLinea -Texto " [ 1 ,`r`n 2 ] " | Should Be '[1,2]'
        foreach ($t in '', 'texto', '[seccion]', '{ roto', '42') { "$t=$(ConvertTo-PhpJsonEnUnaLinea -Texto $t)" | Should Be "$t=" }
    }

    It "de un archivo: un JSON en una linea (con o sin BOM); otra cosa, si es de una linea; si no, error" {
        $d = Join-Path $RaizTmp 'var-archivos'
        New-Item -ItemType Directory -Path $d -Force | Out-Null
        $f = Join-Path $d 'config.json'
        [IO.File]::WriteAllText($f, "{`r`n  `"a`": `"b c`"`r`n}`r`n", (New-Object System.Text.UTF8Encoding($true)))
        Get-PhpVariableDeArchivo -Ruta "`"$f`"" | Should BeExactly '{"a":"b c"}'
        [IO.File]::WriteAllText((Join-Path $d 'token.txt'), "  un-token  `r`n")
        Get-PhpVariableDeArchivo -Ruta (Join-Path $d 'token.txt') | Should BeExactly 'un-token'
        [IO.File]::WriteAllText((Join-Path $d 'varias.ini'), "[x]`r`na=1`r`n")
        { Get-PhpVariableDeArchivo -Ruta (Join-Path $d 'varias.ini') } | Should Throw 'no es JSON y tiene varias lineas'
        [IO.File]::WriteAllText((Join-Path $d 'vacio.txt'), "  `r`n")
        { Get-PhpVariableDeArchivo -Ruta (Join-Path $d 'vacio.txt') } | Should Throw 'vacio'
        { Get-PhpVariableDeArchivo -Ruta (Join-Path $d 'no-esta.json') } | Should Throw 'No existe'
        [IO.File]::WriteAllText((Join-Path $d 'grande.txt'), ('x' * 32001))
        { Get-PhpVariableDeArchivo -Ruta (Join-Path $d 'grande.txt') } | Should Throw 'demasiado largo'
    }

    It "lo que no se puede descifrar (de otro usuario u otro equipo) es null; lo normal, tal cual" {
        $null -eq (Get-PhpVariableValor -Guardado 'dpapi:0102abcd') | Should Be $true
        Get-PhpVariableValor -Guardado 'C:\x y\z.json' | Should Be 'C:\x y\z.json'
    }

    It "no guarda un nombre que no vale, un valor vacio ni uno de varias lineas" {
        { Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'PATH' -Valor 'x' } | Should Throw 'no vale como nombre'
        { Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'A' -Valor '' } | Should Throw 'vacio'
        { Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'A' -Valor "uno`r`ndos" } | Should Throw 'en una linea'
        { Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'A' -Valor "uno`tdos" } | Should Throw 'en una linea'
        { Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'A' -ValorSeguro (New-Object Security.SecureString) } | Should Throw 'vacio'
        Test-Path -LiteralPath $PhpVariablesProyectos | Should Be $false
    }

    It "un valor con = y tildes sobrevive al archivo; lo que no tiene su forma se ignora" {
        [void](Set-PhpVariableDelProyecto -Proyecto "C:\a$([char]0xF1)o" -Nombre 'CADENA' -Valor "host=x;user=y;nota=a$([char]0xF1)o")
        Add-Content -LiteralPath $PhpVariablesProyectos -Value "basura`r`nC:\x`tMAL-NOMBRE`tv`r`nC:\x`tSIN_VALOR`t" -Encoding UTF8
        $g = @(Get-PhpVariablesGuardadas)
        $g.Count | Should Be 1
        "$($g[0].Proyecto)|$($g[0].Guardado)" | Should Be "C:\a$([char]0xF1)o|host=x;user=y;nota=a$([char]0xF1)o"
    }

    It "la ponen el servidor (84), la consola (86), los scripts de Composer (87) y las pruebas (88): sabido el proyecto, antes de lanzar php" {
        foreach ($n in 'Start-PhpServer', 'Start-PhpConsole', 'Start-PhpScript', 'Start-PhpTest') {
            $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre "$n.ps1") -Raw
            $pone = $t.IndexOf('Use-PhpVariablesDelProyecto -Proyecto $carpeta')
            $proy = $t.IndexOf('$carpeta = Resolve-PhpProyecto')
            $lanza = [regex]::Match($t, '& \$phpExe|-FilePath \$phpExe').Index
            "$n=$($proy -gt 0 -and $pone -gt $proy -and $lanza -gt $pone)" | Should Be "$n=True"
        }
    }

    Context "puestas en el proceso, y con eso en el php que se lance" {
        Mock Write-Host { }
        $proy = Join-Path $RaizTmp 'vars-proy'

        It "las pone (descifradas), dice sus nombres y nunca sus valores" {
            try {
                [void](Set-PhpVariableDelProyecto -Proyecto $proy -Nombre 'KITPRUEBA_CFG' -Valor 'C:\cfg.json')
                [void](Set-PhpVariableDelProyecto -Proyecto $proy -Nombre 'KITPRUEBA_PASSWORD' -Valor 'muy-secreta')
                (@(Use-PhpVariablesDelProyecto -Proyecto $proy) -join '|') | Should Be 'KITPRUEBA_CFG|KITPRUEBA_PASSWORD'
                "$env:KITPRUEBA_CFG|$env:KITPRUEBA_PASSWORD" | Should Be 'C:\cfg.json|muy-secreta'
                Assert-MockCalled Write-Host -Scope It -Times 1 -Exactly -ParameterFilter { "$Object" -eq 'Variables del proyecto (97): KITPRUEBA_CFG, KITPRUEBA_PASSWORD' }
                Assert-MockCalled Write-Host -Scope It -Times 0 -Exactly -ParameterFilter { "$Object" -match 'muy-secreta|cfg\.json' }
            }
            finally { Remove-Item Env:\KITPRUEBA_CFG, Env:\KITPRUEBA_PASSWORD -ErrorAction SilentlyContinue }
        }

        It "la que no se puede descifrar no se pone, y lo dice" {
            try {
                [IO.File]::WriteAllText($PhpVariablesProyectos, "$proy`tKITPRUEBA_TOKEN`tdpapi:0102abcd`r`n$proy`tKITPRUEBA_CFG`tok`r`n")
                (@(Use-PhpVariablesDelProyecto -Proyecto $proy) -join '|') | Should Be 'KITPRUEBA_CFG'
                Test-Path Env:\KITPRUEBA_TOKEN | Should Be $false
                Assert-MockCalled Write-Host -Scope It -ParameterFilter { "$Object" -match '^No pude descifrar KITPRUEBA_TOKEN: .*Vuelve a darlas con la 97' }
            }
            finally { Remove-Item Env:\KITPRUEBA_CFG, Env:\KITPRUEBA_TOKEN -ErrorAction SilentlyContinue }
        }

        It "sin ninguna, ni pone ni dice nada" {
            @(Use-PhpVariablesDelProyecto -Proyecto (Join-Path $RaizTmp 'otro')).Count | Should Be 0
            Assert-MockCalled Write-Host -Scope It -Times 0 -Exactly
        }
    }

    It "el comando: guarda, ensena (la clave, sin su valor), lista y quita; en el %LOCALAPPDATA% que le toca" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Set-PhpVariables.ps1'
        $p = Join-Path $RaizTmp 'vars-cmd'
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        $lad = Join-Path $RaizTmp 'vars-lad'
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = $lad
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Nombre APP_CONFIG -Valor 'C:\no\existe.json' 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $o | Should Match 'APP_CONFIG guardada\.'
            $o | Should Match 'Esa ruta no existe'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Nombre DB_PASSWORD -Valor 'nadie-la-ve' 2>&1 | Out-String
            $o | Should Match 'DB_PASSWORD guardada, cifrada'
            $o | Should Match 'APP_CONFIG  = C:\\no\\existe\.json'
            $o | Should Match 'DB_PASSWORD = \(cifrada; no se ensena\)'
            $o | Should Not Match 'nadie-la-ve'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Lista 2>&1 | Out-String
            $o | Should Match ([regex]::Escape("$($p): APP_CONFIG, DB_PASSWORD (cifrada)"))
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Nombre 'MAL-NOMBRE' -Valor x 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match "'MAL-NOMBRE' no vale como nombre"
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Quitar 2>&1 | Out-String
            $o | Should Match 'Quitadas: APP_CONFIG, DB_PASSWORD\.'
            Test-Path -LiteralPath (Join-Path $lad 'CriisDevKit\php-variables.txt') | Should Be $false
            # Desde un archivo: el JSON de la config, con su clave dentro, cifrado.
            $cfg = Join-Path $RaizTmp 'vars-cfg.json'
            [IO.File]::WriteAllText($cfg, "{`r`n  `"db`": { `"host`": `"servidor`", `"password`": `"nadie-la-ve`" }`r`n}`r`n")
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Nombre APP_CONFIG -DesdeArchivo $cfg 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $n = '{"db":{"host":"servidor","password":"nadie-la-ve"}}'.Length
            $o | Should Match ([regex]::Escape("APP_CONFIG guardada desde $cfg ($n caracteres, en una linea), cifrada"))
            $o | Should Not Match 'nadie-la-ve'
            # Uno largo sin claves, recortado al ensenarlo.
            $largo = Join-Path $RaizTmp 'vars-largo.json'
            $lista = '{"lista":[' + ((1..40) -join ',') + ']}'
            [IO.File]::WriteAllText($largo, $lista)
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Nombre APP_LISTA -DesdeArchivo $largo 2>&1 | Out-String
            $o | Should Match ('APP_LISTA\s+= ' + [regex]::Escape($lista.Substring(0, 60)) + '\.\.\. \(' + $lista.Length + ' caracteres\)')
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -DesdeArchivo $largo 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match 'Di que variable'
        }
        finally { $env:LOCALAPPDATA = $antes }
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

Describe "PHP: que Phalcon pide el codigo (83)" {

    # La 4 solo existe para PHP 7.x y la 5 para 8.0 en adelante, y un codigo de una
    # no arranca con la otra: en la 5, Phalcon\Di paso a Phalcon\Di\Di y
    # registerNamespaces a setNamespaces.
    $dir = Join-Path $RaizTmp 'phalcon-mayor'
    function Proyecto { param([string]$Nombre, [hashtable]$Archivos)
        $p = Join-Path $dir $Nombre
        foreach ($k in $Archivos.Keys) {
            $f = Join-Path $p $k
            New-Item -ItemType Directory -Path (Split-Path -Parent $f) -Force | Out-Null
            [IO.File]::WriteAllText($f, $Archivos[$k])
        }
        return $p
    }
    $cuatro = "<?php`r`nnamespace App;`r`nuse Phalcon\Mvc\Micro\Collection;`r`nclass Module {`r`n  public function registerLoader(`$loader) {`r`n    `$loader->registerNamespaces(['App' => __DIR__], true);`r`n  }`r`n  public function registerServices() {`r`n    `$di = \Phalcon\DI::getDefault();`r`n  }`r`n}`r`n"
    $cinco = "<?php`r`nnamespace App;`r`nuse Phalcon\DI\DI;`r`nclass Module {`r`n  public function registerLoader(`$loader) {`r`n    `$loader->setNamespaces(['App' => __DIR__], true);`r`n  }`r`n}`r`n"

    It "un codigo de Phalcon 4 (\Phalcon\DI::getDefault, registerNamespaces) y uno de Phalcon 5 (Phalcon\Di\Di, setNamespaces)" {
        $r = Get-PhpPhalconQuePide -Carpeta (Proyecto 'cuatro' @{ 'Module.php' = $cuatro })
        "$($r.Mayor)|$(@($r.Pistas) -join ';')|$($r.Conflicto)" | Should Be '4|Module.php:6 ->registerNamespaces|'
        $r = Get-PhpPhalconQuePide -Carpeta (Proyecto 'cinco' @{ 'Module.php' = $cinco })
        "$($r.Mayor)|$(@($r.Pistas) -join ';')|$($r.Conflicto)" | Should Be '5|Module.php:3 Phalcon\DI\DI|'
        # Cada pista sola tambien vale.
        foreach ($c in @(
            @{ T = 'use Phalcon\Di;'; M = 4 }, @{ T = '$v = \Phalcon\Version::get();'; M = 4 }, @{ T = 'new \Phalcon\Escaper();'; M = 4 }
            @{ T = 'new \Phalcon\Autoload\Loader();'; M = 5 }, @{ T = 'use Phalcon\Support\Version;'; M = 5 }, @{ T = 'new \Phalcon\Html\Escaper();'; M = 5 }
            @{ T = 'use Phalcon\Di\FactoryDefault;'; M = '' })) {
            $p = Proyecto ('una-' + [Guid]::NewGuid().ToString('N').Substring(0, 6)) @{ 'a.php' = "<?php`r`n$($c.T)`r`n" }
            "$($c.T)=$((Get-PhpPhalconQuePide -Carpeta $p).Mayor)" | Should Be "$($c.T)=$($c.M)"
        }
    }

    It "lo comentado no cuenta; si el codigo mezcla las dos, no se decide y se dice" {
        $comentado = $cinco + "// `$di = \Phalcon\DI::getDefault();`r`n/*`r`n * Antes: `$loader->registerNamespaces(`$x);`r`n */`r`n# \Phalcon\Version::get();`r`n"
        $r = Get-PhpPhalconQuePide -Carpeta (Proyecto 'comentado' @{ 'Module.php' = $comentado })
        "$($r.Mayor)|$($r.Conflicto)" | Should Be '5|'
        $r = Get-PhpPhalconQuePide -Carpeta (Proyecto 'mezcla' @{ 'Module.php' = $cinco; 'viejo\Otro.php' = $cuatro })
        $r.Mayor | Should BeNullOrEmpty
        $r.Conflicto | Should Match '^su codigo tiene cosas de Phalcon 4 \(viejo\\Otro\.php:6 ->registerNamespaces\) y de Phalcon 5 \(Module\.php:3 Phalcon\\DI\\DI\)$'
    }

    It "sin pistas en el codigo, lo que acepten su composer.json y su composer.lock (ext-phalcon), si es solo una" {
        $r = Get-PhpPhalconQuePide -Carpeta (Proyecto 'json4' @{ 'composer.json' = '{"require":{"ext-phalcon":"^4.0"}}' })
        "$($r.Mayor)|$(@($r.Pistas) -join ';')" | Should Be "4|composer.json pide ext-phalcon '^4.0'"
        $lock = '{"packages":[{"name":"vendor/marco","require":{"ext-phalcon":"~5.0","php":">=8.0"}}]}'
        (Get-PhpPhalconQuePide -Carpeta (Proyecto 'lock5' @{ 'composer.lock' = $lock })).Mayor | Should Be 5
        # ">4.0" (el de phalcon/devtools) vale para las dos: no decide.
        (Get-PhpPhalconQuePide -Carpeta (Proyecto 'mayor' @{ 'composer.json' = '{"require-dev":{"ext-phalcon":">4.0"}}' })).Mayor | Should BeNullOrEmpty
        (Get-PhpPhalconQuePide -Carpeta (Proyecto 'nada' @{ 'composer.json' = '{}' })).Mayor | Should BeNullOrEmpty
    }

    It "si una dependencia no acepta la del codigo, lo dice" {
        $lock = '{"packages":[{"name":"vendor/marco","require":{"ext-phalcon":"^5.0"}},{"name":"phalcon/devtools","require":{"ext-phalcon":">4.0"}}]}'
        $r = Get-PhpPhalconQuePide -Carpeta (Proyecto 'choca' @{ 'Module.php' = $cuatro; 'composer.lock' = $lock })
        "$($r.Mayor)|$($r.Conflicto)" | Should Be "4|su codigo es de Phalcon 4, y vendor/marco pide ext-phalcon '^5.0'"
        @($r.Restricciones).Count | Should Be 2
    }

    It "la 83 lo recibe solo si el proyecto necesita Phalcon; el composer.lock da la restriccion de cada extension" {
        # (No "con": en Windows es un nombre reservado, la consola.)
        (Get-PhpProyectoNecesita -Carpeta (Proyecto 'con-phalcon' @{ 'Module.php' = $cuatro })).Phalcon.Mayor | Should Be 4
        $null -eq (Get-PhpProyectoNecesita -Carpeta (Proyecto 'sin' @{ 'a.php' = "<?php`r`n`$x = new PDO('pgsql:host=x');`r`n" })).Phalcon | Should Be $true
        (@((Get-ComposerLockRequisitos -Json '{"packages":[{"name":"a/b","require":{"ext-gd":"*","ext-phalcon":"^4.0"}}]}').Extensiones) | ForEach-Object { "$($_.Nombre)=$($_.Restriccion)" }) -join ',' | Should Be 'gd=*,phalcon=^4.0'
    }

    It "la 83: lo dice, es un problema si el PHP no vale para esa Phalcon (o tiene la otra), y -Arreglar baja la suya" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpCheck.ps1') -Raw
        $t | Should Match '\$encaja = if \(\$phalcon\.Mayor -eq 4\) \{ \$lineaPhp -lt \[version\]''8\.0'' \} else \{ \$lineaPhp -ge \[version\]''8\.0'' \}'
        $t | Should Match '(?s)if \(-not \$encaja\) \{\s+\$problemas\+\+'
        $t | Should Match '(?s)-notmatch "\^\$\(\$phalcon\.Mayor\)\\\."\) \{\s+\$problemas\+\+'
        $t | Should Match "\`$acotar\.Maxima = \[version\]'4\.9999'"
        $t | Should Match "\`$acotar\.Minima = \[version\]'5\.0'"
        $t | Should Match 'Install-PhpExtension -PhpPath \$elegido\.FullName -Nombre \$n @acotar'
    }
}

Describe "PHP: lo comentado no cuenta, y 'dblib:' (83)" {

    $dir = Join-Path $RaizTmp 'comentado-dblib'
    function Proyecto { param([string]$Nombre, [hashtable]$Archivos)
        $p = Join-Path $dir $Nombre
        foreach ($k in $Archivos.Keys) {
            $f = Join-Path $p $k
            New-Item -ItemType Directory -Path (Split-Path -Parent $f) -Force | Out-Null
            [IO.File]::WriteAllText($f, $Archivos[$k])
        }
        return $p
    }

    It "una linea comentada: //, #, * (dentro de un /** */) y /*; lo que va detras de codigo, no" {
        $t = "<?php`r`n// a`r`n  # b`r`n * c`r`n/* d`r`n`$x = 1; // e`r`nf"
        foreach ($c in @(@{ S = 'a'; C = $true }, @{ S = 'b'; C = $true }, @{ S = 'c'; C = $true }, @{ S = 'd'; C = $true }, @{ S = '$x'; C = $false }, @{ S = 'e'; C = $false }, @{ S = 'f'; C = $false }, @{ S = '<?php'; C = $false })) {
            "$($c.S)=$(Test-PhpLineaComentada -Texto $t -Indice $t.IndexOf($c.S))" | Should Be "$($c.S)=$($c.C)"
        }
    }

    It "lo comentado no es lo que usa el proyecto: se busca la siguiente que no lo este" {
        $codigo = "<?php`r`n// `$a = new PDO('pgsql:host=x');`r`n/*`r`n * new PDO('mysql:host=x');`r`n */`r`n`$b = new PDO('sqlite:x.db');`r`n# new SoapClient('x');`r`n`$c = new SoapClient('y');`r`n"
        (@(Get-PhpExtensionesDelCodigo -Carpeta (Proyecto 'coment' @{ 'a.php' = $codigo })) | ForEach-Object { "$($_.Nombre):$($_.Linea)" }) -join ' ' | Should Be 'pdo_sqlite:6 soap:8'
    }

    # Como un proyecto de verdad: la de Linux, con la de Windows comentada al lado.
    $modulo = "<?php`r`nclass Module {`r`n  function s() {`r`n    return new \PDO(`"dblib:host=`$host;dbname=`$dbname`",`r`n    //return new \PDO(`"sqlsrv:server=`$host;Database=`$dbname`",`r`n      `$u, `$p);`r`n  }`r`n}`r`n"
    $modelo = "<?php`r`n`$dbc = new \PDO(`r`n    //`"sqlsrv:server={`$config->host};Database={`$config->dbname};`",`r`n    `"dblib:host={`$host}:`$config->port;dbname={`$config->dbname}`",`r`n    `$u, `$p);`r`n// `$x = new PDO(`"dblib:host=viejo`");`r`n`$y = new PDO(`"dblib:host=solo;dbname=x`");`r`n"

    It "dblib: donde esta, si lleva puerto, y la de sqlsrv comentada que tenga cerca; la comentada no cuenta" {
        $d = @(Get-PhpDblibDelCodigo -Carpeta (Proyecto 'dblib' @{ 'Module.php' = $modulo; 'models\Api.php' = $modelo }))
        ($d | ForEach-Object { "$($_.Archivo):$($_.Linea)|$($_.ConPuerto)|$($_.Comentada)" }) -join ' ; ' |
            Should Be 'Module.php:4|False|Module.php:5 ; models\Api.php:4|True|models\Api.php:3 ; models\Api.php:7|False|'
        # Una de sqlsrv de verdad al lado (otra conexion) no es "la comentada que usar".
        $dos = "<?php`r`n`$a = new PDO(`"sqlsrv:server=otra`");`r`n`$b = new PDO(`"dblib:host=x;dbname=y`");`r`n"
        (@(Get-PhpDblibDelCodigo -Carpeta (Proyecto 'dos' @{ 'a.php' = $dos }))[0]).Comentada | Should BeNullOrEmpty
    }

    It "la 83: dblib cuenta como pdo_sqlsrv (no la sqlsrv comentada), y se lo dice" {
        $n = Get-PhpProyectoNecesita -Carpeta (Proyecto 'necesita' @{ 'Module.php' = $modulo })
        (@($n.Extensiones | Where-Object { $_.Nombre -eq 'pdo_sqlsrv' })[0].Motivos) -join ';' | Should Be 'Module.php:4 (dblib:)'
        @($n.Dblib).Count | Should Be 1
        @((Get-PhpProyectoNecesita -Carpeta (Proyecto 'sin-dblib' @{ 'a.php' = "<?php`r`n`$a = new PDO('sqlsrv:server=x');`r`n" })).Dblib).Count | Should Be 0
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpCheck.ps1') -Raw
        $t | Should Match '(?s)if \(@\(\$nec\.Dblib\)\.Count\) \{\s+\$problemas\+\+'
        $t | Should Match 'ya tiene la de ''sqlsrv:'' comentada en \$\(\$d\.Comentada\)'
        $t | Should Match 'if \(\$d\.ConPuerto\) \{ Write-Host "    Lleva el puerto \(host:puerto\): en ''sqlsrv:'' va con coma, server=host,puerto\."'
    }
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

    It "levantar: solo los que estan listos, cada uno en su ventana con la 84, que se queda abierta si no arranca; sin navegador, salvo la interfaz" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpServicios.ps1') -Raw
        $t | Should Match "(?s)if \(\`$e\.Estado -eq 'listo'\) \{.*?\`$argsServidor = @\('-NoProfile', '-NoExit',.*?Start-Process -FilePath 'powershell\.exe' -ArgumentList \`$argsServidor"
        $t | Should Match "\`$servidor = Join-Path \`$PSScriptRoot 'Start-PhpServer\.ps1'"
        $t | Should Match "if \(-not \`$e\.Interfaz\) \{ \`$argsServidor \+= '-SinNavegador' \}"
    }

    It "la 84 titula su ventana con el puerto y el proyecto (y la deja como estaba)" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpServer.ps1') -Raw
        $t | Should Match '\$Host\.UI\.RawUI\.WindowTitle = "php -S :\$Puerto  \$\(Split-Path -Leaf \$carpeta\)"'
        $t | Should Match 'if \(\$tituloAntes\) \{ try \{ \$Host\.UI\.RawUI\.WindowTitle = \$tituloAntes \}'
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
        $t | Should Match 'if \(\$script:rcInstalar -eq 0 -or \$PermitirVulnerables\) \{ return \}'
        @([regex]::Matches($t, 'Use-ComposerSinBloqueo')).Count | Should Be 2
        $t | Should Match 'if \(\$PermitirVulnerables\) \{ Use-ComposerSinBloqueo \}'
        $t | Should Match '(?s)if \(-not \(Read-SiNoProyecto "  Instalarlas igual, solo en este equipo\? \[s/N\]"\)\) \{.*?return\s+\}\s+Use-ComposerSinBloqueo'
        # Los repositorios que no responden no se usan: no se piden sus credenciales.
        $t | Should Match '\$sinCredenciales = @\(\$privados \| Where-Object \{ -not \$_\.Credencial -and \(Test-ComposerMismaUrl -Url \$_\.Url -Lista \$vivos\) \}\)'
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

Describe "PHP: adaptar el codigo a este equipo (83, -Adaptar y -Deshacer)" {

    $latin = [Text.Encoding]::GetEncoding(28591)
    # Un proyecto de Phalcon 4 con 'dblib:'. Module.php en UTF-8 con BOM, CRLF y una
    # tilde; con comentarios de todas las formas (que no se tocan).
    $modulo = @(
        '<?php'                                                                       # 1
        '// configuraci' + [char]0xF3 + 'n del m' + [char]0xF3 + 'dulo'               # 2
        'use Phalcon\Di;'                                                             # 3
        'use Phalcon\Di\FactoryDefault;'                                              # 4
        'class Module {'                                                              # 5
        '    public function registerLoader($loader) {'                               # 6
        '        // $loader->registerNamespaces(['                                    # 7
        '        $loader->registerNamespaces(['                                       # 8
        '        $di = \Phalcon\DI::getDefault(); // \Phalcon\DI::getDefault() de antes'  # 9
        '        /* \Phalcon\DI::getDefault()'                                        # 10
        '           $loader->registerDirs([]); */ $loader->registerDirs([]);'         # 11
        '        $u = "http://x"; $l2 = new \Phalcon\Loader();'                       # 12
        '    }'                                                                       # 13
        '    function f(\Phalcon\Di $di) { return ''Phalcon\Loader''; }'             # 14
        '    #[Atributo] function g() { return new \Phalcon\Escaper(); }'             # 15
        '    function h() { # \Phalcon\Escaper, en un comentario'                     # 16
        '    }'                                                                       # 17
        '    function conexion($h, $p) { return new PDO('                             # 18
        '        //"sqlsrv:server={$h};Database=x",'                                  # 19
        '        "dblib:host={$h}:{$p};dbname=x",'                                    # 20
        '    ''u'', ''c''); }'                                                        # 21
        '    function otra() { return new PDO("dblib:host=y;dbname=z"); }'            # 22
        '}'                                                                           # 23
    )
    function Proyecto {
        param([string]$Nombre)
        $p = Join-Path $RaizTmp $Nombre
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force }
        New-Item -ItemType Directory -Path (Join-Path $p 'vendor\x') -Force | Out-Null
        $utf8 = [Text.Encoding]::UTF8.GetBytes(($modulo -join "`r`n") + "`r`n")
        [IO.File]::WriteAllBytes((Join-Path $p 'Module.php'), [byte[]](@(0xEF, 0xBB, 0xBF) + $utf8))
        # Dos en una linea; una 'dblib:' comentada (no se toca); y una 'dblib:' en una
        # linea que ademas cambia por Phalcon: no se comenta entera, se deja a mano.
        [IO.File]::WriteAllText((Join-Path $p 'otro.php'), (@(
            '<?php'
            '$di = \Phalcon\DI::getDefault();'
            '$a = \Phalcon\DI::getDefault(); $b = \Phalcon\DI::getDefault();'
            '// $c = new PDO("dblib:host=a;dbname=b");'
            '//$p = new PDO("sqlsrv:server=a;Database=b");'
            '$p = new PDO("dblib:host=a;dbname=b"); $d = \Phalcon\DI::getDefault();'
        ) -join "`n") + "`n")
        [IO.File]::WriteAllText((Join-Path $p 'vendor\x\y.php'), "<?php`n`$di = \Phalcon\DI::getDefault();`n")
        [IO.File]::WriteAllText((Join-Path $p 'composer.json'), '{"name":"yo/app"}')
        return $p
    }

    It "los comentarios: detras de // y de # (no #[, que es un atributo), y /* */ aunque ocupe varias lineas; un // dentro de una cadena, no" {
        $t = Get-PhpComentarios -Lineas @('a; // b', '$u = "http://x"; # c', '#[Attr] x', '/* a', 'b', 'c */ d', 'echo "a', '// sigue en la cadena', '";', 'x = "a\" // b";')
        ($t | ForEach-Object { ($_ | ForEach-Object { "$($_[0])-$($_[1])" }) -join ',' }) -join '|' | Should Be '3-7|17-20||0-4|0-1|0-4||||'
        Test-PhpEnComentario -Tramos $t[0] -Indice 3 | Should Be $true
        Test-PhpEnComentario -Tramos $t[0] -Indice 2 | Should Be $false
    }

    It "que cambia: solo codigo (ni lineas comentadas, ni lo de detras de //, ni /* */), sin vendor; la 'sqlsrv:' comentada por la 'dblib:'" {
        $p = Proyecto 'adaptar-ver'
        $ad = Get-PhpAdaptacion -Carpeta $p -Phalcon -Dblib
        ($ad.Cambios | ForEach-Object { "$($_.Archivo):$($_.Linea) $($_.Despues.Trim())" }) -join "`n" | Should BeExactly (@(
            'Module.php:3 use Phalcon\Di\Di;'
            'Module.php:8 $loader->setNamespaces(['
            'Module.php:9 $di = \Phalcon\Di\Di::getDefault(); // \Phalcon\DI::getDefault() de antes'
            'Module.php:11 $loader->registerDirs([]); */ $loader->setDirectories([]);'
            'Module.php:12 $u = "http://x"; $l2 = new \Phalcon\Autoload\Loader();'
            'Module.php:14 function f(\Phalcon\Di\Di $di) { return ''Phalcon\Autoload\Loader''; }'
            'Module.php:19 "sqlsrv:server={$h};Database=x",'
            'Module.php:20 //"dblib:host={$h}:{$p};dbname=x",'
            'otro.php:2 $di = \Phalcon\Di\Di::getDefault();'
            'otro.php:3 $a = \Phalcon\Di\Di::getDefault(); $b = \Phalcon\Di\Di::getDefault();'
            'otro.php:6 $p = new PDO("dblib:host=a;dbname=b"); $d = \Phalcon\Di\Di::getDefault();') -join "`n")
        # Con su sangria, y el Antes tal cual.
        (@($ad.Cambios | Where-Object { $_.Archivo -eq 'Module.php' -and $_.Linea -in 19, 20 }) | ForEach-Object { "[$($_.Antes)] [$($_.Despues)]" }) -join "`n" |
            Should BeExactly ('[        //"sqlsrv:server={$h};Database=x",] [        "sqlsrv:server={$h};Database=x",]' + "`n" + '[        "dblib:host={$h}:{$p};dbname=x",] [        //"dblib:host={$h}:{$p};dbname=x",]')
        ($ad.AMano | ForEach-Object { "$($_.Archivo):$($_.Linea)" }) -join ',' | Should Be 'Module.php:15,Module.php:22,otro.php:6'
        ($ad.Avisos | ForEach-Object { "$($_.Archivo):$($_.Linea)" }) -join ',' | Should Be 'Module.php:19'
        # Solo lo que se pide (sin Phalcon, la 'dblib:' de otro.php si se cambia).
        (@((Get-PhpAdaptacion -Carpeta $p -Dblib).Cambios | ForEach-Object { "$($_.Archivo):$($_.Linea)" }) -join ',') | Should Be 'Module.php:19,Module.php:20,otro.php:5,otro.php:6'
        @((Get-PhpAdaptacion -Carpeta $p -Phalcon).Cambios | Where-Object { $_.Linea -in 19, 20 }).Count | Should Be 0
        @((Get-PhpAdaptacion -Carpeta $p).Cambios).Count | Should Be 0
        # Para ensenarla, con sus tildes.
        ConvertTo-PhpTextoLegible -Linea ($latin.GetString([IO.File]::ReadAllBytes((Join-Path $p 'Module.php'))).Split("`n")[1].TrimEnd("`r")) | Should BeExactly ('// configuraci' + [char]0xF3 + 'n del m' + [char]0xF3 + 'dulo')
    }

    It "aplicarlo: copia antes (fuera del proyecto), byte a byte (BOM, CRLF, tildes), y no toca un archivo que cambio mientras tanto" {
        $p = Proyecto 'adaptar-aplicar'
        $base = Join-Path $RaizTmp 'adaptar-copias-aplicar'
        $antes = [IO.File]::ReadAllBytes((Join-Path $p 'Module.php'))
        $ad = Get-PhpAdaptacion -Carpeta $p -Phalcon -Dblib
        [IO.File]::WriteAllText((Join-Path $p 'otro.php'), "<?php`n`$di = \Phalcon\DI::getDefault(); // cambiado a mano`n")
        $r = Invoke-PhpAdaptacion -Carpeta $p -Cambios $ad.Cambios -Base $base -Ahora ([datetime]'2026-12-16 10:00:00')
        "$($r.Archivos -join ',') | $($r.NoTocados -join ',')" | Should Be 'Module.php | otro.php'
        $r.Copia | Should Be (Join-Path $base 'adaptar-aplicar-20261216-100000')
        [IO.File]::ReadAllText((Join-Path $p 'otro.php')) | Should Match 'cambiado a mano'
        # La copia es el archivo de antes, tal cual; el manifiesto dice de que proyecto es.
        [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $r.Copia 'Module.php'))) | Should Be ([Convert]::ToBase64String($antes))
        ([IO.File]::ReadAllLines((Join-Path $r.Copia 'adaptacion.txt')))[0] | Should Be "proyecto`t$p"
        $despues = [IO.File]::ReadAllBytes((Join-Path $p 'Module.php'))
        "$($despues[0]) $($despues[1]) $($despues[2])" | Should Be '239 187 191'
        $t = $latin.GetString($despues)
        "$(([regex]::Matches($t, "`r`n")).Count) $(([regex]::Matches($t, "(?<!`r)`n")).Count)" | Should Be '23 0'
        $l = $t.Split("`n")
        $l[1].TrimEnd("`r") | Should BeExactly $latin.GetString([Text.Encoding]::UTF8.GetBytes('// configuraci' + [char]0xF3 + 'n del m' + [char]0xF3 + 'dulo'))
        "$($l[7].Trim()) | $($l[6].Trim())" | Should BeExactly '$loader->setNamespaces([ | // $loader->registerNamespaces(['
    }

    It "deshacerlo: vuelve lo que sigue como lo dejo el kit; lo cambiado despues no se pisa; y no se deshace dos veces" {
        $p = Proyecto 'adaptar-deshacer'
        $base = Join-Path $RaizTmp 'adaptar-copias-deshacer'
        $antes = [IO.File]::ReadAllBytes((Join-Path $p 'Module.php'))
        Get-PhpAdaptacionPendiente -Carpeta $p -Base $base | Should BeNullOrEmpty
        $r = Invoke-PhpAdaptacion -Carpeta $p -Cambios (Get-PhpAdaptacion -Carpeta $p -Phalcon -Dblib).Cambios -Base $base
        (@((Get-PhpAdaptacionPendiente -Carpeta "$p\" -Base $base).Archivos | ForEach-Object { $_.Archivo }) -join ',') | Should Be 'Module.php,otro.php'
        Add-Content -LiteralPath (Join-Path $p 'otro.php') -Value '// y despues, a mano'
        $d = Restore-PhpAdaptacion -Carpeta $p -Base $base
        "$($d.Restaurados -join ',') | $($d.CambiadosDespues -join ',')" | Should Be 'Module.php | otro.php'
        [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $p 'Module.php'))) | Should Be ([Convert]::ToBase64String($antes))
        [IO.File]::ReadAllText((Join-Path $p 'otro.php')) | Should Match 'a mano'
        Test-Path -LiteralPath (Join-Path $r.Copia 'adaptacion-deshecha.txt') | Should Be $true
        Restore-PhpAdaptacion -Carpeta $p -Base $base | Should BeNullOrEmpty
        Get-PhpAdaptacionPendiente -Carpeta $p -Base $base | Should BeNullOrEmpty
    }

    It "se guardan las ultimas copias, no todas" {
        $p = Proyecto 'adaptar-podar'
        $base = Join-Path $RaizTmp 'adaptar-copias-podar'
        $c = @([PSCustomObject]@{ Archivo = 'otro.php'; Linea = 2; Antes = '$di = \Phalcon\DI::getDefault();'; Despues = '$di = 1;' })
        [void](Invoke-PhpAdaptacion -Carpeta $p -Cambios $c -Base $base -MaxCopias 1 -Ahora ([datetime]'2026-12-16 10:00:00'))
        Start-Sleep -Milliseconds 50
        [IO.File]::WriteAllText((Join-Path $p 'otro.php'), "<?php`n`$di = \Phalcon\DI::getDefault();`n")
        [void](Invoke-PhpAdaptacion -Carpeta $p -Cambios $c -Base $base -MaxCopias 1 -Ahora ([datetime]'2026-12-16 11:00:00'))
        (@(Get-ChildItem -LiteralPath $base -Name) -join ',') | Should Be 'adaptar-podar-20261216-110000'
    }

    It "la 83: deshacer sin PHP; adaptar antes de revisar (y revisar lo adaptado), preguntando salvo -Adaptar, y php -l despues" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpCheck.ps1') -Raw
        $t.IndexOf('Restore-PhpAdaptacion -Carpeta $carpeta') | Should BeLessThan $t.IndexOf('Select-KitPhp -Version')
        $i = $t.IndexOf('$ad = Get-PhpAdaptacion -Carpeta $carpeta')
        "$($i -gt $t.IndexOf('$problemas = 0')) $($i -lt $t.IndexOf('# La version de PHP que pide el proyecto'))" | Should Be 'True True'
        $t | Should Match '\(\$Adaptar -or \(Read-SiNoCheck "  Aplicar los \$n cambios\?'
        $t | Should Match '(?s)Invoke-PhpAdaptacion -Carpeta \$carpeta -Cambios \$ad\.Cambios.*?Invoke-PhpLint -Php \$exe.*?\$nec = Get-PhpProyectoNecesita -Carpeta \$carpeta'
        # Phalcon solo si su codigo es de la 4 y este PHP es 8.x; dblib siempre.
        $t | Should Match "\(\`$nec\.Phalcon\.Mayor -eq 4 -or \`$nec\.Phalcon\.Conflicto\) -and \`$lineaPhp -ge \[version\]'8\.0'"
    }

    It "el comando: -Deshacer sin nada que deshacer lo dice (en el %LOCALAPPDATA% que le toca)" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $p = Proyecto 'adaptar-comando'
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = Join-Path $RaizTmp 'adaptar-lad'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-PhpCheck.ps1') -Path $p -Deshacer 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $o | Should Match 'No hay nada que deshacer'
        }
        finally { $env:LOCALAPPDATA = $antes }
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

    It "lo que pide un composer.json: vendor/nombre de require y require-dev, sin php ni ext-*" {
        (Get-ComposerPaquetesPedidos -Json '{"require":{"php":">=8","ext-json":"*","casa/marco":"^2"},"require-dev":{"pub/log":"^1","casa/marco":"*"},"autoload":{"psr-4":{"":"src/"}}}') -join ',' | Should Be 'casa/marco,pub/log'
        @(Get-ComposerPaquetesPedidos -Json '{ roto').Count | Should Be 0
    }

    It "el comando: prueba cada uno y dice por que no responde; sin repositorios privados, nada (y en el %LOCALAPPDATA% que le toca)" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Set-ComposerAuth.ps1'
        $p = Join-Path $RaizTmp 'probar-proy'
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        $srv = ServidorFalso -Rutas @{ '/r/packages.json' = '200|{}' }
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = Join-Path $RaizTmp 'probar-lad'
            [IO.File]::WriteAllText((Join-Path $p 'composer.json'), "{`"repositories`":[{`"type`":`"composer`",`"url`":`"http://127.0.0.1:$($srv.Puerto)/r/`"},{`"type`":`"composer`",`"url`":`"https://127.0.0.1:1/x/`"}]}")
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Probar 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match "(?s)127\.0\.0\.1:$($srv.Puerto) \(composer\).*?responde: si \(HTTP 200\).*?credenciales: no las pide"
            $o | Should Match '(?s)127\.0\.0\.1:1 \(composer\).*?responde: NO\. no acepta la conexion'
            [IO.File]::WriteAllText((Join-Path $p 'composer.json'), '{"require":{"php":">=8"}}')
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Probar 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $o | Should Match 'no usa repositorios privados: nada que probar'
        }
        finally { $env:LOCALAPPDATA = $antes; Parar $srv }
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
        "$($prueba -gt 0) $($prueba -lt $t.IndexOf('if (-not $SinCopia -and ($Copia -or $muertos.Count))'))" | Should Be 'True True'
        $t | Should Match 'ConvertTo-ComposerJsonConCopia -Json \$textoJson -Plan \$plan -Vivos \$vivos'
        $t | Should Match '(?s)if \(-not \$temporal -and \$muertos\.Count\) \{\s+\$sin = ConvertTo-ComposerJsonSinMuertos -Json .*?-Muertos \$muertos'
        $t.IndexOf('$sin = ConvertTo-ComposerJsonSinMuertos') | Should BeLessThan $t.IndexOf('$instalar = {')
    }

    It "la 83: los que no responden, o con credenciales que no valen, cuentan como problema; con vendor\ ya instalado, solo se avisa" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpCheck.ps1') -Raw
        $t | Should Match "\`$conVendor = Test-Path -LiteralPath \(Join-Path \`$carpeta 'vendor\\autoload\.php'\) -PathType Leaf"
        $t | Should Match '(?s)if \(\$e -and \$e\.Muerto\) \{\s+\$hayMuertos = \$true\s+if \(-not \$conVendor\) \{ \$problemas\+\+ \}'
        $t | Should Match "(?s)if \(\`$e -and \`$e\.Prueba\.Credenciales -eq 'no-valen'\) \{\s+if \(-not \`$conVendor\) \{ \`$problemas\+\+ \}"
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

    It "la 99: el servidor de las demas se pregunta la primera vez (o con -CambiarServidor) y se recuerda; -Desapuntar deshace todas las veces" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpServicios.ps1') -Raw
        $t | Should Match 'if \(\$dicho -and -not \$CambiarServidor\) \{ if \(\$dicho -ne \$h\.Host\) \{ \$servidoresNuevos\[\$h\.Host\] = \$dicho \}; continue \}'
        $t | Should Match 'Set-PhpInterfazServidorGuardado -Interfaz \$i\.Proyecto -Viejo \$h\.Host -Nuevo \$r'
        $t | Should Match 'Get-PhpInterfazCambios -Carpeta \$i\.Proyecto -Servicios \$locales -Servidores \$servidoresNuevos'
        $t | Should Match 'while \(\$vueltas -lt 20 -and \(\$d = Restore-PhpAdaptacion -Carpeta \$i\.Proyecto\)\)'
    }

    It "la 99: al levantar, lo que cambia en la interfaz se ensena y se pregunta (salvo -Apuntar); -Desapuntar lo deja como estaba; la interfaz, en el navegador" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpServicios.ps1') -Raw
        $t.IndexOf('Get-PhpInterfazCambios -Carpeta $i.Proyecto -Servicios $locales') | Should BeLessThan $t.IndexOf("Start-Process -FilePath 'powershell.exe'")
        $t | Should Match '(?s)if \(\$Apuntar -or \(Read-SiNoServicios .*?\)\) \{\s+\$res = Invoke-PhpAdaptacion -Carpeta \$i\.Proyecto -Cambios \$cambios'
        $t | Should Match '(?s)if \(\$Desapuntar\) \{.*?Restore-PhpAdaptacion -Carpeta \$i\.Proyecto'
        $t | Should Match "foreach \(\`$e in @\(\`$plan \| Where-Object \{ -not \`$_\.Interfaz \}\)\) \{ \`$locales\[\[int\]\`$e\.Puerto\] = Split-Path -Leaf \`$e\.Proyecto \}"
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

Describe "PHP: las conexiones a base de datos de un proyecto, en su config.json (97, b)" {

    $config = (@(
        '{'
        '    "db": {'
        '        "host": "",'
        '        "port": 5432,'
        '        "dbname": "base",'
        '        "username": "u}x",'
        '        "password": "la-de-antes"'
        '    },'
        '    "bodega": { "dbname": "", "username": "", "password": "" },'
        '    "auth": "con } y { dentro",'
        '    "otra": { "url": "y" }'
        '}') -join "`r`n") + "`r`n"
    # $Texto sin [string]: asi $null es "sin config.json" (con [string] seria '').
    function Proyecto { param([string]$Nombre, $Texto)
        $p = Join-Path $RaizTmp $Nombre
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force }
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        if ($null -ne $Texto) { [IO.File]::WriteAllText((Join-Path $p 'config.json'), $Texto) }
        [IO.File]::WriteAllText((Join-Path $p 'Module.php'), "<?php`n`$a = `$config->db; `$b = `$di->get('config')->nuevo; `$c = `$config->host; `$d = `$di->get('config')->auth;`n")
        return $p
    }

    It "cuales son: las secciones con dbname, username o password (sus campos, en su orden, y los vacios); y las que lee su codigo y no estan" {
        $p = Proyecto 'conexiones-ver' $config
        $c = Get-PhpConexionesDelProyecto -Proyecto $p
        ($c.Secciones | ForEach-Object { "$($_.Nombre)[$($_.Campos -join ',')] vacios[$($_.Vacios -join ',')]" }) -join ' | ' | Should Be 'db[host,port,dbname,username,password] vacios[host] | bodega[dbname,username,password] vacios[dbname,username,password]'
        $c.Secciones[0].Valores['port'] | Should Be '5432'
        ($c.Faltan -join ',') | Should Be 'nuevo'
        (Get-PhpConexionesDelProyecto -Proyecto (Proyecto 'conexiones-sin' $null)).Error | Should Be 'no tiene config.json'
        (Get-PhpConexionesDelProyecto -Proyecto (Proyecto 'conexiones-rota' '{ roto')).Error | Should Be 'su config.json no es JSON valido'
        $v = Get-PhpConexionesDelProyecto -Proyecto (Proyecto 'conexiones-vacio' '')
        "$($v.Error)|$(@($v.Secciones).Count)|$($v.Faltan -join ',')" | Should Be '|0|db,nuevo,auth'
    }

    It "lo contestado se recuerda por proyecto; la clave, cifrada (no esta en el archivo)" {
        $a = Join-Path $RaizTmp 'conexiones-guardadas.txt'
        Remove-Item -LiteralPath $a -Force -ErrorAction SilentlyContinue
        Set-PhpConexionGuardada -Proyecto 'C:\p\' -Seccion 'db' -Campo 'host' -Valor '10.1.1.1' -Archivo $a
        Set-PhpConexionGuardada -Proyecto 'C:\p' -Seccion 'db' -Campo 'password' -Valor 'nadie-la-ve' -Archivo $a
        Set-PhpConexionGuardada -Proyecto 'C:\p' -Seccion 'db' -Campo 'host' -Valor '10.2.2.2' -Archivo $a
        Set-PhpConexionGuardada -Proyecto 'C:\otro' -Seccion 'db' -Campo 'host' -Valor 'x' -Archivo $a
        $g = Get-PhpConexionesGuardadas -Proyecto 'C:\p' -Archivo $a
        "$($g['db|host']) $($g['db|password']) $($g.Count)" | Should Be '10.2.2.2 nadie-la-ve 2'
        [IO.File]::ReadAllText($a) | Should Not Match 'nadie-la-ve'
        { Set-PhpConexionGuardada -Proyecto 'C:\p' -Seccion 'db' -Campo 'host' -Valor "a`tb" -Archivo $a } | Should Throw
    }

    It "escribirlas: en su sitio si todo esta (lo demas igual; un numero sigue siendo numero; la clave con comillas, escapada); si falta una seccion, se reescribe ordenado" {
        $r = Get-PhpConfigConConexiones -Texto $config -Valores @{ db = [ordered]@{ host = '10.1.1.1'; port = '5433'; password = 'a"b\c' }; bodega = [ordered]@{ dbname = 'bod' } }
        $r.Reescrito | Should Be $false
        $antes = $config -split "`r`n"; $despues = $r.Texto -split "`r`n"
        (@(0..($antes.Count - 1) | Where-Object { $antes[$_] -cne $despues[$_] }) -join ',') | Should Be '2,3,6,8'
        "$($despues[2].Trim()) $($despues[3].Trim()) $($despues[6].Trim())" | Should BeExactly '"host": "10.1.1.1", "port": 5433, "password": "a\"b\\c"'
        $o = ConvertFrom-PhpJson -Texto $r.Texto
        "$($o['db']['password'])|$($o['bodega']['dbname'])|$($o['auth'])" | Should BeExactly 'a"b\c|bod|con } y { dentro'
        $r = Get-PhpConfigConConexiones -Texto $config -Valores @{ nuevo = [ordered]@{ host = 'h'; dbname = 'n' } }
        $r.Reescrito | Should Be $true
        $o = ConvertFrom-PhpJson -Texto $r.Texto
        "$($o['nuevo']['host'])|$($o['nuevo']['dbname'])|$($o['db']['dbname'])|$($o['otra']['url'])" | Should Be 'h|n|base|y'
        (Get-PhpConfigConConexiones -Texto '' -Valores @{ db = [ordered]@{ host = 'h' } }).Texto | Should Match '(?s)^\{\r\n    "db": \{\r\n        "host": "h"\r\n    \}\r\n\}'
    }

    It "con copia (y su BOM, si lo tenia); se deshace como lo de la 83" {
        $p = Proyecto 'conexiones-copia' $config
        [IO.File]::WriteAllBytes((Join-Path $p 'config.json'), [byte[]](@(0xEF, 0xBB, 0xBF) + [Text.Encoding]::UTF8.GetBytes($config)))
        $antes = [IO.File]::ReadAllBytes((Join-Path $p 'config.json'))
        $base = Join-Path $RaizTmp 'conexiones-copias-prueba'
        [void](Invoke-PhpArchivoConCopia -Carpeta $p -Archivo 'config.json' -Texto ($config.Replace('"host": ""', '"host": "h"')) -Base $base -ConBom)
        $b = [IO.File]::ReadAllBytes((Join-Path $p 'config.json'))
        "$($b[0]) $($b[1]) $($b[2])" | Should Be '239 187 191'
        [Text.Encoding]::UTF8.GetString($b) | Should Match '"host": "h"'
        (Restore-PhpAdaptacion -Carpeta $p -Base $base).Restaurados -join ',' | Should Be 'config.json'
        [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $p 'config.json'))) | Should Be ([Convert]::ToBase64String($antes))
    }

    It "el comando: sin nadie delante no escribe nada (ni ensena la clave); deshacer sin copias, nada; la 99 avisa de lo que falta" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Set-PhpVariables.ps1'
        $p = Proyecto 'conexiones-cmd' $config
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = Join-Path $RaizTmp 'conexiones-lad'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Conexiones 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $o | Should Match "Conexion 'db'"
            $o | Should Match 'nada que escribir'
            $o | Should Not Match 'la-de-antes'
            [IO.File]::ReadAllText((Join-Path $p 'config.json')) | Should BeExactly $config
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Conexiones -Deshacer 2>&1 | Out-String
            $o | Should Match 'nada que deshacer'
        }
        finally { $env:LOCALAPPDATA = $antes }
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpServicios.ps1') -Raw
        $t | Should Match '(?s)foreach \(\$e in @\(\$plan \| Where-Object \{ -not \$_\.Interfaz -and \$_\.Estado -ne ''no-existe'' \}\)\) \{\s+\$con = Get-PhpConexionesDelProyecto -Proyecto \$e\.Proyecto'
    }
}

# Como en las demas pruebas: la carpeta temporal se va al terminar. Sin esto se
# quedaba en %TEMP% una por ejecucion (250 en ocho meses, con las mutaciones).
Remove-Item -LiteralPath $RaizTmp -Recurse -Force -ErrorAction SilentlyContinue
