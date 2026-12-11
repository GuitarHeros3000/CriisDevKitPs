#Requires -Version 5.1
<#
    Android: los ajustes del telefono para probar (opcion 68).

    Parte de lib\Android.ps1, que es quien la carga (ver alli el orden).
#>

# --------------------------------------------------------------------------
# Ajustes del telefono para probar (opcion 68): tema, letra, red, animaciones
# e idioma de la app, y dejarlos como estaban
# --------------------------------------------------------------------------

# Donde apunta el TELEFONO como estaba cada ajuste antes de que el kit lo
# cambiara. En el propio telefono y no en el PC: un emulador que se borra se
# lleva las dos cosas a la vez, un movil USB se puede dejar como estaba desde
# otro PC, y dos emuladores que usan el mismo puerto (emulator-5554) en dias
# distintos no se confunden.
$AndroidAjustesArchivo = '/data/local/tmp/criisdevkit-ajustes.txt'

# La ubicacion que puso el kit en el emulador (adb emu geo fix). Se apunta
# porque leerla de vuelta no es fiable: Android solo la toma si alguna app esta
# pidiendo la ubicacion. Sin archivo, el emulador esta en la suya de fabrica.
$AndroidUbicacionArchivo = '/data/local/tmp/criisdevkit-ubicacion.txt'
$AndroidUbicacionFabrica = '37.4219983,-122.084'

# Los ajustes de la opcion 68, uno por fila. Anadir uno es anadir su fila aqui y
# su parametro en Start-AndroidSettings (una prueba vigila que esten los dos).
#
#   Id          la clave que se apunta en el telefono (con varias Settings, una
#               por cada una: anim.window_animation_scale). NO se cambia: es lo
#               que hay apuntado en los telefonos para poder deshacerlo.
#   Nombre      lo que ve el usuario. Param, el parametro de Start-AndroidSettings.
#   Clase       como se habla con Android (Read-AndroidAjuste, Write-AndroidAjuste):
#                 setting  settings get/put/delete <Ns> <Settings>
#                 uimode   cmd uimode night
#                 avion    cmd connectivity airplane-mode
#                 locale   cmd locale get/set-app-locales (el idioma de UNA app)
#                 bateria  dumpsys battery (set level / unplug; real = reset)
#                 ubicacion adb emu geo fix (solo el emulador; fabrica = la suya)
#   Valores     palabra del usuario -> valor de Android (o Escala: minimo y maximo)
#   PorDefecto  en una escala, lo que vale 'null' (el ajuste nunca se toco)
#   Textos      valor de Android -> lo que se ensena (admite comodines; '*', el resto)
#   Mixto       lo que se ensena si sus Settings no estan iguales
#   Ayuda       lo que se acepta, para el error
#   Menu        lo que ofrece el menu: numero -> (palabra, texto)
$AndroidAjustes = @(
    [PSCustomObject]@{
        Id = 'tema'; Nombre = 'Tema'; Param = 'Tema'; Clase = 'uimode'
        Valores = [ordered]@{ oscuro = 'yes'; claro = 'no'; auto = 'auto'; automatico = 'auto' }
        Textos  = [ordered]@{ yes = 'oscuro'; no = 'claro'; auto = 'automatico (segun la hora)'; 'custom*' = 'programado' }
        Ayuda   = 'oscuro, claro o auto'
        Menu    = [ordered]@{ '1' = @('oscuro', 'tema oscuro'); '2' = @('claro', 'tema claro') }
    }
    [PSCustomObject]@{
        Id = 'letra'; Nombre = 'Letra'; Param = 'Letra'; Clase = 'setting'; Ns = 'system'; Settings = @('font_scale')
        Escala = @(0.5, 2); PorDefecto = '1'
        Ayuda  = 'un numero de 0,5 a 2 (1 = normal, 1,3 = grande, 2 = la mas grande)'
        Menu   = [ordered]@{ '3' = @('1.3', 'letra grande'); '4' = @('2', 'letra la mas grande'); '5' = @('1', 'letra normal') }
    }
    [PSCustomObject]@{
        Id = 'red'; Nombre = 'Red'; Param = 'Red'; Clase = 'avion'
        Valores = [ordered]@{ no = 'enabled'; si = 'disabled' }
        Textos  = [ordered]@{ enabled = 'no (modo avion)'; '*' = 'si' }
        Ayuda   = 'no (modo avion) o si'
        Menu    = [ordered]@{ '6' = @('no', 'sin red'); '7' = @('si', 'con red') }
    }
    [PSCustomObject]@{
        Id = 'anim'; Nombre = 'Animaciones'; Param = 'Animaciones'; Clase = 'setting'; Ns = 'global'
        Settings = @('window_animation_scale', 'transition_animation_scale', 'animator_duration_scale')
        Valores  = [ordered]@{ no = '0'; si = '1' }; PorDefecto = '1'; Mixto = 'a otra velocidad'
        Ayuda    = 'no o si'
        Menu     = [ordered]@{ '8' = @('no', 'sin animaciones'); '9' = @('si', 'con animaciones') }
    }
    # Un nivel fijo y sin cargador, para ver como se porta la app con la bateria
    # baja. Lo de antes es 'real': Android vuelve a leer la de verdad (reset).
    [PSCustomObject]@{
        Id = 'bateria'; Nombre = 'Bateria'; Param = 'Bateria'; Clase = 'bateria'
        Ayuda = "un nivel de 0 a 100 (sin cargador), o 'real' para la de verdad"
        Menu  = [ordered]@{ '10' = @('15', 'bateria baja (15%)'); '11' = @('real', 'bateria de verdad') }
    }
    # Donde esta el telefono, para una app que usa el GPS. Solo en el emulador:
    # en un movil hace falta una app de ubicacion simulada.
    [PSCustomObject]@{
        Id = 'ubicacion'; Nombre = 'Ubicacion'; Param = 'Ubicacion'; Clase = 'ubicacion'
        Ayuda = "latitud,longitud con punto (p. ej. 19.4326,-99.1332), o 'fabrica' para la del emulador"
    }
    [PSCustomObject]@{
        Id = 'idioma'; Nombre = 'Idioma'; Param = 'Idioma'; Clase = 'locale'
        Ayuda = "una etiqueta como es, en-US, ar o pt-BR (varias, separadas por comas), o 'sistema' para el del telefono"
    }
)

function Get-AndroidAjuste {
    <# La fila de $AndroidAjustes de un ajuste, por su Id o su Param (tema, Animaciones...). #>
    param([Parameter(Mandatory=$true)][string]$Nombre)
    $f = @($AndroidAjustes | Where-Object { $_.Id -eq $Nombre -or $_.Param -eq $Nombre })[0]
    if (-not $f) { throw "Ajuste desconocido: $Nombre" }
    return $f
}

function Get-AndroidAjusteDeClave {
    <#
        De una clave apuntada (tema, letra, anim.window_animation_scale,
        idioma:com.empresa.app...): Fila (la de $AndroidAjustes), Setting (con
        Clase setting, el de esa clave) y App (con Clase locale). $null si la
        clave no es de ningun ajuste.
    #>
    param([Parameter(Mandatory=$true)][string]$Clave)
    foreach ($f in $AndroidAjustes) {
        if ($f.Clase -eq 'locale') {
            if ($Clave.StartsWith("$($f.Id):") -and $Clave.Length -gt $f.Id.Length + 1) { return [PSCustomObject]@{ Fila = $f; Setting = $null; App = $Clave.Substring($f.Id.Length + 1) } }
            continue
        }
        if ($f.Clase -eq 'setting' -and @($f.Settings).Count -gt 1) {
            foreach ($s in $f.Settings) { if ($Clave -eq "$($f.Id).$s") { return [PSCustomObject]@{ Fila = $f; Setting = $s; App = $null } } }
            continue
        }
        if ($Clave -eq $f.Id) { return [PSCustomObject]@{ Fila = $f; Setting = $(if ($f.Clase -eq 'setting') { @($f.Settings)[0] } else { $null }); App = $null } }
    }
    return $null
}

function Get-AndroidAjusteClaves {
    <#
        Las claves que se apuntan de un ajuste (-Fila): la suya; una por Setting
        si tiene varias; o, con Clase locale, la de la app (-Paquete).
    #>
    param([Parameter(Mandatory=$true)]$Fila, [string]$Paquete)
    if ($Fila.Clase -eq 'locale') { if ($Paquete) { return @("$($Fila.Id):$Paquete") }; return @() }
    if ($Fila.Clase -eq 'setting' -and @($Fila.Settings).Count -gt 1) { return @($Fila.Settings | ForEach-Object { "$($Fila.Id).$_" }) }
    return @($Fila.Id)
}

function Invoke-AndroidShell {
    <#
        "adb -s <serie> shell ..." y su salida como texto. Es lo unico que toca
        el telefono en los ajustes: las pruebas lo cambian por un telefono de
        mentira. Los argumentos le llegan al sh del telefono: lo que venga de
        fuera, por ConvertTo-AdbShellArg.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Adb,
        [Parameter(Mandatory=$true)][string]$Serie,
        [string[]]$Argumentos = @()
    )
    $r = Invoke-NativeCommand -FilePath $Adb -Arguments (@('-s', $Serie, 'shell') + $Argumentos) -Quiet
    return ([string]$r.Output).Trim()
}

function Invoke-AndroidEmu {
    <#
        "adb -s <serie> emu ...": la consola del emulador (la ubicacion se pone
        ahi, no con shell). Como Invoke-AndroidShell, aparte para que las
        pruebas la cambien por un emulador de mentira.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Adb,
        [Parameter(Mandatory=$true)][string]$Serie,
        [string[]]$Argumentos = @()
    )
    $r = Invoke-NativeCommand -FilePath $Adb -Arguments (@('-s', $Serie, 'emu') + $Argumentos) -Quiet
    return ([string]$r.Output).Trim()
}

function ConvertTo-AndroidUbicacion {
    <#
        "latitud,longitud" (con punto; separadas por coma, espacio o punto y
        coma) como Lat y Lon, o $null si no lo es o se sale del mapa. 'fabrica'
        es la del emulador ($AndroidUbicacionFabrica).
    #>
    param([AllowEmptyString()][string]$Texto)
    $t = "$Texto".Trim()
    if ($t -eq 'fabrica') { $t = $AndroidUbicacionFabrica }
    $m = [regex]::Match($t, '^(-?\d{1,3}(?:\.\d+)?)\s*[,; ]\s*(-?\d{1,3}(?:\.\d+)?)$')
    if (-not $m.Success) { return $null }
    $c = [Globalization.CultureInfo]::InvariantCulture
    $lat = [double]::Parse($m.Groups[1].Value, $c); $lon = [double]::Parse($m.Groups[2].Value, $c)
    if ([math]::Abs($lat) -gt 90 -or [math]::Abs($lon) -gt 180) { return $null }
    return [PSCustomObject]@{ Lat = $lat; Lon = $lon; Texto = ('{0},{1}' -f $lat.ToString($c), $lon.ToString($c)) }
}

function ConvertTo-AndroidAjusteNumero {
    <#
        Una escala de Android (letra, animaciones) como numero. Sin valor ('null':
        nunca se toco) es la de fabrica, -PorDefecto. $null si no es un numero.
    #>
    param([AllowEmptyString()][string]$Texto, [string]$PorDefecto = '1')
    if ([string]::IsNullOrEmpty($Texto) -or $Texto -eq 'null') { $Texto = $PorDefecto }
    $n = 0.0
    if ([double]::TryParse($Texto, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$n)) { return $n }
    return $null
}

function Test-AndroidAjusteIgual {
    <#
        Si dos valores de un ajuste son el mismo para Android: los de una escala
        (con PorDefecto) como numero ('null' = el de fabrica, '1' = '1.0'), lo
        demas como texto sin distinguir mayusculas.
    #>
    param([Parameter(Mandatory=$true)][string]$Clave, [AllowEmptyString()][string]$A, [AllowEmptyString()][string]$B)
    $d = Get-AndroidAjusteDeClave -Clave $Clave
    if ($d -and $d.Fila.Clase -eq 'ubicacion') {
        # Dos ubicaciones son la misma a menos de unos metros.
        $x = ConvertTo-AndroidUbicacion $A; $y = ConvertTo-AndroidUbicacion $B
        return ($x -and $y -and [math]::Abs($x.Lat - $y.Lat) -lt 0.0001 -and [math]::Abs($x.Lon - $y.Lon) -lt 0.0001)
    }
    if ($d -and $d.Fila.PorDefecto) {
        $x = ConvertTo-AndroidAjusteNumero $A -PorDefecto $d.Fila.PorDefecto
        $y = ConvertTo-AndroidAjusteNumero $B -PorDefecto $d.Fila.PorDefecto
        return ($null -ne $x -and $null -ne $y -and [math]::Abs($x - $y) -lt 0.001)
    }
    return [string]::Equals("$A", "$B", [StringComparison]::OrdinalIgnoreCase)
}

function Get-AndroidAjusteNombre {
    <# El nombre de una clave para el usuario: el de su ajuste (anim.* son "Animaciones"; un idioma, "Idioma de <app>"). #>
    param([Parameter(Mandatory=$true)][string]$Clave)
    $d = Get-AndroidAjusteDeClave -Clave $Clave
    if (-not $d) { return $Clave }
    if ($d.App) { return "$($d.Fila.Nombre) de $($d.App)" }
    return $d.Fila.Nombre
}

function Read-AndroidAjuste {
    <#
        Lo que vale ahora un ajuste en el telefono, tal cual lo dice Android.
        Devuelve Valor ($null si no se pudo leer), Error (por que, corto, para
        el usuario), SinApp ($true si es el idioma de una app que no esta) y
        Viejo ($true si es que ese Android no lo tiene: la salida es abrir la
        app en uno mas nuevo, y eso se dice una vez y no en cada ajuste).

        Segun la Clase de su ajuste:
          setting  settings get <Ns> <Setting>     1.3, 0, ... o null (nunca se toco)
          uimode   cmd uimode night                yes | no | auto | custom_...
          avion    cmd connectivity airplane-mode  enabled (modo avion) | disabled
          locale   cmd locale get-app-locales      es-ES,en, o '' (el del telefono)
          bateria  dumpsys battery                 15 (el nivel puesto) | real
          ubicacion  la apuntada por el kit        19.4326,-99.1332 | la de fabrica
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Adb,
        [Parameter(Mandatory=$true)][string]$Serie,
        [Parameter(Mandatory=$true)][string]$Clave
    )
    $d = Get-AndroidAjusteDeClave -Clave $Clave
    if (-not $d) { throw "Ajuste desconocido: $Clave" }
    $valor = $null; $err = $null; $sinApp = $false; $viejo = $false
    switch ($d.Fila.Clase) {
        'uimode' {
            $o = Invoke-AndroidShell -Adb $Adb -Serie $Serie -Argumentos @('cmd', 'uimode', 'night')
            $m = [regex]::Match($o, '(?m)^Night mode:\s*(\S+)')
            if ($m.Success) { $valor = $m.Groups[1].Value } else { $err = 'este telefono no deja cambiar el tema desde fuera' }
        }
        'setting' {
            $o = Invoke-AndroidShell -Adb $Adb -Serie $Serie -Argumentos @('settings', 'get', $d.Fila.Ns, (ConvertTo-AdbShellArg $d.Setting))
            $m = [regex]::Match($o, '(?m)^(null|\d+(\.\d+)?)\s*$')
            if ($m.Success) { $valor = $m.Groups[1].Value } else { $err = "no se pudo leer ($o)" }
        }
        'avion' {
            $o = Invoke-AndroidShell -Adb $Adb -Serie $Serie -Argumentos @('cmd', 'connectivity', 'airplane-mode')
            $m = [regex]::Match($o, '(?m)^\s*(enabled|disabled)\s*$')
            if ($m.Success) { $valor = $m.Groups[1].Value } else { $err = 'en este Android no se puede desde fuera (hace falta el 9 o mas nuevo; a mano, el modo avion)'; $viejo = $true }
        }
        'locale' {
            $o = Invoke-AndroidShell -Adb $Adb -Serie $Serie -Argumentos @('cmd', 'locale', 'get-app-locales', (ConvertTo-AdbShellArg $d.App))
            $m = [regex]::Match($o, 'are \[([^\]]*)\]')
            if ($m.Success) { $valor = $m.Groups[1].Value }
            elseif ($o -match 'Unknown package') { $err = "$($d.App) no esta instalada en este telefono"; $sinApp = $true }
            else { $err = 'en este Android no hay idioma por app (llego en el 13)'; $viejo = $true }
        }
        'bateria' {
            # Con un nivel puesto, Android deja de leer la de verdad y lo dice:
            # "(UPDATES STOPPED -- use 'reset' to restart)".
            $o = Invoke-AndroidShell -Adb $Adb -Serie $Serie -Argumentos @('dumpsys', 'battery')
            $m = [regex]::Match($o, '(?m)^\s*level:\s*(\d+)')
            if (-not $m.Success) { $err = 'no se pudo leer la bateria' }
            elseif ($o -match 'UPDATES STOPPED') { $valor = $m.Groups[1].Value }
            else { $valor = 'real' }
        }
        'ubicacion' {
            if ($Serie -notmatch '^emulator-\d+$') { $err = 'solo en el emulador (en un movil hace falta una app de ubicacion simulada)' }
            else {
                $o = Invoke-AndroidShell -Adb $Adb -Serie $Serie -Argumentos @('cat', $AndroidUbicacionArchivo)
                $u = ConvertTo-AndroidUbicacion (@($o -split "`r?`n")[0])
                $valor = if ($u) { $u.Texto } else { 'fabrica' }
            }
        }
    }
    return [PSCustomObject]@{ Valor = $valor; Error = $err; SinApp = $sinApp; Viejo = $viejo }
}

function Write-AndroidAjuste {
    <#
        Pone un ajuste a un valor tal cual lo entiende Android (el que devuelve
        Read-AndroidAjuste). En un setting, 'null' lo borra: el de fabrica. En el
        idioma, '' quita el de la app (vuelve al del telefono). No comprueba
        nada: quien llama lo vuelve a leer.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Adb,
        [Parameter(Mandatory=$true)][string]$Serie,
        [Parameter(Mandatory=$true)][string]$Clave,
        [AllowEmptyString()][string]$Valor
    )
    $d = Get-AndroidAjusteDeClave -Clave $Clave
    if (-not $d) { throw "Ajuste desconocido: $Clave" }
    switch ($d.Fila.Clase) {
        'uimode' { $a = @('cmd', 'uimode', 'night', (ConvertTo-AdbShellArg $Valor)) }
        'avion'  { $a = @('cmd', 'connectivity', 'airplane-mode', $(if ($Valor -eq 'enabled') { 'enable' } else { 'disable' })) }
        'setting' {
            if ([string]::IsNullOrEmpty($Valor) -or $Valor -eq 'null') { $a = @('settings', 'delete', $d.Fila.Ns, (ConvertTo-AdbShellArg $d.Setting)) }
            else { $a = @('settings', 'put', $d.Fila.Ns, (ConvertTo-AdbShellArg $d.Setting), (ConvertTo-AdbShellArg $Valor)) }
        }
        'locale' {
            # Sin --locales, Android le quita el idioma propio a la app.
            $a = @('cmd', 'locale', 'set-app-locales', (ConvertTo-AdbShellArg $d.App))
            if ($Valor) { $a += @('--locales', (ConvertTo-AdbShellArg $Valor)) }
        }
        'bateria' {
            if ($Valor -eq 'real') { $a = @('dumpsys', 'battery', 'reset') }
            else {
                # Sin cargador, o la app la veria cargando y no haria lo de la bateria baja.
                [void](Invoke-AndroidShell -Adb $Adb -Serie $Serie -Argumentos @('dumpsys', 'battery', 'unplug'))
                $a = @('dumpsys', 'battery', 'set', 'level', ([string][int]$Valor))
            }
        }
        'ubicacion' {
            # geo fix va con la LONGITUD primero. Lo que se pone se apunta (ver
            # $AndroidUbicacionArchivo); la de fabrica, quitando lo apuntado.
            $u = ConvertTo-AndroidUbicacion $Valor
            if (-not $u) { return }
            $c = [Globalization.CultureInfo]::InvariantCulture
            [void](Invoke-AndroidEmu -Adb $Adb -Serie $Serie -Argumentos @('geo', 'fix', $u.Lon.ToString($c), $u.Lat.ToString($c)))
            if (Test-AndroidAjusteIgual -Clave $Clave -A $u.Texto -B $AndroidUbicacionFabrica) { $a = @('rm', '-f', $AndroidUbicacionArchivo) }
            else { $a = @('printf', (ConvertTo-AdbShellArg '%s\n'), (ConvertTo-AdbShellArg $u.Texto), '>', $AndroidUbicacionArchivo) }
        }
    }
    [void](Invoke-AndroidShell -Adb $Adb -Serie $Serie -Argumentos $a)
}

function ConvertFrom-AndroidAjustesGuardados {
    <#
        Lo apuntado en el telefono (una linea clave=valor por ajuste que cambio
        el kit, con el valor de ANTES) como diccionario ordenado. Solo cuentan
        las claves conocidas: un "cat: ...: No such file" no es un ajuste.
    #>
    param([AllowEmptyString()][string]$Texto)
    # Las claves que hay en $AndroidAjustes (Get-AndroidAjusteDeClave); y como clave,
    # nada que lleve espacios: un "cat: ..." no pasa ni por la forma.
    $g = [ordered]@{}
    foreach ($m in [regex]::Matches("$Texto", '(?m)^([\w.:-]+)=([^\r\n]*)')) {
        if (-not (Get-AndroidAjusteDeClave -Clave $m.Groups[1].Value)) { continue }
        if (-not $g.Contains($m.Groups[1].Value)) { $g[$m.Groups[1].Value] = $m.Groups[2].Value }
    }
    return $g
}

function Read-AndroidAjustesGuardados {
    <# Lo apuntado en el telefono (ConvertFrom-AndroidAjustesGuardados); vacio si no hay nada. #>
    param(
        [Parameter(Mandatory=$true)][string]$Adb,
        [Parameter(Mandatory=$true)][string]$Serie,
        [string]$Archivo = $AndroidAjustesArchivo
    )
    return (ConvertFrom-AndroidAjustesGuardados -Texto (Invoke-AndroidShell -Adb $Adb -Serie $Serie -Argumentos @('cat', $Archivo)))
}

function Save-AndroidAjustesGuardados {
    <#
        Apunta en el telefono como estaba cada ajuste (o borra el archivo si ya
        no queda nada que deshacer), y lo vuelve a leer para comprobarlo:
        $true si quedo bien. Sin esa comprobacion, un telefono donde no se
        pudiera escribir cambiaria los ajustes sin forma de volver atras.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Adb,
        [Parameter(Mandatory=$true)][string]$Serie,
        [Parameter(Mandatory=$true)][AllowEmptyCollection()][System.Collections.IDictionary]$Guardados,
        [string]$Archivo = $AndroidAjustesArchivo
    )
    if ($Guardados.Count) {
        $lineas = @($Guardados.Keys | ForEach-Object { ConvertTo-AdbShellArg "$_=$($Guardados[$_])" })
        [void](Invoke-AndroidShell -Adb $Adb -Serie $Serie -Argumentos (@('printf', (ConvertTo-AdbShellArg '%s\n')) + $lineas + @('>', $Archivo)))
    }
    else { [void](Invoke-AndroidShell -Adb $Adb -Serie $Serie -Argumentos @('rm', '-f', $Archivo)) }

    $leido = Read-AndroidAjustesGuardados -Adb $Adb -Serie $Serie -Archivo $Archivo
    if ($leido.Count -ne $Guardados.Count) { return $false }
    foreach ($k in $Guardados.Keys) {
        if (-not $leido.Contains($k) -or "$($leido[$k])" -cne "$($Guardados[$k])") { return $false }
    }
    return $true
}

function Set-AndroidAjustesPrueba {
    <#
        Cambia ajustes del telefono para probar la app. ANTES apunta en el
        telefono como estaba cada uno, y solo la primera vez: cambiar el tema dos
        veces no pierde el de antes del kit. Si no se puede apuntar, no cambia
        nada. Lo que acaba otra vez como estaba deja de estar apuntado.

        -Cambios: clave -> valor de Android (los de Read-AndroidAjuste), como
        los da Get-AndroidAjustesPedidos. Devuelve una fila por clave, en el
        mismo orden: Clave, Antes (el de antes del kit), Ahora (lo que se lee
        despues), Ok, Error y Viejo (ese Android no lo tiene).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Adb,
        [Parameter(Mandatory=$true)][string]$Serie,
        [Parameter(Mandatory=$true)][System.Collections.IDictionary]$Cambios,
        [string]$Archivo = $AndroidAjustesArchivo
    )
    $g = Read-AndroidAjustesGuardados -Adb $Adb -Serie $Serie -Archivo $Archivo
    $filas = [ordered]@{}
    foreach ($k in @($Cambios.Keys)) {
        $l = Read-AndroidAjuste -Adb $Adb -Serie $Serie -Clave $k
        if ($l.Error) { $filas[$k] = [PSCustomObject]@{ Clave = $k; Antes = $null; Ahora = $null; Ok = $false; Error = $l.Error; Viejo = $l.Viejo }; continue }
        if (-not $g.Contains($k)) { $g[$k] = $l.Valor }
        $filas[$k] = $null
    }
    $aCambiar = @($filas.Keys | Where-Object { $null -eq $filas[$_] })

    # Primero se apunta y despues se cambia: si algo se corta a medias, se puede deshacer.
    if ($aCambiar.Count -and -not (Save-AndroidAjustesGuardados -Adb $Adb -Serie $Serie -Guardados $g -Archivo $Archivo)) {
        foreach ($k in $aCambiar) {
            $filas[$k] = [PSCustomObject]@{ Clave = $k; Antes = $null; Ahora = $null; Ok = $false; Error = "no se pudo apuntar en el telefono como estaba ($Archivo): no se cambia nada"; Viejo = $false }
        }
        return @($filas.Values)
    }

    $quitados = 0
    foreach ($k in $aCambiar) {
        Write-AndroidAjuste -Adb $Adb -Serie $Serie -Clave $k -Valor $Cambios[$k]
        $d = Read-AndroidAjuste -Adb $Adb -Serie $Serie -Clave $k
        $ok = (-not $d.Error) -and (Test-AndroidAjusteIgual -Clave $k -A $d.Valor -B $Cambios[$k])
        $filas[$k] = [PSCustomObject]@{
            Clave = $k; Antes = $g[$k]; Ahora = $d.Valor; Ok = $ok
            Error = $(if ($ok) { $null } elseif ($d.Error) { $d.Error } else { 'el telefono no lo cambio' }); Viejo = $d.Viejo
        }
        if (-not $d.Error -and (Test-AndroidAjusteIgual -Clave $k -A $d.Valor -B $g[$k])) { $g.Remove($k); $quitados++ }
    }
    if ($quitados) { [void](Save-AndroidAjustesGuardados -Adb $Adb -Serie $Serie -Guardados $g -Archivo $Archivo) }
    return @($filas.Values)
}

function Restore-AndroidAjustesPrueba {
    <#
        Deja como estaba todo lo que cambio el kit en este telefono (lo apuntado
        por Set-AndroidAjustesPrueba). Lo que vuelve bien deja de estar
        apuntado; lo que no, sigue apuntado para reintentar. El idioma de una
        app que ya no esta cuenta como hecho: no hay a quien devolverselo.
        Devuelve una fila por clave: Clave, Antes, Ahora, Ok, Error y Viejo.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Adb,
        [Parameter(Mandatory=$true)][string]$Serie,
        [string]$Archivo = $AndroidAjustesArchivo
    )
    $g = Read-AndroidAjustesGuardados -Adb $Adb -Serie $Serie -Archivo $Archivo
    if (-not $g.Count) { return @() }
    $filas = @()
    foreach ($k in @($g.Keys)) {
        Write-AndroidAjuste -Adb $Adb -Serie $Serie -Clave $k -Valor $g[$k]
        $d = Read-AndroidAjuste -Adb $Adb -Serie $Serie -Clave $k
        $ok = $d.SinApp -or ((-not $d.Error) -and (Test-AndroidAjusteIgual -Clave $k -A $d.Valor -B $g[$k]))
        $filas += [PSCustomObject]@{
            Clave = $k; Antes = $g[$k]; Ahora = $d.Valor; Ok = $ok
            Error = $(if ($ok) { $null } elseif ($d.Error) { $d.Error } else { 'el telefono no lo cambio' }); Viejo = $d.Viejo
        }
    }
    foreach ($f in $filas) { if ($f.Ok) { $g.Remove($f.Clave) } }
    [void](Save-AndroidAjustesGuardados -Adb $Adb -Serie $Serie -Guardados $g -Archivo $Archivo)
    return $filas
}

function Format-AndroidAjuste {
    <#
        Un ajuste para ensenarlo: -Tipo es el ajuste (su Id o su Param: tema,
        letra, red, animaciones, idioma) y -Valores, clave -> valor de Android
        (las animaciones son tres claves y se ensenan juntas). Como se ensena lo
        dice su fila de $AndroidAjustes: una escala (x1.3, o normal), sus
        Valores (no / si, o Mixto si no estan iguales), sus Textos, o el idioma.
    #>
    param([Parameter(Mandatory=$true)][string]$Tipo, [Parameter(Mandatory=$true)][hashtable]$Valores)
    $f = Get-AndroidAjuste -Nombre $Tipo
    $v = "$(@($Valores.Values)[0])"
    if ($f.Clase -eq 'locale') { if ($v) { return $v }; return 'el del telefono' }
    if ($f.Clase -eq 'bateria') { if ($v -eq 'real') { return 'la de verdad' }; return "$v%, sin cargador" }
    if ($f.Clase -eq 'ubicacion') {
        if (Test-AndroidAjusteIgual -Clave $f.Id -A $v -B 'fabrica') { return 'la de fabrica del emulador' }
        return $v
    }
    if ($f.Escala) {
        $n = ConvertTo-AndroidAjusteNumero $v -PorDefecto $f.PorDefecto
        if ($null -eq $n) { return $v }
        if ([math]::Abs($n - (ConvertTo-AndroidAjusteNumero $f.PorDefecto)) -lt 0.001) { return 'normal' }
        return 'x' + $n.ToString('0.0##', [Globalization.CultureInfo]::InvariantCulture)
    }
    if ($f.Clase -eq 'setting' -and $f.Valores) {
        $ns = @($Valores.Values | ForEach-Object { ConvertTo-AndroidAjusteNumero "$_" -PorDefecto $f.PorDefecto })
        foreach ($palabra in $f.Valores.Keys) {
            $objetivo = ConvertTo-AndroidAjusteNumero $f.Valores[$palabra]
            if (-not @($ns | Where-Object { $null -eq $_ -or [math]::Abs($_ - $objetivo) -ge 0.001 }).Count) { return $palabra }
        }
        return $f.Mixto
    }
    if ($f.Textos) { foreach ($k in $f.Textos.Keys) { if ($v -like $k) { return $f.Textos[$k] } } }
    return $v
}

function Get-AndroidAjustesEstado {
    <#
        Como esta cada ajuste de prueba, para ensenarlo: una fila por ajuste de
        $AndroidAjustes (el idioma, el de la app de -Paquete) con Nombre, Valor,
        Antes (como estaba antes del kit, solo si lo cambio el kit), Error (si
        no se pudo leer) y Viejo. Salen tambien los idiomas de otras apps que el
        kit cambio, para que se vean y se puedan deshacer.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Adb,
        [Parameter(Mandatory=$true)][string]$Serie,
        [string]$Paquete,
        [string]$Archivo = $AndroidAjustesArchivo
    )
    $g = Read-AndroidAjustesGuardados -Adb $Adb -Serie $Serie -Archivo $Archivo
    $grupos = @()
    foreach ($f in $AndroidAjustes) {
        if ($f.Clase -ne 'locale') { $grupos += [PSCustomObject]@{ Nombre = $f.Nombre; Tipo = $f.Id; Claves = @(Get-AndroidAjusteClaves -Fila $f) }; continue }
        $apps = @()
        if ($Paquete) { $apps += $Paquete }
        foreach ($k in $g.Keys) { $d = Get-AndroidAjusteDeClave -Clave $k; if ($d -and $d.Fila -eq $f -and $apps -notcontains $d.App) { $apps += $d.App } }
        foreach ($a in $apps) {
            $grupos += [PSCustomObject]@{ Nombre = $(if ($a -eq $Paquete) { "$($f.Nombre) de la app" } else { "$($f.Nombre) de $a" }); Tipo = $f.Id; Claves = @(Get-AndroidAjusteClaves -Fila $f -Paquete $a) }
        }
    }

    foreach ($gr in $grupos) {
        $vals = @{}; $err = $null; $viejo = $false
        foreach ($k in $gr.Claves) {
            $l = Read-AndroidAjuste -Adb $Adb -Serie $Serie -Clave $k
            if ($l.Error) { $err = $l.Error; $viejo = $l.Viejo; break }
            $vals[$k] = $l.Valor
        }
        if ($err) { [PSCustomObject]@{ Nombre = $gr.Nombre; Valor = $null; Antes = $null; Error = $err; Viejo = $viejo }; continue }
        $antes = $null
        if (@($gr.Claves | Where-Object { $g.Contains($_) }).Count) {
            $previos = @{}
            foreach ($k in $gr.Claves) { $previos[$k] = $(if ($g.Contains($k)) { $g[$k] } else { $vals[$k] }) }
            $antes = Format-AndroidAjuste -Tipo $gr.Tipo -Valores $previos
        }
        [PSCustomObject]@{ Nombre = $gr.Nombre; Valor = (Format-AndroidAjuste -Tipo $gr.Tipo -Valores $vals); Antes = $antes; Error = $null; Viejo = $false }
    }
}

function ConvertFrom-AndroidAjustePedido {
    <#
        Lo que pide el usuario para UN ajuste (-Fila y -Texto: "oscuro", "1,3",
        "es_ES, en"...) como claves y valores de Android: Cambios y Error. Lo
        entiende segun la fila: sus Valores (palabra -> valor, a todas sus
        claves), su Escala (un numero dentro de ella; "normal" es PorDefecto), o
        el idioma (etiquetas, o "sistema"; necesita -Paquete).
    #>
    param([Parameter(Mandatory=$true)]$Fila, [Parameter(Mandatory=$true)][string]$Texto, [string]$Paquete)
    $c = [ordered]@{}
    $mal = "$($Fila.Nombre): $($Fila.Ayuda); no '$Texto'."
    if ($Fila.Clase -eq 'locale') {
        if (-not $Paquete) { return [PSCustomObject]@{ Cambios = $c; Error = "$($Fila.Nombre): no se sabe de que app (compilala primero con Start-AndroidApp, o di cual con -Paquete com.empresa.app)." } }
        $tags = @($Texto.Split(',') | ForEach-Object { $_.Trim() -replace '_', '-' } | Where-Object { $_ })
        $malas = @($tags | Where-Object { $_ -notmatch '^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*$' })
        if ($Texto.Trim() -eq 'sistema') { $valor = '' }
        elseif ($tags.Count -and -not $malas.Count) { $valor = $tags -join ',' }
        else { return [PSCustomObject]@{ Cambios = $c; Error = $mal } }
    }
    elseif ($Fila.Clase -eq 'bateria') {
        $t = $Texto.Trim().ToLowerInvariant().TrimEnd('%')
        if ($t -eq 'real') { $valor = 'real' }
        elseif ($t -match '^\d{1,3}$' -and [int]$t -le 100) { $valor = [string][int]$t }
        else { return [PSCustomObject]@{ Cambios = $c; Error = $mal } }
    }
    elseif ($Fila.Clase -eq 'ubicacion') {
        $u = ConvertTo-AndroidUbicacion $Texto
        if (-not $u) { return [PSCustomObject]@{ Cambios = $c; Error = $mal } }
        $valor = $u.Texto
    }
    elseif ($Fila.Escala) {
        $t = $Texto.Trim() -replace ',', '.'
        if ($t -eq 'normal') { $t = $Fila.PorDefecto }
        $n = 0.0
        if (-not ([double]::TryParse($t, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$n) -and $n -ge $Fila.Escala[0] -and $n -le $Fila.Escala[1])) {
            return [PSCustomObject]@{ Cambios = $c; Error = $mal }
        }
        $valor = $n.ToString('0.0##', [Globalization.CultureInfo]::InvariantCulture)
    }
    else {
        $palabra = $Texto.Trim().ToLowerInvariant()
        if (-not $Fila.Valores.Contains($palabra)) { return [PSCustomObject]@{ Cambios = $c; Error = $mal } }
        $valor = $Fila.Valores[$palabra]
    }
    foreach ($k in @(Get-AndroidAjusteClaves -Fila $Fila -Paquete $Paquete)) { $c[$k] = $valor }
    return [PSCustomObject]@{ Cambios = $c; Error = $null }
}

function Get-AndroidAjustesPedidos {
    <#
        Lo que pide el usuario (-Pedido: Param -> texto, como @{ Tema =
        'oscuro'; Letra = '1,3' }) como claves y valores de Android para
        Set-AndroidAjustesPrueba, ajuste a ajuste y en el orden de
        $AndroidAjustes. Devuelve Cambios (ordenado) y Errores: lo que no se
        entiende se dice ANTES de tocar el telefono. El idioma es el de una app:
        necesita -Paquete.
    #>
    param([hashtable]$Pedido = @{}, [string]$Paquete)
    $c = [ordered]@{}; $e = @()
    foreach ($f in $AndroidAjustes) {
        $texto = "$($Pedido[$f.Param])"
        if ([string]::IsNullOrWhiteSpace($texto)) { continue }
        $r = ConvertFrom-AndroidAjustePedido -Fila $f -Texto $texto -Paquete $Paquete
        if ($r.Error) { $e += $r.Error; continue }
        foreach ($k in $r.Cambios.Keys) { $c[$k] = $r.Cambios[$k] }
    }
    return [PSCustomObject]@{ Cambios = $c; Errores = $e }
}

function Get-AndroidAjustesMenuMapa {
    <# Lo que ofrece el menu (opcion 68), de los Menu de $AndroidAjustes: numero -> Param, Palabra y Texto. #>
    $m = [ordered]@{}
    # Una fila sin Menu (el idioma) no aporta nada: no tiene claves que recorrer.
    foreach ($f in $AndroidAjustes) {
        foreach ($n in $f.Menu.Keys) { $m[$n] = [PSCustomObject]@{ Param = $f.Param; Palabra = $f.Menu[$n][0]; Texto = $f.Menu[$n][1] } }
    }
    return $m
}

function Get-AndroidAjustesMenu {
    <#
        Las lineas que ensena el menu (opcion 68) antes de preguntar: los
        numeros de cada ajuste en su linea, la "i" del idioma, la "g" de la
        ubicacion y la "r" de dejarlo como estaba.
    #>
    $l = @()
    foreach ($f in $AndroidAjustes) {
        if (-not $f.Menu) { continue }
        $l += '     ' + ((@($f.Menu.Keys | ForEach-Object { & { $t = "{0} {1}" -f $_, $f.Menu[$_][1]; $t.PadRight([Math]::Max(19, $t.Length + 2)) } }) -join '').TrimEnd())
    }
    $l += '     i idioma de la app      g ubicacion GPS (emulador)'
    $l += '     r dejarlo todo como estaba      Intro: solo ver como esta'
    return $l
}

function ConvertFrom-AndroidAjustesEleccion {
    <#
        Lo que se elige en el menu (opcion 68: "1 6", "3,8", "r", "i", "g"...)
        como argumentos de Start-AndroidSettings. Los numeros salen de la tabla
        ($AndroidAjustes, su Menu). Devuelve Argumentos, PideIdioma y
        PideUbicacion (hay que preguntar cual) y Error (lo que no se entiende,
        o dos que se contradicen).
    #>
    param([AllowEmptyString()][string]$Texto)
    $mapa = Get-AndroidAjustesMenuMapa
    $ultimo = (@($mapa.Keys | ForEach-Object { [int]$_ }) | Measure-Object -Maximum).Maximum
    $toks = @("$Texto".ToLowerInvariant() -split '[\s,;]+' | Where-Object { $_ })
    $res = @(); $pide = $false; $pideUbicacion = $false; $de = @{}
    $mal = { param($Error_) [PSCustomObject]@{ Argumentos = @(); PideIdioma = $false; PideUbicacion = $false; Error = $Error_ } }
    foreach ($t in $toks) {
        if ($t -eq 'r') {
            if ($toks.Count -gt 1) { return (& $mal "La 'r' (dejarlo como estaba) va sola.") }
            $res = @('-Restaurar'); continue
        }
        if ($t -eq 'i') { $pide = $true; continue }
        if ($t -eq 'g') { $pideUbicacion = $true; continue }
        if (-not $mapa.Contains($t)) { return (& $mal "No hay opcion '$t': elige numeros del 1 al $ultimo, 'i', 'g' o 'r'.") }
        $o = $mapa[$t]
        if ($de.ContainsKey($o.Param)) {
            if ($mapa[$de[$o.Param]].Palabra -ne $o.Palabra) { return (& $mal "La $($de[$o.Param]) y la $t se contradicen: elige una.") }
            continue
        }
        $de[$o.Param] = $t
        $res += @("-$($o.Param)", $o.Palabra)
    }
    return [PSCustomObject]@{ Argumentos = $res; PideIdioma = $pide; PideUbicacion = $pideUbicacion; Error = $null }
}
