<#
.SYNOPSIS
    Start-AndroidPull.ps1 - Trae un archivo del telefono al PC (adb pull), o abre
    un shell de adb en el telefono.
.DESCRIPTION
    Usa el telefono que ya este abierto (el emulador del kit) o, con -Usb, uno de
    verdad conectado por cable. No arranca ni instala nada.

    Lo normal -/sdcard, Download, archivos que la app deja accesibles- se trae
    con adb pull. La carpeta privada de una app (/data/data/<paquete>/..., su
    base de datos, sus preferencias) adb no la lee sin root: de ahi se trae con
    "run-as <paquete>", que entra si la app es de depuracion (las que compila el
    kit con la 60 lo son). Una base de datos (.db) viene con sus -wal y -shm, si
    los tiene: sin ellos faltarian los ultimos cambios.
.PARAMETER Remoto
    La ruta del archivo o carpeta EN EL TELEFONO (p. ej. /sdcard/Download/x.txt,
    o /data/data/com.empresa.app/databases/app.db).
.PARAMETER Local
    La carpeta del PC donde dejarlo. Por defecto, Descargas\CriisDevKit-Android
    (como las capturas, que van a Imagenes\CriisDevKit-Android). Para la carpeta
    actual: -Local .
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
    .\Start-AndroidPull.ps1 -Remoto /data/data/com.empresa.app/databases/app.db
.EXAMPLE
    .\Start-AndroidPull.ps1 -Shell
#>
#Requires -Version 5.1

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

$adb = Initialize-AndroidAdb
if (-not $adb) { exit 1 }

$sel = Resolve-AndroidDeviceSerie -Adb $adb -Usb:$Usb -Serie $Serie
if (-not $sel.Serie) { Write-Log $sel.Motivo "ERROR"; exit 1 }
$Serie = $sel.Serie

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
# Sin -Local, no la carpeta actual: desde el menu (y desde el paquete) es la del kit.
$destino = if ([string]::IsNullOrWhiteSpace($Local)) { Get-AndroidCarpetaTraidos } else { $Local.Trim().Trim('"') }
if (-not (Test-Path -LiteralPath $destino)) {
    try { New-Item -ItemType Directory -Path $destino -Force | Out-Null }
    catch { Write-Log "No se pudo crear la carpeta de destino: $destino" "ERROR"; exit 1 }
}
$destino = (Resolve-Path -LiteralPath $destino).ProviderPath

# --------------------------------------------------------------------------
# De la carpeta privada de una app: con run-as
# --------------------------------------------------------------------------
$privada = Get-AndroidRutaPrivada -Remoto $Remoto
if ($privada) {
    $app = $privada.Paquete
    # Primero se mira (ls -ld), porque "exec-out ... cat" mezcla los errores con
    # el archivo: asi se sabe si existe, si es carpeta, o por que no se puede.
    function Get-EstadoEnApp { param([string]$Ruta)
        $ls = Invoke-NativeCommand -FilePath $adb -Arguments @('-s', $serie, 'shell', 'run-as', $app, 'ls', '-ld', (ConvertTo-AdbShellArg $Ruta)) -Quiet
        return [PSCustomObject]@{ Estado = (Get-AndroidRunAsEstado -Salida ([string]$ls.Output)); Salida = ([string]$ls.Output).Trim() }
    }
    $e = Get-EstadoEnApp -Ruta $privada.Ruta
    switch ($e.Estado) {
        'no-depurable' {
            Write-Log "La app $app no es de depuracion: run-as solo entra en la carpeta de las que lo son." "ERROR"
            Write-Log "  Las que compila el kit con la 60 lo son; una release (-Release) no." "WARN"; exit 1
        }
        'no-instalada' { Write-Log "La app $app no esta en ese telefono ($serie)." "ERROR"; exit 1 }
        'no-existe'    { Write-Log "No existe en la app: $($privada.Ruta)" "ERROR"; exit 1 }
        'carpeta' {
            $l = Invoke-NativeCommand -FilePath $adb -Arguments @('-s', $serie, 'shell', 'run-as', $app, 'ls', '-1', (ConvertTo-AdbShellArg $privada.Ruta)) -Quiet
            Write-Log "Es una carpeta. Lo que tiene:" "WARN"
            foreach ($n in @(([string]$l.Output) -split "`r?`n" | Where-Object { $_.Trim() })) { Write-Host "  $($n.Trim())" -ForegroundColor White }
            Write-Log "  Trae uno:  -Remoto $($privada.Ruta.TrimEnd('/'))/<nombre>" "WARN"; exit 1
        }
        'archivo' { }
        default { Write-Log "No se pudo mirar dentro de la app: $($e.Salida)" "ERROR"; exit 1 }
    }

    $archivos = @($privada.Ruta)
    if ($privada.Ruta -match '(?i)\.db$') {
        foreach ($extra in '-wal', '-shm') { if ((Get-EstadoEnApp -Ruta "$($privada.Ruta)$extra").Estado -eq 'archivo') { $archivos += "$($privada.Ruta)$extra" } }
    }
    Write-Log "Trayendo de la app $app (run-as) a $destino..."
    $traidos = @()
    foreach ($a in $archivos) {
        # $enElPc y no $local: $local ES el parametro -Local.
        $enElPc = Join-Path $destino ($a -split '/')[-1]
        $f = Save-AdbSalida -Adb $adb -Argumentos @('-s', $serie, 'exec-out', 'run-as', $app, 'cat', (ConvertTo-AdbShellArg $a -SoloSh)) -Destino $enElPc
        if (-not $f.Ok) {
            $porque = if ($f.Error) { $f.Error } elseif ($f.Codigo -eq 0) { 'esta vacio' } else { "codigo $($f.Codigo)" }
            Write-Log "No se pudo traer $a`: $porque" "ERROR"; exit 1
        }
        $traidos += $enElPc
    }
    Write-Host ""
    Write-Log "Traido a:" "SUCCESS"
    foreach ($t in $traidos) { Write-Host ("  {0}  ({1})" -f $t, (Format-KitTamano (Get-Item -LiteralPath $t).Length)) -ForegroundColor White }
    if ($traidos.Count -gt 1) { Write-Host "  Con su -wal y -shm al lado: abriendo la .db se ven tambien los ultimos cambios." -ForegroundColor Gray }
    Write-Host ""
    exit 0
}

# --------------------------------------------------------------------------
# Lo demas: adb pull
# --------------------------------------------------------------------------
Write-Log "Trayendo '$Remoto' de $serie a $destino..."
$r = Invoke-NativeCommand -FilePath $adb -Arguments @('-s', $serie, 'pull', $Remoto.Trim(), $destino) -Quiet
if ($r.ExitCode -ne 0) {
    Write-Log "No se pudo traer: $($r.Output.Trim())" "ERROR"
    Write-Log "  Comprueba la ruta en el telefono." "WARN"
    exit 1
}

Write-Host ""
Write-Log "Traido a:" "SUCCESS"
Write-Host "  $destino" -ForegroundColor White
$resumen = @([string]($r.Output) -split "`r?`n" | Where-Object { $_ -match '(?i)pulled|bytes' } | Select-Object -First 1)
if ($resumen) { Write-Host "  $($resumen.Trim())" -ForegroundColor Gray }
Write-Host ""
exit 0
