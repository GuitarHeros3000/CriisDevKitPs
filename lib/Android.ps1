#Requires -Version 5.1
<#
    El SDK de Android: leer el indice de Google e instalar sus paquetes sin sdkmanager

    NO lo carga Common.ps1: lo cargan Setup-AndroidEnv, Start-AndroidEmulator,
    Doctor y sus pruebas.

    Por que sin sdkmanager. Es lo que usa Android Studio, y son 148 MB de Java
    que hacen falta solo para descargar. Ademas no sabe pasar por un proxy que
    pide usuario y clave, que es justo el de la empresa. El kit ya descarga con
    proxy, reanudando y con cache; aqui solo hace falta leer el mismo indice que
    lee sdkmanager (repository2-3.xml y los de imagenes del sistema), bajar cada
    paquete contra el SHA-1 que publica Google, y dejar junto a el el
    package.xml que dejaria sdkmanager, que es por donde Gradle y el emulador
    saben que esta instalado. Comprobado contra el sdkmanager oficial: lista
    como instalado lo que pone el kit.
#>

$AndroidRepoBase = 'https://dl.google.com/android/repository/'
$AndroidRoot     = Join-Path $WorkspaceRoot 'Android'
# El SDK propio del kit (donde instala lo que baja): no cambia nunca.
$AndroidSdkKit   = Join-Path $AndroidRoot 'sdk'

# Un SDK de Android ya instalado (p. ej. el de Android Studio) que el usuario
# eligio reutilizar: se apunta su ruta aqui y el kit lo usa en vez de bajar el
# suyo (ver Set-AndroidExternalSdk / Get-AndroidExternalSdk y la resolucion de
# $AndroidSdk justo debajo).
$AndroidSdkExterno = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-sdk-externo.txt'

# $AndroidSdk es el SDK que usa el kit: el externo elegido, si sigue valiendo, o
# el propio. Se resuelve al cargar, y asi todos los scripts (Start-*, Doctor) y
# los valores por defecto "$Sdk = $AndroidSdk" lo cogen sin cambiar nada. Setup
# instala siempre en $AndroidSdkKit, no aqui. La comprobacion va en linea (no por
# Test-AndroidSdkDir) porque esa funcion aun no esta definida en este punto.
$AndroidSdk = $AndroidSdkKit
if (Test-Path -LiteralPath $AndroidSdkExterno) {
    $__ext = ([IO.File]::ReadAllText($AndroidSdkExterno)).Trim()
    if ($__ext -and (Test-Path -LiteralPath (Join-Path $__ext 'platform-tools')) -and (Test-Path -LiteralPath (Join-Path $__ext 'platforms'))) {
        $AndroidSdk = $__ext
    }
    Remove-Variable __ext -ErrorAction SilentlyContinue
}

# Los telefonos virtuales escriben gigas mientras funcionan. Van fuera de la
# carpeta de trabajo, que puede estar en OneDrive, y fuera del perfil movil.
$AndroidAvdHome  = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-avd'

# Lo que Gradle busca en sdk\licenses para saber que se acepto cada licencia.
# Se fijan aqui y no se calculan: el valor es el que escribe el sdkmanager
# oficial (comprobado con su version 19), y no sale de ninguna cuenta evidente
# sobre el texto. Texto es el SHA-256 del texto al que corresponde: si Google
# lo cambia, el kit lo nota y no escribe una aceptacion que ya no vale.
$AndroidLicenseHashes = @{
    'android-sdk-license' = [PSCustomObject]@{
        Aceptacion = '24333f8a63b6825ea9c5514f83c2829b004d1fee'
        Texto      = '1f8729233617b193fd619213792ae16a41b95d2bbbf525dfe66998252ba68b16'
    }
    'android-sdk-preview-license' = [PSCustomObject]@{
        Aceptacion = '84831b9409646a918e30573bab4c9c91346d8abd'
        Texto      = 'a7d8b9f305bf049f683cbf7ca694184c84736275cf9371377084913648bca5ec'
    }
}

# Lo que pide cada version del plugin de Android para Gradle (AGP), de la mas
# nueva a la mas vieja: desde que version rige cada fila.
#
# BuildTools es la que usa si el proyecto no dice otra, que no es la mas
# reciente (AGP 9.5.1 usa las 36.0.0 aunque esten las 37). Si el kit pusiera
# otras, AGP bajaria las suyas por su cuenta la primera vez. Sacadas de los
# propios JAR de AGP, la ultima de cada rama desde la 3.2 (ToolsRevisionUtils,
# o AndroidBuilder hasta la 3.4); la 3.0 y la 3.1 las guardan como numeros
# sueltos y no se leen, y para esas no se fija ninguna.
#
# Jdk es el que hace falta para ejecutar Gradle con ese AGP: la 7.0 pide 11 y
# la 8.0 pide 17, y antes de la 7 lo suyo es el 8 (un Gradle 5 no arranca con
# un JDK de despues del 11). Paso con un proyecto de 2019, AGP 3.4.2 y Gradle
# 5.1.1: con el JDK 21 del kit no compilaba.
$AndroidAgpRequisitos = @(
    [PSCustomObject]@{ Desde = '9.0'; BuildTools = '36.0.0'; Jdk = 17 }
    [PSCustomObject]@{ Desde = '8.8'; BuildTools = '35.0.0'; Jdk = 17 }
    [PSCustomObject]@{ Desde = '8.2'; BuildTools = '34.0.0'; Jdk = 17 }
    [PSCustomObject]@{ Desde = '8.1'; BuildTools = '33.0.1'; Jdk = 17 }
    [PSCustomObject]@{ Desde = '8.0'; BuildTools = '30.0.3'; Jdk = 17 }
    [PSCustomObject]@{ Desde = '7.1'; BuildTools = '30.0.3'; Jdk = 11 }
    [PSCustomObject]@{ Desde = '7.0'; BuildTools = '30.0.2'; Jdk = 11 }
    [PSCustomObject]@{ Desde = '4.2'; BuildTools = '30.0.2'; Jdk = 8 }
    [PSCustomObject]@{ Desde = '4.0'; BuildTools = '29.0.2'; Jdk = 8 }
    [PSCustomObject]@{ Desde = '3.2'; BuildTools = '28.0.3'; Jdk = 8 }
)

# Las del AGP actual: las que se instalan si no se sabe de que proyecto se trata.
$AndroidBuildToolsAgp = $AndroidAgpRequisitos[0].BuildTools

# Gradle con tope de memoria (1,5 GB, 2 procesos) y SIN daemon. El daemon se
# queda escuchando en todas las direcciones del equipo, y eso es lo que hacia
# saltar el aviso del firewall en cada compilacion; sin el no se abre ningun
# puerto (comprobado con un java.exe que el firewall no conocia, con Gradle 5
# y con Gradle 9), y la memoria se libera al terminar. -Xmx va igual en la JVM
# que arranca y en org.gradle.jvmargs: si no coinciden, Gradle abre otra JVM
# aparte para respetar los segundos.
$AndroidGradleOptsBase = '-Xmx1536m -Dorg.gradle.jvmargs=-Xmx1536m -Dorg.gradle.workers.max=2'
# Por defecto sin daemon (el modo normal). El "modo rapido" (Start-AndroidApp
# -Rapido) lo enciende, para quien compila muchas veces seguidas y su firewall
# lo permite: ver Get-AndroidGradleOpts.
$AndroidGradleOpts = "$AndroidGradleOptsBase -Dorg.gradle.daemon=false"

# El ultimo proyecto que se compilo con Start-AndroidApp: el menu lo ofrece.
$AndroidUltimoProyecto = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-proyecto.txt'

# El hash de la ultima APK instalada en cada telefono, por serie y paquete: si la
# nueva es identica y la app sigue ahi, no hace falta reinstalar (ver
# Test-AndroidApkSinCambios).
$AndroidInstallHashes = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-apk-instaladas.txt'

# La huella de lo que decide las dependencias de cada proyecto (por tarea) tras la
# ultima compilacion CON red que salio bien: mientras no cambie, y durante 24 h
# -lo mismo que Gradle guarda las versiones dinamicas y los -SNAPSHOT-, se compila
# con --offline (ver Invoke-AndroidBuildOfflineSiPuede).
$AndroidOfflineNotas = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-gradle-offline.txt'
$AndroidOfflineMaxHoras = 24

# Lo que dijo aapt de cada APK, guardado por el SHA-256 de la APK: una identica
# (compilar sin tocar nada, abrir los logs, inspeccionarla) no vuelve a lanzar
# aapt. Se guardan las ultimas $AndroidApkBadgingMax (ver Get-AndroidApkInfo).
$AndroidApkBadgingCache = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-apk-badging'
$AndroidApkBadgingMax = 100

# El keystore de PRUEBAS del kit, para firmar una APK y poder instalarla o pasarla
# sin Play Store. NO sirve para publicar en Play Store (ahi la firma la gestiona
# Google y hay que subir una clave propia). Clave fija y conocida a proposito: es
# de pruebas, no guarda nada sensible.
$AndroidTestKeystore  = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-keystore\kit-test.jks'
$AndroidTestKeystorePass  = 'criisdevkit'
$AndroidTestKeystoreAlias = 'kit'

# El indice del SDK de Google (repository2-3.xml y los de imagenes) se guarda en
# disco un rato: cambia poco -una release nueva cada pocas semanas- y cada
# Start-AndroidApp es un proceso nuevo que, sin esto, lo volvia a bajar entero.
# En la red del trabajo, por el proxy, ese re-bajar se notaba.
$AndroidIndexCacheDir = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-index-cache'
$AndroidIndexMaxEdadHoras = 6

$script:AndroidIndexCache = @{}

function Get-AndroidIndexCacheName {
    <# El nombre de archivo de cache de un indice: el de la lista con los
       caracteres que no valen en un nombre (/ \ : ...) pasados a '_'. #>
    param([Parameter(Mandatory=$true)][string]$Lista)
    return ($Lista -replace '[\\/:*?"<>|]', '_')
}

function Test-IndiceEnVentana {
    <# Si un indice escrito en -Escrito sigue siendo reciente a dia de -Ahora:
       dentro de la ventana de -Horas. Puro, para poder probar la caducidad sin
       esperar horas ni tocar el reloj. #>
    param(
        [Parameter(Mandatory=$true)][datetime]$Escrito,
        [Parameter(Mandatory=$true)][datetime]$Ahora,
        [Parameter(Mandatory=$true)][int]$Horas
    )
    return ($Escrito -gt $Ahora.AddHours(-$Horas))
}

function Get-AndroidIndex {
    <#
        Un indice del SDK ya leido como XML, o $null.

        Tres niveles, de mas rapido a mas lento: la cache de este proceso; el
        archivo de cache en disco si es reciente (hasta -MaxEdadHoras); y la red.
        Lo que se baja se guarda en disco para la proxima vez. Si la red falla
        pero hay un archivo de cache -aunque este viejo-, se usa: mejor un indice
        de ayer que no poder resolver nada sin conexion.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Lista,
        [int]$MaxEdadHoras = $AndroidIndexMaxEdadHoras,
        [string]$CacheDir = $AndroidIndexCacheDir
    )

    if ($script:AndroidIndexCache.ContainsKey($Lista)) { return $script:AndroidIndexCache[$Lista] }

    $cacheFile = Join-Path $CacheDir (Get-AndroidIndexCacheName -Lista $Lista)
    $leer = { param($f) try { [xml]([IO.File]::ReadAllText($f)) } catch { $null } }

    $xml = $null

    # 1. Disco, si es reciente.
    if (Test-Path -LiteralPath $cacheFile) {
        $i = Get-Item -LiteralPath $cacheFile
        if (Test-IndiceEnVentana -Escrito $i.LastWriteTime -Ahora (Get-Date) -Horas $MaxEdadHoras) {
            $xml = & $leer $cacheFile
        }
    }

    # 2. Red. Lo que se baja se guarda (y renueva la fecha de la cache).
    if (-not $xml) {
        $texto = Get-WebText -Uri ($AndroidRepoBase + $Lista) -Quiet
        if ($texto) {
            try { $xml = [xml]$texto } catch { $xml = $null }
            if ($xml) {
                try {
                    New-Item -ItemType Directory -Path $CacheDir -Force -ErrorAction SilentlyContinue | Out-Null
                    [IO.File]::WriteAllText($cacheFile, $texto, (New-Object System.Text.UTF8Encoding($false)))
                }
                catch { }
            }
        }
    }

    # 3. Ultimo recurso: lo que haya en disco, aunque este pasado de fecha.
    if (-not $xml -and (Test-Path -LiteralPath $cacheFile)) { $xml = & $leer $cacheFile }

    $script:AndroidIndexCache[$Lista] = $xml
    return $xml
}

function ConvertFrom-AndroidIndex {
    <#
        Los paquetes de un indice, con su archivo para Windows: Path
        (platform-tools, platforms;android-34...), Version, Orden (para
        comparar), Estable, Nombre, Licencia, Url, Sha1, Bytes y Nodo (el
        elemento del XML, para escribir despues su package.xml).

        Los archivos de los indices de imagenes van relativos a SU carpeta
        (sys-img/android/), no a la del indice principal.
    #>
    param(
        [Parameter(Mandatory=$true)][xml]$Xml,
        [string]$Lista = 'repository2-3.xml'
    )

    $carpeta = $AndroidRepoBase
    if ($Lista -match '/') { $carpeta += ($Lista.Substring(0, $Lista.LastIndexOf('/') + 1)) }

    $paquetes = @()
    foreach ($p in @($Xml.DocumentElement.ChildNodes | Where-Object { $_.LocalName -eq 'remotePackage' })) {
        $archivos = @($p.archives.archive | Where-Object { $_ -and (-not $_.'host-os' -or $_.'host-os' -eq 'windows') })
        if ($archivos.Count -eq 0) { continue }
        # El emulador de Windows ya publica uno por arquitectura del equipo.
        $a = @($archivos | Where-Object { -not $_.'host-arch' -or $_.'host-arch' -eq 'x64' })[0]
        if (-not $a) { continue }

        $r = $p.revision
        $partes = @($r.major, $r.minor, $r.micro) | Where-Object { $null -ne $_ -and "$_" -ne '' }
        $version = ($partes -join '.')
        $orden = [version](@($r.major, $(if ($r.minor) { $r.minor } else { 0 }), $(if ($r.micro) { $r.micro } else { 0 })) -join '.')
        $canal = if ($p.channelRef) { $p.channelRef.ref } else { 'channel-0' }
        $url = $a.complete.url
        if ($url -notmatch '^https?://') { $url = $carpeta + $url }

        $paquetes += [PSCustomObject]@{
            Path     = $p.path
            Version  = $version
            Orden    = $orden
            Estable  = ($canal -eq 'channel-0')
            Nombre   = $p.'display-name'
            Licencia = $p.'uses-license'.ref
            Url      = $url
            Sha1     = ([string]$a.complete.checksum.'#text').ToLowerInvariant()
            Bytes    = [long]$a.complete.size
            Nodo     = $p
        }
    }
    return $paquetes
}

function Get-AndroidIndexLicenses {
    <# Las licencias de un indice: id -> texto. #>
    param([Parameter(Mandatory=$true)][xml]$Xml)
    $h = @{}
    foreach ($l in @($Xml.DocumentElement.ChildNodes | Where-Object { $_.LocalName -eq 'license' })) { $h[$l.id] = $l.InnerText }
    return $h
}

function Select-AndroidPackage {
    <# La version estable mas alta de un paquete por su ruta exacta, o $null. #>
    param([AllowEmptyCollection()][object[]]$Paquetes = @(), [Parameter(Mandatory=$true)][string]$Path)
    return @($Paquetes | Where-Object { $_.Path -eq $Path -and $_.Estable } | Sort-Object Orden -Descending)[0]
}

function Select-AndroidPlatform {
    <#
        La plataforma para compilar. Con -Api, esa (android-34, o android-37.0,
        que es como se llaman desde la 37). Sin ella, la estable mas alta.
        Nunca una -ext, una beta o una version menor (36.1): son para quien las
        pide por su nombre.
    #>
    param([AllowEmptyCollection()][object[]]$Paquetes = @(), [string]$Api)

    $candidatas = @($Paquetes | Where-Object { $_.Estable -and $_.Path -match '^platforms;android-(\d+)(?:\.(\d+))?$' -and (-not $Matches[2] -or $Matches[2] -eq '0') })
    if ($Api) {
        $a = $Api.Trim()
        return @($candidatas | Where-Object { $_.Path -eq "platforms;android-$a" -or $_.Path -eq "platforms;android-$a.0" } | Sort-Object Orden -Descending)[0]
    }
    return @($candidatas | Sort-Object { [int](($_.Path -replace '^platforms;android-', '') -replace '\..*$', '') }, Orden -Descending)[0]
}

function Select-AndroidBuildTools {
    <#
        Las build-tools de -Version si estan en el indice; si no, o sin ella, las
        estables mas recientes, sin las -rc.
    #>
    param([AllowEmptyCollection()][object[]]$Paquetes = @(), [string]$Version)

    if ($Version) {
        $exacta = @($Paquetes | Where-Object { $_.Path -eq "build-tools;$($Version.Trim())" } | Sort-Object Orden -Descending)[0]
        if ($exacta) { return $exacta }
    }
    return @($Paquetes | Where-Object { $_.Estable -and $_.Path -match '^build-tools;\d+\.\d+\.\d+$' } |
        Sort-Object { [version]($_.Path -replace '^build-tools;', '') } -Descending)[0]
}

function Select-AndroidSystemImage {
    <#
        La imagen del sistema de una API para el emulador. x86_64 si la hay, y
        si no x86 (las antiguas): es lo que corre acelerado en un PC.
    #>
    param(
        [AllowEmptyCollection()][object[]]$Paquetes = @(),
        [Parameter(Mandatory=$true)][string]$Api,
        [string]$Tipo = 'default'
    )
    foreach ($abi in @('x86_64', 'x86')) {
        $p = @($Paquetes | Where-Object { $_.Estable -and ($_.Path -eq "system-images;android-$Api;$Tipo;$abi" -or $_.Path -eq "system-images;android-$Api.0;$Tipo;$abi") } | Sort-Object Orden -Descending)[0]
        if ($p) { return $p }
    }
    return $null
}

function Get-AndroidSystemImageList {
    <#
        En que indice estan las imagenes de un tipo. Las "default" viven en
        sys-img/android/ y no en sys-img/default/: pedir esa ultima da un 404.
    #>
    param([Parameter(Mandatory=$true)][string]$Tipo)
    $carpeta = if ($Tipo -eq 'default') { 'android' } else { $Tipo }
    return "sys-img/$carpeta/sys-img2-3.xml"
}

function Get-AndroidPackageFolder {
    <# Donde vive un paquete dentro del SDK: "platforms;android-34" -> sdk\platforms\android-34. #>
    param([Parameter(Mandatory=$true)][string]$Sdk, [Parameter(Mandatory=$true)][string]$Path)
    return (Join-Path $Sdk ($Path -replace ';', '\'))
}

function ConvertTo-AndroidPackageXml {
    <#
        El package.xml que deja sdkmanager junto a cada paquete: el mismo
        elemento del indice como localPackage, sin archivos ni canal, y con el
        texto de su licencia. Los type-details del indice usan prefijos
        (generic:, sys-img:...) que tienen que existir en este documento con el
        mismo espacio de nombres, asi que se copian todos los del indice.
    #>
    param(
        [Parameter(Mandatory=$true)][PSCustomObject]$Paquete,
        [AllowEmptyString()][string]$LicenciaTexto
    )

    $doc = New-Object System.Xml.XmlDocument
    [void]$doc.AppendChild($doc.CreateXmlDeclaration('1.0', 'UTF-8', $null))
    $raiz = $doc.CreateElement('ns2', 'repository', 'http://schemas.android.com/repository/android/common/02')
    foreach ($at in @($Paquete.Nodo.OwnerDocument.DocumentElement.Attributes)) {
        if ($at.Prefix -eq 'xmlns' -and $at.LocalName -ne 'ns2') { $raiz.SetAttribute($at.Name, $at.Value) }
    }
    [void]$doc.AppendChild($raiz)

    if ($Paquete.Licencia -and $LicenciaTexto) {
        $l = $doc.CreateElement('license')
        $l.SetAttribute('id', $Paquete.Licencia)
        $l.SetAttribute('type', 'text')
        $l.InnerText = $LicenciaTexto
        [void]$raiz.AppendChild($l)
    }

    $lp = $doc.CreateElement('localPackage')
    $lp.SetAttribute('path', $Paquete.Path)
    $lp.SetAttribute('obsolete', 'false')
    foreach ($hijo in @($Paquete.Nodo.ChildNodes)) {
        if ($hijo.NodeType -ne 'Element' -or $hijo.LocalName -in @('channelRef', 'archives')) { continue }
        $copia = $doc.ImportNode($hijo, $true)
        # Sin <base-extension>true</base-extension>: true es lo que se supone
        # cuando falta (los SDK de antes no lo llevaban, y se leen bien), y un
        # AGP de antes de 2021 no conoce ese campo y suelta una traza de cien
        # lineas por cada paquete que lo lleva, en su compilacion y al abrir el
        # proyecto en VS Code. Con false si dice algo, y se queda.
        if ($copia.LocalName -eq 'type-details') {
            foreach ($b in @($copia.ChildNodes | Where-Object { $_.LocalName -eq 'base-extension' -and $_.InnerText.Trim() -eq 'true' })) { [void]$copia.RemoveChild($b) }
        }
        [void]$lp.AppendChild($copia)
    }
    [void]$raiz.AppendChild($lp)

    $sw = New-Object System.IO.StringWriter
    $ajustes = New-Object System.Xml.XmlWriterSettings
    $ajustes.Indent = $true
    $ajustes.Encoding = New-Object System.Text.UTF8Encoding($false)
    $w = [System.Xml.XmlWriter]::Create($sw, $ajustes)
    $doc.Save($w); $w.Dispose()
    # StringWriter dice utf-16 en la declaracion; el archivo se escribe en UTF-8.
    return ($sw.ToString() -replace 'encoding="utf-16"', 'encoding="UTF-8"')
}

function Install-AndroidPackage {
    <#
        Baja un paquete contra su SHA-1, lo deja en su carpeta del SDK y escribe
        su package.xml. Lo que hubiera en esa carpeta se sustituye. Devuelve
        $true o $false, y explica el fallo.
    #>
    param(
        [Parameter(Mandatory=$true)][PSCustomObject]$Paquete,
        [Parameter(Mandatory=$true)][string]$Sdk,
        [hashtable]$Licencias = @{}
    )

    $destino = Get-AndroidPackageFolder -Sdk $Sdk -Path $Paquete.Path
    $trabajo = Join-Path ([IO.Path]::GetTempPath()) ("criisdevkit-android-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $trabajo -Force | Out-Null
    try {
        $zip = Join-Path $trabajo (Split-Path -Leaf ($Paquete.Url -replace '\?.*$', ''))
        if (-not (Invoke-Download -Uri $Paquete.Url -OutFile $zip -Sha1 $Paquete.Sha1 -Description "$($Paquete.Nombre) $($Paquete.Version)")) {
            return $false
        }
        if (Test-Path -LiteralPath $destino) { Remove-Item -LiteralPath $destino -Recurse -Force }
        Expand-ZipArchive -Path $zip -Destino $destino -QuitarEnvoltorio

        $xml = ConvertTo-AndroidPackageXml -Paquete $Paquete -LicenciaTexto $Licencias[$Paquete.Licencia]
        [IO.File]::WriteAllText((Join-Path $destino 'package.xml'), $xml, (New-Object System.Text.UTF8Encoding($false)))
        return $true
    }
    catch {
        Write-Log "No se pudo instalar $($Paquete.Path): $($_.Exception.Message)" "ERROR"
        return $false
    }
    finally {
        Remove-Item -LiteralPath $trabajo -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Repair-AndroidPackageXml {
    <#
        Quita <base-extension>true</base-extension> de los package.xml que ya
        estaban escritos, como hace ahora ConvertTo-AndroidPackageXml: los del
        kit de antes lo llevaban, copiado del indice. Comprobado con un AGP
        3.4.2: con el campo, cuatro trazas y 360 lineas al configurar; sin el,
        ninguna, y compila igual. Devuelve cuantos arreglo.
    #>
    param([Parameter(Mandatory=$true)][string]$Sdk)

    $n = 0
    foreach ($f in @(Get-ChildItem -LiteralPath $Sdk -Filter 'package.xml' -Recurse -Depth 4 -File -ErrorAction SilentlyContinue)) {
        $t = [IO.File]::ReadAllText($f.FullName)
        $nuevo = [regex]::Replace($t, '\s*<base-extension>\s*true\s*</base-extension>', '')
        if ($nuevo -eq $t) { continue }
        [IO.File]::WriteAllText($f.FullName, $nuevo, (New-Object System.Text.UTF8Encoding($false)))
        $n++
    }
    return $n
}

function Get-InstalledAndroidPackages {
    <# Lo instalado en un SDK, leido de sus package.xml: Path, Version y Carpeta. #>
    param([Parameter(Mandatory=$true)][string]$Sdk)

    if (-not (Test-Path -LiteralPath $Sdk)) { return @() }
    $res = @()
    foreach ($f in @(Get-ChildItem -LiteralPath $Sdk -Filter 'package.xml' -Recurse -Depth 4 -File -ErrorAction SilentlyContinue)) {
        $t = [IO.File]::ReadAllText($f.FullName)
        $p = [regex]::Match($t, '<localPackage[^>]*\bpath="([^"]+)"')
        if (-not $p.Success) { continue }
        $v = @('major', 'minor', 'micro') | ForEach-Object {
            $m = [regex]::Match($t, "(?s)<revision>.*?<$_>(\d+)</$_>.*?</revision>")
            if ($m.Success) { $m.Groups[1].Value }
        }
        $res += [PSCustomObject]@{ Path = $p.Groups[1].Value; Version = (@($v) -join '.'); Carpeta = $f.DirectoryName }
    }
    return $res
}

function Test-AndroidSdkDir {
    <# Si -Ruta parece un SDK de Android de verdad: tiene platform-tools y
       platforms. No comprueba que este completo, solo que no es cualquier carpeta. #>
    param([AllowEmptyString()][string]$Ruta)
    if ([string]::IsNullOrWhiteSpace($Ruta)) { return $false }
    return ((Test-Path -LiteralPath (Join-Path $Ruta 'platform-tools')) -and (Test-Path -LiteralPath (Join-Path $Ruta 'platforms')))
}

function Find-AndroidExistingSdk {
    <#
        Busca un SDK de Android ya instalado en el equipo (el de Android Studio,
        normalmente) para poder reutilizarlo en vez de bajar el del kit. Mira,
        en orden: ANDROID_HOME, ANDROID_SDK_ROOT y la ruta por defecto de Android
        Studio (%LOCALAPPDATA%\Android\Sdk). Devuelve la primera que parece un SDK
        de verdad y no es el propio del kit, o cadena vacia.

        Los candidatos se pueden pasar (-Candidatos) para las pruebas; si no, se
        leen del equipo.
    #>
    param(
        [string[]]$Candidatos,
        [string]$Excluir = $AndroidSdkKit
    )
    if (-not $PSBoundParameters.ContainsKey('Candidatos')) {
        $Candidatos = @(
            [Environment]::GetEnvironmentVariable('ANDROID_HOME', 'User')
            [Environment]::GetEnvironmentVariable('ANDROID_HOME', 'Process')
            [Environment]::GetEnvironmentVariable('ANDROID_SDK_ROOT', 'User')
            [Environment]::GetEnvironmentVariable('ANDROID_SDK_ROOT', 'Process')
            (Join-Path $env:LOCALAPPDATA 'Android\Sdk')
        )
    }
    $excl = if ($Excluir) { $Excluir.TrimEnd('\') } else { '' }
    foreach ($c in $Candidatos) {
        if ([string]::IsNullOrWhiteSpace($c)) { continue }
        $r = $c.Trim().TrimEnd('\')
        if ($excl -and $r.Equals($excl, [StringComparison]::OrdinalIgnoreCase)) { continue }
        if (Test-AndroidSdkDir -Ruta $r) { return $r }
    }
    return ''
}

function Test-AndroidSdkCubre {
    <#
        Si un SDK externo ya trae todos los paquetes de -Plan (lo que el kit
        instalaria para este proyecto), para no bajarlos. Cada paquete del plan
        esta cubierto si el SDK externo tiene uno con el mismo Path y una version
        igual o mas nueva (misma cuenta que usa Setup para "falta"). Devuelve
        Cubre ($true si no falta ninguno) y Faltan (los Path que no estan).

        -Instalado: lo que devuelve Get-InstalledAndroidPackages del SDK externo.
        -Plan: objetos con Path y Orden (la version minima, [version]).
    #>
    param(
        [AllowEmptyCollection()][object[]]$Instalado = @(),
        [AllowEmptyCollection()][object[]]$Plan = @()
    )
    $tiene = @{}
    foreach ($i in $Instalado) { if ($i -and $i.Path) { $tiene[$i.Path] = $i.Version } }
    $faltan = @()
    foreach ($p in $Plan) {
        if (-not $p -or -not $p.Path) { continue }
        if (-not $tiene.ContainsKey($p.Path)) { $faltan += $p.Path; continue }
        $vInst = [version]((($tiene[$p.Path] -split '\.') + @('0', '0'))[0..2] -join '.')
        if ($p.Orden -and $vInst -lt $p.Orden) { $faltan += $p.Path }
    }
    return [PSCustomObject]@{ Cubre = ($faltan.Count -eq 0); Faltan = @($faltan) }
}

function Select-AndroidInstalledImage {
    <#
        La imagen de sistema ya instalada en un SDK externo que sirve para montar
        el telefono virtual del kit de -Api y -Tipo: la x86_64 (o x86), que es con
        la que lo monta. Devuelve su Path o cadena vacia.

        Tiene que ser de esa Api, ese Tipo y ABI x86: es justo lo que pide
        Get-AndroidAppPlan (telefono "kit-api<Api>"). Una de otra Api, otro tipo u
        otro ABI no vale: el kit la daria por ausente y volveria a instalar.

        -Instalado: lo que devuelve Get-InstalledAndroidPackages del SDK externo.
    #>
    param(
        [AllowEmptyCollection()][object[]]$Instalado = @(),
        [Parameter(Mandatory=$true)][string]$Api,
        [string]$Tipo = 'default'
    )
    $paths = @($Instalado | Where-Object { $_ -and $_.Path } | ForEach-Object { $_.Path })
    foreach ($abi in @('x86_64', 'x86')) {
        $m = @($paths | Where-Object { $_ -match "^system-images;android-$([regex]::Escape($Api))(\.0)?;$([regex]::Escape($Tipo));$abi$" })
        if ($m.Count) { return $m[0] }
    }
    return ''
}

function Get-AndroidExternalSdk {
    <# La ruta del SDK externo elegido, si sigue existiendo y parece un SDK; si
       no, cadena vacia. #>
    param([string]$Archivo = $AndroidSdkExterno)
    if (-not (Test-Path -LiteralPath $Archivo)) { return '' }
    $r = ([IO.File]::ReadAllText($Archivo)).Trim()
    if (Test-AndroidSdkDir -Ruta $r) { return $r }
    return ''
}

function Set-AndroidExternalSdk {
    <# Apunta que el kit use el SDK externo -Ruta en vez del suyo. #>
    param([Parameter(Mandatory=$true)][string]$Ruta, [string]$Archivo = $AndroidSdkExterno)
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    [IO.File]::WriteAllText($Archivo, $Ruta.Trim())
}

function Clear-AndroidExternalSdk {
    <# Deja de reutilizar un SDK externo: el kit vuelve a usar el suyo. #>
    param([string]$Archivo = $AndroidSdkExterno)
    if (Test-Path -LiteralPath $Archivo) { Remove-Item -LiteralPath $Archivo -Force -ErrorAction SilentlyContinue }
}

function Write-AndroidLicenses {
    <#
        Deja en sdk\licenses la aceptacion de cada licencia que se le pida,
        solo si su texto es el mismo al que corresponde el hash fijado. Las que
        no cuadran (o no se conocen) se devuelven en Cambiadas, para decirlo.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Sdk,
        [Parameter(Mandatory=$true)][hashtable]$Licencias,
        [AllowEmptyCollection()][string[]]$Ids = @()
    )

    $res = [PSCustomObject]@{ Escritas = @(); Cambiadas = @() }
    $dir = Join-Path $Sdk 'licenses'
    $sha = [Security.Cryptography.SHA256]::Create()
    foreach ($id in ($Ids | Where-Object { $_ } | Select-Object -Unique)) {
        $fijada = $AndroidLicenseHashes[$id]
        $texto = $Licencias[$id]
        if (-not $fijada -or -not $texto) { $res.Cambiadas += $id; continue }
        $huella = (($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($texto)) | ForEach-Object { $_.ToString('x2') }) -join '')
        if ($huella -ne $fijada.Texto) { $res.Cambiadas += $id; continue }

        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $f = Join-Path $dir $id
        $actual = if (Test-Path -LiteralPath $f) { [IO.File]::ReadAllText($f) } else { '' }
        if ($actual -notmatch [regex]::Escape($fijada.Aceptacion)) {
            # El mismo formato que sdkmanager: un salto y el hash, por licencia aceptada.
            [IO.File]::WriteAllText($f, $actual + "`r`n" + $fijada.Aceptacion)
        }
        $res.Escritas += $id
    }
    return $res
}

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

    $adb = Join-Path $Sdk 'platform-tools\adb.exe'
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

function ConvertFrom-AaptBadging {
    <#
        Del "aapt2 dump badging" de un APK: su paquete, la actividad con la que
        arranca, el minSdk (la version minima de Android que lo admite, para
        elegir un telefono que lo pueda instalar) y, para inspeccionarla sin
        instalarla, su version, el targetSdk, el nombre visible, los permisos y
        las arquitecturas de codigo nativo que trae.
    #>
    param([AllowEmptyString()][string]$Texto)
    $p  = [regex]::Match($Texto, "(?m)^package: name='([^']+)'")
    $a  = [regex]::Match($Texto, "(?m)^launchable-activity: name='([^']+)'")
    $s  = [regex]::Match($Texto, "(?m)^sdkVersion:'(\d+)'")
    $ts = [regex]::Match($Texto, "(?m)^targetSdkVersion:'(\d+)'")
    $vc = [regex]::Match($Texto, "(?m)^package:[^\r\n]*\bversionCode='(\d+)'")
    $vn = [regex]::Match($Texto, "(?m)^package:[^\r\n]*\bversionName='([^']*)'")
    $lb = [regex]::Match($Texto, "(?m)^application-label:'([^']*)'")
    $perms = @([regex]::Matches($Texto, "(?m)^uses-permission: name='([^']+)'") | ForEach-Object { $_.Groups[1].Value })
    $nc = [regex]::Match($Texto, "(?m)^native-code: (.+)$")
    $abis = if ($nc.Success) { @([regex]::Matches($nc.Groups[1].Value, "'([^']+)'") | ForEach-Object { $_.Groups[1].Value }) } else { @() }
    return [PSCustomObject]@{
        Paquete     = if ($p.Success) { $p.Groups[1].Value } else { $null }
        Actividad   = if ($a.Success) { $a.Groups[1].Value } else { $null }
        MinSdk      = if ($s.Success) { [int]$s.Groups[1].Value } else { $null }
        TargetSdk   = if ($ts.Success) { [int]$ts.Groups[1].Value } else { $null }
        VersionCode = if ($vc.Success) { $vc.Groups[1].Value } else { $null }
        VersionName = if ($vn.Success) { $vn.Groups[1].Value } else { $null }
        Etiqueta    = if ($lb.Success) { $lb.Groups[1].Value } else { $null }
        Permisos    = @($perms)
        Abis        = @($abis)
    }
}

function Get-AndroidApkInfo {
    <#
        El paquete de un APK, con las build-tools instaladas, o $null. Se prueba
        aapt2 y despues aapt: el aapt2 de las 28.0.3 (las de AGP 3.x) no tiene
        "dump badging", y con solo esas instaladas la app se instalaba pero no
        se abria.

        Lo que dice aapt se guarda por el SHA-256 de la APK en -Cache: una APK
        identica se lee de ahi sin lanzar aapt (uno o dos procesos, que en un
        equipo con antivirus de empresa se notan; el hash de 30 MB son ~60 ms).
        Se guarda el texto de aapt tal cual, no lo ya leido: si
        ConvertFrom-AaptBadging aprende algo nuevo, vale tambien para lo guardado.
        -Hash evita calcularlo otra vez a quien ya lo tiene (Start-AndroidEmulator).
        Solo se guarda lo que se pudo leer: un fallo (sin build-tools...) se
        reintenta la proxima vez.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Apk,
        [Parameter(Mandatory=$true)][string]$Sdk,
        [string]$Hash,
        [string]$Cache = $AndroidApkBadgingCache,
        [int]$Max = $AndroidApkBadgingMax
    )
    # Solo un SHA-256 de verdad se usa como nombre de archivo.
    if ($Hash -notmatch '^[0-9A-Fa-f]{64}$') {
        $Hash = ''
        try { $Hash = (Get-FileHash -LiteralPath $Apk -Algorithm SHA256).Hash } catch { }
    }
    $guardado = if ($Hash -and $Cache) { Join-Path $Cache ($Hash.ToLowerInvariant() + '.txt') } else { $null }
    if ($guardado -and (Test-Path -LiteralPath $guardado)) {
        try {
            $info = ConvertFrom-AaptBadging -Texto ([IO.File]::ReadAllText($guardado))
            if ($info.Paquete) {
                # Usada ahora: es de las que se conservan al recortar.
                (Get-Item -LiteralPath $guardado).LastWriteTimeUtc = [datetime]::UtcNow
                return $info
            }
        }
        catch { }
    }

    $herramientas = @(Get-ChildItem -LiteralPath (Join-Path $Sdk 'build-tools') -Directory -ErrorAction SilentlyContinue |
        Sort-Object { try { [version]$_.Name } catch { [version]'0.0' } } -Descending |
        ForEach-Object { Join-Path $_.FullName 'aapt2.exe'; Join-Path $_.FullName 'aapt.exe' } | Where-Object { Test-Path -LiteralPath $_ })
    foreach ($h in $herramientas) {
        $r = Invoke-NativeCommand -FilePath $h -Arguments @('dump', 'badging', $Apk) -Quiet
        if ($r.ExitCode -ne 0) { continue }
        $info = ConvertFrom-AaptBadging -Texto $r.Output
        if ($info.Paquete) {
            if ($guardado) { Save-AndroidApkBadging -Archivo $guardado -Texto $r.Output -Max $Max }
            return $info
        }
    }
    return $null
}

function Save-AndroidApkBadging {
    <#
        Guarda lo que dijo aapt de una APK (ver Get-AndroidApkInfo) y deja solo las
        -Max usadas mas recientemente. Primero a un temporal y luego se renombra:
        otro comando del kit leyendo a la vez nunca ve un archivo a medias. Todo
        es por ir mas rapido: si algo falla, se calla y la proxima vez se lanza aapt.
    #>
    param([Parameter(Mandatory=$true)][string]$Archivo, [Parameter(Mandatory=$true)][string]$Texto, [int]$Max = $AndroidApkBadgingMax)
    try {
        $dir = Split-Path -Parent $Archivo
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $tmp = "$Archivo.$PID.tmp"
        [IO.File]::WriteAllText($tmp, $Texto, (New-Object System.Text.UTF8Encoding($false)))
        # Si ya estaba (uno roto que no se pudo leer), se sustituye: si no, esa APK
        # lanzaria aapt para siempre.
        # [NullString]: un $null a secas PowerShell lo pasa como '' y Replace falla.
        if (Test-Path -LiteralPath $Archivo) { [IO.File]::Replace($tmp, $Archivo, [NullString]::Value) }
        else { [IO.File]::Move($tmp, $Archivo) }
        $todas = @(Get-ChildItem -LiteralPath $dir -Filter '*.txt' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending)
        if ($Max -gt 0 -and $todas.Count -gt $Max) {
            $todas | Select-Object -Skip $Max | Remove-Item -Force -ErrorAction SilentlyContinue
        }
    }
    catch { Remove-Item -LiteralPath "$Archivo.$PID.tmp" -Force -ErrorAction SilentlyContinue }
}

function Get-ApkSignerInfo {
    <#
        Los firmantes de una APK a partir de la salida de
        "apksigner verify --print-certs": por cada "Signer #N", su DN (el sujeto
        del certificado) y las huellas SHA-256 y SHA-1 (las que piden Google Play
        y Firebase). apksigner las imprime en hex sin separadores. Lista vacia si
        la APK no esta firmada (no hay lineas "Signer #N certificate ...").
    #>
    param([AllowEmptyString()][string]$Salida)
    $porNum = [ordered]@{}
    foreach ($l in @("$Salida" -split "`r?`n")) {
        $m = [regex]::Match($l, '(?i)^Signer #(\d+) certificate (DN|SHA-256 digest|SHA-1 digest):\s*(.+?)\s*$')
        if (-not $m.Success) { continue }
        $n = $m.Groups[1].Value
        if (-not $porNum.Contains($n)) { $porNum[$n] = [ordered]@{ Numero = [int]$n; Dn = $null; Sha256 = $null; Sha1 = $null } }
        switch ($m.Groups[2].Value.ToUpperInvariant()) {
            'DN'             { $porNum[$n].Dn = $m.Groups[3].Value }
            'SHA-256 DIGEST' { $porNum[$n].Sha256 = $m.Groups[3].Value.ToLowerInvariant() }
            'SHA-1 DIGEST'   { $porNum[$n].Sha1 = $m.Groups[3].Value.ToLowerInvariant() }
        }
    }
    return @($porNum.Values | ForEach-Object { [PSCustomObject]$_ })
}

function Get-AndroidBuildToolExe {
    <#
        La ruta de una herramienta de las build-tools (apksigner.bat, zipalign.exe,
        lib\apksigner.jar...) de la version instalada MAS RECIENTE que la tenga, o
        $null. -Nombre puede llevar subcarpeta (lib\apksigner.jar).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Sdk,
        [Parameter(Mandatory=$true)][string]$Nombre
    )
    return @(Get-ChildItem -LiteralPath (Join-Path $Sdk 'build-tools') -Directory -ErrorAction SilentlyContinue |
        Sort-Object { try { [version]$_.Name } catch { [version]'0.0' } } -Descending |
        ForEach-Object { Join-Path $_.FullName $Nombre } | Where-Object { Test-Path -LiteralPath $_ })[0]
}

function Get-AndroidSignedApkPath {
    <#
        La ruta de la APK firmada a partir de la sin firmar, en la misma carpeta:
        cambia el sufijo -unsigned por -signed (app-release-unsigned.apk ->
        app-release-signed.apk), y si no lo lleva, anade -signed antes de .apk.
    #>
    param([Parameter(Mandatory=$true)][string]$Apk)
    $dir  = Split-Path -Parent $Apk
    $base = [IO.Path]::GetFileNameWithoutExtension($Apk)
    $ext  = [IO.Path]::GetExtension($Apk)
    if ($base -match '(?i)-unsigned$') { $base = $base -replace '(?i)-unsigned$', '-signed' }
    else { $base = "$base-signed" }
    $nombre = $base + $ext
    if ($dir) { return (Join-Path $dir $nombre) }
    return $nombre
}

function Get-AndroidBuildTask {
    <#
        La tarea de Gradle: assembleDebug normalmente, assembleRelease con
        -Release.

        Con -Modulo se acota al modulo de la app (:app:assembleDebug) en vez de
        lanzar el assembleDebug global del proyecto. Asi, en un proyecto con
        varios modulos, Gradle compila solo la app y lo que ella usa -arrastra
        sus dependencias el solo- y no los demas modulos (apps de ejemplo,
        librerias sueltas, variantes que no hacen falta). El resultado es el
        mismo APK, mas rapido.

        -Modulo es la carpeta del modulo relativa a la raiz (app, o apps\mobile
        anidado); se traduce a la ruta de Gradle (:app, :apps:mobile). Vacio
        -cuando el plugin de la app se aplica en la propia raiz- no acota: la
        tarea global ya es la del unico modulo.
    #>
    param([switch]$Release, [string]$Modulo)
    $verbo = if ($Release) { 'assembleRelease' } else { 'assembleDebug' }
    $m = ("$Modulo" -replace '/', '\').Trim('\')
    if (-not $m) { return $verbo }
    return ':' + ($m -replace '\\', ':') + ':' + $verbo
}

function Get-AndroidTestTask {
    <# La tarea de Gradle para las pruebas unitarias (variante debug: la rapida). #>
    return 'testDebugUnitTest'
}

function Get-AndroidTestSummary {
    <#
        Resume los resultados de las pruebas a partir del XML de JUnit que deja
        Gradle (build\test-results\...\*.xml). -Xml es el contenido de esos
        archivos. Devuelve Total, Fallos, Errores, Saltados y Fallidos (los
        nombres de los que fallaron, Clase.metodo).

        Se suma por <testsuite ... tests=".." failures=".." errors=".." skipped="..">,
        y los que fallaron son los <testcase> que llevan dentro un <failure> o un
        <error> (los que pasan son <testcase .../> sin cuerpo).
    #>
    param([AllowEmptyCollection()][string[]]$Xml = @())
    $total = 0; $fallos = 0; $errores = 0; $saltados = 0
    $fallidos = @()
    foreach ($x in $Xml) {
        if ([string]::IsNullOrWhiteSpace($x)) { continue }
        foreach ($ts in [regex]::Matches($x, '<testsuite\b[^>]*>')) {
            $a = $ts.Value
            $total += [int]([regex]::Match($a, 'tests="(\d+)"').Groups[1].Value)
            $fallos += [int]([regex]::Match($a, 'failures="(\d+)"').Groups[1].Value)
            $errores += [int]([regex]::Match($a, 'errors="(\d+)"').Groups[1].Value)
            $saltados += [int]([regex]::Match($a, 'skipped="(\d+)"').Groups[1].Value)
        }
        # El [^/>] final del grupo 1 excluye los <testcase .../> (los que pasan,
        # auto-cerrados): sin el, "[^>]*" se comia la "/" y una prueba que pasa
        # salia emparejada con el </testcase> del fallo siguiente.
        foreach ($tc in [regex]::Matches($x, '(?s)<testcase\b([^>]*[^/>])>(.*?)</testcase>')) {
            if ($tc.Groups[2].Value -match '<(failure|error)\b') {
                $attrs = $tc.Groups[1].Value
                $nombre = [regex]::Match($attrs, 'name="([^"]*)"').Groups[1].Value
                $clase = [regex]::Match($attrs, 'classname="([^"]*)"').Groups[1].Value
                $fallidos += $(if ($clase) { "$clase.$nombre" } else { $nombre })
            }
        }
    }
    return [PSCustomObject]@{ Total = $total; Fallos = $fallos; Errores = $errores; Saltados = $saltados; Fallidos = @($fallidos) }
}

function Get-AndroidApiForApp {
    <#
        La API del telefono para una app: Android 8 (26) es el minimo con el que
        trabaja el kit; si la app pide uno mas alto (su minSdk), ese, o no se
        podria instalar. Devuelve el numero como texto, para los nombres
        kit-apiNN.
    #>
    param([int]$MinSdk = 0)
    return "$(if ($MinSdk -gt 26) { $MinSdk } else { 26 })"
}

function Get-AndroidGradleCacheTargets {
    <#
        Las carpetas que "limpiar la cache de Gradle" borraria, de las que
        existen. Por defecto solo lo que se corrompe o se atasca:
        ~/.gradle/caches y ~/.gradle/daemon. Con -Proyecto, ademas el .gradle\ y
        los build\ (del proyecto y de sus modulos). Con -ConGradle, tambien
        ~/.gradle/wrapper/dists (las distribuciones de Gradle) -que NO se tocan
        por defecto: volver a bajar Gradle por el proxy de la empresa es lento-.
    #>
    param([string]$Proyecto, [switch]$ConGradle, [string]$GradleHome = (Join-Path $env:USERPROFILE '.gradle'))

    $t = New-Object System.Collections.Generic.List[string]
    foreach ($sub in 'caches', 'daemon') {
        $p = Join-Path $GradleHome $sub
        if (Test-Path -LiteralPath $p) { [void]$t.Add($p) }
    }
    if ($ConGradle) {
        $p = Join-Path $GradleHome 'wrapper\dists'
        if (Test-Path -LiteralPath $p) { [void]$t.Add($p) }
    }
    if ($Proyecto) {
        $Proyecto = $Proyecto.TrimEnd('\')
        $g = Join-Path $Proyecto '.gradle'
        if (Test-Path -LiteralPath $g) { [void]$t.Add($g) }
        # El build\ del proyecto y el de cada modulo (un nivel), nunca uno que
        # cuelgue de .gradle\.
        foreach ($b in @(Get-ChildItem -LiteralPath $Proyecto -Directory -Recurse -Depth 1 -Filter 'build' -ErrorAction SilentlyContinue |
                    Where-Object { $_.FullName -notmatch '\\\.gradle\\' })) {
            [void]$t.Add($b.FullName)
        }
    }
    return $t.ToArray()
}

function Stop-GradleDaemons {
    <#
        Para los daemon de Gradle en marcha: bloquean los archivos de la cache y
        no dejarian borrarla. Son java.exe cuya linea de comandos es la de un
        daemon de Gradle. Devuelve cuantos cerro.
    #>
    $procs = @(Get-CimInstance Win32_Process -Filter "Name='java.exe' or Name='javaw.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -match 'GradleDaemon|org\.gradle\.launcher\.daemon' })
    foreach ($p in $procs) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
    if ($procs.Count) { Wait-Process -Id @($procs | ForEach-Object { $_.ProcessId }) -Timeout 10 -ErrorAction SilentlyContinue }
    return @($procs).Count
}

function Clear-AndroidGradleCache {
    <#
        Borra la cache de Gradle (ver Get-AndroidGradleCacheTargets), tras parar
        los daemon que la tienen bloqueada. La siguiente compilacion vuelve a
        resolver las dependencias (las baja otra vez, por el proxy si lo hay);
        las distribuciones de Gradle se conservan salvo -ConGradle.

        Devuelve Borradas, NoSePudo (lo que algo tenia abierto), LiberadoMb y
        DaemonsParados.

        Borra tambien las notas de --offline (-NotasOffline): sin la cache, lo
        que decian que ya estaba bajado ya no lo esta.
    #>
    param([string]$Proyecto, [switch]$ConGradle, [string]$GradleHome = (Join-Path $env:USERPROFILE '.gradle'),
          [string]$NotasOffline = $AndroidOfflineNotas)
    Remove-Item -LiteralPath $NotasOffline -Force -ErrorAction SilentlyContinue

    $parados = Stop-GradleDaemons
    $targets = @(Get-AndroidGradleCacheTargets -Proyecto $Proyecto -ConGradle:$ConGradle -GradleHome $GradleHome)
    $bytes = 0
    foreach ($d in $targets) {
        $bytes += (@(Get-ChildItem -LiteralPath $d -Recurse -File -Force -ErrorAction SilentlyContinue) | Measure-Object -Property Length -Sum).Sum
    }
    $borradas = @(); $quedan = @()
    foreach ($d in $targets) {
        try { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction Stop; $borradas += $d }
        catch { $quedan += $d }
    }
    return [PSCustomObject]@{
        Borradas       = $borradas
        NoSePudo       = $quedan
        LiberadoMb     = [math]::Round($bytes / 1MB, 0)
        DaemonsParados = $parados
    }
}

# --------------------------------------------------------------------------
# Start-AndroidApp: de la carpeta del proyecto a la app abierta en el telefono
# --------------------------------------------------------------------------

function Get-AndroidAppPlan {
    <#
        Que necesita un proyecto (lo que devuelve Get-AndroidProjectInfo) para
        compilarse y abrirse en el telefono de -Api, y que falta de eso en este
        equipo. Solo mira el disco: sin red, y en un segundo, para que la
        segunda vez no haga falta ni leer el indice de Google.

        Devuelve JdkMayor, Jdk (la ruta, o $null), BuildTools, Faltan (para
        decirlo) y SetupArgs (lo que hay que pasarle a Setup-AndroidEnv).
    #>
    param([Parameter(Mandatory=$true)]$Info, [string]$Api = '26', [switch]$SoloCompilar, [switch]$Usb, [string]$Sdk = $AndroidSdk)

    # Con -Usb (telefono de verdad) o -SoloCompilar no hace falta el emulador ni
    # su telefono virtual; adb y lo de compilar, si.
    $sinEmulador = $SoloCompilar -or $Usb

    $req = Get-AgpRequirements -Agp $Info.Agp
    $jdkMayor = if ($req) { $req.Jdk } else { 17 }
    $bt = if ($Info.BuildTools) { $Info.BuildTools } elseif ($req) { $req.BuildTools } else { $null }
    $inst = @{}
    foreach ($p in @(Get-InstalledAndroidPackages -Sdk $Sdk)) { $inst[$p.Path] = $true }

    $faltan = @()
    $jdk = if ($jdkMayor -lt 17) { Get-KitJdkForAndroid -Mayor $jdkMayor } else { Get-KitJdkForAndroid }
    if (-not $jdk) { $faltan += "el JDK $jdkMayor" }
    if (-not $inst['platform-tools']) { $faltan += 'adb (platform-tools)' }
    if ($Info.CompileSdk) {
        if (-not ($inst["platforms;android-$($Info.CompileSdk)"] -or $inst["platforms;android-$($Info.CompileSdk).0"])) { $faltan += "la plataforma android-$($Info.CompileSdk)" }
    }
    elseif (-not @($inst.Keys | Where-Object { $_ -like 'platforms;*' }).Count) { $faltan += 'una plataforma' }
    if ($bt -and -not $inst["build-tools;$bt"]) { $faltan += "las build-tools $bt" }
    if (-not $sinEmulador) {
        if (-not $inst['emulator']) { $faltan += 'el emulador' }
        if (-not @($inst.Keys | Where-Object { $_ -match "^system-images;android-$([regex]::Escape($Api))(\.0)?;default;(x86_64|x86)$" }).Count) { $faltan += "Android API $Api para el telefono" }
        if ((Get-AndroidAvds) -notcontains "kit-api$Api") { $faltan += "el telefono kit-api$Api" }
    }

    $a = @{}
    if ($Info.CompileSdk) { $a['Plataforma'] = $Info.CompileSdk }
    if ($bt) { $a['BuildTools'] = $bt }
    if ($jdkMayor -lt 17) { $a['Jdk'] = $jdkMayor }
    if (-not $sinEmulador) { $a['Emulador'] = $true; $a['Api'] = $Api }
    $a['SinResumen'] = $true
    return [PSCustomObject]@{ JdkMayor = $jdkMayor; Jdk = $jdk; BuildTools = $bt; Faltan = $faltan; SetupArgs = $a }
}

function Select-GradleLine {
    <#
        Si una linea de la salida de Gradle se ensena o es ruido conocido. Un
        AGP de antes de 2020 se queja de cada paquete del SDK de ahora con una
        traza de un centenar de lineas (campos base-extension y extension-level
        que no conocia) y compila igual: asustaba y escondia lo que importa.

        Devuelve la linea, $null si es ruido, o un aviso de una linea la primera
        vez que oculta algo. -Estado guarda entre llamadas si se esta dentro de
        una de esas trazas. Las trazas de un error de verdad se ensenan: solo
        se ocultan las que empiezan por una de esas quejas.
    #>
    param([AllowEmptyString()][string]$Linea, [Parameter(Mandatory=$true)][hashtable]$Estado)

    # La red de la empresa abre el HTTPS con su propio certificado y el Java
    # del proyecto no lo conoce: el wrapper de Gradle suelta una traza de
    # treinta lineas. Se marca, para que Start-AndroidApp lo arregle y vuelva a
    # intentarlo, y se resume en una linea.
    if ($Linea -match 'PKIX path building failed|SunCertPathBuilderException|unable to find valid certification path') {
        $Estado.EnTraza = $true
        $Estado.Traza = 'certificado'
        if (-not $Estado.Certificado) {
            $Estado.Certificado = $true
            return '  (La red abre el HTTPS con un certificado de la empresa que el Java del proyecto no conoce: se arregla abajo.)'
        }
        return $null
    }

    $campo = '(base-extension|extension-level)'
    $ruido = ($Linea -match '^Mapping new ns http://schemas\.android\.com/') -or
             ($Linea -match "cvc-complex-type\.2\.4\.a.*$campo") -or
             ($Linea -match "(elemento inesperado|unexpected element) \(URI:`"`", local:`"$campo`"\)")
    if ($Linea -match "SAXParseException.*$campo") { $ruido = $true; $Estado.EnTraza = $true; $Estado.Traza = 'sdk' }
    elseif ($Estado.EnTraza) {
        if ($Linea -match '^\s+at |^\s*\.\.\. \d+ more|^\s*$|^Caused by: .*(Validator|CertPath|SSLHandshake)') {
            # La del certificado ya se aviso con lo suyo: sin el otro aviso.
            if ($Estado.Traza -eq 'certificado') { return $null }
            $ruido = $true
        }
        else { $Estado.EnTraza = $false }
    }
    if (-not $ruido) { return $Linea }
    if (-not $Estado.Avisado) {
        $Estado.Avisado = $true
        return '  (El plugin de Android de este proyecto no conoce el formato del SDK de ahora y lo avisa con trazas largas. No afecta: se ocultan.)'
    }
    return $null
}

function Get-AndroidGradleOpts {
    <#
        Las opciones de Gradle (GRADLE_OPTS) con o sin daemon. Por defecto SIN:
        el daemon se queda vivo en segundo plano entre compilaciones y la
        primera vez que arranca puede hacer saltar el aviso del firewall para
        java.exe. -ConDaemon lo enciende: la segunda compilacion y las siguientes
        son bastante mas rapidas (no rearranca la JVM de Gradle), a cambio de ese
        posible aviso y de un java.exe que se queda en memoria. Para quien
        compila muchas veces seguidas y su firewall se lo permite.
    #>
    param([switch]$ConDaemon)
    return "$AndroidGradleOptsBase -Dorg.gradle.daemon=$(if ($ConDaemon) { 'true' } else { 'false' })"
}

function Invoke-AndroidGradle {
    <#
        El gradlew del proyecto con el JDK que se le diga y el mismo entorno
        que android-shell.bat: con el proxy del kit y, por defecto, sin daemon
        (sin avisos del firewall). Con -ConDaemon enciende el daemon (modo
        rapido). Cada linea de la salida va a -Linea. Deja las variables del
        proceso como estaban. Devuelve el codigo de salida, o $null si el
        proyecto no trae gradlew.bat.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)][string]$Jdk,
        [string]$Sdk = $AndroidSdk,
        [Parameter(Mandatory=$true)][string[]]$Argumentos,
        [Parameter(Mandatory=$true)][scriptblock]$Linea,
        [switch]$ConDaemon
    )

    $gw = Join-Path $Proyecto 'gradlew.bat'
    if (-not (Test-Path -LiteralPath $gw)) { return $null }

    $entorno = Get-AndroidEnvironment -Sdk $Sdk -Jdk $Jdk
    $nombres = @($entorno.Variables.Keys) + @('GRADLE_OPTS', 'PATH')
    $previo = @{}
    foreach ($k in $nombres) { $previo[$k] = [Environment]::GetEnvironmentVariable($k, 'Process') }
    $salida = 1
    try {
        foreach ($k in $entorno.Variables.Keys) { Set-Item -LiteralPath "Env:\$k" -Value $entorno.Variables[$k] }
        $env:PATH = (@($entorno.Rutas) -join ';') + ';' + $env:PATH
        $env:GRADLE_OPTS = ("$(Get-AndroidGradleOpts -ConDaemon:$ConDaemon) $(Get-GradleProxyProps)").Trim()

        # Continue y no Stop: la salida de error de Gradle llega como registros
        # de error de PowerShell, y con Stop el primero cortaria la compilacion.
        $eap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        Push-Location -LiteralPath $Proyecto
        try {
            & $gw @Argumentos 2>&1 | ForEach-Object { & $Linea "$_" } | Out-Null
            $salida = $LASTEXITCODE
        }
        finally { Pop-Location; $ErrorActionPreference = $eap }
    }
    finally {
        foreach ($k in $nombres) { [Environment]::SetEnvironmentVariable($k, $previo[$k], 'Process') }
    }
    return $salida
}

function Get-GradleWarnings {
    <#
        Los avisos del compilador en la salida de una compilacion: las
        deprecaciones y warnings de Kotlin (lineas "w: ..."), de javac
        ("warning:" y los "Note: ... deprecated API") y de Gradle ("Deprecated
        Gradle features..."). Devuelve Total y Lineas (sin repetir), para
        resumirlos tras compilar sin tener que rebuscar en la salida.

        No cuenta como aviso una compilacion fallida (eso lo dice el error): solo
        los avisos de algo que compilo igual.
    #>
    param([AllowEmptyString()][string]$Texto)
    $patrones = @(
        '^w: ',                               # Kotlin: "w: file://...: ..."
        '^warning:',                          # javac
        '(?i)(use|override)s? .*deprecated',  # javac: "Note: ... use(s)/override(s) ... a deprecated API"
        '(?i)deprecated gradle features',     # Gradle
        '(?i)has been deprecated and .*scheduled to be removed'
    )
    $lineas = @()
    foreach ($l in @("$Texto" -split "`r?`n")) {
        $t = $l.Trim()
        if (-not $t) { continue }
        foreach ($p in $patrones) { if ($t -match $p) { $lineas += $t; break } }
    }
    $uniq = @($lineas | Select-Object -Unique)
    return [PSCustomObject]@{ Total = $uniq.Count; Lineas = $uniq }
}

function Get-GradleErrorHint {
    <#
        Un consejo en lenguaje claro para un fallo conocido de Gradle, mirando
        la salida de la compilacion, o $null si no se reconoce. Los mensajes de
        Gradle no suelen decir la causa de forma util; esto traduce los mas
        habituales, como ya se hace con PKIX y base-extension. Devuelve el
        primero que encaje.
    #>
    param([AllowEmptyString()][string]$Texto)
    if ([string]::IsNullOrEmpty($Texto)) { return $null }

    $reglas = [ordered]@{
        'SDK location not found|Define a valid SDK location' =
            "Gradle no encuentra el SDK de Android. El kit pone ANDROID_HOME; si falla, vuelve a instalar Android (la opcion de instalar) o revisa con el Diagnostico que ANDROID_HOME apunte al SDK del kit."
        'Failed to find Build Tools|Install Build-Tools|requires Build Tools' =
            "Faltan unas build-tools que el proyecto pide. Instalalas indicando su version con  -BuildTools <la version que diga>."
        'Unsupported class file major version|compiled by a more recent version of the Java|invalid source release|Could not determine java version' =
            "No cuadra la version de Java con la de Gradle/AGP del proyecto. El kit elige el JDK por el AGP; si el proyecto mezcla versiones, revisa su AGP y su wrapper de Gradle."
        'Minimum supported Gradle version|requires Gradle' =
            "La version de Gradle del wrapper del proyecto no cuadra con su plugin de Android (AGP). Eso lo fija el proyecto (gradle-wrapper.properties)."
        'Could not resolve|Could not find [a-z]|Could not download|Could not GET|status code 4\d\d' =
            "No pudo bajar una dependencia. Puede ser la red o el proxy de la empresa (mira si hay PKIX arriba) o que el repositorio no la tenga. El detalle esta tras 'What went wrong'."
        'Duplicate class|more than one file was found with OS independent path' =
            "Dos librerias del proyecto traen la misma clase (conflicto de dependencias). Es cosa del proyecto, no del kit."
        'No space left on device|not enough space|not enough disk space' =
            "Sin espacio en disco. Libera algo (la opcion 74 limpia la cache de Gradle) y reintenta."
        'error: failed to compile|resource .* not found|AAPT' =
            "Un error en los recursos (layouts, strings...) del proyecto. El detalle esta arriba, en la tarea process...Resources."
    }
    foreach ($p in $reglas.Keys) {
        if ($Texto -match $p) { return $reglas[$p] }
    }
    return $null
}

function Get-GradleErrorLocations {
    <#
        Los sitios (archivo:linea) de los primeros errores del compilador en la
        salida de una compilacion fallida, para ir directo al fallo en vez de
        rebuscar en la salida. Reconoce los de Kotlin ("e: file:///C:/...Foo.kt:12:5
        ..."), los de javac ("C:\...\Foo.java:12: error: ...") y los de recursos
        y AAPT ("C:\...\layout\main.xml:5: error: ..."). Devuelve una lista
        "archivo:linea" sin repetir, como mucho -Max (5 por defecto), con las
        barras normalizadas a \ para que la consola las deje clicar.
    #>
    param([AllowEmptyString()][string]$Texto, [int]$Max = 5)
    $sitios = @()
    foreach ($l in @("$Texto" -split "`r?`n")) {
        $t = $l.Trim()
        if (-not $t) { continue }
        $f = $null; $n = $null
        # Kotlin: "e: [file:///]<ruta>.kt:LINEA[:COL] ..."
        $mk = [regex]::Match($t, '^e:\s*(?:file:/{0,3})?([A-Za-z]:[\\/][^:]*?\.(?:kt|kts)):(\d+)')
        if ($mk.Success) { $f = $mk.Groups[1].Value; $n = $mk.Groups[2].Value }
        else {
            # javac / AAPT / recursos: "<ruta>.(java|kt|xml):LINEA[:COL][:] error"
            $mj = [regex]::Match($t, '([A-Za-z]:[\\/][^:]*?\.(?:java|kt|kts|xml)):(\d+)(?::\d+)?:?\s*(?i:error)')
            if ($mj.Success) { $f = $mj.Groups[1].Value; $n = $mj.Groups[2].Value }
        }
        if ($f) { $sitios += ('{0}:{1}' -f ($f -replace '/', '\'), $n) }
    }
    return @($sitios | Select-Object -Unique | Select-Object -First $Max)
}

function Invoke-AndroidBuild {
    <#
        Compila con Invoke-AndroidGradle, ensenando la salida segun sale pero
        sin el ruido de Select-GradleLine. Devuelve Ok, Codigo, Certificado (si
        fallo por el certificado de la red de la empresa) y Salida (lo que se
        mostro, para traducir el error con Get-GradleErrorHint), o $null si el
        proyecto no trae gradlew.bat.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)][string]$Jdk,
        [string]$Sdk = $AndroidSdk,
        [string]$Tarea = 'assembleDebug',
        [switch]$ConDaemon,
        [switch]$Offline
    )

    $estado = @{ EnTraza = $false; Avisado = $false; Certificado = $false }
    $lineas = New-Object System.Collections.Generic.List[string]
    $argumentos = @($Tarea, '--console=plain')
    if ($Offline) { $argumentos += '--offline' }
    $codigo = Invoke-AndroidGradle -Proyecto $Proyecto -Jdk $Jdk -Sdk $Sdk -ConDaemon:$ConDaemon -Argumentos $argumentos -Linea {
        param($l)
        $v = Select-GradleLine -Linea $l -Estado $estado
        if ($null -ne $v) { Write-Host $v; [void]$lineas.Add($v) }
    }
    if ($null -eq $codigo) { return $null }
    $salida = (@($lineas | Select-Object -Last 400) -join "`n")
    return [PSCustomObject]@{ Ok = ($codigo -eq 0); Codigo = $codigo; Certificado = $estado.Certificado; Salida = $salida }
}

# --------------------------------------------------------------------------
# Compilar sin red (--offline) cuando no cambio nada de las dependencias
# --------------------------------------------------------------------------

function Get-AndroidDependencyFiles {
    <#
        Los archivos de un proyecto de Gradle que deciden sus dependencias y sus
        plugins: los *.gradle / *.gradle.kts (settings y el build de cada modulo),
        gradle.properties, los *.versions.toml (catalogo de versiones) y
        gradle-wrapper.properties. En buildSrc\ y build-logic\ TAMBIEN su codigo
        (.kt/.java/.groovy): ahi se suelen declarar las dependencias en proyectos
        con plugins propios.

        No entra en build\, .gradle\, .git\, .idea\, .vscode\, node_modules\ ni
        .cxx\ (salida y herramientas), ni en src\ de los modulos (el codigo de la
        app no cambia las dependencias, y es lo que mas archivos tiene). Hasta
        -Profundidad niveles de modulos.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [int]$Profundidad = 4)
    $fuera = @('build', '.gradle', '.git', '.idea', '.vscode', 'node_modules', '.cxx')
    $res = New-Object System.Collections.Generic.List[string]
    $pend = New-Object System.Collections.Generic.Queue[object]
    $pend.Enqueue(@($Proyecto.TrimEnd('\'), 0, $false))
    while ($pend.Count -gt 0) {
        $dir, $nivel, $logica = $pend.Dequeue()
        foreach ($f in [IO.Directory]::GetFiles($dir)) {
            $n = [IO.Path]::GetFileName($f)
            if ($n -match '\.gradle(\.kts)?$' -or $n -eq 'gradle.properties' -or $n -eq 'gradle-wrapper.properties' -or
                $n -match '\.versions\.toml$' -or ($logica -and $n -match '\.(kt|java|groovy)$')) { $res.Add($f) }
        }
        if ($nivel -ge $Profundidad -and -not $logica) { continue }
        foreach ($d in [IO.Directory]::GetDirectories($dir)) {
            $dn = [IO.Path]::GetFileName($d)
            if ($fuera -contains $dn) { continue }
            $esLogica = $logica -or ($nivel -eq 0 -and @('buildSrc', 'build-logic') -contains $dn)
            if ($dn -eq 'src' -and -not $esLogica) { continue }
            $pend.Enqueue(@($d, ($nivel + 1), $esLogica))
        }
    }
    $arr = $res.ToArray()
    [Array]::Sort($arr, [StringComparer]::OrdinalIgnoreCase)
    return $arr
}

function Get-AndroidDependencyFingerprint {
    <#
        Una huella (SHA-256) del contenido de Get-AndroidDependencyFiles y de la
        tarea: assembleDebug, assembleRelease y las pruebas resuelven
        dependencias distintas, asi que cada una lleva la suya. Por CONTENIDO, no
        por fecha: un git checkout cambia las fechas sin cambiar nada.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [Parameter(Mandatory=$true)][string]$Tarea)
    $raiz = $Proyecto.TrimEnd('\')
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("tarea=$Tarea`n")
    foreach ($f in @(Get-AndroidDependencyFiles -Proyecto $raiz)) {
        $rel = $f.Substring($raiz.Length).TrimStart('\').ToLowerInvariant()
        [void]$sb.Append("$rel=$((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash)`n")
    }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($sb.ToString()))) -replace '-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Get-AndroidOfflineNota {
    <#
        La nota de -Proyecto y -Tarea: Huella y Fecha (UTC) de su ultima
        compilacion con red que salio bien, o $null. Cada linea del archivo es
        "proyecto<TAB>tarea<TAB>huella<TAB>fecha".
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)][string]$Tarea,
        [string]$Archivo = $AndroidOfflineNotas
    )
    if (-not (Test-Path -LiteralPath $Archivo)) { return $null }
    $clave = "$($Proyecto.TrimEnd('\').ToLowerInvariant())`t$Tarea`t"
    foreach ($l in [IO.File]::ReadAllLines($Archivo)) {
        if (-not $l.StartsWith($clave, [StringComparison]::Ordinal)) { continue }
        $p = $l.Substring($clave.Length).Split("`t")
        if ($p.Count -lt 2) { return $null }
        $fecha = [datetime]::MinValue
        if (-not [datetime]::TryParse($p[1], [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]'AdjustToUniversal,AssumeUniversal', [ref]$fecha)) { return $null }
        return [PSCustomObject]@{ Huella = $p[0]; Fecha = $fecha }
    }
    return $null
}

function Set-AndroidOfflineNota {
    <# Apunta (o con -Quitar, borra) la nota de -Proyecto y -Tarea, sin tocar las demas. #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)][string]$Tarea,
        [string]$Huella,
        [datetime]$Fecha = [datetime]::UtcNow,
        [switch]$Quitar,
        [string]$Archivo = $AndroidOfflineNotas
    )
    $clave = "$($Proyecto.TrimEnd('\').ToLowerInvariant())`t$Tarea`t"
    $otras = @()
    if (Test-Path -LiteralPath $Archivo) {
        $otras = @([IO.File]::ReadAllLines($Archivo) | Where-Object { $_ -and -not $_.StartsWith($clave, [StringComparison]::Ordinal) })
    }
    elseif ($Quitar) { return }
    $todas = @($otras)
    if (-not $Quitar) { $todas += "$clave$Huella`t$($Fecha.ToUniversalTime().ToString('o'))" }
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    [IO.File]::WriteAllLines($Archivo, [string[]]$todas)
}

function Test-AndroidGradleOffline {
    <#
        Si se puede compilar con --offline: la huella de ahora es la de la nota
        (no cambio nada de las dependencias) y la nota tiene menos de -MaxHoras.
        Pasado ese tiempo se vuelve a ir con red una vez, como haria Gradle con las
        versiones dinamicas (1.+) y los -SNAPSHOT, que guarda 24 h. Una nota "del
        futuro" (reloj cambiado) no vale.
    #>
    param(
        [AllowEmptyString()][string]$Huella,
        $Nota,
        [datetime]$Ahora = [datetime]::UtcNow,
        [int]$MaxHoras = $AndroidOfflineMaxHoras
    )
    if ([string]::IsNullOrEmpty($Huella) -or -not $Nota) { return $false }
    if ($Nota.Huella -ne $Huella) { return $false }
    $horas = ($Ahora.ToUniversalTime() - $Nota.Fecha.ToUniversalTime()).TotalHours
    return ($horas -ge 0 -and $horas -lt $MaxHoras)
}

function Test-GradleOfflineMiss {
    <#
        Si una compilacion con --offline fallo porque a la cache de Gradle le
        faltaba algo (y no por el codigo): entonces se repite con red. Gradle lo
        dice con "No cached version of ... available for offline mode" o, para un
        plugin, "was not found in any of the following sources".
    #>
    param([AllowEmptyString()][string]$Texto)
    return ("$Texto" -match '(?i)available for offline mode|No cached version|Could not resolve all|Could not resolve [\w.\-]+:[\w.\-]+|was not found in any of the following sources|Could not download')
}

function Invoke-AndroidBuildOfflineSiPuede {
    <#
        Invoke-AndroidBuild, pero con --offline si no cambio nada de lo que decide
        las dependencias desde la ultima compilacion CON red que salio bien (ver
        Get-AndroidDependencyFingerprint y Test-AndroidGradleOffline). Asi no se
        consulta ningun repositorio: mas rapido por el proxy de la empresa, y
        compila igual sin red o sin VPN.

        Si con --offline faltaba algo en la cache (Test-GradleOfflineMiss), se
        repite con red, sin que haya que hacer nada. Un error del codigo NO se
        repite: saldria igual. -ConRed fuerza la red (p. ej. para refrescar un
        -SNAPSHOT). Devuelve lo de Invoke-AndroidBuild mas Offline (si la que vale
        fue sin red), o $null si el proyecto no trae gradlew.bat.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)][string]$Jdk,
        [string]$Sdk = $AndroidSdk,
        [string]$Tarea = 'assembleDebug',
        [switch]$ConDaemon,
        [switch]$ConRed,
        [string]$Notas = $AndroidOfflineNotas
    )
    # Si la huella no se puede sacar (una carpeta sin permiso...), se compila con
    # red como siempre y sin nota: esto es para ir mas rapido, nunca para fallar.
    $huella = ''
    try { $huella = Get-AndroidDependencyFingerprint -Proyecto $Proyecto -Tarea $Tarea } catch { }
    $offline = (-not $ConRed) -and (Test-AndroidGradleOffline -Huella $huella -Nota (Get-AndroidOfflineNota -Proyecto $Proyecto -Tarea $Tarea -Archivo $Notas))
    if ($offline) { Write-Log "  Sin cambios en las dependencias: sin consultar la red (--offline)." "INFO" }

    $r = Invoke-AndroidBuild -Proyecto $Proyecto -Jdk $Jdk -Sdk $Sdk -Tarea $Tarea -ConDaemon:$ConDaemon -Offline:$offline
    if (-not $r) { return $null }

    if ($offline -and -not $r.Ok -and (Test-GradleOfflineMiss -Texto $r.Salida)) {
        Write-Log "  A la cache de Gradle le faltaba algo: otra vez, con red..." "WARN"
        Set-AndroidOfflineNota -Proyecto $Proyecto -Tarea $Tarea -Quitar -Archivo $Notas
        $offline = $false
        $r = Invoke-AndroidBuild -Proyecto $Proyecto -Jdk $Jdk -Sdk $Sdk -Tarea $Tarea -ConDaemon:$ConDaemon
        if (-not $r) { return $null }
    }

    # Solo una compilacion CON red que salio bien deja nota (y la fecha es la de
    # esa): una sin red no demuestra que lo de la red siga igual.
    if ($r.Ok -and -not $offline -and $huella) {
        try { Set-AndroidOfflineNota -Proyecto $Proyecto -Tarea $Tarea -Huella $huella -Archivo $Notas } catch { }
    }
    $r | Add-Member -NotePropertyName Offline -NotePropertyValue $offline -Force
    return $r
}

# La tarea que Get-AndroidClasspath le anade a Gradle solo para esa ejecucion
# (con -I, un script de inicio: el proyecto no se toca). En Groovy, que es lo
# que lee cualquier Gradle. Las clases del plugin de Android no se ven por su
# nombre desde un script de inicio: se cogen del cargador del propio plugin.
$AndroidClasspathScript = @'
// CriisDevKit: lo que usa el plugin de Android para compilar la variante debug,
// para que VS Code entienda el proyecto. Se pasa con -I: no toca el proyecto.
allprojects {
    afterEvaluate { p ->
        def android = p.extensions.findByName('android')
        if (android == null || !android.hasProperty('applicationVariants')) return
        p.tasks.create('criisdevkitClasspath') {
            doLast {
                def v = android.applicationVariants.find { it.name == 'debug' }
                if (v == null) { println 'KIT-ERROR no hay variante debug'; return }
                def jc = v.hasProperty('javaCompileProvider') ? v.javaCompileProvider.get() : v.javaCompile
                android.bootClasspath.each { println "KIT-JAR ${it}" }
                jc.classpath.files.each { println "KIT-JAR ${it}" }
                def kind = Enum.valueOf(v.class.classLoader.loadClass('com.android.build.gradle.api.SourceKind'), 'JAVA')
                v.getSourceFolders(kind).each { println "KIT-SRC ${it.dir}" }
                try { def apt = jc.options.annotationProcessorGeneratedSourcesDirectory; if (apt != null) println "KIT-SRC ${apt}" } catch (e) { }
                try { println "KIT-JAVA ${android.compileOptions.sourceCompatibility}" } catch (e) { }
            }
        }
    }
}
'@

function ConvertFrom-AndroidClasspath {
    <#
        Las lineas KIT- que escribe la tarea de $AndroidClasspathScript:
        Fuentes, Jars, Java (la version del codigo) y Error. Solo lo que existe:
        una carpeta generada que el proyecto no usa (la de aidl, por ejemplo) no
        se enlaza, y una repetida tampoco.
    #>
    param([AllowEmptyCollection()][string[]]$Lineas = @())

    $fuentes = New-Object System.Collections.Generic.List[string]
    $jars = New-Object System.Collections.Generic.List[string]
    $java = $null; $error_ = $null
    foreach ($l in $Lineas) {
        if ($l -match '^KIT-SRC (.+)$') {
            $x = $Matches[1].Trim()
            if ((Test-Path -LiteralPath $x -PathType Container) -and -not $fuentes.Contains($x)) { $fuentes.Add($x) }
        }
        elseif ($l -match '^KIT-JAR (.+)$') {
            $x = $Matches[1].Trim()
            if ((Test-Path -LiteralPath $x) -and -not $jars.Contains($x)) { $jars.Add($x) }
        }
        elseif ($l -match '^KIT-JAVA (.+)$') { $java = $Matches[1].Trim() }
        elseif ($l -match '^KIT-ERROR (.+)$') { $error_ = $Matches[1].Trim() }
    }
    return [PSCustomObject]@{ Fuentes = $fuentes.ToArray(); Jars = $jars.ToArray(); Java = $java; Error = $error_ }
}

function Get-AndroidClasspath {
    <#
        Lo que usa el plugin de Android para compilar la variante debug: las
        carpetas de codigo (las del proyecto y las que genera la compilacion: R,
        BuildConfig, las de los procesadores de anotaciones como ButterKnife) y
        los jar (android.jar y las librerias, ya sacadas de sus .aar). Es lo
        que le falta a VS Code: su extension de Java no sabe leer el plugin de
        Android, pero si un proyecto con esa lista.

        Se lo pregunta al propio Gradle con $AndroidClasspathScript. Hace falta
        haber compilado antes, que es cuando existen las carpetas generadas. Con
        el proyecto de 2019 (AGP 3.4.2): 4 carpetas y 46 jar en unos 10 s.

        Devuelve Ok, Fuentes, Jars, Java y Detalle (por que no, si no).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)][string]$Jdk,
        [string]$Modulo = 'app',
        [string]$Sdk = $AndroidSdk
    )

    $init = Join-Path ([IO.Path]::GetTempPath()) ("criisdevkit-clases-{0}.gradle" -f [guid]::NewGuid().ToString('N').Substring(0, 8))
    [IO.File]::WriteAllText($init, $AndroidClasspathScript, (New-Object System.Text.UTF8Encoding($false)))
    $tarea = if ($Modulo) { ':' + (($Modulo.Trim('\', '/')) -replace '[\\/]+', ':') + ':criisdevkitClasspath' } else { ':criisdevkitClasspath' }
    $lineas = New-Object System.Collections.Generic.List[string]
    try {
        $codigo = Invoke-AndroidGradle -Proyecto $Proyecto -Jdk $Jdk -Sdk $Sdk -Argumentos @('-q', '-I', $init, $tarea, '--console=plain') -Linea { param($l) $lineas.Add($l) }
    }
    finally { Remove-Item -LiteralPath $init -Force -ErrorAction SilentlyContinue }

    if ($null -eq $codigo) { return [PSCustomObject]@{ Ok = $false; Fuentes = @(); Jars = @(); Java = $null; Detalle = 'el proyecto no trae gradlew.bat' } }
    $r = ConvertFrom-AndroidClasspath -Lineas $lineas.ToArray()
    if ($codigo -ne 0 -or $r.Jars.Count -eq 0) {
        $motivo = if ($r.Error) { $r.Error } else { @($lineas | Where-Object { $_ -match '\S' -and $_ -notmatch '^Mapping new ns' } | Select-Object -Last 1)[0] }
        return [PSCustomObject]@{ Ok = $false; Fuentes = @(); Jars = @(); Java = $null; Detalle = "Gradle: $motivo" }
    }
    return [PSCustomObject]@{ Ok = $true; Fuentes = $r.Fuentes; Jars = $r.Jars; Java = $r.Java; Detalle = $null }
}

function Get-AndroidWorkspaceHash {
    <# Un hash corto y estable de la ruta del proyecto (sin distinguir
       mayusculas), para nombrar sus archivos en Android\vscode sin que dos
       proyectos con el mismo nombre de carpeta se pisen. #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    $sha = [Security.Cryptography.SHA1]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Proyecto.TrimEnd('\').ToLowerInvariant()))) -replace '-', '').Substring(0, 6).ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Get-AndroidBuildFingerprint {
    <#
        Una huella de los archivos que deciden las librerias del proyecto
        -build.gradle(.kts), settings.gradle(.kts), gradle.properties y los
        catalogos *.versions.toml-: su ruta, su tamano y su fecha. Si cambia,
        las librerias pueden haber cambiado y hay que recalcular la lista para
        VS Code. No mira dentro de build\ ni de .gradle\, que son resultados.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    $nombres = @('build.gradle', 'build.gradle.kts', 'settings.gradle', 'settings.gradle.kts', 'gradle.properties')
    $archivos = @(Get-ChildItem -LiteralPath $Proyecto -Recurse -File -ErrorAction SilentlyContinue |
        Where-Object { ($_.Name -in $nombres -or $_.Name -like '*.versions.toml') -and $_.FullName -notmatch '\\(build|\.gradle)\\' })
    return (@($archivos | Sort-Object FullName | ForEach-Object {
        "$($_.FullName.Substring($Proyecto.Length))|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)" }) -join "`n")
}

function Get-AndroidClasspathCached {
    <#
        Como Get-AndroidClasspath, pero guardando el resultado para no volver a
        preguntarle a Gradle (unos 6 s) en cada depuracion. Se recalcula solo
        cuando cambian los archivos que deciden las librerias (su huella) o
        cuando alguno de los jar o carpetas que guardo ya no existe (p. ej. tras
        limpiar la cache de Gradle).

        La cache es un .json junto al espacio de trabajo, en Android\vscode.
        Devuelve lo mismo que Get-AndroidClasspath y, ademas, DeCache ($true si
        no hizo falta recalcular).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)][string]$Jdk,
        [string]$Modulo = 'app',
        [string]$Sdk = $AndroidSdk,
        [string]$Cache
    )

    $Proyecto = $Proyecto.TrimEnd('\')
    if (-not $Cache) {
        $Cache = Join-Path (Join-Path $AndroidRoot 'vscode') ("{0}-{1}.classpath.json" -f (Split-Path -Leaf $Proyecto), (Get-AndroidWorkspaceHash -Proyecto $Proyecto))
    }
    $huella = Get-AndroidBuildFingerprint -Proyecto $Proyecto

    if (Test-Path -LiteralPath $Cache) {
        try {
            $g = Get-Content -LiteralPath $Cache -Raw | ConvertFrom-Json
            $existenJars = @(@($g.Jars) | Where-Object { -not (Test-Path -LiteralPath $_) }).Count -eq 0
            $existenFuentes = @(@($g.Fuentes) | Where-Object { -not (Test-Path -LiteralPath $_) }).Count -eq 0
            if ($g.Huella -eq $huella -and $existenJars -and $existenFuentes) {
                return [PSCustomObject]@{ Ok = $true; Fuentes = @($g.Fuentes); Jars = @($g.Jars); Java = $g.Java; Detalle = $null; DeCache = $true }
            }
        }
        catch { }
    }

    $r = Get-AndroidClasspath -Proyecto $Proyecto -Jdk $Jdk -Modulo $Modulo -Sdk $Sdk
    if ($r.Ok) {
        New-Item -ItemType Directory -Path (Split-Path -Parent $Cache) -Force | Out-Null
        $guardar = [ordered]@{ Huella = $huella; Fuentes = @($r.Fuentes); Jars = @($r.Jars); Java = $r.Java }
        [IO.File]::WriteAllText($Cache, ($guardar | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    }
    return [PSCustomObject]@{ Ok = $r.Ok; Fuentes = $r.Fuentes; Jars = $r.Jars; Java = $r.Java; Detalle = $r.Detalle; DeCache = $false }
}

function Sync-AndroidCorpCa {
    <#
        Que el JDK con el que compila el proyecto conozca la CA de la empresa,
        si la red abre el HTTPS con ella. Windows ya la conoce (por eso las
        descargas del kit funcionan); el JDK trae su propio almacen y no.

        Por orden: con -Certificado, ese (el que da IT); si ya se guardo una
        (con Use-CorpCert o una vez anterior), esa; y si no, se busca mirando
        quien firma los sitios de los que baja Gradle, y si Java no conoce esa
        raiz, es la de la empresa. Se guarda donde la busca el resto del kit,
        asi que los JDK que se instalen despues la llevan ya.

        Nunca pone un certificado que no sea de una CA (Test-CertEsAutoridad):
        el de un sitio no arregla nada. Paso en el primer equipo del trabajo, y
        por eso una guardada que no lo sea se ignora y se vuelve a buscar.

        Devuelve Estado (puesta | sin-interceptacion | no-se-pudo) y Detalle.
    #>
    param([Parameter(Mandatory=$true)][string]$Jdk, [string]$Certificado)

    $alias = 'criisdevkit-corp'
    $guardada = $null
    if (Test-Path -LiteralPath $CorpCaFile) {
        try { $guardada = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($CorpCaFile) } catch { }
        if ($guardada -and -not (Test-CertEsAutoridad -Cert $guardada)) { $guardada = $null }
    }
    if ($Certificado) {
        if (-not (Test-Path -LiteralPath $Certificado)) { return [PSCustomObject]@{ Estado = 'no-se-pudo'; Detalle = "no existe $Certificado" } }
        try { $cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2((Resolve-Path -LiteralPath $Certificado).ProviderPath) }
        catch { return [PSCustomObject]@{ Estado = 'no-se-pudo'; Detalle = "$Certificado no es un certificado que se pueda leer (.cer o .crt)" } }
        if (-not (Test-CertEsAutoridad -Cert $cert)) {
            return [PSCustomObject]@{ Estado = 'no-se-pudo'; Detalle = "$($cert.Subject) es el certificado de un sitio, no el de una CA: hace falta el RAIZ de la empresa" }
        }
        $detalle = "el que se indico ($($cert.Subject))"
    }
    elseif ($guardada -and (Get-JdkTrustedAliases -JdkPath $Jdk) -notcontains $alias) {
        $cert = $guardada
        $detalle = "la guardada ($($cert.Subject))"
    }
    else {
        # Los sitios de los que baja Gradle, y no otros: la empresa puede
        # dejar pasar sin abrir algunos dominios y otros no.
        $h = Find-CorpCa -Hosts @('services.gradle.org', 'dl.google.com', 'repo.maven.apache.org', 'jcenter.bintray.com') -JdkPath $Jdk
        if (-not $h.Interceptado) { return [PSCustomObject]@{ Estado = 'sin-interceptacion'; Detalle = $h.Motivo } }
        if (-not $h.Cert) { return [PSCustomObject]@{ Estado = 'no-se-pudo'; Detalle = $h.Motivo } }
        $cert = $h.Cert
        $detalle = "$($cert.Subject): $($h.Motivo)"
    }

    New-Item -ItemType Directory -Path (Split-Path -Parent $CorpCaFile) -Force | Out-Null
    [IO.File]::WriteAllBytes($CorpCaFile, $cert.Export([System.Security.Cryptography.X509Certificates.X509ContentType]::Cert))
    Write-CorpCaPem | Out-Null
    $r = Import-JdkCertificate -JdkPath $Jdk -CertPath $CorpCaFile -Alias $alias
    if (-not $r.Ok) { return [PSCustomObject]@{ Estado = 'no-se-pudo'; Detalle = (@($r.Salida) | Select-Object -Last 1) } }
    Sync-JdkCertificates | Out-Null
    return [PSCustomObject]@{ Estado = 'puesta'; Detalle = $detalle }
}

function Get-AndroidBuiltApk {
    <#
        La APK de depuracion mas reciente de un modulo, o $null. La mas
        reciente y no "la de despues de compilar": si nada cambio, Gradle no la
        reescribe, y sigue siendo la buena.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [string]$Modulo)
    $base = if ($Modulo) { Join-Path $Proyecto $Modulo } else { $Proyecto }
    return @(Get-ChildItem -LiteralPath (Join-Path $base 'build\outputs\apk') -Recurse -Filter '*.apk' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '\\androidTest\\' } | Sort-Object LastWriteTime -Descending)[0]
}

function Test-AndroidApkRuta {
    <#
        Si -Ruta es una APK ya hecha (un archivo .apk que existe) y no la carpeta
        de un proyecto. Start-AndroidApp la acepta en -Path igual que en -Apk: en
        el menu (opcion 60) solo se pregunta una ruta, y escribir ahi la de una APK
        decia "No existe la carpeta".
    #>
    param([AllowEmptyString()][string]$Ruta)
    $r = "$Ruta".Trim().Trim('"')
    if (-not $r -or $r -notmatch '(?i)\.apk$') { return $false }
    return (Test-Path -LiteralPath $r -PathType Leaf)
}

function Get-AndroidLastProject {
    <# La carpeta del ultimo proyecto de Start-AndroidApp, si sigue existiendo. #>
    param([string]$Archivo = $AndroidUltimoProyecto)
    if (-not (Test-Path -LiteralPath $Archivo)) { return $null }
    $r = ([IO.File]::ReadAllText($Archivo)).Trim()
    if ($r -and (Test-Path -LiteralPath $r -PathType Container)) { return $r }
    return $null
}

function Set-AndroidLastProject {
    param([Parameter(Mandatory=$true)][string]$Ruta, [string]$Archivo = $AndroidUltimoProyecto)
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    [IO.File]::WriteAllText($Archivo, $Ruta)
}

function Test-AndroidApkSinCambios {
    <#
        Decide si la APK que se va a instalar ya esta puesta igual en el
        telefono, para saltarse el reinstalar (un "1, Intro" sin tocar el
        codigo se vuelve casi instantaneo).

        Solo es cierto cuando se cumplen las DOS cosas:
          - el hash de la APK coincide con el que se guardo la ultima vez, y
          - la app sigue de verdad en el telefono (la salida de
            "adb shell pm path <paquete>" trae una linea "package:...").

        Si falta cualquiera de las dos (la APK cambio, o alguien borro la app o
        reseteo el telefono), hay que instalar.
    #>
    param(
        [AllowEmptyString()][string]$HashApk,
        [AllowEmptyString()][string]$HashGuardado,
        [AllowEmptyString()][string]$SalidaPmPath
    )
    if ([string]::IsNullOrWhiteSpace($HashApk)) { return $false }
    if ($HashApk -ne $HashGuardado) { return $false }
    return ("$SalidaPmPath" -match '(?im)^\s*package:')
}

function Get-AndroidInstalledHash {
    <#
        El hash de la ultima APK que se instalo de -Paquete en el telefono
        -Serie, o cadena vacia si no hay nota. Cada linea del archivo es
        "serie<TAB>paquete<TAB>hash".
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Serie,
        [Parameter(Mandatory=$true)][string]$Paquete,
        [string]$Archivo = $AndroidInstallHashes
    )
    if (-not (Test-Path -LiteralPath $Archivo)) { return '' }
    $clave = "$Serie`t$Paquete`t"
    foreach ($linea in [IO.File]::ReadAllLines($Archivo)) {
        if ($linea.StartsWith($clave, [StringComparison]::Ordinal)) {
            return $linea.Substring($clave.Length).Trim()
        }
    }
    return ''
}

function Set-AndroidInstalledHash {
    <# Apunta que de -Paquete se instalo la APK con -Hash en el telefono -Serie. #>
    param(
        [Parameter(Mandatory=$true)][string]$Serie,
        [Parameter(Mandatory=$true)][string]$Paquete,
        [Parameter(Mandatory=$true)][string]$Hash,
        [string]$Archivo = $AndroidInstallHashes
    )
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    $clave = "$Serie`t$Paquete`t"
    $otras = @()
    if (Test-Path -LiteralPath $Archivo) {
        $otras = @([IO.File]::ReadAllLines($Archivo) | Where-Object { $_ -and -not $_.StartsWith($clave, [StringComparison]::Ordinal) })
    }
    $todas = @($otras) + @("$clave$Hash")
    [IO.File]::WriteAllText($Archivo, (($todas -join "`r`n") + "`r`n"), (New-Object Text.UTF8Encoding($false)))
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

# --------------------------------------------------------------------------
# El registro de la app y la depuracion desde VS Code
# --------------------------------------------------------------------------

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
        "adb devices -l": Serie, Estado (device = listo; unauthorized = falta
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
        cuando Serie es $null) y Usb ($true si es un movil por cable). Lo comparten
        los comandos que actuan sobre un telefono ya abierto: el registro (63),
        quitar/limpiar la app (69), la captura (66), traer archivos / shell (70),
        abrir un enlace (67), los ajustes (68) y el informe (64).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Adb,
        [switch]$Usb,
        [string]$Serie,
        [string]$Paquete,
        [string]$AvdHome = $AndroidAvdHome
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
        return [PSCustomObject]@{ Serie = $null; Motivo = "No hay ningun telefono: abre el emulador (opcion 65), o conecta un movil por USB con la 'Depuracion por USB' activada."; Usb = $false }
    }
    $sel = Select-AndroidUsbDevice -Dispositivos $disp -Serie $Serie
    if ($sel.Serie -and -not $Usb) {
        $modelo = @($disp | Where-Object { $_.Serie -eq $sel.Serie })[0].Modelo
        Write-Log "No hay ningun emulador abierto: uso el movil por USB $($sel.Serie)$(if ($modelo) { " ($modelo)" })." "INFO"
    }
    return [PSCustomObject]@{ Serie = $sel.Serie; Motivo = $sel.Motivo; Usb = [bool]$sel.Serie }
}

function Get-AndroidPaqueteDelProyecto {
    <#
        El paquete (com.empresa.app) de la app de un proyecto, leido de la APK que
        se compilo (es lo mismo que se instala), o $null si aun no hay APK. Sin
        -Path, el ultimo proyecto de Start-AndroidApp. Lo usan ver el registro
        (63), abrir un enlace (67) y el idioma de los ajustes (68). Necesita
        lib\Project.ps1 cargado.
    #>
    param([string]$Path, [string]$Sdk = $AndroidSdk)
    if (-not $Path) { $Path = Get-AndroidLastProject }
    if (-not $Path) { return $null }
    $info = Get-AndroidProjectInfo -Ruta $Path
    if (-not $info) { return $null }
    $apk = Get-AndroidBuiltApk -Proyecto $Path -Modulo (Split-Path -Parent $info.Fuente)
    if (-not $apk) { return $null }
    $datos = Get-AndroidApkInfo -Apk $apk.FullName -Sdk $Sdk
    if ($datos) { return $datos.Paquete }
    return $null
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
    #>
    param([AllowEmptyString()][string]$Texto)
    $sh = "'" + ("$Texto" -replace "'", "'\''") + "'"
    return ($sh -replace '"', '\"')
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
        WaitTime si no lo hay) y Mensaje (la linea de error, si la hay).

        No se mira el codigo de salida: segun la version de Android, am termina
        con 0 aunque diga "Error: Activity not started".
    #>
    param([AllowEmptyString()][string]$Salida)
    $t = "$Salida"
    $act = [regex]::Match($t, '(?m)^Activity:\s*(\S+)')
    $ms = [regex]::Match($t, '(?m)^TotalTime:\s*(\d+)')
    if (-not $ms.Success) { $ms = [regex]::Match($t, '(?m)^WaitTime:\s*(\d+)') }
    $err = [regex]::Match($t, '(?m)^(Error:.*|.*Exception.*)$')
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
    }
}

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
        numeros de cada ajuste en su linea, y la "i" del idioma y la "r" de
        dejarlo como estaba.
    #>
    $l = @()
    foreach ($f in $AndroidAjustes) {
        if (-not $f.Menu) { continue }
        $l += '     ' + ((@($f.Menu.Keys | ForEach-Object { & { $t = "{0} {1}" -f $_, $f.Menu[$_][1]; $t.PadRight([Math]::Max(19, $t.Length + 2)) } }) -join '').TrimEnd())
    }
    $l += '     i idioma de la app      r dejarlo todo como estaba      Intro: solo ver como esta'
    return $l
}

function ConvertFrom-AndroidAjustesEleccion {
    <#
        Lo que se elige en el menu (opcion 68: "1 6", "3,8", "r", "i"...) como
        argumentos de Start-AndroidSettings. Los numeros salen de la tabla
        ($AndroidAjustes, su Menu). Devuelve Argumentos, PideIdioma (hay que
        preguntar cual) y Error (lo que no se entiende, o dos que se contradicen).
    #>
    param([AllowEmptyString()][string]$Texto)
    $mapa = Get-AndroidAjustesMenuMapa
    $ultimo = (@($mapa.Keys | ForEach-Object { [int]$_ }) | Measure-Object -Maximum).Maximum
    $toks = @("$Texto".ToLowerInvariant() -split '[\s,;]+' | Where-Object { $_ })
    $res = @(); $pide = $false; $de = @{}
    foreach ($t in $toks) {
        if ($t -eq 'r') {
            if ($toks.Count -gt 1) { return [PSCustomObject]@{ Argumentos = @(); PideIdioma = $false; Error = "La 'r' (dejarlo como estaba) va sola." } }
            $res = @('-Restaurar'); continue
        }
        if ($t -eq 'i') { $pide = $true; continue }
        if (-not $mapa.Contains($t)) { return [PSCustomObject]@{ Argumentos = @(); PideIdioma = $false; Error = "No hay opcion '$t': elige numeros del 1 al $ultimo, 'i' o 'r'." } }
        $o = $mapa[$t]
        if ($de.ContainsKey($o.Param)) {
            if ($mapa[$de[$o.Param]].Palabra -ne $o.Palabra) { return [PSCustomObject]@{ Argumentos = @(); PideIdioma = $false; Error = "La $($de[$o.Param]) y la $t se contradicen: elige una." } }
            continue
        }
        $de[$o.Param] = $t
        $res += @("-$($o.Param)", $o.Palabra)
    }
    return [PSCustomObject]@{ Argumentos = $res; PideIdioma = $pide; Error = $null }
}

# --------------------------------------------------------------------------
# Informe de la app para un ticket (opcion 64): el registro, el ultimo crash,
# los datos del telefono y de la app, y una foto de la pantalla, en un .zip
# --------------------------------------------------------------------------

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

function ConvertFrom-LogcatLine {
    <#
        Una linea de "adb logcat -v threadtime" por partes: Hora, Pid, Nivel
        (V, D, I, W, E, F), Etiqueta y Mensaje. $null si no es una linea de
        registro (las "--------- beginning of main", por ejemplo).
    #>
    param([AllowEmptyString()][string]$Linea)
    $m = [regex]::Match($Linea, '^\d\d-\d\d\s+(\d\d:\d\d:\d\d)\.\d+\s+(\d+)\s+\d+\s+([VDIWEFA])\s+(.*?)\s*: (.*)$')
    if (-not $m.Success) { return $null }
    return [PSCustomObject]@{ Hora = $m.Groups[1].Value; Pid = [int]$m.Groups[2].Value; Nivel = $m.Groups[3].Value; Etiqueta = $m.Groups[4].Value; Mensaje = $m.Groups[5].Value }
}

function Get-LogcatAppProcess {
    <#
        Si un mensaje del sistema dice que la app arranca o muere en un
        proceso: Evento (arranca | muere) y Pid, o $null. Con eso el registro
        sigue a la app aunque se cierre y se vuelva a abrir, que cambia de
        proceso (logcat --pid solo sirve para uno). Cuentan tambien sus
        subprocesos (paquete:algo).

        Android 8:  "Start proc 3263:com.app/u0a80 for activity ..."
        Android 13: "Start proc 3263:com.app/u0a80 for pre-top-activity ..."
        Muere:      "Process com.app (pid 3263) has died" (se cae)
                    "Killing 3263:com.app/u0a80 (adj 0): stop com.app" (la
                    cierran: Forzar detencion, o el sistema por memoria)
    #>
    param([AllowEmptyString()][string]$Mensaje, [Parameter(Mandatory=$true)][string]$Paquete)
    $p = [regex]::Escape($Paquete)
    $m = [regex]::Match($Mensaje, "Start proc (\d+):$p(?::[\w.]+)?/")
    if ($m.Success) { return [PSCustomObject]@{ Evento = 'arranca'; Pid = [int]$m.Groups[1].Value } }
    $m = [regex]::Match($Mensaje, "Process $p(?::[\w.]+)? \(pid (\d+)\) has died")
    if (-not $m.Success) { $m = [regex]::Match($Mensaje, "Killing (\d+):$p(?::[\w.]+)?/") }
    if ($m.Success) { return [PSCustomObject]@{ Evento = 'muere'; Pid = [int]$m.Groups[1].Value } }
    return $null
}

function Test-LogcatLinea {
    <#
        Si una linea del registro (ya partida por ConvertFrom-LogcatLine) pasa
        los filtros. -NivelMin la ensena de ese nivel para arriba, por gravedad
        (con W salen W, E y F: lo que importa al buscar un problema). -Etiqueta,
        solo las de esa etiqueta, por trozo y sin distinguir mayusculas. -Buscar,
        solo las que lleven ese texto en la etiqueta o el mensaje (un "grep"
        dentro del registro, tambien sin distinguir mayusculas). Sin filtros,
        todo pasa.
    #>
    param(
        [Parameter(Mandatory=$true)]$Linea,
        [string]$NivelMin,
        [string]$Etiqueta,
        [string]$Buscar
    )
    # Por gravedad, no alfabetico: A (Assert) es el mas grave.
    $rango = @{ V = 0; D = 1; I = 2; W = 3; E = 4; F = 5; A = 6 }
    if ($NivelMin) {
        $min = $rango["$NivelMin".ToUpperInvariant()]
        $este = $rango["$($Linea.Nivel)".ToUpperInvariant()]
        # Un nivel desconocido no recorta de mas: si no esta en la tabla, pasa.
        if ($null -ne $min -and $null -ne $este -and $este -lt $min) { return $false }
    }
    if ($Etiqueta -and ("$($Linea.Etiqueta)" -notmatch [regex]::Escape($Etiqueta))) { return $false }
    if ($Buscar -and ("$($Linea.Etiqueta) $($Linea.Mensaje)" -notmatch [regex]::Escape($Buscar))) { return $false }
    return $true
}

function Test-LogcatNivel {
    <# Si una letra es un nivel de logcat valido (para avisar antes de empezar). #>
    param([string]$Nivel)
    return ("$Nivel".ToUpperInvariant() -in @('V', 'D', 'I', 'W', 'E', 'F', 'A'))
}

function Get-LogcatLastCrash {
    <#
        El ultimo crash del registro (de "adb logcat -b crash"): el bloque que
        empieza en "FATAL EXCEPTION" y sigue con su traza (lineas de
        AndroidRuntime seguidas). Con -Paquete, el ultimo de esa app. Devuelve
        el texto del crash (sin la cabecera de cada linea, solo lo que importa),
        o $null si no hay ninguno.
    #>
    param([AllowEmptyString()][string]$Texto, [string]$Paquete)

    $crashes = New-Object System.Collections.Generic.List[object]
    $actual = $null
    foreach ($linea in @("$Texto" -split "`r?`n")) {
        $l = ConvertFrom-LogcatLine -Linea $linea
        if ($l -and $l.Etiqueta -eq 'AndroidRuntime' -and $l.Mensaje -match '^FATAL EXCEPTION') {
            $actual = [PSCustomObject]@{ Proceso = $null; Lineas = (New-Object System.Collections.Generic.List[string]) }
            [void]$actual.Lineas.Add($l.Mensaje)
            [void]$crashes.Add($actual)
        }
        elseif ($actual -and $l -and $l.Etiqueta -eq 'AndroidRuntime') {
            if ($l.Mensaje -match '^Process:\s*([^,]+)') { $actual.Proceso = $Matches[1].Trim() }
            [void]$actual.Lineas.Add($l.Mensaje)
        }
        else { $actual = $null }  # cualquier otra linea cierra el bloque
    }

    # El @() envuelve TODO el if/else: si no, un resultado de un solo elemento se
    # colapsa a escalar y $cands[-1] falla. Y .ToArray() en vez de @($crashes),
    # que @() sobre un List[object] falla en PS 5.1.
    $cands = @(if ($Paquete) { $crashes.ToArray() | Where-Object { $_.Proceso -eq $Paquete } } else { $crashes.ToArray() })
    if (-not $cands.Count) { return $null }
    return ($cands[-1].Lineas -join "`n")
}

function Test-AndroidPidVivo {
    <# Si la salida de "adb shell pidof <paquete>" indica un proceso vivo: trae
       al menos un numero (el PID). Vacia o sin digitos = no esta. #>
    param([AllowEmptyString()][string]$Salida)
    return ("$Salida" -match '\d')
}

$AndroidDepurarNombre = 'Android: depurar la app (kit)'

function Write-AndroidVsCodeWorkspace {
    <#
        Lo que hace falta para abrir el proyecto en VS Code entendido y listo
        para depurar, sin escribir nada dentro del proyecto. En -Destino
        (Android\vscode, que se va con -Quitar):

          <carpeta>-<hash>\          un proyecto "sombra" de Eclipse: .project
                                     y .classpath que enlazan -Fuentes y
                                     declaran -Jars
          <carpeta>.code-workspace   lo que se abre en VS Code: la carpeta del
                                     proyecto, la sombra, los ajustes y la
                                     configuracion para depurar

        Por que asi. La extension de Java de VS Code importa los proyectos por
        Gradle y no entiende el plugin de Android: sin clases de Android, sin
        autocompletar y con rojo en lo que compila bien. Pasarle la lista con
        java.project.referencedLibraries no sirve: con build.gradle en la
        carpeta no crea su proyecto "invisible", y trata cada archivo como
        suelto (probado: "non-project file"). Un proyecto de Eclipse si lo
        importa, aunque este fuera de la carpeta, y reconoce los archivos del
        proyecto por el enlace. Comprobado con la extension de Java 1.58 y el
        proyecto de 2019: 0 errores, autocompleta Toast, R.id (sus 227 ids) y
        la libreria de soporte, y encuentra AppCompatActivity.

        El .code-workspace se rehace cada vez: no editarlo a mano. Si ya hay
        uno con ese nombre de otro proyecto, este lleva el hash en el nombre.

        Devuelve Archivo, Sombra, Fuentes y Jars (cuantos).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [string]$Modulo = 'app',
        [Parameter(Mandatory=$true)][string]$Jdk,
        [int]$Puerto = 5005,
        [string[]]$Fuentes = @(),
        [string[]]$Jars = @(),
        [string]$Java,
        [string]$Destino = (Join-Path $AndroidRoot 'vscode')
    )

    $Proyecto = $Proyecto.TrimEnd('\')
    $nombre = Split-Path -Leaf $Proyecto
    $hash = Get-AndroidWorkspaceHash -Proyecto $Proyecto
    $sombra = Join-Path $Destino "$nombre-$hash"
    $archivo = Join-Path $Destino "$nombre.code-workspace"
    if (Test-Path -LiteralPath $archivo) {
        $de = $null
        try { $de = [string]@((Get-Content -LiteralPath $archivo -Raw | ConvertFrom-Json).folders)[0].path } catch { }
        if (-not $de -or ($de -replace '/', '\').TrimEnd('\') -ne $Proyecto) { $archivo = Join-Path $Destino "$nombre-$hash.code-workspace" }
    }
    $proyectoEclipse = "$nombre (kit)"
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $xml = { param($s) [Security.SecurityElement]::Escape(($s -replace '\\', '/')) }

    # Cada carpeta de codigo, enlazada con un nombre que diga cual es.
    $enlaces = @(); $src = @(); $usados = @{}
    foreach ($f in $Fuentes) {
        $rel = if ($f.StartsWith($Proyecto + '\', [StringComparison]::OrdinalIgnoreCase)) { $f.Substring($Proyecto.Length + 1) } else { Split-Path -Leaf $f }
        $n = $rel -replace '[\\/:\s]+', '_'; $base = $n; $i = 2
        while ($usados.ContainsKey($n)) { $n = "${base}_$i"; $i++ }
        $usados[$n] = $true
        $enlaces += "    <link><name>$(& $xml $n)</name><type>2</type><location>$(& $xml $f)</location></link>"
        $src += "  <classpathentry kind=`"src`" path=`"$(& $xml $n)`"/>"
    }
    $libs = @($Jars | ForEach-Object { "  <classpathentry kind=`"lib`" path=`"$(& $xml $_)`"/>" })

    # La version de Java del codigo, como la dice Gradle: 1.8, 11, 17...
    $nivel = '1.8'
    if ($Java -match '^1\.(\d)$') { $nivel = "1.$($Matches[1])" }
    elseif ($Java -match '^(\d+)$') { $nivel = if ([int]$Matches[1] -le 8) { "1.$($Matches[1])" } else { $Matches[1] } }

    New-Item -ItemType Directory -Path (Join-Path $sombra '.settings') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $sombra '.project'), (@(
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<projectDescription>'
        "  <name>$(& $xml $proyectoEclipse)</name>"
        "  <comment>Lo genera CriisDevKit (Start-AndroidApp -Depurar) para que VS Code entienda $(& $xml $Proyecto). Se rehace cada vez.</comment>"
        '  <projects></projects>'
        '  <buildSpec><buildCommand><name>org.eclipse.jdt.core.javabuilder</name><arguments></arguments></buildCommand></buildSpec>'
        '  <natures><nature>org.eclipse.jdt.core.javanature</nature></natures>'
        '  <linkedResources>'
    ) + $enlaces + @('  </linkedResources>', '</projectDescription>', '') -join "`r`n"), $utf8)
    [IO.File]::WriteAllText((Join-Path $sombra '.classpath'), (@(
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<classpath>'
    ) + $src + @('  <classpathentry kind="con" path="org.eclipse.jdt.launching.JRE_CONTAINER"/>') + $libs +
        @('  <classpathentry kind="output" path="bin"/>', '</classpath>', '') -join "`r`n"), $utf8)
    [IO.File]::WriteAllText((Join-Path $sombra '.settings\org.eclipse.jdt.core.prefs'), (@(
        'eclipse.preferences.version=1'
        "org.eclipse.jdt.core.compiler.codegen.targetPlatform=$nivel"
        "org.eclipse.jdt.core.compiler.compliance=$nivel"
        "org.eclipse.jdt.core.compiler.source=$nivel"
        ''
    ) -join "`r`n"), $utf8)

    $fuentesDepurar = if ($Modulo) { "`${workspaceFolder:$nombre}/$($Modulo -replace '\\', '/')/src/main/java" } else { "`${workspaceFolder:$nombre}/src/main/java" }
    $ws = [ordered]@{
        folders  = @(
            [ordered]@{ path = ($Proyecto -replace '\\', '/'); name = $nombre },
            [ordered]@{ path = ($sombra -replace '\\', '/'); name = 'clases para VS Code (kit)' }
        )
        settings = [ordered]@{
            # Sin importar por Gradle: es lo que no entiende el plugin de
            # Android. "Gradle for Java" sigue funcionando para sus tareas.
            'java.import.gradle.enabled'      = $false
            'java.import.maven.enabled'       = $false
            'java.gradle.buildServer.enabled' = 'off'
            'java.import.gradle.java.home'    = ($Jdk -replace '\\', '/')
        }
        launch   = [ordered]@{
            version        = '0.2.0'
            configurations = @([ordered]@{
                type = 'java'; name = $AndroidDepurarNombre; request = 'attach'
                hostName = 'localhost'; port = $Puerto; projectName = $proyectoEclipse
                sourcePaths = @($fuentesDepurar)
            })
        }
    }
    New-Item -ItemType Directory -Path $Destino -Force | Out-Null
    [IO.File]::WriteAllText($archivo, ($ws | ConvertTo-Json -Depth 8), $utf8)
    return [PSCustomObject]@{ Archivo = $archivo; Sombra = $sombra; Fuentes = @($Fuentes).Count; Jars = @($Jars).Count }
}

function Open-AndroidVsCodeWorkspace {
    <#
        Abre el espacio de trabajo en el VS Code elegido para depurar: el MISMO en
        el que se dejaron las extensiones (Get-VSCodeObjetivo, que prefiere el del
        equipo y solo usa el portable del kit si no hay otro). Antes se abria el
        primer code.cmd del PATH, que no tenia por que ser ese.

        Si ya estaba abierto, VS Code solo trae esa ventana al frente. El portable
        del kit va con su carpeta data\ (modo portable), asi que no se mezcla con
        una instancia del VS Code del equipo que este abierta.

        Devuelve la etiqueta del editor ("VS Code del equipo"...) para decirla, o
        $null si no hay ninguno.
    #>
    param([Parameter(Mandatory=$true)][string]$Archivo, $Editor)

    $obj = if ($Editor) { $Editor } else { Get-VSCodeObjetivo }
    if (-not $obj -or -not $obj.Cli) { return $null }
    Start-Process -FilePath $obj.Cli -ArgumentList "`"$Archivo`"" -WindowStyle Hidden | Out-Null
    return $obj.Etiqueta
}
