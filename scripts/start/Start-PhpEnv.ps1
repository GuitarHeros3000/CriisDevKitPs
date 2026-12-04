#Requires -Version 5.1
<#
.SYNOPSIS
    Start-PhpEnv.ps1 - Abre el shell de PHP (y Composer) de la version instalada.
.PARAMETER Version
    Abre esa linea concreta en vez de la mas reciente (ej: -Version 8.3).
#>

param(
    [string]$Version
)

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  PHP y Composer" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

$phps = @(Get-InstalledPhp | Sort-Object { try { [version]($_.Name -replace 'php-', '') } catch { [version]'0.0' } } -Descending)
if ($phps.Count -eq 0) {
    Write-Host "No hay PHP instalado." -ForegroundColor Red
    Write-Host ""
    Write-Host "Instalalo:  .\bin\setup\Setup-PhpEnv.bat" -ForegroundColor White
    Write-Host ""
    exit 1
}

Write-Host "Instalado:" -ForegroundColor Yellow
foreach ($p in $phps) { Write-Host "  $($p.Name)" -ForegroundColor Green; Write-Host "    $($p.FullName)" -ForegroundColor Gray }

$elegido = $phps[0]
if (-not [string]::IsNullOrWhiteSpace($Version)) {
    $m = @($phps | Where-Object { ($_.Name -replace 'php-', '') -eq $Version })
    if (-not $m.Count) { Write-Host ""; Write-Host "PHP $Version no esta instalado." -ForegroundColor Red; Write-Host ""; exit 1 }
    $elegido = $m[0]
}

$tag = ($elegido.Name -replace 'php-', '') -replace '\.', ''
$shell = Join-Path $elegido.FullName "php$tag-shell.bat"
if (-not (Test-Path -LiteralPath $shell)) {
    Write-Host ""
    Write-Host "Falta el shell: $shell" -ForegroundColor Red
    Write-Host "Vuelve a ejecutar Setup-PhpEnv.bat para regenerarlo." -ForegroundColor White
    Write-Host ""
    exit 1
}

Write-Host ""
Write-Host "Abriendo shell de $($elegido.Name)..." -ForegroundColor Cyan
Write-Host ""
Start-Process cmd -ArgumentList "/k", """$shell"""
