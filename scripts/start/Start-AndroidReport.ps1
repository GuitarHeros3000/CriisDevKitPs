#Requires -Version 5.1
<#
.SYNOPSIS
    Start-AndroidReport.ps1 - Un .zip con lo que pide un ticket de la app: el
    registro, el ultimo crash, los datos del telefono y de la app, y una foto de
    la pantalla.
.DESCRIPTION
    Lo que se pregunta siempre en un ticket de una app ("que version?", "en que
    movil?", "que Android?", "tienes el registro?") ya contestado, en un archivo
    para adjuntar:

      RESUMEN.txt        el telefono, la app (version, si estaba abierta), los
                         ajustes de prueba (tema, letra, red...) y el principio
                         del ultimo crash
      registro-app.txt   solo lo de la app
      registro.txt       todo el registro del telefono (con un emulador)
      crash.txt          el ultimo crash de la app, con toda su traza
      app.txt            lo que Android sabe de la app (version, permisos...)
      pantalla.png       lo que se veia al hacer el informe
      bugreport.zip      con -Completo, el informe completo de Android

    En el registro se enmascaran las claves de las URL y las cabeceras
    Authorization y Cookie; lo demas que escriba la app va tal cual. Con un
    movil de verdad no va el registro entero (lleva lo de todas sus apps), solo
    lo de la app, salvo -TodoElRegistro.

    Por defecto lo deja junto a los informes del Doctor, en
    %LOCALAPPDATA%\CriisDevKit\informes.
.PARAMETER Paquete
    La app (com.empresa.app). Por defecto, la del ultimo proyecto compilado.
.PARAMETER Path
    El proyecto del que sacar la app, si no es el ultimo.
.PARAMETER Salida
    Donde dejarlo: una carpeta (dentro, con nombre por la app y la fecha) o un
    archivo .zip.
.PARAMETER Completo
    Anade el bugreport de Android (adb bugreport): todo lo del telefono. Tarda
    de uno a tres minutos y pesa decenas de MB; para cuando el ticket lo pida.
.PARAMETER TodoElRegistro
    Con un movil de verdad, mete tambien el registro entero (por defecto solo
    va lo de la app).
.PARAMETER SinPantalla
    Sin la foto de la pantalla (si se ve algo que no deba ir en el ticket).
.PARAMETER Usb
    Un telefono de verdad por USB aunque haya un emulador abierto. Sin
    ninguno abierto, el movil conectado se usa solo, sin -Usb.
.PARAMETER Serie
    Con -Usb y varios conectados, cual (su serie de "adb devices").
.EXAMPLE
    .\Start-AndroidReport.ps1
.EXAMPLE
    .\Start-AndroidReport.ps1 -Salida C:\temp\ticket-4821.zip
.EXAMPLE
    .\Start-AndroidReport.ps1 -Usb -Completo
#>

param(
    [string]$Paquete,
    [string]$Path,
    [string]$Salida,
    [switch]$Completo,
    [switch]$TodoElRegistro,
    [switch]$SinPantalla,
    [switch]$Usb,
    [string]$Serie
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Android.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Project.ps1")

Write-Log "========================================" "INFO"
Write-Log "  Informe de la app para un ticket" "INFO"
Write-Log "========================================" "INFO"

$adb = Join-Path $AndroidSdk 'platform-tools\adb.exe'
if (-not (Test-Path -LiteralPath $adb)) {
    Write-Log "No esta adb (platform-tools): instalalo con  .\bin\setup\Setup-AndroidEnv.bat" "ERROR"; exit 1
}
$e = Get-AndroidEnvironment -Sdk $AndroidSdk -Jdk (Get-KitJdkForAndroid)
foreach ($k in $e.Variables.Keys) { Set-Item -LiteralPath "Env:\$k" -Value $e.Variables[$k] }

if ([string]::IsNullOrWhiteSpace($Paquete)) {
    $Paquete = Get-AndroidPaqueteDelProyecto -Path $Path
    if (-not $Paquete) {
        Write-Log "No se sabe de que app (aun no hay una APK compilada): el informe va sin su parte." "WARN"
        Write-Log "  Para decirlo:  -Paquete com.empresa.app" "WARN"
    }
}

$sel = Resolve-AndroidDeviceSerie -Adb $adb -Usb:$Usb -Serie $Serie
if (-not $sel.Serie) { Write-Log $sel.Motivo "ERROR"; exit 1 }
$serie = $sel.Serie

if ($Completo) {
    Write-Log "Con el bugreport de Android: tarda de uno a tres minutos." "INFO"
    # $sel.Usb y no -Usb: sin emulador abierto, el movil por cable se elige solo.
    if ($sel.Usb) { Write-Log "  Lleva TODO lo del movil (cuentas, redes wifi, otras apps): mandalo solo si el ticket lo pide." "WARN" }
}

$destino = Get-AndroidInformeFile -Salida $Salida -Paquete $Paquete
Write-Log "Juntando el informe de $serie$(if ($Paquete) { " ($Paquete)" })..."
try {
    $r = New-AndroidInforme -Adb $adb -Serie $serie -Paquete $Paquete -Destino $destino -TodoElRegistro:$TodoElRegistro -Completo:$Completo -SinPantalla:$SinPantalla
}
catch {
    Write-Log "No se pudo hacer el informe: $($_.Exception.Message)" "ERROR"; exit 1
}

Write-Host ""
foreach ($p in $r.Pasos) {
    $marca = if ($p.Ok) { '[ok]' } else { '[--]' }
    Write-Host ("  {0} {1,-10} {2}" -f $marca, $p.Que, $p.Detalle) -ForegroundColor $(if ($p.Ok) { 'Gray' } else { 'Yellow' })
}
if ($r.Crash) {
    $primera = @(@("$($r.Crash)" -split "`r?`n") | Where-Object { $_ -match 'Exception|Error' -and $_ -notmatch '^FATAL EXCEPTION' })[0]
    Write-Host ("  {0} {1,-10} {2}" -f '[!!]', 'Crash', $(if ($primera) { $primera.Trim() } else { 'hay uno (en crash.txt)' })) -ForegroundColor Red
}
else { Write-Host ("  {0} {1,-10} {2}" -f '[ok]', 'Crash', 'ninguno en el registro') -ForegroundColor Gray }
Write-Host ""

$tam = (Get-Item -LiteralPath $r.Archivo).Length
# En la carpeta de los informes (sin -Salida) se quedan los ultimos; donde lo
# mande el usuario no se toca nada.
if ([string]::IsNullOrWhiteSpace($Salida)) { [void](Remove-AndroidInformesViejos) }
Write-Log ("Guardado: {0}  ({1:N0} KB)" -f $r.Archivo, ($tam / 1KB)) "SUCCESS"
Write-Log "  La carpeta: $(Split-Path -Parent $r.Archivo)" "INFO"
Write-Host ""
Write-Host "  Antes de mandarlo: van enmascaradas las claves de las URL y las cabeceras Authorization" -ForegroundColor Gray
Write-Host "  y Cookie, pero lo demas que escriba tu app en el registro (correos, datos) va tal cual." -ForegroundColor Gray
Write-Host ""
exit 0
