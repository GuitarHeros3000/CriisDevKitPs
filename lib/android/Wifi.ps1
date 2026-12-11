#Requires -Version 5.1
<#
    Android: un movil de verdad por Wi-Fi, sin cable (opcion 75).

    Con "adb pair" (Android 11 o mas, con el codigo de "Depuracion inalambrica")
    o con "adb tcpip" (cualquier Android, con el cable USB una vez), y despues
    "adb connect". Todo son conexiones que SALEN del PC hacia el movil: no se abre
    ningun puerto en el PC, asi que no salta el aviso del firewall, y adb sigue
    con ADB_MDNS=0 (sin buscar telefonos por la red).

    Un movil conectado asi sale en "adb devices" como 192.168.1.20:41235, y el
    kit lo trata como un movil por USB (todo lo que no es emulator-NNNN): las
    opciones del telefono lo usan sin cambiar nada.

    Parte de lib\Android.ps1, que es quien la carga (ver alli el orden).
#>

# La ultima direccion a la que se conecto, para volver a conectar sin escribirla.
$AndroidWifiUltima = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-wifi.txt'
# El puerto que se abre con "adb tcpip" (el de siempre de adb).
$AndroidWifiPuertoTcpip = 5555

function Test-AndroidSerieWifi {
    <#
        Si una serie de "adb devices" es de un movil por Wi-Fi: IP:puerto (con
        adb connect), o el nombre que le da adb cuando lo encuentra solo por la
        red (adb-XXXX._adb-tls-connect._tcp). Las de USB y las del emulador no
        llevan ":".
    #>
    param([AllowEmptyString()][string]$Serie)
    return ($Serie -match ':\d+$' -or $Serie -match '\._adb-tls-connect\._tcp')
}

function ConvertTo-AndroidWifiDireccion {
    <#
        Lo que se escribio como direccion del movil, como IP:puerto; o $null si
        no lo es. Con -Ip, basta el puerto (el de conectar, cuando la IP ya se
        dio para emparejar). Solo IPv4: el movil esta en la misma red local.
    #>
    param([AllowEmptyString()][string]$Texto, [string]$Ip)
    $t = "$Texto".Trim()
    if ($Ip -and $t -match '^\d{1,5}$') { $t = "$($Ip):$t" }
    $m = [regex]::Match($t, '^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3}):(\d{1,5})$')
    if (-not $m.Success) { return $null }
    foreach ($g in 1..4) { if ([int]$m.Groups[$g].Value -gt 255) { return $null } }
    $puerto = [int]$m.Groups[5].Value
    if ($puerto -lt 1 -or $puerto -gt 65535) { return $null }
    return $t
}

function Get-AndroidWifiIp {
    <#
        La IP del movil en su Wi-Fi, de lo que dice "ip -f inet addr show
        wlan0" (inet 192.168.1.20/24 ...). $null si no esta en ninguna.
    #>
    param([AllowEmptyString()][string]$Salida)
    foreach ($m in [regex]::Matches("$Salida", '\binet\s+(\d{1,3}(?:\.\d{1,3}){3})/\d+')) {
        if ($m.Groups[1].Value -notlike '127.*') { return $m.Groups[1].Value }
    }
    return $null
}

function Get-AdbWifiResultado {
    <#
        Que paso, de la salida de "adb pair" o "adb connect" (adb sale con 0
        tambien cuando no conecta, asi que se lee lo que dice): 'emparejado',
        'conectado', 'ya-estaba' o 'fallo'.
    #>
    param([AllowEmptyString()][string]$Salida)
    $s = "$Salida"
    if ($s -match '(?m)Successfully paired to') { return 'emparejado' }
    if ($s -match '(?m)^\s*already connected to') { return 'ya-estaba' }
    if ($s -match '(?m)^\s*connected to') { return 'conectado' }
    return 'fallo'
}

function Get-AndroidWifiPista {
    <#
        Por que no se pudo emparejar o conectar, en claro, de lo que dijo adb;
        $null si no es ninguno de los casos conocidos.
    #>
    param([AllowEmptyString()][string]$Salida)
    $s = "$Salida"
    # Los errores de red llegan en el idioma de Windows ("denego expresamente"):
    # se reconocen por su numero (10061...), no por el texto en ingles.
    if ($s -match '(?i)wrong password|incorrect') {
        return "El codigo no vale (o ya caduco): en el movil, vuelve a 'Vincular dispositivo con codigo' y usa el codigo y el puerto nuevos."
    }
    # Lo que dice adb pair cuando nadie contesta en ese puerto (comprobado con
    # adb 37): no es el codigo.
    if ($s -match '(?i)protocol fault|unable to start pairing') {
        return "No llega al puerto de vincular: la IP y el puerto son los de 'Vincular dispositivo con codigo', cambian cada vez que abres esa pantalla y tiene que seguir abierta. Y el PC y el movil, en la misma red."
    }
    if ($s -match '(?i)refused|10061') {
        return "El movil no escucha en ese puerto. El de conectar es el de 'Direccion IP y puerto' (arriba en Depuracion inalambrica), no el de vincular, y cambia cada vez que la activas."
    }
    if ($s -match '(?i)timed out|10060|no route|unreachable|10065|10051') {
        return "No llega al movil: el PC y el movil no estan en la misma red, o la Wi-Fi de la empresa no deja que los equipos se vean. Prueba con el PC conectado al punto de acceso del movil."
    }
    return $null
}

function Get-AndroidWifiUltima {
    <# La ultima direccion a la que se conecto (IP:puerto), o $null. #>
    param([string]$Archivo = $AndroidWifiUltima)
    if (-not (Test-Path -LiteralPath $Archivo)) { return $null }
    return (ConvertTo-AndroidWifiDireccion -Texto ([IO.File]::ReadAllText($Archivo)))
}

function Set-AndroidWifiUltima {
    <# Apunta la direccion a la que se acaba de conectar. #>
    param([Parameter(Mandatory=$true)][string]$Direccion, [string]$Archivo = $AndroidWifiUltima)
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    [IO.File]::WriteAllText($Archivo, $Direccion)
}

function Get-AndroidWifiMenu {
    <#
        Las lineas de lo que se puede hacer, para el menu del kit (75) y el del
        paquete: las dos preguntan lo mismo y lo leen con
        ConvertFrom-AndroidWifiEleccion.
    #>
    param([string]$Ultima)
    $l = @(
        '     1  Android 11 o mas: con el codigo de "Depuracion inalambrica"'
        '     2  Cualquier Android: con el cable USB una vez (despues se quita)'
    )
    if ($Ultima) { $l += "     3  Volver a conectar a $Ultima" }
    $l += @(
        '     d  Desconectar'
        '     Intro: ver si hay alguno conectado'
    )
    return $l
}

function ConvertFrom-AndroidWifiEleccion {
    <#
        Lo que se eligio en Get-AndroidWifiMenu: Accion ('emparejar', 'usb',
        'ultima', 'desconectar' o 'ver'), Argumentos para Start-AndroidWifi (los
        de 'emparejar' faltan: hay que preguntar la direccion y el codigo) y
        Error (si no es ninguna).
    #>
    param([AllowEmptyString()][string]$Texto, [string]$Ultima)
    $t = "$Texto".Trim().ToLowerInvariant()
    $r = { param($a, $g, $e) [PSCustomObject]@{ Accion = $a; Argumentos = @($g); Error = $e } }
    switch ($t) {
        ''  { return (& $r 'ver' @() $null) }
        '1' { return (& $r 'emparejar' @() $null) }
        '2' { return (& $r 'usb' @('-DesdeUsb') $null) }
        'd' { return (& $r 'desconectar' @('-Desconectar') $null) }
        '3' { if ($Ultima) { return (& $r 'ultima' @('-Conectar', $Ultima) $null) } }
    }
    return (& $r $null @() "'$Texto' no es ninguna: 1, 2,$(if ($Ultima) { ' 3,' }) d o Intro.")
}
