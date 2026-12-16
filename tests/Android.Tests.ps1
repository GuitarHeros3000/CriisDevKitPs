#Requires -Version 5.1
<#
    Pruebas de lib\Android.ps1: leer el indice del SDK de Google, elegir que
    instalar, y dejarlo como lo dejaria sdkmanager.

    Sin red: un indice fabricado con la forma del de verdad (sus espacios de
    nombres, sus canales de desarrollo y beta, las -rc y las -ext), que es justo
    lo que hay que saber descartar. Lo de verdad se comprobo aparte contra el
    sdkmanager oficial y arrancando el emulador.
#>

$KitRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $KitRoot "lib\Common.ps1")
. (Join-Path $KitRoot "lib\Android.ps1")
. (Join-Path $PSScriptRoot "Helpers.ps1")

$RaizTmp = Join-Path ([IO.Path]::GetTempPath()) ("android-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $RaizTmp -Force | Out-Null

# La carpeta de los informes, dentro de la temporal: en ella se borran los
# viejos, y ninguna prueba puede tocar los informes de quien las pasa.
$KitInformesDir = Join-Path $RaizTmp 'informes-por-defecto'

function Archivo {
    param([string]$Url, [string]$Os, [string]$Sha = 'aaaa', [long]$Bytes = 1048576, [string]$ArchHost)
    $os_ = if ($Os) { "<host-os>$Os</host-os>" } else { '' }
    $ah = if ($ArchHost) { "<host-arch>$ArchHost</host-arch>" } else { '' }
    "<archive><complete><size>$Bytes</size><checksum type=`"sha1`">$Sha</checksum><url>$Url</url></complete>$os_$ah</archive>"
}
function Paquete {
    param([string]$Path, [string]$Rev, [string]$Canal = 'channel-0', [string]$Archivos, [string]$Tipo = 'generic:genericDetailsType', [string]$Lic = 'android-sdk-license')
    $p = $Rev.Split('.'); $r = "<major>$($p[0])</major>"
    if ($p.Count -gt 1) { $r += "<minor>$($p[1])</minor>" }; if ($p.Count -gt 2) { $r += "<micro>$($p[2])</micro>" }
    "<remotePackage path=`"$Path`"><type-details xsi:type=`"$Tipo`"/><revision>$r</revision><display-name>$Path</display-name><uses-license ref=`"$Lic`"/><channelRef ref=`"$Canal`"/><archives>$Archivos</archives></remotePackage>"
}

$IndiceXml = [xml]@"
<sdk:sdk-repository xmlns:sdk="http://schemas.android.com/sdk/android/repo/repository2/03" xmlns:common="http://schemas.android.com/repository/android/common/02" xmlns:generic="http://schemas.android.com/repository/android/generic/02" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
<license id="android-sdk-license" type="text">Texto de la licencia</license>
<channel id="channel-0">stable</channel><channel id="channel-2">dev</channel>
$(Paquete 'platform-tools' '37.0.3' 'channel-2' ((Archivo 'pt-373-linux.zip' 'linux') + (Archivo 'pt-373-win.zip' 'windows')))
$(Paquete 'platform-tools' '37.0.1' 'channel-0' ((Archivo 'pt-371-linux.zip' 'linux') + (Archivo 'pt-371-win.zip' 'windows' 'b3fd')))
$(Paquete 'build-tools;37.0.0-rc2' '37.0.0' 'channel-0' (Archivo 'bt-rc.zip' 'windows'))
$(Paquete 'build-tools;37.0.0' '37.0.0' 'channel-0' (Archivo 'bt-37.zip' 'windows'))
$(Paquete 'build-tools;36.1.0' '36.1.0' 'channel-0' (Archivo 'bt-361.zip' 'windows'))
$(Paquete 'platforms;android-36' '1' 'channel-0' (Archivo 'p36.zip') 'sdk:platformDetailsType')
$(Paquete 'platforms;android-36.1' '1' 'channel-0' (Archivo 'p361.zip') 'sdk:platformDetailsType')
$(Paquete 'platforms;android-35-ext14' '1' 'channel-0' (Archivo 'p35e.zip') 'sdk:platformDetailsType')
$(Paquete 'platforms;android-37.0' '1' 'channel-0' (Archivo 'p370.zip') 'sdk:platformDetailsType')
$(Paquete 'platforms;android-37.2-beta3' '1' 'channel-0' (Archivo 'p372b.zip') 'sdk:platformDetailsType')
$(Paquete 'emulator' '37.2.13' 'channel-0' ((Archivo 'emu-arm.zip' 'windows' -ArchHost 'aarch64') + (Archivo 'emu-x64.zip' 'windows' -ArchHost 'x64')))
</sdk:sdk-repository>
"@

$ImagenesXml = [xml]@"
<sys-img:sdk-sys-img xmlns:sys-img="http://schemas.android.com/sdk/android/repo/sys-img2/05" xmlns:common="http://schemas.android.com/repository/android/common/02" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
<license id="android-sdk-license" type="text">Texto de la licencia</license>
$(Paquete 'system-images;android-34;default;x86_64' '4' 'channel-0' (Archivo 'x86_64-34_r04.zip') 'sys-img:sysImgDetailsType')
$(Paquete 'system-images;android-34;default;x86' '4' 'channel-0' (Archivo 'x86-34_r04.zip') 'sys-img:sysImgDetailsType')
$(Paquete 'system-images;android-25;default;x86' '1' 'channel-0' (Archivo 'x86-25_r01.zip') 'sys-img:sysImgDetailsType')
$(Paquete 'system-images;android-37.0;default;x86_64' '6' 'channel-0' (Archivo 'x86_64-37.0_r06.zip') 'sys-img:sysImgDetailsType')
</sys-img:sdk-sys-img>
"@

$Paquetes = @(ConvertFrom-AndroidIndex -Xml $IndiceXml)
$Imagenes = @(ConvertFrom-AndroidIndex -Xml $ImagenesXml -Lista 'sys-img/android/sys-img2-3.xml')

Describe "ConvertFrom-AndroidIndex" {

    It "lee los paquetes con su archivo de Windows y su SHA-1" {
        $pt = @($Paquetes | Where-Object { $_.Path -eq 'platform-tools' -and $_.Version -eq '37.0.1' })[0]
        $pt.Url | Should Be 'https://dl.google.com/android/repository/pt-371-win.zip'
        $pt.Sha1 | Should Be 'b3fd'
        $pt.Estable | Should Be $true
    }

    It "lo que no es del canal estable queda marcado" {
        (@($Paquetes | Where-Object { $_.Version -eq '37.0.3' })[0]).Estable | Should Be $false
    }

    # El emulador publica un archivo por arquitectura del EQUIPO.
    It "del emulador coge el de x64" {
        (@($Paquetes | Where-Object { $_.Path -eq 'emulator' })[0]).Url | Should Match 'emu-x64\.zip$'
    }

    # Los archivos de un indice de imagenes van relativos a su carpeta.
    It "las imagenes se bajan de la carpeta de su indice" {
        (@($Imagenes | Where-Object { $_.Path -eq 'system-images;android-34;default;x86_64' })[0]).Url |
            Should Be 'https://dl.google.com/android/repository/sys-img/android/x86_64-34_r04.zip'
    }

    It "lee las licencias" {
        (Get-AndroidIndexLicenses -Xml $IndiceXml)['android-sdk-license'] | Should Be 'Texto de la licencia'
    }
}

Describe "Elegir que instalar" {

    It "de un paquete, la estable mas alta, no la de desarrollo" {
        (Select-AndroidPackage -Paquetes $Paquetes -Path 'platform-tools').Version | Should Be '37.0.1'
    }

    It "build-tools: la estable mas reciente, nunca una -rc" {
        (Select-AndroidBuildTools -Paquetes $Paquetes).Path | Should Be 'build-tools;37.0.0'
    }

    # AGP usa las suyas, no las mas recientes: si el kit no pone esas, AGP las
    # baja por su cuenta la primera vez (paso con AGP 9.5.1: 36.0.0 con la 37).
    It "build-tools pedidas: esas; si no estan en el indice, las mas recientes" {
        (Select-AndroidBuildTools -Paquetes $Paquetes -Version '36.1.0').Path | Should Be 'build-tools;36.1.0'
        (Select-AndroidBuildTools -Paquetes $Paquetes -Version '99.0.0').Path | Should Be 'build-tools;37.0.0'
        $AndroidBuildToolsAgp | Should Match '^\d+\.\d+\.\d+$'
    }

    # Las -ext, las beta y las menores (36.1) son para quien las pide por nombre.
    # Con Stop, como corre Setup-AndroidEnv: una -ext colada entre las
    # candidatas no sale elegida, pero al ordenarlas por numero da un error que
    # alli tumba la instalacion.
    It "plataforma por defecto: la estable mas alta, sin -ext, beta ni menores" {
        $ErrorActionPreference = 'Stop'
        (Select-AndroidPlatform -Paquetes $Paquetes).Path | Should Be 'platforms;android-37.0'
    }

    It "plataforma pedida: con su nombre de siempre o el de la 37 en adelante" {
        (Select-AndroidPlatform -Paquetes $Paquetes -Api 36).Path | Should Be 'platforms;android-36'
        (Select-AndroidPlatform -Paquetes $Paquetes -Api 37).Path | Should Be 'platforms;android-37.0'
        Select-AndroidPlatform -Paquetes $Paquetes -Api 99 | Should BeNullOrEmpty
    }

    It "imagen: x86_64 si la hay, x86 si no" {
        (Select-AndroidSystemImage -Paquetes $Imagenes -Api 34).Path | Should Be 'system-images;android-34;default;x86_64'
        (Select-AndroidSystemImage -Paquetes $Imagenes -Api 25).Path | Should Be 'system-images;android-25;default;x86'
        (Select-AndroidSystemImage -Paquetes $Imagenes -Api 37).Path | Should Be 'system-images;android-37.0;default;x86_64'
    }

    # Paso: se pedia sys-img/default/ y daba un 404.
    It "las imagenes default estan en sys-img/android/" {
        Get-AndroidSystemImageList -Tipo 'default' | Should Be 'sys-img/android/sys-img2-3.xml'
        Get-AndroidSystemImageList -Tipo 'google_apis' | Should Be 'sys-img/google_apis/sys-img2-3.xml'
    }

    It "cada paquete va a su carpeta del SDK" {
        Get-AndroidPackageFolder -Sdk 'C:\sdk' -Path 'system-images;android-34;default;x86_64' | Should Be 'C:\sdk\system-images\android-34\default\x86_64'
    }
}

Describe "El package.xml, como lo deja sdkmanager" {

    $p = @($Paquetes | Where-Object { $_.Path -eq 'platforms;android-36' })[0]
    $texto = ConvertTo-AndroidPackageXml -Paquete $p -LicenciaTexto 'Texto de la licencia'
    $doc = [xml]$texto

    It "es XML valido con el paquete como localPackage" {
        $lp = @($doc.DocumentElement.ChildNodes | Where-Object { $_.LocalName -eq 'localPackage' })[0]
        $lp.path | Should Be 'platforms;android-36'
        $lp.obsolete | Should Be 'false'
    }

    It "no lleva los archivos ni el canal del indice" {
        $texto | Should Not Match '<archives>|<channelRef'
    }

    # Los type-details dicen xsi:type="sdk:platformDetailsType": si el prefijo
    # no existe en este documento, quien lo lea no sabe que tipo es.
    It "el prefijo de su tipo existe, con el espacio de nombres del indice" {
        $doc.DocumentElement.GetNamespaceOfPrefix('sdk') | Should Be 'http://schemas.android.com/sdk/android/repo/repository2/03'
        $texto | Should Match 'xsi:type="sdk:platformDetailsType"'
    }

    It "lleva el texto de su licencia" {
        (@($doc.DocumentElement.ChildNodes | Where-Object { $_.LocalName -eq 'license' })[0]).InnerText | Should Be 'Texto de la licencia'
    }

    It "se lee de vuelta como instalado, con su version" {
        $sdk = Join-Path $RaizTmp 'sdk'
        $c = Get-AndroidPackageFolder -Sdk $sdk -Path $p.Path
        New-Item -ItemType Directory -Path $c -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $c 'package.xml'), $texto)
        $i = @(Get-InstalledAndroidPackages -Sdk $sdk | Where-Object { $_.Path -eq 'platforms;android-36' })[0]
        $i.Version | Should Be '1'
    }

    # Un AGP de antes de 2021 no conoce base-extension y suelta una traza de cien
    # lineas por paquete (comprobado con el 3.4.2: 360 lineas; sin el campo,
    # ninguna). true es lo que se supone cuando falta; false si dice algo.
    $conBase = [xml]@"
<sdk:sdk-repository xmlns:sdk="http://schemas.android.com/sdk/android/repo/repository2/03" xmlns:common="http://schemas.android.com/repository/android/common/02" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
<channel id="channel-0">stable</channel>
<remotePackage path="platforms;android-28"><type-details xsi:type="sdk:platformDetailsType"><api-level>28</api-level><codename/><base-extension>true</base-extension><layoutlib api="15"/></type-details><revision><major>6</major></revision><display-name>p28</display-name><channelRef ref="channel-0"/><archives>$(Archivo 'p28.zip')</archives></remotePackage>
<remotePackage path="platforms;android-35-ext14"><type-details xsi:type="sdk:platformDetailsType"><api-level>35</api-level><base-extension>false</base-extension><extension-level>14</extension-level></type-details><revision><major>1</major></revision><display-name>p35e</display-name><channelRef ref="channel-0"/><archives>$(Archivo 'p35e.zip')</archives></remotePackage>
</sdk:sdk-repository>
"@
    $pb = @(ConvertFrom-AndroidIndex -Xml $conBase)

    It "sin base-extension cuando vale true, y lo demas de su tipo igual" {
        $t = ConvertTo-AndroidPackageXml -Paquete @($pb | Where-Object { $_.Path -eq 'platforms;android-28' })[0]
        $t | Should Not Match 'base-extension'
        $t | Should Match '<api-level>28</api-level>'
        $t | Should Match '<layoutlib api="15"'
    }

    It "con false se queda: es una plataforma de extension" {
        $t = ConvertTo-AndroidPackageXml -Paquete @($pb | Where-Object { $_.Path -eq 'platforms;android-35-ext14' })[0]
        $t | Should Match '<base-extension>false</base-extension>'
        $t | Should Match '<extension-level>14</extension-level>'
    }

    # Los que dejo un kit de antes, como los del equipo del trabajo.
    It "Repair-AndroidPackageXml lo quita de los ya escritos y no toca lo demas" {
        $sdk = Join-Path $RaizTmp 'sdk-reparar'
        $img = Join-Path $sdk 'system-images\android-26\default\x86_64'
        $bt = Join-Path $sdk 'build-tools\28.0.3'
        New-Item -ItemType Directory -Path $img, $bt -Force | Out-Null
        $viejo = "<ns2:repository><localPackage path=`"system-images;android-26;default;x86_64`"><type-details>`r`n  <api-level>26</api-level>`r`n  <base-extension>true</base-extension>`r`n  <abi>x86_64</abi>`r`n</type-details></localPackage></ns2:repository>"
        $otro = '<ns2:repository><localPackage path="build-tools;28.0.3"/></ns2:repository>'
        [IO.File]::WriteAllText((Join-Path $img 'package.xml'), $viejo)
        [IO.File]::WriteAllText((Join-Path $bt 'package.xml'), $otro)
        Repair-AndroidPackageXml -Sdk $sdk | Should Be 1
        [IO.File]::ReadAllText((Join-Path $img 'package.xml')) | Should Be ($viejo -replace "`r`n  <base-extension>true</base-extension>", '')
        [IO.File]::ReadAllText((Join-Path $bt 'package.xml')) | Should Be $otro
        Repair-AndroidPackageXml -Sdk $sdk | Should Be 0
    }
}

Describe "Write-AndroidLicenses" {

    $sha = [Security.Cryptography.SHA256]::Create()
    $huella = (($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes('texto de prueba')) | ForEach-Object { $_.ToString('x2') }) -join '')
    $AndroidLicenseHashes['licencia-de-prueba'] = [PSCustomObject]@{ Aceptacion = 'abc123'; Texto = $huella }

    It "escribe la aceptacion como sdkmanager: un salto y el hash" {
        $sdk = Join-Path $RaizTmp ([Guid]::NewGuid().ToString('N').Substring(0, 6))
        $r = Write-AndroidLicenses -Sdk $sdk -Licencias @{ 'licencia-de-prueba' = 'texto de prueba' } -Ids @('licencia-de-prueba')
        $r.Escritas -join ',' | Should Be 'licencia-de-prueba'
        [IO.File]::ReadAllText((Join-Path $sdk 'licenses\licencia-de-prueba')) | Should Be "`r`nabc123"
    }

    It "dos veces no la duplica" {
        $sdk = Join-Path $RaizTmp ([Guid]::NewGuid().ToString('N').Substring(0, 6))
        1..2 | ForEach-Object { Write-AndroidLicenses -Sdk $sdk -Licencias @{ 'licencia-de-prueba' = 'texto de prueba' } -Ids @('licencia-de-prueba') | Out-Null }
        [IO.File]::ReadAllText((Join-Path $sdk 'licenses\licencia-de-prueba')) | Should Be "`r`nabc123"
    }

    # Si Google cambia el texto, el hash fijado ya no vale: mejor no escribir
    # nada que escribir una aceptacion de otra licencia.
    It "si el texto cambio, no escribe nada y lo dice" {
        $sdk = Join-Path $RaizTmp ([Guid]::NewGuid().ToString('N').Substring(0, 6))
        $r = Write-AndroidLicenses -Sdk $sdk -Licencias @{ 'licencia-de-prueba' = 'OTRO texto' } -Ids @('licencia-de-prueba')
        $r.Cambiadas -join ',' | Should Be 'licencia-de-prueba'
        Test-Path -LiteralPath (Join-Path $sdk 'licenses\licencia-de-prueba') | Should Be $false
    }

    It "una licencia que el kit no conoce tampoco se escribe" {
        $r = Write-AndroidLicenses -Sdk (Join-Path $RaizTmp 'x') -Licencias @{ 'otra' = 't' } -Ids @('otra')
        $r.Cambiadas -join ',' | Should Be 'otra'
    }

    It "las fijadas son las que escribe el sdkmanager oficial" {
        $AndroidLicenseHashes['android-sdk-license'].Aceptacion | Should Be '24333f8a63b6825ea9c5514f83c2829b004d1fee'
        foreach ($k in @('android-sdk-license', 'android-sdk-preview-license')) {
            $AndroidLicenseHashes[$k].Aceptacion | Should Match '^[0-9a-f]{40}$'
            $AndroidLicenseHashes[$k].Texto | Should Match '^[0-9a-f]{64}$'
        }
    }
}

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

Describe "Lo demas" {

    It "del badging de un APK saca su paquete, la actividad con que arranca y el minSdk" {
        $t = "package: name='com.empresa.app' versionCode='1' versionName='1.0'`nsdkVersion:'26'`nlaunchable-activity: name='com.empresa.app.MainActivity'  label='App'"
        $i = ConvertFrom-AaptBadging -Texto $t
        $i.Paquete | Should Be 'com.empresa.app'
        $i.Actividad | Should Be 'com.empresa.app.MainActivity'
        $i.MinSdk | Should Be 26
        # Sin sdkVersion, MinSdk queda en nulo (no se inventa).
        (ConvertFrom-AaptBadging -Texto "package: name='x'").MinSdk | Should BeNullOrEmpty
    }

    It "del badging tambien saca version, targetSdk, nombre, permisos y arquitecturas (inspeccionar)" {
        $t = @(
            "package: name='com.empresa.app' versionCode='12' versionName='1.3.0' compileSdkVersion='34'"
            "sdkVersion:'24'"
            "targetSdkVersion:'34'"
            "uses-permission: name='android.permission.INTERNET'"
            "uses-permission: name='android.permission.CAMERA'"
            "application-label:'Mi App'"
            "application-label-es:'Mi Aplicacion'"
            "launchable-activity: name='com.empresa.app.Main'  label='' icon=''"
            "native-code: 'arm64-v8a' 'x86_64'"
        ) -join "`n"
        $i = ConvertFrom-AaptBadging -Texto $t
        $i.VersionName | Should Be '1.3.0'
        $i.VersionCode | Should Be '12'
        $i.MinSdk | Should Be 24
        $i.TargetSdk | Should Be 34
        $i.Etiqueta | Should Be 'Mi App'
        @($i.Permisos) -join ',' | Should Be 'android.permission.INTERNET,android.permission.CAMERA'
        @($i.Abis) -join ',' | Should Be 'arm64-v8a,x86_64'
        # Una APK sin permisos ni codigo nativo: listas vacias, no nulo.
        $v = ConvertFrom-AaptBadging -Texto "package: name='x'"
        $v.Permisos.Count | Should Be 0
        $v.Abis.Count | Should Be 0
    }

    Context "lo que dice aapt, guardado por el hash de la APK" {
        $sdk = Join-Path $RaizTmp 'badging-sdk'
        New-Item -ItemType Directory -Path (Join-Path $sdk 'build-tools\34.0.0') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $sdk 'build-tools\34.0.0\aapt2.exe'), 'no se ejecuta: Invoke-NativeCommand va mockeado')
        $cache = Join-Path $RaizTmp 'badging-cache'
        $apk = Join-Path $RaizTmp 'badging-app.apk'
        [IO.File]::WriteAllText($apk, 'apk uno')
        $badging = "package: name='com.empresa.app' versionCode='1' versionName='1.0'`r`nsdkVersion:'26'`r`n"
        Mock Invoke-NativeCommand { [PSCustomObject]@{ ExitCode = 0; Output = $badging } }

        It "la primera vez lanza aapt y lo guarda; la segunda, la misma APK, ya no" {
            (Get-AndroidApkInfo -Apk $apk -Sdk $sdk -Cache $cache).Paquete | Should Be 'com.empresa.app'
            Assert-MockCalled Invoke-NativeCommand -Times 1 -Exactly -Scope It
            @(Get-ChildItem -LiteralPath $cache -Filter '*.txt').Count | Should Be 1
            $i = Get-AndroidApkInfo -Apk $apk -Sdk $sdk -Cache $cache
            $i.Paquete | Should Be 'com.empresa.app'
            $i.MinSdk | Should Be 26
            Assert-MockCalled Invoke-NativeCommand -Times 1 -Exactly -Scope It
        }

        It "otra APK (otro contenido) vuelve a lanzar aapt" {
            [IO.File]::WriteAllText($apk, 'apk dos')
            (Get-AndroidApkInfo -Apk $apk -Sdk $sdk -Cache $cache).Paquete | Should Be 'com.empresa.app'
            Assert-MockCalled Invoke-NativeCommand -Times 1 -Exactly -Scope It
        }

        It "lo guardado que no se lee (roto) no vale: se lanza aapt y se sustituye" {
            $h = (Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash.ToLowerInvariant()
            [IO.File]::WriteAllText((Join-Path $cache "$h.txt"), 'basura')
            (Get-AndroidApkInfo -Apk $apk -Sdk $sdk -Cache $cache).Paquete | Should Be 'com.empresa.app'
            Assert-MockCalled Invoke-NativeCommand -Times 1 -Exactly -Scope It
            # Ya arreglado: la siguiente se lee de ahi.
            [IO.File]::ReadAllText((Join-Path $cache "$h.txt")) | Should Match "package: name='com.empresa.app'"
            @(Get-ChildItem -LiteralPath $cache -Filter '*.tmp').Count | Should Be 0
        }

        It "si aapt falla no se guarda nada" {
            $c2 = Join-Path $RaizTmp 'badging-cache-fallo'
            Mock Invoke-NativeCommand { [PSCustomObject]@{ ExitCode = 1; Output = 'ERROR: dump failed' } }
            Get-AndroidApkInfo -Apk $apk -Sdk $sdk -Cache $c2 | Should BeNullOrEmpty
            @(Get-ChildItem -LiteralPath $c2 -Filter '*.txt' -ErrorAction SilentlyContinue).Count | Should Be 0
        }
    }

    Context "lo que dice aapt: con el hash que ya trae quien llama" {
        $sdk = Join-Path $RaizTmp 'badging-sdk-h'
        New-Item -ItemType Directory -Path (Join-Path $sdk 'build-tools\34.0.0') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $sdk 'build-tools\34.0.0\aapt2.exe'), 'no se ejecuta')
        $cache = Join-Path $RaizTmp 'badging-cache-h'
        $apk = Join-Path $RaizTmp 'badging-app-h.apk'
        [IO.File]::WriteAllText($apk, 'apk con hash')
        $h = (Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash
        Mock Invoke-NativeCommand { [PSCustomObject]@{ ExitCode = 0; Output = "package: name='com.h'`r`n" } }
        Mock Get-FileHash { throw 'no deberia calcularse' }

        It "con -Hash no lo recalcula, y lo usa para guardar y para leer" {
            (Get-AndroidApkInfo -Apk $apk -Sdk $sdk -Cache $cache -Hash $h).Paquete | Should Be 'com.h'
            (Get-AndroidApkInfo -Apk $apk -Sdk $sdk -Cache $cache -Hash $h).Paquete | Should Be 'com.h'
            Assert-MockCalled Invoke-NativeCommand -Times 1 -Exactly -Scope It
            Test-Path -LiteralPath (Join-Path $cache "$($h.ToLowerInvariant()).txt") | Should Be $true
        }

        It "uno que no es un SHA-256 no se usa de nombre de archivo" {
            # '..\x' saldria de la carpeta: se ignora y se calcula el bueno (aqui
            # falla a proposito, asi que se lee con aapt y no se guarda nada).
            (Get-AndroidApkInfo -Apk $apk -Sdk $sdk -Cache $cache -Hash '..\x').Paquete | Should Be 'com.h'
            Test-Path -LiteralPath (Join-Path $RaizTmp 'x.txt') | Should Be $false
            Assert-MockCalled Invoke-NativeCommand -Times 1 -Exactly -Scope It
        }
    }

    Context "recortar lo guardado de aapt" {
        $dir = Join-Path $RaizTmp 'badging-recorte'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $hace = [datetime]::UtcNow.AddDays(-10)
        foreach ($n in 1..4) {
            $f = Join-Path $dir ("{0}.txt" -f ("$n" * 64))
            [IO.File]::WriteAllText($f, "package: name='p$n'")
            (Get-Item -LiteralPath $f).LastWriteTimeUtc = $hace.AddHours($n)
        }

        It "deja solo las -Max usadas mas recientemente, y una leida ahora cuenta como reciente" {
            # La 1 es la mas vieja, pero se usa ahora: debe quedarse.
            $vieja = Join-Path $dir ("{0}.txt" -f ('1' * 64))
            Mock Invoke-NativeCommand { throw 'no deberia lanzarse' }
            (Get-AndroidApkInfo -Apk 'C:\no-existe.apk' -Sdk 'C:\no' -Cache $dir -Hash ('1' * 64)).Paquete | Should Be 'p1'
            Save-AndroidApkBadging -Archivo (Join-Path $dir ("{0}.txt" -f ('5' * 64))) -Texto "package: name='p5'" -Max 3
            $quedan = @(Get-ChildItem -LiteralPath $dir -Filter '*.txt' | ForEach-Object { $_.Name.Substring(0, 1) } | Sort-Object)
            ($quedan -join ',') | Should Be '1,4,5'
            Test-Path -LiteralPath $vieja | Should Be $true
            @(Get-ChildItem -LiteralPath $dir -Filter '*.tmp').Count | Should Be 0
        }
    }

    It "Start-AndroidEmulator le pasa el hash que ya calcula (no hashea la APK dos veces)" {
        $txt = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidEmulator.ps1') -Raw
        $txt | Should Match 'Get-AndroidApkInfo -Apk \$Apk -Sdk \$AndroidSdk -Hash \$hashApk'
    }

    It "de apksigner --print-certs saca el DN y las huellas SHA-256/SHA-1 por firmante" {
        $salida = @(
            'Verifies'
            'Verified using v2 scheme (APK Signature Scheme v2): true'
            'Number of signers: 1'
            'Signer #1 certificate DN: CN=CriisDevKit Test, OU=Dev, O=CriisDevKit, C=ES'
            'Signer #1 certificate SHA-256 digest: a1b2c3d4e5f600112233445566778899aabbccddeeff00112233445566778899'
            'Signer #1 certificate SHA-1 digest: 1122334455667788990011223344556677889900'
            'Signer #1 certificate MD5 digest: 00112233445566778899aabbccddeeff'
        ) -join "`r`n"
        $f = @(Get-ApkSignerInfo -Salida $salida)
        $f.Count | Should Be 1
        $f[0].Dn | Should Be 'CN=CriisDevKit Test, OU=Dev, O=CriisDevKit, C=ES'
        $f[0].Sha256 | Should Be 'a1b2c3d4e5f600112233445566778899aabbccddeeff00112233445566778899'
        $f[0].Sha1 | Should Be '1122334455667788990011223344556677889900'
    }

    It "una APK sin firmar (sin lineas Signer #N) no devuelve firmantes" {
        @(Get-ApkSignerInfo -Salida "DOES NOT VERIFY`r`nERROR: No signature found").Count | Should Be 0
    }

    It "la tarea de Gradle: assembleDebug normal, assembleRelease con -Release" {
        Get-AndroidBuildTask | Should Be 'assembleDebug'
        Get-AndroidBuildTask -Release | Should Be 'assembleRelease'
    }

    It "con -Modulo acota la tarea a ese modulo (:app:assembleDebug)" {
        Get-AndroidBuildTask -Modulo 'app' | Should Be ':app:assembleDebug'
        Get-AndroidBuildTask -Modulo 'app' -Release | Should Be ':app:assembleRelease'
        # Un modulo anidado se traduce a la ruta de Gradle con dos puntos.
        Get-AndroidBuildTask -Modulo 'apps\mobile' | Should Be ':apps:mobile:assembleDebug'
        Get-AndroidBuildTask -Modulo 'apps/mobile' | Should Be ':apps:mobile:assembleDebug'
    }

    It "sin modulo (el plugin esta en la raiz) no acota: la tarea global" {
        Get-AndroidBuildTask -Modulo ''  | Should Be 'assembleDebug'
        Get-AndroidBuildTask -Modulo $null | Should Be 'assembleDebug'
    }

    # Sin sabor, assembleDebug compila la depuracion de TODOS los sabores.
    It "con -Sabor, solo esa variante (assembleDevDebug), tambien con el modulo y la release" {
        Get-AndroidBuildTask -Sabor 'dev' | Should BeExactly 'assembleDevDebug'
        Get-AndroidBuildTask -Sabor 'devMin24' -Modulo 'app' -Release | Should BeExactly ':app:assembleDevMin24Release'
        Get-AndroidBuildTask -Sabor '' | Should BeExactly 'assembleDebug'
    }

    It "la variante: el sabor y el tipo juntos (devDebug), o solo el tipo" {
        "$(Get-AndroidVariante -Sabor 'dev')|$(Get-AndroidVariante -Sabor 'dev' -Release)|$(Get-AndroidVariante)|$(Get-AndroidVariante -Release)" |
            Should BeExactly 'devDebug|devRelease|debug|release'
    }

    It "la API del telefono: 26 de minimo, o el minSdk de la app si pide mas" {
        Get-AndroidApiForApp -MinSdk 0  | Should Be '26'
        Get-AndroidApiForApp -MinSdk 24 | Should Be '26'
        Get-AndroidApiForApp -MinSdk 26 | Should Be '26'
        Get-AndroidApiForApp -MinSdk 30 | Should Be '30'
    }

    It "el resultado de 'adb uninstall': ok, no-estaba (no es fallo) o error" {
        Get-AndroidUninstallResult -Salida 'Success' | Should Be 'ok'
        Get-AndroidUninstallResult -Salida 'Failure [DELETE_FAILED_INTERNAL_ERROR]: not installed for 0' | Should Be 'no-estaba'
        Get-AndroidUninstallResult -Salida 'Unknown package: com.empresa.app' | Should Be 'no-estaba'
        Get-AndroidUninstallResult -Salida 'Failure [DELETE_FAILED_DEVICE_POLICY_MANAGER]' | Should Be 'error'
        Get-AndroidUninstallResult -Salida '' | Should Be 'error'
    }

    It "el resultado de 'adb shell pm clear': ok solo con Success, lo demas error" {
        Get-AndroidClearResult -Salida 'Success' | Should Be 'ok'
        # adb manda la salida del shell con fin de linea \r\n: no debe estorbar.
        Get-AndroidClearResult -Salida "Success`r`n" | Should Be 'ok'
        Get-AndroidClearResult -Salida 'Failed' | Should Be 'error'
        Get-AndroidClearResult -Salida '' | Should Be 'error'
    }

    It "la ruta de la APK firmada: -unsigned pasa a -signed; si no lo lleva, lo anade" {
        Get-AndroidSignedApkPath -Apk 'C:\p\app\build\outputs\apk\release\app-release-unsigned.apk' |
            Should Be 'C:\p\app\build\outputs\apk\release\app-release-signed.apk'
        Get-AndroidSignedApkPath -Apk 'C:\p\mi.apk' | Should Be 'C:\p\mi-signed.apk'
        # Mayusculas en el sufijo tambien cuentan.
        Get-AndroidSignedApkPath -Apk 'C:\p\App-UNSIGNED.apk' | Should Be 'C:\p\App-signed.apk'
    }

    It "saltarse el reinstalar solo si la APK es identica Y la app sigue en el telefono" {
        $hay = "package:/data/app/~~abc==/com.x-1/base.apk"
        # Identica y presente: se salta la instalacion.
        Test-AndroidApkSinCambios -HashApk 'AAA' -HashGuardado 'AAA' -SalidaPmPath $hay | Should Be $true
        # Hash distinto (se toco el codigo): hay que instalar.
        Test-AndroidApkSinCambios -HashApk 'AAA' -HashGuardado 'BBB' -SalidaPmPath $hay | Should Be $false
        # Igual, pero ya no esta en el telefono (la borraron o se reseteo): instalar.
        Test-AndroidApkSinCambios -HashApk 'AAA' -HashGuardado 'AAA' -SalidaPmPath '' | Should Be $false
        # Sin hash (no se pudo leer la APK): por si acaso, instalar.
        Test-AndroidApkSinCambios -HashApk '' -HashGuardado '' -SalidaPmPath $hay | Should Be $false
    }

    It "el hash de la APK instalada se guarda y se lee por serie y paquete" {
        $f = Join-Path $RaizTmp 'apk-hashes.txt'
        Remove-Item $f -ErrorAction SilentlyContinue
        Get-AndroidInstalledHash -Serie 'emulator-5554' -Paquete 'com.x' -Archivo $f | Should Be ''
        Set-AndroidInstalledHash -Serie 'emulator-5554' -Paquete 'com.x' -Hash 'H1' -Archivo $f
        Set-AndroidInstalledHash -Serie 'emulator-5554' -Paquete 'com.y' -Hash 'H2' -Archivo $f
        Get-AndroidInstalledHash -Serie 'emulator-5554' -Paquete 'com.x' -Archivo $f | Should Be 'H1'
        Get-AndroidInstalledHash -Serie 'emulator-5554' -Paquete 'com.y' -Archivo $f | Should Be 'H2'
        # Reinstalar la misma: se reemplaza su nota, no se duplica.
        Set-AndroidInstalledHash -Serie 'emulator-5554' -Paquete 'com.x' -Hash 'H3' -Archivo $f
        Get-AndroidInstalledHash -Serie 'emulator-5554' -Paquete 'com.x' -Archivo $f | Should Be 'H3'
        @(Get-Content $f | Where-Object { $_ -match 'com\.x' }).Count | Should Be 1
        # Otro telefono, mismo paquete: nota aparte.
        Get-AndroidInstalledHash -Serie 'emulator-5556' -Paquete 'com.x' -Archivo $f | Should Be ''
    }

    It "parece un SDK de Android solo si tiene platform-tools Y platforms" {
        $base = Join-Path $RaizTmp 'sdkdir'
        New-Item -ItemType Directory -Path (Join-Path $base 'solopt\platform-tools') -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $base 'ambos\platform-tools') -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $base 'ambos\platforms') -Force | Out-Null
        Test-AndroidSdkDir -Ruta (Join-Path $base 'ambos')  | Should Be $true
        Test-AndroidSdkDir -Ruta (Join-Path $base 'solopt') | Should Be $false
        Test-AndroidSdkDir -Ruta (Join-Path $base 'no-existe') | Should Be $false
        Test-AndroidSdkDir -Ruta '' | Should Be $false
    }

    It "buscar un SDK externo: el primer candidato que vale y no es el del kit" {
        $base = Join-Path $RaizTmp 'buscar'
        $kit = Join-Path $base 'kit'
        $as  = Join-Path $base 'studio'
        foreach ($d in @($kit, $as)) { New-Item -ItemType Directory -Path (Join-Path $d 'platform-tools') -Force | Out-Null; New-Item -ItemType Directory -Path (Join-Path $d 'platforms') -Force | Out-Null }
        # Salta el vacio, salta el del kit, salta lo que no es SDK, y coge Studio.
        Find-AndroidExistingSdk -Excluir $kit -Candidatos @('', $kit, (Join-Path $base 'nada'), $as) | Should Be $as
        # Si no hay ninguno valido, cadena vacia.
        Find-AndroidExistingSdk -Excluir $kit -Candidatos @($kit, (Join-Path $base 'nada')) | Should Be ''
    }

    It "un SDK externo cubre el plan solo si trae cada paquete con version suficiente" {
        $plan = @(
            [PSCustomObject]@{ Path = 'platform-tools'; Orden = [version]'34.0.0' }
            [PSCustomObject]@{ Path = 'build-tools;34.0.0'; Orden = [version]'34.0.0' }
            [PSCustomObject]@{ Path = 'platforms;android-34'; Orden = [version]'1.0.0' }
        )
        $completo = @(
            [PSCustomObject]@{ Path = 'platform-tools'; Version = '35.0.1' }
            [PSCustomObject]@{ Path = 'build-tools;34.0.0'; Version = '34.0.0' }
            [PSCustomObject]@{ Path = 'platforms;android-34'; Version = '3' }
        )
        (Test-AndroidSdkCubre -Instalado $completo -Plan $plan).Cubre | Should Be $true
        # Falta un paquete: no cubre, y lo dice.
        $sinBt = @($completo | Where-Object { $_.Path -ne 'build-tools;34.0.0' })
        $r = Test-AndroidSdkCubre -Instalado $sinBt -Plan $plan
        $r.Cubre | Should Be $false
        $r.Faltan | Should Be @('build-tools;34.0.0')
        # Lo tiene, pero una version mas vieja que la que pide el plan: no cubre.
        $viejo = @(
            [PSCustomObject]@{ Path = 'platform-tools'; Version = '33.0.0' }
            [PSCustomObject]@{ Path = 'build-tools;34.0.0'; Version = '34.0.0' }
            [PSCustomObject]@{ Path = 'platforms;android-34'; Version = '3' }
        )
        (Test-AndroidSdkCubre -Instalado $viejo -Plan $plan).Cubre | Should Be $false
    }

    It "la imagen reusable: solo la default (o el tipo pedido) x86/x86_64 de esa Api" {
        $inst = @(
            [PSCustomObject]@{ Path = 'system-images;android-34;default;x86_64' }
            [PSCustomObject]@{ Path = 'system-images;android-30;default;x86' }
            [PSCustomObject]@{ Path = 'system-images;android-33;google_apis;x86_64' }
            [PSCustomObject]@{ Path = 'system-images;android-29;default;arm64-v8a' }
        )
        Select-AndroidInstalledImage -Instalado $inst -Api '34' | Should Be 'system-images;android-34;default;x86_64'
        Select-AndroidInstalledImage -Instalado $inst -Api '30' | Should Be 'system-images;android-30;default;x86'
        # google_apis cuando se pide ese tipo.
        Select-AndroidInstalledImage -Instalado $inst -Api '33' -Tipo 'google_apis' | Should Be 'system-images;android-33;google_apis;x86_64'
        # No hay default x86 de 33 -> vacia (la de google_apis no vale para 'default').
        Select-AndroidInstalledImage -Instalado $inst -Api '33' | Should Be ''
        # Solo hay arm de 29 -> no vale (el kit monta x86).
        Select-AndroidInstalledImage -Instalado $inst -Api '29' | Should Be ''
        # Api que no esta.
        Select-AndroidInstalledImage -Instalado $inst -Api '26' | Should Be ''
    }

    It "reutilizar un SDK externo: se apunta, se lee y se olvida" {
        $f = Join-Path $RaizTmp 'sdk-externo.txt'
        $ext = Join-Path $RaizTmp 'studio-sdk'
        New-Item -ItemType Directory -Path (Join-Path $ext 'platform-tools') -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $ext 'platforms') -Force | Out-Null
        Remove-Item $f -ErrorAction SilentlyContinue
        Get-AndroidExternalSdk -Archivo $f | Should Be ''
        Set-AndroidExternalSdk -Ruta $ext -Archivo $f
        Get-AndroidExternalSdk -Archivo $f | Should Be $ext
        # Si lo apuntado ya no parece un SDK, se ignora (como si no hubiera nota).
        [IO.File]::WriteAllText($f, (Join-Path $RaizTmp 'no-existe'))
        Get-AndroidExternalSdk -Archivo $f | Should Be ''
        Set-AndroidExternalSdk -Ruta $ext -Archivo $f
        Clear-AndroidExternalSdk -Archivo $f
        Get-AndroidExternalSdk -Archivo $f | Should Be ''
    }

    It "el modo de graficos del emulador segun la tarjeta del equipo" {
        # Sesion remota: software, aunque haya tarjeta.
        Get-AndroidEmulatorGpuMode -Controladores @('NVIDIA GeForce RTX 3060') -Remoto $true | Should Be 'swiftshader_indirect'
        # Tarjeta dedicada: por la tarjeta (host).
        Get-AndroidEmulatorGpuMode -Controladores @('NVIDIA GeForce RTX 3060') | Should Be 'host'
        Get-AndroidEmulatorGpuMode -Controladores @('AMD Radeon RX 6700') | Should Be 'host'
        # Intel integrada (como la del equipo del trabajo): ANGLE / Direct3D 11.
        Get-AndroidEmulatorGpuMode -Controladores @('Intel(R) UHD Graphics 620') | Should Be 'angle_indirect'
        # Solo un adaptador basico de Windows: software.
        Get-AndroidEmulatorGpuMode -Controladores @('Microsoft Basic Display Adapter') | Should Be 'swiftshader_indirect'
        # Sin tarjetas: software.
        Get-AndroidEmulatorGpuMode -Controladores @() | Should Be 'swiftshader_indirect'
        # Basica + Intel: vale la Intel.
        Get-AndroidEmulatorGpuMode -Controladores @('Microsoft Basic Display Adapter', 'Intel(R) Iris(R) Xe Graphics') | Should Be 'angle_indirect'
    }

    It "el calentamiento del snapshot lleva el mismo -gpu que el arranque, si se da" {
        (Get-AndroidSnapshotWarmupArgs -Avd 'kit-api34' -Gpu 'angle_indirect') -join ' ' | Should Match '(?<=\s)-gpu angle_indirect(\s|$)'
        # Sin -Gpu, no se mete la opcion.
        (Get-AndroidSnapshotWarmupArgs -Avd 'kit-api34') -join ' ' | Should Not Match '-gpu'
    }

    It "la ruta de la captura: carpeta por fecha, o el archivo que se diga, .png o .mp4" {
        $t = [datetime]'2026-12-04T15:30:45'
        # Sin -Salida: en la carpeta base, con la fecha; foto .png, video .mp4.
        Get-AndroidCaptureFile -Salida '' -BaseDir 'C:\caps' -Ahora $t | Should Be 'C:\caps\android-20261204-153045.png'
        Get-AndroidCaptureFile -Salida '' -Video -BaseDir 'C:\caps' -Ahora $t | Should Be 'C:\caps\android-20261204-153045.mp4'
        # -Salida una carpeta (sin extension): ahi dentro, con la fecha.
        Get-AndroidCaptureFile -Salida 'D:\tickets' -Ahora $t | Should Be 'D:\tickets\android-20261204-153045.png'
        # -Salida un archivo (con extension): tal cual.
        Get-AndroidCaptureFile -Salida 'D:\tickets\bug.png' -Ahora $t | Should Be 'D:\tickets\bug.png'
        Get-AndroidCaptureFile -Salida 'D:\tickets\bug.mp4' -Video -Ahora $t | Should Be 'D:\tickets\bug.mp4'
    }

    # Antes, sin -Local, la carpeta actual: desde el menu o el paquete, la del kit.
    # En su Context: un Mock de Get-ItemProperty no debe llegar a las demas.
    Context "lo que se trae del telefono" {
        It "va a Descargas\CriisDevKit-Android (la de verdad), no a la carpeta actual" {
            $d = Get-AndroidCarpetaTraidos
            $d | Should Match '\\CriisDevKit-Android$'
            $d.StartsWith($DevKitRoot, [StringComparison]::OrdinalIgnoreCase) | Should Be $false
            (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidPull.ps1') -Raw) |
                Should Match '\$destino = if \(\[string\]::IsNullOrWhiteSpace\(\$Local\)\) \{ Get-AndroidCarpetaTraidos \}'
        }
        It "la Descargas del registro (puede estar en otro disco)" {
            Mock Get-ItemProperty { [PSCustomObject]@{ '{374DE290-123F-4565-9164-39C4925E467B}' = 'D:\Bajadas' } }
            Get-AndroidCarpetaTraidos | Should Be 'D:\Bajadas\CriisDevKit-Android'
        }
    }
    Context "lo que se trae del telefono, sin la Descargas en el registro" {
        Mock Get-ItemProperty { throw 'sin la clave' }
        It "la del perfil" {
            Get-AndroidCarpetaTraidos | Should Be (Join-Path $env:USERPROFILE 'Downloads\CriisDevKit-Android')
        }
    }

    It "screenrecord: recorta a 180 s (y minimo 1), y graba al archivo del telefono" {
        $a = Get-AndroidScreenrecordArgs -DevicePath '/sdcard/x.mp4' -Segundos 20
        $a -join ' ' | Should Be 'shell screenrecord --time-limit 20 --bit-rate 4000000 /sdcard/x.mp4'
        # Pasado de 180: se queda en 180.
        ((Get-AndroidScreenrecordArgs -DevicePath '/sdcard/x.mp4' -Segundos 999) -join ' ') | Should Match '--time-limit 180(\s|$)'
        # Cero o menos: minimo 1.
        ((Get-AndroidScreenrecordArgs -DevicePath '/sdcard/x.mp4' -Segundos 0) -join ' ') | Should Match '--time-limit 1(\s|$)'
    }

    It "la tarea de pruebas es la variante debug (la rapida), y con -Sabor la de ese sabor" {
        Get-AndroidTestTask | Should BeExactly 'testDebugUnitTest'
        Get-AndroidTestTask -Sabor 'dev' | Should BeExactly 'testDevDebugUnitTest'
    }

    It "resumen de pruebas: suma por testsuite y lista los que fallan (failure o error)" {
        $xml1 = '<testsuite name="com.x.AddTest" tests="3" skipped="1" failures="1" errors="0"><testcase name="suma" classname="com.x.AddTest"/><testcase name="resta" classname="com.x.AddTest"><failure message="esperaba 2">traza</failure></testcase><testcase name="salta" classname="com.x.AddTest"><skipped/></testcase></testsuite>'
        $xml2 = '<testsuite name="com.x.MulTest" tests="2" skipped="0" failures="0" errors="1"><testcase name="ok" classname="com.x.MulTest"/><testcase name="boom" classname="com.x.MulTest"><error message="NPE">traza</error></testcase></testsuite>'
        $s = Get-AndroidTestSummary -Xml @($xml1, $xml2)
        $s.Total | Should Be 5
        $s.Fallos | Should Be 1
        $s.Errores | Should Be 1
        $s.Saltados | Should Be 1
        (@($s.Fallidos) -join ',') | Should Be 'com.x.AddTest.resta,com.x.MulTest.boom'
        # Sin resultados: todo a cero, sin reventar.
        (Get-AndroidTestSummary -Xml @()).Total | Should Be 0
        (Get-AndroidTestSummary -Xml @('')).Fallidos.Count | Should Be 0
    }

    It "del config.ini de un telefono saca RAM, pantalla e imagen" {
        $cfg = "AvdId=kit-api26`r`nimage.sysdir.1=system-images\android-26\default\x86_64\`r`nhw.ramSize=1536`r`nhw.lcd.width=720`r`nhw.lcd.height=1280`r`n"
        $i = ConvertFrom-AvdConfig -Texto $cfg
        $i.Ram | Should Be 1536
        $i.Ancho | Should Be 720
        $i.Alto | Should Be 1280
        $i.Imagen | Should Be 'system-images;android-26;default;x86_64'
        # El emulador reescribe el archivo como "clave = valor" con espacios.
        (ConvertFrom-AvdConfig -Texto "hw.ramSize = 2048`r`n").Ram | Should Be 2048
    }

    It "borrar un telefono quita su .ini y su carpeta .avd, y no revienta si no esta" {
        $h = Join-Path $RaizTmp ('avdh-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
        New-AndroidAvd -Nombre 'kit-api30' -AvdHome $h -ImagePath 'system-images;android-30;default;x86' | Out-Null
        (@(Get-AndroidAvds -AvdHome $h) -contains 'kit-api30') | Should Be $true
        Remove-AndroidAvd -Nombre 'kit-api30' -AvdHome $h | Should Be $true
        Test-Path -LiteralPath (Join-Path $h 'kit-api30.ini') | Should Be $false
        Test-Path -LiteralPath (Join-Path $h 'kit-api30.avd') | Should Be $false
        Remove-AndroidAvd -Nombre 'no-hay' -AvdHome $h | Should Be $false
    }

    # La lista reventaba en cuanto habia un telefono: $ram ERA el parametro -Ram
    # ([int]), y "1536 MB" no es un numero. Con el comando de verdad.
    It "la lista de telefonos (71) ensena cada uno con su RAM y su pantalla" {
        $lad = Join-Path $RaizTmp ('lad-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
        New-AndroidAvd -Nombre 'kit-api26' -AvdHome (Join-Path $lad 'CriisDevKit\android-avd') -ImagePath 'system-images;android-26;default;x86_64' -RamMb 1536 -Ancho 720 -Alto 1280 | Out-Null
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = $lad
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-AndroidPhones.ps1') 2>&1 | Out-String
        }
        finally { $env:LOCALAPPDATA = $antes }
        $LASTEXITCODE | Should Be 0
        $o | Should Match 'kit-api26'
        $o | Should Match 'RAM 1536 MB\s+pantalla 720x1280'
    }

    It "senala archivo:linea de los errores del compilador (Kotlin, javac, recursos)" {
        $salida = @(
            'e: file:///C:/proy/app/src/main/java/com/x/Main.kt:12:5 Unresolved reference: foo',
            'C:\proy\app\src\main\java\com\x\Otro.java:34: error: cannot find symbol',
            'C:\proy\app\src\main\res\layout\activity_main.xml:7:9: error: resource not found',
            'e: file:///C:/proy/app/src/main/java/com/x/Main.kt:12:5 Unresolved reference: foo'  # repetida
        ) -join "`r`n"
        $s = @(Get-GradleErrorLocations -Texto $salida)
        $s[0] | Should Be 'C:\proy\app\src\main\java\com\x\Main.kt:12'
        $s -contains 'C:\proy\app\src\main\java\com\x\Otro.java:34' | Should Be $true
        $s -contains 'C:\proy\app\src\main\res\layout\activity_main.xml:7' | Should Be $true
        $s.Count | Should Be 3   # la repetida no cuenta dos veces
    }

    It "sin errores con sitio, no devuelve nada; y respeta el tope -Max" {
        @(Get-GradleErrorLocations -Texto 'BUILD SUCCESSFUL in 3s').Count | Should Be 0
        $muchos = (1..8 | ForEach-Object { "C:\p\F$_.java:$_`: error: x" }) -join "`r`n"
        @(Get-GradleErrorLocations -Texto $muchos -Max 5).Count | Should Be 5
    }

    It "del build saca los avisos del compilador (deprecaciones), sin repetir ni colar lo demas" {
        $t = @(
            '> Task :app:compileDebugKotlin'
            "w: file:///app/src/Main.kt:10:5 'foo' is deprecated. Use bar."
            'warning: [deprecation] FooApi() in Bar has been deprecated'
            'Note: Some input files use or override a deprecated API.'
            'Deprecated Gradle features were used in this build, making it incompatible with Gradle 9.0.'
            'BUILD SUCCESSFUL in 12s'
            "w: file:///app/src/Main.kt:10:5 'foo' is deprecated. Use bar."
        ) -join "`r`n"
        $w = Get-GradleWarnings -Texto $t
        $w.Total | Should Be 4
        ($w.Lineas -join '|') | Should Match 'is deprecated'
        ($w.Lineas -join '|') | Should Match 'Deprecated Gradle features'
        ($w.Lineas -join '|') | Should Match 'use or override a deprecated'
        ($w.Lineas -join '|') | Should Not Match 'BUILD SUCCESSFUL'
        ($w.Lineas -join '|') | Should Not Match 'compileDebugKotlin'
        (Get-GradleWarnings -Texto "BUILD SUCCESSFUL in 3s").Total | Should Be 0
    }

    It "pidof: la app esta viva si su salida trae un PID" {
        Test-AndroidPidVivo -Salida '12345' | Should Be $true
        Test-AndroidPidVivo -Salida "12345 6789`r`n" | Should Be $true
        Test-AndroidPidVivo -Salida '' | Should Be $false
        Test-AndroidPidVivo -Salida '   ' | Should Be $false
    }

    It "el JDK para Gradle: el mas alto de 17 o mas, o el que se pida" {
        $WorkspaceRoot = Join-Path $RaizTmp 'ws-jdk'
        foreach ($v in '8', '17', '21') { New-Item -ItemType Directory -Path (Join-Path $WorkspaceRoot "Java\jdk-$v\bin") -Force | Out-Null; [IO.File]::WriteAllText((Join-Path $WorkspaceRoot "Java\jdk-$v\bin\java.exe"), '') }
        Split-Path -Leaf (Get-KitJdkForAndroid) | Should Be 'jdk-21'
        Split-Path -Leaf (Get-KitJdkForAndroid -Mayor 8) | Should Be 'jdk-8'
        Get-KitJdkForAndroid -Mayor 11 | Should BeNullOrEmpty
    }

    It "el estado del hipervisor se lee sin admin y sin fallar" {
        $h = Get-HypervisorPlatformState
        ($h.Activada -is [bool]) | Should Be $true
        ($h.Hipervisor -is [bool]) | Should Be $true
    }

    It "el entorno pone el SDK, los telefonos fuera de la carpeta de trabajo y el JDK" {
        $e = Get-AndroidEnvironment -Sdk 'C:\kit\Android\sdk' -Jdk 'C:\kit\Java\jdk-21'
        $e.Variables['ANDROID_HOME'] | Should Be 'C:\kit\Android\sdk'
        $e.Variables['JAVA_HOME'] | Should Be 'C:\kit\Java\jdk-21'
        $e.Variables['ANDROID_AVD_HOME'] | Should Match ([regex]::Escape($env:LOCALAPPDATA))
        ($e.Rutas -join ';') | Should Match 'platform-tools;C:\\kit\\Android\\sdk\\emulator'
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

Describe "Lo que pide cada version de AGP" {

    # Los valores salen de los JAR de AGP; aqui se comprueba que la tabla se
    # lee bien en sus bordes, que es donde se equivoca uno al escribirla.
    $casos = @(
        @{ Agp = '3.4.2';  BT = '28.0.3'; Jdk = 8 }
        @{ Agp = '4.1.3';  BT = '29.0.2'; Jdk = 8 }
        @{ Agp = '4.2.2';  BT = '30.0.2'; Jdk = 8 }
        @{ Agp = '7.0.4';  BT = '30.0.2'; Jdk = 11 }
        @{ Agp = '7.4.2';  BT = '30.0.3'; Jdk = 11 }
        @{ Agp = '8.0.2';  BT = '30.0.3'; Jdk = 17 }
        @{ Agp = '8.1.4';  BT = '33.0.1'; Jdk = 17 }
        @{ Agp = '8.7.3';  BT = '34.0.0'; Jdk = 17 }
        @{ Agp = '8.13.2'; BT = '35.0.0'; Jdk = 17 }
        @{ Agp = '9.5.1';  BT = '36.0.0'; Jdk = 17 }
    )
    foreach ($c in $casos) {
        It "AGP $($c.Agp): build-tools $($c.BT) y JDK $($c.Jdk)" {
            $r = Get-AgpRequirements -Agp $c.Agp
            "$($r.BuildTools) $($r.Jdk)" | Should Be "$($c.BT) $($c.Jdk)"
        }
    }

    It "antes de la 3.2 no se fija build-tools, y el JDK es el 8" {
        $r = Get-AgpRequirements -Agp '3.1.4'
        $r.BuildTools | Should BeNullOrEmpty
        $r.Jdk | Should Be 8
    }

    It "una version que no se entiende no pide nada" {
        Get-AgpRequirements -Agp 'libs.versions.agp' | Should BeNullOrEmpty
        Get-AgpRequirements -Agp '' | Should BeNullOrEmpty
    }

    It "las build-tools por defecto son las del AGP mas nuevo de la tabla" {
        $AndroidBuildToolsAgp | Should Be $AndroidAgpRequisitos[0].BuildTools
    }
}

Describe "android-shell.bat, ejecutado en cmd" {

    # Una ruta como las que rompen un .bat: espacios, &, parentesis y %.
    $base = Join-Path $RaizTmp 'Marks & Spencer (2) 100%'
    $java = Join-Path $base 'Java'
    foreach ($v in '8', '21') { New-Item -ItemType Directory -Path (Join-Path $java "jdk-$v\bin") -Force | Out-Null; [IO.File]::WriteAllText((Join-Path $java "jdk-$v\bin\java.exe"), '') }
    $shell = Write-AndroidShell -Sdk (Join-Path $base 'Android\sdk') -Jdk (Join-Path $java 'jdk-21') -OtrosJdk 8 -JavaRoot $java

    # Como en Shells.Tests: se copia a una ruta simple (lo que se prueba es lo
    # que hay DENTRO, no si cmd sabe invocar un archivo cuya ruta lleva & y %),
    # y se lee con expansion retardada, que no parte la linea por un &. El
    # "< nul" hace que el cmd /k del final se cierre en vez de esperar.
    $simple = Join-Path $RaizTmp 'run'
    New-Item -ItemType Directory -Path $simple -Force | Out-Null
    Copy-Item -LiteralPath $shell -Destination (Join-Path $simple 'android-shell.bat') -Force
    Copy-Item -LiteralPath (Join-Path (Split-Path -Parent $shell) 'android-java8-shell.bat') -Destination $simple -Force
    Set-Content -LiteralPath (Join-Path $simple 'runner.cmd') -Encoding ASCII -Value @(
        '@echo off', 'call "%~1" %2 < nul', 'setlocal enabledelayedexpansion', 'echo JH=[!JAVA_HOME!]', 'echo PATH=[!PATH!]')

    function Invoke-Shell {
        param([string]$Argumento, [string]$Bat = 'android-shell.bat')
        $a = @('/c', (Join-Path $simple 'runner.cmd'), (Join-Path $simple $Bat))
        if ($Argumento) { $a += $Argumento }
        # El cmd /k pinta su prompt antes de cerrarse, y la primera linea del
        # runner sale pegada detras: se corta lo de delante.
        return @(((Invoke-NativeCommand -FilePath 'cmd.exe' -Arguments $a -Quiet).Output -split "`r?`n") -replace '^.*?(?=JH=\[|PATH=\[)', '')
    }

    # Paso: no lo hacia, y con doble clic se abria y se cerraba al instante.
    It "termina en cmd /k, como las demas consolas: con doble clic se queda abierta" {
        @(Get-Content -LiteralPath $shell)[-1] | Should Be 'cmd /k'
    }

    # Un doble clic no pasa argumentos: para el JDK 8, su propia consola.
    It "android-java8-shell.bat es la misma con el JDK 8" {
        $o = Invoke-Shell -Bat 'android-java8-shell.bat'
        ($o | Where-Object { $_ -like 'JH=*' }) | Should Be "JH=[$java\jdk-8]"
        Get-AndroidShellJdks -Carpeta (Split-Path -Parent $shell) | Should Be 8
    }

    It "sin argumento, el JDK de siempre, y su bin en el PATH" {
        $o = Invoke-Shell
        ($o | Where-Object { $_ -like 'JH=*' }) | Should Be "JH=[$java\jdk-21]"
        ($o | Where-Object { $_ -like 'PATH=*' }) | Should Match ([regex]::Escape("$java\jdk-21\bin;"))
        ($o -join "`n") | Should Match 'JDK: jdk-21'
    }

    # Un proyecto con AGP de antes de la 7 corre Gradle con el 8.
    It "con 8, el jdk-8 del kit, tambien en el PATH" {
        $o = Invoke-Shell -Argumento '8'
        ($o | Where-Object { $_ -like 'JH=*' }) | Should Be "JH=[$java\jdk-8]"
        ($o | Where-Object { $_ -like 'PATH=*' }) | Should Match ([regex]::Escape("$java\jdk-8\bin;"))
    }

    It "con uno que no hay, lo dice y deja el de siempre" {
        $o = Invoke-Shell -Argumento '11'
        ($o | Where-Object { $_ -like 'JH=*' }) | Should Be "JH=[$java\jdk-21]"
        ($o -join "`n") | Should Match 'No hay JDK 11 del kit'
    }
}

Describe "Sin avisos del firewall" {

    # Lo que los hacia saltar, medido: el daemon de Gradle escuchando en todas
    # las direcciones, y adb buscando telefonos por mDNS. Sin daemon y con
    # ADB_MDNS=0, un java.exe y un adb.exe que el firewall no conocia no
    # abrieron nada hacia fuera (solo adb en 127.0.0.1).
    It "adb no busca telefonos por la red" {
        (Get-AndroidEnvironment -Sdk 'C:\sdk').Variables['ADB_MDNS'] | Should Be '0'
    }

    It "Gradle va sin daemon, y con el mismo -Xmx en las dos partes (si no, abre otra JVM)" {
        $AndroidGradleOpts | Should Match '-Dorg\.gradle\.daemon=false'
        $cliente = [regex]::Match($AndroidGradleOpts, '(?:^|\s)-Xmx(\d+\w)').Groups[1].Value
        $build = [regex]::Match($AndroidGradleOpts, 'org\.gradle\.jvmargs=-Xmx(\d+\w)').Groups[1].Value
        $cliente | Should Not BeNullOrEmpty
        $cliente | Should Be $build
    }

    It "la consola lo lleva tal cual, sin anadirle otro GRADLE_OPTS que lo descuadre" {
        $s = Write-AndroidShell -Sdk (Join-Path $RaizTmp 'fw\Android\sdk') -Jdk 'C:\jdk' -JavaRoot (Join-Path $RaizTmp 'fw\Java')
        (Get-Content -LiteralPath $s) -contains "set `"GRADLE_OPTS=$AndroidGradleOpts`"" | Should Be $true
    }
}

Describe "La salida de Gradle, sin el ruido de los proyectos antiguos" {

    # Tal cual lo escribe AGP 3.4 con el SDK de ahora (recortado).
    $ruidoso = @(
        '> Configure project :app'
        'Mapping new ns http://schemas.android.com/sdk/android/repo/repository2/03 to old ns http://schemas.android.com/sdk/android/repo/repository2/01'
        "cvc-complex-type.2.4.a: Se ha encontrado contenido no valido a partir del elemento 'base-extension'. Se esperaba uno de '{layoutlib}'.:"
        "org.xml.sax.SAXParseException; lineNumber: 153; columnNumber: 23; cvc-complex-type.2.4.a: Se ha encontrado contenido no valido a partir del elemento 'base-extension'."
        '        at com.sun.org.apache.xerces.internal.util.ErrorHandlerWrapper.createSAXParseException(ErrorHandlerWrapper.java:204)'
        '        at java.lang.Thread.run(Thread.java:750)'
        ''
        'elemento inesperado (URI:"", local:"base-extension"). Los elementos esperados son <{}codename>,<{}layoutlib>,<{}api-level>'
        ''
        '> Task :app:compileDebugJavaWithJavac'
        'BUILD SUCCESSFUL in 4m 18s'
    )

    function Filtrar([string[]]$Lineas) {
        $e = @{ EnTraza = $false; Avisado = $false }
        return @($Lineas | ForEach-Object { Select-GradleLine -Linea $_ -Estado $e } | Where-Object { $null -ne $_ })
    }

    It "se queda lo que importa, con un aviso de una linea en lugar de la traza" {
        $v = Filtrar $ruidoso
        $v -contains '> Configure project :app' | Should Be $true
        $v -contains '> Task :app:compileDebugJavaWithJavac' | Should Be $true
        $v -contains 'BUILD SUCCESSFUL in 4m 18s' | Should Be $true
        @($v | Where-Object { $_ -match 'base-extension|Mapping new ns|^\s+at ' }).Count | Should Be 0
        @($v | Where-Object { $_ -match 'No afecta' }).Count | Should Be 1
    }

    # Lo que no se puede perder: si el build falla de verdad, su traza.
    It "la traza de un error de verdad se ensena entera" {
        $v = Filtrar @('* What went wrong:', 'java.lang.RuntimeException: algo de verdad', '        at com.ejemplo.Clase.metodo(Clase.java:10)', 'BUILD FAILED in 3s')
        $v -contains '        at com.ejemplo.Clase.metodo(Clase.java:10)' | Should Be $true
        @($v | Where-Object { $_ -match 'No afecta' }).Count | Should Be 0
        $v.Count | Should Be 4
    }
}

Describe "La red de la empresa abre el HTTPS" {

    # Tal cual salio en el primer equipo del trabajo: el wrapper de Gradle,
    # con el JDK 8 del kit, no podia ni bajar Gradle.
    $pkix = @(
        'Downloading https://services.gradle.org/distributions/gradle-5.1.1-all.zip'
        'Exception in thread "main" javax.net.ssl.SSLHandshakeException: PKIX path building failed: sun.security.provider.certpath.SunCertPathBuilderException: unable to find valid certification path to requested target'
        '        at sun.security.ssl.Alert.createSSLException(Alert.java:131)'
        '        at org.gradle.wrapper.GradleWrapperMain.main(GradleWrapperMain.java:61)'
        'Caused by: sun.security.validator.ValidatorException: PKIX path building failed: sun.security.provider.certpath.SunCertPathBuilderException: unable to find valid certification path to requested target'
        '        at sun.security.validator.PKIXValidator.doBuild(PKIXValidator.java:456)'
        '        ... 23 more'
        'Caused by: sun.security.provider.certpath.SunCertPathBuilderException: unable to find valid certification path to requested target'
        '        ... 29 more'
    )

    It "se reconoce, y la traza se queda en una linea" {
        $e = @{ EnTraza = $false; Avisado = $false; Certificado = $false }
        $v = @($pkix | ForEach-Object { Select-GradleLine -Linea $_ -Estado $e } | Where-Object { $null -ne $_ })
        $e.Certificado | Should Be $true
        $v.Count | Should Be 2
        $v[0] | Should Match 'Downloading'
        $v[1] | Should Match 'certificado de la empresa'
    }

    It "Invoke-AndroidBuild lo devuelve, para que Start-AndroidApp lo arregle y reintente" {
        $p = Join-Path $RaizTmp 'pkix-proy'
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $p 'gradlew.bat'), "@echo off`r`necho $($pkix[1])`r`nexit /b 1`r`n")
        Mock Write-Host { }
        $r = Invoke-AndroidBuild -Proyecto $p -Jdk 'C:\no-hace-falta' -Sdk 'C:\no-hace-falta'
        $r.Ok | Should Be $false
        $r.Certificado | Should Be $true
    }

    Context "poner la CA de la empresa en el JDK" {

        $CorpCaFile = Join-Path $RaizTmp 'ca\corp-ca.cer'
        $CorpCaPem = Join-Path $RaizTmp 'ca\corp-ca.pem'
        $raiz = @(Get-ChildItem Cert:\LocalMachine\Root | Where-Object { $_.RawData.Length -gt 0 })[0]
        Mock Import-JdkCertificate { [PSCustomObject]@{ Ok = $true; Salida = @() } }
        Mock Sync-JdkCertificates { @() }

        It "sin interceptacion no toca nada" {
            Mock Find-CorpCa { [PSCustomObject]@{ Interceptado = $false; Motivo = 'las raices son publicas'; Cert = $null } }
            (Sync-AndroidCorpCa -Jdk 'C:\jdk').Estado | Should Be 'sin-interceptacion'
            Test-Path -LiteralPath $CorpCaFile | Should Be $false
            Assert-MockCalled Import-JdkCertificate -Times 0 -Scope It
        }

        # Los sitios de Gradle y no otros: la empresa puede no abrir algunos.
        It "con interceptacion la guarda, la pone en el JDK, mirando los sitios de Gradle" {
            Mock Find-CorpCa { [PSCustomObject]@{ Interceptado = $true; Motivo = 'llega firmado por una raiz que Java no conoce'; Cert = $raiz; Subject = $raiz.Subject } }
            (Sync-AndroidCorpCa -Jdk 'C:\jdk').Estado | Should Be 'puesta'
            Test-Path -LiteralPath $CorpCaFile | Should Be $true
            Assert-MockCalled Find-CorpCa -Times 1 -Scope It -ParameterFilter { $Hosts -contains 'services.gradle.org' }
            Assert-MockCalled Import-JdkCertificate -Times 1 -Scope It -ParameterFilter { $JdkPath -eq 'C:\jdk' }
        }

        # Contra el JDK que falla, no contra el mas nuevo del kit: el del
        # proyecto puede ser un 8 que ya no trae raices que los nuevos si.
        It "compara con el JDK del proyecto" {
            Remove-Item -LiteralPath $CorpCaFile -Force -ErrorAction SilentlyContinue
            Mock Find-CorpCa { [PSCustomObject]@{ Interceptado = $false; Motivo = 'x'; Cert = $null } }
            Sync-AndroidCorpCa -Jdk 'C:\jdk8' | Out-Null
            Assert-MockCalled Find-CorpCa -Times 1 -Scope It -ParameterFilter { $JdkPath -eq 'C:\jdk8' }
        }

        # Paso en el primer equipo del trabajo: se puso el certificado del
        # sitio (CN=gradle.org) y se volvio a compilar para nada.
        $cadena = New-CadenaDePrueba

        It "si solo se ve el certificado del sitio, no pone nada" {
            Remove-Item -LiteralPath $CorpCaFile -Force -ErrorAction SilentlyContinue
            Mock Find-CorpCa { [PSCustomObject]@{ Interceptado = $true; Motivo = 'no se ve la CA que lo firma'; Cert = $null } }
            $r = Sync-AndroidCorpCa -Jdk 'C:\jdk'
            $r.Estado | Should Be 'no-se-pudo'
            $r.Detalle | Should Match 'no se ve la CA'
            Test-Path -LiteralPath $CorpCaFile | Should Be $false
            Assert-MockCalled Import-JdkCertificate -Times 0 -Scope It
        }

        It "con -Certificado de un sitio, se niega: hace falta el raiz" {
            $f = Join-Path $RaizTmp 'sitio.cer'
            [IO.File]::WriteAllBytes($f, $cadena.Sitio.Export([System.Security.Cryptography.X509Certificates.X509ContentType]::Cert))
            Mock Find-CorpCa { throw 'no deberia buscar' }
            $r = Sync-AndroidCorpCa -Jdk 'C:\jdk' -Certificado $f
            $r.Estado | Should Be 'no-se-pudo'
            $r.Detalle | Should Match 'RAIZ'
            Assert-MockCalled Import-JdkCertificate -Times 0 -Scope It
        }

        # Es lo que quedo guardado en ese equipo: la siguiente vez tiene que
        # buscar la buena, no reponer la mala en cada JDK.
        It "una guardada que no es de una CA se ignora y se busca otra vez" {
            New-Item -ItemType Directory -Path (Split-Path -Parent $CorpCaFile) -Force | Out-Null
            [IO.File]::WriteAllBytes($CorpCaFile, $cadena.Sitio.Export([System.Security.Cryptography.X509Certificates.X509ContentType]::Cert))
            Mock Get-JdkTrustedAliases { @('otra') }
            Mock Find-CorpCa { [PSCustomObject]@{ Interceptado = $true; Motivo = 'raiz que Java no conoce'; Cert = $cadena.Raiz; Subject = $cadena.Raiz.Subject } }
            (Sync-AndroidCorpCa -Jdk 'C:\jdk').Estado | Should Be 'puesta'
            Assert-MockCalled Find-CorpCa -Times 1 -Scope It
            (New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($CorpCaFile)).Thumbprint | Should Be $cadena.Raiz.Thumbprint
        }

        It "si ya hay una guardada y este JDK no la tiene, la pone sin volver a buscar" {
            Mock Get-JdkTrustedAliases { @('otra') }
            Mock Find-CorpCa { throw 'no deberia buscar' }
            (Sync-AndroidCorpCa -Jdk 'C:\jdk8').Estado | Should Be 'puesta'
            Assert-MockCalled Find-CorpCa -Times 0 -Scope It
        }

        It "con -Certificado, el que se le da" {
            $f = Join-Path $RaizTmp 'empresa.cer'
            [IO.File]::WriteAllBytes($f, $raiz.Export([System.Security.Cryptography.X509Certificates.X509ContentType]::Cert))
            Mock Find-CorpCa { throw 'no deberia buscar' }
            $r = Sync-AndroidCorpCa -Jdk 'C:\jdk' -Certificado $f
            $r.Estado | Should Be 'puesta'
            $r.Detalle | Should Match 'se indico'
        }
    }
}

Describe "Start-AndroidApp: que falta y donde quedo la app" {

    $AndroidRoot = Join-Path $RaizTmp 'app-plan'
    $sdk = Join-Path $AndroidRoot 'sdk'
    $AndroidAvdHome = Join-Path $RaizTmp 'app-plan-avd'
    $WorkspaceRoot = Join-Path $RaizTmp 'app-plan-ws'
    New-Item -ItemType Directory -Path (Join-Path $WorkspaceRoot 'Java\jdk-8\bin') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $WorkspaceRoot 'Java\jdk-8\bin\java.exe'), '')
    function Instalado2 { param([string]$Path)
        $c = Get-AndroidPackageFolder -Sdk $sdk -Path $Path
        New-Item -ItemType Directory -Path $c -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $c 'package.xml'), "<ns2:repository xmlns:ns2=`"x`"><localPackage path=`"$Path`"><revision><major>1</major></revision></localPackage></ns2:repository>")
    }
    $viejo = [PSCustomObject]@{ Agp = '3.4.2'; CompileSdk = '28'; MinSdk = '21'; BuildTools = $null; Fuente = 'app\build.gradle' }

    It "un proyecto de AGP 3.4 en un equipo vacio: falta todo, y se pide con el JDK 8" {
        $p = Get-AndroidAppPlan -Info $viejo -Api '26' -Sdk $sdk
        $p.JdkMayor | Should Be 8
        $p.BuildTools | Should Be '28.0.3'
        ($p.Faltan -join '|') | Should Match 'platform-tools.*android-28.*28\.0\.3.*emulador.*API 26.*kit-api26'
        $p.SetupArgs['Jdk'] | Should Be 8
        $p.SetupArgs['Plataforma'] | Should Be '28'
        $p.SetupArgs['Api'] | Should Be '26'
        $p.SetupArgs['Emulador'] | Should Be $true
    }

    # La segunda vez no hay que instalar nada, ni leer el indice de Google.
    It "con todo puesto no falta nada" {
        foreach ($x in 'platform-tools', 'platforms;android-28', 'build-tools;28.0.3', 'emulator', 'system-images;android-26;default;x86_64') { Instalado2 $x }
        New-AndroidAvd -Nombre 'kit-api26' -AvdHome $AndroidAvdHome -ImagePath 'system-images;android-26;default;x86_64' | Out-Null
        $p = Get-AndroidAppPlan -Info $viejo -Api '26' -Sdk $sdk
        $p.Faltan.Count | Should Be 0
        Split-Path -Leaf $p.Jdk | Should Be 'jdk-8'
    }

    It "para solo compilar, el telefono no hace falta" {
        $p = Get-AndroidAppPlan -Info $viejo -Api '30' -SoloCompilar -Sdk $sdk
        $p.Faltan.Count | Should Be 0
        $p.SetupArgs.ContainsKey('Emulador') | Should Be $false
    }

    It "la app es la APK mas reciente del modulo, nunca la de las pruebas" {
        $mod = Join-Path $RaizTmp 'proy\app\build\outputs\apk'
        foreach ($f in 'debug\vieja.apk', 'debug\app-debug.apk', 'androidTest\debug\pruebas.apk') { New-Item -ItemType Directory -Path (Split-Path (Join-Path $mod $f)) -Force | Out-Null; [IO.File]::WriteAllText((Join-Path $mod $f), 'x') }
        (Get-Item (Join-Path $mod 'debug\vieja.apk')).LastWriteTime = (Get-Date).AddYears(-5)
        (Get-Item (Join-Path $mod 'androidTest\debug\pruebas.apk')).LastWriteTime = (Get-Date).AddMinutes(5)
        (Get-AndroidBuiltApk -Proyecto (Join-Path $RaizTmp 'proy') -Modulo 'app').Name | Should Be 'app-debug.apk'
    }

    # Con -Release, la APK esta en apk\release\: el mismo buscador la encuentra.
    It "tambien encuentra la APK de release (la mas reciente)" {
        $mod = Join-Path $RaizTmp 'proy-rel\app\build\outputs\apk'
        New-Item -ItemType Directory -Path (Join-Path $mod 'release') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $mod 'release\app-release-unsigned.apk'), 'x')
        (Get-AndroidBuiltApk -Proyecto (Join-Path $RaizTmp 'proy-rel') -Modulo 'app').Name | Should Be 'app-release-unsigned.apk'
    }

    # Paso: tras firmar la release (73) y volver a la 60 sin cambios, Gradle no
    # reescribe la de depuracion, la mas reciente era la firmada y la 60 la
    # instalaba en vez de la de depuracion.
    It "con -Tipo, la que compilo Gradle de ese tipo aunque haya otra mas nueva, y nunca la firmada por el kit" {
        $mod = Join-Path $RaizTmp 'proy-tipo\app\build\outputs\apk'
        $hace = @{ 'debug\app-debug.apk' = -30; 'release\app-release-unsigned.apk' = -10; 'release\app-release-signed.apk' = -9 }
        foreach ($f in $hace.Keys) {
            New-Item -ItemType Directory -Path (Split-Path (Join-Path $mod $f)) -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $mod $f), 'x'); (Get-Item (Join-Path $mod $f)).LastWriteTime = (Get-Date).AddMinutes($hace[$f])
        }
        $p = Join-Path $RaizTmp 'proy-tipo'
        "$((Get-AndroidBuiltApk -Proyecto $p -Modulo 'app' -Tipo debug).Name)|$((Get-AndroidBuiltApk -Proyecto $p -Modulo 'app' -Tipo release).Name)|$((Get-AndroidBuiltApk -Proyecto $p -Modulo 'app').Name)" |
            Should Be 'app-debug.apk|app-release-unsigned.apk|app-release-signed.apk'
    }

    It "con -Tipo, tambien con sabores (apk\<sabor>\debug, aunque su nombre sea otro) y en los proyectos de AGP 2 (todas en apk\, por el nombre)" {
        $sab = Join-Path $RaizTmp 'proy-sabor\app\build\outputs\apk'
        # Un nombre propio (outputFileName en el build.gradle): se reconoce por su carpeta.
        foreach ($f in 'dev\debug\tienda-1.2.apk', 'dev\release\app-dev-release-unsigned.apk') { New-Item -ItemType Directory -Path (Split-Path (Join-Path $sab $f)) -Force | Out-Null; [IO.File]::WriteAllText((Join-Path $sab $f), 'x') }
        (Get-Item (Join-Path $sab 'dev\debug\tienda-1.2.apk')).LastWriteTime = (Get-Date).AddMinutes(-5)
        (Get-AndroidBuiltApk -Proyecto (Join-Path $RaizTmp 'proy-sabor') -Modulo 'app' -Tipo debug).Name | Should Be 'tienda-1.2.apk'
        $agp2 = Join-Path $RaizTmp 'proy-agp2\app\build\outputs\apk'
        New-Item -ItemType Directory -Path $agp2 -Force | Out-Null
        foreach ($f in 'app-debug.apk', 'app-release-unsigned.apk') { [IO.File]::WriteAllText((Join-Path $agp2 $f), 'x') }
        (Get-Item (Join-Path $agp2 'app-debug.apk')).LastWriteTime = (Get-Date).AddMinutes(-5)
        "$((Get-AndroidBuiltApk -Proyecto (Join-Path $RaizTmp 'proy-agp2') -Modulo 'app' -Tipo debug).Name)|$((Get-AndroidBuiltApk -Proyecto (Join-Path $RaizTmp 'proy-agp2') -Modulo 'app' -Tipo release).Name)" |
            Should Be 'app-debug.apk|app-release-unsigned.apk'
    }

    It "con -Sabor, la de ese sabor aunque la de otro sea mas nueva (y en los de AGP 2, por el nombre)" {
        $sab = Join-Path $RaizTmp 'proy-dos-sabores\app\build\outputs\apk'
        $hace = @{ 'dev\debug\app-dev-debug.apk' = -10; 'prod\debug\app-prod-debug.apk' = -1; 'dev\release\app-dev-release-unsigned.apk' = -2 }
        foreach ($f in $hace.Keys) {
            New-Item -ItemType Directory -Path (Split-Path (Join-Path $sab $f)) -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $sab $f), 'x'); (Get-Item (Join-Path $sab $f)).LastWriteTime = (Get-Date).AddMinutes($hace[$f])
        }
        $p = Join-Path $RaizTmp 'proy-dos-sabores'
        "$((Get-AndroidBuiltApk -Proyecto $p -Modulo 'app' -Tipo debug -Sabor dev).Name)|$((Get-AndroidBuiltApk -Proyecto $p -Modulo 'app' -Tipo debug -Sabor prod).Name)|$((Get-AndroidBuiltApk -Proyecto $p -Modulo 'app' -Tipo debug).Name)|$((Get-AndroidBuiltApk -Proyecto $p -Modulo 'app' -Sabor dev).Name)" |
            Should Be 'app-dev-debug.apk|app-prod-debug.apk|app-prod-debug.apk|app-dev-release-unsigned.apk'
        $agp2 = Join-Path $RaizTmp 'proy-agp2-sabores\app\build\outputs\apk'
        New-Item -ItemType Directory -Path $agp2 -Force | Out-Null
        foreach ($f in 'app-dev-debug.apk', 'app-prod-debug.apk') { [IO.File]::WriteAllText((Join-Path $agp2 $f), 'x') }
        (Get-Item (Join-Path $agp2 'app-dev-debug.apk')).LastWriteTime = (Get-Date).AddMinutes(-5)
        (Get-AndroidBuiltApk -Proyecto (Join-Path $RaizTmp 'proy-agp2-sabores') -Modulo 'app' -Tipo debug -Sabor dev).Name | Should Be 'app-dev-debug.apk'
    }

    It "la 60 instala la del tipo que compilo: la de depuracion, o la release con -Release, del sabor elegido" {
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidApp.ps1') -Raw) |
            Should Match "\`$apkHecha = Get-AndroidBuiltApk -Proyecto \`$Path -Modulo \`$modulo -Tipo \`$\(if \(\`$Release\) \{ 'release' \} else \{ 'debug' \}\) -Sabor \`$sabor"
    }

    # No hay prueba de la 60 de principio a fin (necesita el JDK y Gradle de
    # verdad): se mira que use el sabor en cada paso.
    It "la 60 compila, prueba y depura solo el sabor elegido, y se acuerda de el" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidApp.ps1') -Raw
        $t | Should Match '\$elSabor = Resolve-AndroidSabor -Info \$info -Pedido \$Variante -Ultima \(Get-AndroidUltimaVariante -Proyecto \$Path\)'
        $t | Should Match '\$tarea = if \(\$Pruebas\) \{ Get-AndroidTestTask -Sabor \$sabor \} else \{ Get-AndroidBuildTask -Release:\$Release -Modulo \$modulo -Sabor \$sabor \}'
        $t | Should Match 'Get-AndroidClasspathCached [^\r\n]*-Variante \(Get-AndroidVariante -Sabor \$sabor\)'
        # Tras compilar bien y tras las pruebas.
        @([regex]::Matches($t, 'if \(\$sabor\) \{ Set-AndroidUltimaVariante -Proyecto \$Path -Sabor \$sabor \}')).Count | Should Be 2
        # Los resultados y el informe, de la tarea que se ejecuto.
        $t | Should Match "Join-Path \`$modulo `"build\\reports\\tests\\\`$tarea\\index\.html`""
        $t | Should Match '\$resultados = Join-Path \$resultados \$tarea'
    }

    It "Resolve-AndroidSabor: el pedido (sin mirar mayusculas), el de la ultima vez o el de por defecto" {
        $info = [PSCustomObject]@{ Sabores = @('dev', 'prod', 'qa'); SaborPorDefecto = 'prod' }
        (Resolve-AndroidSabor -Info $info -Pedido 'QA').Sabor | Should BeExactly 'qa'
        (Resolve-AndroidSabor -Info $info -Pedido 'dev' -Ultima 'qa').Sabor | Should BeExactly 'dev'
        (Resolve-AndroidSabor -Info $info -Ultima 'dev').Sabor | Should BeExactly 'dev'
        (Resolve-AndroidSabor -Info $info).Sabor | Should BeExactly 'prod'
        # Uno de la ultima vez que ya no esta en el build.gradle: el de por defecto.
        (Resolve-AndroidSabor -Info $info -Ultima 'viejo').Sabor | Should BeExactly 'prod'
        (Resolve-AndroidSabor -Info ([PSCustomObject]@{ Sabores = @('dev', 'prod'); SaborPorDefecto = $null })).Sabor | Should BeExactly 'dev'
        $mal = Resolve-AndroidSabor -Info $info -Pedido 'stage'
        "$($mal.Sabor)|$($mal.Error)" | Should Be "|El proyecto no tiene la variante 'stage': tiene dev, prod, qa."
    }

    It "Resolve-AndroidSabor sin sabores: ninguno, salvo uno pedido (puede que el kit no sepa leerlos)" {
        $sin = [PSCustomObject]@{ Sabores = @(); SaborPorDefecto = $null }
        (Resolve-AndroidSabor -Info $sin -Ultima 'dev').Sabor | Should BeNullOrEmpty
        (Resolve-AndroidSabor -Info $sin -Pedido ' dev ').Sabor | Should BeExactly 'dev'
        (Resolve-AndroidSabor -Info $sin -Pedido 'dev').Error | Should BeNullOrEmpty
    }

    It "se acuerda del proyecto, y olvida uno que ya no existe" {
        $f = Join-Path $RaizTmp 'ultimo.txt'
        Set-AndroidLastProject -Ruta $RaizTmp -Archivo $f
        Get-AndroidLastProject -Archivo $f | Should Be $RaizTmp
        Set-AndroidLastProject -Ruta (Join-Path $RaizTmp 'no-existe') -Archivo $f
        Get-AndroidLastProject -Archivo $f | Should BeNullOrEmpty
    }

    It "se acuerda del sabor del ultimo proyecto, y no lo da para otro" {
        $f = Join-Path $RaizTmp 'variante.txt'
        Set-AndroidUltimaVariante -Proyecto 'C:\proyectos\app\' -Sabor 'prod' -Archivo $f
        Get-AndroidUltimaVariante -Proyecto 'c:\proyectos\app' -Archivo $f | Should Be 'prod'
        Get-AndroidUltimaVariante -Proyecto 'C:\proyectos\otra' -Archivo $f | Should BeNullOrEmpty
        Get-AndroidUltimaVariante -Proyecto 'C:\proyectos\app' -Archivo (Join-Path $RaizTmp 'no-hay.txt') | Should BeNullOrEmpty
    }
}

Describe "El registro de la app" {

    # Tal cual las escribe "adb logcat -v threadtime" en Android 8.
    It "una linea del registro, por partes" {
        $l = ConvertFrom-LogcatLine -Linea '11-19 05:05:17.532  1976  1976 E AndroidRuntime: FATAL EXCEPTION: main'
        "$($l.Hora)|$($l.Pid)|$($l.Nivel)|$($l.Etiqueta)|$($l.Mensaje)" | Should Be '05:05:17|1976|E|AndroidRuntime|FATAL EXCEPTION: main'
    }

    It "con etiquetas raras y dos puntos en el mensaje" {
        $l = ConvertFrom-LogcatLine -Linea '11-19 06:36:01.004  3263  3290 D Mi App : url: http://servidor:8080/x'
        $l.Etiqueta | Should Be 'Mi App'
        $l.Mensaje | Should Be 'url: http://servidor:8080/x'
    }

    It "lo que no es una linea de registro se descarta" {
        ConvertFrom-LogcatLine -Linea '--------- beginning of main' | Should BeNullOrEmpty
        ConvertFrom-LogcatLine -Linea '' | Should BeNullOrEmpty
    }

    # Asi la sigue aunque se cierre y se abra: cambia de proceso, y logcat
    # --pid solo sirve para uno.
    It "se entera de cuando la app arranca y muere, en Android 8 y en los de ahora" {
        $a = Get-LogcatAppProcess -Mensaje 'Start proc 3263:com.empresa.app/u0a80 for activity com.empresa.app/.Main' -Paquete 'com.empresa.app'
        "$($a.Evento) $($a.Pid)" | Should Be 'arranca 3263'
        $b = Get-LogcatAppProcess -Mensaje 'Start proc 4410:com.empresa.app/u0a80 for pre-top-activity {com.empresa.app/com.empresa.app.Main}' -Paquete 'com.empresa.app'
        "$($b.Evento) $($b.Pid)" | Should Be 'arranca 4410'
        $c = Get-LogcatAppProcess -Mensaje 'Process com.empresa.app (pid 3263) has died: fore TOP' -Paquete 'com.empresa.app'
        "$($c.Evento) $($c.Pid)" | Should Be 'muere 3263'
    }

    # Paso: al forzar el cierre, Android 8 no dice "has died" sino esto, y el
    # registro no avisaba de que la app se habia cerrado.
    It "tambien cuando la cierran (Forzar detencion o el sistema)" {
        $d = Get-LogcatAppProcess -Mensaje 'Killing 3404:com.empresa.app/u0a65 (adj 0): stop com.empresa.app' -Paquete 'com.empresa.app'
        "$($d.Evento) $($d.Pid)" | Should Be 'muere 3404'
    }

    It "cuentan sus subprocesos, pero no otra app que empiece igual" {
        (Get-LogcatAppProcess -Mensaje 'Start proc 5000:com.empresa.app:sync/u0a80 for service' -Paquete 'com.empresa.app').Pid | Should Be 5000
        Get-LogcatAppProcess -Mensaje 'Start proc 5001:com.empresa.appotra/u0a81 for activity' -Paquete 'com.empresa.app' | Should BeNullOrEmpty
        Get-LogcatAppProcess -Mensaje 'Displayed com.empresa.app/.Main: +480ms' -Paquete 'com.empresa.app' | Should BeNullOrEmpty
    }
}

Describe "VS Code: que entienda el proyecto y lo depure" {

    # La lista de lo que usa el plugin de Android, como la escribe la tarea del
    # script de inicio. Solo cuenta lo que existe: el proyecto de 2019 no tiene
    # carpetas de aidl ni de renderscript, y enlazarlas daria error.
    $cpDir = Join-Path $RaizTmp 'clases'
    $srcDir = Join-Path $cpDir 'app\src\main\java'
    $genDir = Join-Path $cpDir 'app\build\generated\source\r'
    $jar1 = Join-Path $cpDir 'android.jar'
    $jar2 = Join-Path $cpDir 'classes.jar'
    New-Item -ItemType Directory -Path $srcDir, $genDir -Force | Out-Null
    foreach ($j in $jar1, $jar2) { [IO.File]::WriteAllText($j, 'x') }

    It "ConvertFrom-AndroidClasspath: lo que existe, sin repetir y en orden" {
        $r = ConvertFrom-AndroidClasspath -Lineas @(
            'Mapping new ns http://schemas.android.com/sdk/android/repo/repository2/03 to old ns 01',
            "KIT-JAR $jar1", "KIT-JAR $jar2", "KIT-JAR $jar1", "KIT-JAR $(Join-Path $cpDir 'no-existe.jar')",
            "KIT-SRC $srcDir", "KIT-SRC $(Join-Path $cpDir 'aidl')", "KIT-SRC $genDir",
            'KIT-JAVA 1.8')
        $r.Jars -join '|' | Should Be "$jar1|$jar2"
        $r.Fuentes -join '|' | Should Be "$srcDir|$genDir"
        $r.Java | Should Be '1.8'
        $r.Error | Should BeNullOrEmpty
    }

    # Un gradlew.bat de mentira que escribe lo que escribiria la tarea, y guarda
    # con que argumentos se le llamo.
    $proy = Join-Path $RaizTmp 'cp-proy'
    New-Item -ItemType Directory -Path $proy -Force | Out-Null
    $args_ = Join-Path $RaizTmp 'cp-args.txt'

    It "Get-AndroidClasspath: le pasa a Gradle su script de inicio y la tarea del modulo, y lee la respuesta" {
        [IO.File]::WriteAllText((Join-Path $proy 'gradlew.bat'), "@echo off`r`necho %*> `"$args_`"`r`nif exist `"%3`" echo init-existe>> `"$args_`"`r`necho KIT-JAR $jar1`r`necho KIT-SRC $srcDir`r`necho KIT-JAVA 1.8`r`nexit /b 0`r`n")
        $r = Get-AndroidClasspath -Proyecto $proy -Jdk 'C:\no-hace-falta' -Sdk 'C:\no-hace-falta' -Modulo 'app'
        $r.Ok | Should Be $true
        $r.Jars | Should Be $jar1
        $r.Fuentes | Should Be $srcDir
        $r.Java | Should Be '1.8'
        $llamada = [IO.File]::ReadAllText($args_)
        $llamada | Should Match '^-q -I \S+\.gradle :app:criisdevkitClasspath'
        $llamada | Should Match 'init-existe'
        # Y no se deja el script de inicio por ahi.
        $init = [regex]::Match($llamada, '-I (\S+\.gradle)').Groups[1].Value
        Test-Path -LiteralPath $init | Should Be $false
    }

    # Con un AGP sin la API de variantes de siempre, o un proyecto raro: Gradle
    # dice que no hay tal tarea. Se cuenta por que y no se rompe nada.
    It "Get-AndroidClasspath: si Gradle falla, Ok en falso y el motivo" {
        [IO.File]::WriteAllText((Join-Path $proy 'gradlew.bat'), "@echo off`r`necho Task 'criisdevkitClasspath' not found in project ':app'.`r`nexit /b 1`r`n")
        $r = Get-AndroidClasspath -Proyecto $proy -Jdk 'C:\no-hace-falta' -Sdk 'C:\no-hace-falta'
        $r.Ok | Should Be $false
        $r.Detalle | Should Match 'not found'
    }

    It "el script de inicio es Groovy que cualquier Gradle lee, y ASCII como el resto" {
        $AndroidClasspathScript | Should Match "tasks\.create\('criisdevkitClasspath'\)"
        $AndroidClasspathScript | Should Match 'applicationVariants'
        $AndroidClasspathScript | Should Not Match '[^\x00-\x7F]'
    }

    # Paso: buscaba siempre la variante debug, y con sabores se llama devDebug:
    # depurar (61) una app con sabores no sacaba la lista para VS Code.
    It "Get-AndroidClasspath -Variante: el script de inicio busca esa (devDebug) y, si no esta, dice cuales hay" {
        $copia = Join-Path $RaizTmp 'cp-init.gradle'
        [IO.File]::WriteAllText((Join-Path $proy 'gradlew.bat'), "@echo off`r`ntype `"%3`" > `"$copia`"`r`necho KIT-JAR $jar1`r`nexit /b 0`r`n")
        (Get-AndroidClasspath -Proyecto $proy -Jdk 'C:\no-hace-falta' -Sdk 'C:\no-hace-falta' -Variante 'devDebug').Ok | Should Be $true
        $t = [IO.File]::ReadAllText($copia)
        $t | Should Match "it\.name == 'devDebug'"
        $t | Should Match 'KIT-ERROR no hay variante devDebug \(hay: '
        $t | Should Not Match '__VARIANTE__'
        Get-AndroidClasspath -Proyecto $proy -Jdk 'C:\no-hace-falta' -Sdk 'C:\no-hace-falta' | Out-Null
        [IO.File]::ReadAllText($copia) | Should Match "it\.name == 'debug'"
    }

    It "Get-AndroidClasspath -Variante no deja meter nada en el script de Gradle" {
        { Get-AndroidClasspath -Proyecto $proy -Jdk 'C:\no-hace-falta' -Variante "dev' } ; println 'x" } | Should Throw
    }

    # Un proyecto con & en la ruta: va a XML y tiene que ir escapado.
    $raizP = Join-Path $RaizTmp 'P&R'
    $p1 = Join-Path $raizP 'mi-app'
    $ws = Join-Path $RaizTmp 'vscode'
    New-Item -ItemType Directory -Path (Join-Path $p1 'app\src\main\java'), (Join-Path $p1 'app\build\gen') -Force | Out-Null
    $fuentes = @((Join-Path $p1 'app\src\main\java'), (Join-Path $p1 'app\build\gen'))

    It "deja el proyecto sombra: enlaza cada carpeta de codigo y declara cada jar" {
        $r = Write-AndroidVsCodeWorkspace -Proyecto $p1 -Jdk 'C:\jdk-8' -Fuentes $fuentes -Jars @($jar1, $jar2) -Java '1.8' -Destino $ws
        $r.Fuentes | Should Be 2
        $r.Jars | Should Be 2
        $proj = [xml](Get-Content -LiteralPath (Join-Path $r.Sombra '.project') -Raw)
        $proj.projectDescription.name | Should Be 'mi-app (kit)'
        $proj.projectDescription.natures.nature | Should Be 'org.eclipse.jdt.core.javanature'
        $links = @($proj.projectDescription.linkedResources.link)
        @($links | ForEach-Object { $_.name }) -join '|' | Should Be 'app_src_main_java|app_build_gen'
        $links[0].location | Should Be (($fuentes[0]) -replace '\\', '/')
        $cp = [xml](Get-Content -LiteralPath (Join-Path $r.Sombra '.classpath') -Raw)
        @($cp.classpath.classpathentry | Where-Object { $_.kind -eq 'src' } | ForEach-Object { $_.path }) -join '|' | Should Be 'app_src_main_java|app_build_gen'
        @($cp.classpath.classpathentry | Where-Object { $_.kind -eq 'lib' }).Count | Should Be 2
        @($cp.classpath.classpathentry | Where-Object { $_.kind -eq 'con' }).path | Should Be 'org.eclipse.jdt.launching.JRE_CONTAINER'
        @(Get-Content -LiteralPath (Join-Path $r.Sombra '.settings\org.eclipse.jdt.core.prefs')) -contains 'org.eclipse.jdt.core.compiler.source=1.8' | Should Be $true
    }

    It "y el espacio de trabajo: las dos carpetas, sin importar por Gradle, y como depurar" {
        $r = Write-AndroidVsCodeWorkspace -Proyecto $p1 -Jdk 'C:\jdk-8' -Puerto 5006 -Fuentes $fuentes -Jars @($jar1) -Destino $ws
        $r.Archivo | Should Be (Join-Path $ws 'mi-app.code-workspace')
        $j = Get-Content -LiteralPath $r.Archivo -Raw | ConvertFrom-Json
        @($j.folders)[0].path | Should Be ($p1 -replace '\\', '/')
        @($j.folders)[1].path | Should Be ($r.Sombra -replace '\\', '/')
        $j.settings.'java.import.gradle.enabled' | Should Be $false
        $j.settings.'java.gradle.buildServer.enabled' | Should Be 'off'
        $c = @($j.launch.configurations)[0]
        "$($c.type) $($c.request) $($c.hostName) $($c.port)" | Should Be 'java attach localhost 5006'
        $c.name | Should Be $AndroidDepurarNombre
        $c.projectName | Should Be 'mi-app (kit)'
    }

    # Lo que pidio el usuario: nada del kit dentro de su repositorio.
    It "no escribe nada dentro del proyecto" {
        $antes = @(Get-ChildItem -LiteralPath $p1 -Recurse -Force | ForEach-Object { $_.FullName })
        Write-AndroidVsCodeWorkspace -Proyecto $p1 -Jdk 'C:\jdk-8' -Fuentes $fuentes -Jars @($jar1) -Destino $ws | Out-Null
        @(Get-ChildItem -LiteralPath $p1 -Recurse -Force | ForEach-Object { $_.FullName }) -join '|' | Should Be ($antes -join '|')
    }

    It "otro proyecto con el mismo nombre de carpeta no pisa el espacio de trabajo del primero" {
        $p2 = Join-Path $RaizTmp 'otra\mi-app'
        New-Item -ItemType Directory -Path $p2 -Force | Out-Null
        $r2 = Write-AndroidVsCodeWorkspace -Proyecto $p2 -Jdk 'C:\jdk-8' -Destino $ws
        $r2.Archivo | Should Match 'mi-app-[0-9a-f]{6}\.code-workspace$'
        $r2.Sombra | Should Not Be (Write-AndroidVsCodeWorkspace -Proyecto $p1 -Jdk 'C:\jdk-8' -Destino $ws).Sombra
        (Write-AndroidVsCodeWorkspace -Proyecto $p1 -Jdk 'C:\jdk-8' -Destino $ws).Archivo | Should Be (Join-Path $ws 'mi-app.code-workspace')
    }

    It "la version de Java del codigo: la que dice Gradle, y 1.8 si no dice" {
        $r = Write-AndroidVsCodeWorkspace -Proyecto $p1 -Jdk 'C:\jdk-17' -Java '17' -Destino $ws
        @(Get-Content -LiteralPath (Join-Path $r.Sombra '.settings\org.eclipse.jdt.core.prefs')) -contains 'org.eclipse.jdt.core.compiler.compliance=17' | Should Be $true
        $r = Write-AndroidVsCodeWorkspace -Proyecto $p1 -Jdk 'C:\jdk-8' -Destino $ws
        @(Get-Content -LiteralPath (Join-Path $r.Sombra '.settings\org.eclipse.jdt.core.prefs')) -contains 'org.eclipse.jdt.core.compiler.compliance=1.8' | Should Be $true
    }

    # En Pester 3.4 un Mock dentro de un It dura hasta el final de su bloque:
    # cada caso en su Context, o el Test-Path falso de uno tapa el otro.
    Context "Open-AndroidVsCodeWorkspace sin VS Code" {
        It "devuelve nulo y no lanza nada" {
            Mock Get-VSCodeObjetivo { $null }
            Mock Start-Process { }
            Open-AndroidVsCodeWorkspace -Archivo 'C:\x.code-workspace' | Should BeNullOrEmpty
            Assert-MockCalled Start-Process -Times 0 -Scope It
        }
    }

    # Antes abria el primer code.cmd del PATH; ahora el MISMO editor en el que se
    # instalaron las extensiones (el que se le pasa, o Get-VSCodeObjetivo), y dice
    # cual es para que el usuario sepa donde mirar.
    Context "Open-AndroidVsCodeWorkspace con el editor elegido" {
        It "abre en ese editor, con el espacio de trabajo entre comillas, y devuelve su nombre" {
            $ed = [PSCustomObject]@{ Etiqueta = 'VS Code del equipo'; Cli = 'D:\vs\bin\code.cmd'; Settings = 'x'; DelKit = $false }
            Mock Start-Process { }
            Open-AndroidVsCodeWorkspace -Archivo 'C:\con espacio\x.code-workspace' -Editor $ed | Should Be 'VS Code del equipo'
            Assert-MockCalled Start-Process -Times 1 -Scope It -ParameterFilter { $FilePath -eq 'D:\vs\bin\code.cmd' -and "$ArgumentList" -eq '"C:\con espacio\x.code-workspace"' }
        }
    }

    Context "Open-AndroidVsCodeWorkspace sin editor dado" {
        It "usa el que elija Get-VSCodeObjetivo" {
            Mock Get-VSCodeObjetivo { [PSCustomObject]@{ Etiqueta = 'VS Code 1.136 del kit'; Cli = 'D:\kit\bin\code.cmd'; Settings = 'x'; DelKit = $true } }
            Mock Start-Process { }
            Open-AndroidVsCodeWorkspace -Archivo 'C:\x.code-workspace' | Should Be 'VS Code 1.136 del kit'
            Assert-MockCalled Start-Process -Times 1 -Scope It -ParameterFilter { $FilePath -eq 'D:\kit\bin\code.cmd' }
        }
    }
}

Describe "Un cambio de proxy rehace la consola de Android" {

    # Como Use-CorpCert o Doctor -Fix tras cambiar la clave del proxy: si la
    # consola de Android se quedara con la vieja, Gradle daria un 407 solo ahi.
    $WorkspaceRoot = Join-Path $RaizTmp 'ws-proxy'
    $sdk = Join-Path $WorkspaceRoot 'Android\sdk'
    $jdk = Join-Path $WorkspaceRoot 'Java\jdk-21'
    Write-AndroidShell -Sdk $sdk -Jdk $jdk -OtrosJdk 8 -JavaRoot (Join-Path $WorkspaceRoot 'Java') | Out-Null
    Mock Get-GradleProxyLine { 'set "GRADLE_OPTS=-Dhttps.proxyHost=proxy.prueba -Dhttps.proxyPort=8080 %GRADLE_OPTS%"' }

    It "la vuelve a escribir con el proxy y su JDK, sin perder las consolas por JDK" {
        $r = @(Update-GeneratedShells)
        $r -contains 'Shell rehecho: Android' | Should Be $true
        $t = Get-Content -LiteralPath (Join-Path $WorkspaceRoot 'Android\android-shell.bat') -Raw
        $t | Should Match 'proxyHost=proxy\.prueba'
        $t | Should Match ([regex]::Escape("set `"JAVA_HOME=$jdk`""))
        Test-Path -LiteralPath (Join-Path $WorkspaceRoot 'Android\android-java8-shell.bat') | Should Be $true
    }
}

Describe "Doctor: la seccion de Android" {

    # Al ambito del script, como en Doctor.Tests: asi $script:JsonSections de
    # las funciones y el de las pruebas son el mismo.
    . (Join-Path $KitRoot "lib\Doctor.ps1")

    function Reset-Doctor { $script:JsonSections = @(); $script:ReportLines = @(); $script:Problems = 0; $script:Warnings = 0; $script:Fixes = @() }
    function Check { param([string]$Etiqueta) @(@($script:JsonSections | Where-Object { $_.titulo -eq 'Android' })[0].comprobaciones | Where-Object { $_.etiqueta.Trim() -eq $Etiqueta })[0] }
    function Instalado { param([string]$Sdk, [string]$Path)
        $c = Get-AndroidPackageFolder -Sdk $Sdk -Path $Path
        New-Item -ItemType Directory -Path $c -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $c 'package.xml'), "<ns2:repository xmlns:ns2=`"x`"><localPackage path=`"$Path`" obsolete=`"false`"><revision><major>1</major></revision></localPackage></ns2:repository>")
    }

    Mock Write-Host { }
    Mock Get-HypervisorPlatformState { [PSCustomObject]@{ Activada = $true; Hipervisor = $true } }
    Mock Test-AndroidEmulatorAccel { [PSCustomObject]@{ Ok = $true; Texto = 'WHPX is installed and usable.' } }
    Mock Get-KitJdkForAndroid { 'C:\kit\Java\jdk-21' }
    Mock Get-KitJdkLines { @('21') }
    # Sin SDK externo reutilizado (hermetico: no depender del estado del equipo).
    Mock Get-AndroidExternalSdk { '' }
    # Graficos fijos (hermetico: no depender de la tarjeta del equipo de pruebas).
    Mock Get-AndroidGpuForHost { 'host' }

    $AndroidRoot = Join-Path $RaizTmp 'doctor'
    $AndroidSdk = Join-Path $AndroidRoot 'sdk'
    $AndroidAvdHome = Join-Path $RaizTmp 'doctor-avd'
    # La CA de la empresa: por defecto el archivo no existe, asi que esa seccion
    # no sale (como en casa). Las pruebas de la CA lo crean y lo borran.
    $CorpCaFile = Join-Path $RaizTmp 'doctor-ca.cer'
    Remove-Item -LiteralPath $CorpCaFile -Force -ErrorAction SilentlyContinue

    It "sin SDK: lo dice, y si este equipo podria con el emulador" {
        Reset-Doctor
        $AndroidSdk = Join-Path $RaizTmp 'no-existe'
        Test-AndroidInstall
        (Check 'Instalado').estado | Should Be 'info'
        (Check 'Emulador posible').valor | Should Match '^si'
        $script:Problems + $script:Warnings | Should Be 0
    }

    foreach ($p in @('platform-tools', 'build-tools;36.0.0', 'platforms;android-34', 'emulator', 'system-images;android-34;default;x86_64')) { Instalado $AndroidSdk $p }
    New-Item -ItemType Directory -Path (Join-Path $AndroidSdk 'licenses') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $AndroidSdk 'licenses\android-sdk-license'), "`r`nabc")
    [IO.File]::WriteAllText((Join-Path $AndroidRoot 'android-shell.bat'), '@echo off')
    New-AndroidAvd -Nombre 'kit-api34' -AvdHome $AndroidAvdHome -ImagePath 'system-images;android-34;default;x86_64' | Out-Null
    New-AndroidAvd -Nombre 'kit-api26' -AvdHome $AndroidAvdHome -ImagePath 'system-images;android-26;default;x86_64' | Out-Null
    # Como lo deja el emulador tras arrancar: "clave = valor".
    $cfg = Join-Path $AndroidAvdHome 'kit-api34.avd\config.ini'
    Set-Content -LiteralPath $cfg -Value (@(Get-Content -LiteralPath $cfg) -replace '^([^=]+)=', '$1 = ') -Encoding ASCII

    It "con todo puesto, cada cosa en verde" {
        Reset-Doctor
        Mock Get-AndroidUserHome { $AndroidSdk }
        Test-AndroidInstall
        foreach ($e in @('platform-tools (adb)', 'build-tools', 'Plataformas', 'Licencia del SDK', 'JDK para Gradle', 'ANDROID_HOME', 'android-shell.bat', 'Emulador', 'aceleracion')) {
            "$e=$((Check $e).estado)" | Should Be "$e=ok"
        }
    }

    # Paso: el emulador reescribe el config.ini con espacios y el Doctor
    # dejo de encontrar la imagen de telefonos que estaban bien.
    It "un telefono que ya arranco una vez se sigue leyendo bien" {
        Reset-Doctor
        Mock Get-AndroidUserHome { $AndroidSdk }
        Test-AndroidInstall
        (Check 'kit-api34').estado | Should Be 'ok'
        (Check 'kit-api34').valor | Should Be 'android-34\default\x86_64'
    }

    It "un telefono sin su imagen es un fallo, con como arreglarlo" {
        Reset-Doctor
        Mock Get-AndroidUserHome { $AndroidSdk }
        Test-AndroidInstall
        (Check 'kit-api26').estado | Should Be 'fail'
        ((Check 'kit-api26').detalles -join ' ') | Should Match '-Api 26'
        $script:Problems | Should Be 1
    }

    It "sin ANDROID_HOME: aviso y reparacion local" {
        Reset-Doctor
        Mock Get-AndroidUserHome { $null }
        Test-AndroidInstall
        (Check 'ANDROID_HOME').estado | Should Be 'warn'
        @($script:Fixes | Where-Object { $_.Description -match 'ANDROID_HOME' }).Count | Should Be 1
    }

    # El de un Android Studio, por ejemplo: es una eleccion, no un error.
    It "ANDROID_HOME de otro SDK que existe: se dice, no se toca" {
        Reset-Doctor
        Mock Get-AndroidUserHome { $RaizTmp }
        Test-AndroidInstall
        (Check 'ANDROID_HOME').estado | Should Be 'info'
        @($script:Fixes | Where-Object { $_.Description -match 'ANDROID_HOME' }).Count | Should Be 0
    }

    It "sin la licencia aceptada es un fallo: Gradle no compilaria" {
        Reset-Doctor
        Mock Get-AndroidUserHome { $AndroidSdk }
        [IO.File]::WriteAllText((Join-Path $AndroidSdk 'licenses\android-sdk-license'), "`r`nabc")
        Remove-Item -LiteralPath (Join-Path $AndroidSdk 'licenses\android-sdk-license')
        Test-AndroidInstall
        (Check 'Licencia del SDK').estado | Should Be 'fail'
    }

    # Paso: con solo el JDK 8 (el de un proyecto antiguo) avisaba "no hay un
    # JDK 17 o superior", un susto en falso. Cualquier JDK del kit sirve segun
    # el AGP del proyecto.
    It "solo jdk-8 (proyecto antiguo): el JDK para Gradle esta bien, no es un fallo" {
        Reset-Doctor
        Mock Get-AndroidUserHome { $AndroidSdk }
        Mock Get-KitJdkLines { @('8') }
        Mock Get-KitJdkForAndroid { $null }
        Test-AndroidInstall
        (Check 'JDK para Gradle').estado | Should Be 'ok'
        (Check 'JDK para Gradle').valor | Should Match 'jdk-8'
        @($script:JsonSections | Where-Object { $_.titulo -eq 'Android' })[0].comprobaciones |
            Where-Object { $_.etiqueta.Trim() -eq 'JDK para Gradle' } | ForEach-Object { $_.estado } | Should Be 'ok'
    }

    It "sin ningun JDK del kit: eso si es un aviso" {
        Reset-Doctor
        Mock Get-AndroidUserHome { $AndroidSdk }
        Mock Get-KitJdkLines { @() }
        Mock Get-KitJdkForAndroid { $null }
        Test-AndroidInstall
        (Check 'JDK para Gradle').estado | Should Be 'warn'
    }

    # La CA de la empresa en el JDK, visible en la seccion de Android.
    It "sin CA guardada no se dice nada de la CA" {
        Reset-Doctor
        Mock Get-AndroidUserHome { $AndroidSdk }
        Mock Get-KitJdkLines { @('21') }           # con JDK: lo unico que calla la CA es que no hay archivo
        Mock Get-JdkTrustedAliases { @('otra') }
        Remove-Item -LiteralPath $CorpCaFile -Force -ErrorAction SilentlyContinue
        Test-AndroidInstall
        Check 'CA de la empresa en el JDK' | Should BeNullOrEmpty
    }

    It "con CA guardada y el JDK la tiene: en verde" {
        Reset-Doctor
        Mock Get-AndroidUserHome { $AndroidSdk }
        Mock Get-KitJdkLines { @('21') }
        [IO.File]::WriteAllText($CorpCaFile, 'x')
        Mock Get-JdkTrustedAliases { @('criisdevkit-corp') }
        try { Test-AndroidInstall; (Check 'CA de la empresa en el JDK').estado | Should Be 'ok' }
        finally { Remove-Item -LiteralPath $CorpCaFile -Force -ErrorAction SilentlyContinue }
    }

    It "con CA guardada pero el JDK no la tiene: aviso y como se arregla" {
        Reset-Doctor
        Mock Get-AndroidUserHome { $AndroidSdk }
        Mock Get-KitJdkLines { @('21') }
        [IO.File]::WriteAllText($CorpCaFile, 'x')
        Mock Get-JdkTrustedAliases { @('otra') }
        try {
            Test-AndroidInstall
            (Check 'CA de la empresa en el JDK').estado | Should Be 'warn'
            ((Check 'CA de la empresa en el JDK').detalles -join ' ') | Should Match 'PKIX'
        }
        finally { Remove-Item -LiteralPath $CorpCaFile -Force -ErrorAction SilentlyContinue }
    }
}

Describe "Quitar: cerrar lo que corre desde las carpetas" {

    # Paso en el equipo del trabajo: adb seguia de servidor tras cerrar el
    # telefono, y borrar el SDK se paro en adb.exe a medias. Aqui hace de adb
    # un ping copiado dentro: un .exe en marcha, que es lo que bloquea.
    $sdk = Join-Path $RaizTmp 'quitar\Android\sdk'
    $pt = Join-Path $sdk 'platform-tools'
    New-Item -ItemType Directory -Path $pt -Force | Out-Null
    Copy-Item (Join-Path $env:SystemRoot 'System32\PING.EXE') (Join-Path $pt 'ping.exe')
    $p = Start-Process -FilePath (Join-Path $pt 'ping.exe') -ArgumentList '-n', '60', '127.0.0.1' -WindowStyle Hidden -PassThru

    try {
        It "lo encuentra por la ruta de su .exe" {
            @(Get-ProcessUnder -Carpetas @($sdk) | ForEach-Object { $_.Id }) -contains $p.Id | Should Be $true
        }

        # "...\Android\sd" no es la carpeta de "...\Android\sdk\platform-tools".
        It "no confunde una carpeta con otra que empieza igual" {
            @(Get-ProcessUnder -Carpetas @($sdk.Substring(0, $sdk.Length - 1)) | ForEach-Object { $_.Id }) -contains $p.Id | Should Be $false
        }

        It "con el en marcha no se puede borrar; cerrado, si" {
            { Remove-Item -LiteralPath $sdk -Recurse -Force -ErrorAction Stop } | Should Throw
            Stop-ProcessUnder -Carpetas @(Join-Path $RaizTmp 'no-existe'), $sdk | Should Be 'ping.exe'
            $p.HasExited | Should Be $true
            Remove-Item -LiteralPath $sdk -Recurse -Force -ErrorAction Stop
            Test-Path -LiteralPath $sdk | Should Be $false
        }

        It "sin nada en marcha no cierra nada" {
            @(Stop-ProcessUnder -Carpetas @($RaizTmp)).Count | Should Be 0
        }
    }
    finally { if (-not $p.HasExited) { $p.Kill() } }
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

Describe "Limpiar la cache de Gradle" {

    $gh = Join-Path $RaizTmp 'gradle-home'
    $proy = Join-Path $RaizTmp 'clean-proy'
    foreach ($d in (Join-Path $gh 'caches'), (Join-Path $gh 'daemon'), (Join-Path $gh 'wrapper\dists\gradle-5.1.1-all'),
                    (Join-Path $proy '.gradle'), (Join-Path $proy 'build'), (Join-Path $proy 'app\build'),
                    (Join-Path $proy 'app\src'), (Join-Path $proy '.gradle\build')) {
        New-Item -ItemType Directory -Path $d -Force | Out-Null
    }

    Context "Get-AndroidGradleCacheTargets" {
        It "por defecto: caches y daemon, NO las distribuciones de Gradle" {
            $t = @(Get-AndroidGradleCacheTargets -GradleHome $gh)
            ($t -join '|') | Should Match 'caches'
            ($t -join '|') | Should Match 'daemon'
            ($t -join '|') | Should Not Match 'dists'
        }
        It "-ConGradle: tambien las distribuciones de Gradle" {
            (@(Get-AndroidGradleCacheTargets -GradleHome $gh -ConGradle) -join '|') | Should Match '\\dists'
        }
        It "-Proyecto: su .gradle y los build (del proyecto y los modulos), nunca uno bajo .gradle" {
            $t = @(Get-AndroidGradleCacheTargets -GradleHome $gh -Proyecto $proy)
            ($t -join '|') | Should Match ([regex]::Escape((Join-Path $proy '.gradle')))
            @($t | Where-Object { $_ -eq (Join-Path $proy 'build') }).Count | Should Be 1
            @($t | Where-Object { $_ -eq (Join-Path $proy 'app\build') }).Count | Should Be 1
            @($t | Where-Object { $_ -match '\\\.gradle\\build$' }).Count | Should Be 0
        }
        It "solo lo que existe" {
            @(Get-AndroidGradleCacheTargets -GradleHome (Join-Path $RaizTmp 'no-existe-gh')).Count | Should Be 0
        }
    }

    Context "Clear-AndroidGradleCache" {
        Mock Stop-GradleDaemons { 0 }   # no tocar los daemon de verdad de la maquina

        It "borra caches y daemon, conserva las distribuciones, y dice cuanto libero" {
            $g = Join-Path $RaizTmp 'gh-clear'
            foreach ($d in (Join-Path $g 'caches'), (Join-Path $g 'daemon'), (Join-Path $g 'wrapper\dists')) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
            [IO.File]::WriteAllText((Join-Path $g 'caches\a.bin'), ('x' * (2 * 1MB)))
            $notas = Join-Path $RaizTmp 'gh-clear-notas.txt'
            [IO.File]::WriteAllText($notas, "c:\p`tassembleDebug`tabc`t2026-01-01T00:00:00Z")
            $r = Clear-AndroidGradleCache -GradleHome $g -NotasOffline $notas
            # Sin la cache, las notas de --offline mentirian: se van con ella.
            Test-Path -LiteralPath $notas | Should Be $false
            Test-Path -LiteralPath (Join-Path $g 'caches') | Should Be $false
            Test-Path -LiteralPath (Join-Path $g 'daemon') | Should Be $false
            Test-Path -LiteralPath (Join-Path $g 'wrapper\dists') | Should Be $true
            @($r.Borradas).Count | Should Be 2
            $r.LiberadoMb | Should BeGreaterThan 0
        }

        It "lo que algo tiene abierto sale en NoSePudo; lo demas se borra igual" {
            $g = Join-Path $RaizTmp 'gh-lock'
            New-Item -ItemType Directory -Path (Join-Path $g 'caches'), (Join-Path $g 'daemon') -Force | Out-Null
            $lock = [IO.File]::Open((Join-Path $g 'caches\abierto.bin'), 'Create', 'ReadWrite', 'None')
            try {
                $r = Clear-AndroidGradleCache -GradleHome $g -NotasOffline (Join-Path $RaizTmp 'gh-lock-notas.txt')
                @($r.NoSePudo | Where-Object { $_ -match 'caches' }).Count | Should Be 1
                Test-Path -LiteralPath (Join-Path $g 'daemon') | Should Be $false
            }
            finally { $lock.Dispose() }
        }

        # Con GRADLE_USER_HOME en otra carpeta, la 74 borraba %USERPROFILE%\.gradle
        # (que Gradle no usaba) y dejaba la cache rota donde estaba. USERPROFILE
        # tambien va a una temporal: si esto se rompe, la prueba no puede borrar
        # el .gradle de verdad de quien la pasa.
        It "por defecto, la cache de GRADLE_USER_HOME, y no la de %USERPROFILE%\.gradle" {
            $suya = Join-Path $RaizTmp 'gh-env'
            $perfil = Join-Path $RaizTmp 'perfil-falso'
            foreach ($d in (Join-Path $suya 'caches'), (Join-Path $suya 'daemon'), (Join-Path $perfil '.gradle\caches'), (Join-Path $perfil '.gradle\daemon')) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
            $antes = @{ G = $env:GRADLE_USER_HOME; U = $env:USERPROFILE }
            try {
                $env:GRADLE_USER_HOME = $suya; $env:USERPROFILE = $perfil
                (@(Get-AndroidGradleCacheTargets) -join '|') | Should Be "$(Join-Path $suya 'caches')|$(Join-Path $suya 'daemon')"
                $r = Clear-AndroidGradleCache -NotasOffline (Join-Path $RaizTmp 'gh-env-notas.txt')
                @($r.Borradas).Count | Should Be 2
                Test-Path -LiteralPath (Join-Path $suya 'caches') | Should Be $false
                Test-Path -LiteralPath (Join-Path $perfil '.gradle\caches') | Should Be $true
            }
            finally { $env:GRADLE_USER_HOME = $antes.G; $env:USERPROFILE = $antes.U }
        }
    }

    Context "la carpeta de Gradle (Get-GradleUserHome)" {
        It "la de GRADLE_USER_HOME si esta puesta; si no (o vacia), %USERPROFILE%\.gradle" {
            $antes = $env:GRADLE_USER_HOME
            try {
                $env:GRADLE_USER_HOME = 'D:\gradle de la empresa'
                Get-GradleUserHome | Should Be 'D:\gradle de la empresa'
                foreach ($v in @($null, '   ')) {
                    $env:GRADLE_USER_HOME = $v
                    Get-GradleUserHome | Should Be (Join-Path $env:USERPROFILE '.gradle')
                }
            }
            finally { $env:GRADLE_USER_HOME = $antes }
        }

        # Limpiar cierra todos los daemon, tambien los de Android Studio (si esta
        # compilando, se corta): lo dice ANTES de pedir la confirmacion.
        It "el comando avisa de los daemon que va a cerrar antes de preguntar" {
            $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Clear-AndroidGradle.ps1') -Raw
            $aviso = $t.IndexOf('Get-GradleDaemons')
            $aviso | Should BeGreaterThan 0
            $aviso | Should BeLessThan $t.IndexOf('Confirmas?')
            $t | Should Match 'tambien los de Android Studio'
        }
    }
}

Describe "Abrir un enlace en la app (deep link, opcion 67)" {

    # Get-AndroidProjectInfo vive en Project.ps1. Se carga UNA vez aqui y no en
    # cada Context: cargado dentro de un Context, su definicion tapaba el Mock y
    # se ejecutaba la de verdad (la prueba pasaba por casualidad).
    . (Join-Path $KitRoot 'lib\Project.ps1')

    # Lo que haria el sh del telefono con lo que le llega de adb: partir por
    # espacios, con '...' literal y \x como x fuera de las comillas. Y como sh,
    # un & ; | < > sin comillas acaba el comando: lo de detras ya no le llega a am
    # (es justo el fallo de un enlace con & sin entrecomillar).
    function Split-ComoElTelefono {
        param([string]$Linea)
        $toks = New-Object System.Collections.Generic.List[string]
        $sb = New-Object System.Text.StringBuilder; $en = $false; $hay = $false
        for ($i = 0; $i -lt $Linea.Length; $i++) {
            $c = $Linea[$i]
            if ($en) { if ($c -eq "'") { $en = $false } else { [void]$sb.Append($c) }; continue }
            if ('&;|<>'.IndexOf($c) -ge 0) { break }
            if ($c -eq "'") { $en = $true; $hay = $true; continue }
            if ($c -eq '\' -and $i + 1 -lt $Linea.Length) { $i++; [void]$sb.Append($Linea[$i]); $hay = $true; continue }
            if ($c -eq ' ') { if ($hay) { $toks.Add($sb.ToString()); [void]$sb.Clear(); $hay = $false }; continue }
            [void]$sb.Append($c); $hay = $true
        }
        if ($hay) { $toks.Add($sb.ToString()) }
        return $toks.ToArray()
    }

    Context "lo que llega al telefono, pasando de verdad por Windows" {
        # Un adb de mentira, pero un .exe de verdad: Windows le parte la linea de
        # comandos como a adb. Dice cada argumento que recibio.
        $exe = Join-Path $RaizTmp 'adb-falso\adb.exe'
        New-Item -ItemType Directory -Path (Split-Path -Parent $exe) -Force | Out-Null
        if (-not (Test-Path -LiteralPath $exe)) {
            Add-Type -OutputAssembly $exe -OutputType ConsoleApplication -TypeDefinition @'
public static class AdbFalso { public static void Main(string[] a) { foreach (var x in a) System.Console.WriteLine("ARG<" + x + ">"); } }
'@
        }
        function Recibido { param([string[]]$Args_)
            $o = (Invoke-NativeCommand -FilePath $exe -Arguments (@('-s', 'emulator-5554', 'shell') + $Args_) -Quiet).Output
            $a = @([regex]::Matches($o, 'ARG<(.*?)>\r?\n') | ForEach-Object { $_.Groups[1].Value })
            # adb junta lo de despues de "shell" con espacios, y eso lee el sh.
            Split-ComoElTelefono (($a | Select-Object -Skip 3) -join ' ')
        }

        It "un enlace con & y ? llega entero, con el paquete al final" {
            $t = Recibido (Get-AndroidIntentArgs -Url 'miapp://oferta?id=7&origen=correo' -Paquete 'com.empresa.app')
            ($t -join '|') | Should Be 'am|start|-W|-a|android.intent.action.VIEW|-d|miapp://oferta?id=7&origen=correo|com.empresa.app'
        }

        It "comillas simples, dobles y espacios tambien" {
            $url = "miapp://buscar?q=`"dos palabras`"&autor=O'Brien"
            $t = Recibido (Get-AndroidIntentArgs -Url $url -Extras @('nota=hola "tu" y yo'))
            $t[6] | Should Be $url
            ($t[7..9] -join '|') | Should Be '--es|nota|hola "tu" y yo'
            $t.Count | Should Be 10
        }
    }

    It "un intent sin enlace (solo -Accion), sin paquete y con extras" {
        $a = @(Get-AndroidIntentArgs -Accion 'com.empresa.app.SINCRONIZAR' -Extras @('modo=total', 'dias=7'))
        ($a -join ' ') | Should Be "am start -W -a 'com.empresa.app.SINCRONIZAR' --es 'modo' 'total' --es 'dias' '7'"
    }

    It "un extra sin clave=valor es un error, no un intent a medias" {
        { Get-AndroidIntentArgs -Url 'x://y' -Extras @('sinigual') } | Should Throw
        { Get-AndroidIntentArgs -Url 'x://y' -Extras @('=valor') } | Should Throw
    }

    Context "que paso (la salida de am start -W)" {
        It "abierta: la pantalla y el tiempo" {
            $s = "Starting: Intent { act=android.intent.action.VIEW dat=miapp://producto/42 pkg=com.empresa.app }`r`nStatus: ok`r`nLaunchState: COLD`r`nActivity: com.empresa.app/.DetalleActivity`r`nTotalTime: 812`r`nWaitTime: 815`r`nComplete`r`n"
            $r = ConvertFrom-AmStartOutput -Salida $s
            "$($r.Estado)|$($r.Actividad)|$($r.Ms)" | Should Be 'abierta|com.empresa.app/.DetalleActivity|812'
        }
        It "entregada: la app ya estaba delante (sin TotalTime, vale WaitTime)" {
            $s = "Starting: Intent { ... }`r`nWarning: Activity not started, intent has been delivered to currently running top-most instance.`r`nStatus: ok`r`nLaunchState: UNKNOWN (0)`r`nActivity: com.empresa.app/.MainActivity`r`nWaitTime: 5`r`nComplete`r`n"
            $r = ConvertFrom-AmStartOutput -Salida $s
            "$($r.Estado)|$($r.Ms)" | Should Be 'entregada|5'
        }
        It "sin-app: nadie lo abre, aunque am salga con 0" {
            $s = "Starting: Intent { act=android.intent.action.VIEW dat=miapp://x pkg=com.empresa.app }`r`nError: Activity not started, unable to resolve Intent { act=android.intent.action.VIEW dat=miapp://x flg=0x10000000 pkg=com.empresa.app }`r`n"
            (ConvertFrom-AmStartOutput -Salida $s).Estado | Should Be 'sin-app'
        }
        It "error: un permiso, o algo que no se entiende" {
            $r = ConvertFrom-AmStartOutput -Salida "Starting: Intent { ... }`r`njava.lang.SecurityException: Permission Denial: starting Intent { ... } not exported from uid 10123`r`n"
            $r.Estado | Should Be 'error'
            $r.Mensaje | Should Match '^java\.lang\.SecurityException: Permission Denial'
            (ConvertFrom-AmStartOutput -Salida 'algo raro').Estado | Should Be 'error'
        }
    }

    Context "el paquete de la app del proyecto" {
        Mock Get-AndroidLastProject { 'C:\proyectos\app' }
        Mock Get-AndroidProjectInfo { [PSCustomObject]@{ Fuente = 'C:\proyectos\app\app\build.gradle' } }
        Mock Get-AndroidBuiltApk { [PSCustomObject]@{ FullName = 'C:\proyectos\app\app\build\outputs\apk\debug\app-debug.apk' } }
        Mock Get-AndroidApkInfo { [PSCustomObject]@{ Paquete = 'com.empresa.app' } }
        It "sale de la APK de depuracion del ultimo proyecto (la que instala la 60; el modulo, del build.gradle)" {
            Get-AndroidPaqueteDelProyecto | Should Be 'com.empresa.app'
            Assert-MockCalled Get-AndroidBuiltApk -Scope It -Times 1 -Exactly -ParameterFilter { $Proyecto -eq 'C:\proyectos\app' -and $Modulo -eq 'C:\proyectos\app\app' -and $Tipo -eq 'debug' }
        }
    }

    Context "el paquete, si solo hay una release" {
        Mock Get-AndroidLastProject { 'C:\proyectos\app' }
        Mock Get-AndroidProjectInfo { [PSCustomObject]@{ Fuente = 'C:\proyectos\app\app\build.gradle' } }
        Mock Get-AndroidBuiltApk { $null } -ParameterFilter { $Tipo -eq 'debug' }
        Mock Get-AndroidBuiltApk { [PSCustomObject]@{ FullName = 'C:\proyectos\app\app\build\outputs\apk\release\app-release-unsigned.apk' } } -ParameterFilter { -not $Tipo }
        Mock Get-AndroidApkInfo { [PSCustomObject]@{ Paquete = "de $(Split-Path -Leaf $Apk)" } }
        It "de la que haya" {
            Get-AndroidPaqueteDelProyecto | Should Be 'de app-release-unsigned.apk'
        }
    }

    Context "la APK del ultimo proyecto (72 y 73 la proponen sin escribir la ruta)" {
        # Un proyecto de verdad: el modulo app con su build.gradle y dos APK, la
        # de depuracion (la mas nueva) y la release sin firmar.
        $proy = Join-Path $RaizTmp ('proy-apk-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
        foreach ($d in 'app\build\outputs\apk\debug', 'app\build\outputs\apk\release') { New-Item -ItemType Directory -Path (Join-Path $proy $d) -Force | Out-Null }
        [IO.File]::WriteAllText((Join-Path $proy 'app\build.gradle'), "plugins { id 'com.android.application' }`r`nandroid {`r`n    compileSdk 34`r`n}`r`n")
        $debug = Join-Path $proy 'app\build\outputs\apk\debug\app-debug.apk'
        $release = Join-Path $proy 'app\build\outputs\apk\release\app-release-unsigned.apk'
        [IO.File]::WriteAllBytes($release, [byte[]](1, 2)); (Get-Item -LiteralPath $release).LastWriteTime = (Get-Date).AddMinutes(-10)
        [IO.File]::WriteAllBytes($debug, [byte[]](3, 4))
        Mock Get-AndroidLastProject { $proy }

        It "la mas reciente que se compilo; con -SinFirmar, la release sin firmar" {
            (Get-AndroidApkDelProyecto).FullName | Should Be $debug
            (Get-AndroidApkDelProyecto -SinFirmar).FullName | Should Be $release
            (Get-AndroidApkDelProyecto -Path $proy -SinFirmar).FullName | Should Be $release
        }

        It "sin release sin firmar, o sin proyecto, nada" {
            # Y sin errores en rojo: una carpeta que no existe no es un proyecto.
            $Error.Clear()
            $r = Get-AndroidApkDelProyecto -Path (Join-Path $RaizTmp 'no-es-un-proyecto') -SinFirmar
            "$r|$($Error.Count)" | Should Be '|0'
            $vacio = Join-Path $RaizTmp ('proy-vacio-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
            New-Item -ItemType Directory -Path (Join-Path $vacio 'app') -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $vacio 'app\build.gradle'), "plugins { id 'com.android.application' }`r`nandroid {`r`n}`r`n")
            Get-AndroidApkDelProyecto -Path $vacio | Should BeNullOrEmpty
        }

        # Los comandos, sin -Apk: con el ultimo proyecto apuntado (en un
        # %LOCALAPPDATA% de prueba) dicen cual usan; sin el, piden una. Despues
        # fallan por no haber SDK aqui, y eso ya no importa.
        foreach ($c in @(
            @{ Script = 'Start-AndroidApkInfo.ps1'; Usa = 'La ultima compilada del ultimo proyecto: '; Apk = $debug; Pide = 'Di que APK mirar' }
            @{ Script = 'Start-AndroidSign.ps1';    Usa = 'La release sin firmar del ultimo proyecto: '; Apk = $release; Pide = 'Di que APK firmar' })) {
            It "$($c.Script) sin -Apk: la del ultimo proyecto, o la pide si no hay" {
                $lad = Join-Path $RaizTmp ('lad-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
                $antes = $env:LOCALAPPDATA
                try {
                    $env:LOCALAPPDATA = $lad
                    $sin = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre $c.Script) 2>&1 | Out-String
                    "$LASTEXITCODE" | Should Be '1'
                    $sin | Should Match $c.Pide
                    New-Item -ItemType Directory -Path (Join-Path $lad 'CriisDevKit') -Force | Out-Null
                    [IO.File]::WriteAllText((Join-Path $lad 'CriisDevKit\android-proyecto.txt'), $proy)
                    $con = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre $c.Script) 2>&1 | Out-String
                    $con | Should Match ([regex]::Escape($c.Usa + $c.Apk))
                }
                finally { $env:LOCALAPPDATA = $antes }
            }
        }
    }

    Context "el paquete, si aun no se compilo" {
        Mock Get-AndroidLastProject { 'C:\proyectos\app' }
        Mock Get-AndroidProjectInfo { [PSCustomObject]@{ Fuente = 'C:\proyectos\app\app\build.gradle' } }
        Mock Get-AndroidBuiltApk { $null }
        Mock Get-AndroidApkInfo { throw 'no deberia leerse' }
        It "nulo, sin intentar leer una APK que no hay" {
            Get-AndroidPaqueteDelProyecto | Should BeNullOrEmpty
            # Que de verdad llego hasta buscar la APK (la de depuracion y despues cualquiera).
            Assert-MockCalled Get-AndroidBuiltApk -Scope It -Times 2 -Exactly
        }
    }

    It "sin enlace ni accion, el comando lo pide y sale con 1 (antes de tocar adb)" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-AndroidLink.ps1') 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match 'Di que enlace abrir'
    }

    It "ver el registro (63) saca el paquete igual, del mismo sitio" {
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidLog.ps1') -Raw) | Should Match 'Get-AndroidPaqueteDelProyecto -Path \$Path'
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidLink.ps1') -Raw) | Should Match 'Get-AndroidPaqueteDelProyecto -Path \$Path'
    }
}

# El telefono de mentira de los ajustes (68) y del informe (64).
# Lo que haria el sh del telefono con lo que le llega de adb: partir por
# espacios, '...' literal y \x como x fuera de las comillas. Un > & ; | <
# sin comillas es un operador, no texto: sale como <>> <&>...
function Split-ShTelefono {
    param([string]$Linea)
    $toks = New-Object System.Collections.Generic.List[string]
    $sb = New-Object System.Text.StringBuilder; $en = $false; $hay = $false
    for ($i = 0; $i -lt $Linea.Length; $i++) {
        $c = $Linea[$i]
        if ($en) { if ($c -eq "'") { $en = $false } else { [void]$sb.Append($c) }; continue }
        if ($c -eq "'") { $en = $true; $hay = $true; continue }
        if ($c -eq '\' -and $i + 1 -lt $Linea.Length) { $i++; [void]$sb.Append($Linea[$i]); $hay = $true; continue }
        if ('>&;|<'.IndexOf($c) -ge 0 -or $c -eq ' ') {
            if ($hay) { $toks.Add($sb.ToString()); [void]$sb.Clear(); $hay = $false }
            if ($c -ne ' ') { $toks.Add("<$c>") }
            continue
        }
        [void]$sb.Append($c); $hay = $true
    }
    if ($hay) { $toks.Add($sb.ToString()) }
    return $toks.ToArray()
}

# Un telefono de mentira: los ajustes en $script:Tel, y lo que entiende cada
# orden como la de verdad (sus mismas salidas, sacadas del codigo de Android).
# Con SinLocale es un Android 12 (sin idioma por app), con SinAvion uno de
# antes del 9, con TemaBloqueado no deja cambiar el tema, y con SinEscribir
# no se puede escribir en /data/local/tmp. Para el informe sabe tambien de
# getprop, wm, dumpsys package y pidof (com.empresa.app abierta, proceso 4321).
function Nuevo-Telefono {
    # Con SinFlags, un pm de antes de clear-permission-flags.
    param([switch]$SinLocale, [switch]$SinAvion, [switch]$TemaBloqueado, [switch]$SinEscribir, [switch]$SinFlags)
    $script:Tel = @{
        # Los permisos de com.empresa.app: los que declara (INTERNET es de los que
        # no pregunta) y como estan los que si; la camara, denegada con "no
        # volver a preguntar".
        Pedidos = @('android.permission.INTERNET', 'android.permission.CAMERA', 'android.permission.ACCESS_FINE_LOCATION',
                    'android.permission.ACCESS_COARSE_LOCATION', 'android.permission.POST_NOTIFICATIONS')
        Permisos = [ordered]@{
            'android.permission.POST_NOTIFICATIONS'     = @{ Concedido = $false; Flags = @('USER_SENSITIVE_WHEN_GRANTED', 'USER_SENSITIVE_WHEN_DENIED') }
            'android.permission.ACCESS_FINE_LOCATION'   = @{ Concedido = $true;  Flags = @('USER_SET', 'USER_SENSITIVE_WHEN_GRANTED') }
            'android.permission.CAMERA'                 = @{ Concedido = $false; Flags = @('USER_SET', 'USER_FIXED') }
            'android.permission.ACCESS_COARSE_LOCATION' = @{ Concedido = $true;  Flags = @('USER_SET') }
        }
        SinFlags = [bool]$SinFlags
        Ajustes = @{ 'global/window_animation_scale' = '1.0' }
        Noche = 'no'; Avion = 'disabled'
        Apps = @{ 'com.empresa.app' = ''; 'com.otra.app' = '' }
        Archivos = @{}
        Llamadas = New-Object System.Collections.Generic.List[string]
        SinLocale = [bool]$SinLocale; SinAvion = [bool]$SinAvion; TemaBloqueado = [bool]$TemaBloqueado; SinEscribir = [bool]$SinEscribir
        Props = [ordered]@{
            'ro.product.manufacturer' = 'Google'; 'ro.product.model' = 'sdk_gphone64_x86_64'
            'ro.build.version.release' = '14'; 'ro.build.version.sdk' = '34'; 'ro.product.cpu.abi' = 'x86_64'
            'ro.build.fingerprint' = 'google/sdk_gphone64_x86_64/emu64xa:14/UE1A.230829.036/10940237:userdebug/dev-keys'
            'ro.product.locale' = 'es-ES'; 'ro.kernel.qemu' = '1'; 'ro.serialno' = 'SERIE-PRIVADA-123'
        }
        Pids = @{ 'com.empresa.app' = '4321' }
        # La bateria de verdad (85%, cargando) y lo que se le haya forzado.
        Bateria = @{ Real = 85; Nivel = 85; Parada = $false; Cargador = $true }
    }
}
function Invoke-TelefonoFalso {
    param([string[]]$Argumentos)
    # La capa de Windows (\" -> ") y adb juntando con espacios, como en el de verdad.
    $linea = (@($Argumentos) | ForEach-Object { $_ -replace '\\"', '"' }) -join ' '
    $script:Tel.Llamadas.Add($linea)
    $t = @(Split-ShTelefono $linea)
    $tel = $script:Tel
    switch ($t[0]) {
        'settings' {
            $k = "$($t[2])/$($t[3])"
            if ($t[1] -eq 'get') { if ($tel.Ajustes.ContainsKey($k)) { return $tel.Ajustes[$k] }; return 'null' }
            if ($t[1] -eq 'put') { $tel.Ajustes[$k] = $t[4]; return '' }
            if ($t[1] -eq 'delete') { $tel.Ajustes.Remove($k); return 'Deleted 1 rows' }
        }
        'cmd' {
            if ($t[1] -eq 'uimode' -and $t[2] -eq 'night') {
                if ($t.Count -gt 3 -and -not $tel.TemaBloqueado -and @('yes', 'no', 'auto') -contains $t[3]) { $tel.Noche = $t[3] }
                return "Night mode: $($tel.Noche)"
            }
            if ($t[1] -eq 'connectivity' -and $t[2] -eq 'airplane-mode') {
                if ($tel.SinAvion) { return "Unknown command: airplane-mode" }
                if ($t.Count -gt 3) { $tel.Avion = $(if ($t[3] -eq 'enable') { 'enabled' } else { 'disabled' }); return '' }
                return $tel.Avion
            }
            if ($t[1] -eq 'locale') {
                if ($tel.SinLocale) { return "cmd: Can't find service: locale" }
                $app = $t[3]
                if (-not $tel.Apps.ContainsKey($app)) { return "Unknown package $app for userId 0" }
                if ($t[2] -eq 'get-app-locales') { return "Locales for $app for user 0 are [$($tel.Apps[$app])]" }
                if ($t[2] -eq 'set-app-locales') { $tel.Apps[$app] = $(if ($t.Count -gt 5 -and $t[4] -eq '--locales') { $t[5] } else { '' }); return '' }
            }
        }
        'cat' { if ($tel.Archivos.ContainsKey($t[1])) { return $tel.Archivos[$t[1]] }; return "cat: $($t[1]): No such file or directory" }
        'rm' { $tel.Archivos.Remove($t[2]); return '' }
        'printf' {
            $i = [array]::IndexOf($t, '<>>')
            if ($tel.SinEscribir) { return "/system/bin/sh: can't create $($t[$i + 1]): Permission denied" }
            $tel.Archivos[$t[$i + 1]] = (($t[2..($i - 1)] | ForEach-Object { "$_`n" }) -join '')
            return ''
        }
        'getprop' { return (($tel.Props.Keys | ForEach-Object { "[$_]: [$($tel.Props[$_])]" }) -join "`n") }
        'wm' { if ($t[1] -eq 'size') { return 'Physical size: 1080x2400' }; return "Physical density: 420`nOverride density: 480" }
        'pidof' { if ($tel.Pids.ContainsKey($t[1])) { return $tel.Pids[$t[1]] }; return '' }
        'dumpsys' {
            if ($t[1] -eq 'battery') {
                # Como BatteryService: set/unplug paran las lecturas de verdad hasta reset.
                $b = $tel.Bateria
                if ($t[2] -eq 'set' -and $t[3] -eq 'level') { $b.Nivel = [int]$t[4]; $b.Parada = $true; return '' }
                if ($t[2] -eq 'unplug') { $b.Cargador = $false; $b.Parada = $true; return '' }
                if ($t[2] -eq 'reset') { $b.Nivel = $b.Real; $b.Cargador = $true; $b.Parada = $false; return '' }
                return "Current Battery Service state:`n$(if ($b.Parada) { "  (UPDATES STOPPED -- use 'reset' to restart)`n" })  AC powered: $(if ($b.Cargador) { 'true' } else { 'false' })`n  USB powered: false`n  level: $($b.Nivel)`n  scale: 100`n"
            }
            $app = $t[2]
            if (-not $tel.Apps.ContainsKey($app)) { return "Activity Resolver Table:`n  Non-Data Actions:`n" }
            # Como el de Android 14: lo que declara, los de instalacion, y por
            # usuario los que concede el usuario (el perfil de trabajo, otro).
            $runtime = ($tel.Permisos.Keys | ForEach-Object { "        ${_}: granted=$(([string]$tel.Permisos[$_].Concedido).ToLower()), flags=[ $($tel.Permisos[$_].Flags -join '|')]`n" }) -join ''
            return "Packages:`n  Package [$app] (5c1a2b):`n    userId=10123`n    versionCode=42 minSdk=26 targetSdk=34`n    versionName=1.4.2`n" +
                   "    firstInstallTime=2026-12-09 09:58:11`n    lastUpdateTime=2026-12-09 10:01:00`n" +
                   "    requested permissions:`n$(($tel.Pedidos | ForEach-Object { "      $_`n" }) -join '')" +
                   "    install permissions:`n      android.permission.INTERNET: granted=true`n" +
                   "    User 0: ceDataInode=8812 installed=true hidden=false suspended=false stopped=false`n      gids=[3003]`n      runtime permissions:`n$runtime" +
                   "    User 10: ceDataInode=9900 installed=true`n      runtime permissions:`n        android.permission.CAMERA: granted=true, flags=[ USER_SET ]`n" +
                   "Hidden system packages:`n  Package [$app] (77aa):`n    versionCode=1 minSdk=21 targetSdk=21`n    versionName=0.1`n"
        }
        'pm' {
            # Lo que dice PackageManagerShellCommand: nada si sale bien.
            $app = $t[2]; $p = $t[3]
            if (-not $tel.Apps.ContainsKey($app)) { return "Exception occurred while executing '$($t[1])':`njava.lang.IllegalArgumentException: Unknown package: $app" }
            if ($t[1] -eq 'clear-permission-flags' -and $tel.SinFlags) { return "Unknown command: clear-permission-flags" }
            if ($tel.Pedidos -notcontains $p) { return "Exception occurred while executing '$($t[1])':`njava.lang.SecurityException: Package $app has not requested permission $p" }
            if (-not $tel.Permisos.Contains($p)) { return "Exception occurred while executing '$($t[1])':`njava.lang.SecurityException: Permission $p requested by $app is not a changeable permission type" }
            if ($t[1] -eq 'grant') { $tel.Permisos[$p].Concedido = $true; return '' }
            if ($t[1] -eq 'revoke') { $tel.Permisos[$p].Concedido = $false; return '' }
            if ($t[1] -eq 'clear-permission-flags') {
                $quitar = @($t[4..($t.Count - 1)] | ForEach-Object { $_.ToUpper() -replace '-', '_' })
                $tel.Permisos[$p].Flags = @($tel.Permisos[$p].Flags | Where-Object { $quitar -notcontains $_ })
                return ''
            }
        }
    }
    return "/system/bin/sh: $($t[0]): inaccessible or not found"
}
Describe "Ajustes del telefono para probar (opcion 68)" {

    $arch = '/data/local/tmp/criisdevkit-ajustes.txt'
    function Pedido { param([hashtable]$P) $q = @{} + $P; $paq = $q['Paquete']; $q.Remove('Paquete'); (Get-AndroidAjustesPedidos -Pedido $q -Paquete $paq).Cambios }

    Context "lo que se pide, antes de tocar el telefono" {
        It "cada ajuste, en lo que entiende Android" {
            $c = Pedido @{ Tema = 'oscuro'; Letra = '1,3'; Red = 'no'; Animaciones = 'no'; Idioma = 'es_ES, en'; Paquete = 'com.empresa.app' }
            (@($c.Keys | ForEach-Object { "$_=$($c[$_])" }) -join ' ') |
                Should Be 'tema=yes letra=1.3 red=enabled anim.window_animation_scale=0 anim.transition_animation_scale=0 anim.animator_duration_scale=0 idioma:com.empresa.app=es-ES,en'
        }
        It "y los de volver: claro, auto, letra normal, con red, con animaciones, el idioma del telefono" {
            (Pedido @{ Tema = 'Claro' })['tema'] | Should Be 'no'
            (Pedido @{ Tema = 'auto' })['tema'] | Should Be 'auto'
            (Pedido @{ Letra = 'normal' })['letra'] | Should Be '1.0'
            (Pedido @{ Letra = '0.85' })['letra'] | Should Be '0.85'
            (Pedido @{ Red = 'si' })['red'] | Should Be 'disabled'
            (Pedido @{ Animaciones = 'si' })['anim.animator_duration_scale'] | Should Be '1'
            $c = Pedido @{ Idioma = 'sistema'; Paquete = 'com.empresa.app' }
            $c.Contains('idioma:com.empresa.app') | Should Be $true
            $c['idioma:com.empresa.app'] | Should Be ''
        }
        It "lo que no se entiende es un error y no se cambia nada" {
            $p = Get-AndroidAjustesPedidos -Pedido @{ Tema = 'negro'; Letra = '3'; Red = 'quizas'; Animaciones = 'pocas'; Idioma = 'espanol!' } -Paquete 'com.empresa.app'
            $p.Cambios.Count | Should Be 0
            ($p.Errores -join '|') | Should Match "^Tema: .*'negro'.*\|Letra: .*'3'.*\|Red: .*'quizas'.*\|Animaciones: .*'pocas'.*\|Idioma: .*'espanol!'"
            (Get-AndroidAjustesPedidos -Pedido @{ Letra = '0,4' }).Errores.Count | Should Be 1
            (Get-AndroidAjustesPedidos -Pedido @{ Letra = 'grande' }).Errores.Count | Should Be 1
        }
        It "el idioma sin saber de que app es un error" {
            (Get-AndroidAjustesPedidos -Pedido @{ Idioma = 'es' }).Errores[0] | Should Match 'no se sabe de que app'
        }
    }

    Context "lo que se elige en el menu (68)" {
        It "numeros, comas, 'i' y 'r'" {
            ((ConvertFrom-AndroidAjustesEleccion -Texto '1 6').Argumentos -join ' ') | Should Be '-Tema oscuro -Red no'
            ((ConvertFrom-AndroidAjustesEleccion -Texto '3,8').Argumentos -join ' ') | Should Be '-Letra 1.3 -Animaciones no'
            ((ConvertFrom-AndroidAjustesEleccion -Texto 'R').Argumentos -join ' ') | Should Be '-Restaurar'
            $e = ConvertFrom-AndroidAjustesEleccion -Texto '2 i'
            ($e.Argumentos -join ' ') | Should Be '-Tema claro'
            $e.PideIdioma | Should Be $true
            $v = ConvertFrom-AndroidAjustesEleccion -Texto ''
            "$($v.Argumentos.Count)|$($v.PideIdioma)|$($v.Error)" | Should Be '0|False|'
            ((ConvertFrom-AndroidAjustesEleccion -Texto '1 1').Argumentos -join ' ') | Should Be '-Tema oscuro'
        }
        It "dos que se contradicen, la 'r' con otras o algo que no existe: error" {
            (ConvertFrom-AndroidAjustesEleccion -Texto '1 2').Error | Should Match 'se contradicen'
            (ConvertFrom-AndroidAjustesEleccion -Texto '3 5').Error | Should Match 'se contradicen'
            (ConvertFrom-AndroidAjustesEleccion -Texto 'r 1').Error | Should Match 'va sola'
            (ConvertFrom-AndroidAjustesEleccion -Texto '1 x').Error | Should Be "No hay opcion 'x': elige numeros del 1 al 11, 'i', 'g' o 'r'."
        }
        It "cada numero del menu es un ajuste que el comando entiende" {
            foreach ($n in @((Get-AndroidAjustesMenuMapa).Keys)) {
                $a = @((ConvertFrom-AndroidAjustesEleccion -Texto "$n").Argumentos)
                $p = @{}; for ($i = 0; $i -lt $a.Count; $i += 2) { $p[$a[$i].TrimStart('-')] = $a[$i + 1] }
                $r = Get-AndroidAjustesPedidos -Pedido $p
                "$n|$($r.Errores.Count)|$($r.Cambios.Count -gt 0)" | Should Be "$n|0|True"
            }
        }
    }

    Context "con un telefono (de mentira)" {
        Mock Invoke-AndroidShell { Invoke-TelefonoFalso -Argumentos $Argumentos }

        It "cambia, apunta como estaba, y -Restaurar lo deja exactamente igual que al principio" {
            Nuevo-Telefono
            $inicio = ($script:Tel.Ajustes.Keys | Sort-Object | ForEach-Object { "$_=$($script:Tel.Ajustes[$_])" }) -join ';'
            $c = Pedido @{ Tema = 'oscuro'; Letra = '1.3'; Red = 'no'; Animaciones = 'no'; Idioma = 'ar'; Paquete = 'com.empresa.app' }
            $f = @(Set-AndroidAjustesPrueba -Adb 'adb' -Serie 'emulator-5554' -Cambios $c)
            $f.Count | Should Be 7
            @($f | Where-Object { -not $_.Ok }).Count | Should Be 0
            "$($script:Tel.Noche)|$($script:Tel.Ajustes['system/font_scale'])|$($script:Tel.Avion)|$($script:Tel.Ajustes['global/transition_animation_scale'])|$($script:Tel.Apps['com.empresa.app'])" |
                Should Be 'yes|1.3|enabled|0|ar'
            # Lo de antes, tal cual: 'null' es "nunca se toco" (y asi se devuelve).
            $script:Tel.Archivos[$arch] | Should Be "tema=no`nletra=null`nred=disabled`nanim.window_animation_scale=1.0`nanim.transition_animation_scale=null`nanim.animator_duration_scale=null`nidioma:com.empresa.app=`n"

            $r = @(Restore-AndroidAjustesPrueba -Adb 'adb' -Serie 'emulator-5554')
            $r.Count | Should Be 7
            @($r | Where-Object { -not $_.Ok }).Count | Should Be 0
            "$($script:Tel.Noche)|$($script:Tel.Avion)|$($script:Tel.Apps['com.empresa.app'])" | Should Be 'no|disabled|'
            # Lo que nunca se toco vuelve a no estar (borrado, no puesto a 1).
            (($script:Tel.Ajustes.Keys | Sort-Object | ForEach-Object { "$_=$($script:Tel.Ajustes[$_])" }) -join ';') | Should Be $inicio
            $script:Tel.Archivos.ContainsKey($arch) | Should Be $false
        }

        It "apunta ANTES de cambiar nada" {
            Nuevo-Telefono
            [void](Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'oscuro' }))
            $l = @($script:Tel.Llamadas)
            $apunta = [array]::IndexOf($l, @($l | Where-Object { $_ -like 'printf *' })[0])
            $cambia = [array]::IndexOf($l, "cmd uimode night 'yes'")
            $apunta | Should BeGreaterThan -1
            $cambia | Should BeGreaterThan $apunta
        }

        It "cambiar dos veces no pierde el de antes del kit" {
            Nuevo-Telefono
            [void](Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'oscuro' }))
            [void](Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'auto' }))
            $script:Tel.Archivos[$arch] | Should Be "tema=no`n"
            [void](Restore-AndroidAjustesPrueba -Adb 'adb' -Serie 's')
            $script:Tel.Noche | Should Be 'no'
        }

        It "lo que vuelve a quedar como estaba deja de estar apuntado" {
            Nuevo-Telefono
            [void](Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'oscuro'; Letra = '2' }))
            [void](Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'claro' }))
            $script:Tel.Archivos[$arch] | Should Be "letra=null`n"
            # La letra: 1 es lo mismo que "nunca se toco".
            [void](Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Letra = 'normal' }))
            $script:Tel.Archivos.ContainsKey($arch) | Should Be $false
        }

        It "si no se puede apuntar como estaba, no cambia nada" {
            Nuevo-Telefono -SinEscribir
            $f = @(Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'oscuro'; Red = 'no' }))
            @($f | Where-Object { $_.Ok }).Count | Should Be 0
            $f[0].Error | Should Match 'no se pudo apuntar'
            "$($script:Tel.Noche)|$($script:Tel.Avion)" | Should Be 'no|disabled'
            @($script:Tel.Llamadas | Where-Object { $_ -match "night 'yes'|airplane-mode enable" }).Count | Should Be 0
        }

        It "si el telefono no deja cambiarlo, se dice, y no queda apuntado como un cambio" {
            Nuevo-Telefono -TemaBloqueado
            $f = @(Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'oscuro' }))
            "$($f[0].Ok)|$($f[0].Error)" | Should Be 'False|el telefono no lo cambio'
            $script:Tel.Archivos.ContainsKey($arch) | Should Be $false
        }

        It "un Android viejo: el idioma y la red se explican, y lo demas se cambia igual" {
            Nuevo-Telefono -SinLocale -SinAvion
            $f = @(Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'oscuro'; Red = 'no'; Idioma = 'ar'; Paquete = 'com.empresa.app' }))
            ($f | ForEach-Object { "$($_.Clave)=$($_.Ok)" }) -join ' ' | Should Be 'tema=True red=False idioma:com.empresa.app=False'
            $f[1].Error | Should Match 'el 9 o mas nuevo'
            $f[2].Error | Should Match 'llego en el 13'
            # Es "este Android no lo tiene": el comando lo dice una vez, con la salida.
            ($f | ForEach-Object { [bool]$_.Viejo }) -join ' ' | Should Be 'False True True'
            $script:Tel.Archivos[$arch] | Should Be "tema=no`n"
        }

        It "-Restaurar: lo que no vuelve sigue apuntado; el idioma de una app que ya no esta cuenta como hecho" {
            Nuevo-Telefono
            [void](Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'oscuro'; Idioma = 'ar'; Paquete = 'com.otra.app' }))
            $script:Tel.TemaBloqueado = $true
            $script:Tel.Apps.Remove('com.otra.app')
            $r = @(Restore-AndroidAjustesPrueba -Adb 'adb' -Serie 's')
            ($r | ForEach-Object { "$($_.Clave)=$($_.Ok)" }) -join ' ' | Should Be 'tema=False idioma:com.otra.app=True'
            $script:Tel.Archivos[$arch] | Should Be "tema=no`n"
        }

        It "sin nada apuntado, -Restaurar no toca ningun ajuste" {
            Nuevo-Telefono
            @(Restore-AndroidAjustesPrueba -Adb 'adb' -Serie 's').Count | Should Be 0
            @($script:Tel.Llamadas | Where-Object { $_ -notmatch '^cat ' }).Count | Should Be 0
        }

        It "como esta: lo que cambio el kit sale con el de antes, las animaciones juntas, y el idioma de otras apps tambien" {
            Nuevo-Telefono
            [void](Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'oscuro'; Animaciones = 'no'; Idioma = 'fr'; Paquete = 'com.otra.app' }))
            $e = @(Get-AndroidAjustesEstado -Adb 'adb' -Serie 's' -Paquete 'com.empresa.app')
            ($e | ForEach-Object { "$($_.Nombre)=$($_.Valor)<$($_.Antes)>" }) -join ' | ' |
                Should Be 'Tema=oscuro<claro> | Letra=normal<> | Red=si<> | Animaciones=no<si> | Bateria=la de verdad<> | Ubicacion=<> | Idioma de la app=el del telefono<> | Idioma de com.otra.app=fr<el del telefono>'
            # La app de -Paquete, aunque tambien este apuntada, sale una vez.
            [void](Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Idioma = 'ar'; Paquete = 'com.empresa.app' }))
            (@(Get-AndroidAjustesEstado -Adb 'adb' -Serie 's' -Paquete 'com.empresa.app' | Where-Object { $_.Nombre -like 'Idioma*' } | ForEach-Object { "$($_.Nombre)=$($_.Valor)" }) -join ' | ') |
                Should Be 'Idioma de la app=ar | Idioma de com.otra.app=fr'
        }

        It "como esta, en un Android viejo: lo que no se puede leer sale con su porque" {
            Nuevo-Telefono -SinLocale
            $e = @(Get-AndroidAjustesEstado -Adb 'adb' -Serie 's' -Paquete 'com.empresa.app')
            $i = @($e | Where-Object { $_.Nombre -eq 'Idioma de la app' })[0]
            "$($i.Valor)|$($i.Error)|$($i.Viejo)" | Should Match '^\|.*llego en el 13.*\|True$'
            @($e | Where-Object { $_.Viejo }).Count | Should Be 1
        }
    }

    It "de lo apuntado solo cuentan los ajustes conocidos (un error de cat, o basura, no)" {
        # Una clave desconocida llegaria a Write-AndroidAjuste, que se niega:
        # -Restaurar se cortaria a medias.
        # Un idioma sin app tampoco es un ajuste; y si una clave sale dos veces,
        # vale la primera.
        $g = ConvertFrom-AndroidAjustesGuardados -Texto "cat: /data/local/tmp/x: No such file or directory`nPATH=/system/bin`ntema=no`nidioma:=ar`nidioma:com.empresa.app=`ntema=yes`n"
        (@($g.Keys | ForEach-Object { "$_=$($g[$_])" }) -join ' ') | Should Be 'tema=no idioma:com.empresa.app='
    }

    It "el menu (68) usa la misma eleccion que se prueba aqui" {
        $menu = Get-TextoDelMenu
        $menu | Should Match "Nueva 68 [^\r\n]*\{ Read-OpcionAjustesAndroid \}"
        $menu | Should Match "function Read-OpcionAjustesAndroid \{[\s\S]*?Get-AndroidAjustesMenu[\s\S]*?\`$el = ConvertFrom-AndroidAjustesEleccion -Texto"
    }

    Context "la tabla de ajustes" {
        Mock Invoke-AndroidShell { Invoke-TelefonoFalso -Argumentos $Argumentos }

        It "las claves que se apuntan en el telefono no cambian (lo ya apuntado se puede deshacer)" {
            (@($AndroidAjustes | ForEach-Object { Get-AndroidAjusteClaves -Fila $_ -Paquete 'com.x' }) -join ' ') |
                Should Be 'tema letra red anim.window_animation_scale anim.transition_animation_scale anim.animator_duration_scale bateria ubicacion idioma:com.x'
        }

        It "cada ajuste tiene su parametro en Start-AndroidSettings, y no sobra ninguno" {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-KitScript -Nombre 'Start-AndroidSettings.ps1'), [ref]$null, [ref]$null)
            $params = @($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
            $deAjuste = @($params | Where-Object { @('Restaurar', 'Paquete', 'Path', 'Usb', 'Serie') -notcontains $_ })
            (@($deAjuste | Sort-Object) -join ' ') | Should Be (@($AndroidAjustes | ForEach-Object { $_.Param } | Sort-Object) -join ' ')
        }

        It "con -Idioma y sin -Paquete, la app sale del proyecto ANTES de comprobar lo pedido" {
            # Si no, "-Idioma ar" a secas diria que no se sabe de que app.
            (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidSettings.ps1') -Raw) |
                Should Match "\`$_\.Clase -eq 'locale' -and \`$pide\.ContainsKey\(\`$_\.Param\)[^\r\n]*IsNullOrWhiteSpace\(\`$Paquete\)[\s\S]*?\`$Paquete = Get-AndroidPaqueteDelProyecto -Path \`$Path[\s\S]*?\`$pedido = Get-AndroidAjustesPedidos -Pedido \`$pide -Paquete \`$Paquete"
        }

        It "anadir un ajuste es anadir una fila: se entiende, se cambia, se ensena, se deshace y sale en el menu" {
            $antes = $script:AndroidAjustes
            try {
                # Un ajuste que no existe (mostrar los toques en pantalla), solo en la tabla.
                $script:AndroidAjustes = @($antes) + [PSCustomObject]@{
                    Id = 'toques'; Nombre = 'Toques'; Param = 'Toques'; Clase = 'setting'; Ns = 'system'; Settings = @('show_touches')
                    Valores = [ordered]@{ no = '0'; si = '1' }; PorDefecto = '0'; Mixto = 'a medias'; Ayuda = 'no o si'
                    Menu = [ordered]@{ '12' = @('si', 'ver los toques') }
                }
                Nuevo-Telefono
                $p = Get-AndroidAjustesPedidos -Pedido @{ Toques = 'SI' }
                (@($p.Cambios.Keys | ForEach-Object { "$_=$($p.Cambios[$_])" }) -join ' ') | Should Be 'toques=1'
                $f = @(Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios $p.Cambios)
                "$($f[0].Ok)|$($script:Tel.Ajustes['system/show_touches'])|$($script:Tel.Archivos[$arch])" | Should Be "True|1|toques=null`n"
                $e = @(Get-AndroidAjustesEstado -Adb 'adb' -Serie 's' | Where-Object { $_.Nombre -eq 'Toques' })[0]
                "$($e.Valor)|$($e.Antes)" | Should Be 'si|no'
                (ConvertFrom-AndroidAjustesEleccion -Texto '12').Argumentos -join ' ' | Should Be '-Toques si'
                (ConvertFrom-AndroidAjustesEleccion -Texto '13').Error | Should Match 'del 1 al 12,'
                @(Get-AndroidAjustesMenu) -join "`n" | Should Match '12 ver los toques'
                @(Restore-AndroidAjustesPrueba -Adb 'adb' -Serie 's')[0].Ok | Should Be $true
                $script:Tel.Ajustes.ContainsKey('system/show_touches') | Should Be $false
                (Get-AndroidAjustesPedidos -Pedido @{ Toques = 'a ratos' }).Errores[0] | Should Be "Toques: no o si; no 'a ratos'."
            }
            finally { $script:AndroidAjustes = $antes }
        }

        It "el menu ensena lo de la tabla" {
            $l = @(Get-AndroidAjustesMenu)
            $l[0] | Should Be '     1 tema oscuro      2 tema claro'
            $l[1] | Should Match '^     3 letra grande\s+4 letra la mas grande\s+5 letra normal$'
            ($l -contains '     10 bateria baja (15%)  11 bateria de verdad') | Should Be $true
            $l[-2] | Should Match '^     i idioma de la app\s+g ubicacion GPS \(emulador\)$'
            $l[-1] | Should Match '^     r dejarlo todo como estaba\s+Intro: solo ver como esta$'
        }
    }

    Context "la bateria y la ubicacion" {
        Mock Invoke-AndroidShell { Invoke-TelefonoFalso -Argumentos $Argumentos }
        # La consola del emulador: apunta lo que se le pide (geo fix).
        Mock Invoke-AndroidEmu { $script:Tel.Llamadas.Add('emu ' + ($Argumentos -join ' ')); 'OK' }

        It "lo que se pide: un nivel (con o sin %) o 'real'; latitud,longitud o 'fabrica'; lo demas, error" {
            (Pedido @{ Bateria = '15%' })['bateria'] | Should Be '15'
            (Pedido @{ Bateria = 'REAL' })['bateria'] | Should Be 'real'
            (Pedido @{ Ubicacion = ' 19.4326 , -99.1332 ' })['ubicacion'] | Should Be '19.4326,-99.1332'
            (Pedido @{ Ubicacion = 'fabrica' })['ubicacion'] | Should Be $AndroidUbicacionFabrica
            foreach ($mal in @(@{ Bateria = '101' }, @{ Bateria = 'baja' }, @{ Ubicacion = '19,43,-99,13' }, @{ Ubicacion = '95,10' }, @{ Ubicacion = 'Madrid' })) {
                @((Get-AndroidAjustesPedidos -Pedido $mal).Errores).Count | Should Be 1
            }
        }

        It "en el menu: 10 y 11 la bateria; g pregunta la ubicacion" {
            ((ConvertFrom-AndroidAjustesEleccion -Texto '10').Argumentos -join ' ') | Should Be '-Bateria 15'
            $e = ConvertFrom-AndroidAjustesEleccion -Texto '11 g'
            "$($e.Argumentos -join ' ')|$($e.PideUbicacion)|$($e.PideIdioma)" | Should Be '-Bateria real|True|False'
        }

        It "la bateria: un nivel sin cargador; se ve; -Restaurar la deja leyendo la de verdad" {
            Nuevo-Telefono
            $f = @(Set-AndroidAjustesPrueba -Adb 'adb' -Serie 'emulator-5554' -Cambios (Pedido @{ Bateria = '15' }))
            "$($f[0].Ok)|$($script:Tel.Bateria.Nivel)|$($script:Tel.Bateria.Cargador)|$($script:Tel.Archivos[$arch])" | Should Be "True|15|False|bateria=real`n"
            $e = @(Get-AndroidAjustesEstado -Adb 'adb' -Serie 'emulator-5554' | Where-Object { $_.Nombre -eq 'Bateria' })[0]
            "$($e.Valor)|$($e.Antes)" | Should Be '15%, sin cargador|la de verdad'
            @(Restore-AndroidAjustesPrueba -Adb 'adb' -Serie 'emulator-5554')[0].Ok | Should Be $true
            "$($script:Tel.Bateria.Parada)|$($script:Tel.Bateria.Nivel)|$($script:Tel.Archivos.ContainsKey($arch))" | Should Be 'False|85|False'
        }

        It "la ubicacion: geo fix con la LONGITUD primero, se apunta, y -Restaurar vuelve a la de fabrica" {
            Nuevo-Telefono
            $f = @(Set-AndroidAjustesPrueba -Adb 'adb' -Serie 'emulator-5554' -Cambios (Pedido @{ Ubicacion = '19.4326,-99.1332' }))
            $f[0].Ok | Should Be $true
            ($script:Tel.Llamadas -contains 'emu geo fix -99.1332 19.4326') | Should Be $true
            "$($script:Tel.Archivos[$AndroidUbicacionArchivo])|$($script:Tel.Archivos[$arch])" | Should Be "19.4326,-99.1332`n|ubicacion=fabrica`n"
            $e = @(Get-AndroidAjustesEstado -Adb 'adb' -Serie 'emulator-5554' | Where-Object { $_.Nombre -eq 'Ubicacion' })[0]
            "$($e.Valor)|$($e.Antes)" | Should Be '19.4326,-99.1332|la de fabrica del emulador'
            @(Restore-AndroidAjustesPrueba -Adb 'adb' -Serie 'emulator-5554')[0].Ok | Should Be $true
            ($script:Tel.Llamadas -contains 'emu geo fix -122.084 37.4219983') | Should Be $true
            "$($script:Tel.Archivos.ContainsKey($AndroidUbicacionArchivo))|$($script:Tel.Archivos.ContainsKey($arch))" | Should Be 'False|False'
        }

        It "en un movil de verdad la ubicacion no se puede: lo dice, no la apunta y no toca el emulador" {
            Nuevo-Telefono
            $f = @(Set-AndroidAjustesPrueba -Adb 'adb' -Serie 'ABC123' -Cambios (Pedido @{ Ubicacion = '19.4326,-99.1332' }))
            "$($f[0].Ok)|$($f[0].Error)" | Should Match '^False\|solo en el emulador'
            $script:Tel.Archivos.ContainsKey($arch) | Should Be $false
            @($script:Tel.Llamadas | Where-Object { $_ -like 'emu *' }).Count | Should Be 0
        }

        It "como se ensenan" {
            Format-AndroidAjuste -Tipo bateria -Valores @{ bateria = 'real' } | Should Be 'la de verdad'
            Format-AndroidAjuste -Tipo bateria -Valores @{ bateria = '5' } | Should Be '5%, sin cargador'
            Format-AndroidAjuste -Tipo ubicacion -Valores @{ ubicacion = 'fabrica' } | Should Be 'la de fabrica del emulador'
            Format-AndroidAjuste -Tipo ubicacion -Valores @{ ubicacion = '40.4168,-3.7038' } | Should Be '40.4168,-3.7038'
        }
    }

    Context "como se ensena cada valor" {
        It "letra, tema y animaciones a medias" {
            Format-AndroidAjuste -Tipo letra -Valores @{ letra = 'null' } | Should Be 'normal'
            Format-AndroidAjuste -Tipo letra -Valores @{ letra = '1.30' } | Should Be 'x1.3'
            Format-AndroidAjuste -Tipo letra -Valores @{ letra = '0.85' } | Should Be 'x0.85'
            Format-AndroidAjuste -Tipo tema -Valores @{ tema = 'custom_bedtime' } | Should Be 'programado'
            Format-AndroidAjuste -Tipo red -Valores @{ red = 'enabled' } | Should Be 'no (modo avion)'
            Format-AndroidAjuste -Tipo animaciones -Valores @{ a = '0.5'; b = '0'; c = '0' } | Should Be 'a otra velocidad'
            Format-AndroidAjuste -Tipo animaciones -Valores @{ a = 'null'; b = '1'; c = '1.0' } | Should Be 'si'
        }
    }

    Context "lo que llega al telefono, pasando de verdad por Windows" {
        $exe = Join-Path $RaizTmp 'adb-falso\adb.exe'
        New-Item -ItemType Directory -Path (Split-Path -Parent $exe) -Force | Out-Null
        if (-not (Test-Path -LiteralPath $exe)) {
            Add-Type -OutputAssembly $exe -OutputType ConsoleApplication -TypeDefinition @'
public static class AdbFalso { public static void Main(string[] a) { foreach (var x in a) System.Console.WriteLine("ARG<" + x + ">"); } }
'@
        }
        $script:Enviado = $null
        Mock Invoke-AndroidShell { if ($Argumentos[0] -eq 'printf') { $script:Enviado = $Argumentos }; return '' }
        function Recibido { param([string[]]$Args_)
            $o = (Invoke-NativeCommand -FilePath $exe -Arguments (@('-s', 'emulator-5554', 'shell') + $Args_) -Quiet).Output
            $a = @([regex]::Matches($o, 'ARG<(.*?)>\r?\n') | ForEach-Object { $_.Groups[1].Value })
            Split-ShTelefono (($a | Select-Object -Skip 3) -join ' ')
        }

        It "lo apuntado llega como un printf con su > (y no como texto)" {
            $g = [ordered]@{ 'tema' = 'no'; 'idioma:com.empresa.app' = '' }
            [void](Save-AndroidAjustesGuardados -Adb 'adb' -Serie 's' -Guardados $g)
            ((Recibido $script:Enviado) -join '|') | Should Be 'printf|%s\n|tema=no|idioma:com.empresa.app=|<>>|/data/local/tmp/criisdevkit-ajustes.txt'
        }
    }

    It "lo que no se entiende se dice y sale con 1, sin llegar a adb; y -Letra 1,3 llega entera" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-AndroidSettings.ps1') -Tema negro -Letra '1,3' 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match 'Tema: oscuro, claro o auto'
        $o | Should Not Match 'Letra:'
        $o | Should Not Match 'No esta adb'
    }

    It "-Restaurar va solo" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-AndroidSettings.ps1') -Restaurar -Tema oscuro 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match '-Restaurar va solo'
    }
}

Describe "Informe de la app para un ticket (opcion 64)" {

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $utf8 = New-Object System.Text.UTF8Encoding($false)

    # Un registro como el de "logcat -d -v threadtime -b main,system,crash": la
    # app en un proceso viejo (3999, que el sistema dice que arranco y murio),
    # un crash en otro (4100) con una linea del sistema EN MEDIO de su traza
    # (pasa al mezclar buffers), la app abierta ahora (4321), otra app que se
    # llama casi igual, y secretos que no deben salir.
    $logTodo = @(
        '--------- beginning of main'
        '12-09 10:00:00.000   500   520 I ActivityManager: Start proc 3999:com.empresa.app/u0a80 for activity {com.empresa.app/com.empresa.app.MainActivity}'
        '12-09 10:00:01.000  3999  3999 D MainActivity: arranque viejo'
        '12-09 10:00:02.000   777   777 I OtraApp: soy com.empresa.app2, no la tuya'
        '12-09 10:00:03.000  3999  4010 D OkHttp: Authorization: Bearer eyJhbGciOi.secreto'
        '12-09 10:00:04.000   500   520 I ActivityManager: Process com.empresa.app (pid 3999) has died: fg TOP'
        '12-09 10:01:00.000  4100  4100 E AndroidRuntime: FATAL EXCEPTION: main'
        '12-09 10:01:00.000   500   530 W ActivityTaskManager:   Force finishing activity com.empresa.app/.MainActivity'
        '12-09 10:01:00.000  4100  4100 E AndroidRuntime: Process: com.empresa.app, PID: 4100'
        "12-09 10:01:00.000  4100  4100 E AndroidRuntime: java.lang.IllegalStateException: Configuraci$([char]0xF3)n rota"
        '12-09 10:01:00.000  4100  4100 E AndroidRuntime: 	at com.empresa.app.MainActivity.onCreate(MainActivity.kt:42)'
        '12-09 10:01:00.000  4100  4100 E AndroidRuntime: Caused by: java.io.IOException: http://usuario:clave@api.empresa/datos'
        '12-09 10:02:00.000  4321  4321 I MainActivity: ahora si'
        '12-09 10:02:01.000   888   888 I Otra: http://usuario:clave@proxy.empresa:8080 y Cookie: sesion=abc123'
        '12-09 10:02:02.000   500   520 I ActivityTaskManager: Displayed com.empresa.app/.MainActivity: +350ms'
    ) -join "`n"
    # El buffer de crash solo: ahi la traza va seguida.
    $logCrash = (@('--------- beginning of crash') + @($logTodo -split "`n" | Where-Object { $_ -match ' 4100 E AndroidRuntime: ' })) -join "`n"
    $png = [byte[]](0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0xFF)

    function Leer-Zip {
        param([string]$Zip)
        $z = [IO.Compression.ZipFile]::OpenRead($Zip)
        try {
            $d = [ordered]@{}
            # Por orden de bytes: Sort-Object ordena segun el idioma y se salta el guion.
            $nombres = [string[]]@($z.Entries | ForEach-Object { $_.FullName }); [Array]::Sort($nombres, [StringComparer]::Ordinal)
            foreach ($e in @($nombres | ForEach-Object { $z.GetEntry($_) })) {
                $r = New-Object IO.StreamReader($e.Open(), [Text.Encoding]::UTF8)
                try { $d[$e.FullName] = $r.ReadToEnd() } finally { $r.Dispose() }
            }
            return $d
        }
        finally { $z.Dispose() }
    }

    Context "lo que se lee del telefono" {
        It "getprop, con valores con espacios o vacios" {
            $p = ConvertFrom-Getprop -Texto "[ro.product.model]: [Pixel 7 Pro]`r`n[persist.sys.locale]: []`n[ro.build.version.sdk]: [34]`nbasura"
            "$($p['ro.product.model'])|$($p['persist.sys.locale'])|$($p['ro.build.version.sdk'])|$($p.Count)" | Should Be 'Pixel 7 Pro||34|3'
        }
        It "dumpsys package: el primer bloque de la app, no el de la version de sistema que hay debajo" {
            Nuevo-Telefono
            $a = ConvertFrom-DumpsysPackage -Texto (Invoke-TelefonoFalso -Argumentos @('dumpsys', 'package', 'com.empresa.app')) -Paquete 'com.empresa.app'
            "$($a.Version)|$($a.Codigo)|$($a.MinSdk)|$($a.TargetSdk)|$($a.Instalada)|$($a.Actualizada)" | Should Be '1.4.2|42|26|34|2026-12-09 09:58:11|2026-12-09 10:01:00'
            ConvertFrom-DumpsysPackage -Texto "Activity Resolver Table:`n" -Paquete 'com.empresa.app' | Should BeNullOrEmpty
        }
        It "dumpsys package: un dato que falta en el bloque de la app no se coge del de debajo" {
            $t = "Packages:`n  Package [com.x] (1):`n    versionCode=5`n  Package [com.x] (2):`n    versionCode=1`n    versionName=0.1`n"
            $a = ConvertFrom-DumpsysPackage -Texto $t -Paquete 'com.x'
            "$($a.Codigo)|$($a.Version)" | Should Be '5|'
        }
        It "un emulador se reconoce por su serie o por sus propiedades (conectado como localhost:5555)" {
            Mock Invoke-AndroidShell { Invoke-TelefonoFalso -Argumentos $Argumentos }
            Nuevo-Telefono; $script:Tel.Props.Remove('ro.kernel.qemu')
            (Get-AndroidInformeDatos -Adb 'adb' -Serie 'emulator-5554').Emulador | Should Be $true
            (Get-AndroidInformeDatos -Adb 'adb' -Serie 'R58M123ABC').Emulador | Should Be $false
            $script:Tel.Props['ro.boot.qemu'] = '1'
            (Get-AndroidInformeDatos -Adb 'adb' -Serie 'localhost:5555').Emulador | Should Be $true
            $script:Tel.Props.Remove('ro.boot.qemu'); $script:Tel.Props['ro.kernel.qemu'] = '1'
            (Get-AndroidInformeDatos -Adb 'adb' -Serie 'localhost:5555').Emulador | Should Be $true
        }
        It "wm size / density: la de fabrica, y la cambiada si la hay" {
            ConvertFrom-WmSalida -Texto 'Physical size: 1080x2400' | Should Be '1080x2400'
            ConvertFrom-WmSalida -Texto "Physical density: 420`r`nOverride density: 480" -Unidad ' dpi' | Should Be '480 dpi (de fabrica 420 dpi)'
            ConvertFrom-WmSalida -Texto "Physical density: 420`nOverride density: 420" -Unidad ' dpi' | Should Be '420 dpi'
            ConvertFrom-WmSalida -Texto 'error' | Should BeNullOrEmpty
        }
    }

    Context "lo de la app dentro del registro entero" {
        It "sus procesos (los de ahora, los que arrancaron y el del crash) y lo que la nombra; ni otras apps ni la que se llama casi igual" {
            $l = @(Select-LogcatApp -Texto $logTodo -Paquete 'com.empresa.app' -Pids @(4321))
            # El proceso de cada linea y el principio de su mensaje.
            ($l | ForEach-Object { $msg = ($_ -split ': ', 2)[1].Trim(); ($_ -split '\s+')[2] + ':' + $msg.Substring(0, [Math]::Min(10, $msg.Length)) }) -join ' | ' |
                Should Be '500:Start proc | 3999:arranque v | 3999:Authorizat | 500:Process co | 4100:FATAL EXCE | 500:Force fini | 4100:Process: c | 4100:java.lang. | 4100:at com.emp | 4100:Caused by: | 4321:ahora si | 500:Displayed '
        }
        It "sin -Pids, la abierta ahora no se reconoce (no hay otra forma de saberlo)" {
            @(Select-LogcatApp -Texto $logTodo -Paquete 'com.empresa.app' | Where-Object { $_ -match 'ahora si' }).Count | Should Be 0
        }
    }

    It "se enmascaran las claves de URL y las cabeceras Authorization y Cookie; lo demas no" {
        $t = Protect-AndroidInformeTexto -Texto "a`nD OkHttp: Authorization: Bearer eyJ.abc`nD OkHttp: authorization: basic dXNlcjpwYXNz`nI x: http://usuario:clave@proxy:8080/ruta`nD OkHttp: Set-Cookie: sesion=abc; Path=/`nI normal: nada que ver"
        $t | Should Be "a`nD OkHttp: Authorization: Bearer ***`nD OkHttp: authorization: basic ***`nI x: http://usuario:***@proxy:8080/ruta`nD OkHttp: Set-Cookie: ***`nI normal: nada que ver"
    }

    It "donde se guarda: junto a los informes, por la app y la fecha; o donde se diga" {
        $h = [datetime]'2026-12-09 10:15:02'
        Get-AndroidInformeFile -Paquete 'com.empresa.app' -BaseDir 'C:\inf' -Ahora $h | Should Be 'C:\inf\android-com.empresa.app-20261209-101502.zip'
        Get-AndroidInformeFile -BaseDir 'C:\inf' -Ahora $h | Should Be 'C:\inf\android-20261209-101502.zip'
        Get-AndroidInformeFile -Salida '"D:\tickets"' -Paquete 'com.x' -Ahora $h | Should Be 'D:\tickets\android-com.x-20261209-101502.zip'
        Get-AndroidInformeFile -Salida 'D:\tickets\4821.zip' -Paquete 'com.x' | Should Be 'D:\tickets\4821.zip'
        # Sin -BaseDir, la carpeta de los informes ($KitInformesDir: aqui, una temporal).
        (Get-AndroidInformeFile -Ahora $h) | Should Be ([IO.Path]::Combine($KitInformesDir, 'android-20261209-101502.zip'))
    }

    It "en la carpeta de los informes se quedan los 20 ultimos (de cualquier app); lo demas, y lo abierto, no se toca" {
        $inf = Join-Path $RaizTmp 'informes'
        New-Item -ItemType Directory -Path $inf -Force | Out-Null
        $hace = (Get-Date).AddDays(-60)
        foreach ($i in 1..23) {
            $f = Join-Path $inf $(if ($i % 3) { "android-com.app$($i % 2)-202610{0:00}-120000.zip" -f $i } else { "android-202610{0:00}-120000.zip" -f $i })
            [IO.File]::WriteAllText($f, 'x'); [IO.File]::SetLastWriteTime($f, $hace.AddDays($i))
        }
        foreach ($n in 'android-notas.zip', 'doctor-20261001-120000.json', 'mio.zip') { $f = Join-Path $inf $n; [IO.File]::WriteAllText($f, 'x'); [IO.File]::SetLastWriteTime($f, $hace) }
        # El mas viejo, abierto (en otra ventana): se queda para la proxima.
        $abierto = [IO.File]::Open((Join-Path $inf 'android-com.app1-20261001-120000.zip'), 'Open', 'Read', 'Read')
        try { Remove-AndroidInformesViejos -Dir $inf | Should Be 2 }
        finally { $abierto.Dispose() }
        $quedan = @(Get-ChildItem -LiteralPath $inf | ForEach-Object { $_.Name })
        "$(@($quedan | Where-Object { $_ -match '^android-.*2026\d{4}-\d{6}\.zip$' }).Count)|$($quedan -contains 'android-com.app1-20261001-120000.zip')|$($quedan -contains 'android-com.app0-20261002-120000.zip')|$($quedan -contains 'android-20261003-120000.zip')" |
            Should Be '21|True|False|False'
        @('android-notas.zip', 'doctor-20261001-120000.json', 'mio.zip' | Where-Object { $quedan -contains $_ }).Count | Should Be 3
    }

    It "el informe (64) solo limpia la carpeta de los informes, no la que diga -Salida" {
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidReport.ps1') -Raw) |
            Should Match 'if \(\[string\]::IsNullOrWhiteSpace\(\$Salida\)\) \{ \[void\]\(Remove-AndroidInformesViejos\) \}'
    }

    Context "la salida de adb, byte a byte (con un .exe de verdad)" {
        # Escribe bytes que se romperian al pasar por texto (\r\n, 0xFF, una tilde
        # en UTF-8), y mucho por la salida de errores: si no se leyera a la vez,
        # se quedaria colgado. Con 'falla', solo un error y codigo 3. Con 'args',
        # dice que argumentos recibio.
        $exe = Join-Path $RaizTmp 'adb-bytes\adb.exe'
        New-Item -ItemType Directory -Path (Split-Path -Parent $exe) -Force | Out-Null
        if (-not (Test-Path -LiteralPath $exe)) {
            Add-Type -OutputAssembly $exe -OutputType ConsoleApplication -TypeDefinition @'
public static class AdbBytes {
    public static int Main(string[] a) {
        if (a.Length > 0 && a[0] == "falla") { System.Console.Error.Write("error: device offline"); return 3; }
        var o = System.Console.OpenStandardOutput();
        if (a.Length > 0 && a[0] == "args") { foreach (var x in a) { var b = System.Text.Encoding.UTF8.GetBytes("<" + x + ">"); o.Write(b, 0, b.Length); } o.Flush(); return 0; }
        System.Console.Error.Write(new string('e', 200000));
        var d = new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0xFF, 0xC3, 0xB3, 0x0A };
        for (int i = 0; i < 20000; i++) o.Write(d, 0, d.Length);
        o.Flush(); return 0;
    }
}
'@
        }
        It "los bytes llegan tal cual, aunque adb llene la salida de errores" {
            $f = Join-Path $RaizTmp 'adb-bytes\salida.bin'
            $r = Save-AdbSalida -Adb $exe -Argumentos @('-s', 'x', 'exec-out', 'screencap', '-p') -Destino $f
            "$($r.Ok)|$($r.Codigo)|$($r.Error.Length)" | Should Be 'True|0|200000'
            $b = [IO.File]::ReadAllBytes($f)
            $b.Length | Should Be (13 * 20000)
            (($b[0..12] | ForEach-Object { $_.ToString('X2') }) -join ' ') | Should Be '89 50 4E 47 0D 0A 1A 0A 00 FF C3 B3 0A'
        }
        It "si falla, dice el error y no deja un archivo a medias" {
            $f = Join-Path $RaizTmp 'adb-bytes\falla.bin'
            $r = Save-AdbSalida -Adb $exe -Argumentos @('falla') -Destino $f
            "$($r.Ok)|$($r.Codigo)|$($r.Error)" | Should Be 'False|3|error: device offline'
            Test-Path -LiteralPath $f | Should Be $false
        }
        It "un argumento con espacios llega entero" {
            $f = Join-Path $RaizTmp 'adb-bytes\args.bin'
            [void](Save-AdbSalida -Adb $exe -Argumentos @('args', 'C:\Mis informes\x.zip', 'b') -Destino $f)
            [IO.File]::ReadAllText($f) | Should Be '<args><C:\Mis informes\x.zip><b>'
        }
    }

    Context "el .zip, con un telefono (de mentira)" {
        Mock Invoke-AndroidShell { Invoke-TelefonoFalso -Argumentos $Argumentos }
        # Lo que adb sacaria byte a byte: el registro, el de crash o la foto.
        Mock Save-AdbSalida {
            $script:Pedidos += , ($Argumentos -join ' ')
            if ($Argumentos -contains 'screencap') { [IO.File]::WriteAllBytes($Destino, $png) }
            elseif ($Argumentos -contains 'crash' -and $Argumentos -notcontains 'main,system,crash') { [IO.File]::WriteAllText($Destino, $logCrash, $utf8) }
            else { [IO.File]::WriteAllText($Destino, $logTodo, $utf8) }
            [PSCustomObject]@{ Ok = $true; Codigo = 0; Error = '' }
        }
        Mock Save-AndroidBugreport { [IO.File]::WriteAllText($Destino, 'PK falso'); $true }
        $dir = Join-Path $RaizTmp 'informes'

        It "con el emulador: todo, y lo que importa en el RESUMEN; sin secretos ni el numero de serie" {
            Nuevo-Telefono; $script:Pedidos = @()
            $antes = @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Filter 'criisdevkit-informe-*' -Directory).Count
            $r = New-AndroidInforme -Adb 'adb' -Serie 'emulator-5554' -Paquete 'com.empresa.app' -Destino (Join-Path $dir 'emu.zip') -Ahora ([datetime]'2026-12-09 10:15:02')
            $z = Leer-Zip $r.Archivo
            ($z.Keys -join ' ') | Should Be 'RESUMEN.txt app.txt crash.txt pantalla.png registro-app.txt registro.txt'
            $res = $z['RESUMEN.txt']
            $res | Should Match 'Modelo     Google sdk_gphone64_x86_64 \(emulador\)'
            $res | Should Match 'Android    14 \(API 34\), x86_64'
            $res | Should Match 'Pantalla   1080x2400, 480 dpi \(de fabrica 420 dpi\)'
            $res | Should Match 'Version    1\.4\.2 \(codigo 42\), minSdk 26, targetSdk 34'
            $res | Should Match 'Abierta    si \(proceso 4321\)'
            $res | Should Match "IllegalStateException: Configuraci$([char]0xF3)n rota"
            $res | Should Match 'Tema\s+claro'
            $res | Should Not Match 'SERIE-PRIVADA'
            $z['registro.txt'] | Should Match 'Bearer \*\*\*'
            $z['registro.txt'] | Should Not Match 'eyJhbGciOi|clave@|abc123'
            $z['registro-app.txt'] | Should Not Match 'com\.empresa\.app2|888'
            $z['app.txt'] | Should Match 'android\.permission\.INTERNET'
            # De su propio buffer: la traza entera, aunque en el registro mezclado
            # haya una linea del sistema en medio.
            $z['crash.txt'] | Should Match '(?s)FATAL EXCEPTION.*Process: com\.empresa\.app.*MainActivity\.kt:42'
            # Tambien en la traza del crash (y en el RESUMEN, que la copia).
            $z['crash.txt'] | Should Match 'usuario:\*\*\*@api'
            $res | Should Not Match 'clave@'
            $r.Crash | Should Match 'MainActivity\.kt:42'
            @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Filter 'criisdevkit-informe-*' -Directory).Count | Should Be $antes
        }

        It "con un movil de verdad no va el registro entero (salvo -TodoElRegistro)" {
            Nuevo-Telefono; $script:Tel.Props.Remove('ro.kernel.qemu')
            $r = New-AndroidInforme -Adb 'adb' -Serie 'R58M123ABC' -Paquete 'com.empresa.app' -Destino (Join-Path $dir 'usb.zip')
            $z = Leer-Zip $r.Archivo
            $z.Contains('registro.txt') | Should Be $false
            $z.Contains('registro-app.txt') | Should Be $true
            $z['RESUMEN.txt'] | Should Match '\(de verdad, por USB\)'
            $z['RESUMEN.txt'] | Should Match 'El registro entero no va'
            $r2 = New-AndroidInforme -Adb 'adb' -Serie 'R58M123ABC' -Paquete 'com.empresa.app' -Destino (Join-Path $dir 'usb.zip') -TodoElRegistro
            (Leer-Zip $r2.Archivo).Contains('registro.txt') | Should Be $true
        }

        It "-Completo anade el bugreport; -SinPantalla no hace la foto" {
            Nuevo-Telefono; $script:Pedidos = @()
            $r = New-AndroidInforme -Adb 'adb' -Serie 'emulator-5554' -Paquete 'com.empresa.app' -Destino (Join-Path $dir 'completo.zip') -Completo -SinPantalla
            $z = Leer-Zip $r.Archivo
            $z.Contains('bugreport.zip') | Should Be $true
            $z.Contains('pantalla.png') | Should Be $false
            @($script:Pedidos | Where-Object { $_ -match 'screencap' }).Count | Should Be 0
        }

        It "sin saber la app: el telefono, el registro y cualquier crash, y lo dice" {
            Nuevo-Telefono
            $r = New-AndroidInforme -Adb 'adb' -Serie 'emulator-5554' -Destino (Join-Path $dir 'sinapp.zip')
            $z = Leer-Zip $r.Archivo
            ($z.Keys -join ' ') | Should Be 'RESUMEN.txt crash.txt pantalla.png registro.txt'
            $z['RESUMEN.txt'] | Should Match 'No se sabe cual'
            $z['RESUMEN.txt'] | Should Match 'ULTIMO CRASH\r\n'
        }

        It "una app que no esta instalada: sin app.txt, y lo dice" {
            Nuevo-Telefono
            $r = New-AndroidInforme -Adb 'adb' -Serie 'emulator-5554' -Paquete 'com.no.esta' -Destino (Join-Path $dir 'noesta.zip')
            $z = Leer-Zip $r.Archivo
            $z.Contains('app.txt') | Should Be $false
            $z['RESUMEN.txt'] | Should Match 'com\.no\.esta no esta instalada'
            @($r.Pasos | Where-Object { $_.Que -eq 'App' })[0].Ok | Should Be $false
        }
    }

    It "el resumen corta un crash largo y dice donde esta entero" {
        $d = [PSCustomObject]@{ Modelo = 'X'; Emulador = $true; Android = '14'; Api = '34'; Abi = $null; Build = $null; Idioma = $null; Pantalla = $null; App = $null; Pids = @() }
        $crash = (1..20 | ForEach-Object { "linea $_" }) -join "`n"
        $t = Format-AndroidInformeResumen -Datos $d -Crash $crash -Version 'x'
        $t | Should Match 'linea 12\r\n  \.\.\. \(8 lineas mas: entero en crash\.txt\)'
        $t | Should Not Match 'linea 13'
    }

    It "la foto de la opcion 66 sale por el mismo camino (byte a byte)" {
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidCapture.ps1') -Raw) | Should Match "Save-AdbSalida -Adb \`$adb -Argumentos @\('-s', \`$serie, 'exec-out', 'screencap', '-p'\)"
    }
}

Describe "Una APK ya hecha desde la opcion 60 (en -Path)" {

    $d = Join-Path $RaizTmp 'apk-suelta'
    New-Item -ItemType Directory -Path (Join-Path $d 'carpeta.apk') -Force | Out-Null
    $apk = Join-Path $d 'la que me pasaron.APK'
    [IO.File]::WriteAllText($apk, 'no es una apk de verdad')
    [IO.File]::WriteAllText((Join-Path $d 'notas.txt'), 'otro archivo')

    It "reconoce una .apk que existe (con espacios, comillas o en mayusculas)" {
        Test-AndroidApkRuta -Ruta $apk | Should Be $true
        Test-AndroidApkRuta -Ruta "`"$apk`"" | Should Be $true
    }
    It "no confunde con una APK: una carpeta, una .apk que no existe, otro archivo o nada" {
        Test-AndroidApkRuta -Ruta (Join-Path $d 'carpeta.apk') | Should Be $false
        Test-AndroidApkRuta -Ruta (Join-Path $d 'no-existe.apk') | Should Be $false
        Test-AndroidApkRuta -Ruta (Join-Path $d 'notas.txt') | Should Be $false
        Test-AndroidApkRuta -Ruta $d | Should Be $false
        Test-AndroidApkRuta -Ruta '' | Should Be $false
    }

    # Sin tocar el SDK: con -Depurar, una APK se corta enseguida diciendo que no se
    # puede depurar. Si -Path no se tomara como APK, diria "No existe la carpeta".
    It "Start-AndroidApp -Path <una .apk> va por el camino de -Apk" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-AndroidApp.ps1') -Path $apk -Depurar 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match 'no se puede depurar'
        $o | Should Not Match 'No existe la carpeta'
    }

    It "el menu (60) dice que vale tambien una .apk" {
        Get-TextoDelMenu | Should Match "Nueva 60 [^\r\n]*\{\s*Read-ProyectoAndroid [^\r\n]*\.apk ya hecha"
    }
}

Describe "Compilar sin red (--offline) si no cambio nada de las dependencias" {

    Mock Write-Host { }
    Mock Write-Log { }

    function Proyecto {
        param([string]$Nombre)
        $p = Join-Path $RaizTmp "offline-$Nombre"
        foreach ($d in 'app\src\main\java', 'app\build\intermediates', 'gradle\wrapper', 'buildSrc\src\main\kotlin', 'feature\login\src') {
            New-Item -ItemType Directory -Path (Join-Path $p $d) -Force | Out-Null
        }
        [IO.File]::WriteAllText((Join-Path $p 'settings.gradle'), "include ':app', ':feature:login'")
        [IO.File]::WriteAllText((Join-Path $p 'build.gradle'), "buildscript { }")
        [IO.File]::WriteAllText((Join-Path $p 'app\build.gradle'), "dependencies { implementation 'a:b:1.0' }")
        [IO.File]::WriteAllText((Join-Path $p 'feature\login\build.gradle.kts'), 'dependencies { }')
        [IO.File]::WriteAllText((Join-Path $p 'gradle\libs.versions.toml'), '[versions]')
        [IO.File]::WriteAllText((Join-Path $p 'gradle\wrapper\gradle-wrapper.properties'), 'distributionUrl=x')
        [IO.File]::WriteAllText((Join-Path $p 'buildSrc\src\main\kotlin\Deps.kt'), 'object Deps { }')
        [IO.File]::WriteAllText((Join-Path $p 'app\src\main\java\Main.java'), 'class Main { }')
        [IO.File]::WriteAllText((Join-Path $p 'app\build\intermediates\x.gradle'), 'generado')
        # Un .gradle que la app lleva como recurso: no es un script de su build.
        New-Item -ItemType Directory -Path (Join-Path $p 'app\src\main\assets') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $p 'app\src\main\assets\plantilla.gradle'), 'recurso')
        return $p
    }
    # Un gradlew.bat de mentira: apunta con que argumentos lo llamaron y hace lo
    # que diga -Modo: 'ok', 'cache' (con --offline le falta algo) o 'codigo'
    # (un error del codigo, con o sin red).
    function Gradlew {
        param([string]$Proyecto, [string]$Modo)
        $b = "@echo off`r`necho %*>>`"%~dp0llamadas.txt`"`r`n"
        if ($Modo -eq 'cache') {
            $b += "echo %* | findstr /c:`"--offline`" >nul && goto offline`r`necho BUILD SUCCESSFUL`r`nexit /b 0`r`n:offline`r`n" +
                  "echo Could not resolve all files for configuration ':app:debugCompileClasspath'.`r`n" +
                  "echo    No cached version of com.example:lib:1.0 available for offline mode.`r`nexit /b 1`r`n"
        }
        elseif ($Modo -eq 'sinred') {
            $b += "echo %* | findstr /c:`"--offline`" >nul && goto offline`r`necho Could not GET 'https://repo/x.pom'. Connection refused`r`nexit /b 1`r`n:offline`r`n" +
                  "echo    No cached version of com.example:lib:1.0 available for offline mode.`r`nexit /b 1`r`n"
        }
        elseif ($Modo -eq 'codigo') { $b += "echo e: file:///C:/p/Foo.kt:3:5 Unresolved reference: x`r`nexit /b 1`r`n" }
        else { $b += "echo BUILD SUCCESSFUL`r`nexit /b 0`r`n" }
        [IO.File]::WriteAllText((Join-Path $Proyecto 'gradlew.bat'), $b)
        Remove-Item -LiteralPath (Join-Path $Proyecto 'llamadas.txt') -Force -ErrorAction SilentlyContinue
    }
    function Llamadas { param([string]$Proyecto) @(Get-Content -LiteralPath (Join-Path $Proyecto 'llamadas.txt') -ErrorAction SilentlyContinue) }
    function Compilar { param([string]$Proyecto, [string]$Notas, [switch]$ConRed)
        Invoke-AndroidBuildOfflineSiPuede -Proyecto $Proyecto -Jdk 'C:\no-hace-falta' -Sdk 'C:\no-hace-falta' -Notas $Notas -ConRed:$ConRed }

    Context "que archivos cuentan" {
        $p = Proyecto 'archivos'
        $f = @(Get-AndroidDependencyFiles -Proyecto $p | ForEach-Object { $_.Substring($p.Length + 1) })

        It "los build de todos los modulos, el catalogo, el wrapper y el codigo de buildSrc" {
            foreach ($e in 'settings.gradle', 'build.gradle', 'app\build.gradle', 'feature\login\build.gradle.kts',
                           'gradle\libs.versions.toml', 'gradle\wrapper\gradle-wrapper.properties', 'buildSrc\src\main\kotlin\Deps.kt') {
                "$e=$($f -contains $e)" | Should Be "$e=True"
            }
        }
        It "ni el codigo de la app ni lo generado en build\" {
            $f -contains 'app\src\main\java\Main.java' | Should Be $false
            $f -contains 'app\src\main\assets\plantilla.gradle' | Should Be $false
            $f -contains 'app\build\intermediates\x.gradle' | Should Be $false
        }
    }

    Context "la huella" {
        $p = Proyecto 'huella'
        $antes = Get-AndroidDependencyFingerprint -Proyecto $p -Tarea 'assembleDebug'

        It "es la misma si no cambia nada, y distinta para otra tarea" {
            Get-AndroidDependencyFingerprint -Proyecto $p -Tarea 'assembleDebug' | Should Be $antes
            Get-AndroidDependencyFingerprint -Proyecto $p -Tarea 'testDebugUnitTest' | Should Not Be $antes
        }
        It "tocar el codigo de la app no la cambia" {
            [IO.File]::WriteAllText((Join-Path $p 'app\src\main\java\Main.java'), 'class Main { int x; }')
            Get-AndroidDependencyFingerprint -Proyecto $p -Tarea 'assembleDebug' | Should Be $antes
        }
        It "una dependencia nueva en un modulo si" {
            [IO.File]::WriteAllText((Join-Path $p 'feature\login\build.gradle.kts'), 'dependencies { implementation("c:d:2.0") }')
            Get-AndroidDependencyFingerprint -Proyecto $p -Tarea 'assembleDebug' | Should Not Be $antes
        }
        It "y una version en buildSrc tambien" {
            $q = Proyecto 'huella-bs'
            $h = Get-AndroidDependencyFingerprint -Proyecto $q -Tarea 'assembleDebug'
            [IO.File]::WriteAllText((Join-Path $q 'buildSrc\src\main\kotlin\Deps.kt'), 'object Deps { val x = "2.0" }')
            Get-AndroidDependencyFingerprint -Proyecto $q -Tarea 'assembleDebug' | Should Not Be $h
        }
    }

    Context "cuando vale ir sin red" {
        $ahora = [datetime]'2026-12-08T12:00:00Z'
        $ahora = $ahora.ToUniversalTime()
        It "misma huella y reciente: si" {
            Test-AndroidGradleOffline -Huella 'abc' -Nota ([PSCustomObject]@{ Huella = 'abc'; Fecha = $ahora.AddHours(-23) }) -Ahora $ahora | Should Be $true
        }
        It "sin nota, otra huella, de hace 24 h o del futuro: no" {
            Test-AndroidGradleOffline -Huella 'abc' -Nota $null -Ahora $ahora | Should Be $false
            Test-AndroidGradleOffline -Huella 'abc' -Nota ([PSCustomObject]@{ Huella = 'xyz'; Fecha = $ahora }) -Ahora $ahora | Should Be $false
            Test-AndroidGradleOffline -Huella 'abc' -Nota ([PSCustomObject]@{ Huella = 'abc'; Fecha = $ahora.AddHours(-24) }) -Ahora $ahora | Should Be $false
            Test-AndroidGradleOffline -Huella 'abc' -Nota ([PSCustomObject]@{ Huella = 'abc'; Fecha = $ahora.AddHours(1) }) -Ahora $ahora | Should Be $false
            Test-AndroidGradleOffline -Huella '' -Nota ([PSCustomObject]@{ Huella = ''; Fecha = $ahora }) -Ahora $ahora | Should Be $false
        }
        It "repetir con red solo si fallo por la cache, no por el codigo" {
            Test-GradleOfflineMiss -Texto 'No cached version of com.example:lib:1.0 available for offline mode.' | Should Be $true
            Test-GradleOfflineMiss -Texto "Plugin [id: 'com.android.application', version: '8.1.0'] was not found in any of the following sources:" | Should Be $true
            Test-GradleOfflineMiss -Texto 'e: file:///C:/p/Foo.kt:3:5 Unresolved reference: x' | Should Be $false
            Test-GradleOfflineMiss -Texto 'C:\p\Foo.java:3: error: cannot find symbol' | Should Be $false
        }
    }

    Context "las notas, una por proyecto y tarea" {
        $n = Join-Path $RaizTmp 'offline-notas-unidad.txt'
        It "se leen como se escribieron, sin pisar las de otros" {
            $f = ([datetime]'2026-12-08T10:00:00Z').ToUniversalTime()
            Set-AndroidOfflineNota -Proyecto 'C:\a' -Tarea 'assembleDebug' -Huella 'h1' -Fecha $f -Archivo $n
            Set-AndroidOfflineNota -Proyecto 'C:\b' -Tarea 'assembleDebug' -Huella 'h2' -Fecha $f -Archivo $n
            Set-AndroidOfflineNota -Proyecto 'C:\A\' -Tarea 'assembleDebug' -Huella 'h3' -Fecha $f -Archivo $n
            (Get-AndroidOfflineNota -Proyecto 'C:\a' -Tarea 'assembleDebug' -Archivo $n).Huella | Should Be 'h3'
            (Get-AndroidOfflineNota -Proyecto 'C:\b' -Tarea 'assembleDebug' -Archivo $n).Huella | Should Be 'h2'
            (Get-AndroidOfflineNota -Proyecto 'C:\a' -Tarea 'assembleDebug' -Archivo $n).Fecha | Should Be $f
            Get-AndroidOfflineNota -Proyecto 'C:\a' -Tarea 'testDebugUnitTest' -Archivo $n | Should BeNullOrEmpty
            Set-AndroidOfflineNota -Proyecto 'C:\a' -Tarea 'assembleDebug' -Quitar -Archivo $n
            Get-AndroidOfflineNota -Proyecto 'C:\a' -Tarea 'assembleDebug' -Archivo $n | Should BeNullOrEmpty
            (Get-AndroidOfflineNota -Proyecto 'C:\b' -Tarea 'assembleDebug' -Archivo $n).Huella | Should Be 'h2'
        }
    }

    Context "de verdad, con un gradlew.bat" {
        $p = Proyecto 'real'
        $notas = Join-Path $RaizTmp 'offline-notas-real.txt'

        It "la primera vez va con red y deja nota; la segunda, sin red" {
            Gradlew $p 'ok'
            $r = Compilar $p $notas
            $r.Ok | Should Be $true
            $r.Offline | Should Be $false
            @(Llamadas $p)[0] | Should Not Match '--offline'
            $nota = Get-AndroidOfflineNota -Proyecto $p -Tarea 'assembleDebug' -Archivo $notas

            Gradlew $p 'ok'
            $r = Compilar $p $notas
            $r.Offline | Should Be $true
            @(Llamadas $p)[0] | Should Match '--offline'
            # Una sin red no renueva la fecha: si no, las 24 h no se acabarian nunca.
            (Get-AndroidOfflineNota -Proyecto $p -Tarea 'assembleDebug' -Archivo $notas).Fecha | Should Be $nota.Fecha
        }

        It "si cambia una dependencia, otra vez con red" {
            [IO.File]::WriteAllText((Join-Path $p 'app\build.gradle'), "dependencies { implementation 'a:b:2.0' }")
            Gradlew $p 'ok'
            (Compilar $p $notas).Offline | Should Be $false
            @(Llamadas $p)[0] | Should Not Match '--offline'
        }

        It "-ConRed va con red aunque no haya cambiado nada" {
            Gradlew $p 'ok'
            (Compilar $p $notas -ConRed).Offline | Should Be $false
            @(Llamadas $p)[0] | Should Not Match '--offline'
        }

        It "si a la cache le faltaba algo, lo repite con red solo, y sale bien" {
            Gradlew $p 'cache'
            $r = Compilar $p $notas
            $r.Ok | Should Be $true
            $r.Offline | Should Be $false
            $l = @(Llamadas $p)
            $l.Count | Should Be 2
            $l[0] | Should Match '--offline'
            $l[1] | Should Not Match '--offline'
            Assert-MockCalled Write-Log -Scope It -ParameterFilter { $Message -match 'faltaba algo' }
            # Y como compilo con red, la siguiente vuelve a ir sin red.
            (Get-AndroidOfflineNota -Proyecto $p -Tarea 'assembleDebug' -Archivo $notas) | Should Not BeNullOrEmpty
        }

        It "un error del codigo sin red NO se repite (saldria igual) ni deja nota nueva" {
            $antes = Get-AndroidOfflineNota -Proyecto $p -Tarea 'assembleDebug' -Archivo $notas
            Gradlew $p 'codigo'
            $r = Compilar $p $notas
            $r.Ok | Should Be $false
            @(Llamadas $p).Count | Should Be 1
            (Get-AndroidOfflineNota -Proyecto $p -Tarea 'assembleDebug' -Archivo $notas).Fecha | Should Be $antes.Fecha
        }

        It "si falta algo y tampoco hay red, se olvida la nota: la proxima va directa con red" {
            $q = Proyecto 'real-sinred'
            Gradlew $q 'ok'
            Compilar $q $notas | Out-Null
            Get-AndroidOfflineNota -Proyecto $q -Tarea 'assembleDebug' -Archivo $notas | Should Not BeNullOrEmpty
            Gradlew $q 'sinred'
            $r = Compilar $q $notas
            $r.Ok | Should Be $false
            @(Llamadas $q).Count | Should Be 2
            Get-AndroidOfflineNota -Proyecto $q -Tarea 'assembleDebug' -Archivo $notas | Should BeNullOrEmpty
        }

        It "un error con red tampoco deja nota" {
            $q = Proyecto 'real-falla'
            Gradlew $q 'codigo'
            (Compilar $q $notas).Ok | Should Be $false
            Get-AndroidOfflineNota -Proyecto $q -Tarea 'assembleDebug' -Archivo $notas | Should BeNullOrEmpty
        }
    }

    It "Start-AndroidApp compila asi, y el reintento del certificado va con red" {
        $txt = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidApp.ps1') -Raw
        @([regex]::Matches($txt, 'Invoke-AndroidBuildOfflineSiPuede ')).Count | Should Be 2
        $txt | Should Match 'Invoke-AndroidBuildOfflineSiPuede [^\r\n]*-ConRed:\$ConRed'
        $txt | Should Match 'Invoke-AndroidBuildOfflineSiPuede [^\r\n]*-ConRed\r?\n'
        $txt | Should Not Match 'Invoke-AndroidBuild -Proyecto'
    }
}

Describe "El ultimo crash de la app" {

    # Como lo escribe "adb logcat -b crash -v threadtime": dos crashes, de apps
    # distintas, el de com.b el mas reciente.
    $buffer = @(
        '12-04 10:00:00.100  1111  1111 E AndroidRuntime: FATAL EXCEPTION: main'
        '12-04 10:00:00.100  1111  1111 E AndroidRuntime: Process: com.a, PID: 1111'
        '12-04 10:00:00.100  1111  1111 E AndroidRuntime: java.lang.RuntimeException: boom A'
        '12-04 10:00:00.100  1111  1111 E AndroidRuntime:     at com.a.Main.onCreate(Main.java:10)'
        '12-04 10:05:00.200  2222  2222 E AndroidRuntime: FATAL EXCEPTION: main'
        '12-04 10:05:00.200  2222  2222 E AndroidRuntime: Process: com.b, PID: 2222'
        '12-04 10:05:00.200  2222  2222 E AndroidRuntime: java.lang.NullPointerException: boom B'
        '12-04 10:05:00.200  2222  2222 E AndroidRuntime:     at com.b.Main.onCreate(Main.java:20)'
    ) -join "`n"

    It "sin paquete: el ultimo crash (com.b), con su traza y sin la cabecera de cada linea" {
        $c = Get-LogcatLastCrash -Texto $buffer
        $c | Should Match 'NullPointerException: boom B'
        $c | Should Match 'at com\.b\.Main\.onCreate'
        $c | Should Not Match 'boom A'
        $c | Should Match '^FATAL EXCEPTION'   # empieza por el FATAL, sin la hora/pid delante
    }

    It "con -Paquete, el ultimo crash de esa app" {
        (Get-LogcatLastCrash -Texto $buffer -Paquete 'com.a') | Should Match 'boom A'
        (Get-LogcatLastCrash -Texto $buffer -Paquete 'com.a') | Should Not Match 'boom B'
    }

    It "si esa app no crasheo, o no hay crash, devuelve nulo" {
        Get-LogcatLastCrash -Texto $buffer -Paquete 'com.x' | Should BeNullOrEmpty
        Get-LogcatLastCrash -Texto '' | Should BeNullOrEmpty
        Get-LogcatLastCrash -Texto '12-04 10:00:00.1  1  1 I Otra: nada que ver' | Should BeNullOrEmpty
    }
}

Describe "Traducir los errores de Gradle" {

    It "SDK no encontrado -> apunta a ANDROID_HOME / Doctor" {
        (Get-GradleErrorHint -Texto 'FAILURE: ... SDK location not found. Define a valid SDK location ...') | Should Match 'ANDROID_HOME'
    }
    It "no pudo bajar una dependencia -> red/proxy o repositorio" {
        (Get-GradleErrorHint -Texto 'Could not resolve com.foo:bar:1.0') | Should Match 'dependencia'
        (Get-GradleErrorHint -Texto 'Could not GET https://repo/.../x.pom. Received status code 403') | Should Match 'dependencia'
    }
    It "version de Java que no cuadra" {
        (Get-GradleErrorHint -Texto 'Unsupported class file major version 61') | Should Match 'version de Java'
        (Get-GradleErrorHint -Texto "Could not determine java version from '17.0.1'") | Should Match 'version de Java'
    }
    It "sin espacio en disco" {
        (Get-GradleErrorHint -Texto 'java.io.IOException: No space left on device') | Should Match 'espacio'
    }
    It "clase duplicada (conflicto de dependencias del proyecto)" {
        (Get-GradleErrorHint -Texto 'Duplicate class com.x.Y found in modules a and b') | Should Match 'misma clase'
    }
    It "un error que no se reconoce no inventa pista" {
        Get-GradleErrorHint -Texto 'algo raro que no esta en la lista' | Should BeNullOrEmpty
        Get-GradleErrorHint -Texto '' | Should BeNullOrEmpty
    }
}

Describe "Compilar mas rapido: cache de compilacion y modulos en paralelo" {

    # Ni el gradle.properties de verdad del usuario ni su GRADLE_USER_HOME: uno
    # de prueba, y se deja como estaba.
    $casa = Join-Path $RaizTmp 'gradle-casa'
    New-Item -ItemType Directory -Path $casa -Force | Out-Null
    $antes = $env:GRADLE_USER_HOME
    AfterEach { $env:GRADLE_USER_HOME = $antes; Remove-Item -LiteralPath (Join-Path $casa 'gradle.properties') -ErrorAction SilentlyContinue }

    function NuevoProy { param([string]$Props)
        $p = Join-Path $RaizTmp ('acel-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        if ($null -ne $Props) { [IO.File]::WriteAllText((Join-Path $p 'gradle.properties'), $Props) }
        return $p
    }
    function Acel { param($P) (Get-AndroidGradleAceleracion -Proyecto $P -GradleHome $casa) -join ' ' }

    It "sin nada que lo diga: las dos" {
        Acel (NuevoProy $null) | Should Be '--build-cache --parallel'
        Acel (NuevoProy "android.useAndroidX=true`norg.gradle.jvmargs=-Xmx2g`n") | Should Be '--build-cache --parallel'
    }
    It "si el gradle.properties del proyecto ya lo decide (a true o a false, con = : o espacio), se respeta" {
        Acel (NuevoProy "org.gradle.caching=false`n") | Should Be '--parallel'
        Acel (NuevoProy "  org.gradle.parallel = true`r`n") | Should Be '--build-cache'
        Acel (NuevoProy "org.gradle.caching: true`norg.gradle.parallel false`n") | Should Be ''
    }
    It "los comentarios y las claves que solo empiezan igual no cuentan" {
        Acel (NuevoProy "# org.gradle.caching=false`n!org.gradle.parallel=false`n") | Should Be '--build-cache --parallel'
        Acel (NuevoProy "org.gradle.caching.debug=true`norg.gradle.parallelism=2`n") | Should Be '--build-cache --parallel'
    }
    It "el gradle.properties del usuario tambien manda; por defecto, el de GRADLE_USER_HOME" {
        [IO.File]::WriteAllText((Join-Path $casa 'gradle.properties'), "org.gradle.parallel=false`n")
        Acel (NuevoProy $null) | Should Be '--build-cache'
        $env:GRADLE_USER_HOME = $casa
        (Get-AndroidGradleAceleracion -Proyecto (NuevoProy $null)) -join ' ' | Should Be '--build-cache'
    }

    # Que llegue de verdad a Gradle: un gradlew falso que escupe sus argumentos.
    It "compilar se los pasa a gradlew, despues de la tarea; y con --offline tambien" {
        $env:GRADLE_USER_HOME = $casa
        $p = NuevoProy "org.gradle.caching=true`n"
        [IO.File]::WriteAllText((Join-Path $p 'gradlew.bat'), "@echo off`r`necho ARGUMENTOS: %*`r`nexit /b 0`r`n")
        Mock Write-Host { }
        (Invoke-AndroidBuild -Proyecto $p -Jdk 'C:\no-hace-falta' -Sdk 'C:\no-hace-falta').Salida | Should Match 'ARGUMENTOS: assembleDebug --console=plain --parallel$'
        Remove-Item -LiteralPath (Join-Path $p 'gradle.properties')
        (Invoke-AndroidBuild -Proyecto $p -Jdk 'C:\no-hace-falta' -Sdk 'C:\no-hace-falta' -Tarea 'testDebugUnitTest' -Offline).Salida |
            Should Match 'ARGUMENTOS: testDebugUnitTest --console=plain --build-cache --parallel --offline$'
    }
    $env:GRADLE_USER_HOME = $antes
}

Describe "El modo rapido (daemon de Gradle)" {

    It "Get-AndroidGradleOpts: sin daemon por defecto, con daemon si se pide, y el resto igual" {
        $sin = Get-AndroidGradleOpts
        $con = Get-AndroidGradleOpts -ConDaemon
        $sin | Should Match 'org\.gradle\.daemon=false'
        $sin | Should Not Match 'daemon=true'
        $con | Should Match 'org\.gradle\.daemon=true'
        # Lo demas (memoria, procesos) no cambia entre los dos.
        foreach ($o in $sin, $con) { $o | Should Match 'Xmx1536m'; $o | Should Match 'workers\.max=2' }
    }

    # Que el flag llegue de verdad a Gradle: un gradlew falso que escupe su
    # GRADLE_OPTS. Asi se prueba el cableado, no solo la funcion.
    $p = Join-Path $RaizTmp 'daemon-proy'
    New-Item -ItemType Directory -Path $p -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $p 'gradlew.bat'), "@echo off`r`necho GRADLE_OPTS=%GRADLE_OPTS%`r`nexit /b 0`r`n")

    function OptsDe { param([switch]$ConDaemon)
        $l = New-Object System.Collections.Generic.List[string]
        Invoke-AndroidGradle -Proyecto $p -Jdk 'C:\no-hace-falta' -Sdk 'C:\no-hace-falta' -ConDaemon:$ConDaemon -Argumentos @('tarea') -Linea { param($x) $l.Add($x) } | Out-Null
        return ($l -join "`n")
    }

    It "por defecto, Gradle recibe daemon=false" {
        OptsDe | Should Match 'GRADLE_OPTS=.*org\.gradle\.daemon=false'
    }

    It "con -ConDaemon, Gradle recibe daemon=true" {
        OptsDe -ConDaemon | Should Match 'GRADLE_OPTS=.*org\.gradle\.daemon=true'
    }

    # android-shell.bat (la consola a mano) se queda sin daemon, como siempre.
    It "la consola generada sigue sin daemon" {
        $AndroidGradleOpts | Should Match 'org\.gradle\.daemon=false'
    }
}

Describe "La cache de la lista de clases de VS Code" {

    $proy = Join-Path $RaizTmp 'cache-proy'
    New-Item -ItemType Directory -Path (Join-Path $proy 'app'), (Join-Path $proy 'app\build\x'), (Join-Path $proy '.gradle') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $proy 'build.gradle'), 'raiz')
    [IO.File]::WriteAllText((Join-Path $proy 'settings.gradle'), 'incluye app')
    [IO.File]::WriteAllText((Join-Path $proy 'app\build.gradle'), 'dependencies { }')
    [IO.File]::WriteAllText((Join-Path $proy 'app\build\x\build.gradle'), 'generado, no cuenta')
    [IO.File]::WriteAllText((Join-Path $proy '.gradle\build.gradle'), 'cache, no cuenta')

    # Un jar y una carpeta de verdad, que la cache comprueba que sigan existiendo.
    $jar = Join-Path $RaizTmp 'cache-libs\android.jar'
    $src = Join-Path $proy 'app\src\main\java'
    New-Item -ItemType Directory -Path (Split-Path $jar), $src -Force | Out-Null
    [IO.File]::WriteAllText($jar, 'x')
    $cache = Join-Path $RaizTmp 'cache.json'

    It "Get-AndroidWorkspaceHash: 6 hex, estable, sin distinguir mayusculas, distinto por ruta" {
        $h = Get-AndroidWorkspaceHash -Proyecto 'C:\Proyectos\App'
        $h | Should Match '^[0-9a-f]{6}$'
        Get-AndroidWorkspaceHash -Proyecto 'c:\proyectos\app\' | Should Be $h
        Get-AndroidWorkspaceHash -Proyecto 'C:\Proyectos\Otra' | Should Not Be $h
    }

    It "Get-AndroidBuildFingerprint: coge los build/settings/properties, no lo de build\ ni .gradle\" {
        $f = Get-AndroidBuildFingerprint -Proyecto $proy
        $f | Should Match 'build\.gradle'
        $f | Should Match 'settings\.gradle'
        $f | Should Not Match '\\build\\'
        $f | Should Not Match '\\\.gradle\\'
    }

    It "la huella cambia si cambia un archivo de build" {
        $antes = Get-AndroidBuildFingerprint -Proyecto $proy
        [IO.File]::WriteAllText((Join-Path $proy 'app\build.gradle'), 'dependencies { implementation "otra" }')
        (Get-AndroidBuildFingerprint -Proyecto $proy) | Should Not Be $antes
    }

    Context "con Gradle simulado" {
        Mock Get-AndroidClasspath {
            [PSCustomObject]@{ Ok = $true; Fuentes = @($src); Jars = @($jar); Java = '1.8'; Detalle = $null }
        }

        It "la primera vez pregunta a Gradle y guarda la cache" {
            Remove-Item -LiteralPath $cache -Force -ErrorAction SilentlyContinue
            $r = Get-AndroidClasspathCached -Proyecto $proy -Jdk 'C:\jdk' -Cache $cache
            $r.Ok | Should Be $true
            $r.DeCache | Should Be $false
            Test-Path -LiteralPath $cache | Should Be $true
            Assert-MockCalled Get-AndroidClasspath -Times 1 -Scope It
        }

        It "la segunda vez, sin cambios, no vuelve a preguntar a Gradle" {
            $r = Get-AndroidClasspathCached -Proyecto $proy -Jdk 'C:\jdk' -Cache $cache
            $r.DeCache | Should Be $true
            $r.Jars | Should Be $jar
            Assert-MockCalled Get-AndroidClasspath -Times 0 -Scope It
        }

        It "si cambia un build.gradle, recalcula" {
            [IO.File]::WriteAllText((Join-Path $proy 'app\build.gradle'), 'dependencies { implementation "nueva" }')
            $r = Get-AndroidClasspathCached -Proyecto $proy -Jdk 'C:\jdk' -Cache $cache
            $r.DeCache | Should Be $false
            Assert-MockCalled Get-AndroidClasspath -Times 1 -Scope It
        }

        It "si falta un jar de la cache, recalcula" {
            # La cache quedo recien escrita y valida; al borrar el jar, ya no vale.
            Remove-Item -LiteralPath $jar -Force
            $r = Get-AndroidClasspathCached -Proyecto $proy -Jdk 'C:\jdk' -Cache $cache
            $r.DeCache | Should Be $false
            Assert-MockCalled Get-AndroidClasspath -Times 1 -Scope It
            [IO.File]::WriteAllText($jar, 'x')  # restaurar para otras pruebas
        }

        # Otro sabor tiene otras carpetas de codigo (src\dev\java).
        It "con otra variante recalcula, y se la pide a Gradle" {
            $r = Get-AndroidClasspathCached -Proyecto $proy -Jdk 'C:\jdk' -Cache $cache -Variante 'devDebug'
            $r.DeCache | Should Be $false
            Assert-MockCalled Get-AndroidClasspath -Times 1 -Exactly -Scope It -ParameterFilter { $Variante -eq 'devDebug' }
            (Get-AndroidClasspathCached -Proyecto $proy -Jdk 'C:\jdk' -Cache $cache -Variante 'devDebug').DeCache | Should Be $true
            (Get-AndroidClasspathCached -Proyecto $proy -Jdk 'C:\jdk' -Cache $cache).DeCache | Should Be $false
        }

        It "una cache de antes (sin variante) es de la debug: no recalcula sin sabores" {
            $g = Get-Content -LiteralPath $cache -Raw | ConvertFrom-Json
            $sin = [ordered]@{ Huella = $g.Huella; Fuentes = @($g.Fuentes); Jars = @($g.Jars); Java = $g.Java }
            [IO.File]::WriteAllText($cache, ($sin | ConvertTo-Json -Depth 5))
            (Get-AndroidClasspathCached -Proyecto $proy -Jdk 'C:\jdk' -Cache $cache).DeCache | Should Be $true
            Assert-MockCalled Get-AndroidClasspath -Times 0 -Scope It
        }
    }

    It "si Gradle falla, no guarda cache" {
        Remove-Item -LiteralPath $cache -Force -ErrorAction SilentlyContinue
        Mock Get-AndroidClasspath { [PSCustomObject]@{ Ok = $false; Fuentes = @(); Jars = @(); Java = $null; Detalle = 'Gradle: error' } }
        $r = Get-AndroidClasspathCached -Proyecto $proy -Jdk 'C:\jdk' -Cache $cache
        $r.Ok | Should Be $false
        Test-Path -LiteralPath $cache | Should Be $false
    }
}

Describe "Filtrar el registro de la app" {

    function Linea { param([string]$Nivel, [string]$Etiqueta, [string]$Msg = 'hola')
        ConvertFrom-LogcatLine -Linea "11-30 15:04:05.123  3263  3263 $Nivel ${Etiqueta}: $Msg" }

    It "sin filtros, cualquier linea pasa" {
        Test-LogcatLinea -Linea (Linea 'D' 'X') | Should Be $true
        Test-LogcatLinea -Linea (Linea 'E' 'X') | Should Be $true
    }

    It "por nivel, de ese para arriba por gravedad (W deja W/E/F, no D/I)" {
        Test-LogcatLinea -Linea (Linea 'I' 'X') -NivelMin 'W' | Should Be $false
        Test-LogcatLinea -Linea (Linea 'D' 'X') -NivelMin 'W' | Should Be $false
        Test-LogcatLinea -Linea (Linea 'W' 'X') -NivelMin 'W' | Should Be $true
        Test-LogcatLinea -Linea (Linea 'E' 'X') -NivelMin 'W' | Should Be $true
        Test-LogcatLinea -Linea (Linea 'F' 'X') -NivelMin 'W' | Should Be $true
    }

    It "el nivel no distingue mayusculas" {
        Test-LogcatLinea -Linea (Linea 'E' 'X') -NivelMin 'e' | Should Be $true
        Test-LogcatLinea -Linea (Linea 'W' 'X') -NivelMin 'e' | Should Be $false
    }

    It "por etiqueta, por trozo y sin distinguir mayusculas" {
        Test-LogcatLinea -Linea (Linea 'I' 'MiActivity') -Etiqueta 'activity' | Should Be $true
        Test-LogcatLinea -Linea (Linea 'I' 'MiActivity') -Etiqueta 'Otra'     | Should Be $false
    }

    It "los dos filtros a la vez: tiene que cumplir ambos" {
        Test-LogcatLinea -Linea (Linea 'E' 'MiActivity') -NivelMin 'W' -Etiqueta 'activity' | Should Be $true
        Test-LogcatLinea -Linea (Linea 'I' 'MiActivity') -NivelMin 'W' -Etiqueta 'activity' | Should Be $false
        Test-LogcatLinea -Linea (Linea 'E' 'Otra')       -NivelMin 'W' -Etiqueta 'activity' | Should Be $false
    }

    It "por -Buscar, solo las que llevan ese texto en etiqueta o mensaje (sin mayus/minus)" {
        Test-LogcatLinea -Linea (Linea 'I' 'Red' 'timeout al conectar') -Buscar 'TIMEOUT'   | Should Be $true   # en el mensaje, sin caja
        Test-LogcatLinea -Linea (Linea 'I' 'MiTimeout' 'ok')            -Buscar 'timeout'   | Should Be $true   # o en la etiqueta
        Test-LogcatLinea -Linea (Linea 'I' 'Red' 'todo bien')          -Buscar 'timeout'   | Should Be $false
        # Se combina con los demas filtros.
        Test-LogcatLinea -Linea (Linea 'I' 'Red' 'timeout') -NivelMin 'W' -Buscar 'timeout' | Should Be $false
    }

    It "Test-LogcatNivel: V D I W E F A valen (en cualquier caja), lo demas no" {
        foreach ($n in 'V', 'D', 'I', 'W', 'E', 'F', 'A', 'w', 'e') { "$n=$(Test-LogcatNivel -Nivel $n)" | Should Be "$n=True" }
        Test-LogcatNivel -Nivel 'X' | Should Be $false
        Test-LogcatNivel -Nivel ''  | Should Be $false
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

Describe "Android: el nombre de cache de un indice" {

    It "deja igual un indice normal y cambia las barras del de imagenes por _" {
        Get-AndroidIndexCacheName -Lista 'repository2-3.xml' | Should Be 'repository2-3.xml'
        Get-AndroidIndexCacheName -Lista 'sys-img/android/sys-img2-3.xml' | Should Be 'sys-img_android_sys-img2-3.xml'
    }
}

Describe "Android: la ventana de frescura del indice" {

    It "dentro de la ventana es reciente; fuera, no" {
        $ahora = Get-Date
        Test-IndiceEnVentana -Escrito $ahora.AddHours(-1)  -Ahora $ahora -Horas 6 | Should Be $true
        Test-IndiceEnVentana -Escrito $ahora.AddHours(-10) -Ahora $ahora -Horas 6 | Should Be $false
        # Justo en el borde cuenta como pasado (estricto): a las 6 h ya se renueva.
        Test-IndiceEnVentana -Escrito $ahora.AddHours(-6)  -Ahora $ahora -Horas 6 | Should Be $false
    }
}

Describe "Android: la cache en disco del indice del SDK" {

    # Un indice minimo pero XML valido: basta para que [xml] lo parsee.
    $xmlOk = '<sdk-repository><remotePackage path="x"/></sdk-repository>'

    BeforeEach { $script:AndroidIndexCache = @{} }   # sin la cache de proceso

    It "la primera vez baja y guarda el indice en disco" {
        $dir = Join-Path $RaizTmp 'idx-baja'
        Mock Get-WebText { $xmlOk }
        $xml = Get-AndroidIndex -Lista 'repository2-3.xml' -CacheDir $dir
        $xml | Should Not BeNullOrEmpty
        Assert-MockCalled Get-WebText -Times 1 -Scope It
        Test-Path -LiteralPath (Join-Path $dir 'repository2-3.xml') | Should Be $true
    }

    It "si la cache es reciente, no vuelve a la red" {
        $dir = Join-Path $RaizTmp 'idx-fresca'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $dir 'repository2-3.xml'), $xmlOk)
        Mock Get-WebText { $xmlOk }
        $xml = Get-AndroidIndex -Lista 'repository2-3.xml' -CacheDir $dir -MaxEdadHoras 6
        $xml | Should Not BeNullOrEmpty
        Assert-MockCalled Get-WebText -Times 0 -Scope It
    }

    It "si la cache esta pasada de fecha, vuelve a bajarla" {
        $dir = Join-Path $RaizTmp 'idx-vieja'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $f = Join-Path $dir 'repository2-3.xml'
        [IO.File]::WriteAllText($f, $xmlOk)
        (Get-Item -LiteralPath $f).LastWriteTime = (Get-Date).AddDays(-2)
        Mock Get-WebText { $xmlOk }
        Get-AndroidIndex -Lista 'repository2-3.xml' -CacheDir $dir -MaxEdadHoras 6 | Out-Null
        Assert-MockCalled Get-WebText -Times 1 -Scope It
    }

    It "si la red falla pero hay cache (aunque vieja), la usa" {
        $dir = Join-Path $RaizTmp 'idx-offline'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $f = Join-Path $dir 'repository2-3.xml'
        [IO.File]::WriteAllText($f, $xmlOk)
        (Get-Item -LiteralPath $f).LastWriteTime = (Get-Date).AddDays(-2)
        Mock Get-WebText { $null }   # sin red
        $xml = Get-AndroidIndex -Lista 'repository2-3.xml' -CacheDir $dir -MaxEdadHoras 6
        $xml | Should Not BeNullOrEmpty
        Assert-MockCalled Get-WebText -Times 1 -Scope It
    }
}

Describe "Android: localizar una herramienta de build-tools" {

    $sdk = Join-Path $RaizTmp 'sdk-bt'
    foreach ($v in @('30.0.3', '34.0.0', '35.0.0')) {
        New-Item -ItemType Directory -Path (Join-Path $sdk "build-tools\$v\lib") -Force | Out-Null
    }
    # zipalign en 34 y 35; apksigner.jar SOLO en 34 (no en la mas nueva).
    [IO.File]::WriteAllText((Join-Path $sdk 'build-tools\34.0.0\zipalign.exe'), 'x')
    [IO.File]::WriteAllText((Join-Path $sdk 'build-tools\35.0.0\zipalign.exe'), 'x')
    [IO.File]::WriteAllText((Join-Path $sdk 'build-tools\34.0.0\lib\apksigner.jar'), 'x')

    It "coge la herramienta de la version mas reciente que la tenga" {
        Get-AndroidBuildToolExe -Sdk $sdk -Nombre 'zipalign.exe' |
            Should Be (Join-Path $sdk 'build-tools\35.0.0\zipalign.exe')
    }

    It "salta las versiones mas nuevas que NO la tienen y admite subcarpeta" {
        # apksigner.jar solo esta en la 34: la coge aunque la 35 sea mas nueva.
        Get-AndroidBuildToolExe -Sdk $sdk -Nombre 'lib\apksigner.jar' |
            Should Be (Join-Path $sdk 'build-tools\34.0.0\lib\apksigner.jar')
    }

    It "si ninguna version la tiene, devuelve nulo" {
        Get-AndroidBuildToolExe -Sdk $sdk -Nombre 'no-existe.exe' | Should BeNullOrEmpty
    }
}

Describe "Android: la libreria, por partes" {

    # lib\Android.ps1 solo carga las partes de lib\android\. Una que no estuviera
    # en su lista no se cargaria nunca, y sus funciones "no existirian" solo al
    # usarlas; una que la lista nombra y no esta, rompe al cargar.
    It "carga todas las partes de lib\android, y solo esas" {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $KitRoot 'lib\Android.ps1'), [ref]$null, [ref]$null)
        $bucle = @($ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.ForEachStatementAst] })[0]
        $lista = @($bucle.Condition.FindAll({ $args[0] -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true) | ForEach-Object Value | Where-Object { $_ -like '*.ps1' })
        $hay = @(Get-ChildItem -LiteralPath (Join-Path $KitRoot 'lib\android') -Filter *.ps1 | ForEach-Object { $_.Name })
        $lista.Count | Should BeGreaterThan 5
        $lista[0] | Should Be 'Base.ps1'
        (@($lista | Sort-Object) -join ' ') | Should Be (@($hay | Sort-Object) -join ' ')
    }

    It "y no deja sus variables de paso en quien lo carga" {
        Test-Path variable:parteAndroid | Should Be $false
        Test-Path variable:rutaAndroid | Should Be $false
    }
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

Describe "Traer un archivo del telefono, tambien de la carpeta de la app (70)" {

    It "la carpeta privada de una app: de que app es; lo demas no" {
        $r = Get-AndroidRutaPrivada -Remoto ' /data/data/com.empresa.app/databases/app.db '
        "$($r.Paquete)|$($r.Ruta)" | Should Be 'com.empresa.app|/data/data/com.empresa.app/databases/app.db'
        (Get-AndroidRutaPrivada -Remoto '/data/user/0/com.empresa.app/shared_prefs').Paquete | Should Be 'com.empresa.app'
        (Get-AndroidRutaPrivada -Remoto '/data/data/com.empresa.app').Paquete | Should Be 'com.empresa.app'
        Get-AndroidRutaPrivada -Remoto '/sdcard/Download/x.txt' | Should BeNullOrEmpty
        Get-AndroidRutaPrivada -Remoto '/data/local/tmp/x' | Should BeNullOrEmpty
        Get-AndroidRutaPrivada -Remoto '/data/data/sinpunto/x' | Should BeNullOrEmpty
    }

    It "lo que dice run-as, en las dos formas de cada version de Android" {
        $casos = [ordered]@{
            '-rw-rw---- 1 u0_a99 u0_a99 20480 2026-12-10 01:00 /data/data/com.x/databases/app.db' = 'archivo'
            'drwxrwx--x 2 u0_a99 u0_a99 4096 2026-12-10 01:00 /data/data/com.x/shared_prefs'      = 'carpeta'
            'run-as: package not debuggable: com.x'                                                = 'no-depurable'
            "run-as: Package 'com.x' is not debuggable"                                            = 'no-depurable'
            'run-as: unknown package: com.x'                                                       = 'no-instalada'
            "run-as: Package 'com.x' is unknown"                                                   = 'no-instalada'
            'ls: /data/data/com.x/nada: No such file or directory'                                 = 'no-existe'
            'algo raro'                                                                            = 'error'
        }
        foreach ($k in $casos.Keys) { "$k => $(Get-AndroidRunAsEstado -Salida $k)" | Should Be "$k => $($casos[$k])" }
    }

    It "para Save-AdbSalida, solo las comillas de sh (las dobles ya las escapa Join-ArgumentosWindows)" {
        ConvertTo-AdbShellArg "nota de O'Brien `"1`".txt" -SoloSh | Should Be "'nota de O'\''Brien `"1`".txt'"
        ConvertTo-AdbShellArg "a`"b" | Should Be "'a\`"b'"
    }

    Context "el comando de verdad, con un telefono de mentira" {
        # Un adb de mentira que se porta como el telefono: parte la orden como el
        # sh de Android (comillas simples incluidas) y contesta run-as ls y cat
        # desde una carpeta del PC que hace de "/". El kit lo usa como SDK externo
        # (lo apunta un %LOCALAPPDATA% de prueba), asi que se ejecuta el comando
        # entero, en otro proceso, sin tocar nada de quien pasa las pruebas.
        $base = Join-Path $RaizTmp ('pull-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
        $sdk = Join-Path $base 'sdk'
        foreach ($d in 'platform-tools', 'platforms') { New-Item -ItemType Directory -Path (Join-Path $sdk $d) -Force | Out-Null }
        Add-Type -OutputAssembly (Join-Path $sdk 'platform-tools\adb.exe') -OutputType ConsoleApplication -TypeDefinition @'
using System; using System.IO; using System.Text; using System.Collections.Generic;
public static class AdbTelefono {
    static List<string> Sh(string linea) {
        var toks = new List<string>(); var sb = new StringBuilder(); bool hay = false, q = false;
        for (int i = 0; i < linea.Length; i++) {
            char c = linea[i];
            if (q) { if (c == '\'') q = false; else sb.Append(c); continue; }
            if (c == '\'') { q = true; hay = true; continue; }
            if (c == '\\' && i + 1 < linea.Length) { i++; sb.Append(linea[i]); hay = true; continue; }
            if (c == ' ') { if (hay) { toks.Add(sb.ToString()); sb.Clear(); hay = false; } continue; }
            sb.Append(c); hay = true;
        }
        if (hay) toks.Add(sb.ToString());
        return toks;
    }
    public static int Main(string[] a) {
        string raiz = Environment.GetEnvironmentVariable("ADB_FALSO_RAIZ");
        var l = new List<string>(a);
        if (l.Contains("devices")) { Console.WriteLine("List of devices attached"); Console.WriteLine("emulator-5554\tdevice"); return 0; }
        if (l.Contains("emu")) { Console.WriteLine(raiz + "\\avd\\kit-api34.avd"); Console.WriteLine("OK"); return 0; }
        if (l.Contains("pull")) { Console.Error.WriteLine("adb: error: remote object does not exist"); return 1; }
        int k = l.IndexOf("shell"); if (k < 0) k = l.IndexOf("exec-out");
        if (k < 0) return 1;
        var t = Sh(string.Join(" ", l.GetRange(k + 1, l.Count - k - 1)));
        if (t.Count < 4 || t[0] != "run-as") { Console.Error.WriteLine("no se finge: " + string.Join("|", t)); return 1; }
        string app = t[1];
        if (app == "com.release.app") { Console.Error.WriteLine("run-as: package not debuggable: " + app); return 1; }
        if (app == "com.no.esta") { Console.Error.WriteLine("run-as: unknown package: " + app); return 1; }
        string ruta = t[t.Count - 1];
        string local = Path.Combine(raiz, ruta.TrimStart('/').Replace('/', '\\'));
        if (t[2] == "ls") {
            if (Directory.Exists(local)) {
                if (t[3] == "-ld") Console.WriteLine("drwxrwx--x 2 u0_a99 u0_a99 4096 2026-12-10 01:00 " + ruta);
                else foreach (var f in Directory.GetFileSystemEntries(local)) Console.WriteLine(Path.GetFileName(f));
                return 0;
            }
            if (File.Exists(local)) { Console.WriteLine("-rw-rw---- 1 u0_a99 u0_a99 " + new FileInfo(local).Length + " 2026-12-10 01:00 " + ruta); return 0; }
            Console.Error.WriteLine("ls: " + ruta + ": No such file or directory"); return 1;
        }
        if (t[2] == "cat") {
            if (!File.Exists(local)) { Console.Error.WriteLine("cat: " + ruta + ": No such file or directory"); return 1; }
            byte[] b = File.ReadAllBytes(local);
            using (var o = Console.OpenStandardOutput()) { o.Write(b, 0, b.Length); }
            return 0;
        }
        return 1;
    }
}
'@
        # El "telefono": la carpeta de la app con una base de datos (con su -wal y
        # su -shm), un archivo con espacios y comilla, y una carpeta.
        $tel = Join-Path $base 'telefono'
        $app = Join-Path $tel 'data\data\com.empresa.app'
        foreach ($d in 'databases', 'files', 'shared_prefs') { New-Item -ItemType Directory -Path (Join-Path $app $d) -Force | Out-Null }
        $bytes = [byte[]](0..255) + [byte[]](13, 10, 10, 13, 0, 26)
        [IO.File]::WriteAllBytes((Join-Path $app 'databases\app.db'), $bytes)
        [IO.File]::WriteAllBytes((Join-Path $app 'databases\app.db-wal'), [byte[]](1, 2, 3))
        [IO.File]::WriteAllBytes((Join-Path $app 'databases\app.db-shm'), [byte[]](4, 5))
        [IO.File]::WriteAllText((Join-Path $app "files\nota de O'Brien.txt"), 'hola')
        [IO.File]::WriteAllText((Join-Path $app 'shared_prefs\ajustes.xml'), '<map/>')
        $lad = Join-Path $base 'lad'
        New-Item -ItemType Directory -Path (Join-Path $lad 'CriisDevKit') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $lad 'CriisDevKit\android-sdk-externo.txt'), $sdk)

        function Traer { param([string]$Remoto)
            $dest = Join-Path $base ('pc-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
            $antes = @{ L = $env:LOCALAPPDATA; R = $env:ADB_FALSO_RAIZ }
            try {
                $env:LOCALAPPDATA = $lad; $env:ADB_FALSO_RAIZ = $tel; $env:CRIISDEVKIT_NOLOG = '1'
                $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-AndroidPull.ps1') -Remoto $Remoto -Local $dest 2>&1 | Out-String
                $codigo = $LASTEXITCODE
            }
            finally { $env:LOCALAPPDATA = $antes.L; if ($null -eq $antes.R) { Remove-Item Env:\ADB_FALSO_RAIZ -ErrorAction SilentlyContinue } else { $env:ADB_FALSO_RAIZ = $antes.R } }
            [PSCustomObject]@{ Codigo = $codigo; Salida = $o; Destino = $dest }
        }

        It "una base de datos: tal cual, byte a byte, y con su -wal y su -shm" {
            $r = Traer '/data/data/com.empresa.app/databases/app.db'
            $r.Codigo | Should Be 0
            [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $r.Destino 'app.db'))) | Should Be ([Convert]::ToBase64String($bytes))
            (@(Get-ChildItem -LiteralPath $r.Destino | ForEach-Object { $_.Name } | Sort-Object) -join ',') | Should Be 'app.db,app.db-shm,app.db-wal'
            $r.Salida | Should Match 'run-as'
        }

        It "una ruta con espacios y comilla llega entera al telefono" {
            $r = Traer "/data/data/com.empresa.app/files/nota de O'Brien.txt"
            $r.Codigo | Should Be 0
            [IO.File]::ReadAllText((Join-Path $r.Destino "nota de O'Brien.txt")) | Should Be 'hola'
        }

        It "una carpeta: dice lo que tiene y como traer uno" {
            $r = Traer '/data/data/com.empresa.app/shared_prefs'
            "$($r.Codigo)" | Should Be '1'
            $r.Salida | Should Match 'Es una carpeta'
            $r.Salida | Should Match 'ajustes\.xml'
        }

        It "lo que no se puede, con el porque: app no de depuracion, no instalada, o no existe" {
            $r = Traer '/data/data/com.release.app/databases/x.db'
            "$($r.Codigo)" | Should Be '1'; $r.Salida | Should Match 'no es de depuracion'
            (Traer '/data/data/com.no.esta/files/x').Salida | Should Match 'no esta en ese telefono'
            (Traer '/data/data/com.empresa.app/files/no-hay.txt').Salida | Should Match 'No existe en la app'
        }

        It "lo que no es de una app va por adb pull, como siempre" {
            $r = Traer '/sdcard/Download/x.txt'
            "$($r.Codigo)" | Should Be '1'
            $r.Salida | Should Match 'No se pudo traer'
            $r.Salida | Should Not Match 'run-as'
        }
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

Describe "Los permisos de la app (76)" {

    $app = 'com.empresa.app'
    function Dumpsys { Invoke-TelefonoFalso -Argumentos @('dumpsys', 'package', $app) }

    It "lee lo que declara y como estan los que concede el usuario (los del primer usuario)" {
        Nuevo-Telefono
        $e = ConvertFrom-DumpsysPermisos -Texto (Dumpsys) -Paquete $app
        ($e.Pedidos -join ',') | Should Be (($script:Tel.Pedidos) -join ',')
        @($e.Runtime).Count | Should Be 4
        $c = @($e.Runtime | Where-Object { $_.Nombre -eq 'android.permission.CAMERA' })[0]
        # El perfil de trabajo (User 10) la tiene concedida: no cuenta.
        "$($c.Concedido)|$($c.Flags -join '|')" | Should Be 'False|USER_SET|USER_FIXED'
        ConvertFrom-DumpsysPermisos -Texto (Invoke-TelefonoFalso -Argumentos @('dumpsys', 'package', 'com.no.esta')) -Paquete 'com.no.esta' | Should BeNullOrEmpty
    }
    It "un Android antiguo, sin flags ni otros usuarios" {
        $t = "  Package [$app] (1a):`n    requested permissions:`n      android.permission.CAMERA`n      android.permission.READ_SMS: restricted=true`n" +
             "    User 0: installed=true`n      runtime permissions:`n        android.permission.CAMERA: granted=true`n"
        $e = ConvertFrom-DumpsysPermisos -Texto $t -Paquete $app
        ($e.Pedidos -join ',') | Should Be 'android.permission.CAMERA,android.permission.READ_SMS'
        "$($e.Runtime[0].Concedido)|$(@($e.Runtime[0].Flags).Count)" | Should Be 'True|0'
        # Uno que no lista todos los que concede el usuario: al reiniciar van
        # tambien los que declara de los que conoce el kit (el SMS); no INTERNET.
        $e.Pedidos += 'android.permission.INTERNET'
        (Get-AndroidPermisosRuntime -Estado $e) -join ',' | Should Be 'android.permission.CAMERA,android.permission.READ_SMS'
    }
    It "el informe (64) sigue leyendo la version del mismo bloque" {
        Nuevo-Telefono
        (ConvertFrom-DumpsysPackage -Texto (Dumpsys) -Paquete $app).Version | Should Be '1.4.2'
    }

    It "lo pedido, en los nombres de Android: cortos del kit, el corto de Android o el entero; solo los que declara" {
        Nuevo-Telefono
        $d = $script:Tel.Pedidos
        $r = Resolve-AndroidPermisos -Pedido @('camara,ubicacion', 'CAMERA') -Declarados $d
        # La de segundo plano no la declara: de ubicacion, solo las otras dos.
        ($r.Nombres -join ',') | Should Be 'android.permission.CAMERA,android.permission.ACCESS_FINE_LOCATION,android.permission.ACCESS_COARSE_LOCATION'
        "$(@($r.Errores).Count)" | Should Be '0'
        (Resolve-AndroidPermisos -Pedido @('post_notifications', 'android.permission.CAMERA') -Declarados $d).Nombres -join ',' | Should Be 'android.permission.POST_NOTIFICATIONS,android.permission.CAMERA'
        $r = Resolve-AndroidPermisos -Pedido @('contactos', 'READ_SMS', 'a$b') -Declarados $d
        "$(@($r.Nombres).Count)" | Should Be '0'
        ($r.Errores -join ' | ') | Should Match "ningun permiso de contactos.*\| La app no pide READ_SMS: solo .*AndroidManifest\.xml.*\| 'a\`$b' no es un permiso"
    }

    It "como estan, en una linea cada uno: concedido o no, el nombre corto y el no volver a preguntar" {
        Nuevo-Telefono
        $l = @(Format-AndroidPermisosEstado -Estado (ConvertFrom-DumpsysPermisos -Texto (Dumpsys) -Paquete $app))
        ($l -join "`n") | Should Be (@(
            '    concedido  ACCESS_COARSE_LOCATION (ubicacion)'
            '    concedido  ACCESS_FINE_LOCATION (ubicacion)'
            '    denegado   CAMERA (camara)  - no vuelve a preguntar'
            '    denegado   POST_NOTIFICATIONS (notificaciones)') -join "`n")
    }

    Context "con un telefono (de mentira)" {
        Mock Invoke-AndroidShell { Invoke-TelefonoFalso -Argumentos $Argumentos }
        $loc = 'android.permission.ACCESS_FINE_LOCATION', 'android.permission.ACCESS_COARSE_LOCATION'

        It "da y quita, y pm no dice nada cuando sale bien" {
            Nuevo-Telefono
            $f = @(Set-AndroidPermisos -Adb 'adb' -Serie 'emulator-5554' -Paquete $app -Dar @('android.permission.CAMERA') -Quitar $loc)
            ($f | ForEach-Object { "$($_.Accion) $($_.Ok)" }) -join ',' | Should Be 'dar True,quitar True,quitar True'
            ($script:Tel.Permisos.Keys | ForEach-Object { "$_=$($script:Tel.Permisos[$_].Concedido)" }) -join ',' | Should Match 'FINE_LOCATION=False.*CAMERA=True.*COARSE_LOCATION=False'
            ($script:Tel.Llamadas -contains "pm grant $app android.permission.CAMERA") | Should Be $true
        }
        It "como recien instalada: todos sin conceder y sin el 'no volver a preguntar'" {
            Nuevo-Telefono
            $todos = @(Get-AndroidPermisosRuntime -Estado (ConvertFrom-DumpsysPermisos -Texto (Dumpsys) -Paquete $app))
            $todos.Count | Should Be 4
            $f = @(Set-AndroidPermisos -Adb 'adb' -Serie 'emulator-5554' -Paquete $app -Reiniciar $todos)
            @($f | Where-Object { -not $_.Ok }).Count | Should Be 0
            @($script:Tel.Permisos.Values | Where-Object { $_.Concedido }).Count | Should Be 0
            @($script:Tel.Permisos.Values | Where-Object { $_.Flags -contains 'USER_FIXED' -or $_.Flags -contains 'USER_SET' }).Count | Should Be 0
            # Lo demas de los flags (los de Android) no se toca.
            $script:Tel.Permisos['android.permission.POST_NOTIFICATIONS'].Flags -join '|' | Should Be 'USER_SENSITIVE_WHEN_GRANTED|USER_SENSITIVE_WHEN_DENIED'
        }
        It "un Android sin clear-permission-flags: los quita igual y lo dice (sin-flags)" {
            Nuevo-Telefono -SinFlags
            $f = @(Set-AndroidPermisos -Adb 'adb' -Serie 'emulator-5554' -Paquete $app -Reiniciar @('android.permission.CAMERA'))
            "$($f[0].Ok)|$($f[0].Detalle)" | Should Be 'True|sin-flags'
        }
        It "si pm no deja, Ok en falso y lo que dijo" {
            Nuevo-Telefono
            $f = @(Set-AndroidPermisos -Adb 'adb' -Serie 'emulator-5554' -Paquete $app -Dar @('android.permission.INTERNET'))
            "$($f[0].Ok)" | Should Be 'False'
            $f[0].Detalle | Should Match 'not a changeable permission type'
        }
    }

    It "lo que se escribe en el menu (el del kit y el del paquete leen lo mismo)" {
        $el = { param($t) $r = ConvertFrom-AndroidPermisosEleccion -Texto $t; "$($r.Argumentos -join ' ')|$($r.Error)" }
        & $el '' | Should Be '|'
        & $el ' R ' | Should Be '-Reiniciar|'
        & $el 'q camara ubicacion' | Should Be '-Quitar camara,ubicacion|'
        & $el 'dar notificaciones, CAMERA' | Should Be '-Dar notificaciones,CAMERA|'
        & $el 'q' | Should Be '|Di que permiso: q camara'
        & $el 'x camara' | Should Be "|'x camara' no es ninguna: Intro, q <permisos>, d <permisos> o r."
        ((Get-AndroidPermisosMenu) -join "`n") | Should Match 'camara, microfono, ubicacion, notificaciones'
    }

    Context "el comando de verdad, con un telefono de mentira" {
        # Un adb de mentira con un emulador abierto y la app instalada: contesta
        # dumpsys package como Android 14 y apunta lo que se le pide a pm. El kit
        # lo usa como SDK externo (un %LOCALAPPDATA% de prueba), en otro proceso.
        $base = Join-Path $RaizTmp ('perm-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
        $sdk = Join-Path $base 'sdk'
        foreach ($d in 'platform-tools', 'platforms') { New-Item -ItemType Directory -Path (Join-Path $sdk $d) -Force | Out-Null }
        Add-Type -OutputAssembly (Join-Path $sdk 'platform-tools\adb.exe') -OutputType ConsoleApplication -TypeDefinition @'
using System; using System.IO;
public static class AdbPermisos {
    public static int Main(string[] a) {
        string todo = string.Join(" ", a);
        File.AppendAllText(Environment.GetEnvironmentVariable("ADB_FALSO_LOG"), todo + "\r\n");
        if (todo == "devices") { Console.WriteLine("List of devices attached"); Console.WriteLine("emulator-5554\tdevice"); return 0; }
        if (todo.Contains(" emu avd path")) { Console.WriteLine("C:\\avd\\x.avd"); Console.WriteLine("OK"); return 0; }
        if (todo.Contains("shell pidof")) return 1;
        if (todo.Contains("shell dumpsys package com.empresa.app")) {
            Console.WriteLine("  Package [com.empresa.app] (5c1a2b):");
            Console.WriteLine("    requested permissions:");
            Console.WriteLine("      android.permission.INTERNET");
            Console.WriteLine("      android.permission.CAMERA");
            Console.WriteLine("    install permissions:");
            Console.WriteLine("      android.permission.INTERNET: granted=true");
            Console.WriteLine("    User 0: installed=true");
            Console.WriteLine("      runtime permissions:");
            Console.WriteLine("        android.permission.CAMERA: granted=true, flags=[ USER_SET ]");
            return 0;
        }
        if (todo.Contains("shell dumpsys package")) { Console.WriteLine("Activity Resolver Table:"); return 0; }
        if (todo.Contains("shell pm ")) return 0;
        return 1;
    }
}
'@
        $lad = Join-Path $base 'lad'
        New-Item -ItemType Directory -Path (Join-Path $lad 'CriisDevKit') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $lad 'CriisDevKit\android-sdk-externo.txt'), $sdk)
        $log = Join-Path $base 'llamadas.txt'

        function Permisos { param([string[]]$A = @())
            Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
            $antes = @{ L = $env:LOCALAPPDATA; G = $env:ADB_FALSO_LOG }
            try {
                $env:LOCALAPPDATA = $lad; $env:ADB_FALSO_LOG = $log; $env:CRIISDEVKIT_NOLOG = '1'
                $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-AndroidPermissions.ps1') @A 2>&1 | Out-String
                $codigo = $LASTEXITCODE
            }
            finally { $env:LOCALAPPDATA = $antes.L; if ($null -eq $antes.G) { Remove-Item Env:\ADB_FALSO_LOG -ErrorAction SilentlyContinue } else { $env:ADB_FALSO_LOG = $antes.G } }
            [PSCustomObject]@{ Codigo = $codigo; Salida = $o; Pm = @(if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log | Where-Object { $_ -match ' shell pm ' } | ForEach-Object { $_ -replace '^.* shell ', '' } }) }
        }

        It "sin nada: como estan, y no toca nada" {
            $r = Permisos -A @('-Paquete', 'com.empresa.app')
            $r.Codigo | Should Be 0
            $r.Salida | Should Match 'concedido\s+CAMERA \(camara\)'
            $r.Pm.Count | Should Be 0
        }
        It "quitar con el nombre corto: pm revoke con el entero, y avisa de que Android cierra la app" {
            $r = Permisos -A @('-Paquete', 'com.empresa.app', '-Quitar', 'camara')
            $r.Codigo | Should Be 0
            ($r.Pm -join ';') | Should Be 'pm revoke com.empresa.app android.permission.CAMERA'
            $r.Salida | Should Match 'Quitado: CAMERA'
            $r.Salida | Should Match 'Android cierra la app'
        }
        It "como recien instalada: revoke y clear-permission-flags de cada uno" {
            $r = Permisos -A @('-Paquete', 'com.empresa.app', '-Reiniciar')
            ($r.Pm -join ';') | Should Be 'pm revoke com.empresa.app android.permission.CAMERA;pm clear-permission-flags com.empresa.app android.permission.CAMERA user-set user-fixed'
        }
        It "uno que la app no pide: lo dice y no toca nada (ni los que si valian)" {
            $r = Permisos -A @('-Paquete', 'com.empresa.app', '-Dar', 'camara,ubicacion')
            $r.Codigo | Should Be 1
            $r.Salida | Should Match 'ningun permiso de ubicacion'
            $r.Salida | Should Match 'No se ha cambiado nada'
            $r.Pm.Count | Should Be 0
        }
        It "una app que no esta, o un nombre que no es de app: lo dice" {
            $r = Permisos -A @('-Paquete', 'com.no.esta')
            "$($r.Codigo)" | Should Be '1'
            $r.Salida | Should Match 'no esta instalada en emulator-5554'
            $r = Permisos -A @('-Paquete', 'com.x;reboot')
            "$($r.Codigo)" | Should Be '1'
            $r.Salida | Should Match "no es el nombre de una app"
        }
    }
}

Describe "Medir la app (77)" {

    # Lo que escriben Android 14 y Android 8, tal cual (los numeros, inventados).
    $meminfo14 = @'
** MEMINFO in pid 4321 [com.empresa.app] **
                   Pss  Private  Private  SwapPss      Rss     Heap     Heap     Heap
                 Total    Dirty    Clean    Dirty    Total     Size    Alloc     Free
                ------   ------   ------   ------   ------   ------   ------   ------
  Native Heap     9876     9800        0       12    11032    16384    12000     4384
  Dalvik Heap     4652     4600        0       20    18236     8192     6000     2192
        TOTAL    34905    30000     2000       52    83566    24576    18000     6576

 App Summary
                       Pss(KB)                        Rss(KB)
                        ------                         ------
           Java Heap:     4652                          18236
         Native Heap:     9876                          11032
                Code:     5432                          48976
               Stack:      624                            632
            Graphics:     3456                           3456
       Private Other:     2100
              System:     8765

           TOTAL PSS:    34905            TOTAL RSS:    83566       TOTAL SWAP PSS:       52
'@
    $meminfo8 = " App Summary`n                       Pss(KB)`n           Java Heap:     2048`n         Native Heap:     4096`n            Graphics:     1024`n`n               TOTAL:    20480       TOTAL SWAP PSS:        0`n"
    $gfxinfo = @'
** Graphics info for pid 4321 [com.empresa.app] **

Stats since: 123456789ns
Total frames rendered: 1234
Janky frames: 56 (4.54%)
Janky frames (legacy): 60 (4.86%)
50th percentile: 7ms
90th percentile: 12ms
95th percentile: 18ms
99th percentile: 40ms
'@

    It "la pantalla de inicio, de resolve-activity; sin ella, ninguna" {
        Get-AndroidActividadInicio -Salida "priority=0 preferredOrder=0 match=0x108000 specificIndex=-1 isDefault=false`r`ncom.empresa.app/.MainActivity`r`n" | Should Be 'com.empresa.app/.MainActivity'
        Get-AndroidActividadInicio -Salida 'No activity found' | Should BeNullOrEmpty
        Get-AndroidActividadInicio -Salida '' | Should BeNullOrEmpty
    }
    It "el arranque: media, mediana, la mas rapida y la mas lenta" {
        $r = Get-AndroidArranqueResumen -Ms @(800, 760, 740, 755, 745)
        "$($r.Veces)|$($r.Media)|$($r.Mediana)|$($r.Min)|$($r.Max)" | Should Be '5|760|755|740|800'
        (Get-AndroidArranqueResumen -Ms @(400, 100, 300, 200)).Mediana | Should Be 250
        (Get-AndroidArranqueResumen -Ms @(512)).Media | Should Be 512
        # Si es o no en frio, de LaunchState (Android 10 o mas).
        (ConvertFrom-AmStartOutput -Salida "Status: ok`nLaunchState: COLD`nActivity: com.empresa.app/.MainActivity`nTotalTime: 812`nComplete").Arranque | Should Be 'COLD'
    }
    It "la memoria, del resumen, en Android 14 (TOTAL PSS) y en Android 8 (TOTAL); sin proceso, nada" {
        $m = ConvertFrom-Meminfo -Salida $meminfo14
        "$($m.Total)|$($m.Java)|$($m.Nativa)|$($m.Graficos)" | Should Be ('{0}|{1}|{2}|{3}' -f 34.1, 4.5, 9.6, 3.4)
        $m = ConvertFrom-Meminfo -Salida $meminfo8
        "$($m.Total)|$($m.Java)|$($m.Nativa)|$($m.Graficos)" | Should Be ('{0}|{1}|{2}|{3}' -f 20, 2, 4, 1)
        ConvertFrom-Meminfo -Salida 'No process found for: com.empresa.app' | Should BeNullOrEmpty
    }
    It "la fluidez: los fotogramas lentos (la primera linea: la legacy va despues) y los percentiles" {
        $g = ConvertFrom-Gfxinfo -Salida $gfxinfo
        "$($g.Frames)|$($g.Lentos)|$($g.P50)|$($g.P90)|$($g.P95)|$($g.P99)" | Should Be '1234|56|7|12|18|40'
        $g.Porcentaje | Should Be 4.54
        ConvertFrom-Gfxinfo -Salida 'No process found' | Should BeNullOrEmpty
    }
    It "como cambio respecto a la anterior" {
        Format-AndroidMedidaCambio -Antes '800' -Ahora 920 | Should Be '+120 (+15%)'
        Format-AndroidMedidaCambio -Antes '34.1' -Ahora 33.6 | Should Be '-0.5 (-1%)'
        Format-AndroidMedidaCambio -Antes '760' -Ahora 760 | Should Be 'igual'
        Format-AndroidMedidaCambio -Antes '0' -Ahora 3.2 | Should Be '+3.2'
        Format-AndroidMedidaCambio -Antes '' -Ahora 5 | Should Be ''
        Format-AndroidMedidaCambio -Antes $null -Ahora 5 | Should Be ''
    }
    It "las medidas de antes: la ultima de esa app en ese telefono, y solo las ultimas -Max" {
        $f = Join-Path $RaizTmp 'medir\medidas.csv'
        $m = { param($app, $modelo, $ms) [PSCustomObject]@{ Fecha = '2026-12-11 10:00'; Paquete = $app; Version = '1.0'; Modelo = $modelo; ArranqueMs = $ms; ArranqueMediana = $ms; MemoriaMb = '30.5'; LentosPct = '' } }
        Get-AndroidMedidaAnterior -Paquete 'com.empresa.app' -Modelo 'Pixel 7' -Archivo $f | Should BeNullOrEmpty
        Add-AndroidMedida -Medida (& $m 'com.empresa.app' 'Pixel 7' 800) -Archivo $f
        Add-AndroidMedida -Medida (& $m 'com.empresa.app' 'sdk_gphone64' 1500) -Archivo $f
        Add-AndroidMedida -Medida (& $m 'com.otra.app' 'Pixel 7' 300) -Archivo $f
        (Get-AndroidMedidaAnterior -Paquete 'com.empresa.app' -Modelo 'Pixel 7' -Archivo $f).ArranqueMs | Should Be '800'
        Add-AndroidMedida -Medida (& $m 'com.empresa.app' 'Pixel 7' 820) -Archivo $f -Max 3
        (Get-AndroidMedidaAnterior -Paquete 'com.empresa.app' -Modelo 'Pixel 7' -Archivo $f).ArranqueMs | Should Be '820'
        @(Import-Csv -LiteralPath $f).Count | Should Be 3
    }

    Context "el comando de verdad, con un telefono de mentira" {
        # Un adb de mentira con el emulador abierto y la app instalada: cada
        # "am start" tarda lo siguiente de ADB_FALSO_TIEMPOS, la memoria es
        # ADB_FALSO_PSS (KB) y contesta gfxinfo. Como los otros: SDK externo en un
        # %LOCALAPPDATA% de prueba (ahi van tambien las medidas), en otro proceso.
        $base = Join-Path $RaizTmp ('medir-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
        $sdk = Join-Path $base 'sdk'
        foreach ($d in 'platform-tools', 'platforms') { New-Item -ItemType Directory -Path (Join-Path $sdk $d) -Force | Out-Null }
        Add-Type -OutputAssembly (Join-Path $sdk 'platform-tools\adb.exe') -OutputType ConsoleApplication -TypeDefinition @'
using System; using System.IO;
public static class AdbMedir {
    public static int Main(string[] a) {
        string todo = string.Join(" ", a);
        string log = Environment.GetEnvironmentVariable("ADB_FALSO_LOG");
        File.AppendAllText(log, todo + "\r\n");
        if (todo == "devices") { Console.WriteLine("List of devices attached"); Console.WriteLine("emulator-5554\tdevice"); return 0; }
        if (todo.Contains(" emu avd path")) { Console.WriteLine("C:\\avd\\x.avd"); Console.WriteLine("OK"); return 0; }
        if (todo.Contains("shell dumpsys package com.empresa.app")) { Console.WriteLine("  Package [com.empresa.app] (5c1a2b):"); Console.WriteLine("    versionName=1.4.2"); return 0; }
        if (todo.Contains("shell dumpsys package")) { Console.WriteLine("Activity Resolver Table:"); return 0; }
        if (todo.Contains("resolve-activity")) {
            Console.WriteLine("priority=0 preferredOrder=0 match=0x108000 specificIndex=-1 isDefault=false");
            if (Environment.GetEnvironmentVariable("ADB_FALSO_SINLAUNCHER") == "1") Console.WriteLine("No activity found"); else Console.WriteLine("com.empresa.app/.MainActivity");
            return 0;
        }
        if (todo.Contains("getprop ro.product.model")) { Console.WriteLine("sdk_gphone64_x86_64"); return 0; }
        if (todo.Contains("shell am start -S -W -n com.empresa.app/.MainActivity")) {
            string[] t = Environment.GetEnvironmentVariable("ADB_FALSO_TIEMPOS").Split(',');
            int n = 0; foreach (var l in File.ReadAllLines(log)) if (l.Contains("am start")) n++;
            Console.WriteLine("Stopping: com.empresa.app");
            Console.WriteLine("Starting: Intent { act=android.intent.action.MAIN cat=[android.intent.category.LAUNCHER] cmp=com.empresa.app/.MainActivity }");
            Console.WriteLine("Status: ok"); Console.WriteLine("LaunchState: COLD"); Console.WriteLine("Activity: com.empresa.app/.MainActivity");
            Console.WriteLine("TotalTime: " + t[(n - 1) % t.Length]); Console.WriteLine("WaitTime: 900"); Console.WriteLine("Complete");
            return 0;
        }
        if (todo.Contains("shell dumpsys meminfo com.empresa.app")) {
            Console.WriteLine(" App Summary"); Console.WriteLine("           Java Heap:     4652"); Console.WriteLine("         Native Heap:     9876"); Console.WriteLine("            Graphics:     3456");
            Console.WriteLine("           TOTAL PSS:    " + Environment.GetEnvironmentVariable("ADB_FALSO_PSS") + "            TOTAL RSS:    83566");
            return 0;
        }
        if (todo.Contains("shell dumpsys gfxinfo com.empresa.app reset")) return 0;
        if (todo.Contains("shell dumpsys gfxinfo com.empresa.app")) { Console.WriteLine("Total frames rendered: 200"); Console.WriteLine("Janky frames: 10 (5.00%)"); Console.WriteLine("90th percentile: 14ms"); Console.WriteLine("99th percentile: 33ms"); return 0; }
        return 1;
    }
}
'@
        $lad = Join-Path $base 'lad'
        New-Item -ItemType Directory -Path (Join-Path $lad 'CriisDevKit') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $lad 'CriisDevKit\android-sdk-externo.txt'), $sdk)
        $log = Join-Path $base 'llamadas.txt'

        function Medir { param([string[]]$A = @(), [string]$Tiempos = '800,760,740', [string]$Pss = '34905', [switch]$SinLauncher)
            Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
            $nombres = 'LOCALAPPDATA', 'ADB_FALSO_LOG', 'ADB_FALSO_TIEMPOS', 'ADB_FALSO_PSS', 'ADB_FALSO_SINLAUNCHER'
            $antes = @{}; foreach ($n in $nombres) { $antes[$n] = [Environment]::GetEnvironmentVariable($n, 'Process') }
            try {
                $env:LOCALAPPDATA = $lad; $env:ADB_FALSO_LOG = $log; $env:ADB_FALSO_TIEMPOS = $Tiempos; $env:ADB_FALSO_PSS = $Pss
                $env:ADB_FALSO_SINLAUNCHER = $(if ($SinLauncher) { '1' } else { '0' }); $env:CRIISDEVKIT_NOLOG = '1'
                $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-AndroidMeasure.ps1') @A 2>&1 | Out-String
                $codigo = $LASTEXITCODE
            }
            finally { foreach ($n in $nombres) { [Environment]::SetEnvironmentVariable($n, $antes[$n], 'Process') } }
            [PSCustomObject]@{ Codigo = $codigo; Salida = $o; Llamadas = @(if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log }) }
        }
        $csv = Join-Path $lad 'CriisDevKit\android-medidas.csv'

        It "la primera vez: abre en frio las veces pedidas, da media y memoria, y la guarda" {
            $r = Medir -A @('-Paquete', 'com.empresa.app', '-Veces', '3')
            $r.Codigo | Should Be 0
            @($r.Llamadas | Where-Object { $_ -like '*shell am start -S -W -n com.empresa.app/.MainActivity' }).Count | Should Be 3
            $r.Salida | Should Match 'Arranque en frio: 767 ms de media \(mediana 760, de 740 a 800 ms\)'
            $r.Salida | Should Match 'Memoria:\s+34[.,]1 MB'
            $r.Salida | Should Match 'Es la primera medida'
            $f = @(Import-Csv -LiteralPath $csv)
            "$($f.Count)|$($f[0].Paquete)|$($f[0].Version)|$($f[0].Modelo)|$($f[0].ArranqueMs)|$($f[0].MemoriaMb)" | Should Be '1|com.empresa.app|1.4.2|sdk_gphone64_x86_64|767|34.1'
        }
        It "la siguiente: la compara con la anterior en ese telefono" {
            $r = Medir -A @('-Paquete', 'com.empresa.app', '-Veces', '3') -Tiempos '900,880,920' -Pss '40960'
            $r.Codigo | Should Be 0
            $r.Salida | Should Match '900 ms de media.*\(\+133 \(\+17%\) respecto a la anterior\)'
            $r.Salida | Should Match '40 MB.*\(\+5\.9 \(\+17%\) respecto a la anterior\)'
            $r.Salida | Should Match 'La anterior: version 1\.4\.2'
        }
        It "con -Fluidez: reinicia los contadores, espera y dice los fotogramas lentos" {
            $r = Medir -A @('-Paquete', 'com.empresa.app', '-Veces', '1', '-Fluidez', '-Segundos', '5')
            $r.Codigo | Should Be 0
            ($r.Llamadas -join "`n") | Should Match 'gfxinfo com\.empresa\.app reset'
            $r.Salida | Should Match '5% de fotogramas lentos \(10 de 200\)'
            (@(Import-Csv -LiteralPath $csv)[-1]).LentosPct | Should Be '5'
        }
        It "una app que no esta, o sin pantalla de inicio: lo dice sin abrir nada" {
            $r = Medir -A @('-Paquete', 'com.no.esta')
            "$($r.Codigo)" | Should Be '1'
            $r.Salida | Should Match 'no esta instalada'
            $r = Medir -A @('-Paquete', 'com.empresa.app') -SinLauncher
            "$($r.Codigo)" | Should Be '1'
            $r.Salida | Should Match 'no tiene pantalla de inicio'
            @($r.Llamadas | Where-Object { $_ -like '*am start*' }).Count | Should Be 0
        }
    }
}

Remove-Item -LiteralPath $RaizTmp -Recurse -Force -ErrorAction SilentlyContinue
