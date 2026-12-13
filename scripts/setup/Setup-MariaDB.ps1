#Requires -Version 5.1
<#
.SYNOPSIS
    Setup-MariaDB.ps1 - Instala MariaDB portable, sin admin y sin servicio, y deja
    preparados sus datos.
.DESCRIPTION
    Baja de mariadb.org el zip de Windows de la ultima version LTS (o la linea de
    -Version), lo comprueba contra el SHA-256 que publica su API, y lo deja en
    MariaDB\mariadb-X.Y, en la carpeta de trabajo.

    La primera vez prepara los datos en %LOCALAPPDATA%\CriisDevKit\mariadb-datos
    (no en la carpeta de trabajo: puede estar en OneDrive, y una base de datos
    abierta que se sincroniza se corrompe), con una clave de root al azar, el
    puerto 3306 (o el siguiente libre, si hay otro MySQL) y solo 127.0.0.1: no
    se ve desde la red ni salta el aviso del firewall.

    Despues: .\bin\start\Start-MariaDB.bat la arranca, la para, abre su consola y
    crea la base de datos de un proyecto (con su usuario y lo que va en el .env).
.PARAMETER Version
    La linea a instalar (ej: -Version 11.8). Por defecto, la LTS mas reciente.
.PARAMETER Force
    Reinstala los programas aunque ya esten (los datos no se tocan). Con
    -Quitar, no pregunta.
.PARAMETER Quitar
    Quita los programas (la para antes si esta en marcha). Los datos se quedan:
    para borrarlos, borra a mano su carpeta.
.EXAMPLE
    .\Setup-MariaDB.ps1
.EXAMPLE
    .\Setup-MariaDB.ps1 -Version 11.8
.EXAMPLE
    .\Setup-MariaDB.ps1 -Quitar
#>

param(
    [string]$Version,
    [switch]$Force,
    [switch]$Quitar
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-Log "========================================" "INFO"
Write-Log "  MariaDB, sin admin" "INFO"
Write-Log "========================================" "INFO"

$cnf = Join-Path $MariaDbDatos 'cliente.cnf'

# --------------------------------------------------------------------------
# -Quitar: los programas, no los datos
# --------------------------------------------------------------------------
if ($Quitar) {
    $hay = @(Get-MariaDbInstaladas)
    if (-not $hay.Count) { Write-Log "No hay nada que quitar: no hay MariaDB en $MariaDbRoot." "SUCCESS"; exit 0 }
    Write-Host "Se va a quitar:" -ForegroundColor Yellow
    Write-Host "  $MariaDbRoot  (los programas de MariaDB)"
    Write-Host "Se quedan tus datos (las bases de datos), en:" -ForegroundColor Yellow
    Write-Host "  $MariaDbDatos"
    Write-Host ""
    if (-not $Force) {
        if ((Read-Host "Confirmas? (escribe SI)") -ne 'SI') { Write-Host "Cancelado." -ForegroundColor Yellow; exit 0 }
    }
    if ((Test-Path -LiteralPath $cnf) -and (Test-MariaDbViva -Bin (Join-Path $hay[0].FullName 'bin') -Cnf $cnf)) {
        Write-Log "Esta en marcha: se para primero."
        if (-not (Stop-MariaDbServidor -Bin (Join-Path $hay[0].FullName 'bin') -Cnf $cnf)) { Write-Log "No se paro: no se quita nada." "ERROR"; exit 1 }
    }
    try { Remove-Item -LiteralPath $MariaDbRoot -Recurse -Force -ErrorAction Stop; Write-Log "Borrado: $MariaDbRoot" "SUCCESS" }
    catch { Write-Log "No se pudo borrar entero: cierra lo que lo use (su consola) y repite." "ERROR"; exit 1 }
    exit 0
}

# --------------------------------------------------------------------------
# Que version
# --------------------------------------------------------------------------
Write-Log "Buscando MariaDB $(if ($Version) { $Version } else { '(la LTS mas reciente)' })..."
$api = Invoke-JsonApi -Uri $MariaDbApi
if (-not $api) { Write-Log "No se pudo leer la lista de versiones de mariadb.org (red/proxy)." "ERROR"; exit 1 }
$linea = Select-MariaDbLinea -Lineas @($api.major_releases) -Version $Version
if (-not $linea) {
    Write-Log "No hay ninguna MariaDB $Version en mariadb.org." "ERROR"
    Write-Log "  Las LTS: $((@($api.major_releases) | Where-Object { $_.release_support_type -eq 'Long Term Support' } | ForEach-Object { $_.release_id }) -join ', ')" "INFO"
    exit 1
}
$rel = Invoke-JsonApi -Uri "$MariaDbApi$linea/latest/"
$zip = if ($rel) { Get-MariaDbZip -Respuesta $rel } else { $null }
if (-not $zip) { Write-Log "mariadb.org no da un zip de Windows con su SHA-256 para la $linea." "ERROR"; exit 1 }
Write-Log "  Elegida: MariaDB $($zip.Version)" "SUCCESS"

# --------------------------------------------------------------------------
# Los programas
# --------------------------------------------------------------------------
$destino = Join-Path $MariaDbRoot "mariadb-$linea"
$bin = Join-Path $destino 'bin'
$ya = Test-Path -LiteralPath (Join-Path $bin 'mariadbd.exe')
if ($ya -and -not $Force) {
    $tiene = Get-MariaDbVersionDe -Carpeta (Get-Item -LiteralPath $destino)
    Write-Log "Ya estaba MariaDB $tiene en $destino." "SUCCESS"
    if ($tiene -ne $zip.Version) { Write-Log "  Hay una nueva ($($zip.Version)):  .\bin\setup\Setup-MariaDB.bat -Version $linea -Force" "INFO" }
}
else {
    # Reinstalar con el servidor en marcha no puede: sus archivos estan en uso.
    if ($ya -and (Test-Path -LiteralPath $cnf) -and (Test-MariaDbViva -Bin $bin -Cnf $cnf)) {
        Write-Log "Esta en marcha: se para para poder reinstalarla (arrancala despues con Start-MariaDB.bat)."
        if (-not (Stop-MariaDbServidor -Bin $bin -Cnf $cnf)) { Write-Log "No se paro: no se reinstala." "ERROR"; exit 1 }
    }
    New-Item -ItemType Directory -Path $MariaDbRoot -Force | Out-Null
    $archivo = Join-Path $MariaDbRoot $zip.FileName
    if (-not (Invoke-Download -Uri $zip.Url -OutFile $archivo -Sha256 $zip.Sha256 -Description "MariaDB $($zip.Version) (mariadb.org)")) { exit 1 }
    try { Expand-ZipArchive -Path $archivo -Destino $destino -QuitarEnvoltorio }
    catch { Write-Log "No se pudo descomprimir: $($_.Exception.Message)" "ERROR"; exit 1 }
    finally { Remove-Item -LiteralPath $archivo -Force -ErrorAction SilentlyContinue }
    Set-Content -LiteralPath (Join-Path $destino '.criisdevkit-origen') -Value "downloads.mariadb.org $($zip.FileName)" -Encoding ASCII
    Write-Log "MariaDB $($zip.Version) en $destino" "SUCCESS"
}

# --------------------------------------------------------------------------
# Los datos, la primera vez
# --------------------------------------------------------------------------
if (Test-Path -LiteralPath (Join-Path $MariaDbDatos 'mysql')) {
    Write-Log "Los datos ya estaban: $MariaDbDatos (puerto $(Get-MariaDbPuerto))." "SUCCESS"
    $deLosDatos = Get-MariaDbVersionDatos
    if ($deLosDatos -and (Get-MariaDbLinea $deLosDatos) -ne $linea) {
        Write-Log "  Son de la $(Get-MariaDbLinea $deLosDatos): al arrancarla con esta, Start-MariaDB los pone al dia (mariadb-upgrade)." "INFO"
    }
}
else {
    # El puerto de siempre, salvo que ya lo use otro (un MySQL, XAMPP...).
    $puerto = Get-PuertoLibre -Desde $MariaDbPuertoPorDefecto
    if (-not $puerto) { Write-Log "No hay un puerto libre desde el $MariaDbPuertoPorDefecto." "ERROR"; exit 1 }
    if ($puerto -ne $MariaDbPuertoPorDefecto) { Write-Log "El $MariaDbPuertoPorDefecto lo usa otro programa: se usa el $puerto." "WARN" }
    $clave = New-MariaDbClave
    Write-Log "Preparando los datos en $MariaDbDatos..."
    New-Item -ItemType Directory -Path (Split-Path -Parent $MariaDbDatos) -Force | Out-Null
    $r = Invoke-NativeCommand -FilePath (Join-Path $bin 'mariadb-install-db.exe') -Arguments @("--datadir=$MariaDbDatos", "--password=$clave", "--port=$puerto", '--silent') -Quiet
    if ($r.ExitCode -ne 0) {
        Write-Log "mariadb-install-db fallo (codigo $($r.ExitCode)):" "ERROR"
        foreach ($l in @(([string]$r.Output) -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 8)) { Write-Host "    $l" -ForegroundColor DarkGray }
        exit 1
    }
    # El my.ini del kit (solo 127.0.0.1, utf8mb4...) en vez del que deja install-db,
    # y el archivo de cliente con la clave, para que los programas no la pidan.
    [IO.File]::WriteAllText((Join-Path $MariaDbDatos 'my.ini'), (Get-MariaDbIni -Datos $MariaDbDatos -Puerto $puerto))
    [IO.File]::WriteAllText($cnf, (Get-MariaDbClienteCnf -Clave $clave -Puerto $puerto))
    Set-MariaDbVersionDatos -Version $zip.Version
    Write-Log "Datos preparados (puerto $puerto, solo 127.0.0.1). La clave de root esta en $cnf." "SUCCESS"
}

Write-Host ""
Write-Host "Siguiente paso:" -ForegroundColor Cyan
Write-Host "  .\bin\start\Start-MariaDB.bat                                    arrancarla" -ForegroundColor White
Write-Host "  .\bin\start\Start-MariaDB.bat -CrearBase -Path C:\ruta\proyecto  la base de un proyecto y su .env" -ForegroundColor White
exit 0
