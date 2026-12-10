#Requires -Version 5.1
<#
    Android: el informe de la app para un ticket (opcion 64).

    Parte de lib\Android.ps1, que es quien la carga (ver alli el orden).
#>

# --------------------------------------------------------------------------
# Informe de la app para un ticket (opcion 64): el registro, el ultimo crash,
# los datos del telefono y de la app, y una foto de la pantalla, en un .zip
# --------------------------------------------------------------------------


function ConvertFrom-Getprop {
    <# La salida de "getprop" (una linea [clave]: [valor] por propiedad) como diccionario. #>
    param([AllowEmptyString()][string]$Texto)
    $d = @{}
    foreach ($m in [regex]::Matches("$Texto", '(?m)^\[([^\]]+)\]:\s*\[([^\r\n]*)\]\s*$')) { $d[$m.Groups[1].Value] = $m.Groups[2].Value }
    return $d
}

function ConvertFrom-DumpsysPackage {
    <#
        De "dumpsys package <paquete>": Version (versionName), Codigo
        (versionCode), MinSdk, TargetSdk, Instalada (firstInstallTime) y
        Actualizada (lastUpdateTime), del primer bloque "Package [<paquete>]".
        $null si no hay ese bloque: la app no esta instalada.
    #>
    param([AllowEmptyString()][string]$Texto, [Parameter(Mandatory=$true)][string]$Paquete)
    $t = "$Texto"
    $i = $t.IndexOf("Package [$Paquete]")
    if ($i -lt 0) { return $null }
    $b = $t.Substring($i)
    $sig = $b.IndexOf('Package [', 1)
    if ($sig -gt 0) { $b = $b.Substring(0, $sig) }
    $v = @{}
    foreach ($par in @(@('Version', 'versionName=(\S+)'), @('Codigo', 'versionCode=(\d+)'), @('MinSdk', 'minSdk=(\d+)'), @('TargetSdk', 'targetSdk=(\d+)'),
                       @('Instalada', 'firstInstallTime=([^\r\n]+)'), @('Actualizada', 'lastUpdateTime=([^\r\n]+)'))) {
        $m = [regex]::Match($b, $par[1])
        $v[$par[0]] = $(if ($m.Success) { $m.Groups[1].Value.Trim() } else { $null })
    }
    return [PSCustomObject]$v
}

function ConvertFrom-WmSalida {
    <#
        De "wm size" o "wm density": la de fabrica (Physical) y, si se cambio,
        la que se usa (Override), como un texto: "1080x2400", o "480 dpi (de
        fabrica 420 dpi)" con -Unidad ' dpi'. $null si no dice nada.
    #>
    param([AllowEmptyString()][string]$Texto, [string]$Unidad = '')
    $f = [regex]::Match("$Texto", 'Physical \w+:\s*(\S+)')
    $o = [regex]::Match("$Texto", 'Override \w+:\s*(\S+)')
    if (-not $f.Success) { return $null }
    if ($o.Success -and $o.Groups[1].Value -ne $f.Groups[1].Value) { return "$($o.Groups[1].Value)$Unidad (de fabrica $($f.Groups[1].Value)$Unidad)" }
    return "$($f.Groups[1].Value)$Unidad"
}

function Select-LogcatApp {
    <#
        Las lineas de un registro entero (logcat -v threadtime) que son de la
        app: las de sus procesos -los que estan en marcha (-Pids) y los que el
        propio registro dice que arrancaron o que se cayeron- y las del sistema
        que la nombran (cuando arranca, muere, no responde o abre una pantalla).

        Sin llamar a una funcion por linea: un registro trae decenas de miles,
        y asi tarda un segundo y no diez.
    #>
    param([AllowEmptyString()][string]$Texto, [Parameter(Mandatory=$true)][string]$Paquete, [int[]]$Pids = @())
    $re = [regex]'^\d\d-\d\d\s+\S+\s+(\d+)\s+\d+\s+[VDIWEFA]\s+.*?: (.*)$'
    $crash = [regex]("^Process: " + [regex]::Escape($Paquete) + "(?::[\w.]+)?, PID: (\d+)")
    # El nombre entero: com.empresa.app no es com.empresa.app2.
    $nombra = [regex]('(?<![\w.])' + [regex]::Escape($Paquete) + '(?!\w)')
    $lineas = "$Texto" -split "`r?`n"
    $suyos = @{}
    foreach ($p in $Pids) { $suyos[$p] = $true }
    # Primera pasada: que procesos fueron de la app.
    foreach ($l in $lineas) {
        if (-not $l.Contains($Paquete)) { continue }
        $m = $re.Match($l)
        if (-not $m.Success) { continue }
        $ev = Get-LogcatAppProcess -Mensaje $m.Groups[2].Value -Paquete $Paquete
        if ($ev) { $suyos[$ev.Pid] = $true; continue }
        $c = $crash.Match($m.Groups[2].Value)
        if ($c.Success) { $suyos[[int]$c.Groups[1].Value] = $true }
    }
    # Segunda: lo suyo y lo que la nombra.
    $res = New-Object System.Collections.Generic.List[string]
    foreach ($l in $lineas) {
        $m = $re.Match($l)
        if (-not $m.Success) { continue }
        if ($suyos.ContainsKey([int]$m.Groups[1].Value) -or ($m.Groups[2].Value.Contains($Paquete) -and $nombra.IsMatch($m.Groups[2].Value))) { $res.Add($l) }
    }
    return $res.ToArray()
}

function Protect-AndroidInformeTexto {
    <#
        Lo que se enmascara al meter el registro en un informe que va a leer
        otra gente: la clave de una URL con usuario (http://u:clave@...) y el
        valor de las cabeceras Authorization, Cookie y Set-Cookie (las escribe
        tal cual el registro de OkHttp, el cliente HTTP de casi todas las apps).
        Lo demas que escriba la app va como esta: se avisa al usuario.
    #>
    param([AllowEmptyString()][string]$Texto)
    $t = Protect-ProxySecrets -Text $Texto
    $t = [regex]::Replace("$t", '(?i)(Authorization:\s*(?:Bearer|Basic|Token)\s+)[^\s"]+', '${1}***')
    return [regex]::Replace($t, '(?i)(\b(?:Set-)?Cookie:\s*)[^\r\n]+', '${1}***')
}

function Get-AndroidInformeFile {
    <#
        Donde dejar el .zip del informe. -Salida vacio: en -BaseDir (junto a los
        informes del Doctor), con un nombre por la app y la fecha. Una carpeta:
        ahi, con ese nombre. Un archivo (con extension): ese.
    #>
    param(
        [AllowEmptyString()][string]$Salida,
        [string]$Paquete,
        [string]$BaseDir = $KitInformesDir,
        [datetime]$Ahora = (Get-Date)
    )
    $nombre = 'android-' + $(if ($Paquete) { "$Paquete-" }) + $Ahora.ToString('yyyyMMdd-HHmmss') + '.zip'
    if ([string]::IsNullOrWhiteSpace($Salida)) { return ([IO.Path]::Combine($BaseDir, $nombre)) }
    $s = $Salida.Trim().Trim('"')
    if ([IO.Path]::GetExtension($s)) { return $s }
    return ([IO.Path]::Combine($s, $nombre))
}

function Remove-AndroidInformesViejos {
    <#
        Deja en -Dir (la de los informes) los $KitInformesGuardar informes de
        Android mas recientes, de cualquier app, y borra los demas. Solo los que
        se llaman como los nombra Get-AndroidInformeFile. Devuelve cuantos borro.
    #>
    param([string]$Dir = $KitInformesDir)
    return (Remove-KitArchivosViejos -Carpeta $Dir -Patron '^android-(.+-)?\d{8}-\d{6}\.zip$' -Dejar $KitInformesGuardar)
}

function Get-AndroidInformeDatos {
    <#
        Lo que va en el resumen del informe, preguntado al telefono: Modelo,
        Emulador, Android, Api, Abi, Build, Idioma y Pantalla; y con -Paquete,
        App (lo de ConvertFrom-DumpsysPackage, o $null si no esta instalada),
        DumpsysApp (la salida entera, para el informe) y Pids (sus procesos en
        marcha). Ni el numero de serie ni nada que identifique a la persona.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Adb,
        [Parameter(Mandatory=$true)][string]$Serie,
        [string]$Paquete
    )
    $p = ConvertFrom-Getprop -Texto (Invoke-AndroidShell -Adb $Adb -Serie $Serie -Argumentos @('getprop'))
    $prop = { param($k) if ($p.ContainsKey($k) -and $p[$k]) { $p[$k] } else { $null } }
    $tam = ConvertFrom-WmSalida -Texto (Invoke-AndroidShell -Adb $Adb -Serie $Serie -Argumentos @('wm', 'size'))
    $dpi = ConvertFrom-WmSalida -Texto (Invoke-AndroidShell -Adb $Adb -Serie $Serie -Argumentos @('wm', 'density')) -Unidad ' dpi'
    $idioma = & $prop 'persist.sys.locale'
    if (-not $idioma) { $idioma = & $prop 'ro.product.locale' }

    $app = $null; $dumpsys = $null; $pids = @()
    if ($Paquete) {
        $dumpsys = Invoke-AndroidShell -Adb $Adb -Serie $Serie -Argumentos @('dumpsys', 'package', (ConvertTo-AdbShellArg $Paquete))
        $app = ConvertFrom-DumpsysPackage -Texto $dumpsys -Paquete $Paquete
        $pids = @([regex]::Matches((Invoke-AndroidShell -Adb $Adb -Serie $Serie -Argumentos @('pidof', (ConvertTo-AdbShellArg $Paquete))), '\d+') | ForEach-Object { [int]$_.Value })
    }
    return [PSCustomObject]@{
        Modelo     = (@((& $prop 'ro.product.manufacturer'), (& $prop 'ro.product.model')) | Where-Object { $_ }) -join ' '
        Emulador   = ($Serie -match '^emulator-\d+$' -or (& $prop 'ro.kernel.qemu') -eq '1' -or (& $prop 'ro.boot.qemu') -eq '1')
        Android    = & $prop 'ro.build.version.release'
        Api        = & $prop 'ro.build.version.sdk'
        Abi        = & $prop 'ro.product.cpu.abi'
        Build      = & $prop 'ro.build.fingerprint'
        Idioma     = $idioma
        Pantalla   = (@($tam, $dpi) | Where-Object { $_ }) -join ', '
        App        = $app
        DumpsysApp = $dumpsys
        Pids       = $pids
    }
}

function Format-AndroidInformeResumen {
    <#
        El RESUMEN.txt del informe: lo primero que lee quien abre el ticket. El
        telefono, la app, los ajustes de prueba (por si el fallo solo sale en
        tema oscuro o sin red), el principio del ultimo crash y que es cada
        archivo.
    #>
    param(
        [Parameter(Mandatory=$true)]$Datos,
        [string]$Paquete,
        [AllowEmptyString()][string]$Crash,
        [object[]]$Ajustes = @(),
        [System.Collections.IDictionary]$Archivos = @{},
        [switch]$SoloApp,
        [datetime]$Ahora = (Get-Date),
        [string]$Version = $KitVersion
    )
    $l = New-Object System.Collections.Generic.List[string]
    $l.Add('INFORME DE LA APP PARA UN TICKET'); $l.Add('================================')
    $l.Add("Generado    $($Ahora.ToString('yyyy-MM-dd HH:mm:ss'))  (CriisDevKit $Version)"); $l.Add('')
    $l.Add('EL TELEFONO')
    $l.Add("  Modelo     $($Datos.Modelo)$(if ($Datos.Emulador) { ' (emulador)' } else { ' (de verdad, por USB)' })")
    $l.Add("  Android    $($Datos.Android) (API $($Datos.Api))$(if ($Datos.Abi) { ", $($Datos.Abi)" })")
    if ($Datos.Build) { $l.Add("  Build      $($Datos.Build)") }
    if ($Datos.Idioma) { $l.Add("  Idioma     $($Datos.Idioma)") }
    if ($Datos.Pantalla) { $l.Add("  Pantalla   $($Datos.Pantalla)") }
    $l.Add('')
    $l.Add('LA APP')
    if (-not $Paquete) { $l.Add('  No se sabe cual: el informe va sin su parte (con -Paquete com.empresa.app, si).') }
    elseif (-not $Datos.App) { $l.Add("  $Paquete no esta instalada en este telefono.") }
    else {
        $a = $Datos.App
        $l.Add("  Paquete    $Paquete")
        $l.Add("  Version    $($a.Version) (codigo $($a.Codigo))$(if ($a.MinSdk) { ", minSdk $($a.MinSdk)" })$(if ($a.TargetSdk) { ", targetSdk $($a.TargetSdk)" })")
        if ($a.Instalada) { $l.Add("  Instalada  $($a.Instalada)$(if ($a.Actualizada -and $a.Actualizada -ne $a.Instalada) { "  (actualizada $($a.Actualizada))" })") }
        $l.Add("  Abierta    $(if (@($Datos.Pids).Count) { "si (proceso $(@($Datos.Pids) -join ', '))" } else { 'no' })")
    }
    if (@($Ajustes).Count) {
        $l.Add(''); $l.Add('AJUSTES DE PRUEBA')
        foreach ($f in $Ajustes) {
            if ($f.Error) { $l.Add(("  {0,-18} {1}" -f $f.Nombre, "(no se pudo leer: $($f.Error))")) }
            elseif ($f.Antes) { $l.Add(("  {0,-18} {1}   (lo cambio el kit; antes: {2})" -f $f.Nombre, $f.Valor, $f.Antes)) }
            else { $l.Add(("  {0,-18} {1}" -f $f.Nombre, $f.Valor)) }
        }
    }
    $l.Add('')
    $l.Add($(if ($Paquete) { 'ULTIMO CRASH DE LA APP' } else { 'ULTIMO CRASH' }))
    if ($Crash) {
        $c = @("$Crash" -split "`r?`n")
        foreach ($x in @($c | Select-Object -First 12)) { $l.Add("  $x") }
        if ($c.Count -gt 12) { $l.Add("  ... ($($c.Count - 12) lineas mas: entero en crash.txt)") }
    }
    else { $l.Add('  Ninguno en el registro del telefono.') }
    $l.Add(''); $l.Add('ARCHIVOS')
    foreach ($k in $Archivos.Keys) { $l.Add(("  {0,-18} {1}" -f $k, $Archivos[$k])) }
    if ($SoloApp) { $l.Add('  (El registro entero no va: es un movil de verdad y lleva lo de todas sus apps.)') }
    $l.Add('')
    $l.Add('En el registro van enmascaradas las claves de las URL y las cabeceras Authorization')
    $l.Add('y Cookie. Lo demas que escriba la app en su registro va tal cual.')
    return ($l -join "`r`n") + "`r`n"
}

function Save-AndroidBugreport {
    <#
        "adb bugreport <archivo.zip>": el informe completo de Android (Android 7
        o mas nuevo), que tarda de uno a tres minutos y ensena su avance. $true
        si quedo el .zip.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Adb,
        [Parameter(Mandatory=$true)][string]$Serie,
        [Parameter(Mandatory=$true)][string]$Destino
    )
    [void](Invoke-NativeCommand -FilePath $Adb -Arguments @('-s', $Serie, 'bugreport', $Destino))
    return ((Test-Path -LiteralPath $Destino) -and (Get-Item -LiteralPath $Destino).Length -gt 0)
}

function New-AndroidInforme {
    <#
        Junta en un .zip lo que pide un ticket de la app: RESUMEN.txt, el
        registro (enmascarado: Protect-AndroidInformeTexto), solo lo de la app,
        el ultimo crash, lo que Android sabe de la app, una foto de la pantalla
        y, con -Completo, el bugreport de Android.

        El registro ENTERO va con un emulador; con un movil de verdad lleva lo
        de todas sus apps (las personales tambien), asi que solo va lo de la
        app, salvo -TodoElRegistro.

        Devuelve Archivo (el .zip), Pasos (Que, Ok, Detalle: para ensenarlos) y
        Crash (el texto del ultimo, o $null).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Adb,
        [Parameter(Mandatory=$true)][string]$Serie,
        [string]$Paquete,
        [Parameter(Mandatory=$true)][string]$Destino,
        [switch]$TodoElRegistro,
        [switch]$Completo,
        [switch]$SinPantalla,
        [datetime]$Ahora = (Get-Date)
    )
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('criisdevkit-informe-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    $pasos = New-Object System.Collections.Generic.List[object]
    $archivos = [ordered]@{}
    $crash = $null
    try {
        $datos = Get-AndroidInformeDatos -Adb $Adb -Serie $Serie -Paquete $Paquete
        $todo = $TodoElRegistro -or $datos.Emulador
        $pasos.Add([PSCustomObject]@{ Que = 'Telefono'; Ok = $true; Detalle = "$($datos.Modelo), Android $($datos.Android) (API $($datos.Api))" })
        if ($Paquete) {
            $pasos.Add([PSCustomObject]@{ Que = 'App'; Ok = [bool]$datos.App; Detalle = $(if ($datos.App) { "$Paquete $($datos.App.Version)$(if (@($datos.Pids).Count) { ', abierta' } else { ', cerrada' })" } else { "$Paquete no esta instalada en este telefono" }) })
        }

        # El registro: todo lo que guarda el telefono (main, system y crash).
        $crudo = Join-Path $tmp 'logcat.crudo'
        $r = Save-AdbSalida -Adb $Adb -Argumentos @('-s', $Serie, 'logcat', '-d', '-v', 'threadtime', '-b', 'main,system,crash') -Destino $crudo
        if ($r.Ok) {
            $texto = Protect-AndroidInformeTexto -Texto ([IO.File]::ReadAllText($crudo, $utf8))
            Remove-Item -LiteralPath $crudo -Force
            $n = @($texto -split "`r?`n" | Where-Object { $_ }).Count
            if ($todo) {
                [IO.File]::WriteAllText((Join-Path $tmp 'registro.txt'), $texto, $utf8)
                $archivos['registro.txt'] = 'todo el registro del telefono (logcat), lo ultimo que guarda'
            }
            $detalle = "$n lineas"
            if ($Paquete) {
                $deLaApp = @(Select-LogcatApp -Texto $texto -Paquete $Paquete -Pids @($datos.Pids))
                [IO.File]::WriteAllText((Join-Path $tmp 'registro-app.txt'), (($deLaApp -join "`r`n") + "`r`n"), $utf8)
                $archivos['registro-app.txt'] = 'solo lo de la app: sus procesos, y lo que dice de ella el sistema'
                $detalle += ", $($deLaApp.Count) de la app$(if (-not $todo) { ' (solo esas: es un movil de verdad)' })"
            }
            $pasos.Add([PSCustomObject]@{ Que = 'Registro'; Ok = $true; Detalle = $detalle })
        }
        else { $pasos.Add([PSCustomObject]@{ Que = 'Registro'; Ok = $false; Detalle = "no se pudo leer$(if ($r.Error) { ": $($r.Error)" })" }) }

        # El ultimo crash, de su propio buffer: mezclado con los demas, otras
        # lineas se cuelan en medio de la traza y la cortan.
        $cr = Join-Path $tmp 'crash.crudo'
        if ((Save-AdbSalida -Adb $Adb -Argumentos @('-s', $Serie, 'logcat', '-d', '-v', 'threadtime', '-b', 'crash') -Destino $cr).Ok) {
            $crash = Get-LogcatLastCrash -Texto (Protect-AndroidInformeTexto -Texto ([IO.File]::ReadAllText($cr, $utf8))) -Paquete $Paquete
        }
        Remove-Item -LiteralPath $cr -Force -ErrorAction SilentlyContinue
        if ($crash) {
            [IO.File]::WriteAllText((Join-Path $tmp 'crash.txt'), ($crash -replace "`r?`n", "`r`n") + "`r`n", $utf8)
            $archivos['crash.txt'] = 'el ultimo crash, con toda su traza'
        }

        if ($Paquete -and $datos.App) {
            [IO.File]::WriteAllText((Join-Path $tmp 'app.txt'), $datos.DumpsysApp, $utf8)
            $archivos['app.txt'] = 'lo que Android sabe de la app (dumpsys package): version, permisos...'
        }

        if (-not $SinPantalla) {
            $f = Save-AdbSalida -Adb $Adb -Argumentos @('-s', $Serie, 'exec-out', 'screencap', '-p') -Destino (Join-Path $tmp 'pantalla.png')
            if ($f.Ok) { $archivos['pantalla.png'] = 'lo que se veia en el telefono al hacer el informe' }
            $pasos.Add([PSCustomObject]@{ Que = 'Pantalla'; Ok = $f.Ok; Detalle = $(if ($f.Ok) { 'foto hecha' } else { "no se pudo hacer la foto$(if ($f.Error) { ": $($f.Error)" })" }) })
        }

        $ajustes = @(Get-AndroidAjustesEstado -Adb $Adb -Serie $Serie -Paquete $Paquete)

        if ($Completo) {
            $b = Save-AndroidBugreport -Adb $Adb -Serie $Serie -Destino (Join-Path $tmp 'bugreport.zip')
            if ($b) { $archivos['bugreport.zip'] = 'el informe completo de Android (adb bugreport)' }
            $pasos.Add([PSCustomObject]@{ Que = 'Bugreport'; Ok = $b; Detalle = $(if ($b) { 'hecho' } else { 'no salio (hace falta Android 7 o mas nuevo)' }) })
        }

        $todos = [ordered]@{ 'RESUMEN.txt' = 'esto' }
        foreach ($k in $archivos.Keys) { $todos[$k] = $archivos[$k] }
        $resumen = Format-AndroidInformeResumen -Datos $datos -Paquete $Paquete -Crash $crash -Ajustes $ajustes -Archivos $todos -SoloApp:(-not $todo) -Ahora $Ahora
        [IO.File]::WriteAllText((Join-Path $tmp 'RESUMEN.txt'), $resumen, $utf8)

        $dir = Split-Path -Parent $Destino
        if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        if (Test-Path -LiteralPath $Destino) { Remove-Item -LiteralPath $Destino -Force }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [System.IO.Compression.ZipFile]::CreateFromDirectory($tmp, $Destino)
    }
    finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    return [PSCustomObject]@{ Archivo = $Destino; Pasos = $pasos.ToArray(); Crash = $crash }
}
