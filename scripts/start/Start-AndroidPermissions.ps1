#Requires -Version 5.1
<#
.SYNOPSIS
    Start-AndroidPermissions.ps1 - Los permisos de la app en el telefono: ver
    como estan, darlos, quitarlos o dejarlos como recien instalada.
.DESCRIPTION
    Para probar que hace la app cuando el usuario dice que no (a la camara, a la
    ubicacion, a las notificaciones...), o cuando ya los tiene, sin ir a Ajustes
    a mano cada vez. Sin nada, dice como estan.

    Usa el telefono que ya este abierto (el emulador del kit) o, con -Usb, uno de
    verdad (por cable o por Wi-Fi). No arranca ni instala nada.

    Los permisos, con su nombre corto (camara, microfono, ubicacion,
    notificaciones, contactos, calendario, fotos, archivos, telefono, sms,
    bluetooth: cada uno vale por los de su grupo que la app pida) o el de
    Android (CAMERA, o android.permission.CAMERA). Solo los que la app declara
    en su AndroidManifest.xml: Android no deja tocar otros.

    Ojo: al quitarle un permiso, Android cierra la app si estaba abierta.
.PARAMETER Paquete
    La app (com.empresa.app). Por defecto, la del ultimo proyecto compilado.
.PARAMETER Dar
    Los permisos que darle (varios separados por comas).
.PARAMETER Quitar
    Los permisos que quitarle (varios separados por comas).
.PARAMETER Reiniciar
    Todos como recien instalada: sin conceder y sin "no volver a preguntar",
    para que la app vuelva a pedirlos. Sin tocar sus datos (para eso, la 69).
.PARAMETER Usb
    Un telefono de verdad (por cable o por Wi-Fi) aunque haya un emulador
    abierto. Sin ninguno abierto, el movil conectado se usa solo, sin -Usb.
.PARAMETER Serie
    Con -Usb y varios conectados, cual (su serie de "adb devices").
.EXAMPLE
    .\Start-AndroidPermissions.ps1
.EXAMPLE
    .\Start-AndroidPermissions.ps1 -Quitar camara,ubicacion
.EXAMPLE
    .\Start-AndroidPermissions.ps1 -Paquete com.empresa.app -Dar notificaciones
.EXAMPLE
    .\Start-AndroidPermissions.ps1 -Reiniciar
#>

param(
    [string]$Paquete,
    [string[]]$Dar = @(),
    [string[]]$Quitar = @(),
    [switch]$Reiniciar,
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
Write-Log "  Permisos de la app" "INFO"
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

function Get-Estado { return (ConvertFrom-DumpsysPermisos -Texto (Invoke-AndroidShell -Adb $adb -Serie $Serie -Argumentos @('dumpsys', 'package', $app)) -Paquete $app) }
function Write-Estado {
    param($Estado, [string]$Titulo)
    Write-Host ""
    Write-Host $Titulo -ForegroundColor Cyan
    $l = @(Format-AndroidPermisosEstado -Estado $Estado)
    if ($l.Count) { foreach ($x in $l) { Write-Host $x -ForegroundColor $(if ($x -match '^\s+concedido') { 'Green' } else { 'Yellow' }) } }
    else { Write-Host "    La app no pide ninguno de los que concede el usuario (camara, ubicacion...)." -ForegroundColor Gray }
}

$antes = Get-Estado
if (-not $antes) { Write-Log "La app $app no esta instalada en $Serie. Compilala e instalala:  .\bin\start\Start-AndroidApp.bat" "ERROR"; exit 1 }

$hayCambios = $Reiniciar -or @(ConvertTo-AndroidListaPermisos -Texto $Dar).Count -or @(ConvertTo-AndroidListaPermisos -Texto $Quitar).Count
if (-not $hayCambios) {
    Write-Estado -Estado $antes -Titulo "Permisos de $app en $($Serie):"
    Write-Host ""
    Write-Host "  Para cambiarlos:  -Quitar camara   -Dar camara,ubicacion   -Reiniciar (como recien instalada)" -ForegroundColor Gray
    exit 0
}

# Todo lo pedido, comprobado antes de tocar nada.
$paraDar = Resolve-AndroidPermisos -Pedido $Dar -Declarados $antes.Pedidos
$paraQuitar = Resolve-AndroidPermisos -Pedido $Quitar -Declarados $antes.Pedidos
$errores = @($paraDar.Errores) + @($paraQuitar.Errores)
if ($errores.Count) {
    foreach ($e in $errores) { Write-Log $e "ERROR" }
    Write-Log "  No se ha cambiado nada. Los que pide la app:  .\bin\start\Start-AndroidPermissions.bat -Paquete $app" "INFO"
    exit 1
}
$todos = if ($Reiniciar) { @(Get-AndroidPermisosRuntime -Estado $antes) } else { @() }

$filas = @(Set-AndroidPermisos -Adb $adb -Serie $Serie -Paquete $app -Dar $paraDar.Nombres -Quitar $paraQuitar.Nombres -Reiniciar $todos)
$verbo = @{ dar = 'Dado'; quitar = 'Quitado'; reiniciar = 'Como recien instalada' }
foreach ($f in $filas) {
    $nombre = Get-AndroidPermisoCorto -Nombre $f.Permiso
    if ($f.Ok) { Write-Log "$($verbo[$f.Accion]): $nombre" "SUCCESS" }
    else { Write-Log "No se pudo ($($f.Accion)) $($nombre): $($f.Detalle)" "ERROR" }
}
if ($Reiniciar -and -not $todos.Count) { Write-Log "La app no pide ninguno de los que concede el usuario: no hay nada que reiniciar." "INFO" }
if (@($filas | Where-Object { $_.Detalle -eq 'sin-flags' }).Count) {
    Write-Log "  Este Android no sabe borrar el 'no volver a preguntar': si alguno lo tenia, para que vuelva a preguntar, borra los datos de la app:  .\bin\start\Start-AndroidEmulator.bat -Limpiar -Paquete $app" "WARN"
}
if (@($filas | Where-Object { $_.Ok -and $_.Accion -ne 'dar' }).Count) {
    Write-Log "  Android cierra la app al quitarle un permiso: abrela otra vez para ver como se porta." "INFO"
}

$despues = Get-Estado
if ($despues) { Write-Estado -Estado $despues -Titulo "Ahora:" }
exit $(if (@($filas | Where-Object { -not $_.Ok }).Count) { 1 } else { 0 })
