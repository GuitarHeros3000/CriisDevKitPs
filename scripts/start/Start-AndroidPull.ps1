#Requires -Version 5.1
<#
.SYNOPSIS
    Start-AndroidPull.ps1 - Trae un archivo del telefono al PC (adb pull), o abre
    un shell de adb en el telefono.
.DESCRIPTION
    Usa el telefono que ya este abierto (el emulador del kit) o, con -Usb, uno de
    verdad conectado por cable. No arranca ni instala nada.

    adb no puede leer el almacen privado de otra app (/data/data/<paquete>) sin
    root; para archivos de ahi, en una app depurable, usa el shell con
    'run-as <paquete>'. Lo normal -/sdcard, Download, archivos que la app deja
    accesibles- se trae sin mas.
.PARAMETER Remoto
    La ruta del archivo o carpeta EN EL TELEFONO (p. ej. /sdcard/Download/x.txt).
.PARAMETER Local
    La carpeta del PC donde dejarlo. Por defecto, la carpeta actual.
.PARAMETER Shell
    En vez de traer un archivo, abre un shell interactivo de adb en el telefono.
.PARAMETER Usb
    Un telefono de verdad por USB aunque haya un emulador abierto. Sin
    ninguno abierto, el movil conectado se usa solo, sin -Usb.
.PARAMETER Serie
    Con -Usb y varios conectados, cual (su serie de "adb devices").
.EXAMPLE
    .\Start-AndroidPull.ps1 -Remoto /sdcard/Download/informe.pdf
.EXAMPLE
    .\Start-AndroidPull.ps1 -Remoto /sdcard/Download/datos.db -Local C:\tmp
.EXAMPLE
    .\Start-AndroidPull.ps1 -Shell
#>

param(
    [string]$Remoto,
    [string]$Local,
    [switch]$Shell,
    [switch]$Usb,
    [string]$Serie
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Android.ps1")

Write-Log "========================================" "INFO"
Write-Log $(if ($Shell) { "  Shell de adb" } else { "  Traer un archivo del telefono" }) "INFO"
Write-Log "========================================" "INFO"

if (-not $Shell -and [string]::IsNullOrWhiteSpace($Remoto)) {
    Write-Log "Di que traer:  -Remoto /sdcard/Download/archivo   (o -Shell para un shell)" "ERROR"; exit 1
}

$adb = Join-Path $AndroidSdk 'platform-tools\adb.exe'
if (-not (Test-Path -LiteralPath $adb)) {
    Write-Log "No esta adb (platform-tools): instalalo con  .\bin\setup\Setup-AndroidEnv.bat" "ERROR"; exit 1
}

# Las mismas variables que el shell del kit (ANDROID_AVD_HOME, ADB_MDNS...).
$e = Get-AndroidEnvironment -Sdk $AndroidSdk -Jdk (Get-KitJdkForAndroid)
foreach ($k in $e.Variables.Keys) { Set-Item -LiteralPath "Env:\$k" -Value $e.Variables[$k] }

$sel = Resolve-AndroidDeviceSerie -Adb $adb -Usb:$Usb -Serie $Serie
if (-not $sel.Serie) { Write-Log $sel.Motivo "ERROR"; exit 1 }
$serie = $sel.Serie

# --------------------------------------------------------------------------
# Shell interactivo
# --------------------------------------------------------------------------
if ($Shell) {
    Write-Log "Abriendo un shell en $serie. Escribe 'exit' para salir." "SUCCESS"
    Write-Host ""
    # En primer plano: hereda la consola, asi que el shell es interactivo.
    & $adb -s $serie shell
    exit $LASTEXITCODE
}

# --------------------------------------------------------------------------
# Traer el archivo (adb pull)
# --------------------------------------------------------------------------
$destino = if ([string]::IsNullOrWhiteSpace($Local)) { (Get-Location).Path } else { $Local.Trim().Trim('"') }
if (-not (Test-Path -LiteralPath $destino)) {
    try { New-Item -ItemType Directory -Path $destino -Force | Out-Null }
    catch { Write-Log "No se pudo crear la carpeta de destino: $destino" "ERROR"; exit 1 }
}
$destino = (Resolve-Path -LiteralPath $destino).ProviderPath

Write-Log "Trayendo '$Remoto' de $serie a $destino..."
$r = Invoke-NativeCommand -FilePath $adb -Arguments @('-s', $serie, 'pull', $Remoto.Trim(), $destino) -Quiet
if ($r.ExitCode -ne 0) {
    Write-Log "No se pudo traer: $($r.Output.Trim())" "ERROR"
    Write-Log "  Comprueba la ruta en el telefono. Si es de la carpeta privada de una app (/data/data/...), usa -Shell y 'run-as <paquete>'." "WARN"
    exit 1
}

Write-Host ""
Write-Log "Traido a:" "SUCCESS"
Write-Host "  $destino" -ForegroundColor White
$resumen = @([string]($r.Output) -split "`r?`n" | Where-Object { $_ -match '(?i)pulled|bytes' } | Select-Object -First 1)
if ($resumen) { Write-Host "  $($resumen.Trim())" -ForegroundColor Gray }
Write-Host ""
exit 0
