#Requires -Version 5.1
<#
.SYNOPSIS
    Start-PhpLint.ps1 - Revisa un proyecto PHP SIN ejecutarlo: sintaxis de los
    .php (php -l) y el composer.json (composer validate).
.DESCRIPTION
    Pasa "php -l" a cada .php del proyecto (menos lo de vendor y node_modules, que
    es de terceros) para cazar errores de sintaxis, y valida el composer.json con
    Composer. No ejecuta nada del codigo: es rapido y seguro. Usa el PHP del kit.
.PARAMETER Path
    La carpeta del proyecto. Por defecto, la actual.
.PARAMETER Version
    Usa esa linea de PHP (ej: -Version 8.3) en vez de la mas reciente instalada.
.PARAMETER Paralelo
    Revisa varios archivos a la vez (un php por nucleo, como mucho 8). En un
    proyecto grande tarda bastante menos; el resultado es el mismo. Por defecto,
    uno tras otro: en un portatil justo, varios php a la vez lo pueden dejar
    lento mientras dura.
.EXAMPLE
    .\Start-PhpLint.ps1
.EXAMPLE
    .\Start-PhpLint.ps1 -Path C:\proyectos\mi-api
.EXAMPLE
    .\Start-PhpLint.ps1 -Paralelo
#>

param(
    [string]$Path,
    [string]$Version,
    [switch]$Paralelo
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Revisar un proyecto PHP (sin ejecutarlo)" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

# --------------------------------------------------------------------------
# Proyecto y PHP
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

$problemas = 0

# --------------------------------------------------------------------------
# 1. Sintaxis de los .php (php -l)
# --------------------------------------------------------------------------
$raizLen = $carpeta.TrimEnd('\').Length + 1
$ficheros = @(Get-ChildItem -LiteralPath $carpeta -Recurse -Filter '*.php' -File -ErrorAction SilentlyContinue |
    Where-Object { -not (Test-PhpLintExcluida -Relativa $_.FullName.Substring($raizLen)) })

# Por defecto uno tras otro; -Paralelo reparte los archivos entre varios php.
$hilos = if ($Paralelo) { Get-PhpLintHilos } else { 1 }
Write-Host "Revisando la sintaxis de $($ficheros.Count) archivo(s) .php$(if ($hilos -gt 1) { " ($hilos a la vez)" })..." -ForegroundColor Yellow
$sw = [Diagnostics.Stopwatch]::StartNew()
$resultados = @(Invoke-PhpLint -Php $phpExe -Archivos @($ficheros | ForEach-Object { $_.FullName }) -Hilos $hilos)
$sw.Stop()
$malos = @($resultados | Where-Object { -not $_.Ok } | ForEach-Object {
    [PSCustomObject]@{ Ruta = $_.Archivo.Substring($raizLen); Error = $_.Error }
})
if ($malos.Count -eq 0) {
    Write-Log ("Sintaxis correcta en los {0} archivo(s) ({1:N1} s)." -f $ficheros.Count, $sw.Elapsed.TotalSeconds) "SUCCESS"
    if (-not $Paralelo -and $ficheros.Count -ge 200) {
        Write-Log "  Con tantos archivos, revisarlos a la vez tarda menos:  .\bin\start\Start-PhpLint.bat -Path `"$carpeta`" -Paralelo" "INFO"
    }
}
else {
    $problemas += $malos.Count
    Write-Log "$($malos.Count) archivo(s) con errores de sintaxis:" "ERROR"
    foreach ($b in $malos) {
        Write-Host "    - $($b.Ruta)" -ForegroundColor Red
        Write-Host "        $($b.Error)" -ForegroundColor DarkGray
    }
}

# --------------------------------------------------------------------------
# 2. composer.json (composer validate)
# --------------------------------------------------------------------------
Write-Host ""
$composer = Join-Path $carpeta 'composer.json'
$phar = Join-Path $elegido.FullName 'composer.phar'
if (-not (Test-Path -LiteralPath $composer)) {
    Write-Log "No hay composer.json: no se valida (no es un proyecto Composer)." "INFO"
}
elseif (-not (Test-Path -LiteralPath $phar)) {
    Write-Log "No esta Composer para validar el composer.json (reinstala con Setup-PhpEnv)." "WARN"
}
else {
    Write-Host "Validando el composer.json (composer validate)..." -ForegroundColor Yellow
    $env:COMPOSER_HOME = $ComposerHome
    $v = Invoke-NativeCommand -FilePath $phpExe -Arguments @($phar, 'validate', '--no-check-publish', '--working-dir', $carpeta) -Quiet
    Write-Host ([string]$v.Output).Trim()
    if ($v.ExitCode -eq 0) { Write-Log "composer.json valido." "SUCCESS" }
    else { $problemas++; Write-Log "composer.json con avisos o errores (arriba el detalle)." "ERROR" }
}

Write-Host ""
if ($problemas -eq 0) { Write-Log "Todo en orden: nada que revisar." "SUCCESS" }
else { Write-Log "$problemas cosa(s) que mirar." "ERROR" }
Write-Host ""
exit $(if ($problemas -gt 0) { 1 } else { 0 })
