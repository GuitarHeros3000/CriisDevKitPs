#Requires -Version 5.1
<#
.SYNOPSIS
    Start-PhpServer.ps1 - Levanta el servidor web de desarrollo de PHP (php -S)
    sobre un proyecto.
.DESCRIPTION
    Usa el PHP del kit (con su php.ini: extensiones y CA) para servir un proyecto
    en el navegador, sin montar Apache ni Nginx. Si el proyecto tiene una carpeta
    'public' (Laravel, Symfony, Slim), sirve esa. Para con Ctrl+C.

    El servidor embebido de PHP es SOLO para desarrollo: atiende de uno en uno y
    no esta pensado para produccion.
.PARAMETER Path
    La carpeta del proyecto. Por defecto, la actual.
.PARAMETER Direccion
    La IP/host donde escuchar. Por defecto 127.0.0.1 (solo este equipo). Pon
    0.0.0.0 para que se vea desde otros equipos de la red.
.PARAMETER Puerto
    El puerto. Por defecto 8000.
.PARAMETER Docroot
    Fuerza la carpeta que se sirve, en vez de deducirla (public o la raiz).
.PARAMETER Version
    Usa esa linea de PHP (ej: -Version 8.3) en vez de la mas reciente instalada.
.EXAMPLE
    .\Start-PhpServer.ps1
.EXAMPLE
    .\Start-PhpServer.ps1 -Path C:\proyectos\mi-api -Puerto 8080
#>

param(
    [string]$Path,
    [string]$Direccion = '127.0.0.1',
    [int]$Puerto = 8000,
    [string]$Docroot,
    [string]$Version
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Servidor web de desarrollo (php -S)" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

# --------------------------------------------------------------------------
# El proyecto y el PHP
# --------------------------------------------------------------------------
$carpeta = if ([string]::IsNullOrWhiteSpace($Path)) { (Get-Location).Path } else { $Path.Trim().Trim('"') }
if (-not (Test-Path -LiteralPath $carpeta -PathType Container)) { Write-Host "No existe la carpeta: $carpeta" -ForegroundColor Red; Write-Host ""; exit 1 }
$carpeta = (Resolve-Path -LiteralPath $carpeta).ProviderPath

$phps = @(Get-InstalledPhp | Sort-Object { try { [version]($_.Name -replace 'php-', '') } catch { [version]'0.0' } } -Descending)
if ($phps.Count -eq 0) {
    Write-Host "No hay PHP instalado." -ForegroundColor Red
    Write-Host "  Instalalo:  .\bin\setup\Setup-PhpEnv.bat" -ForegroundColor White
    Write-Host ""
    exit 1
}
$elegido = $phps[0]
if (-not [string]::IsNullOrWhiteSpace($Version)) {
    $m = @($phps | Where-Object { ($_.Name -replace 'php-', '') -eq $Version })
    if (-not $m.Count) { Write-Host "PHP $Version no esta instalado." -ForegroundColor Red; Write-Host ""; exit 1 }
    $elegido = $m[0]
}
$phpExe = Join-Path $elegido.FullName 'php.exe'

# --------------------------------------------------------------------------
# Docroot y arranque
# --------------------------------------------------------------------------
$raiz = if ([string]::IsNullOrWhiteSpace($Docroot)) { Get-PhpServerDocroot -Proyecto $carpeta } else { $Docroot.Trim().Trim('"') }
if (-not (Test-Path -LiteralPath $raiz -PathType Container)) { Write-Host "No existe la carpeta que servir: $raiz" -ForegroundColor Red; Write-Host ""; exit 1 }
$raiz = (Resolve-Path -LiteralPath $raiz).ProviderPath

$bind = "${Direccion}:$Puerto"
$urlHost = if ($Direccion -eq '0.0.0.0') { 'localhost' } else { $Direccion }

Write-Host "PHP      : $($elegido.Name)" -ForegroundColor Gray
Write-Host "Sirviendo: $raiz" -ForegroundColor Gray
if ($raiz -ne $carpeta) { Write-Host "           (la subcarpeta public del proyecto)" -ForegroundColor DarkGray }
Write-Host ""
Write-Host "Abre en el navegador:" -ForegroundColor Yellow
Write-Host "  http://${urlHost}:$Puerto" -ForegroundColor White
if ($Direccion -eq '0.0.0.0') { Write-Host "  (y desde otros equipos de la red, con la IP de este)" -ForegroundColor DarkGray }
Write-Host ""
Write-Host "Para el servidor con Ctrl+C." -ForegroundColor Gray
Write-Host ""

# En primer plano: php se queda sirviendo hasta Ctrl+C. Usa el php.ini de al lado
# de php.exe, que es el que preparo el kit (extensiones y CA).
& $phpExe '-S' $bind '-t' $raiz
exit $LASTEXITCODE
