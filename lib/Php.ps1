#Requires -Version 5.1
<#
    PHP portable + Composer, sin admin.

    NO lo carga Common.ps1: lo cargan Setup-PhpEnv, Start-PhpEnv, Doctor y sus
    pruebas (como lib\Android.ps1).

    De donde sale cada cosa, y como se verifica:
      - PHP (Windows, NTS x64) del indice oficial windows.php.net
        (releases.json), contra el SHA-256 que ese mismo indice publica.
      - Composer de getcomposer.org (el canal "stable" de /versions), contra el
        .sha256sum que sirve junto al propio .phar.
      - El bundle de CA raiz (cacert.pem) de curl.se, contra su .sha256. Se le
        anade la CA de la empresa (si la hay) para que el HTTPS funcione tanto
        dentro de la red del trabajo (que re-firma todo) como fuera.
#>

$PhpRoot              = Join-Path $WorkspaceRoot 'Php'
# COMPOSER_HOME (config, auth) y COMPOSER_CACHE_DIR (los paquetes ya bajados)
# viven dentro del kit y los comparten TODAS las lineas de PHP y TODOS los
# proyectos: lo que Composer baja en un proyecto se reaprovecha en los demas. La
# cache va en su propia carpeta, aparte del home, para poder vaciarla sin tocar
# la config.
$ComposerHome     = Join-Path $PhpRoot 'composer-home'
$ComposerCacheDir = Join-Path $PhpRoot 'composer-cache'
$PhpWindowsReleasesApi = 'https://windows.php.net/downloads/releases/releases.json'
$PhpWindowsBase        = 'https://windows.php.net/downloads/releases/'
$ComposerVersionsApi   = 'https://getcomposer.org/versions'
$ComposerBase          = 'https://getcomposer.org'
$CacertUrl             = 'https://curl.se/ca/cacert.pem'
$CacertShaUrl          = 'https://curl.se/ca/cacert.pem.sha256'

# cacert.pem (las raices publicas) cambia pocas veces al ano, pero cada linea de
# PHP tiene el suyo: instalar una segunda linea -o reinstalar con -Force- lo
# volvia a bajar. Se guarda una copia en el kit y se reutiliza unos dias; en la
# red del trabajo, por el proxy, ese re-bajar se notaba.
$CacertCacheFile    = Join-Path $env:LOCALAPPDATA 'CriisDevKit\cacert-cache\cacert.pem'
$CacertCacheMaxDias = 7

# Xdebug (depurar paso a paso en VS Code): la DLL se baja de xdebug.org, que sirve
# el .dll directo y publica su SHA-256 en el title de cada enlace de la pagina de
# descargas. El nombre depende de la build de PHP (linea, compilador vs16/vs17,
# NTS/TS y arquitectura).
$XdebugFilesBase    = 'https://xdebug.org/files/'
$XdebugDownloadPage = 'https://xdebug.org/download'

# La linea de PHP por defecto: una estable con soporte. Se resuelve a su ultimo
# parche por el indice, asi que no se queda en un parche viejo; una linea nueva
# se pide con -PhpVersion 8.5.
$PhpLineaPorDefecto = '8.4'

# Las extensiones que Composer pide (o recomienda): HTTPS, descargas, texto, zip
# y tipos de archivo. Fuente unica: las activa Setup-PhpEnv y las comprueba el
# Doctor (Test-PhpInstall).
$PhpExtensiones = @('openssl', 'curl', 'mbstring', 'fileinfo', 'zip')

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

function Get-InstalledPhp {
    <# Las carpetas php-X.Y instaladas, con su php.exe. #>
    if (-not (Test-Path -LiteralPath $PhpRoot)) { return @() }
    return @(Get-ChildItem -LiteralPath $PhpRoot -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^php-\d+\.\d+$' -and (Test-Path -LiteralPath (Join-Path $_.FullName 'php.exe')) })
}

function Get-PhpFullVersion {
    <#
        La version completa (8.2.27) de un PHP del kit. Hace falta la completa y no
        la linea de la carpeta: una restriccion como ">=8.2.5" no se puede decidir
        con "8.2". Se lee del marcador .criisdevkit-origen que deja Setup-PhpEnv
        ("windows.php.net php-8.2.27-nts-...zip"), sin lanzar php; si no esta (una
        instalacion de antes), se le pregunta a php; si tampoco, la linea.
    #>
    param([Parameter(Mandatory=$true)]$Php)
    $marcador = Join-Path $Php.FullName '.criisdevkit-origen'
    if (Test-Path -LiteralPath $marcador) {
        $m = [regex]::Match([IO.File]::ReadAllText($marcador), 'php-(\d+\.\d+\.\d+)')
        if ($m.Success) { return $m.Groups[1].Value }
    }
    $exe = Join-Path $Php.FullName 'php.exe'
    if (Test-Path -LiteralPath $exe) {
        $r = Invoke-NativeCommand -FilePath $exe -Arguments @('-r', 'echo PHP_VERSION;') -Quiet
        $v = [regex]::Match("$($r.Output)", '\d+\.\d+\.\d+')
        if ($r.ExitCode -eq 0 -and $v.Success) { return $v.Value }
    }
    return ($Php.Name -replace '^php-', '')
}

function Select-KitPhp {
    <#
        El PHP del kit que usa cada comando de PHP, en UN sitio (antes cada uno
        llevaba su copia):
          - con -Version, esa linea (si no esta: Error 'no-instalada');
          - si no, y el composer.json de -Proyecto pide una version de PHP, la MAS
            ALTA instalada que la cumple (Motivo 'proyecto'): con 8.4 y 8.2 y un
            proyecto que pide "^8.1 <8.4", la 8.2, en vez de una con la que
            Composer y el codigo fallarian;
          - si ninguna la cumple, la mas reciente (Motivo 'ninguna-encaja', para
            avisar);
          - sin proyecto o sin restriccion, la mas reciente ('mas-reciente'), como
            siempre.
        Devuelve Php (la carpeta), Version (la completa), Motivo, Restriccion,
        MasReciente, Todos (de la mas nueva a la mas vieja), Pedida y Error
        ('sin-php' | 'no-instalada' | $null). No escribe nada: eso lo hace
        Write-KitPhpSeleccion. -Instalados es para las pruebas.
    #>
    param([string]$Version, [string]$Proyecto, [object[]]$Instalados)
    $lista = if ($PSBoundParameters.ContainsKey('Instalados')) { @($Instalados) } else { @(Get-InstalledPhp) }
    $todos = @($lista | Sort-Object { try { [version]($_.Name -replace 'php-', '') } catch { [version]'0.0' } } -Descending)
    $res = [ordered]@{ Php = $null; Version = $null; Motivo = $null; Restriccion = $null; MasReciente = $null; Todos = $todos; Pedida = $Version; Error = $null }
    if (-not $todos.Count) { $res.Error = 'sin-php'; return [PSCustomObject]$res }
    $res.MasReciente = $todos[0]

    if (-not [string]::IsNullOrWhiteSpace($Version)) {
        $m = @($todos | Where-Object { ($_.Name -replace 'php-', '') -eq $Version.Trim() })
        if (-not $m.Count) { $res.Error = 'no-instalada'; return [PSCustomObject]$res }
        $res.Php = $m[0]; $res.Motivo = 'pedida'; $res.Version = Get-PhpFullVersion -Php $m[0]
        return [PSCustomObject]$res
    }

    if (-not [string]::IsNullOrWhiteSpace($Proyecto)) {
        $cj = Join-Path $Proyecto 'composer.json'
        if (Test-Path -LiteralPath $cj -PathType Leaf) {
            try { $res.Restriccion = Get-ComposerPhpConstraint -Json ([IO.File]::ReadAllText($cj)) } catch { }
        }
    }
    if ($res.Restriccion) {
        foreach ($p in $todos) {
            $v = Get-PhpFullVersion -Php $p
            if (Test-PhpVersionSatisface -Version $v -Restriccion $res.Restriccion) {
                $res.Php = $p; $res.Version = $v; $res.Motivo = 'proyecto'
                return [PSCustomObject]$res
            }
        }
        $res.Motivo = 'ninguna-encaja'
    }
    else { $res.Motivo = 'mas-reciente' }
    $res.Php = $todos[0]; $res.Version = Get-PhpFullVersion -Php $todos[0]
    return [PSCustomObject]$res
}

function Write-KitPhpSeleccion {
    <#
        Lo que hay que decir de Select-KitPhp. Los errores, y devuelve $false (quien
        llama sale con 1). Si el proyecto hizo elegir un PHP distinto del mas
        reciente, cual y por que; si ninguno encaja, el aviso. Si es el de siempre,
        nada: no hay novedad que contar.
    #>
    param([Parameter(Mandatory=$true)]$Seleccion)
    $s = $Seleccion
    if ($s.Error -eq 'sin-php') {
        Write-Host "No hay PHP instalado." -ForegroundColor Red
        Write-Host "  Instalalo:  .\bin\setup\Setup-PhpEnv.bat" -ForegroundColor White
        Write-Host ""
        return $false
    }
    if ($s.Error -eq 'no-instalada') {
        Write-Host "PHP $($s.Pedida) no esta instalado." -ForegroundColor Red
        Write-Host "  Instalalo:  .\bin\setup\Setup-PhpEnv.bat -PhpVersion $($s.Pedida)" -ForegroundColor White
        Write-Host ""
        return $false
    }
    $reciente = $s.MasReciente.Name -replace '^php-', ''
    if ($s.Motivo -eq 'proyecto' -and $s.Php.Name -ne $s.MasReciente.Name) {
        Write-Host ("PHP {0}: el que pide el composer.json ('{1}'); el {2} no encaja." -f $s.Version, $s.Restriccion, $reciente) -ForegroundColor Cyan
        Write-Host "  Para usar otro:  -Version <x.y>" -ForegroundColor DarkGray
    }
    elseif ($s.Motivo -eq 'ninguna-encaja') {
        Write-Host ("El composer.json pide PHP '{0}' y ninguno de los instalados encaja: se usa el {1}." -f $s.Restriccion, $s.Version) -ForegroundColor Yellow
        Write-Host "  Instala uno que encaje:  .\bin\setup\Setup-PhpEnv.bat -PhpVersion <x.y>" -ForegroundColor Gray
    }
    return $true
}

function Get-PhpInstalledExtensions {
    <#
        Las extensiones activas de un PHP, leidas de la salida de "php -m": una
        por linea, en minusculas, saltando las cabeceras de seccion ("[PHP
        Modules]", "[Zend Modules]").
    #>
    param([AllowEmptyString()][string]$Salida)
    $ext = @()
    foreach ($l in @("$Salida" -split "`r?`n")) {
        $t = $l.Trim()
        if (-not $t -or $t -match '^\[.*\]$') { continue }
        $ext += $t.ToLowerInvariant()
    }
    return @($ext | Select-Object -Unique)
}

function Get-PhpMissingExtensions {
    <# De -Necesita, las que NO estan en -Activas (sin distinguir mayusculas). #>
    param(
        [AllowEmptyCollection()][string[]]$Activas = @(),
        [AllowEmptyCollection()][string[]]$Necesita = @()
    )
    $set = @{}
    foreach ($a in $Activas) { if ($a) { $set[$a.ToLowerInvariant()] = $true } }
    return @($Necesita | Where-Object { -not $set.ContainsKey($_.ToLowerInvariant()) })
}

function Test-PuertoOcupado {
    <#
        Si algo ya escucha en ese puerto TCP de -Direccion, de modo que php -S no
        podria abrirse ahi. Se comprueba intentando RESERVAR el puerto: si no
        deja, esta ocupado. No necesita admin ni deja nada escuchando.
    #>
    param([Parameter(Mandatory=$true)][int]$Puerto, [string]$Direccion = '127.0.0.1')
    $ip = try { [Net.IPAddress]::Parse($Direccion) } catch { [Net.IPAddress]::Loopback }
    $listener = $null
    try {
        $listener = New-Object System.Net.Sockets.TcpListener($ip, $Puerto)
        $listener.Start()
        return $false
    }
    catch { return $true }   # no pudo reservarlo: ocupado
    finally { if ($listener) { $listener.Stop() } }
}

function Get-PuertoLibre {
    <#
        El primer puerto libre desde -Desde (incluido), probando hasta -Max
        puertos seguidos; $null si ninguno. -Ocupado permite inyectar como se
        decide si uno esta ocupado (para poder probarlo sin abrir sockets); por
        defecto usa Test-PuertoOcupado.
    #>
    param(
        [Parameter(Mandatory=$true)][int]$Desde,
        [int]$Max = 20,
        [scriptblock]$Ocupado = { param($p) Test-PuertoOcupado -Puerto $p }
    )
    for ($p = $Desde; $p -lt $Desde + $Max; $p++) {
        if ($p -gt 65535) { break }
        if (-not (& $Ocupado $p)) { return $p }
    }
    return $null
}

function Get-PhpServerDocroot {
    <#
        La carpeta que debe servir "php -S" para un proyecto: su subcarpeta
        'public' si la tiene (Laravel, Symfony y Slim ponen ahi el index.php y el
        resto queda fuera del alcance web), o el propio proyecto si no.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    $public = Join-Path $Proyecto 'public'
    if (Test-Path -LiteralPath $public -PathType Container) { return $public }
    return $Proyecto
}

function Get-ComposerPhpConstraint {
    <#
        La restriccion de version de PHP del composer.json: la clave "php" de
        require (o, si no, de require-dev), o $null si no la declara. Ej:
        ">=8.2", "^8.1", "~8.3.0", "8.*", "^8.1 || ^8.2".
    #>
    param([AllowEmptyString()][string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json)) { return $null }
    try { $o = $Json | ConvertFrom-Json } catch { return $null }
    foreach ($sec in @('require', 'require-dev')) {
        $r = $o.$sec
        if ($r -and $r.PSObject.Properties['php']) { return [string]$r.php }
    }
    return $null
}

function ConvertTo-PhpVersionParts {
    <# "8.4.3" / "8.4" / "v8" -> @(maj, min, pat) rellenando con 0; $null si no
       hay numeros que leer. #>
    param([AllowEmptyString()][string]$Version)
    $m = [regex]::Match("$Version", '(\d+)(?:\.(\d+))?(?:\.(\d+))?')
    if (-not $m.Success) { return $null }
    return @([int]$m.Groups[1].Value,
             [int]$(if ($m.Groups[2].Success) { $m.Groups[2].Value } else { 0 }),
             [int]$(if ($m.Groups[3].Success) { $m.Groups[3].Value } else { 0 }))
}

function Compare-PhpVersionParts {
    <# -1/0/1 comparando @(maj,min,pat) elemento a elemento. #>
    param([int[]]$A, [int[]]$B)
    for ($i = 0; $i -lt 3; $i++) {
        if ($A[$i] -lt $B[$i]) { return -1 }
        if ($A[$i] -gt $B[$i]) { return 1 }
    }
    return 0
}

function Test-PhpConstraintTerm {
    <#
        Si la version -V (como @(maj,min,pat)) cumple UN termino de una restriccion
        de Composer: 'si', 'no', o 'nose' si el termino no se reconoce (para no
        avisar en falso). Reconoce ^, ~, comodin (8.* / 8.1.*) y comparadores
        (>= > <= < = ==).
    #>
    param([int[]]$V, [string]$Term)
    $t = "$Term".Trim()
    if (-not $t) { return 'si' }

    function grupoNum { param($g) if ($g.Success) { [int]$g.Value } else { 0 } }
    function enRango { param([int[]]$lo, [int[]]$hi)
        $(if (((Compare-PhpVersionParts -A $V -B $lo) -ge 0) -and ((Compare-PhpVersionParts -A $V -B $hi) -lt 0)) { 'si' } else { 'no' }) }

    $m = [regex]::Match($t, '^\^(\d+)(?:\.(\d+))?(?:\.(\d+))?$')
    if ($m.Success) {
        $maj = [int]$m.Groups[1].Value
        $lo = @($maj, (grupoNum $m.Groups[2]), (grupoNum $m.Groups[3]))
        return (enRango -lo $lo -hi @(($maj + 1), 0, 0))
    }
    $m = [regex]::Match($t, '^~(\d+)\.(\d+)(?:\.(\d+))?$')
    if ($m.Success) {
        $maj = [int]$m.Groups[1].Value; $min = [int]$m.Groups[2].Value
        if ($m.Groups[3].Success) { $lo = @($maj, $min, [int]$m.Groups[3].Value); $hi = @($maj, ($min + 1), 0) }
        else { $lo = @($maj, $min, 0); $hi = @(($maj + 1), 0, 0) }
        return (enRango -lo $lo -hi $hi)
    }
    $m = [regex]::Match($t, '^(\d+)(?:\.(\d+))?\.\*$')
    if ($m.Success) {
        $maj = [int]$m.Groups[1].Value
        if ($m.Groups[2].Success) { $min = [int]$m.Groups[2].Value; $lo = @($maj, $min, 0); $hi = @($maj, ($min + 1), 0) }
        else { $lo = @($maj, 0, 0); $hi = @(($maj + 1), 0, 0) }
        return (enRango -lo $lo -hi $hi)
    }
    $m = [regex]::Match($t, '^(>=|<=|>|<|==|=)\s*(\d+)(?:\.(\d+))?(?:\.(\d+))?$')
    if ($m.Success) {
        $w = @([int]$m.Groups[2].Value, (grupoNum $m.Groups[3]), (grupoNum $m.Groups[4]))
        $c = Compare-PhpVersionParts -A $V -B $w
        $ok = switch ($m.Groups[1].Value) {
            '>=' { $c -ge 0 } '>' { $c -gt 0 } '<=' { $c -le 0 } '<' { $c -lt 0 } default { $c -eq 0 }
        }
        return $(if ($ok) { 'si' } else { 'no' })
    }
    return 'nose'
}

function Test-PhpVersionSatisface {
    <#
        Si -Version cumple la restriccion de Composer -Restriccion. Un espacio o una
        coma es Y (todos), "||" es O (cualquiera). Devuelve $true cuando la cumple O cuando
        no se puede evaluar con seguridad (para no avisar en falso); $false solo
        cuando con seguridad NO la cumple.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Version,
        [Parameter(Mandatory=$true)][string]$Restriccion
    )
    $v = ConvertTo-PhpVersionParts -Version $Version
    if (-not $v) { return $true }
    $grupos = @("$Restriccion" -split '\|\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if (-not $grupos.Count) { return $true }

    $hayNose = $false
    foreach ($grp in $grupos) {
        # Composer acepta como Y tanto el espacio como la coma (">=8.1 <8.4" y
        # ">=8.1,<8.4" son lo mismo).
        $terminos = @($grp -split '[\s,]+' | Where-Object { $_ })
        $grupoNose = $false; $grupoFalla = $false
        foreach ($tm in $terminos) {
            $r = Test-PhpConstraintTerm -V $v -Term $tm
            if ($r -eq 'no') { $grupoFalla = $true; break }
            if ($r -eq 'nose') { $grupoNose = $true }
        }
        if (-not $grupoFalla -and -not $grupoNose) { return $true }   # un grupo que vale: cumple
        if ($grupoNose -and -not $grupoFalla) { $hayNose = $true }
    }
    if ($hayNose) { return $true }   # algo no se pudo leer: no avisar
    return $false
}

function Get-ComposerRequiredExtensions {
    <#
        Las extensiones de PHP que pide un composer.json: las claves de "require"
        y "require-dev" que empiezan por "ext-" (asi declara Composer que una
        dependencia necesita una extension), devueltas sin ese prefijo y en
        minusculas. Lo demas -el propio "php", los paquetes vendor/paquete, y
        "lib-*"- no son extensiones y se dejan fuera.

        Toma el texto del composer.json (no la ruta) para poder probarse sin
        tocar disco. Si no es JSON valido devuelve @() (quien llama avisa de que
        el composer.json no se pudo leer).
    #>
    param([AllowEmptyString()][string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json)) { return @() }
    try { $obj = $Json | ConvertFrom-Json } catch { return $null }
    if (-not $obj) { return @() }

    $ext = @()
    foreach ($seccion in @('require', 'require-dev')) {
        $req = $obj.$seccion
        if (-not $req) { continue }
        foreach ($prop in $req.PSObject.Properties) {
            $m = [regex]::Match($prop.Name, '^(?i)ext-(.+)$')
            if ($m.Success) { $ext += $m.Groups[1].Value.ToLowerInvariant() }
        }
    }
    return @($ext | Select-Object -Unique)
}

function Get-ComposerProxyUrl {
    <#
        La URL de proxy para Composer (http://user:clave@host:puerto) a partir de
        la direccion ya resuelta, o cadena vacia si no hay proxy o no es valida.

        Si el proxy pide usuario y clave (Basic), se incrustan en la URL,
        percent-encoded para que una clave con @ o : no parta la direccion.
    #>
    param([AllowEmptyString()][string]$Proxy)
    if ([string]::IsNullOrWhiteSpace($Proxy)) { return '' }

    $cred = Split-ProxyCredential -Proxy $Proxy
    $dir  = if ($cred) { $cred.Direccion } else { $Proxy }
    try { $u = [Uri]$dir } catch { return '' }
    if (-not $u.Host) { return '' }

    $userinfo = ''
    if ($cred -and $cred.Credencial) {
        $usuario = [Uri]::EscapeDataString($cred.Credencial.UserName)
        $clave   = [Uri]::EscapeDataString($cred.Credencial.GetNetworkCredential().Password)
        $userinfo = "${usuario}:${clave}@"
    }
    return "$($u.Scheme)://$userinfo$($u.Host):$($u.Port)"
}

function Get-ComposerProxyLines {
    <#
        Las lineas 'set' que hacen que Composer salga por el proxy de la empresa,
        o nada si no hay proxy.

        Composer NO guarda el proxy en su config.json: solo lo lee del entorno,
        de HTTP_PROXY y HTTPS_PROXY (es curl por debajo). Por eso va en el shell
        del kit, igual que la CA de Node en NODE_EXTRA_CA_CERTS: es la unica forma
        de darselo sin tocar el entorno del usuario, y desaparece al cerrar la
        consola. El mismo proxy se le pone al vuelo (en $env:) cuando se llama a
        Composer fuera del shell (ver Start-PhpProject).

        Toma la direccion ya resuelta (-Proxy); vacia o invalida, no escribe nada.
    #>
    param([AllowEmptyString()][string]$Proxy)
    $url = Get-ComposerProxyUrl -Proxy $Proxy
    if (-not $url) { return @() }

    # La URL lleva las credenciales en %XX (una cuenta de dominio, DOMINIO\usuario,
    # sale como %5C; una clave con @, como %40). Dentro de un .bat, cmd lee %4, %5...
    # como argumentos del script y los borra: DOMINIO%5Cusuario llegaba al proxy como
    # DOMINIOCusuario (y un 407). ConvertTo-CmdLiteral duplica el % y lo deja literal.
    $lit = ConvertTo-CmdLiteral $url

    # Las dos: curl mira HTTP_PROXY y HTTPS_PROXY (en Windows no distinguen
    # mayusculas), y Composer avisa si falta la de HTTPS.
    return @(
        "set `"HTTP_PROXY=$lit`"",
        "set `"HTTPS_PROXY=$lit`""
    )
}

function Get-ComposerCreatePackage {
    <#
        El paquete de Composer para empezar un proyecto nuevo de un framework
        conocido (composer create-project <paquete> <carpeta>), o $null si el
        framework no se reconoce.
    #>
    param([Parameter(Mandatory=$true)][string]$Framework)
    switch ("$Framework".Trim().ToLowerInvariant()) {
        'laravel' { return 'laravel/laravel' }
        'symfony' { return 'symfony/skeleton' }
        'slim'    { return 'slim/slim-skeleton' }
        default   { return $null }
    }
}

function Get-ComposerOutdated {
    <#
        De la salida JSON de "composer outdated --format=json", los paquetes con
        una version mas nueva: Nombre, Actual y Ultima. Lista vacia si no hay o si
        el JSON no se puede leer. (composer outdated ya deja fuera los que estan
        al dia; aqui solo se ordena lo que trae.)
    #>
    param([AllowEmptyString()][string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json)) { return @() }
    try { $o = $Json | ConvertFrom-Json } catch { return @() }
    if (-not $o -or -not $o.PSObject.Properties['installed']) { return @() }
    return @($o.installed | Where-Object { $_ -and $_.name } | ForEach-Object {
        [PSCustomObject]@{ Nombre = [string]$_.name; Actual = [string]$_.version; Ultima = [string]$_.latest }
    })
}

function Get-PhpTestRunner {
    <#
        El runner de pruebas de un proyecto PHP, mirando vendor\bin: Pest si esta
        (lo eligio el proyecto; va sobre PHPUnit), y si no PHPUnit. Devuelve Runner
        ('pest'|'phpunit') y Script (la ruta relativa del binario, para pasarselo
        a php), o $null si no hay ninguno (falta 'composer install', o el proyecto
        no trae pruebas).
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    foreach ($r in @(
        [PSCustomObject]@{ Runner = 'pest';    Rel = 'vendor\bin\pest' },
        [PSCustomObject]@{ Runner = 'phpunit'; Rel = 'vendor\bin\phpunit' }
    )) {
        if (Test-Path -LiteralPath (Join-Path $Proyecto $r.Rel)) {
            return [PSCustomObject]@{ Runner = $r.Runner; Script = $r.Rel }
        }
    }
    return $null
}

function Get-PhpTestSummary {
    <#
        Resume la salida de PHPUnit o Pest: Parseado (si se pudo leer), Total,
        Pasan y Fallos (fallos + errores). Tolera los formatos de PHPUnit 9
        ("OK (5 tests, 9 assertions)" o "Tests: 5, Assertions: 9, Failures: 2,
        Errors: 1.") y de Pest / PHPUnit 10 ("Tests: 2 failed, 3 passed").
    #>
    param([AllowEmptyString()][string]$Salida)
    $t = "$Salida"

    # PHPUnit, todo bien: "OK (5 tests, 9 assertions)".
    $ok = [regex]::Match($t, '(?im)^\s*OK\s*\((\d+)\s+tests?')
    if ($ok.Success) {
        $n = [int]$ok.Groups[1].Value
        return [PSCustomObject]@{ Parseado = $true; Total = $n; Pasan = $n; Fallos = 0 }
    }

    # La ultima linea "Tests: ..." que haya.
    $lineas = @([regex]::Matches($t, '(?im)^\s*Tests:\s*(.+)$') | ForEach-Object { $_.Groups[1].Value })
    if ($lineas.Count) {
        $txt = $lineas[-1]

        # Estilo Pest / PHPUnit 10: "2 failed, 3 passed, 1 skipped (...)".
        $pares = [regex]::Matches($txt, '(?i)(\d+)\s+(passed|failed|errored|error|skipped|incomplete|risky|warned|deprecated)')
        if ($pares.Count) {
            $pasan = 0; $fallos = 0; $total = 0
            foreach ($p in $pares) {
                $num = [int]$p.Groups[1].Value
                $total += $num
                switch -regex ($p.Groups[2].Value.ToLowerInvariant()) {
                    '^passed$'                  { $pasan  += $num }
                    '^(failed|errored|error)$'  { $fallos += $num }
                }
            }
            return [PSCustomObject]@{ Parseado = $true; Total = $total; Pasan = $pasan; Fallos = $fallos }
        }

        # Estilo PHPUnit 9 con fallos: "5, Assertions: 9, Failures: 2, Errors: 1.".
        $mt = [regex]::Match($txt, '^\s*(\d+)')
        if ($mt.Success) {
            $total = [int]$mt.Groups[1].Value
            $f = [regex]::Match($txt, '(?i)Failures:\s*(\d+)')
            $e = [regex]::Match($txt, '(?i)Errors:\s*(\d+)')
            $fallos = $(if ($f.Success) { [int]$f.Groups[1].Value } else { 0 }) + $(if ($e.Success) { [int]$e.Groups[1].Value } else { 0 })
            return [PSCustomObject]@{ Parseado = $true; Total = $total; Pasan = [Math]::Max(0, $total - $fallos); Fallos = $fallos }
        }
    }
    return [PSCustomObject]@{ Parseado = $false; Total = 0; Pasan = 0; Fallos = 0 }
}

function Test-PhpLintExcluida {
    <#
        Si una ruta relativa de un .php queda FUERA del lint: lo de 'vendor' (los
        paquetes de terceros) y 'node_modules' no es codigo del proyecto y no toca
        revisarlo. Compara por segmento de ruta, asi que una carpeta
        'vendor-propio' no cae por error.
    #>
    param([Parameter(Mandatory=$true)][string]$Relativa)
    foreach ($seg in @(($Relativa -replace '/', '\').Split('\') | Where-Object { $_ })) {
        if ($seg -ieq 'vendor' -or $seg -ieq 'node_modules') { return $true }
    }
    return $false
}

function Get-PhpLintError {
    <#
        De la salida de "php -l", el mensaje del error (la linea "Parse error: ..."
        o "Fatal error: ..."), o $null si no hay (la sintaxis es correcta: php -l
        dice "No syntax errors detected"). El texto de php -l va en ingles pase lo
        que pase, asi que no depende del idioma del sistema.
    #>
    param([AllowEmptyString()][string]$Salida)
    # Fatal error: los de compilacion, que php -l tambien caza (una funcion
    # declarada dos veces, un 'break' fuera de un bucle...).
    $m = [regex]::Match("$Salida", '(?im)^\s*(?:PHP\s+)?((?:Parse|Fatal) error:.*)$')
    if ($m.Success) { return $m.Groups[1].Value.Trim() }
    return $null
}

function Get-PhpLintHilos {
    <#
        Cuantos "php -l" a la vez con Start-PhpLint -Paralelo: uno por nucleo, como
        mucho -Max (mas procesos que nucleos no acelera y en un portatil justo lo
        satura), y al menos 1.
    #>
    param([int]$Nucleos = [Environment]::ProcessorCount, [int]$Max = 8)
    return [Math]::Max(1, [Math]::Min($Nucleos, $Max))
}

function Invoke-PhpLint {
    <#
        "php -l" a cada uno de -Archivos. Devuelve, en el MISMO orden, Archivo, Ok
        y Error (el "Parse error: ..." de php, o 'error de sintaxis' si no lo dice).

        Con -Hilos 1 (lo normal) van uno tras otro, como siempre. Con mas, los
        archivos se reparten entre -Hilos runspaces que los revisan a la vez. El
        trabajo de cada uno es el MISMO bloque que en serie, asi que el resultado
        no puede cambiar por ir en paralelo: solo el tiempo.

        Un archivo que no se pudo revisar (php no arranca, un hilo que se cae)
        sale como fallo, nunca como correcto.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Php,
        [AllowEmptyCollection()][string[]]$Archivos = @(),
        [int]$Hilos = 1
    )

    # Revisa una lista de @{ I; Ruta } y devuelve I, Codigo y Salida de cada uno.
    $trabajo = {
        param([string]$Php, [object[]]$Lista)
        $ErrorActionPreference = 'Continue'
        foreach ($t in $Lista) {
            $codigo = -1; $salida = ''; $arranco = $false
            try {
                $o = @(& $Php -l $t.Ruta 2>&1 | ForEach-Object {
                    if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.Exception.Message } else { "$_" }
                })
                $codigo = $LASTEXITCODE
                $salida = $o -join "`n"
                $arranco = $true
            }
            catch { $salida = $_.Exception.Message }
            [PSCustomObject]@{ I = $t.I; Codigo = $codigo; Salida = $salida; Arranco = $arranco }
        }
    }

    $items = @(for ($i = 0; $i -lt $Archivos.Count; $i++) { [PSCustomObject]@{ I = $i; Ruta = $Archivos[$i] } })
    $n = [Math]::Max(1, [Math]::Min($Hilos, $items.Count))
    $crudos = @()
    if ($n -eq 1) {
        $crudos = @(& $trabajo $Php $items)
    }
    else {
        # Reparto alterno (0,n,2n... al primero): los archivos grandes suelen ir
        # juntos en la misma carpeta, y asi no caen todos en el mismo hilo.
        $trozos = @(for ($k = 0; $k -lt $n; $k++) { , (New-Object System.Collections.Generic.List[object]) })
        foreach ($it in $items) { $trozos[$it.I % $n].Add($it) }
        $pool = [RunspaceFactory]::CreateRunspacePool(1, $n)
        $pool.Open()
        try {
            $tareas = @(foreach ($tr in $trozos) {
                $ps = [PowerShell]::Create()
                $ps.RunspacePool = $pool
                [void]$ps.AddScript($trabajo.ToString()).AddArgument($Php).AddArgument($tr.ToArray())
                [PSCustomObject]@{ PS = $ps; Async = $ps.BeginInvoke() }
            })
            foreach ($t in $tareas) {
                try { $crudos += @($t.PS.EndInvoke($t.Async)) } catch { }
                $t.PS.Dispose()
            }
        }
        finally { $pool.Close(); $pool.Dispose() }
    }

    return @(ConvertTo-PhpLintResultado -Archivos $Archivos -Crudos $crudos)
}

function ConvertTo-PhpLintResultado {
    <#
        De lo que devolvieron los trabajos de Invoke-PhpLint (I, Codigo, Salida,
        Arranco, en el orden en que acabaron), el resultado por archivo en el
        orden de -Archivos. El que no tenga resultado sale como fallo: no
        revisado no es correcto.
    #>
    param([AllowEmptyCollection()][string[]]$Archivos = @(), [AllowEmptyCollection()][object[]]$Crudos = @())
    $porIndice = @{}
    foreach ($c in $Crudos) { if ($null -ne $c -and $null -ne $c.I) { $porIndice[[int]$c.I] = $c } }
    return @(for ($i = 0; $i -lt $Archivos.Count; $i++) {
        $c = $porIndice[$i]
        if (-not $c) {
            [PSCustomObject]@{ Archivo = $Archivos[$i]; Ok = $false; Error = 'no se pudo revisar (php no llego a ejecutarse)' }
            continue
        }
        if (-not $c.Arranco) {
            [PSCustomObject]@{ Archivo = $Archivos[$i]; Ok = $false; Error = "no se pudo revisar: $($c.Salida)" }
            continue
        }
        $ok = ($c.Codigo -eq 0)
        $err = if ($ok) { $null } else { Get-PhpLintError -Salida $c.Salida }
        if (-not $ok -and -not $err) { $err = 'error de sintaxis' }
        [PSCustomObject]@{ Archivo = $Archivos[$i]; Ok = $ok; Error = $err }
    })
}

function Get-PhpBuildTokens {
    <#
        De que build es un PHP, leido del marcador .criisdevkit-origen que deja
        Setup-PhpEnv (p. ej. "windows.php.net php-8.4.3-nts-Win32-vs16-x64.zip"):
        PhpLine (8.4), Compiler (vs16/vs17/vc15), Arch (en el token que usa
        Xdebug: x86_64 o x86) y ThreadSafe. $null si no se puede leer. Hace falta
        para bajar la DLL de Xdebug que encaja con este PHP.
    #>
    param([AllowEmptyString()][string]$Origen)
    $t = "$Origen"
    $linea = [regex]::Match($t, 'php-(\d+\.\d+)\.')
    $comp  = [regex]::Match($t, '-(vs\d+|vc\d+)-')
    $arch  = [regex]::Match($t, '-(x64|x86)\.zip')
    if (-not ($linea.Success -and $comp.Success -and $arch.Success)) { return $null }
    return [PSCustomObject]@{
        PhpLine    = $linea.Groups[1].Value
        Compiler   = $comp.Groups[1].Value
        Arch       = $(if ($arch.Groups[1].Value -eq 'x64') { 'x86_64' } else { 'x86' })
        ThreadSafe = -not ($t -match '-nts-')
    }
}

function Get-XdebugDllFromPage {
    <#
        Busca en el HTML de la pagina de descargas de Xdebug la DLL que encaja con
        una build de PHP y su SHA-256 (que va en el title del enlace). Devuelve
        FileName y Sha256, o $null si no hay ninguna. No fija la version de Xdebug:
        coge la que la pagina ofrezca para esa linea/compilador/arquitectura.
    #>
    param(
        [AllowEmptyString()][string]$Html,
        [Parameter(Mandatory=$true)][string]$PhpLine,
        [Parameter(Mandatory=$true)][string]$Compiler,
        [Parameter(Mandatory=$true)][string]$Arch,
        [switch]$ThreadSafe
    )
    $ts = if ($ThreadSafe) { 'ts' } else { 'nts' }
    $pat = 'php_xdebug-([0-9][^-"<>\s]*)-' + [regex]::Escape($PhpLine) + "-$ts-" + [regex]::Escape($Compiler) + '-' + [regex]::Escape($Arch) + '\.dll'

    # La pagina trae la ultima estable Y la ultima pre-release (3.6.0alpha1...), y no
    # hay que fiarse del orden en que salen. Solo versiones estables (solo numeros y
    # puntos: fuera alpha/beta/RC/dev) y, de esas, la mas alta.
    $estables = @([regex]::Matches("$Html", $pat) |
        Where-Object { $_.Groups[1].Value -match '^\d+(\.\d+)*$' } |
        Sort-Object { try { [version]$_.Groups[1].Value } catch { [version]'0.0' } } -Descending)
    if (-not $estables.Count) { return $null }
    $nombre = $estables[0].Value

    # El SHA-256 esta en el mismo enlace <a> que nombra el archivo (en su title).
    $sha = $null
    foreach ($chunk in @("$Html" -split '<a\b')) {
        if ($chunk -like "*$nombre*") {
            $h = [regex]::Match($chunk, '[0-9a-fA-F]{64}')
            if ($h.Success) { $sha = $h.Value.ToLowerInvariant(); break }
        }
    }
    return [PSCustomObject]@{ FileName = $nombre; Sha256 = $sha }
}

function Get-XdebugLaunchJson {
    <#
        El contenido de .vscode\launch.json para depurar PHP con Xdebug en VS Code:
        "Listen for Xdebug" en el puerto 9003 (el de Xdebug 3). Necesita la
        extension "PHP Debug" instalada en VS Code (type: php).
    #>
    return @(
        '{',
        '    "version": "0.2.0",',
        '    "configurations": [',
        '        {',
        '            "name": "Listen for Xdebug",',
        '            "type": "php",',
        '            "request": "launch",',
        '            "port": 9003',
        '        }',
        '    ]',
        '}'
    ) -join "`r`n"
}

function Add-PhpXdebugConfig {
    <#
        Anade (o rehace) el bloque de Xdebug en el texto de un php.ini: carga la
        DLL con zend_extension y lo deja en modo debug en el puerto 9003. Va entre
        marcas propias, asi que es idempotente y no toca lo demas -en particular,
        el zend_extension de opcache, que es otra linea-.
    #>
    param([AllowEmptyString()][string]$Texto, [Parameter(Mandatory=$true)][string]$DllPath)
    $ini = '; --- criisdevkit:xdebug ---'
    $fin = '; --- /criisdevkit:xdebug ---'
    $limpio = [regex]::Replace("$Texto", '\r?\n?' + [regex]::Escape($ini) + '.*?' + [regex]::Escape($fin), '', 'Singleline')
    # Entre comillas: en php.ini &, (, ), ! o ~ son operadores, y una ruta como
    # "...\Marks & Spencer\..." rompia el archivo entero (como extension_dir y
    # openssl.cafile, que Setup-PhpEnv ya entrecomilla por lo mismo).
    $bloque = @(
        $ini,
        ('zend_extension="{0}"' -f $DllPath),
        'xdebug.mode=debug',
        'xdebug.start_with_request=yes',
        'xdebug.client_port=9003',
        $fin
    ) -join "`r`n"
    return ($limpio.TrimEnd() + "`r`n`r`n" + $bloque + "`r`n")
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
