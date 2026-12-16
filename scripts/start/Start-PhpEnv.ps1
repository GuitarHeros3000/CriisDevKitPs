<#
.SYNOPSIS
    Start-PhpEnv.ps1 - Abre el shell de PHP (y Composer) de la version instalada.
.PARAMETER Version
    Abre esa linea concreta en vez de la mas reciente (ej: -Version 8.3).
#>
#Requires -Version 5.1

param(
    [string]$Version
)

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-Host ""
Write-KitTitulo "PHP y Composer"
Write-Host ""

# El shell no es de un proyecto: el mas reciente, o el de -Version.
$sel = Select-KitPhp -Version $Version
if ($sel.Todos.Count) {
    Write-Host "Instalado:" -ForegroundColor Yellow
    foreach ($p in $sel.Todos) { Write-Host "  $($p.Name)" -ForegroundColor Green; Write-Host "    $($p.FullName)" -ForegroundColor Gray }
    Write-Host ""
}
if (-not (Write-KitPhpSeleccion -Seleccion $sel)) { exit 1 }
$elegido = $sel.Php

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
# El shell hereda el PATH de aqui: con la Node del kit, npm y npx funcionan en el.
$null = Add-KitNodeAlPath
# Y el entorno: las credenciales de Composer (98) le llegan en memoria, sin pasar
# por el disco. Abierto con doble clic, sin la 81, Composer no las tiene y las pide.
$null = Use-ComposerCredenciales
Write-Host "Abriendo shell de $($elegido.Name)..." -ForegroundColor Cyan
Write-Host ""
Start-Process cmd -ArgumentList "/k", """$shell"""
