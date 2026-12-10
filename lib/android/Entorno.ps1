#Requires -Version 5.1
<#
    Android: el JDK para Gradle, las variables del SDK y el shell de Android.

    Parte de lib\Android.ps1, que es quien la carga (ver alli el orden).
#>

function Get-AgpRequirements {
    <#
        Que pide una version de AGP: BuildTools (o $null, antes de la 3.2) y
        Jdk. $null si la version no se entiende.
    #>
    param([AllowEmptyString()][string]$Agp)
    $m = [regex]::Match([string]$Agp, '^(\d+)\.(\d+)')
    if (-not $m.Success) { return $null }
    $v = [version]"$($m.Groups[1].Value).$($m.Groups[2].Value)"
    $fila = @($AndroidAgpRequisitos | Where-Object { $v -ge [version]$_.Desde })[0]
    if ($fila) { return [PSCustomObject]@{ BuildTools = $fila.BuildTools; Jdk = $fila.Jdk } }
    return [PSCustomObject]@{ BuildTools = $null; Jdk = 8 }
}

function Get-KitJdkForAndroid {
    <#
        El JDK del kit para Gradle, o $null. Sin -Mayor, el mas alto de 17 o
        mas, que es lo que pide AGP desde la 8; con -Mayor, ese (los
        proyectos con un AGP de antes de la 7 van con el 8).
    #>
    param([int]$Mayor)
    $raiz = Join-Path $WorkspaceRoot 'Java'
    $jdk = @(Get-ChildItem -LiteralPath $raiz -Directory -Filter 'jdk-*' -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^jdk-(\d+)$' -and $(if ($Mayor) { [int]$Matches[1] -eq $Mayor } else { [int]$Matches[1] -ge 17 }) -and (Test-Path (Join-Path $_.FullName 'bin\java.exe')) } |
        Sort-Object { [int]($_.Name -replace 'jdk-', '') } -Descending)[0]
    if ($jdk) { return $jdk.FullName }
    return $null
}

function Get-AndroidEnvironment {
    <#
        Las variables y las rutas que necesitan Gradle, adb y el emulador. Las
        usan el shell que se genera y Start-AndroidEmulator, para que sean las
        mismas.
    #>
    param([Parameter(Mandatory=$true)][string]$Sdk, [string]$Jdk)
    # ADB_MDNS=0: adb deja de buscar telefonos por la red (mDNS), que abre un
    # puerto UDP en todas las direcciones y hacia saltar el aviso del firewall.
    # Para el emulador no hace falta: va por 127.0.0.1.
    $vars = [ordered]@{ ANDROID_HOME = $Sdk; ANDROID_SDK_ROOT = $Sdk; ANDROID_AVD_HOME = $AndroidAvdHome; ADB_MDNS = '0' }
    $rutas = @((Join-Path $Sdk 'platform-tools'), (Join-Path $Sdk 'emulator'))
    if ($Jdk) { $vars['JAVA_HOME'] = $Jdk; $rutas += (Join-Path $Jdk 'bin') }
    return [PSCustomObject]@{ Variables = $vars; Rutas = $rutas }
}

function Get-AndroidAdbPath {
    <# Donde esta el adb de un SDK (exista o no). #>
    param([string]$Sdk = $AndroidSdk)
    return (Join-Path $Sdk 'platform-tools\adb.exe')
}

function Initialize-AndroidAdb {
    <#
        El adb del kit, listo para hablar con el telefono: comprueba que esta y
        pone las mismas variables que el shell del kit (ANDROID_HOME,
        ANDROID_AVD_HOME, ADB_MDNS...). Sin adb lo dice y devuelve $null, y
        quien llama sale con exit 1.

        Ocho comandos tenian su copia de esto, con tres mensajes distintos para
        lo mismo y unos con el JDK y otros sin el.
    #>
    param([string]$Sdk = $AndroidSdk)
    $adb = Get-AndroidAdbPath -Sdk $Sdk
    if (-not (Test-Path -LiteralPath $adb)) {
        Write-Log "No esta adb (platform-tools): instalalo con  .\bin\setup\Setup-AndroidEnv.bat" "ERROR"
        return $null
    }
    $e = Get-AndroidEnvironment -Sdk $Sdk -Jdk (Get-KitJdkForAndroid)
    foreach ($k in $e.Variables.Keys) { Set-Item -LiteralPath "Env:\$k" -Value $e.Variables[$k] }
    return $adb
}

function Set-AndroidEmulatorAdbPath {
    <#
        Que el emulador use el adb del kit en vez de buscarlo solo. Al arrancar,
        el emulador comprueba adb con "adb version"; si no le contesta a tiempo
        (equipo cargado, o el antivirus revisando cada arranque: medido ~340 ms
        en el equipo del trabajo frente a ~30 ms aqui), avisa con "Detected ADB:
        Could not automatically detect an ADB binary". No afecta al kit, que usa
        su propio adb, pero asusta a quien lo ve.

        Es el mismo ajuste que Extended Controls > Settings > General > quitar
        "Use detected ADB location" y elegir el adb: el emulador lo guarda en el
        registro del usuario (QSettings), como texto. Se apaga la busqueda y se
        fija la ruta.

        Con -Quitar vuelve a buscar solo: al desinstalar, el adb del kit ya no
        existe y no se puede dejar apuntando ahi.

        Devuelve puesto | ya-estaba | quitado | sin-adb.
    #>
    param(
        [string]$Sdk = $AndroidSdk,
        [switch]$Quitar,
        # Aparte para que las pruebas no toquen el ajuste real del usuario.
        [string]$Clave = 'HKCU:\Software\Android Open Source Project\Emulator\set'
    )

    if ($Quitar) {
        if (Test-Path -LiteralPath $Clave) {
            Set-ItemProperty -LiteralPath $Clave -Name 'autoFindAdb' -Value 'true'
            Remove-ItemProperty -LiteralPath $Clave -Name 'adbPath' -ErrorAction SilentlyContinue
        }
        return 'quitado'
    }

    $adb = Get-AndroidAdbPath -Sdk $Sdk
    if (-not (Test-Path -LiteralPath $adb)) { return 'sin-adb' }
    if (-not (Test-Path -LiteralPath $Clave)) { New-Item -Path $Clave -Force | Out-Null }

    $k = Get-ItemProperty -LiteralPath $Clave -ErrorAction SilentlyContinue
    if ($k.autoFindAdb -eq 'false' -and $k.adbPath -eq $adb) { return 'ya-estaba' }
    # Como texto, que es lo que el emulador espera ahi (no un booleano ni DWord).
    Set-ItemProperty -LiteralPath $Clave -Name 'autoFindAdb' -Value 'false' -Type String
    Set-ItemProperty -LiteralPath $Clave -Name 'adbPath' -Value $adb -Type String
    return 'puesto'
}

function Write-AndroidShell {
    <#
        android-shell.bat: una consola con todo puesto. Gradle va con un tope de
        memoria y de procesos (GRADLE_OPTS, solo en esta consola: no toca la
        configuracion del usuario), porque compilar Kotlin se come facilmente
        2 GB y el equipo no esta para eso.

        Termina en "cmd /k", como las demas consolas del kit: con doble clic la
        ventana se queda abierta. Por cada JDK de -OtrosJdk deja ademas
        android-javaN-shell.bat, que es la misma con ese JDK: un doble clic no
        puede pasar argumentos.
    #>
    param([Parameter(Mandatory=$true)][string]$Sdk, [string]$Jdk, [int[]]$OtrosJdk = @(), [string]$JavaRoot = (Join-Path $WorkspaceRoot 'Java'))

    # El JDK va aparte de las demas rutas: "android-shell.bat 8" lo cambia por
    # el jdk-8 del kit, para un proyecto con un AGP de antes de la 7. Con un
    # if por linea y sin bloques entre parentesis, que una ruta con ")" rompe.
    $e = Get-AndroidEnvironment -Sdk $Sdk
    $java = ConvertTo-CmdLiteral $JavaRoot
    $l = @('@echo off', 'rem Generado por Setup-AndroidEnv del kit CriisDevKit. No editar a mano.', 'title Android')
    foreach ($k in $e.Variables.Keys) { $l += "set `"$k=$(ConvertTo-CmdLiteral $e.Variables[$k])`"" }
    if ($Jdk) { $l += "set `"JAVA_HOME=$(ConvertTo-CmdLiteral $Jdk)`"" }
    $l += "if not `"%~1`"==`"`" if exist `"$java\jdk-%~1\bin\java.exe`" set `"JAVA_HOME=$java\jdk-%~1`""
    $l += "if not `"%~1`"==`"`" if not exist `"$java\jdk-%~1\bin\java.exe`" echo   No hay JDK %~1 del kit: se queda el de siempre. Instalalo con Setup-JavaEnv -JavaVersion %~1"
    $l += "set `"PATH=$((@($e.Rutas) | ForEach-Object { ConvertTo-CmdLiteral $_ }) -join ';');%JAVA_HOME%\bin;%PATH%`""
    # Sin "%GRADLE_OPTS%" detras: otro -Xmx que trajera el usuario ganaria al
    # nuestro, y con el descuadre Gradle volveria a abrir otra JVM.
    $l += "set `"GRADLE_OPTS=$AndroidGradleOpts`""
    $l += @(Get-GradleProxyLine)
    $l += 'echo.'
    # El JDK por un for y no con %JAVA_HOME% en el echo: una ruta con "&"
    # partiria la linea. La variable del for se expande despues de eso.
    $l += 'echo   Android listo: adb, emulator y Gradle con tope de memoria.'
    $l += 'if defined JAVA_HOME for %%i in ("%JAVA_HOME%") do echo   JDK: %%~nxi'
    $l += 'echo.'
    $l += 'echo   En la carpeta del proyecto:'
    $l += 'echo     gradlew assembleDebug     compila; la app sale en app\build\outputs\apk\debug'
    $l += 'echo   Lo mas sencillo, compilar y abrirla en el telefono de una vez: Menu.bat, opcion 60.'
    $l += 'echo.'
    $l += 'echo Escribe exit para cerrar'
    $l += 'cmd /k'
    $carpeta = Split-Path -Parent $Sdk
    $bat = Join-Path $carpeta 'android-shell.bat'
    New-Item -ItemType Directory -Path $carpeta -Force | Out-Null
    Set-Content -LiteralPath $bat -Value $l -Encoding ASCII

    foreach ($n in @($OtrosJdk | Where-Object { $_ } | Select-Object -Unique)) {
        Set-Content -LiteralPath (Join-Path $carpeta "android-java$n-shell.bat") -Encoding ASCII -Value @(
            '@echo off', 'rem Generado por Setup-AndroidEnv del kit CriisDevKit. No editar a mano.'
            "call `"%~dp0android-shell.bat`" $n")
    }
    return $bat
}

function Get-AndroidShellJdks {
    <# Los JDK que ya tienen su android-javaN-shell.bat, para no perderlos al regenerar. #>
    param([string]$Carpeta = $AndroidRoot)
    # El -match dentro del ForEach-Object: en un Where-Object, $Matches se queda
    # en su ambito y el ForEach leeria otro (ver Update-GeneratedShells).
    return @(Get-ChildItem -LiteralPath $Carpeta -Filter 'android-java*-shell.bat' -File -ErrorAction SilentlyContinue |
        ForEach-Object { if ($_.Name -match '^android-java(\d+)-shell\.bat$') { [int]$Matches[1] } } | Sort-Object)
}

function Get-AndroidUserHome {
    <# El ANDROID_HOME de usuario. Aparte para que las pruebas lo puedan fingir. #>
    return [Environment]::GetEnvironmentVariable('ANDROID_HOME', 'User')
}

function Set-AndroidUserEnv {
    <#
        ANDROID_HOME de usuario, para que Gradle encuentre el SDK desde
        cualquier terminal o desde VS Code. Si ya apuntaba a OTRO SDK (el de un
        Android Studio, por ejemplo) no se toca: se devuelve para decirlo.
    #>
    param([Parameter(Mandatory=$true)][string]$Sdk, [switch]$Force)
    $actual = Get-AndroidUserHome
    if ($actual -and $actual.TrimEnd('\') -ne $Sdk.TrimEnd('\') -and (Test-Path -LiteralPath $actual) -and -not $Force) {
        return [PSCustomObject]@{ Puesto = $false; Habia = $actual }
    }
    [Environment]::SetEnvironmentVariable('ANDROID_HOME', $Sdk, 'User')
    return [PSCustomObject]@{ Puesto = $true; Habia = $actual }
}
