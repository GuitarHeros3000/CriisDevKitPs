<#
.SYNOPSIS
    Start-MariaDB.ps1 - Arranca y para la MariaDB del kit, abre su consola y crea
    la base de datos de un proyecto (con su usuario y lo que va en el .env).
.DESCRIPTION
    Sin nada: la arranca si no lo estaba (en segundo plano, sin ventana; sigue
    aunque cierres la consola) y dice como esta y que bases hay.

    Si la MariaDB instalada es de otra linea que los datos (se actualizo con
    Setup-MariaDB), al arrancar los pone al dia (mariadb-upgrade). Con una mas
    vieja que los datos no arranca: no los entenderia.

    -CrearBase crea la base de un proyecto y un usuario solo para ella (con
    permisos sobre ella y nada mas), activa pdo_mysql en el PHP del kit, y dice
    lo que va en el .env (Laravel) o en DATABASE_URL (Symfony). El nombre, el de
    la carpeta del proyecto (o -Nombre).
.PARAMETER Parar
    La para.
.PARAMETER Consola
    Abre la consola de MariaDB (mariadb), como root o en la base de -Nombre.
.PARAMETER CrearBase
    Crea la base de datos de un proyecto y su usuario.
.PARAMETER Exportar
    Copia la base de un proyecto a un .sql (sus tablas con sus datos), para
    guardarla o pasarla: en Descargas\CriisDevKit-MariaDB, o en -Archivo.
.PARAMETER Importar
    Carga ese .sql en la base de un proyecto (un volcado que te pasan, o una
    copia de -Exportar). La base tiene que existir (-CrearBase). Si ya tiene
    tablas, antes guarda una copia de como estaba, por si acaso.
.PARAMETER Archivo
    Con -Exportar, donde dejar el .sql.
.PARAMETER Nombre
    El nombre de la base (y de su usuario): letras, numeros y _. Por defecto, el
    de la carpeta del proyecto (-Path, o la actual).
.PARAMETER Path
    Con -CrearBase, -Exportar o -Importar, la carpeta del proyecto.
.PARAMETER NuevaClave
    Con -CrearBase, si el usuario ya existia, le pone una clave nueva (y la dice).
    Sin esto, la que tenia se queda.
.PARAMETER EscribirEnv
    Con -CrearBase, escribe la conexion (con su clave) en el proyecto de -Path:
    en un Laravel, su .env (lo hace desde .env.example si no lo tiene); en un
    Symfony, su .env.local. Antes guarda una copia del que habia, fuera del
    proyecto (%LOCALAPPDATA%\CriisDevKit\env-copias). Sin esto, solo se ensena.
.PARAMETER Version
    La linea de MariaDB (ej: 11.8), si hay varias instaladas. Por defecto, la
    mas reciente.
.EXAMPLE
    .\Start-MariaDB.ps1
.EXAMPLE
    .\Start-MariaDB.ps1 -CrearBase -Path C:\proyectos\tienda
.EXAMPLE
    .\Start-MariaDB.ps1 -Consola -Nombre tienda
.EXAMPLE
    .\Start-MariaDB.ps1 -Parar
.EXAMPLE
    .\Start-MariaDB.ps1 -Exportar -Path C:\proyectos\tienda
.EXAMPLE
    .\Start-MariaDB.ps1 -Importar D:\volcado.sql -Path C:\proyectos\tienda
#>
#Requires -Version 5.1

param(
    [switch]$Parar,
    [switch]$Consola,
    [switch]$CrearBase,
    [switch]$Exportar,
    [string]$Importar,
    [string]$Archivo,
    [string]$Nombre,
    [string]$Path,
    [switch]$NuevaClave,
    [switch]$EscribirEnv,
    [string]$Version
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-Log "========================================" "INFO"
Write-Log "  MariaDB" "INFO"
Write-Log "========================================" "INFO"

# --------------------------------------------------------------------------
# Cual, y sus datos
# --------------------------------------------------------------------------
$todas = @(Get-MariaDbInstaladas)
$elegida = if ($Version) { @($todas | Where-Object { $_.Name -eq "mariadb-$($Version.Trim())" })[0] } else { $todas[0] }
if (-not $elegida) {
    Write-Log "$(if ($Version) { "No esta MariaDB $Version." } else { 'No hay MariaDB instalada.' }) Instalala:  .\bin\setup\Setup-MariaDB.bat$(if ($Version) { " -Version $Version" })" "ERROR"
    exit 1
}
$bin = Join-Path $elegida.FullName 'bin'
$cnf = Join-Path $MariaDbDatos 'cliente.cnf'
if (-not (Test-Path -LiteralPath (Join-Path $MariaDbDatos 'mysql')) -or -not (Test-Path -LiteralPath $cnf)) {
    Write-Log "Faltan sus datos ($MariaDbDatos). Preparalos:  .\bin\setup\Setup-MariaDB.bat" "ERROR"
    exit 1
}
$puerto = Get-MariaDbPuerto
$deLosProgramas = Get-MariaDbVersionDe -Carpeta $elegida
$viva = Test-MariaDbViva -Bin $bin -Cnf $cnf
$sql = { param([string]$S, [string[]]$A = @()) Invoke-MariaDbPrograma -Exe (Join-Path $bin 'mariadb.exe') -Cnf $cnf -Argumentos (@('--batch', '--skip-column-names') + $A) -Entrada $S }

function Resolve-Base {
    <#
        La base de -Nombre o, sin el, la del proyecto (el nombre de su carpeta,
        -Path o la actual), comprobada para ir dentro del SQL. $null si no vale,
        dicho ya. La usan crear, exportar e importar.
    #>
    $b = $Nombre
    if (-not $b) {
        $carpeta = Resolve-PhpProyecto -Path $Path; if (-not $carpeta) { return $null }
        $b = ConvertTo-MariaDbNombre -Texto (Split-Path -Leaf $carpeta)
        if (-not $b) { Write-Log "No sale un nombre de la carpeta $($carpeta): dalo con -Nombre." "ERROR"; return $null }
    }
    if (-not (Test-MariaDbNombre -Nombre $b)) { Write-Log "'$b' no vale como nombre: minusculas, numeros y _ (hasta 32), sin empezar por numero." "ERROR"; return $null }
    return $b
}

function Get-Cuenta {
    <# Un numero que devuelve una consulta (cuantas bases, cuantas tablas); $null si no contesto. #>
    param([string]$Consulta)
    $r = & $sql $Consulta
    if ($r.Codigo -ne 0) { Write-Log "No se pudo consultar MariaDB: $($r.Salida)" "ERROR"; return $null }
    return [int]("$($r.Salida)".Trim())
}

# --------------------------------------------------------------------------
# Parar
# --------------------------------------------------------------------------
if ($Parar) {
    if (-not $viva) { Write-Log "No estaba en marcha." "SUCCESS"; exit 0 }
    if (Stop-MariaDbServidor -Bin $bin -Cnf $cnf) { Write-Log "Parada." "SUCCESS"; exit 0 }
    Write-Log "No se paro en 30 s: mira $(Join-Path $MariaDbDatos 'mariadb.err')" "ERROR"
    exit 1
}

# --------------------------------------------------------------------------
# Arrancar, si no lo estaba (y poner los datos al dia si cambio la linea)
# --------------------------------------------------------------------------
if (-not $viva) {
    $deLosDatos = Get-MariaDbVersionDatos
    if ($deLosDatos -and ([version](Get-MariaDbLinea $deLosDatos) -gt [version](Get-MariaDbLinea $deLosProgramas))) {
        Write-Log "Los datos son de MariaDB $deLosDatos, y esta es la $($deLosProgramas): con una mas vieja no se abren." "ERROR"
        Write-Log "  Instala la $(Get-MariaDbLinea $deLosDatos):  .\bin\setup\Setup-MariaDB.bat -Version $(Get-MariaDbLinea $deLosDatos)" "INFO"
        exit 1
    }
    if (Test-PuertoOcupado -Puerto $puerto) {
        Write-Log "El puerto $puerto lo usa otro programa (otro MySQL o MariaDB, XAMPP...): cierralo y repite." "ERROR"
        exit 1
    }
    Write-Log "Arrancando MariaDB $deLosProgramas (127.0.0.1:$puerto)..."
    $s = Start-MariaDbServidor -Bin $bin
    if (-not $s.Ok) {
        Write-Log "No arranco. Lo ultimo de su registro ($(Join-Path $MariaDbDatos 'mariadb.err')):" "ERROR"
        foreach ($l in $s.Registro) { Write-Host "    $l" -ForegroundColor DarkGray }
        exit 1
    }
    Write-Log "En marcha (proceso $($s.Pid))." "SUCCESS"
    if ($deLosDatos -and (Get-MariaDbLinea $deLosDatos) -ne (Get-MariaDbLinea $deLosProgramas)) {
        Write-Log "Los datos eran de la $(Get-MariaDbLinea $deLosDatos): poniendolos al dia (mariadb-upgrade)..."
        $u = Invoke-MariaDbPrograma -Exe (Join-Path $bin 'mariadb-upgrade.exe') -Cnf $cnf
        if ($u.Codigo -ne 0) { Write-Log "mariadb-upgrade fallo: $($u.Salida)" "ERROR"; exit 1 }
        Set-MariaDbVersionDatos -Version $deLosProgramas
        Write-Log "Datos al dia." "SUCCESS"
    }
}

# --------------------------------------------------------------------------
# Consola
# --------------------------------------------------------------------------
if ($Consola) {
    if ($Nombre -and -not (Test-MariaDbNombre -Nombre $Nombre)) { Write-Log "'$Nombre' no es un nombre de base de datos (letras, numeros y _)." "ERROR"; exit 1 }
    Write-Log "Consola de MariaDB$(if ($Nombre) { " en la base $Nombre" }) (como root). Para salir: exit" "INFO"
    Write-Host ""
    # En primer plano: hereda la consola, asi que es interactiva.
    & (Join-Path $bin 'mariadb.exe') "--defaults-extra-file=$cnf" @($(if ($Nombre) { $Nombre }))
    exit $LASTEXITCODE
}

# --------------------------------------------------------------------------
# Crear la base de un proyecto
# --------------------------------------------------------------------------
if ($CrearBase) {
    $base = Resolve-Base; if (-not $base) { exit 1 }

    $existe = & $sql "SELECT COUNT(*) FROM mysql.user WHERE User = '$base';"
    if ($existe.Codigo -ne 0) { Write-Log "No se pudo consultar MariaDB: $($existe.Salida)" "ERROR"; exit 1 }
    $yaEstaba = [int]("$($existe.Salida)".Trim()) -gt 0
    $clave = if (-not $yaEstaba -or $NuevaClave) { New-MariaDbClave } else { $null }
    $r = & $sql (Get-MariaDbSqlCrearBase -Nombre $base -Clave $clave)
    if ($r.Codigo -ne 0) { Write-Log "No se pudo crear: $($r.Salida)" "ERROR"; exit 1 }
    Write-Log "Base de datos $base, con su usuario $base (solo para ella)$(if ($yaEstaba) { ': ya existian' })." "SUCCESS"

    $php = @(Enable-PhpPdoMysql)
    if ($php.Count) { Write-Log "  Activado pdo_mysql en $($php -join ', ') (lo necesita PHP para hablar con MariaDB)." "INFO" }

    Write-Host ""
    if ($clave -and $EscribirEnv) {
        # En el archivo del proyecto (Laravel, su .env; Symfony, su .env.local),
        # con una copia del de antes fuera del proyecto.
        $paraEnv = Get-MariaDbEnv -Nombre $base -Clave $clave -Puerto $puerto -Version $deLosProgramas
        $carpeta = Resolve-PhpProyecto -Path $Path; if (-not $carpeta) { exit 1 }
        $w = Write-MariaDbEnvProyecto -Proyecto $carpeta -Conexion $paraEnv
        if ($w) {
            Write-Log "Conexion escrita en $($w.Archivo) ($($w.Framework)), con su clave." "SUCCESS"
            if ($w.Copia) { Write-Host "  El de antes, por si acaso: $($w.Copia)" -ForegroundColor DarkGray }
            if ($w.DesdePlantilla) { Write-Host "  No tenia .env: hecho desde .env.example. Genera su clave de la app con la 86:  key:generate" -ForegroundColor Yellow }
            exit 0
        }
        Write-Host "No se en que archivo pone la conexion este proyecto (solo se de Laravel y Symfony). Ponla a mano:" -ForegroundColor Yellow
    }
    if ($clave) {
        $paraEnv = Get-MariaDbEnv -Nombre $base -Clave $clave -Puerto $puerto -Version $deLosProgramas
        Write-Host "En el .env del proyecto (Laravel):" -ForegroundColor Cyan
        foreach ($l in $paraEnv.Laravel) { Write-Host "    $l" }
        Write-Host ""
        Write-Host "O, en Symfony:" -ForegroundColor Cyan
        Write-Host "    $($paraEnv.Symfony)"
        Write-Host ""
        Write-Host "  Apuntala: la clave no se guarda en ningun sitio del kit. Si la pierdes:  -CrearBase -NuevaClave" -ForegroundColor DarkGray
        if (-not $EscribirEnv) { Write-Host "  O que la escriba el kit en el .env del proyecto:  -CrearBase -NuevaClave -EscribirEnv -Path <proyecto>" -ForegroundColor DarkGray }
    }
    else {
        Write-Host "El usuario $base ya existia: su clave es la que se dio al crearlo (en el .env del proyecto)." -ForegroundColor Yellow
        Write-Host "  Si la perdiste, una nueva$(if ($EscribirEnv) { ' (y asi se puede escribir en el .env)' }):  .\bin\start\Start-MariaDB.bat -CrearBase -Nombre $base -NuevaClave$(if ($EscribirEnv) { ' -EscribirEnv' })" -ForegroundColor Gray
    }
    exit 0
}

# --------------------------------------------------------------------------
# Exportar e importar la base de un proyecto (un .sql)
# --------------------------------------------------------------------------
if ($Exportar -or $Importar) {
    $base = Resolve-Base; if (-not $base) { exit 1 }
    $hay = Get-Cuenta "SELECT COUNT(*) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = '$base';"
    if ($null -eq $hay) { exit 1 }
    if (-not $hay) {
        Write-Log "No hay ninguna base $base. Creala primero (con su usuario y lo del .env):  .\bin\start\Start-MariaDB.bat -CrearBase -Nombre $base" "ERROR"
        exit 1
    }
}

if ($Exportar) {
    $destino = if ($Archivo) { $Archivo.Trim().Trim('"') } else { Get-MariaDbCopiaArchivo -Base $base }
    Write-Log "Copiando la base $base a un .sql (mariadb-dump)..."
    $r = Export-MariaDbBase -Bin $bin -Cnf $cnf -Base $base -Archivo $destino
    if ($r.Codigo -ne 0) { Write-Log "No se pudo copiar: $(Get-MariaDbError -Salida $r.Salida)" "ERROR"; exit 1 }
    Write-Log "Copiada: $destino  ($(Format-KitTamano (Get-Item -LiteralPath $destino).Length))" "SUCCESS"
    Write-Host "  Para cargarla en otra base, o en otro equipo:  .\bin\start\Start-MariaDB.bat -Importar `"$destino`" -Nombre <base>" -ForegroundColor DarkGray
    exit 0
}

if ($Importar) {
    $origen = $Importar.Trim().Trim('"')
    if (-not (Test-Path -LiteralPath $origen -PathType Leaf)) { Write-Log "No existe el archivo: $origen" "ERROR"; exit 1 }
    # Si ya tiene tablas, una copia de como estaba antes: un volcado suele traer
    # DROP TABLE, y lo que reemplaza no tiene vuelta atras sin ella.
    $tablas = Get-Cuenta "SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = '$base';"
    if ($null -eq $tablas) { exit 1 }
    if ($tablas) {
        $copia = Get-MariaDbCopiaArchivo -Base $base -Que 'antes-de-importar' -Carpeta $MariaDbCopias
        Write-Log "La base $base tiene $tablas tabla(s): primero una copia de como esta..."
        $r = Export-MariaDbBase -Bin $bin -Cnf $cnf -Base $base -Archivo $copia
        if ($r.Codigo -ne 0) { Write-Log "No se pudo hacer la copia, y sin ella no se carga nada: $(Get-MariaDbError -Salida $r.Salida)" "ERROR"; exit 1 }
        Write-Log "  Copia: $copia" "SUCCESS"
        [void](Remove-KitArchivosViejos -Carpeta $MariaDbCopias -Patron ('^' + [regex]::Escape($base) + '-antes-de-importar-.*\.sql$') -Dejar $MariaDbCopiasGuardar)
    }
    Write-Log "Cargando $origen ($(Format-KitTamano (Get-Item -LiteralPath $origen).Length)) en la base $base..."
    $r = Invoke-MariaDbPrograma -Exe (Join-Path $bin 'mariadb.exe') -Cnf $cnf -Argumentos @('--batch', $base) -ArchivoEntrada $origen
    if ($r.Codigo -ne 0) {
        Write-Log "No se cargo entero: $(Get-MariaDbError -Salida $r.Salida)" "ERROR"
        if ($tablas) { Write-Log "  Para dejarla como estaba:  .\bin\start\Start-MariaDB.bat -Importar `"$copia`" -Nombre $base" "INFO" }
        exit 1
    }
    $despues = Get-Cuenta "SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = '$base';"
    Write-Log "Cargado en $($base): ahora tiene $despues tabla(s)." "SUCCESS"
    exit 0
}

# --------------------------------------------------------------------------
# Como esta
# --------------------------------------------------------------------------
$bases = & $sql "SHOW DATABASES;"
$propias = @("$($bases.Salida)" -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notin @('information_schema', 'mysql', 'performance_schema', 'sys', 'test') })
Write-Host ""
Write-Host "MariaDB $deLosProgramas en marcha en 127.0.0.1:$puerto" -ForegroundColor Green
Write-Host "  Datos: $MariaDbDatos" -ForegroundColor Gray
Write-Host "  Bases: $(if ($propias.Count) { $propias -join ', ' } else { 'ninguna todavia' })" -ForegroundColor Gray
Write-Host ""
Write-Host "  La base de un proyecto:  -CrearBase -Path C:\ruta\proyecto     La consola:  -Consola     Pararla:  -Parar" -ForegroundColor DarkGray
Write-Host "  Copiarla a un .sql:  -Exportar -Path C:\ruta\proyecto     Cargar un .sql:  -Importar archivo.sql -Path C:\ruta\proyecto" -ForegroundColor DarkGray
exit 0
