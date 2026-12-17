#Requires -Version 5.1
<#
    Pruebas de lib\Android.ps1: el telefono. El virtual (y que arranque rapido), por
    USB y por Wi-Fi (75), adb, y elegir sobre cual actuar.

    Las demas de Android, en los otros tests\Android*.Tests.ps1 (partidas por
    temas: con Run-Tests -Paralelo cada una va en su proceso); lo que comparten, en
    tests\Android.Comun.ps1.
#>

$RaizTmp = Join-Path ([IO.Path]::GetTempPath()) ("android-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $RaizTmp -Force | Out-Null
. (Join-Path $PSScriptRoot "Android.Comun.ps1")

Describe "El telefono virtual" {

    $avdHome = Join-Path $RaizTmp 'avd'
    New-AndroidAvd -Nombre 'kit-api34' -AvdHome $avdHome -ImagePath 'system-images;android-34;default;x86_64' | Out-Null
    $cfg = Get-Content -LiteralPath (Join-Path $avdHome 'kit-api34.avd\config.ini')

    It "apunta a su imagen, dentro del SDK" {
        $cfg -contains 'image.sysdir.1=system-images\android-34\default\x86_64\' | Should Be $true
        $cfg -contains 'abi.type=x86_64' | Should Be $true
    }

    # Lo que lo hace llevadero en un equipo justo.
    It "es ligero: poca RAM, pantalla pequena, sin audio y con arranque rapido" {
        $cfg -contains 'hw.ramSize=1536' | Should Be $true
        $cfg -contains 'hw.lcd.width=720' | Should Be $true
        $cfg -contains 'hw.audioOutput=no' | Should Be $true
        $cfg -contains 'fastboot.forceColdBoot=no' | Should Be $true
        $cfg -contains 'PlayStore.enabled=false' | Should Be $true
    }

    # Paso: sin barra de navegacion, Android 8.0 mostraba "System UI has
    # stopped" al abrir la app tras reanudar el telefono.
    It "tiene barra de navegacion en pantalla" {
        $cfg -contains 'hw.mainKeys=no' | Should Be $true
    }

    It "su .ini dice donde esta y de que version es" {
        $ini = Get-Content -LiteralPath (Join-Path $avdHome 'kit-api34.ini')
        $ini -contains "path=$(Join-Path $avdHome 'kit-api34.avd')" | Should Be $true
        $ini -contains 'target=android-34' | Should Be $true
        Get-AndroidAvds -AvdHome $avdHome | Should Be 'kit-api34'
    }
}

Describe "adb listo para hablar con el telefono (Initialize-AndroidAdb)" {

    $sdkAdb = Join-Path $RaizTmp 'sdk-adb'
    New-Item -ItemType Directory -Path (Join-Path $sdkAdb 'platform-tools') -Force | Out-Null
    $nombresEnv = @('ANDROID_HOME', 'ANDROID_SDK_ROOT', 'ANDROID_AVD_HOME', 'ADB_MDNS', 'JAVA_HOME')
    function Get-EnvAndroid { $h = @{}; foreach ($n in $nombresEnv) { $h[$n] = [Environment]::GetEnvironmentVariable($n, 'Process') }; $h }
    function Set-EnvAndroid { param($H) foreach ($n in $nombresEnv) { [Environment]::SetEnvironmentVariable($n, $H[$n], 'Process') } }

    Context "con un SDK de prueba" {
        $script:Errores = @()
        Mock Write-Log { if ($Level -eq 'ERROR') { $script:Errores += $Message } }
        Mock Get-KitJdkForAndroid { 'C:\kit\Java\jdk-21' }

        It "sin adb lo dice, no devuelve nada y no toca el entorno" {
            $antes = Get-EnvAndroid
            Initialize-AndroidAdb -Sdk $sdkAdb | Should BeNullOrEmpty
            ($script:Errores -join ' ') | Should Match 'No esta adb .*Setup-AndroidEnv\.bat'
            foreach ($n in $nombresEnv) { "$n=$([Environment]::GetEnvironmentVariable($n, 'Process'))" | Should Be "$n=$($antes[$n])" }
        }

        It "con adb devuelve su ruta y pone las variables del shell del kit, JDK incluido" {
            $adb = Join-Path $sdkAdb 'platform-tools\adb.exe'
            [IO.File]::WriteAllText($adb, '')
            $antes = Get-EnvAndroid
            try {
                Initialize-AndroidAdb -Sdk $sdkAdb | Should Be $adb
                "$env:ANDROID_HOME|$env:ANDROID_SDK_ROOT|$env:ADB_MDNS|$env:JAVA_HOME" | Should Be "$sdkAdb|$sdkAdb|0|C:\kit\Java\jdk-21"
            }
            finally { Set-EnvAndroid $antes }
        }
    }

    # Ocho comandos tenian su copia, con tres mensajes distintos para lo mismo y
    # unos con el JDK y otros sin el.
    It "la ruta de adb se escribe en un solo sitio (Get-AndroidAdbPath)" {
        $donde = @(Get-ChildItem -LiteralPath (Join-Path $KitRoot 'scripts'), (Join-Path $KitRoot 'lib') -Filter '*.ps1' -Recurse |
            Where-Object { (Get-Content -LiteralPath $_.FullName -Raw) -match "platform-tools\\adb\.exe'" } | ForEach-Object { $_.Name })
        $donde -join ', ' | Should Be 'Entorno.ps1'
    }

    It "los comandos que hablan con el telefono preparan adb con Initialize-AndroidAdb" {
        $vistos = 0; $mal = @()
        foreach ($f in Get-ChildItem -LiteralPath (Join-Path $KitRoot 'scripts\start') -Filter 'Start-Android*.ps1') {
            $t = Get-Content -LiteralPath $f.FullName -Raw
            if ($t -notmatch 'Resolve-AndroidDeviceSerie') { continue }
            $vistos++
            if ($t -notmatch '\$adb = Initialize-AndroidAdb\s+if \(-not \$adb\) \{ exit 1 \}') { $mal += $f.Name }
        }
        $vistos | Should BeGreaterThan 5
        $mal -join ', ' | Should Be ''
    }
}

Describe "Telefono por USB" {

    Context "Get-AndroidUsbDevices (leer adb devices -l)" {
        $salida = @(
            'List of devices attached'
            'emulator-5554          device product:sdk_gphone model:sdk_gphone device:emu'
            'R58N1234ABC            device usb:1-2 product:a51 model:SM_A515F device:a51'
            '0123456789             unauthorized usb:1-3'
            'FEDCBA98               offline usb:1-4'
            ''
        ) -join "`r`n"
        Mock Invoke-NativeCommand { [PSCustomObject]@{ Output = $salida; ExitCode = 0 } } -ParameterFilter { $Arguments -contains 'devices' }

        It "coge los de verdad, no el emulador, con su estado y modelo" {
            $d = @(Get-AndroidUsbDevices -Adb 'C:\adb.exe')
            $d.Count | Should Be 3
            @($d | Where-Object { $_.Serie -like 'emulator-*' }).Count | Should Be 0
            $listo = @($d | Where-Object { $_.Serie -eq 'R58N1234ABC' })[0]
            $listo.Estado | Should Be 'device'
            $listo.Modelo | Should Be 'SM A515F'
            @($d | Where-Object { $_.Serie -eq '0123456789' })[0].Estado | Should Be 'unauthorized'
            @($d | Where-Object { $_.Serie -eq 'FEDCBA98' })[0].Estado | Should Be 'offline'
        }
    }

    Context "Select-AndroidUsbDevice (elegir, o decir por que no)" {
        $listo  = [PSCustomObject]@{ Serie = 'AAA'; Estado = 'device'; Modelo = 'Uno' }
        $listo2 = [PSCustomObject]@{ Serie = 'BBB'; Estado = 'device'; Modelo = 'Dos' }
        $sinAut = [PSCustomObject]@{ Serie = 'CCC'; Estado = 'unauthorized'; Modelo = $null }

        It "uno solo listo: lo elige" {
            (Select-AndroidUsbDevice -Dispositivos @($listo)).Serie | Should Be 'AAA'
        }
        It "ninguno: dice que conectes el telefono y actives la depuracion USB" {
            $r = Select-AndroidUsbDevice -Dispositivos @()
            $r.Serie | Should BeNullOrEmpty
            $r.Motivo | Should Match 'Depuracion por USB|Conectalo'
        }
        It "conectado pero sin autorizar: dice que aceptes el aviso en el telefono" {
            $r = Select-AndroidUsbDevice -Dispositivos @($sinAut)
            $r.Serie | Should BeNullOrEmpty
            $r.Motivo | Should Match 'sin autorizar|Permitir depuracion'
        }
        It "varios listos sin decir cual: pide -Serie" {
            $r = Select-AndroidUsbDevice -Dispositivos @($listo, $listo2)
            $r.Serie | Should BeNullOrEmpty
            $r.Motivo | Should Match '-Serie'
        }
        It "con -Serie, ese; si no esta, lo dice" {
            (Select-AndroidUsbDevice -Dispositivos @($listo, $listo2) -Serie 'BBB').Serie | Should Be 'BBB'
            (Select-AndroidUsbDevice -Dispositivos @($listo, $listo2) -Serie 'ZZZ').Serie | Should BeNullOrEmpty
        }
    }

    Context "Get-AndroidAppPlan -Usb (no pide el emulador, si adb)" {
        $sdk = Join-Path $RaizTmp 'usb-sdk'
        foreach ($p in 'platform-tools', 'platforms;android-34') {
            $c = Get-AndroidPackageFolder -Sdk $sdk -Path $p
            New-Item -ItemType Directory -Path $c -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $c 'package.xml'), "<ns2:repository xmlns:ns2=`"x`"><localPackage path=`"$p`" obsolete=`"false`"><revision><major>1</major></revision></localPackage></ns2:repository>")
        }
        $AndroidAvdHome = Join-Path $RaizTmp 'usb-noavd'
        $info = [PSCustomObject]@{ Agp = '8.0.0'; CompileSdk = '34'; BuildTools = $null; MinSdk = '26'; Fuente = 'app\src\main\AndroidManifest.xml' }

        It "con -Usb no mete el emulador ni el telefono en lo que falta, ni en SetupArgs" {
            $plan = Get-AndroidAppPlan -Info $info -Usb -Sdk $sdk
            ($plan.Faltan -join ' ') | Should Not Match 'emulador|telefono|para el telefono'
            $plan.SetupArgs.ContainsKey('Emulador') | Should Be $false
        }
        It "sin -Usb si pide el emulador (para contrastar)" {
            $plan = Get-AndroidAppPlan -Info $info -Sdk $sdk
            ($plan.Faltan -join ' ') | Should Match 'emulador'
            $plan.SetupArgs.ContainsKey('Emulador') | Should Be $true
        }
    }
}

Describe "Preparar el telefono para que arranque rapido" {

    $sdk = Join-Path $RaizTmp 'snap\sdk'
    New-Item -ItemType Directory -Path (Join-Path $sdk 'emulator'), (Join-Path $sdk 'platform-tools') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $sdk 'emulator\emulator.exe'), '')
    [IO.File]::WriteAllText((Join-Path $sdk 'platform-tools\adb.exe'), '')
    $avdHome = Join-Path $RaizTmp 'snap\avd'
    New-Item -ItemType Directory -Path (Join-Path $avdHome 'kit-api26.avd') -Force | Out-Null

    It "los argumentos: sin ventana, sin ruido, y guardando la sesion (no lleva -no-snapshot-save)" {
        $a = Get-AndroidSnapshotWarmupArgs -Avd 'kit-api26'
        $a -contains '-no-window' | Should Be $true
        $a -contains '-no-audio' | Should Be $true
        $a -contains '-no-boot-anim' | Should Be $true
        $a -contains '-no-snapshot-save' | Should Be $false
        ($a -join ' ') | Should Match '-avd kit-api26'
    }

    It "Test-AndroidHasSnapshot: true solo si existe la carpeta default_boot" {
        Test-AndroidHasSnapshot -Avd 'kit-api26' -AvdHome $avdHome | Should Be $false
        New-Item -ItemType Directory -Path (Join-Path $avdHome 'kit-api26.avd\snapshots\default_boot') -Force | Out-Null
        Test-AndroidHasSnapshot -Avd 'kit-api26' -AvdHome $avdHome | Should Be $true
        Remove-Item -LiteralPath (Join-Path $avdHome 'kit-api26.avd\snapshots') -Recurse -Force
    }

    It "si no esta el emulador, no intenta nada" {
        $vacio = Join-Path $RaizTmp 'snap-sin-emu'
        New-Item -ItemType Directory -Path $vacio -Force | Out-Null
        Initialize-AndroidSnapshot -Avd 'kit-api26' -Sdk $vacio -AvdHome $avdHome -Lanzar { throw 'no deberia arrancar' } | Should Be 'sin-emulador'
    }

    It "si el telefono ya tiene sesion, no lo calienta otra vez" {
        New-Item -ItemType Directory -Path (Join-Path $avdHome 'kit-api26.avd\snapshots\default_boot') -Force | Out-Null
        Mock Test-AndroidEmulatorAccel { [PSCustomObject]@{ Ok = $true; Texto = 'ok' } }
        Initialize-AndroidSnapshot -Avd 'kit-api26' -Sdk $sdk -AvdHome $avdHome -Lanzar { throw 'no deberia arrancar' } | Should Be 'ya-tiene'
        Remove-Item -LiteralPath (Join-Path $avdHome 'kit-api26.avd\snapshots') -Recurse -Force
    }

    It "sin aceleracion no arranca nada (no serviria y tardaria)" {
        Mock Test-AndroidEmulatorAccel { [PSCustomObject]@{ Ok = $false; Texto = 'no' } }
        Initialize-AndroidSnapshot -Avd 'kit-api26' -Sdk $sdk -AvdHome $avdHome -Lanzar { throw 'no deberia arrancar' } | Should Be 'sin-aceleracion'
    }

    It "con aceleracion arranca; si cuaja, listo; si no, no-cuajo" {
        Mock Test-AndroidEmulatorAccel { [PSCustomObject]@{ Ok = $true; Texto = 'ok' } }
        Initialize-AndroidSnapshot -Avd 'kit-api26' -Sdk $sdk -AvdHome $avdHome -Lanzar { $true }  | Should Be 'listo'
        Initialize-AndroidSnapshot -Avd 'kit-api26' -Sdk $sdk -AvdHome $avdHome -Lanzar { $false } | Should Be 'no-cuajo'
    }
}

Describe "El adb del emulador (el aviso Detected ADB)" {

    # Una clave de registro de usar y tirar: nunca el ajuste real del usuario.
    $claveRaiz = "HKCU:\Software\CriisDevKit-Test-$([Guid]::NewGuid().ToString('N').Substring(0, 8))"
    $clave = Join-Path $claveRaiz 'set'
    $sdk = Join-Path $RaizTmp 'emu-adb\sdk'
    New-Item -ItemType Directory -Path (Join-Path $sdk 'platform-tools') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $sdk 'platform-tools\adb.exe'), '')
    $adb = Join-Path $sdk 'platform-tools\adb.exe'

    It "crea la clave si no existe, apaga la busqueda y fija el adb" {
        (Set-AndroidEmulatorAdbPath -Sdk $sdk -Clave $clave) | Should Be 'puesto'
        $k = Get-ItemProperty -LiteralPath $clave
        $k.autoFindAdb | Should Be 'false'
        $k.adbPath | Should Be $adb
        # Como texto, no DWord: es lo que el emulador espera ahi.
        (Get-Item -LiteralPath $clave).GetValueKind('autoFindAdb') | Should Be 'String'
    }

    It "si ya esta puesto, no vuelve a escribir" {
        (Set-AndroidEmulatorAdbPath -Sdk $sdk -Clave $clave) | Should Be 'ya-estaba'
    }

    It "con -Quitar vuelve a buscar solo y borra la ruta" {
        (Set-AndroidEmulatorAdbPath -Clave $clave -Quitar) | Should Be 'quitado'
        $k = Get-ItemProperty -LiteralPath $clave
        $k.autoFindAdb | Should Be 'true'
        $k.PSObject.Properties.Name -contains 'adbPath' | Should Be $false
    }

    # Sin adb no hay nada que fijar: no se inventa la ruta ni toca la clave.
    It "sin adb en el SDK no hace nada" {
        $vacio = Join-Path $RaizTmp 'emu-sin-adb'
        New-Item -ItemType Directory -Path $vacio -Force | Out-Null
        $claveLimpia = Join-Path $claveRaiz 'set-limpia'
        (Set-AndroidEmulatorAdbPath -Sdk $vacio -Clave $claveLimpia) | Should Be 'sin-adb'
        Test-Path -LiteralPath $claveLimpia | Should Be $false
    }

    Remove-Item -LiteralPath $claveRaiz -Recurse -Force -ErrorAction SilentlyContinue
}

Describe "Android: elegir el telefono sobre el que actuar" {

    # En su Context: un Mock dentro de un It llega a todo lo que hay debajo.
    Context "con -Usb" {
        It "devuelve lo que diga Select-AndroidUsbDevice" {
            Mock Get-AndroidUsbDevices { @() }
            Mock Select-AndroidUsbDevice { [PSCustomObject]@{ Serie = 'ABC123'; Motivo = $null } }
            (Resolve-AndroidDeviceSerie -Adb 'adb' -Usb).Serie | Should Be 'ABC123'
        }
    }

    It "sin -Usb, prefiere el emulador del kit aunque no sea el primero" {
        Mock Get-AndroidEmulators {
            @(
                [PSCustomObject]@{ Serie = 'emulator-5560'; Avd = 'C:\otros\ext.avd' },
                [PSCustomObject]@{ Serie = 'emulator-5554'; Avd = 'C:\kit\avd\kit-api34.avd' }
            )
        }
        (Resolve-AndroidDeviceSerie -Adb 'adb' -AvdHome 'C:\kit\avd').Serie | Should Be 'emulator-5554'
    }

    It "sin emulador del kit, usa el primero que haya" {
        Mock Get-AndroidEmulators { @([PSCustomObject]@{ Serie = 'emulator-5590'; Avd = 'C:\otros\x.avd' }) }
        (Resolve-AndroidDeviceSerie -Adb 'adb' -AvdHome 'C:\kit\avd').Serie | Should Be 'emulator-5590'
    }

    It "sin ningun telefono, Serie nula y un motivo que dice las dos salidas" {
        Mock Get-AndroidEmulators { @() }
        Mock Get-AndroidUsbDevices { @() }
        $r = Resolve-AndroidDeviceSerie -Adb 'adb' -AvdHome 'C:\kit\avd'
        $r.Serie  | Should BeNullOrEmpty
        $r.Motivo | Should Match 'abre el emulador \(opcion 65\), o conecta un movil por USB'
        # Es lo que hace que el menu ofrezca abrir el emulador.
        $r.Ninguno | Should Be $true
    }

    Context "sin emulador abierto, el movil por USB sin pedirlo" {
        Mock Write-Log { }
        Mock Get-AndroidEmulators { @() }
        # Lo que hay por USB lo fija cada prueba: en Pester 3.4 un Mock dentro de un
        # It se queda para todo el Context, y el segundo no pisa al primero.
        $script:Usbs = @()
        Mock Get-AndroidUsbDevices { $script:Usbs }

        It "uno listo: ese, sin -Usb, y lo dice (es un telefono de verdad)" {
            $script:Usbs = @([PSCustomObject]@{ Serie = 'ABC123'; Estado = 'device'; Modelo = 'Pixel 7' })
            $r = Resolve-AndroidDeviceSerie -Adb 'adb' -AvdHome 'C:\kit\avd'
            "$($r.Serie)|$($r.Usb)|$($r.Motivo)" | Should Be 'ABC123|True|'
            Assert-MockCalled Write-Log -Scope It -Times 1 -Exactly -ParameterFilter { $Message -eq 'No hay ningun emulador abierto: uso el movil por USB ABC123 (Pixel 7).' }
            # -Callado (el menu mirando si hay telefono): el mismo, sin anunciarlo.
            (Resolve-AndroidDeviceSerie -Adb 'adb' -AvdHome 'C:\kit\avd' -Callado).Serie | Should Be 'ABC123'
            Assert-MockCalled Write-Log -Scope It -Times 1 -Exactly
        }

        It "varios: pide -Serie, y con -Serie usa ese" {
            $script:Usbs = @([PSCustomObject]@{ Serie = 'ABC123'; Estado = 'device'; Modelo = $null }, [PSCustomObject]@{ Serie = 'DEF456'; Estado = 'device'; Modelo = $null })
            $r = Resolve-AndroidDeviceSerie -Adb 'adb' -AvdHome 'C:\kit\avd'
            "$($r.Serie)|$($r.Usb)" | Should Be '|False'
            $r.Motivo | Should Match 'varios telefonos USB'
            (Resolve-AndroidDeviceSerie -Adb 'adb' -AvdHome 'C:\kit\avd' -Serie 'DEF456').Serie | Should Be 'DEF456'
        }

        It "sin autorizar: dice que se acepte el aviso del telefono" {
            $script:Usbs = @([PSCustomObject]@{ Serie = 'ABC123'; Estado = 'unauthorized'; Modelo = $null })
            $r = Resolve-AndroidDeviceSerie -Adb 'adb' -AvdHome 'C:\kit\avd'
            $r.Motivo | Should Match 'sin autorizar'
            # Hay un telefono: abrir el emulador no es la salida.
            [bool]$r.Ninguno | Should Be $false
        }
    }

    Context "con un emulador abierto y un movil conectado" {
        Mock Write-Log { }
        Mock Get-AndroidEmulators { @([PSCustomObject]@{ Serie = 'emulator-5554'; Avd = 'C:\kit\avd\kit-api34.avd' }) }
        Mock Get-AndroidUsbDevices { @([PSCustomObject]@{ Serie = 'ABC123'; Estado = 'device'; Modelo = $null }) }

        It "sin -Usb, el emulador (como siempre), sin mirar el USB" {
            $r = Resolve-AndroidDeviceSerie -Adb 'adb' -AvdHome 'C:\kit\avd'
            "$($r.Serie)|$($r.Usb)" | Should Be 'emulator-5554|False'
            Assert-MockCalled Get-AndroidUsbDevices -Scope It -Times 0 -Exactly
        }

        It "con -Usb, el movil, y sin anunciarlo: se pidio" {
            $r = Resolve-AndroidDeviceSerie -Adb 'adb' -AvdHome 'C:\kit\avd' -Usb
            "$($r.Serie)|$($r.Usb)" | Should Be 'ABC123|True'
            Assert-MockCalled Write-Log -Scope It -Times 0 -Exactly
        }
    }

    Context "-Paquete, con varios emuladores del kit (el registro, 62)" {
        Mock Get-AndroidEmulators { @(
            [PSCustomObject]@{ Serie = 'emulator-5554'; Avd = 'C:\kit\avd\kit-api26.avd' },
            [PSCustomObject]@{ Serie = 'emulator-5556'; Avd = 'C:\kit\avd\kit-api34.avd' }) }
        Mock Invoke-NativeCommand { [PSCustomObject]@{ ExitCode = 0; Output = $(if ($Arguments -contains 'emulator-5556') { "4321`r`n" } else { '' }) } }

        It "el que tiene la app en marcha, aunque no sea el primero; sin -Paquete, el primero" {
            (Resolve-AndroidDeviceSerie -Adb 'adb' -AvdHome 'C:\kit\avd' -Paquete 'com.empresa.app').Serie | Should Be 'emulator-5556'
            Assert-MockCalled Invoke-NativeCommand -Scope It -ParameterFilter { ($Arguments -join ' ') -eq '-s emulator-5556 shell pidof com.empresa.app' }
            (Resolve-AndroidDeviceSerie -Adb 'adb' -AvdHome 'C:\kit\avd').Serie | Should Be 'emulator-5554'
        }
    }

    It "los 9 comandos que actuan sobre un telefono abierto eligen aqui, y ninguno tiene su copia" {
        foreach ($n in 'Capture', 'Emulator', 'Link', 'Log', 'Measure', 'Permissions', 'Pull', 'Report', 'Settings') {
            $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre "Start-Android$n.ps1") -Raw
            # Las copias que tenian el registro y la captura: su propio "emulador del
            # kit" y su propio -Usb (el 65 si elige el USB a mano: arranca, no actua).
            $copia = ($t -match '\$casa = \$AndroidAvdHome') -or ($n -ne 'Emulator' -and $t -match 'Select-AndroidUsbDevice')
            "$n=$($t -match 'Resolve-AndroidDeviceSerie -Adb \$adb -Usb:\$Usb -Serie \$Serie')|$copia" | Should Be "$n=True|False"
        }
        # El registro, con varios emuladores, el que tenga la app en marcha.
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidLog.ps1') -Raw) |
            Should Match 'Resolve-AndroidDeviceSerie [^\r\n]*-Paquete \$\(if \(\$Todo\) \{ '''' \} else \{ \$Paquete \}\)'
    }

    It "el informe (64) avisa de lo que lleva un movil de verdad tambien si se eligio solo" {
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidReport.ps1') -Raw) |
            Should Match 'if \(\$sel\.Usb\) \{ Write-Log "  Lleva TODO lo del movil'
    }

    It "quitar o limpiar la app (69) no piden el emulador instalado: puede ser un movil por USB" {
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidEmulator.ps1') -Raw) |
            Should Match 'if \(-not \$Usb -and -not \(\$Desinstalar -or \$Limpiar\) -and -not \(Test-Path -LiteralPath \$emu\)\)'
    }
}

Describe "Un movil por Wi-Fi, sin cable (75)" {

    It "que serie es de un movil por Wi-Fi: IP:puerto o el nombre de mDNS; ni USB ni emulador" {
        foreach ($s in '192.168.1.20:41235', 'adb-R58M123ABC-x._adb-tls-connect._tcp') { "$s=$(Test-AndroidSerieWifi -Serie $s)" | Should Be "$s=True" }
        foreach ($s in 'emulator-5554', 'R58M123ABC', '') { "$s=$(Test-AndroidSerieWifi -Serie $s)" | Should Be "$s=False" }
    }

    It "la direccion: IP:puerto valido; con la IP de emparejar, basta el puerto" {
        ConvertTo-AndroidWifiDireccion -Texto ' 192.168.1.20:41235 ' | Should Be '192.168.1.20:41235'
        ConvertTo-AndroidWifiDireccion -Texto '41235' -Ip '192.168.1.20' | Should Be '192.168.1.20:41235'
        foreach ($mal in '41235', '192.168.1.20', '192.168.1.300:5555', '192.168.1.20:70000', '192.168.1.20:0', 'movil:5555', '') {
            "[$mal]=$(ConvertTo-AndroidWifiDireccion -Texto $mal)" | Should Be "[$mal]="
        }
    }

    It "la IP del movil en su Wi-Fi, de lo que dice ip addr; sin Wi-Fi, ninguna" {
        $wlan = "30: wlan0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 qdisc mq state UP`r`n    inet 192.168.1.20/24 brd 192.168.1.255 scope global wlan0`r`n       valid_lft forever preferred_lft forever"
        Get-AndroidWifiIp -Salida $wlan | Should Be '192.168.1.20'
        Get-AndroidWifiIp -Salida 'Device "wlan0" does not exist.' | Should BeNullOrEmpty
        Get-AndroidWifiIp -Salida '    inet 127.0.0.1/8 scope host lo' | Should BeNullOrEmpty
    }

    It "que paso, de lo que dice adb (que sale con 0 tambien cuando no conecta)" {
        $casos = [ordered]@{
            'Successfully paired to 192.168.1.20:37099 [guid=adb-R58M123ABC-x]' = 'emparejado'
            'connected to 192.168.1.20:41235'                                    = 'conectado'
            'already connected to 192.168.1.20:41235'                            = 'ya-estaba'
            "failed to connect to '192.168.1.20:41235': No connection could be made because the target machine actively refused it. (10061)" = 'fallo'
            'cannot connect to 192.168.1.20:5555: A connection attempt failed (10060)' = 'fallo'
            'Failed: Wrong password or connection was dropped.'                  = 'fallo'
            # Tal cual lo dice adb 37 en un Windows en espanol (sin las tildes,
            # que este archivo va en ASCII), y saliendo con 0.
            'cannot connect to 127.0.0.1:1: No se puede establecer una conexion ya que el equipo de destino denego expresamente dicha conexion. (10061)' = 'fallo'
            "error: protocol fault (couldn't read status message): No error"    = 'fallo'
        }
        foreach ($k in $casos.Keys) { "$k => $(Get-AdbWifiResultado -Salida $k)" | Should Be "$k => $($casos[$k])" }
    }

    It "por que no conecta, en claro: el codigo, el puerto o la red (tambien con Windows en espanol)" {
        Get-AndroidWifiPista -Salida 'Failed: Wrong password or connection was dropped.' | Should Match 'El codigo no vale'
        # adb pair cuando nadie contesta en el puerto de vincular: no es el codigo.
        Get-AndroidWifiPista -Salida "error: protocol fault (couldn't read status message): No error" | Should Match 'No llega al puerto de vincular'
        Get-AndroidWifiPista -Salida "failed to connect to '192.168.1.20:5555': ... actively refused it. (10061)" | Should Match "no escucha en ese puerto.*no el de vincular"
        Get-AndroidWifiPista -Salida 'cannot connect to 127.0.0.1:1: No se puede establecer una conexion ya que el equipo de destino denego expresamente dicha conexion. (10061)' | Should Match 'no escucha en ese puerto'
        Get-AndroidWifiPista -Salida 'cannot connect to 192.168.1.20:5555: A connection attempt failed ... (10060)' | Should Match 'misma red.*punto de acceso'
        Get-AndroidWifiPista -Salida 'algo raro' | Should BeNullOrEmpty
    }

    It "la ultima direccion: se apunta, se lee, y una que no lo es no vale" {
        $f = Join-Path $RaizTmp 'wifi\android-wifi.txt'
        Get-AndroidWifiUltima -Archivo $f | Should BeNullOrEmpty
        Set-AndroidWifiUltima -Direccion '192.168.1.20:41235' -Archivo $f
        Get-AndroidWifiUltima -Archivo $f | Should Be '192.168.1.20:41235'
        [IO.File]::WriteAllText($f, 'basura')
        Get-AndroidWifiUltima -Archivo $f | Should BeNullOrEmpty
    }

    It "lo que se elige en el menu (el del kit y el del paquete leen lo mismo)" {
        ((Get-AndroidWifiMenu) -join "`n") | Should Not Match 'Volver a conectar'
        ((Get-AndroidWifiMenu -Ultima '192.168.1.20:41235') -join "`n") | Should Match '3  Volver a conectar a 192\.168\.1\.20:41235'
        $el = { param($t, $u) $r = ConvertFrom-AndroidWifiEleccion -Texto $t -Ultima $u; "$($r.Accion)|$($r.Argumentos -join ' ')|$($r.Error)" }
        & $el '' $null | Should Be 'ver||'
        & $el '1' $null | Should Be 'emparejar||'
        & $el ' 2 ' $null | Should Be 'usb|-DesdeUsb|'
        & $el 'D' $null | Should Be 'desconectar|-Desconectar|'
        & $el '3' '192.168.1.20:41235' | Should Be 'ultima|-Conectar 192.168.1.20:41235|'
        & $el '3' $null | Should Be "||'3' no es ninguna: 1, 2, d o Intro."
        & $el 'x' '192.168.1.20:41235' | Should Be "||'x' no es ninguna: 1, 2, 3, d o Intro."
    }

    Context "sin emulador abierto, el movil por Wi-Fi como uno por USB" {
        Mock Write-Log { }
        Mock Get-AndroidEmulators { @() }
        Mock Get-AndroidUsbDevices { @([PSCustomObject]@{ Serie = '192.168.1.20:41235'; Estado = 'device'; Modelo = 'Pixel 7' }) }

        It "lo elige, y dice que es por Wi-Fi" {
            $r = Resolve-AndroidDeviceSerie -Adb 'adb' -AvdHome 'C:\kit\avd'
            "$($r.Serie)|$($r.Usb)" | Should Be '192.168.1.20:41235|True'
            Assert-MockCalled Write-Log -Scope It -Times 1 -Exactly -ParameterFilter { $Message -eq 'No hay ningun emulador abierto: uso el movil por Wi-Fi 192.168.1.20:41235 (Pixel 7).' }
        }
    }

    Context "el comando de verdad, con un movil de mentira" {
        # Un adb de mentira que hace de movil por Wi-Fi: empareja con el codigo
        # 123456, conecta al puerto de ADB_FALSO_PUERTO, recuerda lo conectado en
        # un archivo y apunta cada llamada. Con ADB_FALSO_USB=1, ademas hay uno
        # por cable que esta en la Wi-Fi 192.168.1.20. Como en el de traer
        # archivos: SDK externo en un %LOCALAPPDATA% de prueba, comando entero en
        # otro proceso.
        $base = Join-Path $RaizTmp ('wifi-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
        $sdk = Join-Path $base 'sdk'
        foreach ($d in 'platform-tools', 'platforms') { New-Item -ItemType Directory -Path (Join-Path $sdk $d) -Force | Out-Null }
        Add-Type -OutputAssembly (Join-Path $sdk 'platform-tools\adb.exe') -OutputType ConsoleApplication -TypeDefinition @'
using System; using System.IO; using System.Collections.Generic;
public static class AdbWifi {
    public static int Main(string[] a) {
        string est = Environment.GetEnvironmentVariable("ADB_FALSO_ESTADO");
        File.AppendAllText(Environment.GetEnvironmentVariable("ADB_FALSO_LOG"), string.Join(" ", a) + "\r\n");
        var con = new List<string>();
        if (File.Exists(est)) foreach (var x in File.ReadAllLines(est)) if (x.Length > 0) con.Add(x);
        var l = new List<string>(a);
        string serie = null;
        if (l.Count >= 2 && l[0] == "-s") { serie = l[1]; l.RemoveRange(0, 2); }
        string cmd = l.Count > 0 ? l[0] : "";
        string ok = Environment.GetEnvironmentVariable("ADB_FALSO_PUERTO");
        if (cmd == "devices") {
            Console.WriteLine("List of devices attached");
            if (Environment.GetEnvironmentVariable("ADB_FALSO_USB") == "1") Console.WriteLine("R58M123ABC             device usb:1-1 product:x model:Pixel_7 device:x transport_id:1");
            foreach (var c in con) Console.WriteLine(c + "     device product:x model:Pixel_7 device:x transport_id:2");
            return 0;
        }
        if (cmd == "pair") {
            if (l.Count >= 3 && l[2] == "123456") { Console.WriteLine("Successfully paired to " + l[1] + " [guid=adb-R58M123ABC-x]"); return 0; }
            Console.WriteLine("Failed: Wrong password or connection was dropped."); return 1;
        }
        if (cmd == "connect") {
            string d = l[1];
            if (!d.EndsWith(":" + ok)) { Console.WriteLine("failed to connect to '" + d + "': No connection could be made because the target machine actively refused it. (10061)"); return 1; }
            if (con.Contains(d)) { Console.WriteLine("already connected to " + d); return 0; }
            con.Add(d); File.WriteAllLines(est, con.ToArray()); Console.WriteLine("connected to " + d); return 0;
        }
        if (cmd == "disconnect") {
            if (l.Count >= 2) { con.Remove(l[1]); Console.WriteLine("disconnected " + l[1]); } else { con.Clear(); Console.WriteLine("disconnected everything"); }
            File.WriteAllLines(est, con.ToArray()); return 0;
        }
        if (cmd == "tcpip") { Console.WriteLine("restarting in TCP mode port: " + l[1]); return 0; }
        if (cmd == "shell" && serie == "R58M123ABC" && string.Join(" ", l).Contains("wlan0")) {
            Console.WriteLine("30: wlan0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500");
            Console.WriteLine("    inet 192.168.1.20/24 brd 192.168.1.255 scope global wlan0");
            return 0;
        }
        return 1;
    }
}
'@
        $lad = Join-Path $base 'lad'
        New-Item -ItemType Directory -Path (Join-Path $lad 'CriisDevKit') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $lad 'CriisDevKit\android-sdk-externo.txt'), $sdk)
        $estado = Join-Path $base 'conectados.txt'
        $log = Join-Path $base 'llamadas.txt'

        function Wifi { param([string[]]$A = @(), [string]$Puerto = '41235', [switch]$ConUsb, [switch]$Limpio)
            if ($Limpio) { Remove-Item -LiteralPath $estado, $log, (Join-Path $lad 'CriisDevKit\android-wifi.txt') -ErrorAction SilentlyContinue }
            $nombres = 'LOCALAPPDATA', 'ADB_FALSO_ESTADO', 'ADB_FALSO_LOG', 'ADB_FALSO_PUERTO', 'ADB_FALSO_USB'
            $antes = @{}; foreach ($n in $nombres) { $antes[$n] = [Environment]::GetEnvironmentVariable($n, 'Process') }
            try {
                $env:LOCALAPPDATA = $lad; $env:ADB_FALSO_ESTADO = $estado; $env:ADB_FALSO_LOG = $log; $env:ADB_FALSO_PUERTO = $Puerto
                $env:ADB_FALSO_USB = $(if ($ConUsb) { '1' } else { '0' }); $env:CRIISDEVKIT_NOLOG = '1'
                $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-AndroidWifi.ps1') @A 2>&1 | Out-String
                $codigo = $LASTEXITCODE
            }
            finally { foreach ($n in $nombres) { [Environment]::SetEnvironmentVariable($n, $antes[$n], 'Process') } }
            [PSCustomObject]@{ Codigo = $codigo; Salida = $o; Llamadas = @(if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log }) }
        }

        It "Android 11 o mas: empareja con el codigo, conecta con solo el puerto, y lo recuerda" {
            $r = Wifi -Limpio -A @('-Emparejar', '192.168.1.20:37099', '-Codigo', '123456', '-Conectar', '41235')
            $r.Codigo | Should Be 0
            $r.Salida | Should Match 'Emparejado'
            $r.Salida | Should Match 'Conectado: 192\.168\.1\.20:41235 \(Pixel 7\)'
            ($r.Llamadas -contains 'pair 192.168.1.20:37099 123456') | Should Be $true
            ($r.Llamadas -contains 'connect 192.168.1.20:41235') | Should Be $true
            [IO.File]::ReadAllText((Join-Path $lad 'CriisDevKit\android-wifi.txt')) | Should Be '192.168.1.20:41235'
            # Sin nada: lo dice conectado.
            (Wifi).Salida | Should Match '192\.168\.1\.20:41235\s+device\s+\(Pixel 7\)'
        }
        It "con el codigo mal, no conecta y dice por que" {
            $r = Wifi -Limpio -A @('-Emparejar', '192.168.1.20:37099', '-Codigo', '654321', '-Conectar', '41235')
            $r.Codigo | Should Be 1
            $r.Salida | Should Match 'No se pudo emparejar'
            $r.Salida | Should Match 'El codigo no vale'
            @($r.Llamadas | Where-Object { $_ -like 'connect *' }).Count | Should Be 0
        }
        It "con el puerto de vincular en vez del de conectar, lo dice" {
            $r = Wifi -Limpio -A @('-Conectar', '192.168.1.20:37099')
            $r.Codigo | Should Be 1
            $r.Salida | Should Match 'No se pudo conectar con 192\.168\.1\.20:37099'
            $r.Salida | Should Match 'no escucha en ese puerto'
            Test-Path -LiteralPath (Join-Path $lad 'CriisDevKit\android-wifi.txt') | Should Be $false
        }
        It "lo que no es una direccion o falta el codigo: lo dice antes de llamar a adb" {
            $r = Wifi -Limpio -A @('-Emparejar', 'movil', '-Codigo', '123456')
            "$($r.Codigo)|$(@($r.Llamadas | Where-Object { $_ -like 'pair*' }).Count)" | Should Be '1|0'
            $r.Salida | Should Match "'movil' no es una direccion IP:puerto"
            $r = Wifi -Limpio -A @('-Emparejar', '192.168.1.20:37099')
            $r.Codigo | Should Be 1
            $r.Salida | Should Match 'Falta el codigo de 6 cifras'
        }
        It "con el cable una vez: tcpip, su IP de la Wi-Fi, y conecta" {
            # Con otro ya conectado por Wi-Fi: el del cable es el unico que se puede
            # pasar a Wi-Fi, no son "varios".
            Wifi -Limpio -A @('-Conectar', '192.168.1.30:41235') | Out-Null
            $r = Wifi -ConUsb -Puerto '5555' -A @('-DesdeUsb')
            $r.Codigo | Should Be 0
            ($r.Llamadas -contains '-s R58M123ABC tcpip 5555') | Should Be $true
            ($r.Llamadas -contains 'connect 192.168.1.20:5555') | Should Be $true
            $r.Salida | Should Match 'Ya puedes quitar el cable'
            # Sin cable no hay a quien pasar a Wi-Fi.
            $r = Wifi -Limpio -A @('-DesdeUsb')
            $r.Codigo | Should Be 1
            $r.Salida | Should Match 'No hay ningun telefono por USB'
        }
        It "desconectar: los que haya por Wi-Fi, y despues no queda ninguno" {
            Wifi -Limpio -A @('-Conectar', '192.168.1.20:41235') | Out-Null
            $r = Wifi -A @('-Desconectar')
            $r.Codigo | Should Be 0
            $r.Salida | Should Match 'Desconectado: 192\.168\.1\.20:41235'
            $r = Wifi
            $r.Salida | Should Match 'No hay ningun movil conectado por Wi-Fi'
            # Y ofrece volver a la de la ultima vez.
            $r.Salida | Should Match 'La ultima vez:.*-Conectar 192\.168\.1\.20:41235'
        }
    }
}

Remove-Item -LiteralPath $RaizTmp -Recurse -Force -ErrorAction SilentlyContinue
