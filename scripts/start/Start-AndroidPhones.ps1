#Requires -Version 5.1
<#
.SYNOPSIS
    Start-AndroidPhones.ps1 - Ver, borrar o rehacer los telefonos virtuales del kit.
.DESCRIPTION
    Sin nada, LISTA los telefonos virtuales con su RAM, su pantalla y si tienen
    sesion guardada (arranque rapido). Con -Borrar quita uno; con -Rehacer lo
    vuelve a crear con otra RAM o tamano (sobre la misma imagen de Android).

    No toca el SDK ni la imagen de Android (esa la comparten los telefonos):
    borrar un telefono solo quita su definicion y sus datos.
.PARAMETER Borrar
    El telefono (p. ej. kit-api26) a quitar.
.PARAMETER Rehacer
    El telefono a rehacer. Se borra y se recrea sobre su misma imagen, con la RAM
    y el tamano que se le pasen (o los que tenia). Pierde la sesion guardada y sus
    datos: arrancara de cero la primera vez.
.PARAMETER Ram
    Con -Rehacer, la RAM en MB (p. ej. 2048). Por defecto, la que tenia.
.PARAMETER Ancho
.PARAMETER Alto
    Con -Rehacer, el tamano de pantalla en pixeles. Por defecto, el que tenia.
.PARAMETER Force
    No pedir confirmacion al borrar o rehacer.
.EXAMPLE
    .\Start-AndroidPhones.ps1
.EXAMPLE
    .\Start-AndroidPhones.ps1 -Borrar kit-api26
.EXAMPLE
    .\Start-AndroidPhones.ps1 -Rehacer kit-api34 -Ram 2048
#>

param(
    [string]$Borrar,
    [string]$Rehacer,
    [int]$Ram,
    [int]$Ancho,
    [int]$Alto,
    [switch]$Force
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Android.ps1")

Write-Log "========================================" "INFO"
Write-Log "  Telefonos virtuales del kit" "INFO"
Write-Log "========================================" "INFO"

# Solo para ver si un telefono esta abierto: sin adb la lista sale igual.
$adb = Get-AndroidAdbPath

function Get-ConfigDe {
    param([string]$Avd)
    $cfg = Join-Path $AndroidAvdHome "$Avd.avd\config.ini"
    if (-not (Test-Path -LiteralPath $cfg)) { return $null }
    return ConvertFrom-AvdConfig -Texto ([IO.File]::ReadAllText($cfg))
}

function Test-EstaAbierto {
    param([string]$Avd)
    if (-not (Test-Path -LiteralPath $adb)) { return $false }
    $quiero = (Join-Path $AndroidAvdHome "$Avd.avd").TrimEnd('\')
    return [bool](@(Get-AndroidEmulators -Adb $adb | Where-Object { $_.Avd -eq $quiero }).Count)
}

$avds = @(Get-AndroidAvds)

# --------------------------------------------------------------------------
# Borrar
# --------------------------------------------------------------------------
if ($Borrar) {
    if ($avds -notcontains $Borrar) { Write-Log "No hay ningun telefono '$Borrar'. Hay: $(if ($avds.Count) { $avds -join ', ' } else { 'ninguno' })" "ERROR"; exit 1 }
    if (Test-EstaAbierto -Avd $Borrar) { Write-Log "$Borrar esta abierto: cierralo (la X de su ventana) y repite." "ERROR"; exit 1 }
    if (-not $Force) {
        Write-Host ""
        Write-Host "Se va a borrar el telefono '$Borrar' y sus datos (no la imagen de Android)." -ForegroundColor Yellow
        if ((Read-Host "Confirmas? (escribe SI)") -ne 'SI') { Write-Host "Cancelado." -ForegroundColor Yellow; exit 0 }
    }
    if (Remove-AndroidAvd -Nombre $Borrar) { Write-Log "Borrado: $Borrar" "SUCCESS" }
    else { Write-Log "No habia nada que borrar de $Borrar." "WARN" }
    exit 0
}

# --------------------------------------------------------------------------
# Rehacer
# --------------------------------------------------------------------------
if ($Rehacer) {
    if ($avds -notcontains $Rehacer) { Write-Log "No hay ningun telefono '$Rehacer'. Hay: $(if ($avds.Count) { $avds -join ', ' } else { 'ninguno' })" "ERROR"; exit 1 }
    if (Test-EstaAbierto -Avd $Rehacer) { Write-Log "$Rehacer esta abierto: cierralo y repite." "ERROR"; exit 1 }
    $cfg = Get-ConfigDe -Avd $Rehacer
    if (-not $cfg -or -not $cfg.Imagen) { Write-Log "No se pudo leer la configuracion de $Rehacer (su config.ini)." "ERROR"; exit 1 }
    $nRam   = if ($Ram -gt 0) { $Ram } elseif ($cfg.Ram) { $cfg.Ram } else { 1536 }
    $nAncho = if ($Ancho -gt 0) { $Ancho } elseif ($cfg.Ancho) { $cfg.Ancho } else { 720 }
    $nAlto  = if ($Alto -gt 0) { $Alto } elseif ($cfg.Alto) { $cfg.Alto } else { 1280 }
    if (-not $Force) {
        Write-Host ""
        Write-Host "Se va a REHACER '$Rehacer' (RAM $nRam MB, $nAncho`x$nAlto). Pierde su sesion y sus datos." -ForegroundColor Yellow
        if ((Read-Host "Confirmas? (escribe SI)") -ne 'SI') { Write-Host "Cancelado." -ForegroundColor Yellow; exit 0 }
    }
    Remove-AndroidAvd -Nombre $Rehacer | Out-Null
    $tag = switch (($cfg.Imagen -split ';')[2]) { 'google_apis' { 'Google APIs' } 'google_apis_playstore' { 'Google Play' } default { 'Default Android System Image' } }
    New-AndroidAvd -Nombre $Rehacer -AvdHome $AndroidAvdHome -ImagePath $cfg.Imagen -TagNombre $tag -RamMb $nRam -Ancho $nAncho -Alto $nAlto | Out-Null
    Write-Log "Rehecho: $Rehacer (RAM $nRam MB, $nAncho x $nAlto). Arrancara de cero la primera vez." "SUCCESS"
    exit 0
}

# --------------------------------------------------------------------------
# Listar
# --------------------------------------------------------------------------
if (-not $avds.Count) {
    Write-Host ""
    Write-Log "No hay ningun telefono virtual todavia. Se crea solo al compilar y abrir una app (opcion 60), o con Setup-AndroidEnv -Emulador." "INFO"
    exit 0
}
Write-Host ""
foreach ($a in $avds) {
    $cfg = Get-ConfigDe -Avd $a
    $snap = if (Test-AndroidHasSnapshot -Avd $a) { 'arranque rapido: si' } else { 'arranque rapido: no (la primera vez tarda)' }
    # $memoria y no $ram: $ram ES el parametro -Ram ([int]), y "1536 MB" no es
    # un numero. La lista reventaba en cuanto habia un telefono.
    $memoria = if ($cfg -and $cfg.Ram) { "$($cfg.Ram) MB" } else { '?' }
    $pant = if ($cfg -and $cfg.Ancho) { "$($cfg.Ancho)x$($cfg.Alto)" } else { '?' }
    $img = if ($cfg -and $cfg.Imagen) { ($cfg.Imagen -replace '^system-images;', '') } else { '?' }
    $abierto = if (Test-EstaAbierto -Avd $a) { '  [ABIERTO]' } else { '' }
    Write-Host ("  {0}{1}" -f $a, $abierto) -ForegroundColor Cyan
    Write-Host ("     RAM {0,-8}  pantalla {1,-10}  {2}" -f $memoria, $pant, $img) -ForegroundColor Gray
    Write-Host ("     {0}" -f $snap) -ForegroundColor DarkGray
}
Write-Host ""
Write-Host "  Borrar uno:  Start-AndroidPhones.bat -Borrar <nombre>" -ForegroundColor DarkGray
Write-Host "  Rehacer con otra RAM:  Start-AndroidPhones.bat -Rehacer <nombre> -Ram 2048" -ForegroundColor DarkGray
exit 0
