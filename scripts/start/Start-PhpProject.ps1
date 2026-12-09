#Requires -Version 5.1
<#
.SYNOPSIS
    Start-PhpProject.ps1 - Prepara un proyecto PHP con Composer: instala sus
    dependencias, o empieza uno nuevo de un framework.
.DESCRIPTION
    Usa el Composer del kit (con su cache, su CA y, si hay, el proxy de la empresa,
    puestos al vuelo) sin tener que abrir antes el shell.

    Sin -Nuevo: 'composer install' en un proyecto que ya tiene composer.json.
    Con -Nuevo <framework>: 'composer create-project' del framework (laravel,
    symfony o slim) en la carpeta -Path.
.PARAMETER Path
    Con install, la carpeta del proyecto (por defecto la actual). Con -Nuevo, la
    carpeta NUEVA donde crear el proyecto.
.PARAMETER Nuevo
    Empieza un proyecto nuevo de ese framework: laravel, symfony o slim.
.PARAMETER Version
    Usa esa linea de PHP (ej: -Version 8.3). Sin ella, para instalar, la mas alta
    instalada que encaje con el composer.json del proyecto; con -Nuevo (aun no
    hay composer.json), la mas reciente.
.EXAMPLE
    .\Start-PhpProject.ps1
.EXAMPLE
    .\Start-PhpProject.ps1 -Path C:\proyectos\mi-api
.EXAMPLE
    .\Start-PhpProject.ps1 -Nuevo laravel -Path C:\proyectos\blog
#>

param(
    [string]$Path,
    [string]$Nuevo,
    [string]$Version
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Preparar un proyecto PHP (Composer)" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

# --------------------------------------------------------------------------
# El PHP y su Composer
# --------------------------------------------------------------------------
# Para instalar las dependencias, el PHP que pide su composer.json: con uno que no
# encaja, 'composer install' falla por los requisitos de plataforma. Un proyecto
# nuevo (-Nuevo) aun no tiene composer.json: el mas reciente.
$proyectoPhp = if ([string]::IsNullOrWhiteSpace($Nuevo)) {
    if ([string]::IsNullOrWhiteSpace($Path)) { (Get-Location).Path } else { $Path.Trim().Trim('"') }
} else { $null }
$sel = Select-KitPhp -Version $Version -Proyecto $proyectoPhp
if (-not (Write-KitPhpSeleccion -Seleccion $sel)) { exit 1 }
$elegido = $sel.Php
$phpExe = Join-Path $elegido.FullName 'php.exe'
$phar   = Join-Path $elegido.FullName 'composer.phar'
if (-not (Test-Path -LiteralPath $phar)) {
    Write-Host "No esta Composer (composer.phar) en $($elegido.Name)." -ForegroundColor Red
    Write-Host "  Reinstala:  .\bin\setup\Setup-PhpEnv.bat" -ForegroundColor White
    Write-Host ""
    exit 1
}

# El mismo entorno que el shell del kit (ver Write-PhpShell): config y cache
# dentro del kit, la CA, y el proxy de la empresa si lo hay. Composer solo lee el
# proxy del entorno, asi que se le pone aqui al vuelo.
$env:COMPOSER_HOME      = $ComposerHome
$env:COMPOSER_CACHE_DIR = $ComposerCacheDir
$env:COMPOSER_CAFILE    = Get-PhpCafile -PhpPath $elegido.FullName
$proxyUrl = Get-ComposerProxyUrl -Proxy (Resolve-DownloadProxy -Uri ([Uri]"https://repo.packagist.org"))
if ($proxyUrl) { $env:HTTP_PROXY = $proxyUrl; $env:HTTPS_PROXY = $proxyUrl }

# --------------------------------------------------------------------------
# Crear uno nuevo, o instalar las dependencias
# --------------------------------------------------------------------------
if (-not [string]::IsNullOrWhiteSpace($Nuevo)) {
    $pkg = Get-ComposerCreatePackage -Framework $Nuevo
    if (-not $pkg) {
        Write-Host "No conozco el framework '$Nuevo'. Los que puedo empezar: laravel, symfony, slim." -ForegroundColor Red
        Write-Host ""
        exit 1
    }
    if ([string]::IsNullOrWhiteSpace($Path)) { Write-Host "Di la carpeta nueva del proyecto:  -Nuevo $Nuevo -Path C:\ruta" -ForegroundColor Red; Write-Host ""; exit 1 }
    $destino = $Path.Trim().Trim('"')
    Write-Host "Creando un proyecto $Nuevo ($pkg) en:" -ForegroundColor Yellow
    Write-Host "  $destino" -ForegroundColor White
    Write-Host ""
    & $phpExe $phar 'create-project' $pkg $destino
    $rc = $LASTEXITCODE
}
else {
    $carpeta = if ([string]::IsNullOrWhiteSpace($Path)) { (Get-Location).Path } else { $Path.Trim().Trim('"') }
    if (-not (Test-Path -LiteralPath $carpeta -PathType Container)) { Write-Host "No existe la carpeta: $carpeta" -ForegroundColor Red; Write-Host ""; exit 1 }
    $carpeta = (Resolve-Path -LiteralPath $carpeta).ProviderPath
    if (-not (Test-Path -LiteralPath (Join-Path $carpeta 'composer.json'))) {
        Write-Host "No hay composer.json en:" -ForegroundColor Red
        Write-Host "  $carpeta"
        Write-Host ""
        Write-Host "Para empezar uno nuevo:  -Nuevo laravel|symfony|slim -Path <carpeta>" -ForegroundColor White
        Write-Host ""
        exit 1
    }
    Write-Host "Instalando las dependencias (composer install) en:" -ForegroundColor Yellow
    Write-Host "  $carpeta" -ForegroundColor White
    Write-Host ""
    & $phpExe $phar 'install' '--working-dir' $carpeta
    $rc = $LASTEXITCODE
}

Write-Host ""
if ($rc -eq 0) { Write-Log "Listo." "SUCCESS" }
else { Write-Log "Composer termino con error (codigo $rc). Arriba esta el detalle." "ERROR" }
Write-Host ""
exit $rc
