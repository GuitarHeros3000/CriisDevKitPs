#Requires -Version 5.1
<#
.SYNOPSIS
    Start-AndroidLog.ps1 - Lo que escribe tu app en el telefono, en directo y sin el resto de Android.
.DESCRIPTION
    El registro de Android (logcat) mezcla lo de todas las apps y el sistema:
    cientos de lineas por segundo. Esto ensena solo las de tu app, en color
    segun la gravedad (errores en rojo, avisos en amarillo), con sus
    Log.d / Log.e y sus errores (los "FATAL EXCEPTION" incluidos).

    La sigue aunque se cierre y se vuelva a abrir, que cambia de proceso: se
    entera por los avisos del propio sistema. Empieza ensenando lo ultimo que
    escribio, por si lo que buscas acaba de pasar.

    Ctrl+C para salir.
.PARAMETER Path
    El proyecto, para saber como se llama la app. Por defecto, el ultimo que
    se compilo con Start-AndroidApp.
.PARAMETER Paquete
    El nombre de la app (com.empresa.app), en vez de sacarlo del proyecto.
.PARAMETER Todo
    Todo el registro, sin filtrar por la app.
.PARAMETER Nivel
    Ensena de ese nivel para arriba, por gravedad: V D I W E F (con W salen los
    avisos y los errores; con E, solo errores).
.PARAMETER Etiqueta
    Solo las lineas de esa etiqueta (por trozo, sin distinguir mayusculas).
.PARAMETER Buscar
    Solo las lineas que lleven ese texto en la etiqueta o el mensaje (un "grep"
    dentro del registro, sin distinguir mayusculas).
.PARAMETER Lineas
    Cuantas lineas de historial ensenar al empezar (por defecto 300).
.PARAMETER Archivo
    Ademas de mostrarlo, lo guarda en ese archivo (para un ticket).
.PARAMETER Crash
    En vez del registro en directo, ensena solo el ultimo crash de la app (el
    ultimo FATAL EXCEPTION con su traza) y termina. Con -Archivo, lo guarda.
.EXAMPLE
    .\Start-AndroidLog.ps1
.EXAMPLE
    .\Start-AndroidLog.ps1 -Nivel E
.EXAMPLE
    .\Start-AndroidLog.ps1 -Crash
.EXAMPLE
    .\Start-AndroidLog.ps1 -Etiqueta MiActivity -Archivo C:\temp\registro.txt
#>

param(
    [string]$Path,

    [string]$Paquete,

    [switch]$Todo,

    [string]$Nivel,

    [string]$Etiqueta,

    [string]$Buscar,

    [int]$Lineas = 300,

    [string]$Archivo,

    [switch]$Usb,

    [string]$Serie,

    [switch]$Crash
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
# El SDK de Android y lo que lee el proyecto (ver sus cabeceras: no los carga Common).
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Android.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Project.ps1")

$adb = Join-Path $AndroidSdk 'platform-tools\adb.exe'
if (-not (Test-Path -LiteralPath $adb)) { Write-Log "No esta adb: compila y abre la app primero (Start-AndroidApp)." "ERROR"; exit 1 }
if ($Nivel -and -not (Test-LogcatNivel -Nivel $Nivel)) {
    Write-Log "Nivel no valido: '$Nivel'. Usa uno de V D I W E F (por gravedad)." "ERROR"; exit 1
}
$e = Get-AndroidEnvironment -Sdk $AndroidSdk
foreach ($k in $e.Variables.Keys) { Set-Item -LiteralPath "Env:\$k" -Value $e.Variables[$k] }

# Como se llama la app: lo dice su APK, que es lo mismo que se instala.
if (-not $Paquete -and -not $Todo) {
    if (-not $Path) { $Path = Get-AndroidLastProject }
    $info = if ($Path) { Get-AndroidProjectInfo -Ruta $Path } else { $null }
    $apk = if ($info) { Get-AndroidBuiltApk -Proyecto $Path -Modulo (Split-Path -Parent $info.Fuente) } else { $null }
    $datos = if ($apk) { Get-AndroidApkInfo -Apk $apk.FullName -Sdk $AndroidSdk } else { $null }
    if ($datos) { $Paquete = $datos.Paquete }
}
if (-not $Paquete -and -not $Todo) {
    Write-Log "No se sabe que app mirar: compilala primero (Start-AndroidApp), o di cual con -Paquete com.empresa.app." "ERROR"
    exit 1
}

# Que telefono. Con -Usb, el de verdad conectado. Si no, uno de los del kit si
# hay alguno abierto (con otros al lado, el primero de la lista no tiene por que
# ser el bueno), y de esos, el que tenga la app en marcha.
if ($Usb) {
    $sel = Select-AndroidUsbDevice -Dispositivos @(Get-AndroidUsbDevices -Adb $adb) -Serie $Serie
    if (-not $sel.Serie) { Write-Log $sel.Motivo "ERROR"; exit 1 }
    $serie = $sel.Serie
}
else {
    $emus = @(Get-AndroidEmulators -Adb $adb)
    if (-not $emus.Count) { Write-Log "No hay ningun telefono abierto: abrelo primero (Start-AndroidEmulator, o Start-AndroidApp con la app), o si es de verdad por USB usa -Usb." "ERROR"; exit 1 }
    $casa = $AndroidAvdHome.TrimEnd('\') + '\'
    $nuestros = @($emus | Where-Object { $_.Avd -and $_.Avd.StartsWith($casa, [StringComparison]::OrdinalIgnoreCase) })
    $candidatos = if ($nuestros.Count) { $nuestros } else { $emus }
    $serie = $candidatos[0].Serie
    if (-not $Todo -and $candidatos.Count -gt 1) {
        foreach ($c in $candidatos) {
            if ((Invoke-NativeCommand -FilePath $adb -Arguments @('-s', $c.Serie, 'shell', 'pidof', $Paquete) -Quiet).Output -match '\d') { $serie = $c.Serie; break }
        }
    }
}

# Solo el ultimo crash: se saca del buffer de crash (que guarda los FATAL
# EXCEPTION), se ensena y se termina. No sigue en directo.
if ($Crash) {
    $o = (Invoke-NativeCommand -FilePath $adb -Arguments @('-s', $serie, 'logcat', '-b', 'crash', '-d', '-v', 'threadtime') -Quiet).Output
    $c = Get-LogcatLastCrash -Texto ([string]$o) -Paquete $(if ($Todo) { $null } else { $Paquete })
    if (-not $c) {
        Write-Log "No hay ningun crash reciente$(if (-not $Todo) { " de $Paquete" }) en el registro." "SUCCESS"
        exit 0
    }
    Write-Host ""
    Write-Host "  Ultimo crash$(if (-not $Todo) { " de $Paquete" }) en $serie" -ForegroundColor Cyan
    Write-Host ""
    foreach ($linea in @($c -split "`n")) { Write-Host "  $linea" -ForegroundColor Red }
    if ($Archivo) {
        $dir = Split-Path -Parent $Archivo
        if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        [IO.File]::WriteAllText($Archivo, $c, (New-Object System.Text.UTF8Encoding($false)))
        Write-Host ""
        Write-Log "Guardado en $Archivo" "SUCCESS"
    }
    exit 0
}

# Los procesos de la app que ya esten en marcha. Los que vengan despues los
# anuncia el propio sistema en el registro.
$procesos = @{}
if (-not $Todo) {
    $o = (Invoke-NativeCommand -FilePath $adb -Arguments @('-s', $serie, 'shell', 'pidof', $Paquete) -Quiet).Output
    foreach ($m in [regex]::Matches([string]$o, '\d+')) { $procesos[[int]$m.Value] = $true }
}

# Si se pide, ademas de mostrarlo se guarda a un archivo (para un ticket). Se
# escritura al vuelo (AutoFlush) para no perder lo ultimo si se corta con Ctrl+C.
$escritor = $null
if ($Archivo) {
    $dir = Split-Path -Parent $Archivo
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    try { $escritor = New-Object System.IO.StreamWriter($Archivo, $false, (New-Object System.Text.UTF8Encoding($false))) }
    catch { Write-Log "No se puede escribir en $Archivo : $($_.Exception.Message)" "ERROR"; exit 1 }
    $escritor.AutoFlush = $true
}

if ($Lineas -lt 0) { $Lineas = 0 }

$filtros = @()
if ($Nivel) { $filtros += "nivel $($Nivel.ToUpperInvariant())+" }
if ($Etiqueta) { $filtros += "etiqueta '$Etiqueta'" }
if ($Buscar) { $filtros += "texto '$Buscar'" }
if ($Archivo) { $filtros += "guardando en $Archivo" }

Write-Host ""
Write-Host "  Registro de $(if ($Todo) { 'todo el telefono' } else { $Paquete }) en $serie   (Ctrl+C para salir)" -ForegroundColor Cyan
if ($filtros.Count) { Write-Host "  Filtros: $($filtros -join ', ')" -ForegroundColor DarkGray }
if (-not $Todo -and -not $procesos.Count) { Write-Host "  La app no esta abierta: en cuanto se abra, sale aqui." -ForegroundColor DarkGray }
Write-Host ""

$colores = @{ 'V' = 'DarkGray'; 'D' = 'Gray'; 'I' = 'White'; 'W' = 'Yellow'; 'E' = 'Red'; 'F' = 'Red'; 'A' = 'Red' }

function Escribe { param([string]$Texto, [string]$Color)
    Write-Host $Texto -ForegroundColor $Color
    if ($escritor) { $escritor.WriteLine($Texto) }
}

# Continue y no Stop: si adb escribe algo por su salida de error, con Stop
# cortaria el registro.
$ErrorActionPreference = 'Continue'
try {
    & $adb -s $serie logcat -v threadtime -T $Lineas 2>&1 | ForEach-Object {
        $l = ConvertFrom-LogcatLine -Linea "$_"
        if (-not $l) { return }
        if (-not $Todo) {
            $ev = Get-LogcatAppProcess -Mensaje $l.Mensaje -Paquete $Paquete
            if ($ev -and $ev.Evento -eq 'arranca') { $procesos[$ev.Pid] = $true; Escribe "  --- la app arranca (proceso $($ev.Pid)) ---" 'Cyan'; return }
            if ($ev -and $ev.Evento -eq 'muere') { $procesos.Remove($ev.Pid); Escribe "  --- la app se cerro (proceso $($ev.Pid)) ---" 'Cyan'; return }
            if (-not $procesos.ContainsKey($l.Pid)) { return }
        }
        if (-not (Test-LogcatLinea -Linea $l -NivelMin $Nivel -Etiqueta $Etiqueta -Buscar $Buscar)) { return }
        Escribe ("{0} {1} {2}: {3}" -f $l.Hora, $l.Nivel, $l.Etiqueta, $l.Mensaje) $colores[$l.Nivel]
    }
}
finally { if ($escritor) { $escritor.Dispose() } }
exit 0
