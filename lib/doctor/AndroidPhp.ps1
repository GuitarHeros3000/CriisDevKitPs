#Requires -Version 5.1
<#
    Doctor: el SDK de Android y el emulador, y PHP con Composer.

    Parte de lib\Doctor.ps1, que es quien la carga (ver alli el orden).
#>

function Test-PhpInstall {
    <#
        La seccion de PHP del Doctor: version, extensiones que pide Composer, la
        CA de la empresa en el bundle, y Composer. Como Android, usa lib\Php.ps1
        (lo carga Doctor-Env); si no esta cargada, no dice nada.
    #>
    if (-not (Get-Command Get-InstalledPhp -ErrorAction SilentlyContinue)) { return }
    Write-Section "PHP"

    $phps = @(Get-InstalledPhp)
    if (-not $phps.Count) {
        Write-Check "Instalado" "no (ninguna version en $PhpRoot)" 'info'
        Write-Detail "Instalalo:  .\bin\setup\Setup-PhpEnv.bat"
        return
    }

    foreach ($p in $phps) {
        $exe = Join-Path $p.FullName 'php.exe'
        # La version, de su linea: si PHP avisa al arrancar, el aviso sale delante.
        $v = @("$((Invoke-NativeCommand -FilePath $exe -Arguments @('-r', 'echo PHP_VERSION;') -Quiet).Output)" -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^\d+\.\d+\.\d+' })[0]
        if (-not $v) { Write-Check $p.Name "no arranca" 'fail'; continue }
        Write-Check $p.Name "PHP $v" 'ok'

        $ini = Join-Path $p.FullName 'php.ini'
        $repetidas = @(if (Test-Path -LiteralPath $ini) { Get-PhpIniExtensionesRepetidas -Texto ([IO.File]::ReadAllText($ini)) })
        if ($repetidas.Count) {
            Write-Check "  php.ini" ("activadas dos veces: " + ($repetidas -join ', ')) 'warn'
            Write-Detail "PHP avisa en cada arranque ('already loaded'), y el aviso sale en todo lo que ejecutes."
        }

        # Las que Composer necesita y las de las bases de datos (sin ellas, "could
        # not find driver"). Se activan en su php.ini con -Fix: es local, y
        # reinstalar con -Force (lo que se decia antes) borraba tambien Xdebug.
        $activas = Get-PhpInstalledExtensions -Salida ([string](Invoke-NativeCommand -FilePath $exe -Arguments @('-m') -Quiet).Output)
        $faltan = Get-PhpMissingExtensions -Activas $activas -Necesita $PhpExtensiones
        $faltanBd = Get-PhpMissingExtensions -Activas $activas -Necesita $PhpExtensionesBd
        if ($faltan.Count) {
            Write-Check "  extensiones" ("faltan: " + ($faltan -join ', ')) 'warn'
            Write-Detail "Composer las necesita."
        }
        else { Write-Check "  extensiones" ($PhpExtensiones -join ', ') 'ok' }
        if ($faltanBd.Count) {
            Write-Check "  bases de datos" ("faltan: " + ($faltanBd -join ', ')) 'warn'
            Write-Detail "Sin ellas, tu proyecto da 'could not find driver' (Laravel usa SQLite por defecto; MariaDB, pdo_mysql)."
        }
        else { Write-Check "  bases de datos" ($PhpExtensionesBd -join ', ') 'ok' }
        if ($faltan.Count -or $faltanBd.Count -or $repetidas.Count) {
            Add-Fix -Description "poner al dia el php.ini de $($p.Name): $((@($faltan) + @($faltanBd) + @($repetidas) | Select-Object -Unique) -join ', ')" `
                    -Arguments @{ PhpPath = $p.FullName } `
                    -Action { param($PhpPath) Update-PhpIniExtensiones -PhpPath $PhpPath | Out-Null }
        }

        # La CA de la empresa en el bundle de PHP, solo si hay una guardada (igual
        # que en la seccion de Android: sin CA no se sabe si la red intercepta).
        if (Test-Path -LiteralPath $CorpCaFile) {
            if (Get-PhpCorpCa -PhpPath $p.FullName) { Write-Check "  CA de la empresa" "en el bundle de PHP" 'ok' }
            else {
                Write-Check "  CA de la empresa" "no esta en el bundle" 'warn'
                Write-Detail "Sin ella, Composer falla con 'SSL certificate problem'. Reejecuta:  .\bin\setup\Setup-PhpEnv.bat"
            }
        }

        $phar = Join-Path $p.FullName 'composer.phar'
        if (Test-Path -LiteralPath $phar) {
            $cv = [string](Invoke-NativeCommand -FilePath $exe -Arguments @($phar, '--version', '--no-ansi') -Quiet).Output
            $m = [regex]::Match($cv, '(?i)Composer(?:\s+version)?\s+([\d][^\s,]*)')
            Write-Check "  Composer" $(if ($m.Success) { $m.Groups[1].Value } else { 'presente' }) 'ok'
        }
        else { Write-Check "  Composer" "no esta (se baja con Setup-PhpEnv)" 'warn' }
    }
}

function Test-AndroidInstall {
    <#
        El SDK de Android del kit y su emulador. Necesita lib\Android.ps1, que
        carga Doctor-Env; sin el no dice nada (las pruebas que no lo cargan).

        La aceleracion la juzga el propio emulador (-accel-check), que es local
        y tarda un segundo. Sin el emulador instalado se dice igual si Windows
        dejaria acelerarlo, como dato: saberlo antes de bajar mas de 1 GB es lo
        que ahorra la descarga, pero no es un aviso para quien no lo quiere.
    #>
    if (-not (Get-Command Get-InstalledAndroidPackages -ErrorAction SilentlyContinue)) { return }
    Write-Section "Android"

    $hv = Get-HypervisorPlatformState
    $hvOk = ($hv.Activada -and $hv.Hipervisor)

    # Si el kit esta reutilizando un SDK externo (Android Studio), lo demas de
    # esta seccion mira ESE SDK ($AndroidSdk ya apunta a el).
    $sdkExterno = if (Get-Command Get-AndroidExternalSdk -ErrorAction SilentlyContinue) { Get-AndroidExternalSdk } else { '' }
    if ($sdkExterno) {
        Write-Check "SDK" "tu SDK ya instalado (Android Studio), no el del kit" 'ok'
        Write-Detail "$sdkExterno"
        Write-Detail "Para volver al del kit:  .\bin\setup\Setup-AndroidEnv.bat -SinSdkExterno"
    }

    if (-not (Test-Path -LiteralPath $AndroidSdk)) {
        Write-Check "Instalado" "no ($AndroidSdk no existe)" 'info'
        Write-Detail "Instala con:  .\bin\setup\Setup-AndroidEnv.bat   (con el emulador: -Emulador)"
        Write-Check "Emulador posible" $(if ($hvOk) { "si: la plataforma del hipervisor esta activada" } else { "no: falta la 'Plataforma del hipervisor de Windows' (pide admin)" }) 'info'
        return
    }

    $inst = @(Get-InstalledAndroidPackages -Sdk $AndroidSdk)
    $de = { param($Patron) @($inst | Where-Object { $_.Path -match $Patron }) }

    $pt = @(& $de '^platform-tools$')
    if ($pt.Count) { Write-Check "platform-tools (adb)" $pt[0].Version 'ok' }
    else {
        Write-Check "platform-tools (adb)" "falta" 'fail'
        Write-Detail "Sin adb no se instala nada en el telefono. Reinstala:  .\bin\setup\Setup-AndroidEnv.bat"
    }

    $bt = @(& $de '^build-tools;')
    if ($bt.Count) { Write-Check "build-tools" (($bt | ForEach-Object { $_.Path -replace '^build-tools;', '' } | Sort-Object) -join ', ') 'ok' }
    else { Write-Check "build-tools" "ninguna (Gradle bajara las suyas)" 'warn' }

    $pl = @(& $de '^platforms;')
    if ($pl.Count) { Write-Check "Plataformas" (($pl | ForEach-Object { $_.Path -replace '^platforms;', '' } | Sort-Object) -join ', ') 'ok' }
    else {
        Write-Check "Plataformas" "ninguna" 'fail'
        Write-Detail "Sin plataforma no se compila. Instala la del compileSdk:  .\bin\setup\Setup-AndroidEnv.bat -Plataforma 34"
    }

    # Sin esto Gradle se niega a compilar con "licences not accepted".
    if (Test-Path -LiteralPath (Join-Path $AndroidSdk 'licenses\android-sdk-license')) { Write-Check "Licencia del SDK" "aceptada" 'ok' }
    else {
        Write-Check "Licencia del SDK" "sin aceptar" 'fail'
        Write-Detail "Gradle no compila sin ella. Reejecuta:  .\bin\setup\Setup-AndroidEnv.bat"
    }

    # Cualquier JDK del kit sirve segun el AGP del proyecto: el 8 para los de
    # antes de 2020, un 17+ para los de ahora. Solo es un fallo no tener
    # ninguno. Antes avisaba si no habia un 17+, y en un equipo con solo el 8
    # -el de un proyecto antiguo- era un susto en falso.
    $jdk = Get-KitJdkForAndroid
    $jdkLineas = @(Get-KitJdkLines)
    if ($jdkLineas.Count -eq 0) {
        Write-Check "JDK para Gradle" "no hay ningun JDK del kit" 'warn'
        Write-Detail "Gradle no compila sin un JDK. La opcion 60 pone el que pida el proyecto, o:  .\bin\setup\Setup-JavaEnv.bat -JavaVersion 21"
    }
    else {
        Write-Check "JDK para Gradle" (($jdkLineas | ForEach-Object { "jdk-$_" }) -join ', ') 'ok'
        if (-not $jdk) { Write-Detail "Para un AGP 8 o mas nuevo hace falta un JDK 17+:  .\bin\setup\Setup-JavaEnv.bat -JavaVersion 21" }
    }

    # La CA de la empresa en el JDK: si la red abre el HTTPS (hay una CA
    # guardada) y un JDK no la tiene, Gradle falla con PKIX. Se dice aqui, en la
    # seccion de Android, ademas de en "Red corporativa"; la pone la opcion 60 al
    # compilar, o el Diagnostico y reparar (31). Sin CA guardada no se dice nada:
    # no se sabe si la red intercepta, y seria ruido en la mayoria de equipos.
    if ((Test-Path -LiteralPath $CorpCaFile) -and $jdkLineas.Count -gt 0) {
        $sinCa = @($jdkLineas | Where-Object { (Get-JdkTrustedAliases -JdkPath (Join-Path (Get-RuntimeRoot java) "jdk-$_")) -notcontains 'criisdevkit-corp' })
        if ($sinCa.Count -eq 0) { Write-Check "CA de la empresa en el JDK" "puesta" 'ok' }
        else {
            Write-Check "CA de la empresa en el JDK" ("falta en " + (($sinCa | ForEach-Object { "jdk-$_" }) -join ', ')) 'warn'
            Write-Detail "Sin ella, Gradle falla con 'PKIX path building failed'. Se pone al compilar (opcion 60) o con el Diagnostico y reparar (ver 'Red corporativa')."
        }
    }

    # ANDROID_HOME apuntando a OTRO SDK que existe es una eleccion (el de un
    # Android Studio, por ejemplo): se dice, no se repara.
    $ah = Get-AndroidUserHome
    if ($ah -and $ah.TrimEnd('\') -eq $AndroidSdk.TrimEnd('\')) { Write-Check "ANDROID_HOME" $(if ($sdkExterno) { "tu SDK (el que reutiliza el kit)" } else { "el del kit" }) 'ok' }
    elseif ($ah -and (Test-Path -LiteralPath $ah)) {
        Write-Check "ANDROID_HOME" "otro SDK: $ah" 'info'
        Write-Detail "Gradle usara ese. Para el del kit:  .\bin\setup\Setup-AndroidEnv.bat -Force"
    }
    else {
        Write-Check "ANDROID_HOME" $(if ($ah) { "apunta a una carpeta que no existe: $ah" } else { "sin poner" }) 'warn'
        Write-Detail "Gradle no encuentra el SDK fuera de la consola del kit."
        Add-Fix -Description "poner ANDROID_HOME de usuario al SDK del kit" `
                -Arguments @{ Sdk = $AndroidSdk } `
                -Action { param($Sdk) Set-AndroidUserEnv -Sdk $Sdk -Force | Out-Null }
    }

    $shell = Join-Path $AndroidRoot 'android-shell.bat'
    if (Test-Path -LiteralPath $shell) { Write-Check "android-shell.bat" "presente" 'ok' }
    else {
        Write-Check "android-shell.bat" "falta" 'warn'
        Add-Fix -Description "regenerar Android\android-shell.bat" `
                -Arguments @{ Sdk = $AndroidSdk; Jdk = $jdk } `
                -Action { param($Sdk, $Jdk) Write-AndroidShell -Sdk $Sdk -Jdk $Jdk | Out-Null }
    }

    $emu = @(& $de '^emulator$')
    if (-not $emu.Count) {
        Write-Check "Emulador" "no instalado" 'info'
        Write-Detail $(if ($hvOk) { "Este equipo lo puede acelerar:  .\bin\setup\Setup-AndroidEnv.bat -Emulador" } else { "No arrancaria: falta la 'Plataforma del hipervisor de Windows' (pide admin)." })
        return
    }
    Write-Check "Emulador" $emu[0].Version 'ok'

    if (-not $hv.Activada) {
        Write-Check "  hipervisor" "la 'Plataforma del hipervisor de Windows' esta desactivada" 'fail'
        Write-Detail "Sin ella el emulador no arranca. Activarla pide admin: 'Caracteristicas de Windows' y reiniciar."
    }
    elseif (-not $hv.Hipervisor) {
        Write-Check "  hipervisor" "activada, pero el hipervisor no esta en marcha" 'fail'
        Write-Detail "Suele faltar reiniciar, o la virtualizacion esta apagada en la BIOS."
    }
    $acc = Test-AndroidEmulatorAccel -Sdk $AndroidSdk
    Write-Check "  aceleracion" $acc.Texto $(if ($acc.Ok) { 'ok' } else { 'fail' })

    # Con que graficos arrancaria el kit el emulador en este equipo.
    if (Get-Command Get-AndroidGpuForHost -ErrorAction SilentlyContinue) {
        $modo = Get-AndroidGpuForHost
        $comoSoftware = ($modo -eq 'swiftshader_indirect')
        Write-Check "  graficos" $(switch ($modo) {
            'host' { 'la tarjeta (host OpenGL)' }
            'angle_indirect' { 'la tarjeta (ANGLE / Direct3D 11)' }
            'swiftshader_indirect' { 'por software (sin tarjeta usable; mas lento)' }
            default { $modo }
        }) $(if ($comoSoftware) { 'info' } else { 'ok' })
        if ($comoSoftware) { Write-Detail "Para forzar la tarjeta:  .\bin\start\Start-AndroidEmulator.bat -Gpu host" }
    }

    $avds = @(Get-AndroidAvds)
    if (-not $avds.Count) {
        Write-Check "  telefonos virtuales" "ninguno" 'warn'
        Write-Detail "Crea uno:  .\bin\setup\Setup-AndroidEnv.bat -Emulador"
    }
    foreach ($a in $avds) {
        # Un telefono cuya imagen ya no esta no arranca, y el emulador lo dice
        # con un error que no menciona la imagen. El kit escribe "clave=valor",
        # pero el emulador reescribe el archivo al arrancar como "clave = valor".
        $cfg = Join-Path $AndroidAvdHome "$a.avd\config.ini"
        $img = $null
        if (Test-Path -LiteralPath $cfg) {
            $m = [regex]::Match([IO.File]::ReadAllText($cfg), '(?m)^\s*image\.sysdir\.1\s*=\s*(.+?)\s*$')
            if ($m.Success) { $img = $m.Groups[1].Value }
        }
        if ($img -and (Test-Path -LiteralPath (Join-Path $AndroidSdk $img))) { Write-Check "  $a" ($img.TrimEnd('\') -replace '^system-images\\', '') 'ok' }
        else {
            Write-Check "  $a" "falta su imagen ($img)" 'fail'
            Write-Detail "Reinstalala:  .\bin\setup\Setup-AndroidEnv.bat -Emulador -Api $(if ($a -match 'api(\d+)') { $Matches[1] } else { '34' })"
        }
    }
}
