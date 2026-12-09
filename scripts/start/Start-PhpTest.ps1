#Requires -Version 5.1
<#
.SYNOPSIS
    Start-PhpTest.ps1 - Ejecuta las pruebas de un proyecto PHP (PHPUnit o Pest) y
    resume el resultado.
.DESCRIPTION
    Detecta el runner en vendor\bin (Pest si esta, si no PHPUnit) y lo corre con el
    PHP del kit. Al terminar, ademas de lo que imprime el runner, muestra una linea
    con cuantas pruebas pasan y cuantas fallan.
.PARAMETER Path
    La carpeta del proyecto. Por defecto, la actual.
.PARAMETER Version
    Usa esa linea de PHP (ej: -Version 8.3). Sin ella, la mas alta instalada que
    encaje con el composer.json del proyecto (o la mas reciente si no pide nada).
.EXAMPLE
    .\Start-PhpTest.ps1
.EXAMPLE
    .\Start-PhpTest.ps1 -Path C:\proyectos\mi-api
#>

param(
    [string]$Path,
    [string]$Version
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Pruebas PHP (PHPUnit / Pest)" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

# --------------------------------------------------------------------------
# Proyecto, PHP y runner
# --------------------------------------------------------------------------
$carpeta = if ([string]::IsNullOrWhiteSpace($Path)) { (Get-Location).Path } else { $Path.Trim().Trim('"') }
if (-not (Test-Path -LiteralPath $carpeta -PathType Container)) { Write-Host "No existe la carpeta: $carpeta" -ForegroundColor Red; Write-Host ""; exit 1 }
$carpeta = (Resolve-Path -LiteralPath $carpeta).ProviderPath

# El PHP que pide el composer.json del proyecto, o el mas reciente (Select-KitPhp).
$sel = Select-KitPhp -Version $Version -Proyecto $carpeta
if (-not (Write-KitPhpSeleccion -Seleccion $sel)) { exit 1 }
$elegido = $sel.Php
$phpExe = Join-Path $elegido.FullName 'php.exe'

$runner = Get-PhpTestRunner -Proyecto $carpeta
if (-not $runner) {
    Write-Host "No encuentro PHPUnit ni Pest en:" -ForegroundColor Red
    Write-Host "  $carpeta\vendor\bin"
    Write-Host ""
    Write-Host "Instala las dependencias del proyecto primero:  .\bin\start\Start-PhpProject.bat -Path `"$carpeta`"" -ForegroundColor White
    Write-Host ""
    exit 1
}

Write-Host "Proyecto: $carpeta" -ForegroundColor Gray
Write-Host "Runner  : $($runner.Runner)  (PHP $($elegido.Name -replace 'php-', ''))" -ForegroundColor Gray
Write-Host ""

# --------------------------------------------------------------------------
# Ejecutar (se captura para resumir; luego se vuelca tal cual)
# --------------------------------------------------------------------------
$script = Join-Path $carpeta $runner.Script
$sw = [Diagnostics.Stopwatch]::StartNew()
Push-Location -LiteralPath $carpeta
try {
    $r = Invoke-NativeCommand -FilePath $phpExe -Arguments @($script) -Quiet
}
finally { Pop-Location }
$sw.Stop()

# Lo que imprimio el runner, tal cual.
Write-Host ([string]$r.Output)

# --------------------------------------------------------------------------
# Resumen del kit
# --------------------------------------------------------------------------
$s = Get-PhpTestSummary -Salida ([string]$r.Output)
Write-Host ""
if ($s.Parseado) {
    if ($s.Fallos -eq 0) {
        Write-Log ("Todas pasan: {0} prueba(s), en {1:N0} s" -f $s.Total, $sw.Elapsed.TotalSeconds) "SUCCESS"
    }
    else {
        Write-Log ("Fallan {0} de {1} prueba(s). Arriba esta el detalle." -f $s.Fallos, $s.Total) "ERROR"
    }
}
else {
    # No se pudo leer el recuento: el codigo de salida manda.
    if ($r.ExitCode -eq 0) { Write-Log "Las pruebas pasaron." "SUCCESS" }
    else { Write-Log "Hay pruebas que fallan (codigo $($r.ExitCode)). Arriba esta el detalle." "ERROR" }
}
Write-Host ""
exit $r.ExitCode
