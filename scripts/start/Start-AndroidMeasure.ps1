#Requires -Version 5.1
<#
.SYNOPSIS
    Start-AndroidMeasure.ps1 - Mide la app en el telefono: cuanto tarda en abrir,
    cuanta memoria usa y, si se pide, si va fluida. Y lo compara con la vez
    anterior.
.DESCRIPTION
    1. Arranque en frio: la cierra y la abre (am start -S -W) varias veces, y da
       la media, la mediana, la mas rapida y la mas lenta.
    2. Memoria: lo que usa abierta (dumpsys meminfo: el total, y la de Java,
       la nativa y la de graficos).
    3. Con -Fluidez: durante -Segundos usas la app (desplazar listas, cambiar de
       pantalla) y dice cuantos fotogramas fueron lentos (dumpsys gfxinfo).

    Guarda cada medida y la compara con la anterior de esa app en ese mismo
    telefono: compilas un cambio, mides, y ves si tarda mas o gasta mas. Entre
    telefonos distintos no se compara (el emulador va mas lento que un movil).

    Usa el telefono que ya este abierto (el emulador del kit) o, con -Usb, uno de
    verdad (por cable o por Wi-Fi). No instala nada: la app tiene que estar.
.PARAMETER Paquete
    La app (com.empresa.app). Por defecto, la del ultimo proyecto compilado.
.PARAMETER Veces
    Cuantas veces se abre para medir el arranque (de 1 a 20; por defecto 5).
.PARAMETER Fluidez
    Mide tambien la fluidez mientras usas la app.
.PARAMETER Segundos
    Con -Fluidez, cuanto tiempo usarla (de 5 a 120; por defecto 15).
.PARAMETER Usb
    Un telefono de verdad (por cable o por Wi-Fi) aunque haya un emulador
    abierto. Sin ninguno abierto, el movil conectado se usa solo, sin -Usb.
.PARAMETER Serie
    Con -Usb y varios conectados, cual (su serie de "adb devices").
.EXAMPLE
    .\Start-AndroidMeasure.ps1
.EXAMPLE
    .\Start-AndroidMeasure.ps1 -Veces 10 -Fluidez
.EXAMPLE
    .\Start-AndroidMeasure.ps1 -Paquete com.empresa.app -Usb
#>

param(
    [string]$Paquete,
    [ValidateRange(1, 20)][int]$Veces = 5,
    [switch]$Fluidez,
    [ValidateRange(5, 120)][int]$Segundos = 15,
    [switch]$Usb,
    [string]$Serie
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Android.ps1")
# Para saber cual es la app del ultimo proyecto (Get-AndroidProjectInfo).
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Project.ps1")

Write-Log "========================================" "INFO"
Write-Log "  Medir la app" "INFO"
Write-Log "========================================" "INFO"

$app = if ($Paquete) { $Paquete.Trim() } else { Get-AndroidPaqueteDelProyecto }
if (-not $app) { Write-Log "Di la app:  -Paquete com.empresa.app   (por defecto es la del ultimo proyecto, y no hay)" "ERROR"; exit 1 }
# Va tal cual al sh del telefono: que sea un nombre de paquete y nada mas.
if ($app -notmatch '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$') { Write-Log "'$app' no es el nombre de una app (com.empresa.app)." "ERROR"; exit 1 }

$adb = Initialize-AndroidAdb
if (-not $adb) { exit 1 }
$sel = Resolve-AndroidDeviceSerie -Adb $adb -Usb:$Usb -Serie $Serie -Paquete $app
if (-not $sel.Serie) { Write-Log $sel.Motivo "ERROR"; exit 1 }
$Serie = $sel.Serie
$sh = { param([string[]]$a) Invoke-AndroidShell -Adb $adb -Serie $Serie -Argumentos $a }

$info = ConvertFrom-DumpsysPackage -Texto (& $sh @('dumpsys', 'package', $app)) -Paquete $app
if (-not $info) { Write-Log "La app $app no esta instalada en $Serie. Compilala e instalala:  .\bin\start\Start-AndroidApp.bat" "ERROR"; exit 1 }
$pantalla = Get-AndroidActividadInicio -Salida (& $sh @('cmd', 'package', 'resolve-activity', '--brief', '-c', 'android.intent.category.LAUNCHER', $app))
if (-not $pantalla) { Write-Log "La app $app no tiene pantalla de inicio (LAUNCHER): no se puede abrir como lo haria el usuario." "ERROR"; exit 1 }
$modelo = & $sh @('getprop', 'ro.product.model')
if (-not $modelo) { $modelo = $Serie }
Write-Log "$app $($info.Version) en $modelo ($Serie)" "INFO"

# --------------------------------------------------------------------------
# 1. Arranque en frio
# --------------------------------------------------------------------------
Write-Host ""
Write-Host "Arranque en frio ($Veces veces: la cierra y la abre):" -ForegroundColor Cyan
$tiempos = @()
$noFrio = 0
for ($i = 1; $i -le $Veces; $i++) {
    $r = ConvertFrom-AmStartOutput -Salida (& $sh @('am', 'start', '-S', '-W', '-n', $pantalla))
    if ($r.Estado -ne 'abierta' -or -not $r.Ms) {
        Write-Log "No se pudo abrir $($pantalla)$(if ($r.Mensaje) { ": $($r.Mensaje)" })" "ERROR"
        exit 1
    }
    if ($r.Arranque -and $r.Arranque -ne 'COLD') { $noFrio++ }
    $tiempos += $r.Ms
    Write-Host ("    {0,2}: {1,5} ms" -f $i, $r.Ms) -ForegroundColor Gray
    # Un respiro entre una y otra, para que la anterior no ocupe al telefono.
    if ($i -lt $Veces) { Start-Sleep -Milliseconds 800 }
}
$arr = Get-AndroidArranqueResumen -Ms $tiempos
if ($noFrio) { Write-Log "  $noFrio de $Veces no fueron en frio (Android no llego a cerrarla del todo): la media sale mas baja de lo real." "WARN" }

# --------------------------------------------------------------------------
# 2. Memoria, con la app abierta y ya asentada
# --------------------------------------------------------------------------
Start-Sleep -Seconds 2
$mem = ConvertFrom-Meminfo -Salida (& $sh @('dumpsys', 'meminfo', $app))

# --------------------------------------------------------------------------
# 3. Fluidez, mientras se usa
# --------------------------------------------------------------------------
$gfx = $null
if ($Fluidez) {
    [void](& $sh @('dumpsys', 'gfxinfo', $app, 'reset'))
    Write-Host ""
    Write-Host "Fluidez: usa la app durante $Segundos segundos (desplaza las listas, cambia de pantalla, abre menus)..." -ForegroundColor Cyan
    for ($s = $Segundos; $s -gt 0; $s -= 5) {
        Write-Host "    quedan $s s" -ForegroundColor DarkGray
        Start-Sleep -Seconds ([math]::Min(5, $s))
    }
    $gfx = ConvertFrom-Gfxinfo -Salida (& $sh @('dumpsys', 'gfxinfo', $app))
}

# --------------------------------------------------------------------------
# El resultado, comparado con la vez anterior en este telefono
# --------------------------------------------------------------------------
$antes = Get-AndroidMedidaAnterior -Paquete $app -Modelo $modelo
$cambio = { param($campo, $ahora, $unidad) $c = if ($antes) { Format-AndroidMedidaCambio -Antes $antes.$campo -Ahora $ahora } else { '' }; if ($c) { "   ($c respecto a la anterior)" } else { '' } }

Write-Host ""
Write-Host "Resultado:" -ForegroundColor Cyan
Write-Host ("    Arranque en frio: {0} ms de media (mediana {1}, de {2} a {3} ms){4}" -f $arr.Media, $arr.Mediana, $arr.Min, $arr.Max, (& $cambio 'ArranqueMs' $arr.Media))
if ($mem) {
    Write-Host ("    Memoria:          {0} MB{1}" -f $mem.Total, (& $cambio 'MemoriaMb' $mem.Total))
    Write-Host ("                      Java {0} MB, nativa {1} MB, graficos {2} MB" -f $mem.Java, $mem.Nativa, $mem.Graficos) -ForegroundColor Gray
}
else { Write-Log "  No se pudo leer la memoria: la app se cerro sola despues de abrir? Mira su registro (opcion 63)." "WARN" }
if ($Fluidez) {
    if (-not $gfx -or -not $gfx.Frames) { Write-Log "  Fluidez: no se dibujo nada mientras tanto (la app no se movio, o quedo detras)." "WARN" }
    else {
        Write-Host ("    Fluidez:          {0}% de fotogramas lentos ({1} de {2}){3}" -f $gfx.Porcentaje, $gfx.Lentos, $gfx.Frames, (& $cambio 'LentosPct' $gfx.Porcentaje))
        Write-Host ("                      el 90% en {0} ms o menos, el 99% en {1} ms" -f $gfx.P90, $gfx.P99) -ForegroundColor Gray
    }
}
if ($antes) { Write-Host "    La anterior: version $($antes.Version), el $($antes.Fecha)." -ForegroundColor DarkGray }
else { Write-Host "    Es la primera medida de esta app en este telefono: la siguiente se comparara con esta." -ForegroundColor DarkGray }

Add-AndroidMedida -Medida ([PSCustomObject]@{
    Fecha = (Get-Date).ToString('yyyy-MM-dd HH:mm'); Paquete = $app; Version = $info.Version; Modelo = $modelo
    ArranqueMs = $arr.Media; ArranqueMediana = $arr.Mediana
    MemoriaMb = $(if ($mem) { $mem.Total.ToString([Globalization.CultureInfo]::InvariantCulture) } else { '' })
    LentosPct = $(if ($gfx -and $gfx.Frames) { $gfx.Porcentaje.ToString([Globalization.CultureInfo]::InvariantCulture) } else { '' })
})
exit 0
