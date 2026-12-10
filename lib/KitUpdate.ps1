#Requires -Version 5.1
<#
    Actualizar el propio kit desde sus releases de GitHub

    NO lo carga Common.ps1: solo Update-Kit y sus pruebas.

    Antes, para tener la version nueva en el equipo del trabajo habia que
    llevarla a mano. Las releases las crea el flujo de .github\workflows\
    publicar.yml al subir una etiqueta vX.Y.Z: pasa la suite, empaqueta el kit
    y deja el zip con su SHA-256 al lado, en una release en BORRADOR: hasta que
    alguien la publica a mano en GitHub, aqui no se ve.
#>

# El repositorio de donde sale el kit. CRIISDEVKIT_REPO lo cambia para una
# copia propia (un fork, o el espejo interno de la empresa).
$KitRepo = if ($env:CRIISDEVKIT_REPO) { $env:CRIISDEVKIT_REPO.Trim().TrimEnd('/') } else { 'GuitarHeros3000/CriisDevKitPs' }

# Las carpetas que son ENTERAS del kit: tras actualizar quedan exactamente como
# en la version nueva. En la raiz, en cambio, solo se sobrescribe lo que trae la
# version nueva: alli estan tambien sources.json y los bundles de Export-Env.
$KitFolders = @('bin', 'scripts', 'lib', 'tests', 'docs', '.github')

$KitBackupDir = Join-Path $env:LOCALAPPDATA "CriisDevKit\kit-anterior"

function Get-KitLatestRelease {
    <#
        La ultima release publicada, sin gastar una consulta de la API:
        github.com redirige releases/latest a releases/tag/vX.Y.Z. Sin
        ninguna publicada, redirige a la lista, y entonces devuelve $null.
        Devuelve Tag y Version.
    #>
    $uri = Resolve-KitUrl -Uri "https://github.com/$KitRepo/releases/latest" -Quiet
    $params = @{ Uri = $uri; Method = 'Head'; UseBasicParsing = $true; TimeoutSec = 30 }
    Add-ProxyToRequest -Params $params -Uri ([Uri]$uri)
    try {
        $r = Invoke-WebRequest @params
        $final = [string]$r.BaseResponse.ResponseUri
    }
    catch { return $null }

    if ($final -match '/releases/tag/(v?(\d+\.\d+\.\d+))/?$') {
        return [PSCustomObject]@{ Tag = $Matches[1]; Version = $Matches[2] }
    }
    return $null
}

function Get-KitReleaseFiles {
    <# Las URL del zip de una version y de su SHA-256, como las publica el flujo. #>
    param([Parameter(Mandatory=$true)][string]$Tag)
    $v = $Tag.TrimStart('v')
    $base = "https://github.com/$KitRepo/releases/download/$Tag"
    return [PSCustomObject]@{
        Zip      = "$base/CriisDevKitPs-$v.zip"
        Sha256   = "$base/CriisDevKitPs-$v.zip.sha256"
        FileName = "CriisDevKitPs-$v.zip"
    }
}

function Get-KitReleaseNotes {
    <#
        Las notas (el cuerpo) de una release, de la API de GitHub, para ver que
        trae antes de actualizar. Cadena vacia si no se pudo: una red sin API, un
        espejo interno que no la tenga, o el limite de peticiones; en ese caso
        Update-Kit sigue y solo deja el enlace a la pagina de la release. Con
        -Token, para un repositorio privado.
    #>
    param([Parameter(Mandatory=$true)][string]$Tag, [string]$Token)
    $json = Invoke-JsonApi -Uri "https://api.github.com/repos/$KitRepo/releases/tags/$Tag" -Headers (Get-KitApiHeaders -Token $Token) -Quiet
    if (-not $json -or -not $json.body) { return '' }
    return [string]$json.body
}

# --------------------------------------------------------------------------
# Un repositorio privado: con token
# --------------------------------------------------------------------------
#
# Sin identificarse, GitHub no ensena nada de un repositorio privado: ni sus
# releases ni sus archivos. Con un token (de solo lectura, de ese repositorio)
# todo va por la API: la release, sus notas y, para bajar el zip, el enlace
# firmado y temporal que da la API de cada archivo, que se baja ya sin token y
# por Invoke-Download como siempre (proxy, reanudar, SHA-256, cache).

# Cifrado con DPAPI (ConvertFrom-SecureString): solo lo descifra este usuario en
# este equipo. Copiar el archivo a otro equipo no sirve de nada.
$KitTokenFile = Join-Path $env:LOCALAPPDATA "CriisDevKit\github-token.txt"

function Get-KitGitHubToken {
    <#
        El token para un repositorio privado: el de CRIISDEVKIT_GITHUB_TOKEN, o el
        que se guardo con Update-Kit -Token (-SoloGuardado: ese, aunque haya
        variable). '' si no hay (o si no se puede descifrar: de otro usuario o de
        otro equipo).
    #>
    param([string]$Archivo = $KitTokenFile, [switch]$SoloGuardado)
    if ($env:CRIISDEVKIT_GITHUB_TOKEN -and -not $SoloGuardado) { return $env:CRIISDEVKIT_GITHUB_TOKEN.Trim() }
    if (-not (Test-Path -LiteralPath $Archivo)) { return '' }
    try {
        # -ErrorAction Stop: si no, un archivo que no se descifra deja un error
        # en rojo que el catch no recoge.
        $s = ConvertTo-SecureString -String ([IO.File]::ReadAllText($Archivo).Trim()) -ErrorAction Stop
        $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
        try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) }
        finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
    }
    catch { return '' }
}

function Save-KitGitHubToken {
    <# Guarda el token cifrado para este usuario y este equipo (DPAPI). #>
    param([Parameter(Mandatory=$true)][securestring]$Token, [string]$Archivo = $KitTokenFile)
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    [IO.File]::WriteAllText($Archivo, (ConvertFrom-SecureString -SecureString $Token))
}

function Get-KitApiHeaders {
    <# Las cabeceras para la API de GitHub; con -Token, identificado. #>
    param([string]$Token, [string]$Accept = 'application/vnd.github+json')
    $h = @{ 'User-Agent' = "CriisDevKit/$KitVersion"; 'Accept' = $Accept }
    if ($Token) { $h['Authorization'] = "Bearer $Token" }
    return $h
}

function Get-KitReleaseApi {
    <#
        Una release por la API (la ultima, o la de -Tag): Tag, Version y Assets
        (nombre del archivo -> su URL en la API). Es lo que hace falta con un
        repositorio privado, donde github.com sin identificarse no ensena nada.
        $null si no se pudo (sin token valido, sin red, o no existe).
    #>
    param([string]$Tag, [string]$Token)
    $uri = if ($Tag) { "https://api.github.com/repos/$KitRepo/releases/tags/$Tag" } else { "https://api.github.com/repos/$KitRepo/releases/latest" }
    $json = Invoke-JsonApi -Uri $uri -Headers (Get-KitApiHeaders -Token $Token) -Quiet
    if (-not $json -or "$($json.tag_name)" -notmatch '^(v?(\d+\.\d+\.\d+))$') { return $null }
    $assets = @{}
    foreach ($a in @($json.assets)) { if ($a.name) { $assets[[string]$a.name] = [string]$a.url } }
    return [PSCustomObject]@{ Tag = $Matches[1]; Version = $Matches[2]; Assets = $assets }
}

function Resolve-KitAssetDownload {
    <#
        El enlace de descarga de un archivo de una release, de su URL en la API
        (-Api): la API contesta con una redireccion a un enlace firmado y
        temporal, que se baja ya sin token. Se pide sin seguirla para no mandar
        el token a otro sitio. $null si no se pudo.
    #>
    param([Parameter(Mandatory=$true)][string]$Api, [string]$Token)
    $params = @{ Uri = $Api; Headers = (Get-KitApiHeaders -Token $Token -Accept 'application/octet-stream'); MaximumRedirection = 0; UseBasicParsing = $true; TimeoutSec = 60; ErrorAction = 'SilentlyContinue' }
    Add-ProxyToRequest -Params $params -Uri ([Uri]$Api)
    try { $r = Invoke-WebRequest @params } catch { return $null }
    if ($r -and ([int]$r.StatusCode -in @(301, 302, 303, 307, 308)) -and $r.Headers.Location) { return [string]$r.Headers.Location }
    return $null
}

function Test-KitGitHubToken {
    <# Si el token deja ver el repositorio del kit (la API contesta su ficha). #>
    param([Parameter(Mandatory=$true)][string]$Token)
    $json = Invoke-JsonApi -Uri "https://api.github.com/repos/$KitRepo" -Headers (Get-KitApiHeaders -Token $Token) -Quiet
    return [bool]($json -and $json.full_name)
}

function Format-ReleaseNotes {
    <#
        Deja el cuerpo de una release en lineas para ensenarlo en consola: quita
        los espacios del final de cada linea, colapsa los huecos de dos o mas
        lineas en blanco en uno, recorta los blancos del principio y del final, y
        corta a -Max lineas avisando de cuantas quedan. Devuelve un array (vacio
        si no hay notas).
    #>
    param(
        [AllowEmptyString()][string]$Texto,
        [int]$Max = 40
    )
    if ([string]::IsNullOrWhiteSpace($Texto)) { return @() }
    $lineas = @(($Texto -split "`r?`n") | ForEach-Object { $_.TrimEnd() })

    $limpio = @()
    $blancoAntes = $false
    foreach ($l in $lineas) {
        $esBlanco = [string]::IsNullOrWhiteSpace($l)
        if ($esBlanco -and $blancoAntes) { continue }
        $limpio += $l
        $blancoAntes = $esBlanco
    }

    # Recortar blancos de los extremos por indice (sin rangos invertidos en PS).
    $ini = 0; $fin = $limpio.Count - 1
    while ($ini -le $fin -and [string]::IsNullOrWhiteSpace($limpio[$ini])) { $ini++ }
    while ($fin -ge $ini -and [string]::IsNullOrWhiteSpace($limpio[$fin])) { $fin-- }
    if ($ini -gt $fin) { return @() }
    $limpio = @($limpio[$ini..$fin])

    if ($limpio.Count -le $Max) { return @($limpio) }
    return @($limpio[0..($Max - 1)]) + @("... ($($limpio.Count - $Max) linea(s) mas; todo en la pagina de la release)")
}

function Get-KitVersionFromFolder {
    <# El $KitVersion que declara el Common.ps1 de una copia del kit. #>
    param([Parameter(Mandatory=$true)][string]$Raiz)
    $common = Join-Path $Raiz 'lib\Common.ps1'
    if (-not (Test-Path -LiteralPath $common)) { return $null }
    $m = Select-String -LiteralPath $common -Pattern '^\s*\$KitVersion\s*=\s*"([^"]+)"' | Select-Object -First 1
    if ($m) { return $m.Matches[0].Groups[1].Value }
    return $null
}

function Test-KitFolderLooksComplete {
    <#
        Si una carpeta tiene pinta de ser el kit entero, y no un zip a medias o
        cualquier otra cosa: sin esto, "actualizar" con un zip equivocado
        dejaria el kit sin sus comandos.
    #>
    param([Parameter(Mandatory=$true)][string]$Raiz)
    foreach ($f in @('lib\Common.ps1', 'Menu.bat', 'scripts\kit\Update-Kit.ps1', 'bin\kit\Update-Kit.bat')) {
        if (-not (Test-Path -LiteralPath (Join-Path $Raiz $f))) { return $false }
    }
    return $true
}

function Get-KitUpdatePlan {
    <#
        Lee que cambiaria al poner -Nuevo sobre -Destino, SIN tocar nada: para
        ensenarlo antes de actualizar. Devuelve Cambian (archivos nuevos o
        distintos, por su SHA-256) y Sobran (de las carpetas enteras del kit, lo
        que la version nueva ya no trae). Rutas relativas a la raiz del kit.

        Es la misma cuenta que hace Update-KitFiles para aplicar: vive aparte
        para que el "ver que cambia" y el "aplicar" no puedan discrepar.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Nuevo,
        [Parameter(Mandatory=$true)][string]$Destino
    )
    $Nuevo = (Resolve-Path -LiteralPath $Nuevo).ProviderPath.TrimEnd('\')
    $Destino = (Resolve-Path -LiteralPath $Destino).ProviderPath.TrimEnd('\')

    $archivosNuevos = @(Get-ChildItem -LiteralPath $nuevo -Recurse -File -Force | ForEach-Object { $_.FullName.Substring($nuevo.Length + 1) })
    $setNuevos = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($a in $archivosNuevos) { [void]$setNuevos.Add($a) }

    $sobran = @()
    foreach ($c in $KitFolders) {
        $d = Join-Path $destino $c
        if (-not (Test-Path -LiteralPath $d)) { continue }
        foreach ($f in (Get-ChildItem -LiteralPath $d -Recurse -File -Force)) {
            $rel = $f.FullName.Substring($destino.Length + 1)
            if (-not $setNuevos.Contains($rel)) { $sobran += $rel }
        }
    }

    $cambian = @()
    foreach ($rel in $archivosNuevos) {
        $actual = Join-Path $destino $rel
        if (-not (Test-Path -LiteralPath $actual)) { $cambian += $rel; continue }
        if ((Get-FileSha256 -FilePath $actual) -ne (Get-FileSha256 -FilePath (Join-Path $nuevo $rel))) { $cambian += $rel }
    }

    return [PSCustomObject]@{ Cambian = @($cambian); Sobran = @($sobran) }
}

function Update-KitFiles {
    <#
    .SYNOPSIS
        Pone en -Destino el kit de -Nuevo. Devuelve lo que hizo.
    .DESCRIPTION
        - Las carpetas del kit (bin, scripts, lib...) quedan EXACTAMENTE como en
          -Nuevo: lo que ya no trae, se borra. Un script que cambio de carpeta
          dejaba si no una copia vieja que Resolve-KitScript podia encontrar
          antes que la buena.
        - En la raiz solo se escribe lo que trae -Nuevo, y no se borra nada:
          ahi viven tambien sources.json y los bundles de Export-Env.
        - Los .bat que cambian NO se escriben aqui: se devuelven en
          BatsPendientes. cmd lee un .bat a trozos mientras lo ejecuta, y
          sobrescribir el que esta corriendo (Update-Kit.bat, o Menu.bat si se
          llego desde el menu) le hace ejecutar lineas que no son. Quien llama
          los pone cuando el .bat ya haya terminado.
        - Antes de tocar nada, copia lo que va a cambiar en -Respaldo.

        Devuelve Escritos, Borrados y BatsPendientes (pares Origen/Destino).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Nuevo,
        [Parameter(Mandatory=$true)][string]$Destino,
        [Parameter(Mandatory=$true)][string]$Respaldo,
        # Se anota en el respaldo ANTES de tocar nada: si algo falla a mitad,
        # -Revertir tiene que poder deshacer lo que si se hizo.
        [string]$VersionAnterior = $KitVersion
    )

    $Nuevo = (Resolve-Path -LiteralPath $Nuevo).ProviderPath.TrimEnd('\')
    $Destino = (Resolve-Path -LiteralPath $Destino).ProviderPath.TrimEnd('\')

    # La misma cuenta que ensena Get-KitUpdatePlan (una sola implementacion).
    $plan = Get-KitUpdatePlan -Nuevo $nuevo -Destino $destino
    $cambian = @($plan.Cambian)
    $sobran  = @($plan.Sobran)

    # Respaldo de lo que se va a tocar: lo que cambia y lo que se borra.
    if (Test-Path -LiteralPath $Respaldo) { Remove-Item -LiteralPath $Respaldo -Recurse -Force }
    New-Item -ItemType Directory -Path $Respaldo -Force | Out-Null
    foreach ($rel in @($cambian) + @($sobran)) {
        $actual = Join-Path $destino $rel
        if (-not (Test-Path -LiteralPath $actual)) { continue }
        $copia = Join-Path $Respaldo $rel
        New-Item -ItemType Directory -Path (Split-Path -Parent $copia) -Force | Out-Null
        Copy-Item -LiteralPath $actual -Destination $copia -Force
    }
    # Lo que es NUEVO en esta version se apunta, para que revertir lo quite.
    $nuevosDeVerdad = @($cambian | Where-Object { -not (Test-Path -LiteralPath (Join-Path $destino $_)) })
    Set-Content -LiteralPath (Join-Path $Respaldo '.criisdevkit-anadidos.txt') -Value $nuevosDeVerdad -Encoding ASCII
    Set-Content -LiteralPath (Join-Path $Respaldo '.criisdevkit-version') -Value $VersionAnterior -Encoding ASCII

    $pendientes = @()
    $escritos = 0
    foreach ($rel in $cambian) {
        $origen = Join-Path $nuevo $rel
        $dest = Join-Path $destino $rel
        if ($rel -like '*.bat' -and (Test-Path -LiteralPath $dest)) {
            $pendientes += [PSCustomObject]@{ Origen = $origen; Destino = $dest }
            continue
        }
        New-Item -ItemType Directory -Path (Split-Path -Parent $dest) -Force | Out-Null
        Copy-Item -LiteralPath $origen -Destination $dest -Force
        $escritos++
    }

    foreach ($rel in $sobran) {
        Remove-Item -LiteralPath (Join-Path $destino $rel) -Force -ErrorAction SilentlyContinue
    }
    # Las carpetas que queden vacias tambien sobran.
    foreach ($c in $KitFolders) {
        $d = Join-Path $destino $c
        if (-not (Test-Path -LiteralPath $d)) { continue }
        Get-ChildItem -LiteralPath $d -Recurse -Directory -Force | Sort-Object { $_.FullName.Length } -Descending | ForEach-Object {
            if (@(Get-ChildItem -LiteralPath $_.FullName -Force).Count -eq 0) { Remove-Item -LiteralPath $_.FullName -Force }
        }
    }

    return [PSCustomObject]@{ Escritos = $escritos; Borrados = @($sobran).Count; BatsPendientes = $pendientes }
}

function Restore-KitBackup {
    <#
        Deshace la ultima actualizacion con lo que guardo Update-KitFiles:
        vuelve a poner lo que cambio o se borro, y quita lo que la version
        nueva anadio. Devuelve lo mismo que Update-KitFiles.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Respaldo,
        [Parameter(Mandatory=$true)][string]$Destino
    )

    $Respaldo = (Resolve-Path -LiteralPath $Respaldo).ProviderPath.TrimEnd('\')
    $Destino = (Resolve-Path -LiteralPath $Destino).ProviderPath.TrimEnd('\')
    $marcas = @('.criisdevkit-anadidos.txt', '.criisdevkit-version')

    $pendientes = @(); $escritos = 0; $borrados = 0
    foreach ($f in (Get-ChildItem -LiteralPath $respaldo -Recurse -File -Force)) {
        $rel = $f.FullName.Substring($respaldo.Length + 1)
        if ($marcas -contains $rel) { continue }
        $dest = Join-Path $destino $rel
        if ($rel -like '*.bat' -and (Test-Path -LiteralPath $dest)) {
            $pendientes += [PSCustomObject]@{ Origen = $f.FullName; Destino = $dest }
            continue
        }
        New-Item -ItemType Directory -Path (Split-Path -Parent $dest) -Force | Out-Null
        Copy-Item -LiteralPath $f.FullName -Destination $dest -Force
        $escritos++
    }

    $lista = Join-Path $respaldo '.criisdevkit-anadidos.txt'
    if (Test-Path -LiteralPath $lista) {
        foreach ($rel in (Get-Content -LiteralPath $lista | Where-Object { $_.Trim() })) {
            # Solo dentro del kit, por si alguien toca la lista a mano.
            if ($rel -match '(^|\\)\.\.(\\|$)' -or [IO.Path]::IsPathRooted($rel)) { continue }
            $f = Join-Path $destino $rel
            if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force; $borrados++ }
        }
    }
    return [PSCustomObject]@{ Escritos = $escritos; Borrados = $borrados; BatsPendientes = $pendientes }
}

function Start-DeferredCopy {
    <#
        Copia unos archivos unos segundos DESPUES de que termine este proceso,
        desde un cmd aparte y oculto. Es para los .bat que cambian: el que
        esta en marcha no se puede sobrescribir mientras cmd lo lee.
    #>
    param(
        [Parameter(Mandatory=$true)][object[]]$Pares,
        [int]$Segundos = 3
    )
    if ($Pares.Count -eq 0) { return }

    # Los nuevos se dejan en una carpeta temporal propia: la del zip se borra
    # al terminar este proceso.
    $espera = Join-Path ([IO.Path]::GetTempPath()) ("criisdevkit-bats-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $espera -Force | Out-Null
    $lineas = @('@echo off', "ping -n $($Segundos + 1) 127.0.0.1 >nul")
    $i = 0
    foreach ($p in $Pares) {
        $tmp = Join-Path $espera "$i.bat"
        Copy-Item -LiteralPath $p.Origen -Destination $tmp -Force
        $lineas += "copy /y `"$tmp`" `"$($p.Destino)`" >nul"
        $i++
    }
    $lineas += "rd /s /q `"$espera`""
    $script = Join-Path ([IO.Path]::GetTempPath()) ("criisdevkit-bats-" + [Guid]::NewGuid().ToString('N').Substring(0, 8) + '.cmd')
    Set-Content -LiteralPath $script -Value $lineas -Encoding ASCII
    # El script se borra a si mismo al final (del de una linea, que cmd ya leyo).
    Add-Content -LiteralPath $script -Value "(goto) 2>nul & del `"%~f0`"" -Encoding ASCII
    Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\cmd.exe') -ArgumentList @('/c', "`"$script`"") -WindowStyle Hidden
}
