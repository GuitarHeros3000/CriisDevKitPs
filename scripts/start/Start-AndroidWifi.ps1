#Requires -Version 5.1
<#
.SYNOPSIS
    Start-AndroidWifi.ps1 - Conecta un movil de verdad por Wi-Fi, sin cable.
.DESCRIPTION
    Dos maneras:
      - Android 11 o mas, sin cable: en el movil, Opciones de desarrollador >
        Depuracion inalambrica > Vincular dispositivo con codigo. Con la IP y el
        puerto que pone ahi y el codigo de 6 cifras (-Emparejar y -Codigo), y el
        puerto de "Direccion IP y puerto" de la pantalla de Depuracion
        inalambrica (-Conectar). Emparejar se hace una vez por PC: las
        siguientes, basta -Conectar.
      - Cualquier Android, con el cable USB una vez (-DesdeUsb): lo pone a
        escuchar por Wi-Fi (adb tcpip 5555) y se conecta a su IP. Despues se
        puede quitar el cable, hasta que el movil se reinicie.

    Conectado, las opciones del telefono lo usan como a un movil por USB: solo,
    si no hay ningun emulador abierto; si lo hay, con -Usb. El PC y el movil
    tienen que estar en la misma red: si la Wi-Fi de la empresa no deja que los
    equipos se vean, conecta el PC al punto de acceso del movil.

    Solo salen conexiones del PC al movil: no se abre ningun puerto en el PC ni
    salta el aviso del firewall.

    Sin nada, dice que moviles hay conectados por Wi-Fi.
.PARAMETER Conectar
    IP:puerto del movil (p. ej. 192.168.1.20:41235). Con -Emparejar basta el
    puerto: la IP es la misma.
.PARAMETER Emparejar
    IP:puerto de "Vincular dispositivo con codigo" (no es el de conectar).
.PARAMETER Codigo
    El codigo de 6 cifras de "Vincular dispositivo con codigo".
.PARAMETER DesdeUsb
    Con el movil conectado por cable: lo pasa a Wi-Fi.
.PARAMETER Serie
    Con -DesdeUsb y varios moviles por cable, cual (su serie de "adb devices").
.PARAMETER Desconectar
    Desconecta el movil de -Conectar o, sin el, todos los que haya por Wi-Fi.
.EXAMPLE
    .\Start-AndroidWifi.ps1 -Emparejar 192.168.1.20:37099 -Codigo 123456 -Conectar 41235
.EXAMPLE
    .\Start-AndroidWifi.ps1 -Conectar 192.168.1.20:41235
.EXAMPLE
    .\Start-AndroidWifi.ps1 -DesdeUsb
.EXAMPLE
    .\Start-AndroidWifi.ps1 -Desconectar
#>

param(
    [string]$Conectar,
    [string]$Emparejar,
    [string]$Codigo,
    [switch]$DesdeUsb,
    [string]$Serie,
    [switch]$Desconectar
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Android.ps1")

Write-Log "========================================" "INFO"
Write-Log "  Movil por Wi-Fi" "INFO"
Write-Log "========================================" "INFO"

$adb = Initialize-AndroidAdb
if (-not $adb) { exit 1 }

function Invoke-Adb { param([string[]]$A) return (Invoke-NativeCommand -FilePath $adb -Arguments $A -Quiet) }
function Get-MovilesWifi { return @(Get-AndroidUsbDevices -Adb $adb | Where-Object { Test-AndroidSerieWifi -Serie $_.Serie }) }
function Write-FalloAdb {
    # Lo que dijo adb, y en claro por que suele pasar.
    param([string]$Que, [AllowEmptyString()][string]$Salida)
    Write-Log $Que "ERROR"
    foreach ($l in @("$Salida" -split "`r?`n" | Where-Object { $_.Trim() })) { Write-Host "    $($l.Trim())" -ForegroundColor DarkGray }
    $pista = Get-AndroidWifiPista -Salida $Salida
    if ($pista) { Write-Log "  $pista" "WARN" }
}

# --------------------------------------------------------------------------
# Desconectar
# --------------------------------------------------------------------------
if ($Desconectar) {
    if ($Conectar) {
        $una = ConvertTo-AndroidWifiDireccion -Texto $Conectar
        if (-not $una) { Write-Log "'$Conectar' no es una direccion IP:puerto (p. ej. 192.168.1.20:41235)." "ERROR"; exit 1 }
        $quitar = @($una)
    }
    else { $quitar = @(Get-MovilesWifi | ForEach-Object { $_.Serie }) }
    if (-not $quitar.Count) { Write-Log "No hay ningun movil conectado por Wi-Fi." "INFO"; exit 0 }
    foreach ($q in $quitar) {
        [void](Invoke-Adb @('disconnect', $q))
        Write-Log "Desconectado: $q" "SUCCESS"
    }
    exit 0
}

# --------------------------------------------------------------------------
# Emparejar (Android 11 o mas): una vez por PC
# --------------------------------------------------------------------------
$ipEmparejada = $null
if ($Emparejar) {
    $par = ConvertTo-AndroidWifiDireccion -Texto $Emparejar
    if (-not $par) { Write-Log "'$Emparejar' no es una direccion IP:puerto: es la que pone 'Vincular dispositivo con codigo' (p. ej. 192.168.1.20:37099)." "ERROR"; exit 1 }
    $cifras = "$Codigo".Trim()
    if ($cifras -notmatch '^\d{6}$') { Write-Log "Falta el codigo de 6 cifras de 'Vincular dispositivo con codigo':  -Codigo 123456" "ERROR"; exit 1 }
    Write-Log "Emparejando con $par..."
    $r = Invoke-Adb @('pair', $par, $cifras)
    if ((Get-AdbWifiResultado -Salida $r.Output) -ne 'emparejado') { Write-FalloAdb -Que "No se pudo emparejar con $par." -Salida $r.Output; exit 1 }
    Write-Log "Emparejado: este PC ya no necesita codigo para ese movil." "SUCCESS"
    $ipEmparejada = $par.Split(':')[0]
    if (-not $Conectar) {
        Write-Log "Ahora conecta con el puerto de 'Direccion IP y puerto' (arriba en Depuracion inalambrica):" "INFO"
        Write-Log "  .\bin\start\Start-AndroidWifi.bat -Conectar $($ipEmparejada):<puerto>" "INFO"
        exit 0
    }
}

# --------------------------------------------------------------------------
# Desde el cable (cualquier Android): adb tcpip y su IP
# --------------------------------------------------------------------------
if ($DesdeUsb) {
    $porCable = @(Get-AndroidUsbDevices -Adb $adb | Where-Object { -not (Test-AndroidSerieWifi -Serie $_.Serie) })
    $sel = Select-AndroidUsbDevice -Dispositivos $porCable -Serie $Serie
    if (-not $sel.Serie) { Write-Log $sel.Motivo "ERROR"; exit 1 }
    $ip = Get-AndroidWifiIp -Salida ([string](Invoke-Adb @('-s', $sel.Serie, 'shell', 'ip', '-f', 'inet', 'addr', 'show', 'wlan0')).Output)
    if (-not $ip) { Write-Log "El movil $($sel.Serie) no esta en ninguna Wi-Fi: conectalo a la misma red que el PC y reintenta." "ERROR"; exit 1 }
    Write-Log "Poniendo el movil $($sel.Serie) a escuchar por Wi-Fi (puerto $AndroidWifiPuertoTcpip)..."
    $r = Invoke-Adb @('-s', $sel.Serie, 'tcpip', "$AndroidWifiPuertoTcpip")
    if ($r.ExitCode -ne 0) { Write-FalloAdb -Que "El movil no se dejo pasar a Wi-Fi." -Salida $r.Output; exit 1 }
    # El adb del movil se reinicia para escuchar por la red.
    Start-Sleep -Seconds 2
    $Conectar = "$($ip):$AndroidWifiPuertoTcpip"
}

# --------------------------------------------------------------------------
# Conectar
# --------------------------------------------------------------------------
if ($Conectar) {
    $direccion = ConvertTo-AndroidWifiDireccion -Texto $Conectar -Ip $ipEmparejada
    if (-not $direccion) { Write-Log "'$Conectar' no es una direccion IP:puerto (p. ej. 192.168.1.20:41235)$(if ($ipEmparejada) { ' ni un puerto' })." "ERROR"; exit 1 }
    Write-Log "Conectando con $direccion..."
    $r = Invoke-Adb @('connect', $direccion)
    if ((Get-AdbWifiResultado -Salida $r.Output) -eq 'fallo') { Write-FalloAdb -Que "No se pudo conectar con $direccion." -Salida $r.Output; exit 1 }

    # Recien conectado puede salir "offline" un momento.
    $movil = $null
    for ($i = 0; $i -lt 10; $i++) {
        $movil = @(Get-MovilesWifi | Where-Object { $_.Serie -eq $direccion })[0]
        if ($movil -and $movil.Estado -ne 'offline') { break }
        Start-Sleep -Milliseconds 500
    }
    if (-not $movil -or $movil.Estado -eq 'offline') { Write-Log "Conecto, pero el movil no responde: mira que la depuracion (USB o inalambrica) siga activa y reintenta." "ERROR"; exit 1 }
    if ($movil.Estado -eq 'unauthorized') { Write-Log "En la pantalla del movil, acepta 'Permitir depuracion' y reintenta." "ERROR"; exit 1 }

    Set-AndroidWifiUltima -Direccion $direccion
    Write-Log "Conectado: $direccion$(if ($movil.Modelo) { " ($($movil.Modelo))" })." "SUCCESS"
    if ($DesdeUsb) { Write-Log "  Ya puedes quitar el cable (vale hasta que el movil se reinicie)." "INFO" }
    Write-Log "  Las opciones del telefono lo usan como a un movil por USB: solo, si no hay emulador abierto; si lo hay, con -Usb." "INFO"
    Write-Log "  Para desconectarlo:  .\bin\start\Start-AndroidWifi.bat -Desconectar" "INFO"
    exit 0
}

# --------------------------------------------------------------------------
# Sin nada: los que hay
# --------------------------------------------------------------------------
$hay = @(Get-MovilesWifi)
if ($hay.Count) {
    Write-Log "Conectados por Wi-Fi:" "INFO"
    foreach ($d in $hay) { Write-Host ("    {0}  {1}{2}" -f $d.Serie, $d.Estado, $(if ($d.Modelo) { "  ($($d.Modelo))" })) }
}
else { Write-Log "No hay ningun movil conectado por Wi-Fi." "INFO" }
$ultima = Get-AndroidWifiUltima
if ($ultima -and -not @($hay | Where-Object { $_.Serie -eq $ultima }).Count) {
    Write-Log "  La ultima vez:  .\bin\start\Start-AndroidWifi.bat -Conectar $ultima" "INFO"
}
if (-not $hay.Count) {
    Write-Log "  Android 11 o mas:  -Emparejar <IP:puerto> -Codigo <6 cifras> -Conectar <puerto>  (Depuracion inalambrica)" "INFO"
    Write-Log "  Cualquier Android, con el cable una vez:  -DesdeUsb" "INFO"
}
exit 0
