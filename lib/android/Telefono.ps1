#Requires -Version 5.1
<#
    Android: elegir el telefono (emulador o movil por USB) y hablar con el por
    adb: comandos, enlaces, capturas.

    Parte de lib\Android.ps1, que es quien la carga (ver alli el orden).
#>

function Get-AndroidAppsDelUsuario {
    <#
        Las apps instaladas en el telefono que no son del sistema (pm list
        packages -3), por orden: para elegir una de una lista sin escribir su
        paquete (menu, 69, 76 y 77). -Salida, la de pm, para las pruebas.
    #>
    param([string]$Adb, [string]$Serie, [AllowEmptyString()][string]$Salida)
    if (-not $PSBoundParameters.ContainsKey('Salida')) {
        $Salida = [string](Invoke-NativeCommand -FilePath $Adb -Arguments @('-s', $Serie, 'shell', 'pm', 'list', 'packages', '-3') -Quiet).Output
    }
    return @("$Salida" -split "`r?`n" | ForEach-Object { if ($_.Trim() -match '^package:(\S+)$') { $Matches[1] } } | Sort-Object -Unique)
}

function Get-AndroidCarpetaTraidos {
    <#
        Donde deja lo que trae del telefono (Start-AndroidPull, 70) si no se le
        dice: Descargas\CriisDevKit-Android, en la carpeta Descargas de verdad
        (aunque se haya movido a otro disco). Como las capturas (66), que van a
        Imagenes\CriisDevKit-Android. Antes era la carpeta actual, y desde el
        menu esa es la del kit.
    #>
    $d = $null
    try {
        $d = (Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -Name '{374DE290-123F-4565-9164-39C4925E467B}' -ErrorAction Stop).'{374DE290-123F-4565-9164-39C4925E467B}'
    }
    catch { }
    $d = if ($d) { [Environment]::ExpandEnvironmentVariables($d) } else { Join-Path $env:USERPROFILE 'Downloads' }
    # [IO.Path]::Combine y no Join-Path: Join-Path falla si la unidad (D:) no
    # esta, y esto solo arma la ruta (la carpeta se crea al traer).
    return ([IO.Path]::Combine($d, 'CriisDevKit-Android'))
}

function Get-AndroidCaptureFile {
    <#
        La ruta donde guardar una captura del telefono. -Salida puede ser:
          - vacio: se usa -BaseDir y un nombre con la fecha (android-AAAAMMDD-HHMMSS).
          - una carpeta (sin extension): ahi dentro, con ese mismo nombre por fecha.
          - un archivo (con extension): se usa tal cual.
        La extension es .mp4 con -Video (grabacion) y .png para una foto. -Ahora
        se pasa aparte para poder probarlo.
    #>
    param(
        [AllowEmptyString()][string]$Salida,
        [switch]$Video,
        [string]$BaseDir = (Join-Path ([Environment]::GetFolderPath('MyPictures')) 'CriisDevKit-Android'),
        [datetime]$Ahora = (Get-Date)
    )
    $ext = if ($Video) { '.mp4' } else { '.png' }
    $nombre = 'android-' + $Ahora.ToString('yyyyMMdd-HHmmss') + $ext
    # [IO.Path]::Combine y no Join-Path: Join-Path falla si la unidad (D:) no
    # existe al momento, y esto solo arma la ruta (la carpeta se crea despues).
    if ([string]::IsNullOrWhiteSpace($Salida)) { return ([IO.Path]::Combine($BaseDir, $nombre)) }
    $s = $Salida.Trim().Trim('"')
    if ([IO.Path]::GetExtension($s)) { return $s }
    return ([IO.Path]::Combine($s, $nombre))
}

function Get-AndroidScreenrecordArgs {
    <#
        Los argumentos de "adb shell screenrecord" para grabar la pantalla a
        -DevicePath (un .mp4 dentro del telefono). -Segundos es el tope:
        screenrecord no graba mas de 180 s de una vez, asi que se recorta ahi (y
        minimo 1). -BitRate en bits por segundo.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$DevicePath,
        [int]$Segundos = 30,
        [int]$BitRate = 4000000
    )
    $tope = [Math]::Max(1, [Math]::Min(180, $Segundos))
    return @('shell', 'screenrecord', '--time-limit', "$tope", '--bit-rate', "$BitRate", $DevicePath)
}


function Get-ProcessUnder {
    <#
        Los procesos que se ejecutan desde dentro de alguna de -Carpetas: Id,
        Nombre y Ruta. Por la ruta y no por el nombre: un adb.exe de Android
        Studio no es asunto del kit. Solo se ven los del usuario; los de otros
        no dicen su ruta sin admin.
    #>
    param([Parameter(Mandatory=$true)][string[]]$Carpetas)
    $bases = @($Carpetas | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') + '\' })
    return @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
        $ruta = $_.ExecutablePath
        $ruta -and @($bases | Where-Object { $ruta.StartsWith($_, [StringComparison]::OrdinalIgnoreCase) }).Count -gt 0
    } | ForEach-Object { [PSCustomObject]@{ Id = [int]$_.ProcessId; Nombre = $_.Name; Ruta = $_.ExecutablePath } })
}

function Stop-ProcessUnder {
    <#
        Cierra lo que se ejecuta desde -Carpetas, para poder borrarlas: Windows
        no deja borrar un .exe en marcha. Paso en el equipo del trabajo al
        quitar Android: el telefono estaba cerrado, pero adb se queda de
        servidor en segundo plano, y el borrado se paro en adb.exe a medias.

        A la fuerza y sin preguntar: quien llama ya confirmo que se borra todo
        eso. Devuelve los nombres de lo que se cerro.
    #>
    param([Parameter(Mandatory=$true)][string[]]$Carpetas)
    $procesos = @(Get-ProcessUnder -Carpetas $Carpetas)
    foreach ($p in $procesos) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
    # Stop-Process vuelve antes de que el proceso suelte sus archivos.
    if ($procesos.Count) { Wait-Process -Id @($procesos | ForEach-Object { $_.Id }) -Timeout 10 -ErrorAction SilentlyContinue }
    return @($procesos | ForEach-Object { $_.Nombre } | Sort-Object -Unique)
}

function Get-AndroidEmulators {
    <#
        Los emuladores abiertos: Serie (emulator-5554) y Avd, la carpeta del
        telefono que usa cada uno (emu avd path), o $null si no lo dice. Con
        varios abiertos, es lo que distingue cual es cual: el primero de la
        lista no tiene por que ser el que se busca.
    #>
    param([Parameter(Mandatory=$true)][string]$Adb)
    $l = (Invoke-NativeCommand -FilePath $Adb -Arguments @('devices') -Quiet).Output
    foreach ($s in @([regex]::Matches([string]$l, '(?m)^(emulator-\d+)\s+device') | ForEach-Object { $_.Groups[1].Value })) {
        $r = Invoke-NativeCommand -FilePath $Adb -Arguments @('-s', $s, 'emu', 'avd', 'path') -Quiet
        $ruta = @(($r.Output -split "`r?`n") | Where-Object { $_.Trim() -and $_.Trim() -ne 'OK' })[0]
        [PSCustomObject]@{ Serie = $s; Avd = $(if ($ruta) { $ruta.Trim().TrimEnd('\') } else { $null }) }
    }
}

function Get-AndroidUsbDevices {
    <#
        Los telefonos de verdad conectados por USB -no los emuladores-, de
        "adb devices -l" (tambien los conectados por Wi-Fi con la 75, que salen
        igual, con IP:puerto de serie): Serie, Estado (device = listo; unauthorized = falta
        aceptar el aviso en el telefono; offline = conectado pero sin responder)
        y Modelo. Un emulador se reconoce por su serie "emulator-NNNN" y aqui no
        cuenta.
    #>
    param([Parameter(Mandatory=$true)][string]$Adb)
    $o = (Invoke-NativeCommand -FilePath $Adb -Arguments @('devices', '-l') -Quiet).Output
    $res = @()
    foreach ($linea in @([string]$o -split "`r?`n")) {
        $m = [regex]::Match($linea, '^(\S+)\s+(device|unauthorized|offline)\b(.*)$')
        if (-not $m.Success) { continue }
        $serie = $m.Groups[1].Value
        if ($serie -match '^emulator-\d+$') { continue }
        $modelo = if ($m.Groups[3].Value -match 'model:(\S+)') { $Matches[1] -replace '_', ' ' } else { $null }
        $res += [PSCustomObject]@{ Serie = $serie; Estado = $m.Groups[2].Value; Modelo = $modelo }
    }
    return $res
}

function Select-AndroidUsbDevice {
    <#
        Elige el telefono USB con el que trabajar, o explica por que no se puede.
        Con -Serie, ese (tiene que estar listo). Si no, el unico que haya listo;
        con varios, pide que se diga cual. Si no hay ninguno listo, distingue
        "conectado pero sin autorizar" de "no hay telefono".

        Devuelve Serie (la elegida, o $null) y Motivo (el mensaje para el usuario
        cuando Serie es $null).
    #>
    param([object[]]$Dispositivos = @(), [string]$Serie)

    $listos = @($Dispositivos | Where-Object { $_.Estado -eq 'device' })
    $sinAutorizar = @($Dispositivos | Where-Object { $_.Estado -eq 'unauthorized' })

    if ($Serie) {
        $d = @($listos | Where-Object { $_.Serie -eq $Serie })[0]
        if ($d) { return [PSCustomObject]@{ Serie = $d.Serie; Motivo = $null } }
        $hay = if ($listos.Count) { ($listos | ForEach-Object { $_.Serie }) -join ', ' } else { 'ninguno' }
        return [PSCustomObject]@{ Serie = $null; Motivo = "No hay un telefono USB listo con la serie '$Serie'. Conectados y listos: $hay." }
    }
    if ($listos.Count -eq 1) { return [PSCustomObject]@{ Serie = $listos[0].Serie; Motivo = $null } }
    if ($listos.Count -gt 1) {
        $lista = ($listos | ForEach-Object { "$($_.Serie)$(if ($_.Modelo) { " ($($_.Modelo))" })" }) -join ', '
        return [PSCustomObject]@{ Serie = $null; Motivo = "Hay varios telefonos USB listos ($lista). Di cual con -Serie." }
    }
    if ($sinAutorizar.Count) {
        return [PSCustomObject]@{ Serie = $null; Motivo = "El telefono esta conectado pero sin autorizar: en su pantalla, acepta 'Permitir depuracion por USB' (marca la casilla de siempre si quieres) y reintenta." }
    }
    return [PSCustomObject]@{ Serie = $null; Motivo = "No hay ningun telefono por USB. Conectalo con el cable, activa 'Depuracion por USB' en las Opciones de desarrollador, y acepta el aviso que sale en la pantalla." }
}

function Resolve-AndroidDeviceSerie {
    <#
        Elige el telefono sobre el que actuar SIN arrancar ni instalar nada:

          - con -Usb, el movil conectado por cable (o -Serie si hay varios);
          - sin -Usb, el emulador del kit que ya este abierto -el que vive en
            ANDROID_AVD_HOME-, o el primero que haya si ninguno es del kit. Con
            -Paquete y varios donde elegir, el que tenga esa app en marcha;
          - sin -Usb y sin ningun emulador abierto, el movil que haya por cable,
            igual que con -Usb. Lo dice en una linea: ese telefono es de verdad.

        Devuelve Serie (la elegida, o $null), Motivo (el mensaje para el usuario
        cuando Serie es $null), Usb ($true si es un movil por cable) y Ninguno
        ($true si no hay ningun telefono, ni emulador ni movil: entonces el menu
        ofrece abrir el emulador; un movil sin autorizar no es ninguno). Lo comparten
        los comandos que actuan sobre un telefono ya abierto: el registro (63),
        quitar/limpiar la app (69), la captura (66), traer archivos / shell (70),
        abrir un enlace (67), los ajustes (68), el informe (64), los permisos (76) y medir la app (77).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Adb,
        [switch]$Usb,
        [string]$Serie,
        [string]$Paquete,
        [string]$AvdHome = $AndroidAvdHome,
        # Sin anunciar el movil por USB que se elige: para mirar si hay telefono
        # antes de un comando (el menu), que ya lo anunciara el.
        [switch]$Callado
    )
    if (-not $Usb) {
        $emus = @(Get-AndroidEmulators -Adb $Adb)
        if ($emus.Count) {
            $casa = $AvdHome.TrimEnd('\') + '\'
            $nuestros = @($emus | Where-Object { $_.Avd -and $_.Avd.StartsWith($casa, [StringComparison]::OrdinalIgnoreCase) })
            $pick = $emus
            if ($nuestros.Count) { $pick = $nuestros }
            $elegida = $pick[0].Serie
            if ($Paquete -and $pick.Count -gt 1) {
                foreach ($c in $pick) {
                    if (Test-AndroidPidVivo -Salida ([string](Invoke-NativeCommand -FilePath $Adb -Arguments @('-s', $c.Serie, 'shell', 'pidof', $Paquete) -Quiet).Output)) { $elegida = $c.Serie; break }
                }
            }
            return [PSCustomObject]@{ Serie = $elegida; Motivo = $null; Usb = $false }
        }
    }

    # Con -Usb, o sin ningun emulador abierto: el movil por cable.
    $disp = @(Get-AndroidUsbDevices -Adb $Adb)
    if (-not $Usb -and -not $disp.Count) {
        return [PSCustomObject]@{ Serie = $null; Motivo = "No hay ningun telefono: abre el emulador (opcion 65), o conecta un movil por USB con la 'Depuracion por USB' activada (o por Wi-Fi: opcion 75)."; Usb = $false; Ninguno = $true }
    }
    $sel = Select-AndroidUsbDevice -Dispositivos $disp -Serie $Serie
    if ($sel.Serie -and -not $Usb) {
        $modelo = @($disp | Where-Object { $_.Serie -eq $sel.Serie })[0].Modelo
        # Uno por Wi-Fi (75) sale en la misma lista que los de cable.
        $via = if (Test-AndroidSerieWifi -Serie $sel.Serie) { 'Wi-Fi' } else { 'USB' }
        if (-not $Callado) { Write-Log "No hay ningun emulador abierto: uso el movil por $via $($sel.Serie)$(if ($modelo) { " ($modelo)" })." "INFO" }
    }
    return [PSCustomObject]@{ Serie = $sel.Serie; Motivo = $sel.Motivo; Usb = [bool]$sel.Serie }
}


function ConvertTo-AdbShellArg {
    <#
        Un argumento para "adb shell", a prueba de las DOS capas que lo leen:

        1. adb junta los argumentos con espacios y se los da al shell (sh) del
           TELEFONO, que los vuelve a partir: un enlace como miapp://x?a=1&b=2 se
           cortaba en el '&' (lo tomaba por "en segundo plano"). Por eso va entre
           comillas simples de sh, y una ' de dentro como '\''.
        2. PowerShell 5.1 no escapa las comillas dobles al pasar un argumento a un
           .exe, y adb (como todo programa de Windows) las quitaria: se le pasan
           como \".

        Con -SoloSh, solo la capa 1: para Save-AdbSalida, que arranca adb con
        Join-ArgumentosWindows y esa ya escapa las comillas dobles.
    #>
    param([AllowEmptyString()][string]$Texto, [switch]$SoloSh)
    $sh = "'" + ("$Texto" -replace "'", "'\''") + "'"
    if ($SoloSh) { return $sh }
    return ($sh -replace '"', '\"')
}

function Get-AndroidRutaPrivada {
    <#
        Si una ruta del telefono es de la carpeta privada de una app
        (/data/data/<paquete>/... o, con varios usuarios, /data/user/N/<paquete>/...):
        devuelve Paquete y Ruta; si no, $null. adb no entra ahi sin root, pero
        "run-as <paquete>" si, en una app de depuracion: asi trae la 70 la base
        de datos o las preferencias de la app.
    #>
    param([AllowEmptyString()][string]$Remoto)
    $m = [regex]::Match("$Remoto".Trim(), '^/data/(?:data|user/\d+)/([A-Za-z][A-Za-z0-9_]*(?:\.[A-Za-z0-9_]+)+)(?:/.*)?$')
    if (-not $m.Success) { return $null }
    return [PSCustomObject]@{ Paquete = $m.Groups[1].Value; Ruta = "$Remoto".Trim() }
}

function Get-AndroidRunAsEstado {
    <#
        Que dice "run-as <paquete> ls -ld <ruta>" de la ruta: archivo, carpeta,
        no-existe, no-depurable (run-as solo entra en las apps de depuracion; las
        que compila el kit con la 60 lo son, una release no), no-instalada, o
        error. Los mensajes de run-as cambian con la version de Android: se
        reconocen los dos.
    #>
    param([AllowEmptyString()][string]$Salida)
    $s = "$Salida"
    if ($s -match '(?i)not debuggable') { return 'no-depurable' }
    if ($s -match "(?i)unknown package|package '[^']*' is unknown") { return 'no-instalada' }
    if ($s -match '(?i)No such file or directory') { return 'no-existe' }
    if ($s -match '(?m)^d[rwxsStT-]{9}') { return 'carpeta' }
    if ($s -match '(?m)^[-l][rwxsStT-]{9}') { return 'archivo' }
    return 'error'
}

function Get-AndroidIntentArgs {
    <#
        Lo que va detras de "adb -s <serie> shell" para abrir un enlace o lanzar un
        intent: am start -W (espera a que abra y dice cuanto tardo y que pantalla
        lo abrio), la accion, el enlace (-d), los extras de texto (--es clave
        valor) y, si se da, el paquete (asi lo abre ESA app y no el navegador).
        Cada trozo pasa por ConvertTo-AdbShellArg.
    #>
    param(
        [string]$Url,
        [string]$Accion = 'android.intent.action.VIEW',
        [string]$Paquete,
        [AllowEmptyCollection()][string[]]$Extras = @()
    )
    $a = @('am', 'start', '-W', '-a', (ConvertTo-AdbShellArg $Accion))
    if (-not [string]::IsNullOrWhiteSpace($Url)) { $a += @('-d', (ConvertTo-AdbShellArg $Url.Trim())) }
    foreach ($e in @($Extras | Where-Object { $_ })) {
        $i = $e.IndexOf('=')
        if ($i -lt 1) { throw "Extra sin forma clave=valor: '$e'" }
        $a += @('--es', (ConvertTo-AdbShellArg $e.Substring(0, $i).Trim()), (ConvertTo-AdbShellArg $e.Substring($i + 1)))
    }
    if (-not [string]::IsNullOrWhiteSpace($Paquete)) { $a += (ConvertTo-AdbShellArg $Paquete.Trim()) }
    return $a
}

function ConvertFrom-AmStartOutput {
    <#
        Que paso con un "am start -W": Estado 'abierta' (abrio una pantalla),
        'entregada' (la app ya estaba delante y le llego el intent: onNewIntent),
        'sin-app' (nadie lo abre: el intent-filter no encaja, o la app no esta) o
        'error'. Ademas Actividad (la pantalla que lo abrio), Ms (TotalTime, o
        WaitTime si no lo hay), Mensaje (la linea de error, si la hay) y
        Arranque (COLD, WARM o HOT: LaunchState, de Android 10 en adelante).

        No se mira el codigo de salida: segun la version de Android, am termina
        con 0 aunque diga "Error: Activity not started".
    #>
    param([AllowEmptyString()][string]$Salida)
    $t = "$Salida"
    $act = [regex]::Match($t, '(?m)^Activity:\s*(\S+)')
    $ms = [regex]::Match($t, '(?m)^TotalTime:\s*(\d+)')
    if (-not $ms.Success) { $ms = [regex]::Match($t, '(?m)^WaitTime:\s*(\d+)') }
    $err = [regex]::Match($t, '(?m)^(Error:.*|.*Exception.*)$')
    $tipo = [regex]::Match($t, '(?m)^LaunchState:\s*(\w+)')
    $estado = if ($t -match 'unable to resolve Intent') { 'sin-app' }
              elseif ($err.Success) { 'error' }
              elseif ($t -match 'intent has been delivered to currently running') { 'entregada' }
              elseif ($t -match '(?m)^Status:\s*ok') { 'abierta' }
              else { 'error' }
    return [PSCustomObject]@{
        Estado    = $estado
        Actividad = if ($act.Success) { $act.Groups[1].Value } else { $null }
        Ms        = if ($ms.Success) { [int]$ms.Groups[1].Value } else { $null }
        Mensaje   = if ($err.Success) { $err.Groups[1].Value.Trim() } else { $null }
        Arranque  = if ($tipo.Success) { $tipo.Groups[1].Value } else { $null }
    }
}


function Save-AdbSalida {
    <#
        Lo que escribe adb por su salida, BYTE A BYTE, a un archivo. Para lo que
        no es texto (la foto de la pantalla) y para el registro: leido por
        PowerShell, la salida de un programa pasa por la pagina de codigos de la
        consola y una tilde del registro (que es UTF-8) llegaba rota.

        Devuelve Ok (acabo bien y escribio algo), Codigo y Error (lo que adb dijo
        por la salida de errores). Si no sale bien, no deja el archivo.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Adb,
        [Parameter(Mandatory=$true)][string[]]$Argumentos,
        [Parameter(Mandatory=$true)][string]$Destino
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Adb
    $psi.Arguments = Join-ArgumentosWindows -Argumentos $Argumentos
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    try { $proc = [System.Diagnostics.Process]::Start($psi) }
    catch { return [PSCustomObject]@{ Ok = $false; Codigo = -1; Error = $_.Exception.Message } }
    # La de errores se lee a la vez: si su tuberia se llenara mientras se lee la
    # otra, adb se quedaria esperando para siempre.
    $err = $proc.StandardError.ReadToEndAsync()
    $fs = [System.IO.File]::Create($Destino)
    try { $proc.StandardOutput.BaseStream.CopyTo($fs) } finally { $fs.Dispose(); $proc.WaitForExit() }
    $ok = ($proc.ExitCode -eq 0 -and (Get-Item -LiteralPath $Destino).Length -gt 0)
    if (-not $ok) { Remove-Item -LiteralPath $Destino -Force -ErrorAction SilentlyContinue }
    return [PSCustomObject]@{ Ok = $ok; Codigo = $proc.ExitCode; Error = "$($err.Result)".Trim() }
}


function Get-AndroidUninstallResult {
    <#
        Como leer la salida de "adb uninstall": ok (se quito), no-estaba (la app
        no estaba instalada en el telefono: no es un fallo) o error (otra cosa).
    #>
    param([AllowEmptyString()][string]$Salida)
    $t = "$Salida"
    if ($t -match '(?im)^\s*Success') { return 'ok' }
    if ($t -match '(?i)not installed|Unknown package') { return 'no-estaba' }
    return 'error'
}

function Get-AndroidClearResult {
    <#
        Como leer la salida de "adb shell pm clear": ok (se borraron los datos) o
        error. A diferencia de uninstall, pm clear no distingue "no estaba": si el
        paquete no existe imprime 'Failed' a secas, que cae en error.
    #>
    param([AllowEmptyString()][string]$Salida)
    if ("$Salida" -match '(?im)^\s*Success\s*$') { return 'ok' }
    return 'error'
}


function Test-AndroidPidVivo {
    <# Si la salida de "adb shell pidof <paquete>" indica un proceso vivo: trae
       al menos un numero (el PID). Vacia o sin digitos = no esta. #>
    param([AllowEmptyString()][string]$Salida)
    return ("$Salida" -match '\d')
}
