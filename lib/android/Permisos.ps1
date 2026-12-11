#Requires -Version 5.1
<#
    Android: los permisos de la app en el telefono (opcion 76). Ver como estan,
    darlos, quitarlos, o dejarlos como recien instalada (que vuelva a
    preguntar): para probar que hace la app cuando el usuario dice que no, sin
    ir a Ajustes a mano cada vez.

    Lo que hay se lee de "dumpsys package <app>"; se cambia con "pm grant",
    "pm revoke" y "pm clear-permission-flags". Solo los permisos que la app
    declara en su AndroidManifest.xml: pm no deja tocar otros.

    Parte de lib\Android.ps1, que es quien la carga (ver alli el orden).
#>

# Nombres cortos para los de siempre. Cada uno vale por los de su grupo que la
# app pida (ubicacion: la precisa, la aproximada y la de segundo plano), en este
# orden: Android no da la de segundo plano sin las otras.
$AndroidPermisosAlias = [ordered]@{
    camara         = @('CAMERA')
    microfono      = @('RECORD_AUDIO')
    ubicacion      = @('ACCESS_FINE_LOCATION', 'ACCESS_COARSE_LOCATION', 'ACCESS_BACKGROUND_LOCATION')
    notificaciones = @('POST_NOTIFICATIONS')
    contactos      = @('READ_CONTACTS', 'WRITE_CONTACTS', 'GET_ACCOUNTS')
    calendario     = @('READ_CALENDAR', 'WRITE_CALENDAR')
    fotos          = @('READ_MEDIA_IMAGES', 'READ_MEDIA_VIDEO', 'READ_MEDIA_VISUAL_USER_SELECTED', 'READ_EXTERNAL_STORAGE')
    archivos       = @('READ_EXTERNAL_STORAGE', 'WRITE_EXTERNAL_STORAGE')
    telefono       = @('READ_PHONE_STATE', 'CALL_PHONE')
    sms            = @('SEND_SMS', 'RECEIVE_SMS', 'READ_SMS')
    bluetooth      = @('BLUETOOTH_CONNECT', 'BLUETOOTH_SCAN')
}
$AndroidPermisoPrefijo = 'android.permission.'

function Get-DumpsysPaqueteBloque {
    <#
        De "dumpsys package <paquete>", solo el primer bloque "Package [<paquete>]"
        (detras puede venir el de la version de fabrica, en "Hidden system
        packages"). $null si no esta: la app no esta instalada.
    #>
    param([AllowEmptyString()][string]$Texto, [Parameter(Mandatory=$true)][string]$Paquete)
    $t = "$Texto"
    $i = $t.IndexOf("Package [$Paquete]")
    if ($i -lt 0) { return $null }
    $b = $t.Substring($i)
    $sig = $b.IndexOf('Package [', 1)
    if ($sig -gt 0) { $b = $b.Substring(0, $sig) }
    return $b
}

function Get-DumpsysLista {
    <#
        Las lineas que cuelgan de una cabecera de dumpsys ("requested
        permissions:"): las siguientes con mas sangria que ella, sin la sangria.
        La primera vez que sale; vacia si no sale.
    #>
    param([AllowEmptyString()][string]$Bloque, [Parameter(Mandatory=$true)][string]$Cabecera)
    $lineas = @("$Bloque" -split "`r?`n")
    $res = @()
    for ($i = 0; $i -lt $lineas.Count; $i++) {
        if ($lineas[$i].Trim() -ne $Cabecera) { continue }
        $sangria = $lineas[$i].Length - $lineas[$i].TrimStart().Length
        for ($j = $i + 1; $j -lt $lineas.Count; $j++) {
            $l = $lineas[$j]
            if (-not $l.Trim()) { break }
            if (($l.Length - $l.TrimStart().Length) -le $sangria) { break }
            $res += $l.Trim()
        }
        break
    }
    return $res
}

function ConvertFrom-DumpsysPermisos {
    <#
        Los permisos de la app, de "dumpsys package <paquete>": Pedidos (los que
        declara, con su nombre entero) y Runtime (los que el usuario concede o
        no, del primer usuario: Nombre, Concedido y Flags, p. ej. USER_FIXED =
        "no volver a preguntar"). $null si la app no esta instalada.
    #>
    param([AllowEmptyString()][string]$Texto, [Parameter(Mandatory=$true)][string]$Paquete)
    $b = Get-DumpsysPaqueteBloque -Texto $Texto -Paquete $Paquete
    if ($null -eq $b) { return $null }
    $pedidos = @(Get-DumpsysLista -Bloque $b -Cabecera 'requested permissions:' | ForEach-Object { if ($_ -match '^([A-Za-z0-9_.]+)') { $Matches[1] } })
    $runtime = @(Get-DumpsysLista -Bloque $b -Cabecera 'runtime permissions:' | ForEach-Object {
        $m = [regex]::Match($_, '^([A-Za-z0-9_.]+):\s*granted=(true|false)(?:,\s*flags=\[\s*([^\]]*)\])?')
        if ($m.Success) {
            [PSCustomObject]@{
                Nombre    = $m.Groups[1].Value
                Concedido = ($m.Groups[2].Value -eq 'true')
                Flags     = @($m.Groups[3].Value -split '\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
            }
        }
    })
    return [PSCustomObject]@{ Pedidos = $pedidos; Runtime = $runtime }
}

function Get-AndroidPermisoCorto {
    <# android.permission.CAMERA -> CAMERA; los de otras apps, enteros. #>
    param([Parameter(Mandatory=$true)][string]$Nombre)
    if ($Nombre.StartsWith($AndroidPermisoPrefijo)) { return $Nombre.Substring($AndroidPermisoPrefijo.Length) }
    return $Nombre
}

function Get-AndroidPermisoAlias {
    <# El nombre corto del kit de un permiso (CAMERA -> camara), o $null. #>
    param([Parameter(Mandatory=$true)][string]$Nombre)
    $c = Get-AndroidPermisoCorto -Nombre $Nombre
    foreach ($k in $AndroidPermisosAlias.Keys) { if ($AndroidPermisosAlias[$k] -contains $c) { return $k } }
    return $null
}

function ConvertTo-AndroidListaPermisos {
    <#
        Lo que se escribio (-Dar camara,ubicacion; o "camara ubicacion"; o varios
        argumentos) como una lista: un .bat pasa "camara,ubicacion" como uno solo.
    #>
    param([AllowEmptyCollection()][string[]]$Texto = @())
    return @($Texto | ForEach-Object { "$_" -split '[,;\s]+' } | Where-Object { $_ })
}

function Resolve-AndroidPermisos {
    <#
        Los permisos de -Pedido (nombres cortos del kit, el de Android a secas
        como CAMERA, o el entero) como nombres enteros, solo los que la app
        declara (-Declarados): Nombres, sin repetir y en orden, y Errores (lo que
        no es un permiso o la app no pide).
    #>
    param([AllowEmptyCollection()][string[]]$Pedido = @(), [AllowEmptyCollection()][string[]]$Declarados = @())
    $nombres = New-Object System.Collections.Generic.List[string]
    $errores = @()
    foreach ($p in @(ConvertTo-AndroidListaPermisos -Texto $Pedido)) {
        $k = $p.ToLowerInvariant()
        if ($AndroidPermisosAlias.Contains($k)) {
            $suyos = @($AndroidPermisosAlias[$k] | ForEach-Object { $AndroidPermisoPrefijo + $_ } | Where-Object { $Declarados -contains $_ })
            if (-not $suyos.Count) { $errores += "La app no pide ningun permiso de $k ($(@($AndroidPermisosAlias[$k]) -join ', '))."; continue }
            foreach ($s in $suyos) { if (-not $nombres.Contains($s)) { $nombres.Add($s) } }
            continue
        }
        if ($p -notmatch '^[A-Za-z][A-Za-z0-9_.]*$') { $errores += "'$p' no es un permiso."; continue }
        $entero = if ($p.Contains('.')) { $p } else { $AndroidPermisoPrefijo + $p.ToUpperInvariant() }
        if ($Declarados -notcontains $entero) { $errores += "La app no pide $(Get-AndroidPermisoCorto -Nombre $entero): solo se pueden dar o quitar los que declara su AndroidManifest.xml."; continue }
        if (-not $nombres.Contains($entero)) { $nombres.Add($entero) }
    }
    return [PSCustomObject]@{ Nombres = @($nombres); Errores = $errores }
}

function Get-AndroidPermisosRuntime {
    <#
        Los permisos que el usuario concede o no de la app: los de "runtime
        permissions" y, por si esa version de Android no los lista todos, los que
        declara de los que conoce el kit. Son los que se dejan como recien
        instalada.
    #>
    param([Parameter(Mandatory=$true)]$Estado)
    $conocidos = @($AndroidPermisosAlias.Values | ForEach-Object { $_ } | ForEach-Object { $AndroidPermisoPrefijo + $_ })
    $todos = @(@($Estado.Runtime | ForEach-Object { $_.Nombre }) + @($Estado.Pedidos | Where-Object { $conocidos -contains $_ }))
    return @($todos | Select-Object -Unique)
}

function Set-AndroidPermisos {
    <#
        Da (-Dar) y quita (-Quitar) permisos a la app, o la deja como recien
        instalada (-Reiniciar: los quita y borra "lo eligio el usuario" y "no
        volver a preguntar", para que vuelva a preguntar). Nombres enteros, ya
        resueltos. Devuelve una fila por cambio: Accion, Permiso, Ok y Detalle
        (lo que dijo pm si fallo, o 'sin-flags' si ese Android no sabe borrar
        el "no volver a preguntar").
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Adb,
        [Parameter(Mandatory=$true)][string]$Serie,
        [Parameter(Mandatory=$true)][string]$Paquete,
        [AllowEmptyCollection()][string[]]$Dar = @(),
        [AllowEmptyCollection()][string[]]$Quitar = @(),
        [AllowEmptyCollection()][string[]]$Reiniciar = @()
    )
    # pm no dice nada cuando sale bien; cuando no, una excepcion o un error.
    $pm = { param([string[]]$a) Invoke-AndroidShell -Adb $Adb -Serie $Serie -Argumentos (@('pm') + $a) }
    $filas = @()
    foreach ($p in $Dar) {
        $o = & $pm @('grant', $Paquete, $p)
        $filas += [PSCustomObject]@{ Accion = 'dar'; Permiso = $p; Ok = -not $o; Detalle = $o }
    }
    foreach ($p in $Quitar) {
        $o = & $pm @('revoke', $Paquete, $p)
        $filas += [PSCustomObject]@{ Accion = 'quitar'; Permiso = $p; Ok = -not $o; Detalle = $o }
    }
    foreach ($p in $Reiniciar) {
        $o = & $pm @('revoke', $Paquete, $p)
        $detalle = $o
        if (-not $o) {
            $f = & $pm @('clear-permission-flags', $Paquete, $p, 'user-set', 'user-fixed')
            if ($f -match '(?i)unknown command') { $detalle = 'sin-flags' }
            elseif ($f) { $detalle = $f }
        }
        $filas += [PSCustomObject]@{ Accion = 'reiniciar'; Permiso = $p; Ok = -not $o; Detalle = $detalle }
    }
    return $filas
}

function Format-AndroidPermisosEstado {
    <#
        Como estan los permisos de la app, una linea por cada uno de los que el
        usuario concede o no: concedido o denegado, su nombre (con el corto del
        kit) y si se marco "no volver a preguntar".
    #>
    param([Parameter(Mandatory=$true)]$Estado)
    $l = @()
    foreach ($r in @($Estado.Runtime | Sort-Object { Get-AndroidPermisoCorto -Nombre $_.Nombre })) {
        $alias = Get-AndroidPermisoAlias -Nombre $r.Nombre
        $l += ("    {0,-10} {1}{2}{3}" -f $(if ($r.Concedido) { 'concedido' } else { 'denegado' }), (Get-AndroidPermisoCorto -Nombre $r.Nombre),
            $(if ($alias) { " ($alias)" }), $(if (@($r.Flags) -contains 'USER_FIXED') { '  - no vuelve a preguntar' }))
    }
    return $l
}

function Get-AndroidPermisosMenu {
    <# Lo que se explica en el menu del kit (76) y en el del paquete, igual en los dos. #>
    return @(
        "     Intro: ver como estan                q camara: quitar"
        "     d camara ubicacion: dar              r: como recien instalada (vuelve a preguntar)"
        "     Nombres cortos: $(@($AndroidPermisosAlias.Keys) -join ', '); o el de Android (CAMERA)."
    )
}

function ConvertFrom-AndroidPermisosEleccion {
    <#
        Lo que se escribio en el menu: Argumentos para Start-AndroidPermissions
        (vacio = ver como estan) y Error.
    #>
    param([AllowEmptyString()][string]$Texto)
    $t = @("$Texto".Trim() -split '\s+', 2)
    $que = $t[0].ToLowerInvariant()
    $resto = if ($t.Count -ge 2) { $t[1].Trim() } else { '' }
    $r = { param($a, $e) [PSCustomObject]@{ Argumentos = @($a); Error = $e } }
    if (-not $que) { return (& $r @() $null) }
    if ($que -in @('r', 'reiniciar')) { return (& $r @('-Reiniciar') $null) }
    if ($que -in @('q', 'quitar', 'd', 'dar')) {
        if (-not $resto) { return (& $r @() "Di que permiso: $que camara") }
        $param = if ($que.StartsWith('q')) { '-Quitar' } else { '-Dar' }
        return (& $r @($param, ((ConvertTo-AndroidListaPermisos -Texto $resto) -join ',')) $null)
    }
    return (& $r @() "'$Texto' no es ninguna: Intro, q <permisos>, d <permisos> o r.")
}
