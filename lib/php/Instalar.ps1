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

function Get-ComposerVersion {
    <# La version del composer.phar de un PHP del kit (-PhpPath, su carpeta), preguntandole a el; $null si no esta o no contesta. #>
    param([Parameter(Mandatory=$true)][string]$PhpPath)
    $phar = Join-Path $PhpPath 'composer.phar'
    if (-not (Test-Path -LiteralPath $phar)) { return $null }
    $cv = [string](Invoke-NativeCommand -FilePath (Join-Path $PhpPath 'php.exe') -Arguments @($phar, '--version', '--no-ansi') -Quiet).Output
    $m = [regex]::Match($cv, '(?i)Composer(?:\s+version)?\s+(\d[^\s,]*)')
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}

function Copy-PhpLoTuyo {
    <#
        Al actualizar un PHP a su ultimo parche (Setup-PhpEnv -Actualizar), lo que
        hay que llevar del de antes (-De) al nuevo (-A): su php.ini (Xdebug, las
        extensiones, tus cambios), la DLL de Xdebug, las extensiones que puso el
        kit (Phalcon...: las de su marcador, y el marcador), Composer y el bundle
        de CA (con la de la empresa). Con -Force se reinstala desde cero y todo
        eso se perdia. Las rutas del php.ini son las de la carpeta del PHP, que no
        cambia de nombre (Switch-PhpCarpeta). Una extension es de la LINEA de PHP,
        no del parche: la de la 8.3.20 vale en la 8.3.30. Devuelve lo que copio.
    #>
    param([Parameter(Mandatory=$true)][string]$De, [Parameter(Mandatory=$true)][string]$A)
    $copiados = @()
    $lista = @('php.ini', 'composer.phar', 'composer.bat', 'extras\ssl\cacert.pem', $PhpExtensionesMarcador) +
             @(Get-ChildItem -LiteralPath (Join-Path $De 'ext') -Filter 'php_xdebug*.dll' -File -ErrorAction SilentlyContinue | ForEach-Object { "ext\$($_.Name)" }) +
             @(Get-PhpExtensionesKit -PhpPath $De | ForEach-Object { "ext\php_$($_.Nombre).dll" })
    foreach ($r in $lista) {
        $origen = Join-Path $De $r
        if (-not (Test-Path -LiteralPath $origen)) { continue }
        $destino = Join-Path $A $r
        New-Item -ItemType Directory -Path (Split-Path -Parent $destino) -Force | Out-Null
        Copy-Item -LiteralPath $origen -Destination $destino -Force
        $copiados += $r
    }
    return $copiados
}

function Switch-PhpCarpeta {
    <#
        Pone la carpeta -Nueva en el sitio de -Destino (la del PHP de antes): la
        vieja se aparta, la nueva toma su nombre y la vieja se borra. Si algo usa
        el PHP de antes (el servidor, una consola en esa carpeta), no se deja
        apartar: se borra la nueva y el de antes se queda entero. Devuelve si se
        cambio.
    #>
    param([Parameter(Mandatory=$true)][string]$Destino, [Parameter(Mandatory=$true)][string]$Nueva)
    $vieja = "$Destino.viejo"
    if (Test-Path -LiteralPath $vieja) { Remove-Item -LiteralPath $vieja -Recurse -Force -ErrorAction SilentlyContinue }
    try { Rename-Item -LiteralPath $Destino -NewName (Split-Path -Leaf $vieja) -ErrorAction Stop }
    catch {
        Remove-Item -LiteralPath $Nueva -Recurse -Force -ErrorAction SilentlyContinue
        return $false
    }
    try { Rename-Item -LiteralPath $Nueva -NewName (Split-Path -Leaf $Destino) -ErrorAction Stop }
    catch {
        # Nunca sin PHP: el de antes vuelve a su sitio.
        Rename-Item -LiteralPath $vieja -NewName (Split-Path -Leaf $Destino) -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $Nueva -Recurse -Force -ErrorAction SilentlyContinue
        return $false
    }
    Remove-Item -LiteralPath $vieja -Recurse -Force -ErrorAction SilentlyContinue
    return $true
}

function Set-PhpIniDirective {
    <#
        Pone una directiva en el texto de un php.ini: si ya esta se reescribe esa
        linea (la activa, o si no la primera comentada); si no, se anade al
        final. Devuelve el texto nuevo. El valor se mete tal cual (si lleva
        espacios, el llamador lo entrecomilla).

        UNA linea: [regex]::Replace(texto, patron, evaluador, 1) no es "una vez",
        el 1 de esa forma son las opciones (IgnoreCase), y cambiaba todas. El
        php.ini de PHP trae extension_dir comentada dos veces.
    #>
    param(
        [Parameter(Mandatory=$true)][AllowEmptyString()][string]$Texto,
        [Parameter(Mandatory=$true)][string]$Clave,
        [Parameter(Mandatory=$true)][string]$Valor
    )
    # [^\r\n]* y sin $: coge el contenido de la linea pero deja su CRLF, para no
    # dejar el archivo con finales de linea mezclados. La activa primero: si se
    # cambiara una comentada de antes, la activa de despues seguiria mandando.
    $nueva = "$Clave=$Valor"
    foreach ($patron in @(('(?m)^[ \t]*' + [regex]::Escape($Clave) + '[ \t]*=[^\r\n]*'), ('(?m)^[ \t]*;[ \t]*' + [regex]::Escape($Clave) + '[ \t]*=[^\r\n]*'))) {
        $r = [regex]$patron
        if ($r.IsMatch($Texto)) { return $r.Replace($Texto, [System.Text.RegularExpressions.MatchEvaluator]{ param($m) $nueva }, 1) }
    }
    $sep = if ($Texto -and -not $Texto.EndsWith("`n")) { "`r`n" } else { '' }
    return $Texto + $sep + $nueva + "`r`n"
}

function Enable-PhpExtension {
    <#
        Descomenta una extension en el texto de un php.ini: ';extension=curl' ->
        'extension=curl'. Si no estaba, la anade. Devuelve el texto nuevo. Si ya
        estaba activa, lo deja igual.

        UNA linea, y la de la lista (';extension=mysqli', pegada al ;) antes que
        un ejemplo de la ayuda (';   extension=mysqli'). El php.ini de PHP trae
        mysqli en los dos sitios, y [regex]::Replace(..., 1) -donde el 1 son las
        opciones, no "una vez"- descomentaba los dos: PHP avisaba en cada
        arranque "Module mysqli is already loaded". Si ya esta activa en varias
        lineas (asi la dejaba el kit hasta la 2.11.0), se deja la ultima.
    #>
    param(
        [Parameter(Mandatory=$true)][AllowEmptyString()][string]$Texto,
        [Parameter(Mandatory=$true)][string]$Nombre
    )
    # El lookahead (?=\r?\n|$) acota la linea sin comerse su CRLF.
    $n = [regex]::Escape($Nombre)
    $activa = "extension=$Nombre"
    $yaActivas = [regex]::Matches($Texto, '(?m)^[ \t]*extension[ \t]*=[ \t]*' + $n + '[ \t]*(?=\r?\n|$)')
    if ($yaActivas.Count -eq 1) { return $Texto }
    if ($yaActivas.Count -gt 1) {
        # Se comentan todas menos la ultima, de atras adelante para que no se
        # muevan las posiciones de las que faltan.
        for ($i = $yaActivas.Count - 2; $i -ge 0; $i--) { $Texto = $Texto.Insert($yaActivas[$i].Index, ';') }
        return $Texto
    }
    foreach ($patron in @(('(?m)^;extension=' + $n + '[ \t]*(?=\r?\n|$)'), ('(?m)^[ \t]*;[ \t]*extension[ \t]*=[ \t]*' + $n + '[ \t]*(?=\r?\n|$)'))) {
        $r = [regex]$patron
        if ($r.IsMatch($Texto)) { return $r.Replace($Texto, [System.Text.RegularExpressions.MatchEvaluator]{ param($m) $activa }, 1) }
    }
    $sep = if ($Texto -and -not $Texto.EndsWith("`n")) { "`r`n" } else { '' }
    return $Texto + $sep + $activa + "`r`n"
}

function Disable-PhpExtension {
    <#
        Apaga una extension en el texto de un php.ini: comenta las lineas que la
        activan ('extension=phalcon' -> ';extension=phalcon', tambien con la
        forma 'extension=php_phalcon.dll'). Devuelve el texto nuevo; si no
        estaba activa, el mismo.
    #>
    param(
        [Parameter(Mandatory=$true)][AllowEmptyString()][string]$Texto,
        [Parameter(Mandatory=$true)][string]$Nombre
    )
    $r = [regex]('(?m)^([ \t]*)(extension[ \t]*=[ \t]*(?:php_)?' + [regex]::Escape($Nombre) + '(?:\.dll)?[ \t]*)(?=\r?\n|$)')
    return $r.Replace($Texto, [System.Text.RegularExpressions.MatchEvaluator]{ param($m) $m.Groups[1].Value + ';' + $m.Groups[2].Value })
}

function Get-PhpIniExtensionesRepetidas {
    <#
        Las extensiones activas en mas de una linea de un php.ini: PHP avisa en
        cada arranque "Module X is already loaded", y ese aviso sale en todo lo
        que se ejecute con el. Asi dejaba mysqli el kit hasta la 2.11.0.
    #>
    param([AllowEmptyString()][string]$Texto)
    return @([regex]::Matches("$Texto", '(?m)^[ \t]*extension[ \t]*=[ \t]*(\w+)[ \t]*(?=\r?\n|$)') |
        ForEach-Object { $_.Groups[1].Value } | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
}

function Update-PhpIniExtensiones {
    <#
        Activa en el php.ini de -PhpPath las extensiones de -Nombres (por defecto,
        las del kit: $PhpExtensiones y $PhpExtensionesBd) que no lo esten. Solo las
        que tienen su DLL en ext\: una que falta haria que PHP avisara al arrancar,
        en cada comando. Y deja en una linea las que esten activas en varias.
        Escribe solo si cambia algo. Devuelve las que cambio.

        Para un php.ini nuevo (Setup-PhpEnv) y para uno de antes: asi un PHP ya
        instalado se pone al dia al volver a pasar por la 80 o con el Doctor -Fix.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$PhpPath,
        [string[]]$Nombres = @($PhpExtensiones + $PhpExtensionesBd)
    )
    $ini = Join-Path $PhpPath 'php.ini'
    if (-not (Test-Path -LiteralPath $ini)) { return @() }
    $antes = [IO.File]::ReadAllText($ini)
    $texto = $antes
    $puestas = @()
    foreach ($n in @(Get-PhpIniExtensionesRepetidas -Texto $texto)) { $texto = Enable-PhpExtension -Texto $texto -Nombre $n; $puestas += $n }
    foreach ($n in $Nombres) {
        if (-not (Test-Path -LiteralPath (Join-Path $PhpPath "ext\php_$n.dll"))) { continue }
        $t = Enable-PhpExtension -Texto $texto -Nombre $n
        if ($t -ne $texto) { $puestas += $n; $texto = $t }
    }
    if ($texto -ne $antes) { [IO.File]::WriteAllText($ini, $texto, (New-Object System.Text.UTF8Encoding($false))) }
    return $puestas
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

function Remove-PhpCorpCaTexto {
    <#
        El texto de un cacert.pem de PHP sin la CA de la empresa que le anadio
        Set-PhpCorpCa (va al final, tras su comentario). Para llevar PHP a otra
        maquina con -SkipCert: la CA identifica a la empresa, y en el bundle de
        PHP iba escondida aunque se pidiera dejarla fuera.
    #>
    param([AllowEmptyString()][string]$Texto)
    $i = "$Texto".IndexOf('# CriisDevKit: CA de la empresa')
    if ($i -lt 0) { return "$Texto" }
    return ("$Texto".Substring(0, $i).TrimEnd() + "`r`n")
}

function Get-PhpIniPatronRuta {
    <#
        Donde sale la carpeta -Origen en un php.ini: entera (seguida de \, /,
        comillas, ; o fin) y sin mirar mayusculas. C:\kit\Php\php-8.4x no es
        C:\kit\Php\php-8.4.
    #>
    param([Parameter(Mandatory=$true)][string]$Origen)
    return New-Object regex ([regex]::Escape($Origen.TrimEnd('\')) + '(?=[\\/"'';]|\s|$)'), 'IgnoreCase, Multiline'
}

function ConvertTo-PhpIniRutas {
    <#
        Un php.ini con las rutas de -Origen (la carpeta de ese PHP en la maquina
        de donde viene) cambiadas a -Destino: extension_dir, openssl.cafile,
        curl.cainfo y la DLL de Xdebug van con la ruta entera, que en otra
        maquina no existe.
    #>
    param([AllowEmptyString()][string]$Texto, [Parameter(Mandatory=$true)][string]$Origen, [Parameter(Mandatory=$true)][string]$Destino)
    return (Get-PhpIniPatronRuta -Origen $Origen).Replace("$Texto", $Destino.TrimEnd('\').Replace('$', '$$'))
}

function Update-PhpIniRutas {
    <#
        Cambia en el php.ini de -PhpPath las rutas de la carpeta -Origen por las
        de -PhpPath (ver ConvertTo-PhpIniRutas). Devuelve cuantas cambio.
    #>
    param([Parameter(Mandatory=$true)][string]$PhpPath, [Parameter(Mandatory=$true)][string]$Origen)
    $ini = Join-Path $PhpPath 'php.ini'
    if (-not (Test-Path -LiteralPath $ini)) { return 0 }
    $texto = [IO.File]::ReadAllText($ini)
    $n = (Get-PhpIniPatronRuta -Origen $Origen).Matches($texto).Count
    if ($n) { [IO.File]::WriteAllText($ini, (ConvertTo-PhpIniRutas -Texto $texto -Origen $Origen -Destino $PhpPath), (New-Object System.Text.UTF8Encoding($false))) }
    return $n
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
