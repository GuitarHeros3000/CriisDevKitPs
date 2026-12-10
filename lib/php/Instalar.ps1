#Requires -Version 5.1
<#
    PHP: elegir y bajar PHP y Composer, preparar el php.ini (extensiones y la
    CA) y el shell (opciones 80 y 81).

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

function Select-PhpWindowsBuild {
    <#
        Del indice de windows.php.net (releases.json, ya convertido de JSON)
        elige la build que instala el kit: la NTS (sin hilos, la de linea de
        comandos) de 64 bits de la -Linea pedida (p. ej. '8.4'). El nombre del
        compilador (vs16/vs17...) lo pone Google en la clave y cambia por rama,
        asi que NO se compone: se busca la clave que empiece por 'nts-' y acabe
        en '-x64'. Devuelve Version, FileName, Url y Sha256, o $null.
    #>
    param(
        [Parameter(Mandatory=$true)]$Json,
        [Parameter(Mandatory=$true)][string]$Linea
    )
    $rama = $Json.$Linea
    if (-not $rama) { return $null }
    $build = $null
    foreach ($prop in $rama.PSObject.Properties) {
        if ($prop.Name -match '^nts-.+-x64$' -and $prop.Value -and $prop.Value.zip -and $prop.Value.zip.path) {
            $build = $prop.Value; break
        }
    }
    if (-not $build) { return $null }
    $nombre = $build.zip.path
    return [PSCustomObject]@{
        Version  = $rama.version
        FileName = $nombre
        Url      = $PhpWindowsBase + $nombre
        Sha256   = $build.zip.sha256
    }
}

function Get-PhpRelease {
    <# La build de PHP para Windows de la -Linea (o la por defecto), leida del
       indice oficial. $null si no se pudo. #>
    param([string]$Linea = $PhpLineaPorDefecto)
    $l = $Linea.Trim()
    if ($l -notmatch '^\d+\.\d+$') {
        Write-Log "Version de PHP no valida: '$Linea'. Usa una linea como 8.4." "ERROR"
        return $null
    }
    $json = Invoke-JsonApi -Uri $PhpWindowsReleasesApi
    if (-not $json) {
        Write-Log "No se pudo leer el indice de PHP (windows.php.net)." "ERROR"
        return $null
    }
    $b = Select-PhpWindowsBuild -Json $json -Linea $l
    if (-not $b) { Write-Log "No hay PHP $l (NTS x64) en el indice de windows.php.net." "ERROR"; return $null }
    return $b
}

function Select-ComposerStable {
    <#
        Del /versions de getcomposer.org (ya convertido de JSON) saca el ultimo
        Composer del canal 'stable': su version y la URL del .phar. El .sha256
        no viene aqui; se pide aparte al .sha256sum de junto al .phar.
    #>
    param([Parameter(Mandatory=$true)]$Json)
    $e = @($Json.stable)[0]
    if (-not $e -or -not $e.path) { return $null }
    return [PSCustomObject]@{
        Version = $e.version
        Url     = $ComposerBase + $e.path
        ShaUrl  = $ComposerBase + $e.path + '.sha256sum'
    }
}

function Get-ComposerRelease {
    <# El ultimo Composer estable: Version, Url y Sha256 (del .sha256sum). $null si no. #>
    $json = Invoke-JsonApi -Uri $ComposerVersionsApi
    if (-not $json) { Write-Log "No se pudo leer las versiones de Composer (getcomposer.org)." "ERROR"; return $null }
    $c = Select-ComposerStable -Json $json
    if (-not $c) { Write-Log "No se encontro un Composer estable en getcomposer.org." "ERROR"; return $null }
    $sha = Get-Sha256FromShasums -Uri $c.ShaUrl -FileName 'composer.phar'
    return [PSCustomObject]@{ Version = $c.Version; Url = $c.Url; Sha256 = $sha }
}

function Set-PhpIniDirective {
    <#
        Pone una directiva en el texto de un php.ini: si ya esta (comentada o
        no) se reescribe esa linea; si no, se anade al final. Devuelve el texto
        nuevo. El valor se mete tal cual (si lleva espacios, el llamador lo
        entrecomilla).
    #>
    param(
        [Parameter(Mandatory=$true)][AllowEmptyString()][string]$Texto,
        [Parameter(Mandatory=$true)][string]$Clave,
        [Parameter(Mandatory=$true)][string]$Valor
    )
    # [^\r\n]* y sin $: coge el contenido de la linea pero deja su CRLF, para no
    # dejar el archivo con finales de linea mezclados.
    $patron = '(?m)^[ \t]*;?[ \t]*' + [regex]::Escape($Clave) + '[ \t]*=[^\r\n]*'
    $nueva = "$Clave=$Valor"
    if ([regex]::IsMatch($Texto, $patron)) {
        return [regex]::Replace($Texto, $patron, [System.Text.RegularExpressions.MatchEvaluator]{ param($m) $nueva }, 1)
    }
    $sep = if ($Texto -and -not $Texto.EndsWith("`n")) { "`r`n" } else { '' }
    return $Texto + $sep + $nueva + "`r`n"
}

function Enable-PhpExtension {
    <#
        Descomenta una extension en el texto de un php.ini: ';extension=curl' ->
        'extension=curl'. Si no estaba, la anade. Devuelve el texto nuevo. Si ya
        estaba activa, lo deja igual.
    #>
    param(
        [Parameter(Mandatory=$true)][AllowEmptyString()][string]$Texto,
        [Parameter(Mandatory=$true)][string]$Nombre
    )
    # El lookahead (?=\r?\n|$) acota la linea sin comerse su CRLF.
    $patron = '(?m)^[ \t]*;[ \t]*extension[ \t]*=[ \t]*' + [regex]::Escape($Nombre) + '[ \t]*(?=\r?\n|$)'
    $activa = "extension=$Nombre"
    if ([regex]::IsMatch($Texto, $patron)) {
        return [regex]::Replace($Texto, $patron, [System.Text.RegularExpressions.MatchEvaluator]{ param($m) $activa }, 1)
    }
    # Ya activa?
    if ([regex]::IsMatch($Texto, '(?m)^[ \t]*extension[ \t]*=[ \t]*' + [regex]::Escape($Nombre) + '[ \t]*(?=\r?\n|$)')) { return $Texto }
    $sep = if ($Texto -and -not $Texto.EndsWith("`n")) { "`r`n" } else { '' }
    return $Texto + $sep + $activa + "`r`n"
}

function Get-PhpCafile {
    <# Donde vive el bundle de CA de una instalacion de PHP. #>
    param([Parameter(Mandatory=$true)][string]$PhpPath)
    return (Join-Path $PhpPath 'extras\ssl\cacert.pem')
}

function Set-PhpCorpCa {
    <#
        Anade la CA de la empresa al bundle de CA de una instalacion de PHP, si
        no esta ya. Asi Composer y las llamadas HTTPS de PHP confian en el
        certificado con que la red del trabajo re-firma todo. No reescribe el
        bundle: solo anade, para no perder las raices publicas. Devuelve $true si
        lo dejo puesto.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$PhpPath,
        [string]$PemPath = $CorpCaPem
    )
    if (-not (Test-Path -LiteralPath $PemPath)) { return $false }
    $cafile = Get-PhpCafile -PhpPath $PhpPath
    if (-not (Test-Path -LiteralPath $cafile)) { return $false }
    $corp = ([IO.File]::ReadAllText($PemPath)).Trim()
    if (-not $corp) { return $false }
    $actual = [IO.File]::ReadAllText($cafile)
    # Por el cuerpo del PEM, no por un comentario: si ya esta, no se duplica.
    $marca = ($corp -split "`n" | Where-Object { $_ -notmatch 'CERTIFICATE|^\s*$' } | Select-Object -First 1)
    if ($marca -and $actual.Contains($marca.Trim())) { return $true }
    [IO.File]::WriteAllText($cafile, $actual.TrimEnd() + "`r`n`r`n# CriisDevKit: CA de la empresa`r`n" + $corp + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
    return $true
}

function Get-PhpCorpCa {
    <# Si el bundle de CA de esa instalacion de PHP ya lleva la CA de la empresa. #>
    param(
        [Parameter(Mandatory=$true)][string]$PhpPath,
        [string]$PemPath = $CorpCaPem
    )
    $cafile = Get-PhpCafile -PhpPath $PhpPath
    if (-not (Test-Path -LiteralPath $cafile) -or -not (Test-Path -LiteralPath $PemPath)) { return $false }
    $corp = ([IO.File]::ReadAllText($PemPath)).Trim()
    $marca = ($corp -split "`n" | Where-Object { $_ -notmatch 'CERTIFICATE|^\s*$' } | Select-Object -First 1)
    if (-not $marca) { return $false }
    return ([IO.File]::ReadAllText($cafile)).Contains($marca.Trim())
}

function Test-CacertEnVentana {
    <# Si el cacert.pem guardado en -Escrito sigue siendo reciente a dia de
       -Ahora: dentro de la ventana de -Dias. Puro, para probar la caducidad sin
       esperar dias ni tocar el reloj. #>
    param(
        [Parameter(Mandatory=$true)][datetime]$Escrito,
        [Parameter(Mandatory=$true)][datetime]$Ahora,
        [Parameter(Mandatory=$true)][int]$Dias
    )
    return ($Escrito -gt $Ahora.AddDays(-$Dias))
}

function Get-CacertFromCache {
    <#
        Copia el cacert.pem de la cache del kit a -Destino si la cache existe y es
        reciente (hasta -MaxDias). Devuelve $true si lo copio, $false si no habia
        o estaba pasado de fecha. Asi una segunda linea de PHP -o un reinstalar-
        no vuelve a bajar el mismo bundle.

        Guarda las raices PUBLICAS tal cual se bajaron: la CA de la empresa se
        anade despues, en la copia de cada linea (Set-PhpCorpCa), no aqui.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Destino,
        [int]$MaxDias = $CacertCacheMaxDias,
        [string]$Cache = $CacertCacheFile
    )
    if (-not (Test-Path -LiteralPath $Cache)) { return $false }
    $i = Get-Item -LiteralPath $Cache
    if (-not (Test-CacertEnVentana -Escrito $i.LastWriteTime -Ahora (Get-Date) -Dias $MaxDias)) { return $false }
    try {
        New-Item -ItemType Directory -Path (Split-Path -Parent $Destino) -Force -ErrorAction SilentlyContinue | Out-Null
        Copy-Item -LiteralPath $Cache -Destination $Destino -Force
        return $true
    }
    catch { return $false }
}

function Save-CacertToCache {
    <# Guarda una copia del cacert.pem recien bajado en la cache del kit, para
       reutilizarlo la proxima vez (ver Get-CacertFromCache). Best-effort: si no
       se puede escribir, no es un fallo. #>
    param(
        [Parameter(Mandatory=$true)][string]$Origen,
        [string]$Cache = $CacertCacheFile
    )
    if (-not (Test-Path -LiteralPath $Origen)) { return $false }
    try {
        New-Item -ItemType Directory -Path (Split-Path -Parent $Cache) -Force -ErrorAction SilentlyContinue | Out-Null
        Copy-Item -LiteralPath $Origen -Destination $Cache -Force
        return $true
    }
    catch { return $false }
}


function Write-PhpShell {
    <#
        php<tag>-shell.bat: una consola con PHP y Composer en el PATH. COMPOSER_HOME
        (config, auth) y COMPOSER_CACHE_DIR (los paquetes ya bajados) van dentro
        del kit -no en el perfil del usuario, para que sea portable- y los
        comparten todas las lineas y proyectos: lo bajado una vez se reaprovecha.
        COMPOSER_CAFILE apunta al bundle de CA, de modo que Composer confie en el
        HTTPS tambien en la red del trabajo.

        Si hay un proxy de empresa, tambien pone HTTP_PROXY/HTTPS_PROXY: Composer
        no guarda el proxy en su config, solo lo lee del entorno (ver
        Get-ComposerProxyLines). Un cambio de proxy o de clave se recoge
        rehaciendo el shell (Update-GeneratedShells).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$PhpPath,
        [Parameter(Mandatory=$true)][string]$Version
    )
    $tag = $Version -replace '\.', ''
    $phpCmd    = ConvertTo-CmdLiteral $PhpPath
    $cafileCmd = ConvertTo-CmdLiteral (Get-PhpCafile -PhpPath $PhpPath)
    $homeCmd   = ConvertTo-CmdLiteral $ComposerHome
    $cacheCmd  = ConvertTo-CmdLiteral $ComposerCacheDir

    $lines = @(
        "@echo off",
        "set `"PATH=$phpCmd;%PATH%`"",
        "set `"COMPOSER_HOME=$homeCmd`"",
        "set `"COMPOSER_CACHE_DIR=$cacheCmd`"",
        "set `"COMPOSER_CAFILE=$cafileCmd`""
    )
    $lines += Get-ComposerProxyLines -Proxy (Resolve-DownloadProxy -Uri ([Uri]"https://repo.packagist.org"))

    $lines += @(
        "title PHP v$Version Shell",
        "echo.",
        "echo ============================================",
        "echo   PHP v$Version Shell",
        "echo ============================================",
        "echo.",
        "php.exe --version",
        "echo.",
        "echo Comandos:",
        "echo   php --version        - Ver version",
        "echo   composer --version   - Ver Composer",
        "echo   composer install     - Instalar dependencias de un proyecto",
        "echo.",
        "echo Escribe exit para cerrar",
        "cmd /k"
    )
    $file = Join-Path $PhpPath "php$tag-shell.bat"
    Set-Content -Path $file -Value ($lines -join "`n") -Encoding ASCII
    return $file
}
