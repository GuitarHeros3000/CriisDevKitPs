#Requires -Version 5.1
<#
.SYNOPSIS
    Start-AndroidCapture.ps1 - Una foto o un video de la pantalla del telefono, a un archivo.
.DESCRIPTION
    Guarda lo que se ve en el telefono (el emulador del kit, o uno de verdad por
    USB) en un archivo, para un ticket o para ensenar un fallo:

      - una foto (PNG), al instante; o
      - una grabacion (MP4) de hasta -Segundos (el telefono no graba mas de 180 s
        de una vez).

    Por defecto lo deja en Imagenes\CriisDevKit-Android con un nombre por la fecha.
    Con -Salida se elige la carpeta o el archivo.
.PARAMETER Video
    Graba un video (MP4) en vez de una foto.
.PARAMETER Segundos
    Cuanto graba, como mucho (con -Video). Por defecto 30; el tope del telefono
    es 180.
.PARAMETER Salida
    Donde guardarlo: una carpeta (dentro, con nombre por la fecha) o un archivo
    concreto. Por defecto, Imagenes\CriisDevKit-Android.
.PARAMETER Usb
    En un telefono de verdad conectado por USB, no en el emulador.
.PARAMETER Serie
    Que telefono, si hay varios (el serie de "adb devices").
.EXAMPLE
    .\Start-AndroidCapture.ps1
.EXAMPLE
    .\Start-AndroidCapture.ps1 -Video -Segundos 20
.EXAMPLE
    .\Start-AndroidCapture.ps1 -Salida C:\temp\pantalla.png
#>

param(
    [switch]$Video,

    [int]$Segundos = 30,

    [string]$Salida,

    [switch]$Usb,

    [string]$Serie
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
# El SDK de Android (ver su cabecera: no lo carga Common).
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Android.ps1")

Write-Log "========================================" "INFO"
Write-Log $(if ($Video) { "  Grabar la pantalla del telefono" } else { "  Foto de la pantalla del telefono" }) "INFO"
Write-Log "========================================" "INFO"

$adb = Join-Path $AndroidSdk 'platform-tools\adb.exe'
if (-not (Test-Path -LiteralPath $adb)) { Write-Log "No esta adb: abre el telefono primero (Start-AndroidEmulator), o compila la app (Start-AndroidApp)." "ERROR"; exit 1 }
$e = Get-AndroidEnvironment -Sdk $AndroidSdk
foreach ($k in $e.Variables.Keys) { Set-Item -LiteralPath "Env:\$k" -Value $e.Variables[$k] }

# Que telefono. Con -Usb, el de verdad conectado. Si no, uno de los del kit si
# hay alguno abierto (con otros al lado, el primero de la lista no tiene por que
# ser el bueno).
if ($Usb) {
    $sel = Select-AndroidUsbDevice -Dispositivos @(Get-AndroidUsbDevices -Adb $adb) -Serie $Serie
    if (-not $sel.Serie) { Write-Log $sel.Motivo "ERROR"; exit 1 }
    $serie = $sel.Serie
}
else {
    $emus = @(Get-AndroidEmulators -Adb $adb)
    if (-not $emus.Count) { Write-Log "No hay ningun telefono abierto: abrelo primero (Start-AndroidEmulator), o si es de verdad por USB usa -Usb." "ERROR"; exit 1 }
    $casa = $AndroidAvdHome.TrimEnd('\') + '\'
    $nuestros = @($emus | Where-Object { $_.Avd -and $_.Avd.StartsWith($casa, [StringComparison]::OrdinalIgnoreCase) })
    $candidatos = if ($nuestros.Count) { $nuestros } else { $emus }
    $serie = $candidatos[0].Serie
}

$destino = Get-AndroidCaptureFile -Salida $Salida -Video:$Video
$dir = Split-Path -Parent $destino
if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }

if ($Video) {
    # Se graba a un archivo DENTRO del telefono y luego se trae (pull): screenrecord
    # no sabe escribir fuera. Un nombre propio para no pisar nada del usuario.
    $enTel = '/sdcard/criisdevkit-captura.mp4'
    Invoke-NativeCommand -FilePath $adb -Arguments @('-s', $serie, 'shell', 'rm', '-f', $enTel) -Quiet | Out-Null
    Write-Log "Grabando hasta $([Math]::Min(180, [Math]::Max(1, $Segundos))) s (no toques esta ventana)..."
    $r = Invoke-NativeCommand -FilePath $adb -Arguments (@('-s', $serie) + (Get-AndroidScreenrecordArgs -DevicePath $enTel -Segundos $Segundos)) -Quiet
    if ($r.ExitCode -ne 0) { Write-Log "No se pudo grabar: $($r.Output.Trim())" "ERROR"; exit 1 }
    # Antes de traerlo, que el telefono termine de cerrar el MP4.
    Start-Sleep -Seconds 1
    $p = Invoke-NativeCommand -FilePath $adb -Arguments @('-s', $serie, 'pull', $enTel, $destino) -Quiet
    Invoke-NativeCommand -FilePath $adb -Arguments @('-s', $serie, 'shell', 'rm', '-f', $enTel) -Quiet | Out-Null
    if (-not (Test-Path -LiteralPath $destino)) { Write-Log "No se pudo traer el video del telefono: $($p.Output.Trim())" "ERROR"; exit 1 }
}
else {
    # exec-out y no "shell screencap -p > archivo": por "shell", Windows mete un
    # \r antes de cada \n y el PNG sale corrupto. exec-out da los bytes tal cual.
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $adb
    $psi.Arguments = "-s $serie exec-out screencap -p"
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.CreateNoWindow = $true
    $proc = [System.Diagnostics.Process]::Start($psi)
    $fs = [System.IO.File]::Create($destino)
    try { $proc.StandardOutput.BaseStream.CopyTo($fs) } finally { $fs.Dispose(); $proc.WaitForExit() }
    if ($proc.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $destino) -or (Get-Item -LiteralPath $destino).Length -eq 0) {
        Remove-Item -LiteralPath $destino -Force -ErrorAction SilentlyContinue
        Write-Log "No se pudo hacer la foto (codigo $($proc.ExitCode))." "ERROR"; exit 1
    }
}

$tam = (Get-Item -LiteralPath $destino).Length
Write-Log ("Guardado: {0}  ({1:N0} KB)" -f $destino, ($tam / 1KB)) "SUCCESS"
# Que sea facil abrir la carpeta para adjuntarlo a un ticket.
Write-Log "  La carpeta: $dir" "INFO"
exit 0
