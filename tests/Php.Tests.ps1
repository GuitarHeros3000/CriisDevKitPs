#Requires -Version 5.1
<#
    Pruebas de lib\Php.ps1: instalar PHP. Elegir la build de PHP y el Composer del
    indice, el php.ini (extensiones y la CA de la empresa), actualizar, Xdebug, las
    extensiones que no vienen con PHP (95), el Doctor, llevar PHP y MariaDB a otra
    maquina (43 y 44), que PHP usa cada comando y lo que el menu recuerda.

    Sin red: indices fabricados con la forma de los de verdad
    (windows.php.net/releases.json y getcomposer.org/versions).

    Las demas de PHP, en los otros tests\Php*.Tests.ps1 (partidas por temas: con
    Run-Tests -Paralelo cada una va en su proceso); lo que comparten, en
    tests\Php.Comun.ps1.
#>

$RaizTmp = Join-Path ([IO.Path]::GetTempPath()) ("php-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $RaizTmp -Force | Out-Null
. (Join-Path $PSScriptRoot "Php.Comun.ps1")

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

    # Hay librerias que solo funcionan con una version (Phalcon 5.9.3, y no con la
    # mas nueva): se fija por proyecto, como la linea de PHP (96).
    It "la version de una extension, fijada por proyecto: por carpeta (sin la barra final ni mayusculas), se sustituye y se suelta; lo que no vale, no" {
        $a = Join-Path $RaizTmp 'ext-fijadas.txt'; Remove-Item -LiteralPath $a -Force -ErrorAction SilentlyContinue
        Set-PhpExtensionFijada -Proyecto 'C:\p\api\' -Nombre 'Phalcon' -Version '5.9.3' -Archivo $a
        Set-PhpExtensionFijada -Proyecto 'C:\p\api' -Nombre 'redis' -Version '6.0.2' -Archivo $a
        Set-PhpExtensionFijada -Proyecto 'C:\P\API' -Nombre 'phalcon' -Version '5.8.0' -Archivo $a
        Set-PhpExtensionFijada -Proyecto 'C:\p\otra' -Nombre 'phalcon' -Version '5.9.3' -Archivo $a
        $f = Get-PhpExtensionesFijadas -Proyecto 'c:\p\api' -Archivo $a
        (@($f.Keys | ForEach-Object { "$_ $($f[$_])" }) -join ',') | Should Be 'redis 6.0.2,phalcon 5.8.0'
        Set-PhpExtensionFijada -Proyecto 'C:\p\api' -Nombre 'redis' -Quitar -Archivo $a
        (@((Get-PhpExtensionesFijadas -Proyecto 'C:\p\api' -Archivo $a).Keys) -join ',') | Should Be 'phalcon'
        { Set-PhpExtensionFijada -Proyecto 'C:\p' -Nombre 'php-cs' -Version '1.0' -Archivo $a } | Should Throw
        { Set-PhpExtensionFijada -Proyecto 'C:\p' -Nombre 'phalcon' -Version 'cinco' -Archivo $a } | Should Throw
        Set-PhpExtensionFijada -Proyecto 'C:\p\api' -Nombre 'phalcon' -Quitar -Archivo $a
        Set-PhpExtensionFijada -Proyecto 'C:\p\otra' -Nombre 'phalcon' -Quitar -Archivo $a
        Test-Path -LiteralPath $a | Should Be $false
    }

    It "la 83 compara lo fijado con lo que carga su PHP: la misma, bien; otra o ninguna, no" {
        $a = Join-Path $RaizTmp 'ext-fijadas-estado.txt'; Remove-Item -LiteralPath $a -Force -ErrorAction SilentlyContinue
        foreach ($x in @(@('phalcon', '5.9.3'), @('redis', '6.0.2'), @('apcu', '5.1.23'))) { Set-PhpExtensionFijada -Proyecto 'C:\p\api' -Nombre $x[0] -Version $x[1] -Archivo $a }
        $carga = { param($php, $n) switch ($n) { 'phalcon' { [PSCustomObject]@{ Cargada = $true; Version = '5.24.1' } } 'redis' { [PSCustomObject]@{ Cargada = $true; Version = '6.0.2' } } default { [PSCustomObject]@{ Cargada = $false; Version = $null } } } }
        (@(Get-PhpExtensionesFijadasEstado -Proyecto 'C:\p\api' -PhpPath 'C:\php' -Archivo $a -Carga $carga) | ForEach-Object { "$($_.Nombre) $($_.Fijada) [$($_.Tiene)] $($_.Bien)" }) -join ' | ' |
            Should Be 'phalcon 5.9.3 [5.24.1] False | redis 6.0.2 [6.0.2] True | apcu 5.1.23 [] False'
        @(Get-PhpExtensionesFijadasEstado -Proyecto 'C:\p\otra' -PhpPath 'C:\php' -Archivo $a -Carga $carga).Count | Should Be 0
        $c = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpCheck.ps1') -Raw
        $c | Should Match 'if \(\$fijadasProyecto\.Contains\(\$n\)\) \{ \$acotar\.Version = \$fijadasProyecto\[\$n\] \}'
        $c | Should Match '\$fijadas = @\(Get-PhpExtensionesFijadasEstado -Proyecto \$carpeta -PhpPath \$elegido\.FullName\)'
        $c | Should Match 'Install-PhpExtension -PhpPath \$elegido\.FullName -Nombre \$x\.Nombre -Version \$x\.Fijada'
    }

    It "el comando: -Path -Lista dice las fijadas y -Soltar las suelta, sin tocar su PHP (en el %LOCALAPPDATA% que le toca); con -Path y -Version, la fija despues de ponerla" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Setup-PhpExtension.ps1'
        $p = Join-Path $RaizTmp 'ext-proyecto'; New-Item -ItemType Directory -Path $p -Force | Out-Null
        $lad = Join-Path $RaizTmp 'ext-lad'
        Set-PhpExtensionFijada -Proyecto $p -Nombre 'phalcon' -Version '5.9.3' -Archivo (Join-Path $lad 'CriisDevKit\php-extensiones.txt')
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = $lad
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Lista 2>&1 | Out-String
            $o | Should Match 'Fijadas para ext-proyecto: phalcon 5\.9\.3'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Nombre phalcon -Path $p -Soltar 2>&1 | Out-String
            $o | Should Match 'phalcon ya no esta fijada para ext-proyecto'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Nombre phalcon -Path $p -Soltar 2>&1 | Out-String
            $o | Should Match 'no estaba fijada'
        }
        finally { $env:LOCALAPPDATA = $antes }
        $t = Get-Content -LiteralPath $s -Raw
        $t.IndexOf('Set-PhpExtensionFijada -Proyecto $carpeta -Nombre $Nombre -Version $Version') | Should BeGreaterThan $t.IndexOf('if (-not $r.Ok)')
        $t | Should Match 'if \(\$carpeta -and \$Version\) \{\s+Set-PhpExtensionFijada -Proyecto \$carpeta -Nombre \$Nombre -Version \$Version'
        $t | Should Match '\$sel = Select-KitPhp -Version \$PhpVersion -Proyecto \$carpeta'
        $t | Should Match 'if \(-not \$Version -and \$fijada -and -not \$Quitar\) \{ \$Version = \$fijada'
    }

    # La ultima: lo que deja se puede borrar. Con la DLL de prueba cargada en
    # este proceso no se podia, y la temporal se quedaba en %TEMP%.
    It "lo que deja se puede borrar: ninguna DLL de prueba queda cargada" {
        Remove-Item -LiteralPath $w -Recurse -Force -ErrorAction SilentlyContinue
        Test-Path -LiteralPath $w | Should Be $false
    }
}

# Como en las demas pruebas: la carpeta temporal se va al terminar. Sin esto se
# quedaba en %TEMP% una por ejecucion (250 en ocho meses, con las mutaciones).
Remove-Item -LiteralPath $RaizTmp -Recurse -Force -ErrorAction SilentlyContinue
