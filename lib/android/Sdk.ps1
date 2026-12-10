#Requires -Version 5.1
<#
    Android: el indice de Google, instalar sus paquetes sin sdkmanager, las
    licencias y un SDK que ya hubiera.

    Parte de lib\Android.ps1, que es quien la carga (ver alli el orden).
#>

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
