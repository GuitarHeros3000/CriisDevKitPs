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
.PARAMETER Cobertura
    Mide ademas la cobertura: que lineas de tu codigo ejecutan las pruebas y
    cuales no, en un informe HTML que se abre al terminar. Con Xdebug en modo
    cobertura: si el php.ini no lo carga, solo para esta vez (y si no esta, lo
    baja como la opcion 85). Tarda mas que sin ella.
.PARAMETER SinAbrir
    Con -Cobertura, no abre el informe al terminar (dice donde esta).
.EXAMPLE
    .\Start-PhpTest.ps1
.EXAMPLE
    .\Start-PhpTest.ps1 -Path C:\proyectos\mi-api
.EXAMPLE
    .\Start-PhpTest.ps1 -Cobertura
#>

param(
    [string]$Path,
    [string]$Version,
    [switch]$Cobertura,
    [switch]$SinAbrir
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
$carpeta = Resolve-PhpProyecto -Path $Path; if (-not $carpeta) { exit 1 }

# El PHP que pide el composer.json del proyecto, o el mas reciente (Select-KitPhp).
$sel = Select-KitPhp -Version $Version -Proyecto $carpeta
if (-not (Write-KitPhpSeleccion -Seleccion $sel)) { exit 1 }
$elegido = $sel.Php
$phpExe = Join-Path $elegido.FullName 'php.exe'
# Sin Xdebug mientras dura (va mas rapido); si tienes XDEBUG_MODE puesto, el tuyo.
# Con -Cobertura, al reves: Xdebug en modo cobertura (cargado solo para esta vez
# si el php.ini no lo carga).
$conXdebug = @()
if ($Cobertura) {
    $xd = Enable-PhpXdebugCobertura -PhpPath $elegido.FullName
    if ($xd.Error) { Write-Log $xd.Error "ERROR"; exit 1 }
    $conXdebug = @($xd.Argumentos)
}
else { $null = Disable-PhpXdebug -PhpPath $elegido.FullName }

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

# La cobertura: el informe fuera del proyecto, rehecho cada vez; y si su
# phpunit.xml no dice que codigo medir, las carpetas de su composer.json.
$cobArgs = @()
if ($Cobertura) {
    $informe = Get-PhpCoberturaCarpeta -Proyecto $carpeta
    if (Test-Path -LiteralPath $informe) { Remove-Item -LiteralPath $informe -Recurse -Force }
    New-Item -ItemType Directory -Path $informe -Force | Out-Null
    $resumen = Join-Path $informe 'cobertura.txt'
    $filtros = @()
    if (-not (Test-PhpUnitConFiltro -Proyecto $carpeta)) {
        $cj = Join-Path $carpeta 'composer.json'
        $rutas = @(Get-ComposerAutoloadRutas -Json $(if (Test-Path -LiteralPath $cj) { [IO.File]::ReadAllText($cj) }) -Proyecto $carpeta)
        if (-not $rutas.Count) { $rutas = @('src', 'app' | Where-Object { Test-Path -LiteralPath (Join-Path $carpeta $_) -PathType Container }) }
        $filtros = @($rutas | ForEach-Object { Join-Path $carpeta $_ })
        if ($filtros.Count) { Write-Host "Cobertura de: $($rutas -join ', ')  (el phpunit.xml no dice que medir; son las del composer.json)" -ForegroundColor Gray }
    }
    $cobArgs = @(Get-PhpCoberturaArgs -Html $informe -Texto $resumen -Filtros $filtros)
    Write-Host "Con cobertura (Xdebug): tarda mas que sin ella." -ForegroundColor Gray
}
Write-Host ""

# --------------------------------------------------------------------------
# Ejecutar (se captura para resumir; luego se vuelca tal cual)
# --------------------------------------------------------------------------
$script = Join-Path $carpeta $runner.Script
$sw = [Diagnostics.Stopwatch]::StartNew()
Push-Location -LiteralPath $carpeta
try {
    $r = Invoke-NativeCommand -FilePath $phpExe -Arguments (@($conXdebug) + @($script) + @($cobArgs)) -Quiet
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

# --------------------------------------------------------------------------
# La cobertura
# --------------------------------------------------------------------------
if ($Cobertura) {
    $c = $null
    if (Test-Path -LiteralPath $resumen) { $c = ConvertFrom-PhpCoberturaTexto -Texto ([IO.File]::ReadAllText($resumen)) }
    $indice = Join-Path $informe 'index.html'
    if ($c) {
        Write-Log ("Cobertura: {0}% de las lineas ({1} de {2}){3}{4}" -f $c.Lineas, $c.LineasCubiertas, $c.LineasTotal,
            $(if ($null -ne $c.Metodos) { "; metodos $($c.Metodos)%" }), $(if ($null -ne $c.Clases) { ", clases $($c.Clases)%" })) "INFO"
    }
    if (Test-Path -LiteralPath $indice) {
        Write-Log "  El informe (en verde lo que ejecutan las pruebas, en rojo lo que no): $indice" "INFO"
        if (-not $SinAbrir) { try { Start-Process -FilePath $indice | Out-Null } catch { } }
    }
    else {
        Write-Log "No salio el informe de cobertura." "WARN"
        $pista = Get-PhpCoberturaPista -Salida ([string]$r.Output)
        if ($pista) { Write-Log "  $pista" "WARN" }
    }
}
Write-Host ""
exit $r.ExitCode
