#Requires -Version 5.1
<#
    Android: el emulador (aceleracion, graficos, arranque rapido) y los
    telefonos virtuales.

    Parte de lib\Android.ps1, que es quien la carga (ver alli el orden).
#>

function Get-HypervisorPlatformState {
    <#
        Si Windows deja acelerar el emulador: la "Plataforma del hipervisor de
        Windows" activada, y el hipervisor en marcha. Se lee sin admin. Va
        antes de bajar nada: el emulador y una imagen son mas de 1 GB.
    #>
    $activada = $false; $presente = $false
    try {
        $f = Get-CimInstance -ClassName Win32_OptionalFeature -Filter "Name='HypervisorPlatform'" -ErrorAction Stop
        $activada = ($f.InstallState -eq 1)
    } catch { }
    try { $presente = [bool](Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).HypervisorPresent } catch { }
    return [PSCustomObject]@{ Activada = $activada; Hipervisor = $presente }
}

function Test-AndroidEmulatorAccel {
    <# La palabra final la tiene el propio emulador: -accel-check. #>
    param([Parameter(Mandatory=$true)][string]$Sdk)
    $exe = Join-Path $Sdk 'emulator\emulator.exe'
    if (-not (Test-Path -LiteralPath $exe)) { return [PSCustomObject]@{ Ok = $false; Texto = 'el emulador no esta instalado' } }
    $r = Invoke-NativeCommand -FilePath $exe -Arguments @('-accel-check') -Quiet
    $lineas = @($r.Output -split "`r?`n" | Where-Object { $_.Trim() -and $_ -notmatch '^accel:?$|^\d+$' })
    return [PSCustomObject]@{ Ok = ($r.ExitCode -eq 0); Texto = (($lineas | Select-Object -Last 1) -as [string]).Trim() }
}

function Get-AndroidSnapshotWarmupArgs {
    <#
        Los argumentos para "calentar" el telefono en segundo plano: arranca sin
        ventana y sin nada que gaste (audio, animacion), con un arranque limpio.
        NO lleva -no-snapshot-save a proposito: lo que tiene que hacer es
        justamente guardar la sesion al salir.

        -Gpu: el modo de graficos, el mismo con el que luego arrancara de verdad,
        para que la sesion guardada le sirva (si no coincide, el emulador la
        descarta y arranca entero).
    #>
    param([Parameter(Mandatory=$true)][string]$Avd, [string]$Gpu)
    $a = @('-avd', $Avd, '-no-window', '-no-audio', '-no-boot-anim', '-no-snapshot-load', '-no-metrics')
    if ($Gpu) { $a += @('-gpu', $Gpu) }
    return $a
}

function Get-AndroidEmulatorGpuMode {
    <#
        El modo de graficos (-gpu) con el que conviene arrancar el emulador en
        este equipo. Por su cuenta (auto) a veces se cae a software aunque la
        tarjeta pueda por Direct3D (paso en el equipo del trabajo, con un driver
        Vulkan viejo): elegirlo a mano lo deja mas fluido.

          - swiftshader_indirect (software): cuando no hay tarjeta usable -un
            adaptador basico de Windows, o una sesion remota (RDP)-, donde forzar
            la tarjeta daria pantalla negra. Lento, pero seguro.
          - host (la tarjeta, por OpenGL): con una tarjeta dedicada (NVIDIA / AMD /
            Intel Arc), que es donde host rinde mejor.
          - angle_indirect (la tarjeta, por Direct3D 11): el resto -las Intel y AMD
            integradas-, que con ANGLE van por hardware y aguantan drivers viejos
            mejor que host.

        -Controladores: los nombres de Win32_VideoController. -Remoto: si se esta
        en una sesion remota. Se pasan aparte para poder probarlo.
    #>
    param(
        [AllowEmptyCollection()][string[]]$Controladores = @(),
        [bool]$Remoto = $false
    )
    if ($Remoto) { return 'swiftshader_indirect' }
    $reales = @($Controladores | Where-Object { $_ -and $_ -notmatch '(?i)basic (display|render)|microsoft basic|remotefx|remote display|citrix|vmware svga|standard vga|software adapter|meta virtual' })
    if (-not $reales.Count) { return 'swiftshader_indirect' }
    if (@($reales | Where-Object { $_ -match '(?i)nvidia|geforce|quadro|\brtx\b|\bgtx\b|radeon|\bamd\b|\barc\b' }).Count) { return 'host' }
    return 'angle_indirect'
}

function Get-AndroidGpuForHost {
    <#
        El modo de graficos para este equipo de verdad: lee las tarjetas
        (Win32_VideoController) y si la sesion es remota, y decide con
        Get-AndroidEmulatorGpuMode. Si no se puede leer, el modo seguro (software).
    #>
    $controladores = @()
    try { $controladores = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | ForEach-Object { $_.Name }) } catch { }
    $remoto = ($env:SESSIONNAME -and $env:SESSIONNAME -notmatch '^(?i)console$')
    return Get-AndroidEmulatorGpuMode -Controladores $controladores -Remoto ([bool]$remoto)
}


function Test-AndroidHasSnapshot {
    <# Si el telefono ya tiene una sesion guardada (la carpeta default_boot):
       entonces no hace falta calentarlo. #>
    param([Parameter(Mandatory=$true)][string]$Avd, [string]$AvdHome = $AndroidAvdHome)
    return (Test-Path -LiteralPath (Join-Path $AvdHome "$Avd.avd\snapshots\default_boot"))
}

function Initialize-AndroidSnapshot {
    <#
        Deja el telefono con su sesion guardada recien instalado, para que la
        PRIMERA vez que se use de verdad reanude en segundos. Sin esto, esa
        primera vez arranca entero: unos dos minutos. El coste se paga aqui, al
        instalar, que ya tarda.

        Es lo mejor posible, no un paso critico: si no hay aceleracion, si el
        telefono ya tiene sesion, o si el arranque de prueba no cuaja, no pasa
        nada; la primera vez de verdad arrancara entero igual que antes.

        Arranca el emulador sin ventana, espera a que termine de arrancar y lo
        cierra en limpio (adb emu kill), que es cuando el quickboot guarda la
        sesion. -Lanzar es ese arranque real; las pruebas lo sustituyen para no
        depender del emulador. Devuelve listo | ya-tiene | sin-aceleracion |
        sin-emulador | no-cuajo.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Avd,
        [string]$Sdk = $AndroidSdk,
        [string]$AvdHome = $AndroidAvdHome,
        [int]$Espera = 180,
        [string]$Gpu,
        [scriptblock]$Lanzar
    )

    $emu = Join-Path $Sdk 'emulator\emulator.exe'
    $adb = Join-Path $Sdk 'platform-tools\adb.exe'
    if (-not (Test-Path -LiteralPath $emu) -or -not (Test-Path -LiteralPath $adb)) { return 'sin-emulador' }
    if (Test-AndroidHasSnapshot -Avd $Avd -AvdHome $AvdHome) { return 'ya-tiene' }
    if (-not (Test-AndroidEmulatorAccel -Sdk $Sdk).Ok) { return 'sin-aceleracion' }

    if (-not $Lanzar) {
        $Lanzar = {
            param($Emu, $Adb, $Nombre, $AvdHomeL, $EsperaL)
            $quiero = (Join-Path $AvdHomeL "$Nombre.avd").TrimEnd('\')
            $env:ANDROID_AVD_HOME = $AvdHomeL
            Start-Process -FilePath $Emu -ArgumentList (Get-AndroidSnapshotWarmupArgs -Avd $Nombre -Gpu $Gpu) -WorkingDirectory (Split-Path -Parent $Emu) | Out-Null
            $limite = (Get-Date).AddSeconds($EsperaL)
            $serie = $null; $listo = $false
            do {
                Start-Sleep -Seconds 3
                $serie = @(Get-AndroidEmulators -Adb $Adb | Where-Object { $_.Avd -eq $quiero })[0].Serie
                if ($serie) { $listo = ((Invoke-NativeCommand -FilePath $Adb -Arguments @('-s', $serie, 'shell', 'getprop', 'sys.boot_completed') -Quiet).Output.Trim() -eq '1') }
            } while (-not $listo -and (Get-Date) -lt $limite)
            # Cierre limpio aunque no cuajara: no dejar un emulador colgado.
            if ($serie) { Invoke-NativeCommand -FilePath $Adb -Arguments @('-s', $serie, 'emu', 'kill') -Quiet | Out-Null; Start-Sleep -Seconds 4 }
            return $listo
        }
    }
    if (& $Lanzar $emu $adb $Avd $AvdHome $Espera) { return 'listo' }
    return 'no-cuajo'
}

function New-AndroidAvd {
    <#
        Un telefono virtual pensado para un equipo justo de recursos: 1,5 GB de
        RAM, 2 nucleos, pantalla de 720x1280 (la grafica es lo que mas carga),
        sin audio ni camaras, y arranque rapido para que la segunda vez reanude
        en segundos. Se escribe a mano lo que escribiria avdmanager, que es otra
        herramienta de Java que asi no hace falta.

        -ImagePath es la ruta del paquete (system-images;android-34;default;x86_64).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Nombre,
        [Parameter(Mandatory=$true)][string]$AvdHome,
        [Parameter(Mandatory=$true)][string]$ImagePath,
        [string]$TagNombre = 'Default Android System Image',
        [int]$RamMb = 1536,
        [int]$Ancho = 720,
        [int]$Alto = 1280
    )

    $p = $ImagePath.Split(';')
    $api = $p[1] -replace '^android-', ''
    $tag = $p[2]
    $abi = $p[3]
    $carpeta = Join-Path $AvdHome "$Nombre.avd"
    New-Item -ItemType Directory -Path $carpeta -Force | Out-Null

    $config = @(
        "AvdId=$Nombre"
        "avd.ini.displayname=$Nombre"
        "avd.ini.encoding=UTF-8"
        "abi.type=$abi"
        "hw.cpu.arch=$abi"
        "image.sysdir.1=$(($ImagePath -replace ';', '\'))\"
        "tag.id=$tag"
        "tag.display=$TagNombre"
        "PlayStore.enabled=false"
        "hw.ramSize=$RamMb"
        "vm.heapSize=256"
        "hw.cpu.ncore=2"
        "hw.lcd.width=$Ancho"
        "hw.lcd.height=$Alto"
        "hw.lcd.density=320"
        "hw.keyboard=yes"
        # Barra de navegacion en pantalla, como un telefono de verdad. Sin
        # esto el emulador supone botones fisicos y no la dibuja, y en
        # Android 8.0 la interfaz del sistema revienta en cuanto una app se
        # abre sobre la pantalla de bloqueo (NavigationBarFragment nulo).
        "hw.mainKeys=no"
        "hw.gpu.enabled=yes"
        "hw.gpu.mode=auto"
        "hw.audioInput=no"
        "hw.audioOutput=no"
        "hw.camera.back=none"
        "hw.camera.front=none"
        "disk.dataPartition.size=2G"
        "fastboot.forceColdBoot=no"
        "fastboot.forceFastBoot=yes"
        "showDeviceFrame=no"
        "hw.initialOrientation=portrait"
    )
    Set-Content -LiteralPath (Join-Path $carpeta 'config.ini') -Value $config -Encoding ASCII
    Set-Content -LiteralPath (Join-Path $AvdHome "$Nombre.ini") -Encoding ASCII -Value @(
        "avd.ini.encoding=UTF-8"
        "path=$carpeta"
        "path.rel=avd\$Nombre.avd"
        "target=android-$api"
    )
    return $carpeta
}

function Get-AndroidAvds {
    <# Los telefonos virtuales que hay, por nombre. #>
    param([string]$AvdHome = $AndroidAvdHome)
    if (-not (Test-Path -LiteralPath $AvdHome)) { return @() }
    return @(Get-ChildItem -LiteralPath $AvdHome -Filter '*.ini' -File | ForEach-Object { $_.BaseName } | Sort-Object)
}

function ConvertFrom-AvdConfig {
    <#
        Del config.ini de un telefono virtual saca lo que interesa para
        gestionarlo: Ram (MB), Ancho, Alto y la Imagen (reconstruida como paquete
        system-images;android-NN;tipo;abi a partir de image.sysdir.1). El emulador
        reescribe el archivo como "clave = valor" con espacios al arrancar, asi
        que el patron los admite.
    #>
    param([AllowEmptyString()][string]$Texto)
    $valor = {
        param($Clave)
        $m = [regex]::Match("$Texto", "(?m)^\s*$([regex]::Escape($Clave))\s*=\s*(.+?)\s*$")
        if ($m.Success) { $m.Groups[1].Value } else { '' }
    }
    $ram = & $valor 'hw.ramSize'
    $ancho = & $valor 'hw.lcd.width'
    $alto = & $valor 'hw.lcd.height'
    $img = & $valor 'image.sysdir.1'
    return [PSCustomObject]@{
        Ram    = if ($ram -match '^\d+') { [int]($ram -replace '\D.*$', '') } else { $null }
        Ancho  = if ($ancho -match '^\d+$') { [int]$ancho } else { $null }
        Alto   = if ($alto -match '^\d+$') { [int]$alto } else { $null }
        Imagen = if ($img) { ($img.Trim().TrimEnd('\', '/') -replace '[\\/]+', ';') } else { '' }
    }
}

function Remove-AndroidAvd {
    <# Borra un telefono virtual: su .ini y su carpeta .avd. Devuelve $true si
       habia algo que borrar. No toca el SDK ni la imagen (esa la comparten). #>
    param([Parameter(Mandatory=$true)][string]$Nombre, [string]$AvdHome = $AndroidAvdHome)
    $ini = Join-Path $AvdHome "$Nombre.ini"
    $dir = Join-Path $AvdHome "$Nombre.avd"
    $habia = (Test-Path -LiteralPath $ini) -or (Test-Path -LiteralPath $dir)
    Remove-Item -LiteralPath $ini -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
    return $habia
}
