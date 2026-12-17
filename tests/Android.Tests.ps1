#Requires -Version 5.1
<#
    Pruebas de lib\Android.ps1: el SDK y su entorno. Leer el indice del SDK de
    Google, elegir que instalar y dejarlo como lo dejaria sdkmanager (el package.xml,
    la licencia); la consola de Android, la red de la empresa, la seccion de Android
    de Doctor, quitar, y lo demas.

    Sin red: un indice fabricado con la forma del de verdad (sus espacios de
    nombres, sus canales de desarrollo y beta, las -rc y las -ext), que es justo
    lo que hay que saber descartar. Lo de verdad se comprobo aparte contra el
    sdkmanager oficial y arrancando el emulador.

    Las demas de Android, en los otros tests\Android*.Tests.ps1 (partidas por
    temas: con Run-Tests -Paralelo cada una va en su proceso); lo que comparten, en
    tests\Android.Comun.ps1.
#>

$RaizTmp = Join-Path ([IO.Path]::GetTempPath()) ("android-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $RaizTmp -Force | Out-Null
. (Join-Path $PSScriptRoot "Android.Comun.ps1")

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

Remove-Item -LiteralPath $RaizTmp -Recurse -Force -ErrorAction SilentlyContinue
