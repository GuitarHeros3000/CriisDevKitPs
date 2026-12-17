#Requires -Version 5.1
<#
    MariaDB portable, sin admin, para los proyectos PHP (opciones 93 y 94).

    Los programas van en la carpeta de trabajo (MariaDB\mariadb-12.3), como PHP.
    Los DATOS no: van en %LOCALAPPDATA%\CriisDevKit\mariadb-datos. La carpeta de
    trabajo puede estar en OneDrive, y una base de datos abierta que se
    sincroniza se corrompe. Tampoco hay servicio de Windows (eso pide admin): el
    servidor se arranca y se para a mano, y solo escucha en 127.0.0.1, asi que
    no salta el aviso del firewall ni se ve desde la red.

    La clave de root se genera al preparar los datos y se guarda, con el
    puerto, en un archivo de cliente (cliente.cnf) en la carpeta de los datos:
    los programas de MariaDB la leen de ahi (--defaults-extra-file) y nunca va
    en la linea de comandos, que ve cualquier proceso.

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

# $MariaDbRoot y $MariaDbDatos, en lib\php\Base.ps1: los leen sin cargar PHP entero
# desinstalar (Uninstall-Env) y la pantalla del menu.
$MariaDbApi    = 'https://downloads.mariadb.org/rest-api/mariadb/'
$MariaDbPuertoPorDefecto = 3306

function Select-MariaDbLinea {
    <#
        La linea de MariaDB que instalar, de la lista de la API (major_releases):
        con -Version, esa (si existe); sin ella, la LTS estable mas alta (las
        "Rolling" duran poco, y una RC no es para trabajar). $null si no hay.
    #>
    param([AllowEmptyCollection()][object[]]$Lineas = @(), [string]$Version)
    $v = "$Version".Trim()
    if ($v) { return @($Lineas | Where-Object { $_.release_id -eq $v } | ForEach-Object { $_.release_id })[0] }
    $lts = @($Lineas | Where-Object { $_.release_status -eq 'Stable' -and $_.release_support_type -eq 'Long Term Support' } |
        Sort-Object { try { [version]$_.release_id } catch { [version]'0.0' } } -Descending)
    if ($lts.Count) { return $lts[0].release_id }
    return $null
}

function Get-MariaDbZip {
    <#
        De la respuesta de la API a ".../<linea>/latest/": la version y el zip de
        Windows x64 (no el de los simbolos de depuracion): Version, FileName,
        Url (por https) y Sha256. $null si no lo trae.
    #>
    param([Parameter(Mandatory=$true)]$Respuesta)
    $rel = @($Respuesta.releases.PSObject.Properties)[0]
    if (-not $rel) { return $null }
    $f = @($rel.Value.files | Where-Object { $_.file_name -match '^mariadb-[\d.]+-winx64\.zip$' })[0]
    if (-not $f -or -not $f.checksum.sha256sum) { return $null }
    return [PSCustomObject]@{
        Version  = $rel.Name
        FileName = $f.file_name
        Url      = "https://downloads.mariadb.org/rest-api/mariadb/$($rel.Name)/$($f.file_name)"
        Sha256   = $f.checksum.sha256sum
    }
}

function Get-MariaDbInstaladas {
    <# Las MariaDB instaladas (MariaDB\mariadb-X.Y con su bin\mariadbd.exe), de la mas nueva a la mas vieja. #>
    param([string]$Raiz = $MariaDbRoot)
    return @(Get-ChildItem -LiteralPath $Raiz -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^mariadb-\d+\.\d+$' -and (Test-Path -LiteralPath (Join-Path $_.FullName 'bin\mariadbd.exe')) } |
        Sort-Object { try { [version]($_.Name -replace '^mariadb-', '') } catch { [version]'0.0' } } -Descending)
}

function Get-MariaDbVersionDe {
    <#
        La version completa (12.3.4) de una MariaDB instalada, del marcador que deja
        Setup-MariaDB ("downloads.mariadb.org mariadb-12.3.4-winx64.zip"); si no
        esta, la linea de la carpeta.
    #>
    param([Parameter(Mandatory=$true)]$Carpeta)
    $m = Join-Path $Carpeta.FullName '.criisdevkit-origen'
    if (Test-Path -LiteralPath $m) {
        $v = [regex]::Match([IO.File]::ReadAllText($m), 'mariadb-(\d+\.\d+\.\d+)')
        if ($v.Success) { return $v.Groups[1].Value }
    }
    return ($Carpeta.Name -replace '^mariadb-', '')
}

function Get-MariaDbVersionDatos {
    <#
        Con que version se dejaron los datos por ultima vez, como X.Y.Z; $null si
        no lo dice. La apunta el kit (criisdevkit-version.txt) al prepararlos y
        al pasar mariadb-upgrade: unos datos recien preparados no traen
        mariadb_upgrade_info (comprobado con la 12.3). Si no esta la del kit, la
        de MariaDB. Si es de otra linea que los programas, hay que pasar
        mariadb-upgrade.
    #>
    param([string]$Datos = $MariaDbDatos)
    foreach ($n in 'criisdevkit-version.txt', 'mariadb_upgrade_info', 'mysql_upgrade_info') {
        $f = Join-Path $Datos $n
        if (Test-Path -LiteralPath $f) {
            $v = [regex]::Match([IO.File]::ReadAllText($f), '(\d+\.\d+\.\d+)')
            if ($v.Success) { return $v.Groups[1].Value }
        }
    }
    return $null
}

function Set-MariaDbVersionDatos {
    <# Apunta con que version quedan los datos (ver Get-MariaDbVersionDatos). #>
    param([Parameter(Mandatory=$true)][string]$Version, [string]$Datos = $MariaDbDatos)
    [IO.File]::WriteAllText((Join-Path $Datos 'criisdevkit-version.txt'), $Version)
}

function Get-MariaDbLinea {
    <# 12.3.4 -> 12.3 (lo que decide si hace falta mariadb-upgrade). #>
    param([AllowEmptyString()][string]$Version)
    $m = [regex]::Match("$Version", '^(\d+\.\d+)')
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}

function New-MariaDbClave {
    <# Una clave al azar de letras y numeros (sin nada que haya que escapar en SQL, en un .cnf o en un .env). #>
    param([int]$Largo = 24)
    $abc = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'
    $b = New-Object byte[] $Largo
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($b) } finally { $rng.Dispose() }
    return -join ($b | ForEach-Object { $abc[$_ % $abc.Length] })
}

function ConvertTo-MariaDbRuta {
    <# Una ruta para un .ini de MariaDB: con /, que la \ es caracter de escape ahi. #>
    param([Parameter(Mandatory=$true)][string]$Ruta)
    return ($Ruta -replace '\\', '/')
}

function Get-MariaDbIni {
    <#
        El my.ini del servidor: los datos, el puerto, solo 127.0.0.1 (ni red ni
        aviso del firewall), sin el pipe con nombre de Windows, utf8mb4, y el
        registro de errores con un nombre fijo para poder leerlo.
    #>
    param([Parameter(Mandatory=$true)][string]$Datos, [Parameter(Mandatory=$true)][int]$Puerto)
    $d = ConvertTo-MariaDbRuta $Datos
    return (@(
        '# Generado por CriisDevKit (Setup-MariaDB). Lo rehace: los cambios a mano se pierden.'
        '[mysqld]'
        "datadir=$d"
        "port=$Puerto"
        'bind-address=127.0.0.1'
        'character-set-server=utf8mb4'
        'collation-server=utf8mb4_unicode_ci'
        "log-error=$d/mariadb.err"
        ''
        '[client]'
        "port=$Puerto"
        'default-character-set=utf8mb4'
    ) -join "`r`n") + "`r`n"
}

function Get-MariaDbClienteCnf {
    <# El archivo de cliente con el usuario root, su clave y donde esta el servidor. #>
    param([Parameter(Mandatory=$true)][string]$Clave, [Parameter(Mandatory=$true)][int]$Puerto)
    return (@('[client]', 'user=root', "password=$Clave", 'host=127.0.0.1', "port=$Puerto", 'default-character-set=utf8mb4') -join "`r`n") + "`r`n"
}

function Get-MariaDbPuerto {
    <# El puerto del servidor, del my.ini de los datos; el de siempre si no lo dice. #>
    param([string]$Datos = $MariaDbDatos)
    $f = Join-Path $Datos 'my.ini'
    if (Test-Path -LiteralPath $f) {
        $m = [regex]::Match([IO.File]::ReadAllText($f), '(?m)^\s*port\s*=\s*(\d+)')
        if ($m.Success) { return [int]$m.Groups[1].Value }
    }
    return $MariaDbPuertoPorDefecto
}

function Initialize-MariaDbDatos {
    <#
        Prepara los datos vacios con los programas de -Bin: una clave de root al
        azar, el puerto de siempre (o el siguiente libre, si hay otro MySQL), el
        my.ini del kit (solo 127.0.0.1, utf8mb4...) en vez del que deja
        install-db, el archivo de cliente con la clave y la version (-Version)
        con que quedan. Lo usan Setup-MariaDB, la primera vez, e Import-Env, que
        trae los programas pero no los datos (y sin red Setup-MariaDB no llega
        hasta aqui: antes pregunta a mariadb.org).

        Devuelve Ok, Puerto y Detalle (por que no: el puerto, o las ultimas
        lineas de mariadb-install-db).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Bin,
        [Parameter(Mandatory=$true)][string]$Version,
        [string]$Datos = $MariaDbDatos,
        [scriptblock]$Ocupado = { param($p) Test-PuertoOcupado -Puerto $p }
    )
    $puerto = Get-PuertoLibre -Desde $MariaDbPuertoPorDefecto -Ocupado $Ocupado
    if (-not $puerto) { return [PSCustomObject]@{ Ok = $false; Puerto = $null; Detalle = "No hay un puerto libre desde el $MariaDbPuertoPorDefecto." } }
    $clave = New-MariaDbClave
    New-Item -ItemType Directory -Path (Split-Path -Parent $Datos) -Force | Out-Null
    $r = Invoke-NativeCommand -FilePath (Join-Path $Bin 'mariadb-install-db.exe') -Arguments @("--datadir=$Datos", "--password=$clave", "--port=$puerto", '--silent') -Quiet
    if ($r.ExitCode -ne 0) {
        $ultimas = @(([string]$r.Output) -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 8)
        return [PSCustomObject]@{ Ok = $false; Puerto = $puerto; Detalle = (@("mariadb-install-db fallo (codigo $($r.ExitCode)):") + $ultimas) -join "`r`n" }
    }
    [IO.File]::WriteAllText((Join-Path $Datos 'my.ini'), (Get-MariaDbIni -Datos $Datos -Puerto $puerto))
    [IO.File]::WriteAllText((Join-Path $Datos 'cliente.cnf'), (Get-MariaDbClienteCnf -Clave $clave -Puerto $puerto))
    Set-MariaDbVersionDatos -Version $Version -Datos $Datos
    return [PSCustomObject]@{ Ok = $true; Puerto = $puerto; Detalle = $null }
}

function ConvertTo-MariaDbNombre {
    <#
        Un nombre de base de datos (y de su usuario) sacado de otro texto (la
        carpeta del proyecto): minusculas, solo letras, numeros y _, como mucho 32,
        y que no empiece por un numero. $null si no queda nada.
    #>
    param([AllowEmptyString()][string]$Texto)
    $n = ("$Texto".ToLowerInvariant() -replace '[^a-z0-9_]+', '_').Trim('_')
    if (-not $n) { return $null }
    if ($n -match '^\d') { $n = "db_$n" }
    if ($n.Length -gt 32) { $n = $n.Substring(0, 32).TrimEnd('_') }
    return $n
}

function Test-MariaDbNombre {
    <# Si un nombre vale tal cual para base de datos y usuario (va dentro del SQL). #>
    param([AllowEmptyString()][string]$Nombre)
    return ("$Nombre" -cmatch '^[a-z_][a-z0-9_]{0,31}$')
}

function Get-MariaDbSqlCrearBase {
    <#
        El SQL para la base de un proyecto: la base (utf8mb4) y su usuario, con
        todos los permisos sobre ella y nada mas, desde 127.0.0.1 (por TCP, como
        conecta PHP) y desde localhost. Con -Clave, el usuario se crea con esa o,
        si ya existia, se le cambia; sin ella, no se toca un usuario que ya hay.
    #>
    param([Parameter(Mandatory=$true)][string]$Nombre, [string]$Clave)
    if (-not (Test-MariaDbNombre -Nombre $Nombre)) { throw "Nombre de base de datos no valido: '$Nombre'" }
    $s = @("CREATE DATABASE IF NOT EXISTS ``$Nombre`` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;")
    foreach ($h in '127.0.0.1', 'localhost') {
        if ($Clave) {
            $s += "CREATE USER IF NOT EXISTS '$Nombre'@'$h' IDENTIFIED BY '$Clave';"
            $s += "ALTER USER '$Nombre'@'$h' IDENTIFIED BY '$Clave';"
        }
        $s += "GRANT ALL PRIVILEGES ON ``$Nombre``.* TO '$Nombre'@'$h';"
    }
    $s += 'FLUSH PRIVILEGES;'
    return ($s -join "`n")
}

function Get-MariaDbEnv {
    <# Lo que va en el .env del proyecto: el de Laravel y el DATABASE_URL de Symfony. #>
    param([Parameter(Mandatory=$true)][string]$Nombre, [Parameter(Mandatory=$true)][string]$Clave, [Parameter(Mandatory=$true)][int]$Puerto, [string]$Version = '')
    $sv = if ($Version) { "serverVersion=$Version-MariaDB&" } else { '' }
    return [PSCustomObject]@{
        Laravel = @('DB_CONNECTION=mysql', 'DB_HOST=127.0.0.1', "DB_PORT=$Puerto", "DB_DATABASE=$Nombre", "DB_USERNAME=$Nombre", "DB_PASSWORD=$Clave")
        Symfony = "DATABASE_URL=`"mysql://$($Nombre):$Clave@127.0.0.1:$Puerto/$($Nombre)?$($sv)charset=utf8mb4`""
    }
}

function Invoke-MariaDbPrograma {
    <#
        Un programa de MariaDB (mariadb, mariadb-admin, mariadb-upgrade) con el
        archivo de cliente delante (tiene que ir el primero) y, si se da, -Entrada
        por su entrada estandar: el SQL va por ahi y no en la linea de comandos.
        O -ArchivoEntrada: un .sql entero (importar, 94), a trozos y sin cargarlo
        en memoria, y sin el BOM con que lo deja algun editor de Windows (el
        cliente lo tomaria por SQL). Devuelve Codigo y Salida (con lo de errores
        detras).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Exe,
        [Parameter(Mandatory=$true)][string]$Cnf,
        [string[]]$Argumentos = @(),
        [string]$Entrada,
        [string]$ArchivoEntrada
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.Arguments = Join-ArgumentosWindows -Argumentos (@("--defaults-extra-file=$Cnf") + $Argumentos)
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardInput = $true
    $psi.CreateNoWindow = $true
    # .NET Framework prepara la entrada del proceso con la codificacion de la
    # consola y, si esta lleva BOM (UTF-8 en una consola en 65001), lo escribe
    # nada mas arrancar: el SQL llegaba con un BOM delante (lo pillo la prueba, no
    # el ensayo, que corria en otra consola). Se arranca con una sin BOM, y se
    # deja la de antes.
    $antes = $null
    try { if ([Console]::InputEncoding.GetPreamble().Length) { $antes = [Console]::InputEncoding; [Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false) } }
    catch { $antes = $null }
    try { $p = [System.Diagnostics.Process]::Start($psi) }
    catch { return [PSCustomObject]@{ Codigo = -1; Salida = $_.Exception.Message } }
    finally { if ($antes) { try { [Console]::InputEncoding = $antes } catch { } } }
    # Lo que diga, leido desde ya: si se llenara su salida mientras se le
    # escribe un .sql grande, se quedarian los dos esperando.
    $err = $p.StandardError.ReadToEndAsync()
    $out = $p.StandardOutput.ReadToEndAsync()
    # Y los bytes, en UTF-8 sin BOM, por debajo del StreamWriter.
    if ($Entrada) {
        $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($Entrada)
        $p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
        $p.StandardInput.BaseStream.Flush()
    }
    if ($ArchivoEntrada) {
        $fs = [IO.File]::OpenRead($ArchivoEntrada)
        try {
            $bom = New-Object byte[] 3
            $leidos = $fs.Read($bom, 0, 3)
            if (-not ($leidos -eq 3 -and $bom[0] -eq 0xEF -and $bom[1] -eq 0xBB -and $bom[2] -eq 0xBF)) { $p.StandardInput.BaseStream.Write($bom, 0, $leidos) }
            try { $fs.CopyTo($p.StandardInput.BaseStream) } catch { }
            try { $p.StandardInput.BaseStream.Flush() } catch { }
        }
        finally { $fs.Dispose() }
    }
    try { $p.StandardInput.Close() } catch { }
    $p.WaitForExit()
    return [PSCustomObject]@{ Codigo = $p.ExitCode; Salida = ($out.Result + $err.Result).Trim() }
}

function Get-MariaDbEnvDestino {
    <#
        Donde va la conexion de un proyecto, segun su framework (su consola,
        Get-PhpConsolaFramework): Laravel, su .env (DB_*), creado desde
        .env.example si aun no lo tiene; Symfony, su .env.local (DATABASE_URL: el
        .env se sube al repositorio, el .env.local no, y manda sobre el). Otro,
        $null: se dice que poner y donde lo pone el.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    $fw = Get-PhpConsolaFramework -Proyecto $Proyecto
    if (-not $fw) { return $null }
    if ($fw.Framework -eq 'Laravel') { return [PSCustomObject]@{ Framework = 'Laravel'; Archivo = (Join-Path $Proyecto '.env'); Plantilla = (Join-Path $Proyecto '.env.example') } }
    if ($fw.Framework -eq 'Symfony') { return [PSCustomObject]@{ Framework = 'Symfony'; Archivo = (Join-Path $Proyecto '.env.local'); Plantilla = $null } }
    return $null
}

function Set-EnvValores {
    <#
        Pone claves en el texto de un .env: la linea activa (CLAVE=...) se
        reescribe; si solo esta comentada (# CLAVE=..., como trae Laravel 11 las
        de MySQL, porque usa SQLite), se descomenta; si no esta, se anade al
        final. Lo demas queda igual, con los saltos de linea del archivo.
        -Valores, en orden (un [ordered]).
    #>
    param([AllowEmptyString()][string]$Texto, [Parameter(Mandatory=$true)][System.Collections.Specialized.OrderedDictionary]$Valores)
    $nl = if ("$Texto" -match "`r`n") { "`r`n" } else { "`n" }
    foreach ($k in $Valores.Keys) {
        $linea = "$k=$($Valores[$k])"
        $esc = [regex]::Escape($k)
        $hecho = $false
        foreach ($patron in @("(?m)^[ \t]*$esc[ \t]*=[^\r\n]*", "(?m)^[ \t]*#[ \t]*$esc[ \t]*=[^\r\n]*")) {
            $r = [regex]$patron
            if ($r.IsMatch($Texto)) { $Texto = $r.Replace($Texto, [System.Text.RegularExpressions.MatchEvaluator]{ param($m) $linea }, 1); $hecho = $true; break }
        }
        if (-not $hecho) {
            if ($Texto -and -not $Texto.EndsWith("`n")) { $Texto += $nl }
            $Texto += $linea + $nl
        }
    }
    return $Texto
}

function Write-MariaDbEnvProyecto {
    <#
        Escribe la conexion de la base de un proyecto (-Conexion: lo de Get-MariaDbEnv)
        en su archivo (Get-MariaDbEnvDestino), con una copia del de antes en
        -Copias, fuera del proyecto: lleva claves, y una copia junto al .env se
        subiria al repositorio sin querer. Antes solo se ensenaban las lineas, y
        la clave no se guardaba en ningun sitio.

        Devuelve Framework, Archivo, Copia (o nada si no habia), DesdePlantilla
        (Laravel sin .env: hay que generar su clave). $null si el framework no
        es uno que se sepa.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)]$Conexion,
        [string]$Copias = $EnvCopias,
        [datetime]$Ahora = (Get-Date)
    )
    $d = Get-MariaDbEnvDestino -Proyecto $Proyecto
    if (-not $d) { return $null }
    $texto = ''; $copia = $null; $desdePlantilla = $false
    if (Test-Path -LiteralPath $d.Archivo) {
        $texto = [IO.File]::ReadAllText($d.Archivo)
        New-Item -ItemType Directory -Path $Copias -Force | Out-Null
        $copia = Get-KitCopiaLibre -Carpeta $Copias -Nombre ('{0}-{1}-{2}' -f (Split-Path -Leaf $Proyecto), (Split-Path -Leaf $d.Archivo).TrimStart('.'), $Ahora.ToString('yyyyMMdd-HHmmss'))
        Copy-Item -LiteralPath $d.Archivo -Destination $copia -Force
    }
    elseif ($d.Plantilla -and (Test-Path -LiteralPath $d.Plantilla)) {
        $texto = [IO.File]::ReadAllText($d.Plantilla)
        $desdePlantilla = $true
    }
    $valores = [ordered]@{}
    $lineas = if ($d.Framework -eq 'Laravel') { @($Conexion.Laravel) } else { @($Conexion.Symfony) }
    foreach ($l in $lineas) { $i = $l.IndexOf('='); $valores[$l.Substring(0, $i)] = $l.Substring($i + 1) }
    [IO.File]::WriteAllText($d.Archivo, (Set-EnvValores -Texto $texto -Valores $valores), (New-Object System.Text.UTF8Encoding($false)))
    return [PSCustomObject]@{ Framework = $d.Framework; Archivo = $d.Archivo; Copia = $copia; DesdePlantilla = $desdePlantilla }
}

function Get-MariaDbError {
    <#
        De lo que dijo un programa de MariaDB al fallar, lo que importa: sus
        lineas ERROR (el cliente las pone tras un marco de guiones con la
        sentencia, y lo primero que se leia era "--------------"). Sin ninguna,
        todo.
    #>
    param([AllowEmptyString()][string]$Salida)
    $e = @("$Salida" -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^ERROR\b' })
    if ($e.Count) { return ($e -join ' / ') }
    return "$Salida".Trim()
}

function Get-MariaDbCopiaArchivo {
    <#
        Donde va la copia de una base: con el nombre de la base y la fecha (y
        -Que, si se da). Por defecto en Descargas\CriisDevKit-MariaDB, que es para
        lo que uno exporta a mano (como lo que se trae del telefono); la que se
        hace sola antes de importar va en -Carpeta $MariaDbCopias. -Ahora, para
        las pruebas.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Base,
        [string]$Que,
        [datetime]$Ahora = (Get-Date),
        [string]$Carpeta = ([IO.Path]::Combine((Get-KitCarpetaDescargas), 'CriisDevKit-MariaDB'))
    )
    $nombre = (@($Base, $Que, $Ahora.ToString('yyyyMMdd-HHmmss')) | Where-Object { $_ }) -join '-'
    return (Get-KitCopiaLibre -Carpeta $Carpeta -Nombre $nombre -Extension '.sql')
}

function Export-MariaDbBase {
    <#
        Copia una base entera a un .sql (mariadb-dump): sus tablas con sus datos,
        sus vistas, rutinas, eventos y disparadores, de una vez y coherente
        (--single-transaction: no se para el servidor ni se bloquean las tablas).
        Sin CREATE DATABASE: el .sql se carga en la base que se quiera. Directo al
        archivo (--result-file), no por la salida. Devuelve Codigo y Salida.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Bin,
        [Parameter(Mandatory=$true)][string]$Cnf,
        [Parameter(Mandatory=$true)][string]$Base,
        [Parameter(Mandatory=$true)][string]$Archivo
    )
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    return (Invoke-MariaDbPrograma -Exe (Join-Path $Bin 'mariadb-dump.exe') -Cnf $Cnf -Argumentos @(
        '--single-transaction', '--routines', '--events', '--triggers', '--default-character-set=utf8mb4',
        "--result-file=$Archivo", $Base))
}

function Test-MariaDbViva {
    <# Si el servidor contesta (mariadb-admin ping). #>
    param([Parameter(Mandatory=$true)][string]$Bin, [Parameter(Mandatory=$true)][string]$Cnf)
    $r = Invoke-MariaDbPrograma -Exe (Join-Path $Bin 'mariadb-admin.exe') -Cnf $Cnf -Argumentos @('ping')
    return ($r.Codigo -eq 0 -and $r.Salida -match 'is alive')
}

function Start-MariaDbServidor {
    <#
        Arranca el servidor en segundo plano (sin ventana y sin servicio: sigue
        aunque se cierre la consola) con el my.ini de los datos, y espera hasta
        -Segundos a que conteste. Devuelve Ok, Pid y, si no arranco, las ultimas
        lineas de su registro de errores (que dicen por que).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Bin,
        [string]$Datos = $MariaDbDatos,
        [int]$Segundos = 30
    )
    $cnf = Join-Path $Datos 'cliente.cnf'
    $p = Start-Process -FilePath (Join-Path $Bin 'mariadbd.exe') -ArgumentList "--defaults-file=`"$(Join-Path $Datos 'my.ini')`"" -WorkingDirectory $Datos -WindowStyle Hidden -PassThru
    $limite = (Get-Date).AddSeconds($Segundos)
    while ((Get-Date) -lt $limite) {
        Start-Sleep -Milliseconds 700
        if (Test-MariaDbViva -Bin $Bin -Cnf $cnf) { return [PSCustomObject]@{ Ok = $true; Pid = $p.Id; Registro = @() } }
        if ($p.HasExited) { break }
    }
    $err = Join-Path $Datos 'mariadb.err'
    $ultimas = if (Test-Path -LiteralPath $err) { @(Get-Content -LiteralPath $err -Tail 8) } else { @() }
    if (-not $p.HasExited) { try { $p.Kill() } catch { } }
    return [PSCustomObject]@{ Ok = $false; Pid = $null; Registro = $ultimas }
}

function Stop-MariaDbServidor {
    <# Para el servidor como se debe (mariadb-admin shutdown) y espera a que termine. Devuelve si quedo parado. #>
    param([Parameter(Mandatory=$true)][string]$Bin, [Parameter(Mandatory=$true)][string]$Cnf, [int]$Segundos = 30)
    [void](Invoke-MariaDbPrograma -Exe (Join-Path $Bin 'mariadb-admin.exe') -Cnf $Cnf -Argumentos @('shutdown'))
    $limite = (Get-Date).AddSeconds($Segundos)
    while ((Get-Date) -lt $limite) {
        if (-not (Test-MariaDbViva -Bin $Bin -Cnf $Cnf)) { return $true }
        Start-Sleep -Milliseconds 500
    }
    return $false
}

function Enable-PhpPdoMysql {
    <#
        Activa pdo_mysql (y mysqli) en el php.ini de cada PHP del kit que no la
        tenga: Laravel y Symfony la necesitan para hablar con MariaDB. Devuelve
        los PHP que se cambiaron. Desde que Setup-PhpEnv las activa siempre, es
        para los PHP instalados antes.
    #>
    $cambiados = @()
    foreach ($p in @(Get-InstalledPhp)) {
        if (@(Update-PhpIniExtensiones -PhpPath $p.FullName -Nombres @('pdo_mysql', 'mysqli')).Count) { $cambiados += $p.Name }
    }
    return $cambiados
}
