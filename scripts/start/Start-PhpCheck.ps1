#Requires -Version 5.1
<#
.SYNOPSIS
    Start-PhpCheck.ps1 - Revisa que el PHP del kit tenga las extensiones que pide
    el composer.json de un proyecto.
.DESCRIPTION
    Lee el composer.json de la carpeta del proyecto, saca las extensiones que
    declara (las claves "ext-*" de require y require-dev) y las compara con las
    que trae activas el PHP instalado (php -m). Avisa de las que falten y recuerda
    como rehacer el php.ini. No modifica nada: solo lee.
.PARAMETER Path
    La carpeta del proyecto (la que tiene composer.json). Por defecto, la actual.
.PARAMETER Version
    Revisa contra esa linea de PHP (ej: -Version 8.3) en vez de la mas reciente
    instalada.
.PARAMETER Outdated
    Ademas, lista las dependencias con version nueva (composer outdated). Esto SI
    va a la red (consulta Packagist) y necesita el proyecto con 'composer install'
    hecho; por eso no va por defecto. Solo informa, no toca nada.
.EXAMPLE
    .\Start-PhpCheck.ps1
.EXAMPLE
    .\Start-PhpCheck.ps1 -Path C:\proyectos\mi-api -Outdated
#>

param(
    [string]$Path,
    [string]$Version,
    [switch]$Outdated
)

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  PHP - extensiones que pide el proyecto" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

# --------------------------------------------------------------------------
# El proyecto y su composer.json
# --------------------------------------------------------------------------
$carpeta = if ([string]::IsNullOrWhiteSpace($Path)) { (Get-Location).Path } else { $Path.Trim().Trim('"') }
if (-not (Test-Path -LiteralPath $carpeta)) {
    Write-Host "No existe la carpeta: $carpeta" -ForegroundColor Red
    Write-Host ""
    exit 1
}
$composer = Join-Path $carpeta 'composer.json'
if (-not (Test-Path -LiteralPath $composer)) {
    Write-Host "No hay composer.json en:" -ForegroundColor Red
    Write-Host "  $carpeta"
    Write-Host ""
    Write-Host "Dale la carpeta del proyecto (la que tiene composer.json)." -ForegroundColor White
    Write-Host ""
    exit 1
}
Write-Host "Proyecto:" -ForegroundColor Yellow
Write-Host "  $carpeta" -ForegroundColor Gray

$composerTxt = [IO.File]::ReadAllText($composer)
$necesita = Get-ComposerRequiredExtensions -Json $composerTxt
if ($null -eq $necesita) {
    Write-Host ""
    Write-Host "El composer.json no se pudo leer (no es JSON valido)." -ForegroundColor Red
    Write-Host ""
    exit 1
}

# --------------------------------------------------------------------------
# El PHP contra el que se compara
# --------------------------------------------------------------------------
$phps = @(Get-InstalledPhp | Sort-Object { try { [version]($_.Name -replace 'php-', '') } catch { [version]'0.0' } } -Descending)
if ($phps.Count -eq 0) {
    Write-Host ""
    Write-Host "No hay PHP instalado con el que comparar." -ForegroundColor Red
    Write-Host "Instalalo:  .\bin\setup\Setup-PhpEnv.bat" -ForegroundColor White
    Write-Host ""
    exit 1
}
$elegido = $phps[0]
if (-not [string]::IsNullOrWhiteSpace($Version)) {
    $m = @($phps | Where-Object { ($_.Name -replace 'php-', '') -eq $Version })
    if (-not $m.Count) { Write-Host ""; Write-Host "PHP $Version no esta instalado." -ForegroundColor Red; Write-Host ""; exit 1 }
    $elegido = $m[0]
}
$exe = Join-Path $elegido.FullName 'php.exe'
$ver = (Invoke-NativeCommand -FilePath $exe -Arguments @('-r', 'echo PHP_VERSION;') -Quiet).Output.Trim()
Write-Host "PHP:" -ForegroundColor Yellow
Write-Host ("  {0}  (PHP {1})" -f $elegido.Name, $ver) -ForegroundColor Gray
Write-Host ""

# --------------------------------------------------------------------------
# Comparar
# --------------------------------------------------------------------------
$problemas = 0

# La version de PHP que pide el proyecto (la clave "php" del composer.json).
$restr = Get-ComposerPhpConstraint -Json $composerTxt
if ($restr) {
    if (Test-PhpVersionSatisface -Version $ver -Restriccion $restr) {
        Write-Host ("Version de PHP: pide '{0}' y tienes {1}: encaja." -f $restr, $ver) -ForegroundColor Green
    }
    else {
        $problemas++
        Write-Host ("Version de PHP: pide '{0}' y tienes {1}: NO encaja." -f $restr, $ver) -ForegroundColor Red
        Write-Host "  Composer se quejara. Instala o usa esa linea:  .\bin\setup\Setup-PhpEnv.bat -PhpVersion <x.y>" -ForegroundColor Gray
    }
    Write-Host ""
}

# Las extensiones (ext-*).
if ($necesita.Count -eq 0) {
    Write-Host "El composer.json no pide ninguna extension concreta (ext-*)." -ForegroundColor Green
}
else {
    $activas = Get-PhpInstalledExtensions -Salida ([string](Invoke-NativeCommand -FilePath $exe -Arguments @('-m') -Quiet).Output)
    $faltan  = Get-PhpMissingExtensions -Activas $activas -Necesita $necesita

    Write-Host ("El proyecto pide {0} extension(es): {1}" -f $necesita.Count, (($necesita | Sort-Object) -join ', '))
    if ($faltan.Count -eq 0) {
        Write-Host "Todas estan activas en este PHP." -ForegroundColor Green
    }
    else {
        $problemas += $faltan.Count
        Write-Host ("Faltan {0}: {1}" -f $faltan.Count, (($faltan | Sort-Object) -join ', ')) -ForegroundColor Red
        Write-Host "Composer fallara (o fallara en tiempo de ejecucion) sin ellas." -ForegroundColor Yellow
        Write-Host "Si son de las que trae el kit, rehaz el php.ini reinstalando:" -ForegroundColor Gray
        Write-Host "  .\bin\setup\Setup-PhpEnv.bat -Force" -ForegroundColor White
        Write-Host "Si no, activala a mano en el php.ini de:" -ForegroundColor Gray
        Write-Host "  $($elegido.FullName)" -ForegroundColor Gray
    }
}

# --------------------------------------------------------------------------
# Dependencias con version nueva (composer outdated). Solo con -Outdated: va a
# la red y necesita vendor\ (composer install hecho). Solo informa.
# --------------------------------------------------------------------------
if ($Outdated) {
    Write-Host ""
    $phar = Join-Path $elegido.FullName 'composer.phar'
    if (-not (Test-Path -LiteralPath $phar)) {
        Write-Host "No esta Composer para mirar las dependencias (reinstala con Setup-PhpEnv)." -ForegroundColor Yellow
    }
    elseif (-not (Test-Path -LiteralPath (Join-Path $carpeta 'vendor'))) {
        Write-Host "No hay vendor\: haz antes 'composer install' (opcion 76) para poder comparar versiones." -ForegroundColor Yellow
    }
    else {
        Write-Host "Dependencias con version nueva (composer outdated)..." -ForegroundColor Yellow
        $env:COMPOSER_HOME      = $ComposerHome
        $env:COMPOSER_CACHE_DIR = $ComposerCacheDir
        $env:COMPOSER_CAFILE    = Get-PhpCafile -PhpPath $elegido.FullName
        $proxyUrl = Get-ComposerProxyUrl -Proxy (Resolve-DownloadProxy -Uri ([Uri]"https://repo.packagist.org"))
        if ($proxyUrl) { $env:HTTP_PROXY = $proxyUrl; $env:HTTPS_PROXY = $proxyUrl }

        $o = Invoke-NativeCommand -FilePath $exe -Arguments @($phar, 'outdated', '--format=json', '--no-interaction', '--working-dir', $carpeta) -Quiet
        $viejas = @(Get-ComposerOutdated -Json ([string]$o.Output))
        if (-not $viejas.Count) {
            Write-Host "  Todo al dia (o nada que comparar)." -ForegroundColor Green
        }
        else {
            Write-Host ("  {0} con version nueva:" -f $viejas.Count) -ForegroundColor White
            foreach ($d in $viejas) { Write-Host ("    - {0}  {1} -> {2}" -f $d.Nombre, $d.Actual, $d.Ultima) -ForegroundColor Gray }
            Write-Host "  (solo informativo; actualizalas con 'composer update' cuando quieras)" -ForegroundColor DarkGray
        }
    }
}

Write-Host ""
exit $(if ($problemas -gt 0) { 1 } else { 0 })
