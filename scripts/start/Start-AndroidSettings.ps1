#Requires -Version 5.1
<#
.SYNOPSIS
    Start-AndroidSettings.ps1 - Cambia ajustes del telefono para probar la app
    (tema oscuro, letra grande, sin red, sin animaciones, otro idioma) y los
    deja como estaban.
.DESCRIPTION
    Lo que conviene mirar antes de dar una app por buena: que se vea bien con el
    tema oscuro, que no se rompa con la letra grande, que aguante sin red, como
    queda en otro idioma (o en uno que se escribe de derecha a izquierda, como
    el arabe). Cada cosa esta en un rincon distinto de los Ajustes de Android;
    aqui es una orden.

    Antes de cambiar nada apunta EN EL TELEFONO como estaba cada ajuste, y
    -Restaurar lo deja todo como antes del kit (aunque se haya cambiado varias
    veces, o desde otro PC).

    Sin nada, ensena como esta cada ajuste y cuales cambio el kit.

    Usa el telefono que ya este abierto (el emulador del kit) o, con -Usb, uno de
    verdad por cable. No arranca ni instala nada.
.PARAMETER Tema
    oscuro, claro o auto (segun la hora).
.PARAMETER Idioma
    El idioma de LA APP, no el de todo el telefono: es, en-US, ar, pt-BR...
    (varios separados por comas), o 'sistema' para volver al del telefono. Es
    lo de Ajustes > Apps > Idioma de la app: hace falta Android 13 o mas nuevo.
.PARAMETER Letra
    El tamano de la letra: 1 = normal, 1,3 = grande, 2 = la mas grande (de 0,5 a 2).
.PARAMETER Red
    no = modo avion (la app sin red); si = otra vez con red.
.PARAMETER Animaciones
    no = sin animaciones (las pruebas de interfaz, como Espresso, fallan menos);
    si = con ellas.
.PARAMETER Bateria
    Un nivel de 0 a 100, sin cargador (para ver la app con la bateria baja), o
    'real' para que Android vuelva a leer la de verdad.
.PARAMETER Ubicacion
    Donde esta el telefono, para una app que usa el GPS: latitud,longitud con
    punto (19.4326,-99.1332), o 'fabrica' para la del emulador. Solo en el
    emulador: un movil de verdad necesita una app de ubicacion simulada.
.PARAMETER Restaurar
    Deja como estaba todo lo que cambio el kit en este telefono.
.PARAMETER Paquete
    La app del idioma (com.empresa.app). Por defecto, la del ultimo proyecto
    compilado.
.PARAMETER Path
    El proyecto del que sacar la app, si no es el ultimo.
.PARAMETER Usb
    Un telefono de verdad por USB aunque haya un emulador abierto. Sin
    ninguno abierto, el movil conectado se usa solo, sin -Usb.
.PARAMETER Serie
    Con -Usb y varios conectados, cual (su serie de "adb devices").
.EXAMPLE
    .\Start-AndroidSettings.ps1
.EXAMPLE
    .\Start-AndroidSettings.ps1 -Tema oscuro -Letra 1.3
.EXAMPLE
    .\Start-AndroidSettings.ps1 -Idioma ar -Red no
.EXAMPLE
    .\Start-AndroidSettings.ps1 -Bateria 15 -Ubicacion 19.4326,-99.1332
.EXAMPLE
    .\Start-AndroidSettings.ps1 -Restaurar
#>

param(
    [string]$Tema,
    [string]$Idioma,
    [string]$Letra,
    [string]$Red,
    [string]$Animaciones,
    [string]$Bateria,
    [string]$Ubicacion,
    [switch]$Restaurar,
    [string]$Paquete,
    [string]$Path,
    [switch]$Usb,
    [string]$Serie
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Android.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Project.ps1")

Write-Log "========================================" "INFO"
Write-Log "  Ajustes del telefono para probar" "INFO"
Write-Log "========================================" "INFO"

# Lo que se pide, ajuste a ajuste de la tabla ($AndroidAjustes): cada uno tiene
# aqui arriba su parametro, con el mismo nombre que su Param.
$pide = @{}
foreach ($f in $AndroidAjustes) { if ($PSBoundParameters.ContainsKey($f.Param)) { $pide[$f.Param] = $PSBoundParameters[$f.Param] } }

# La app del idioma: la que se diga o la del ultimo proyecto (sale de su APK,
# sin tocar el telefono).
if (@($AndroidAjustes | Where-Object { $_.Clase -eq 'locale' -and $pide.ContainsKey($_.Param) }).Count -and [string]::IsNullOrWhiteSpace($Paquete)) {
    $Paquete = Get-AndroidPaqueteDelProyecto -Path $Path
}

# Comprobado ANTES de tocar el telefono.
$pedido = Get-AndroidAjustesPedidos -Pedido $pide -Paquete $Paquete
if ($pedido.Errores.Count) {
    foreach ($e in $pedido.Errores) { Write-Log $e "ERROR" }
    exit 1
}
if ($Restaurar -and $pedido.Cambios.Count) {
    Write-Log "-Restaurar va solo: primero deja todo como estaba, y despues cambia lo que quieras." "ERROR"; exit 1
}

$adb = Initialize-AndroidAdb
if (-not $adb) { exit 1 }

# Para ensenar tambien el idioma de la app, aunque no se cambie.
if ([string]::IsNullOrWhiteSpace($Paquete)) { $Paquete = Get-AndroidPaqueteDelProyecto -Path $Path }

$sel = Resolve-AndroidDeviceSerie -Adb $adb -Usb:$Usb -Serie $Serie
if (-not $sel.Serie) { Write-Log $sel.Motivo "ERROR"; exit 1 }
$Serie = $sel.Serie

# Un aviso por ajuste y no por clave: las animaciones son tres. Devuelve cuantos.
function Write-AjustesFallidos {
    param([object[]]$Filas, [string]$Despues)
    $n = 0
    foreach ($gr in @($Filas | Where-Object { -not $_.Ok } | Group-Object { Get-AndroidAjusteNombre -Clave $_.Clave })) {
        Write-Log "$($gr.Name): $($gr.Group[0].Error).$Despues" "ERROR"
        $n++
    }
    return $n
}

$fallos = 0
if ($Restaurar) {
    $filas = @(Restore-AndroidAjustesPrueba -Adb $adb -Serie $serie)
    if (-not $filas.Count) {
        Write-Log "No hay nada que deshacer: el kit no cambio ningun ajuste en este telefono." "SUCCESS"
    }
    else {
        $fallos = Write-AjustesFallidos -Filas $filas -Despues ' Sigue apuntado: reintenta con -Restaurar.'
        if (-not $fallos) { Write-Log "Todo como estaba antes del kit." "SUCCESS" }
    }
}
elseif ($pedido.Cambios.Count) {
    $filas = @(Set-AndroidAjustesPrueba -Adb $adb -Serie $serie -Cambios $pedido.Cambios)
    $fallos = Write-AjustesFallidos -Filas $filas
    if (-not $fallos) { Write-Log "Hecho. La app lo nota al momento (si esta abierta, Android rehace la pantalla)." "SUCCESS" }
    elseif (@($filas | Where-Object { $_.Ok }).Count) { Write-Log "Lo demas, hecho." "SUCCESS" }
}

# Como queda.
$estado = @(Get-AndroidAjustesEstado -Adb $adb -Serie $serie -Paquete $Paquete)
Write-Host ""
Write-Host "  Ajustes de prueba en $serie" -ForegroundColor Cyan
Write-Host ""
foreach ($fila in $estado) {
    if ($fila.Error) { Write-Host ("    {0,-18} {1}" -f $fila.Nombre, $fila.Error) -ForegroundColor DarkGray; continue }
    if ($fila.Antes) { Write-Host ("    {0,-18} {1,-28} antes: {2}" -f $fila.Nombre, $fila.Valor, $fila.Antes) -ForegroundColor Yellow }
    else { Write-Host ("    {0,-18} {1}" -f $fila.Nombre, $fila.Valor) }
}
if (-not $Paquete) {
    Write-Host ("    {0,-18} {1}" -f 'Idioma de la app', 'compila la app (o di cual con -Paquete) para verlo') -ForegroundColor DarkGray
}
Write-Host ""
# Lo que este Android no tiene se arregla igual para todos: abrir la app en uno
# mas nuevo. Se dice una vez, no en cada ajuste.
if (@($estado | Where-Object { $_.Viejo }).Count) {
    Write-Host "  Lo que este Android no tiene: abre la app en un telefono mas nuevo,  Start-AndroidApp.bat -Api 34  (Android 14)" -ForegroundColor Gray
}
if (@($estado | Where-Object { $_.Antes }).Count) {
    Write-Host "  Lo amarillo lo cambio el kit. Para dejarlo como estaba:  Start-AndroidSettings.bat -Restaurar   (opcion 68, r)" -ForegroundColor Gray
}
else {
    Write-Host "  Para cambiar algo:  Start-AndroidSettings.bat -Tema oscuro -Letra 1.3 -Red no -Animaciones no -Idioma ar -Bateria 15" -ForegroundColor Gray
}
Write-Host ""
if ($fallos) { exit 1 }
exit 0
