#Requires -Version 5.1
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
.PARAMETER Nombre
    El nombre de la base (y de su usuario): letras, numeros y _. Por defecto, el
    de la carpeta del proyecto (-Path, o la actual).
.PARAMETER Path
    Con -CrearBase, la carpeta del proyecto.
.PARAMETER NuevaClave
    Con -CrearBase, si el usuario ya existia, le pone una clave nueva (y la dice).
    Sin esto, la que tenia se queda.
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
#>

param(
    [switch]$Parar,
    [switch]$Consola,
    [switch]$CrearBase,
    [string]$Nombre,
    [string]$Path,
    [switch]$NuevaClave,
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
    $base = $Nombre
    if (-not $base) {
        $carpeta = Resolve-PhpProyecto -Path $Path; if (-not $carpeta) { exit 1 }
        $base = ConvertTo-MariaDbNombre -Texto (Split-Path -Leaf $carpeta)
        if (-not $base) { Write-Log "No sale un nombre de la carpeta $($carpeta): dalo con -Nombre." "ERROR"; exit 1 }
    }
    if (-not (Test-MariaDbNombre -Nombre $base)) { Write-Log "'$base' no vale como nombre: minusculas, numeros y _ (hasta 32), sin empezar por numero." "ERROR"; exit 1 }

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
    if ($clave) {
        $paraEnv = Get-MariaDbEnv -Nombre $base -Clave $clave -Puerto $puerto -Version $deLosProgramas
        Write-Host "En el .env del proyecto (Laravel):" -ForegroundColor Cyan
        foreach ($l in $paraEnv.Laravel) { Write-Host "    $l" }
        Write-Host ""
        Write-Host "O, en Symfony:" -ForegroundColor Cyan
        Write-Host "    $($paraEnv.Symfony)"
        Write-Host ""
        Write-Host "  Apuntala: la clave no se guarda en ningun sitio del kit. Si la pierdes:  -CrearBase -NuevaClave" -ForegroundColor DarkGray
    }
    else {
        Write-Host "El usuario $base ya existia: su clave es la que se dio al crearlo (en el .env del proyecto)." -ForegroundColor Yellow
        Write-Host "  Si la perdiste, una nueva:  .\bin\start\Start-MariaDB.bat -CrearBase -Nombre $base -NuevaClave" -ForegroundColor Gray
    }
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
exit 0
