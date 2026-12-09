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
      - PHPStan (analisis estatico, opcion 90) y PHP-CS-Fixer (estilo, opcion
        84), cuando el proyecto no trae los suyos: el .phar de sus releases de
        GitHub, contra el SHA-256 que GitHub publica de cada archivo (digest).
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

# La carpeta del ultimo proyecto PHP que se dio en el menu: la que ofrece por
# defecto la proxima vez (Get-PhpLastProject). Desde Menu.bat, "la actual" es
# la carpeta del kit, que nunca es la del proyecto.
$PhpUltimoProyecto  = Join-Path $env:LOCALAPPDATA 'CriisDevKit\php-proyecto.txt'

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

function Resolve-PhpProyecto {
    <#
        La carpeta del proyecto de un comando de PHP: la de -Path (sin comillas ni
        huecos alrededor) o, si no se da, la actual; como ruta completa. Si no
        existe, o es un archivo, lo dice y devuelve $null, y el comando sale:

            $carpeta = Resolve-PhpProyecto -Path $Path; if (-not $carpeta) { exit 1 }

        La comparten los comandos de PHP que trabajan sobre un proyecto (82 a
        91), que antes la resolvian cada uno a su manera: revisar (83) aceptaba
        un archivo como carpeta.
    #>
    param([string]$Path)
    $c = if ([string]::IsNullOrWhiteSpace($Path)) { (Get-Location).Path } else { $Path.Trim().Trim('"') }
    if (-not (Test-Path -LiteralPath $c -PathType Container)) {
        Write-Host "No existe la carpeta: $c" -ForegroundColor Red
        Write-Host ""
        return $null
    }
    return (Resolve-Path -LiteralPath $c).ProviderPath
}

function Get-PhpLastProject {
    <# La carpeta del ultimo proyecto PHP que se dio en el menu, si sigue existiendo. #>
    param([string]$Archivo = $PhpUltimoProyecto)
    if (-not (Test-Path -LiteralPath $Archivo)) { return $null }
    $r = ([IO.File]::ReadAllText($Archivo)).Trim()
    if ($r -and (Test-Path -LiteralPath $r -PathType Container)) { return $r }
    return $null
}

function Set-PhpLastProject {
    <#
        Recuerda la carpeta de un proyecto PHP (-Ruta, relativa a la actual o no)
        como ruta completa, para que el menu la ofrezca la proxima vez. Si no es
        una carpeta que exista, no la recuerda: se queda la de antes.
    #>
    param([Parameter(Mandatory=$true)][string]$Ruta, [string]$Archivo = $PhpUltimoProyecto)
    $c = $Ruta.Trim().Trim('"')
    if (-not $c -or -not (Test-Path -LiteralPath $c -PathType Container)) { return }
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    [IO.File]::WriteAllText($Archivo, (Resolve-Path -LiteralPath $c).ProviderPath)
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

        Con -Estricto es al reves, para ELEGIR una version (la de PHPStan que se
        baja) y no para avisar: lo que no se reconoce (dev-main, 1.12.x-dev) no
        vale, y una version suelta (1.12.27) es exactamente esa, como en Composer.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Version,
        [Parameter(Mandatory=$true)][string]$Restriccion,
        [switch]$Estricto
    )
    $v = ConvertTo-PhpVersionParts -Version $Version
    if (-not $v) { return (-not $Estricto) }
    $grupos = @("$Restriccion" -split '\|\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if (-not $grupos.Count) { return (-not $Estricto) }

    $hayNose = $false
    foreach ($grp in $grupos) {
        # Composer acepta como Y tanto el espacio como la coma (">=8.1 <8.4" y
        # ">=8.1,<8.4" son lo mismo).
        $terminos = @($grp -split '[\s,]+' | Where-Object { $_ })
        $grupoNose = $false; $grupoFalla = $false
        foreach ($tm in $terminos) {
            if ($Estricto -and $tm -match '^v?\d+(\.\d+){0,2}$') { $tm = '=' + $tm.TrimStart('v') }
            $r = Test-PhpConstraintTerm -V $v -Term $tm
            if ($Estricto -and $r -eq 'nose') { $r = 'no' }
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

function Get-PhpProxyVariables {
    <#
        Las variables con las que PHP y Composer (curl, por debajo) salen por el
        proxy de la empresa. Es el UNICO sitio que las monta: las usan el shell de
        PHP (81, en Get-ComposerProxyLines), Composer (82, 83 y 87, en
        Get-ComposerEntorno) y la consola del framework (86).

          HTTP_PROXY y HTTPS_PROXY  la URL de Get-ComposerProxyUrl (las dos:
                                    curl mira las dos, y Composer avisa si falta
                                    la de HTTPS)
          NO_PROXY                  lo de esta maquina (localhost, 127.0.0.1, ::1)
                                    y DESPUES lo que el usuario ya tuviera
                                    (-NoProxyActual): sin lo primero, un servidor
                                    local mandaria al proxy sus llamadas; pisando
                                    lo segundo, lo de la intranet iria al proxy

        Vacio si no hay proxy (-Proxy, ya resuelto).
    #>
    param([AllowEmptyString()][string]$Proxy, [AllowEmptyString()][string]$NoProxyActual = $env:NO_PROXY)
    $v = [ordered]@{}
    $url = Get-ComposerProxyUrl -Proxy $Proxy
    if (-not $url) { return $v }
    $v['HTTP_PROXY'] = $url
    $v['HTTPS_PROXY'] = $url
    $locales = @('localhost', '127.0.0.1', '::1')
    $suyos = @("$NoProxyActual".Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $locales -notcontains $_ })
    $v['NO_PROXY'] = (@($locales) + $suyos) -join ','
    return $v
}

function Get-ComposerProxyLines {
    <#
        Las lineas 'set' que hacen que Composer salga por el proxy de la empresa,
        o nada si no hay proxy: las variables de Get-PhpProxyVariables.

        Composer NO guarda el proxy en su config.json: solo lo lee del entorno,
        de HTTP_PROXY y HTTPS_PROXY (es curl por debajo). Por eso va en el shell
        del kit, igual que la CA de Node en NODE_EXTRA_CA_CERTS: es la unica forma
        de darselo sin tocar el entorno del usuario, y desaparece al cerrar la
        consola. El mismo proxy se le pone al vuelo (en $env:) cuando se llama a
        Composer fuera del shell (Get-ComposerEntorno).

        Toma la direccion ya resuelta (-Proxy); vacia o invalida, no escribe nada.
    #>
    param([AllowEmptyString()][string]$Proxy)
    # Sin el NO_PROXY de ahora: el .bat suma el que haya CUANDO se abre (abajo).
    $v = Get-PhpProxyVariables -Proxy $Proxy -NoProxyActual ''
    if (-not $v.Count) { return @() }

    # La URL lleva las credenciales en %XX (una cuenta de dominio, DOMINIO\usuario,
    # sale como %5C; una clave con @, como %40). Dentro de un .bat, cmd lee %4, %5...
    # como argumentos del script y los borra: DOMINIO%5Cusuario llegaba al proxy como
    # DOMINIOCusuario (y un 407). ConvertTo-CmdLiteral duplica el % y lo deja literal.
    $lit = ConvertTo-CmdLiteral $v['HTTP_PROXY']
    $locales = ConvertTo-CmdLiteral $v['NO_PROXY']

    # NO_PROXY: lo de esta maquina mas lo que ya tenga el usuario al abrir el
    # shell. Dos lineas y no un if con parentesis: un ) en su NO_PROXY lo
    # romperia.
    return @(
        "set `"HTTP_PROXY=$lit`"",
        "set `"HTTPS_PROXY=$lit`"",
        "if defined NO_PROXY set `"NO_PROXY=$locales,%NO_PROXY%`"",
        "if not defined NO_PROXY set `"NO_PROXY=$locales`""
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

# --------------------------------------------------------------------------
# Analisis estatico (opcion 90): PHPStan, o el PHPStan / Psalm del proyecto
# --------------------------------------------------------------------------

# Las herramientas que el kit baja cuando el proyecto no trae la suya: el phar
# oficial de sus releases de GitHub, verificado contra el SHA-256 que GitHub
# publica de cada archivo (el campo "digest" de su API). Se guarda uno por
# version en Php\herramientas (<herramienta>-<version>.phar), como Composer va
# junto a PHP. Paquete es el de Composer, para respetar la version que pida el
# composer.json del proyecto.
$PhpHerramientas = Join-Path $PhpRoot 'herramientas'
$PhpKitPhars = @{
    'phpstan'      = [PSCustomObject]@{ Nombre = 'PHPStan';      Api = 'https://api.github.com/repos/phpstan/phpstan/releases';           Asset = 'phpstan.phar';      Paquete = 'phpstan/phpstan' }
    'php-cs-fixer' = [PSCustomObject]@{ Nombre = 'PHP-CS-Fixer'; Api = 'https://api.github.com/repos/PHP-CS-Fixer/PHP-CS-Fixer/releases'; Asset = 'php-cs-fixer.phar'; Paquete = 'friendsofphp/php-cs-fixer' }
}
# Sin restriccion del proyecto, la ultima version se pregunta como mucho una vez
# por semana: entre medias se usa la que haya (y se puede trabajar sin red).
$PhpPharComprobadoMax = 7
# Cuantas versiones de cada herramienta se guardan: las usadas mas recientemente
# (ver Remove-PhpPharViejos). Cada semana podia llegar una nueva y no se borraba
# ninguna.
$PhpPharGuardar = 3
# El nivel cuando el proyecto no trae su phpstan.neon. El 0 de PHPStan se deja
# fuera hasta un metodo que no existe (comprobado con la 2.4); el 2 avisa de lo
# que casi siempre es un fallo de verdad (metodos y propiedades que no existen,
# argumentos de mas o de menos) sin ahogar en avisos un codigo antiguo.
$PhpStanNivelPorDefecto = '2'
# Los nombres que PHPStan busca, en este orden, en la carpeta desde la que se le
# llama (CommandHelper de phpstan-src).
$PhpStanConfigs = @('.phpstan.neon', 'phpstan.neon', '.phpstan.neon.dist', 'phpstan.neon.dist', '.phpstan.dist.neon', 'phpstan.dist.neon')

function Get-ComposerPaqueteRestriccion {
    <#
        La version que pide el composer.json (require o require-dev) de un
        paquete, p. ej. '^1.10' de phpstan/phpstan. $null si no lo pide o si el
        JSON no se puede leer. Toma el texto, no la ruta.
    #>
    param([AllowEmptyString()][string]$Json, [Parameter(Mandatory=$true)][string]$Paquete)
    if ([string]::IsNullOrWhiteSpace($Json)) { return $null }
    try { $o = $Json | ConvertFrom-Json } catch { return $null }
    foreach ($s in @('require-dev', 'require')) {
        if ($o.$s -and $o.$s.PSObject.Properties[$Paquete]) { return [string]$o.$s.$Paquete }
    }
    return $null
}

function Select-PhpPharRelease {
    <#
        De la lista de releases de una herramienta (la API de GitHub, ya
        convertida de JSON) la que se usa: la mas nueva estable que cumpla
        -Restriccion (la del composer.json, si la hay) y cuyo -Asset (el .phar)
        traiga su SHA-256 (digest "sha256:..."); sin el no se puede comprobar y
        no se baja. Las etiquetas pueden llevar v (v3.95.33). Devuelve Version,
        Url y Sha256, o $null.
    #>
    param([AllowEmptyCollection()][object[]]$Releases = @(), [string]$Restriccion, [string]$Asset = 'phpstan.phar')
    $cands = foreach ($r in @($Releases)) {
        if (-not $r -or $r.draft -or $r.prerelease) { continue }
        $v = "$($r.tag_name)".TrimStart('v')
        if ($v -notmatch '^\d+\.\d+\.\d+$') { continue }
        if ($Restriccion -and -not (Test-PhpVersionSatisface -Version $v -Restriccion $Restriccion -Estricto)) { continue }
        $a = @($r.assets | Where-Object { $_.name -eq $Asset })[0]
        if (-not $a) { continue }
        $sha = [regex]::Match("$($a.digest)", '^sha256:([0-9a-fA-F]{64})$')
        if (-not $sha.Success) { continue }
        [PSCustomObject]@{ Version = $v; Url = [string]$a.browser_download_url; Sha256 = $sha.Groups[1].Value.ToLowerInvariant() }
    }
    return @($cands | Sort-Object { [version]$_.Version } -Descending)[0]
}

function Get-PhpPharLocales {
    <# Los <herramienta>-<version>.phar ya bajados: Version, Ruta; el mas nuevo primero. #>
    param([string]$Herramienta = 'phpstan', [string]$Dir = $PhpHerramientas)
    if (-not (Test-Path -LiteralPath $Dir)) { return @() }
    $re = '^' + [regex]::Escape($Herramienta) + '-(\d+\.\d+\.\d+)\.phar$'
    return @(Get-ChildItem -LiteralPath $Dir -Filter "$Herramienta-*.phar" -File | ForEach-Object {
        $m = [regex]::Match($_.Name, $re)
        if ($m.Success) { [PSCustomObject]@{ Version = $m.Groups[1].Value; Ruta = $_.FullName } }
    } | Sort-Object { [version]$_.Version } -Descending)
}

function Select-PhpPharLocal {
    <#
        Si se puede usar un phar ya bajado sin ir a la red: con -Restriccion,
        el mas nuevo que la cumpla (una version vieja que el proyecto pide no
        caduca); sin ella, el mas nuevo, si la ultima vez que se pregunto a
        GitHub (-Comprobado) fue hace menos de -MaxDias. $null si hay que
        preguntar.
    #>
    param(
        [AllowEmptyCollection()][object[]]$Locales = @(),
        [string]$Restriccion,
        [Nullable[datetime]]$Comprobado,
        [datetime]$Ahora = (Get-Date),
        [int]$MaxDias = $PhpPharComprobadoMax
    )
    if ($Restriccion) { return @($Locales | Where-Object { Test-PhpVersionSatisface -Version $_.Version -Restriccion $Restriccion -Estricto })[0] }
    if (-not @($Locales).Count -or $null -eq $Comprobado) { return $null }
    # Sin .Value: PowerShell ya entrega un Nullable con valor como el datetime.
    $dias = ($Ahora - [datetime]$Comprobado).TotalDays
    if ($dias -ge 0 -and $dias -lt $MaxDias) { return @($Locales)[0] }
    return $null
}

function Remove-PhpPharViejos {
    <#
        Deja en -Dir los -Dejar .phar de -Herramienta usados mas recientemente y
        borra los demas. La hora de uso es su fecha de modificacion, que pone
        Resolve-PhpPhar cada vez que da uno (Set-PhpPharUsado).

        Por uso y no por version: un proyecto que pide una version vieja
        (PHPStan ^1.12) se quedaria fuera de las tres mas altas, se borraria
        nada mas bajarla y se volveria a bajar cada vez. Lo que no se puede
        borrar (en uso en otra consola) se deja para la proxima. Devuelve las
        versiones borradas.
    #>
    param([Parameter(Mandatory=$true)][string]$Herramienta, [string]$Dir = $PhpHerramientas, [int]$Dejar = $PhpPharGuardar)
    $porUso = @(Get-PhpPharLocales -Herramienta $Herramienta -Dir $Dir | Sort-Object @{ Expression = { [IO.File]::GetLastWriteTimeUtc($_.Ruta) }; Descending = $true }, @{ Expression = { [version]$_.Version }; Descending = $true })
    $borradas = @()
    foreach ($p in @($porUso | Select-Object -Skip $Dejar)) {
        try { Remove-Item -LiteralPath $p.Ruta -Force -ErrorAction Stop; $borradas += $p.Version } catch { }
    }
    return $borradas
}

function Set-PhpPharUsado {
    <# Apunta que se usa un .phar: su fecha de modificacion pasa a -Ahora (ver Remove-PhpPharViejos). #>
    param([Parameter(Mandatory=$true)][string]$Ruta, [datetime]$Ahora = (Get-Date))
    try { [IO.File]::SetLastWriteTime($Ruta, $Ahora) } catch { }
}

function Resolve-PhpPhar {
    <#
        El .phar de una -Herramienta del kit ($PhpKitPhars) que se usa: uno ya
        bajado si vale (Select-PhpPharLocal), y si no, el que toque de GitHub
        (Select-PhpPharRelease), bajado y comprobado contra su SHA-256. Si
        GitHub no responde, el mas nuevo que haya (si cumple lo que pide el
        proyecto). Devuelve Ruta, Version, Origen ('local' | 'bajado' |
        'sin-red') y Error (para el usuario).

        El que da lo apunta como usado ahora, y al bajar uno nuevo se quedan
        solo los $PhpPharGuardar usados por ultima vez (Remove-PhpPharViejos).
    #>
    param(
        [string]$Herramienta = 'phpstan',
        [string]$Restriccion,
        [switch]$Actualizar,
        [string]$Dir = $PhpHerramientas,
        [datetime]$Ahora = (Get-Date)
    )
    $info = $PhpKitPhars[$Herramienta]
    if (-not $info) { throw "Herramienta del kit desconocida: $Herramienta" }
    $marca = Join-Path $Dir "$Herramienta-comprobado.txt"
    $locales = @(Get-PhpPharLocales -Herramienta $Herramienta -Dir $Dir)
    $comprobado = $null
    if (Test-Path -LiteralPath $marca) {
        $d = [datetime]::MinValue
        if ([datetime]::TryParse(([IO.File]::ReadAllText($marca)).Trim(), [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind, [ref]$d)) { $comprobado = $d }
    }
    if (-not $Actualizar) {
        $l = Select-PhpPharLocal -Locales $locales -Restriccion $Restriccion -Comprobado $comprobado -Ahora $Ahora
        if ($l) { Set-PhpPharUsado -Ruta $l.Ruta -Ahora $Ahora; return [PSCustomObject]@{ Ruta = $l.Ruta; Version = $l.Version; Origen = 'local'; Error = $null } }
    }

    $cab = @{ 'User-Agent' = "CriisDevKit/$KitVersion"; 'Accept' = 'application/vnd.github+json' }
    # ForEach-Object y no @(): en PS 5.1 la lista JSON llega como UN objeto.
    $releases = @(Invoke-JsonApi -Uri "$($info.Api)?per_page=100" -Headers $cab -Quiet | ForEach-Object { $_ })
    if (-not @($releases | Where-Object { $_ }).Count) {
        $l = @($locales | Where-Object { -not $Restriccion -or (Test-PhpVersionSatisface -Version $_.Version -Restriccion $Restriccion -Estricto) })[0]
        if ($l) { Set-PhpPharUsado -Ruta $l.Ruta -Ahora $Ahora; return [PSCustomObject]@{ Ruta = $l.Ruta; Version = $l.Version; Origen = 'sin-red'; Error = $null } }
        return [PSCustomObject]@{ Ruta = $null; Version = $null; Origen = $null; Error = "No se pudo preguntar a GitHub por $($info.Nombre) (sin red, o el proxy no deja pasar api.github.com)." }
    }
    New-Item -ItemType Directory -Path $Dir -Force | Out-Null
    [IO.File]::WriteAllText($marca, $Ahora.ToString('o'))
    $rel = Select-PhpPharRelease -Releases $releases -Restriccion $Restriccion -Asset $info.Asset
    # Una version de una rama vieja (^1.12) puede quedar detras de las 100 mas
    # nuevas de la actual: se mira un poco mas atras.
    for ($pag = 2; -not $rel -and $Restriccion -and $releases.Count -ge 100 * ($pag - 1) -and $pag -le 4; $pag++) {
        $mas = @(Invoke-JsonApi -Uri "$($info.Api)?per_page=100&page=$pag" -Headers $cab -Quiet | ForEach-Object { $_ })
        if (-not @($mas | Where-Object { $_ }).Count) { break }
        $releases += $mas
        $rel = Select-PhpPharRelease -Releases $releases -Restriccion $Restriccion -Asset $info.Asset
    }
    if (-not $rel) {
        $msg = if ($Restriccion) {
            "El proyecto pide $($info.Nombre) '$Restriccion' y de esa version GitHub no publica el SHA-256: no se baja sin poder comprobarlo. Instala las dependencias del proyecto (opcion 82) y se usara el suyo, de vendor\bin."
        } else { "GitHub no publica el SHA-256 del ultimo $($info.Nombre): no se baja sin poder comprobarlo." }
        return [PSCustomObject]@{ Ruta = $null; Version = $null; Origen = $null; Error = $msg }
    }
    $destino = Join-Path $Dir "$Herramienta-$($rel.Version).phar"
    if (-not (Test-Path -LiteralPath $destino)) {
        if (-not (Invoke-Download -Uri $rel.Url -OutFile $destino -Sha256 $rel.Sha256 -Description "$($info.Nombre) $($rel.Version)")) {
            return [PSCustomObject]@{ Ruta = $null; Version = $null; Origen = $null; Error = "No se pudo bajar $($info.Nombre) $($rel.Version) (arriba esta por que)." }
        }
        # Uno mas: se quedan los usados por ultima vez, y este es el ultimo.
        Set-PhpPharUsado -Ruta $destino -Ahora $Ahora
        [void](Remove-PhpPharViejos -Herramienta $Herramienta -Dir $Dir)
        return [PSCustomObject]@{ Ruta = $destino; Version = $rel.Version; Origen = 'bajado'; Error = $null }
    }
    Set-PhpPharUsado -Ruta $destino -Ahora $Ahora
    return [PSCustomObject]@{ Ruta = $destino; Version = $rel.Version; Origen = 'local'; Error = $null }
}

function Resolve-PhpPharDelProyecto {
    <#
        El .phar del kit (Resolve-PhpPhar) para un proyecto, con la version que
        pida su composer.json del paquete de esa herramienta (el Paquete de
        $PhpKitPhars). Lo comparten el analisis (90) y el estilo (91).

        Devuelve lo de Resolve-PhpPhar (Ruta, Version, Origen, Error) mas
        Restriccion, Quien (para ensenarlo: "2.4.0, el del kit (el proyecto pide
        '^1.12')") y Aviso (sin red: que se usa el que ya habia).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Herramienta,
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [switch]$Actualizar,
        [string]$Dir = $PhpHerramientas
    )
    $info = $PhpKitPhars[$Herramienta]
    if (-not $info) { throw "Herramienta del kit desconocida: $Herramienta" }
    $restr = $null
    $cj = Join-Path $Proyecto 'composer.json'
    if (Test-Path -LiteralPath $cj) { $restr = Get-ComposerPaqueteRestriccion -Json ([IO.File]::ReadAllText($cj)) -Paquete $info.Paquete }
    $r = Resolve-PhpPhar -Herramienta $Herramienta -Restriccion $restr -Actualizar:$Actualizar -Dir $Dir
    return [PSCustomObject]@{
        Ruta = $r.Ruta; Version = $r.Version; Origen = $r.Origen; Error = $r.Error; Restriccion = $restr
        Quien = $(if ($r.Ruta) { "$($r.Version), el del kit$(if ($restr) { " (el proyecto pide '$restr')" })" } else { $null })
        Aviso = $(if ($r.Origen -eq 'sin-red') { "Sin respuesta de GitHub: se usa el $($info.Nombre) $($r.Version) que ya habia." } else { $null })
    }
}

function ConvertTo-PhpRutas {
    <#
        Lo que llega en -Rutas, como lista: "-Rutas src,tests" desde un .bat
        llega como UN texto. Sin comillas ni huecos.
    #>
    param([AllowEmptyCollection()][string[]]$Rutas = @())
    return @($Rutas | ForEach-Object { "$_".Split(',') } | ForEach-Object { $_.Trim().Trim('"') } | Where-Object { $_ })
}

function Get-PhpHerramientaDijo {
    <#
        Lo ultimo que dijo una herramienta que no llego a dar resultados (lo que
        devuelve Invoke-PhpHerramienta): las -Max ultimas lineas con algo, de la
        salida de errores y despues de la normal.
    #>
    param([Parameter(Mandatory=$true)]$Crudo, [int]$Max = 25)
    return @((@("$($Crudo.Errores)", "$($Crudo.Salida)") -join "`n") -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last $Max)
}

function Write-PhpHerramientaSinResultado {
    <#
        El aviso de cuando la herramienta (-Nombre) no llego a dar resultados (lo
        que escribio no era su JSON): con que codigo salio y lo ultimo que dijo,
        que es donde suele estar el porque. Lo comparten el analisis (90) y el
        estilo (91).
    #>
    param([Parameter(Mandatory=$true)][string]$Nombre, [Parameter(Mandatory=$true)]$Crudo)
    Write-Log "$Nombre no llego a dar resultados (codigo $($Crudo.Codigo)). Lo que dijo:" "ERROR"
    foreach ($l in @(Get-PhpHerramientaDijo -Crudo $Crudo)) { Write-Host "  $l" -ForegroundColor DarkGray }
}

function Get-ComposerAutoloadRutas {
    <#
        Las carpetas del codigo de un proyecto segun su composer.json: las de
        autoload (psr-4, psr-0 y classmap), sin las de autoload-dev (las pruebas
        necesitan PHPUnit en vendor). Relativas, sin repetir, y solo las que
        existen en -Proyecto. Es lo que se le dice a PHPStan que revise cuando el
        proyecto no tiene su propio phpstan.neon. Con -ConDev, tambien las de
        autoload-dev (el estilo de las pruebas si importa).
    #>
    param([AllowEmptyString()][string]$Json, [Parameter(Mandatory=$true)][string]$Proyecto, [switch]$ConDev)
    if ([string]::IsNullOrWhiteSpace($Json)) { return @() }
    try { $o = $Json | ConvertFrom-Json } catch { return @() }
    if (-not $o) { return @() }
    $rutas = New-Object System.Collections.Generic.List[string]
    $secciones = @($o.autoload)
    if ($ConDev) { $secciones += $o.'autoload-dev' }
    foreach ($s in @($secciones | Where-Object { $_ })) {
        foreach ($tipo in @('psr-4', 'psr-0')) {
            $m = $s.$tipo
            if (-not $m) { continue }
            foreach ($p in $m.PSObject.Properties) { foreach ($r in @($p.Value)) { $rutas.Add([string]$r) } }
        }
        foreach ($r in @($s.classmap)) { if ($r) { $rutas.Add([string]$r) } }
    }
    $res = @()
    foreach ($r in $rutas) {
        $rel = ($r -replace '/', '\').Trim().TrimEnd('\')
        if (-not $rel -or $rel -eq '.') { $rel = '.' }
        if ($res -contains $rel) { continue }
        if (Test-Path -LiteralPath (Join-Path $Proyecto $rel)) { $res += $rel }
    }
    return $res
}

function Get-PhpAnalisisPlan {
    <#
        Que analizador usar en un proyecto y como. El del proyecto si lo trae en
        vendor\bin (su version y su configuracion son las que valen): PHPStan, o
        Psalm si es lo que tiene (con su psalm.xml). Si no, el PHPStan del kit.
        -Herramienta obliga a uno.

        Devuelve Herramienta ('phpstan' | 'psalm'), Script (vendor\bin\..., o
        $null para el phar del kit), Config (el phpstan.neon que encontrara
        PHPStan, o $null), Rutas (que revisar si no hay Config: las del autoload
        del composer.json), SinVendor ($true si el proyecto usa paquetes y falta
        vendor\autoload.php: sus clases saldrian como que no existen) y Error.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [string]$Herramienta)
    $json = $null
    $cj = Join-Path $Proyecto 'composer.json'
    if (Test-Path -LiteralPath $cj) { $json = [IO.File]::ReadAllText($cj) }
    $vendorStan = Test-Path -LiteralPath (Join-Path $Proyecto 'vendor\bin\phpstan')
    $vendorPsalm = Test-Path -LiteralPath (Join-Path $Proyecto 'vendor\bin\psalm')
    $psalmXml = @('psalm.xml', 'psalm.xml.dist' | Where-Object { Test-Path -LiteralPath (Join-Path $Proyecto $_) })[0]
    # Sin vendor\ solo falta algo si el proyecto usa paquetes (los de "require":
    # los de require-dev, como PHPUnit, no hacen falta para analizar el codigo).
    $usaPaquetes = $false
    if ($json) { try { $o = $json | ConvertFrom-Json; $usaPaquetes = [bool]@($o.require.PSObject.Properties | Where-Object { $_.Name -like '*/*' }).Count } catch { } }
    $sinVendor = $usaPaquetes -and -not (Test-Path -LiteralPath (Join-Path $Proyecto 'vendor\autoload.php'))

    $h = "$Herramienta".Trim().ToLowerInvariant()
    if ($h -and $h -ne 'phpstan' -and $h -ne 'psalm') {
        return [PSCustomObject]@{ Herramienta = $null; Script = $null; Config = $null; Rutas = @(); SinVendor = $sinVendor; Error = "Herramienta: phpstan o psalm; no '$Herramienta'." }
    }
    if (-not $h) { $h = if ($vendorStan -or -not $vendorPsalm) { 'phpstan' } else { 'psalm' } }

    if ($h -eq 'psalm') {
        $err = $null
        if (-not $vendorPsalm) { $err = 'Psalm no esta en vendor\bin: el kit solo trae PHPStan. Instalalo en el proyecto (composer require --dev vimeo/psalm) o prepara sus dependencias (opcion 82).' }
        elseif (-not $psalmXml) { $err = 'Psalm necesita su psalm.xml en el proyecto (se crea con: vendor\bin\psalm --init).' }
        return [PSCustomObject]@{ Herramienta = 'psalm'; Script = 'vendor\bin\psalm'; Config = $psalmXml; Rutas = @(); SinVendor = $sinVendor; Error = $err }
    }
    $config = @($PhpStanConfigs | Where-Object { Test-Path -LiteralPath (Join-Path $Proyecto $_) })[0]
    $rutas = @()
    if (-not $config) { $rutas = @(Get-ComposerAutoloadRutas -Json $json -Proyecto $Proyecto) }
    if (-not $config -and -not $rutas.Count) {
        $rutas = @('src', 'app', 'lib' | Where-Object { Test-Path -LiteralPath (Join-Path $Proyecto $_) -PathType Container })
    }
    return [PSCustomObject]@{
        Herramienta = 'phpstan'; Script = $(if ($vendorStan) { 'vendor\bin\phpstan' } else { $null })
        Config = $config; Rutas = $rutas; SinVendor = $sinVendor; Error = $null
    }
}

function Get-PhpAnalisisArgs {
    <#
        Lo que se le pasa a php para analizar: el script (el phar del kit o
        vendor\bin\...), salida en JSON (para resumirla), sin barra de progreso.
        PHPStan: --memory-limit (con el de php.ini se queda sin memoria en
        cuanto el proyecto crece), -Nivel si se pide, y -Rutas si no hay
        phpstan.neon. Psalm no tiene nivel por linea de comandos: va en su
        psalm.xml.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Herramienta,
        [Parameter(Mandatory=$true)][string]$Script,
        [string]$Nivel,
        [AllowEmptyCollection()][string[]]$Rutas = @(),
        [string]$Memoria = '1G'
    )
    if ($Herramienta -eq 'psalm') { return @($Script, '--output-format=json', '--no-progress', '--monochrome') }
    $a = @($Script, 'analyse', '--error-format=json', '--no-progress', '--no-interaction', "--memory-limit=$Memoria")
    if ($Nivel) { $a += @('--level', $Nivel) }
    return $a + @($Rutas | Where-Object { $_ })
}

function Get-PhpStanNivel {
    <#
        El nivel que se le pide a PHPStan: el de -Nivel; si no, ninguno cuando
        el proyecto tiene su phpstan.neon (lo dice el); y si tampoco, el del kit
        ($PhpStanNivelPorDefecto).
    #>
    param([string]$Nivel, [string]$Config)
    if ($Nivel) { return $Nivel.Trim() }
    if ($Config) { return $null }
    return $PhpStanNivelPorDefecto
}

function Test-PhpStanNivel {
    <# Si un nivel de PHPStan vale: de 0 a 10 (los de la 2.x; la 1.x llega a 9), o max. #>
    param([string]$Nivel)
    return ("$Nivel".Trim() -match '^(?i)(\d|10|max)$')
}

function Invoke-PhpHerramienta {
    <#
        php con -Argumentos desde la carpeta del proyecto (PHPStan y Psalm buscan
        alli su configuracion y el autoload de Composer). Devuelve Codigo, Salida
        y Errores POR SEPARADO: el JSON va por la salida normal, y por la de
        errores salen avisos ("Note: Using configuration file...") que lo
        romperian. Las dos en UTF-8, que es lo que escribe PHP. -Entorno anade
        variables de entorno solo para ese proceso.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Php,
        [Parameter(Mandatory=$true)][string[]]$Argumentos,
        [Parameter(Mandatory=$true)][string]$Carpeta,
        [hashtable]$Entorno = @{}
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Php
    $psi.Arguments = Join-ArgumentosWindows -Argumentos $Argumentos
    $psi.WorkingDirectory = $Carpeta
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $psi.StandardErrorEncoding = New-Object System.Text.UTF8Encoding($false)
    $psi.CreateNoWindow = $true
    foreach ($k in $Entorno.Keys) { $psi.EnvironmentVariables[$k] = [string]$Entorno[$k] }
    try { $p = [System.Diagnostics.Process]::Start($psi) }
    catch { return [PSCustomObject]@{ Codigo = -1; Salida = ''; Errores = $_.Exception.Message } }
    # Las dos a la vez: si una se llena mientras se lee la otra, php se queda esperando.
    $err = $p.StandardError.ReadToEndAsync()
    $out = $p.StandardOutput.ReadToEnd()
    $p.WaitForExit()
    return [PSCustomObject]@{ Codigo = $p.ExitCode; Salida = $out; Errores = "$($err.Result)" }
}

function ConvertTo-PhpRutaRelativa {
    <# Una ruta del informe, relativa al proyecto si esta dentro (y con \). #>
    param([AllowEmptyString()][string]$Ruta, [Parameter(Mandatory=$true)][string]$Proyecto)
    $r = "$Ruta" -replace '/', '\'
    $base = $Proyecto.TrimEnd('\') + '\'
    if ($r.StartsWith($base, [StringComparison]::OrdinalIgnoreCase)) { return $r.Substring($base.Length) }
    return $r
}

function ConvertFrom-PhpStanJson {
    <#
        La salida de "phpstan analyse --error-format=json": Leido ($false si no
        era ese JSON: PHPStan no llego a analizar), Errores (Archivo relativo,
        Linea, Mensaje, Id: el identificador del error, p. ej. method.notFound) y
        Generales (los que no son de un archivo: la configuracion, por ejemplo).
        Se busca el JSON dentro del texto: un aviso de PHP delante no lo estropea.
    #>
    param([AllowEmptyString()][string]$Salida, [Parameter(Mandatory=$true)][string]$Proyecto)
    $i = "$Salida".IndexOf('{"totals"')
    if ($i -lt 0) { return [PSCustomObject]@{ Leido = $false; Errores = @(); Generales = @() } }
    try { $o = "$Salida".Substring($i) | ConvertFrom-Json } catch { return [PSCustomObject]@{ Leido = $false; Errores = @(); Generales = @() } }
    $errores = @()
    if ($o.files) {
        foreach ($f in $o.files.PSObject.Properties) {
            $rel = ConvertTo-PhpRutaRelativa -Ruta $f.Name -Proyecto $Proyecto
            foreach ($m in @($f.Value.messages)) {
                if (-not $m) { continue }
                $errores += [PSCustomObject]@{ Archivo = $rel; Linea = [int]$m.line; Mensaje = [string]$m.message; Id = $(if ($m.PSObject.Properties['identifier']) { [string]$m.identifier } else { $null }) }
            }
        }
    }
    return [PSCustomObject]@{ Leido = $true; Errores = $errores; Generales = @($o.errors | Where-Object { $_ } | ForEach-Object { [string]$_ }) }
}

function ConvertFrom-PsalmJson {
    <#
        La salida de "psalm --output-format=json" (una lista de avisos), con la
        misma forma que ConvertFrom-PhpStanJson. Solo cuentan los de severidad
        'error': los 'info' Psalm no los da por fallo. Id es el tipo de aviso
        (UndefinedMethod...).
    #>
    param([AllowEmptyString()][string]$Salida, [Parameter(Mandatory=$true)][string]$Proyecto)
    $i = "$Salida".IndexOf('[')
    if ($i -lt 0) { return [PSCustomObject]@{ Leido = $false; Errores = @(); Generales = @() } }
    try { $o = "$Salida".Substring($i) | ConvertFrom-Json } catch { return [PSCustomObject]@{ Leido = $false; Errores = @(); Generales = @() } }
    $errores = @(@($o) | Where-Object { $_ -and $_.severity -eq 'error' } | ForEach-Object {
        [PSCustomObject]@{ Archivo = (ConvertTo-PhpRutaRelativa -Ruta ([string]$_.file_path) -Proyecto $Proyecto); Linea = [int]$_.line_from; Mensaje = [string]$_.message; Id = [string]$_.type }
    })
    return [PSCustomObject]@{ Leido = $true; Errores = $errores; Generales = @() }
}

function Format-PhpAnalisis {
    <#
        Los errores para la consola, agrupados por archivo y por linea: el
        nombre del archivo y debajo "  linea  mensaje  [id]". Como mucho -Max
        errores; si hay mas, lo dice. Devuelve las lineas.
    #>
    param([AllowEmptyCollection()][object[]]$Errores = @(), [int]$Max = 200)
    $l = New-Object System.Collections.Generic.List[string]
    $n = 0
    foreach ($g in @($Errores | Group-Object Archivo | Sort-Object Name)) {
        if ($n -ge $Max) { break }
        $l.Add($g.Name)
        foreach ($e in @($g.Group | Sort-Object Linea)) {
            if ($n -ge $Max) { break }
            $l.Add(("  {0,5}  {1}{2}" -f $e.Linea, $e.Mensaje, $(if ($e.Id) { "  [$($e.Id)]" })))
            $n++
        }
    }
    if (@($Errores).Count -gt $n) { $l.Add("... y $(@($Errores).Count - $n) mas.") }
    return $l.ToArray()
}

function Get-PhpAnalisisTop {
    <#
        Los -N identificadores de error que mas se repiten, como "id (veces)".
        Solo los que salen mas de una vez: con uno de cada, no dice nada.
    #>
    param([AllowEmptyCollection()][object[]]$Errores = @(), [int]$N = 3)
    return @(@($Errores | Where-Object { $_.Id }) | Group-Object Id | Where-Object { $_.Count -gt 1 } |
        Sort-Object @{ Expression = 'Count'; Descending = $true }, Name |
        Select-Object -First $N | ForEach-Object { "$($_.Name) ($($_.Count))" })
}

# --------------------------------------------------------------------------
# Estilo de codigo (opcion 91): PHP-CS-Fixer, o el Pint / PHP-CS-Fixer / PHPCS
# del proyecto
# --------------------------------------------------------------------------

# Lo que buscan, en este orden, PHP-CS-Fixer (los dos ultimos, de su version 2)
# y PHPCS en la carpeta del proyecto.
$PhpCsFixerConfigs = @('.php-cs-fixer.php', '.php-cs-fixer.dist.php', '.php_cs', '.php_cs.dist')
$PhpcsConfigs      = @('.phpcs.xml', 'phpcs.xml', '.phpcs.xml.dist', 'phpcs.xml.dist')
# Antes de arreglar se copia lo que se va a tocar: se puede volver atras aunque
# el proyecto no este en git. Se guardan las ultimas.
$PhpEstiloCopias    = Join-Path $env:LOCALAPPDATA 'CriisDevKit\estilo-copias'
$PhpEstiloCopiasMax = 10

function Get-PhpEstiloPlan {
    <#
        Con que se revisa el estilo de un proyecto. El del proyecto si lo trae
        en vendor\bin, que es el que manda (sus reglas): Laravel Pint, PHP-CS-Fixer
        o PHPCS (con phpcbf para arreglar), en ese orden. Si no trae ninguno: el
        PHP-CS-Fixer del kit, con la configuracion del proyecto si la tiene o, si
        no, PSR-12. Si el proyecto tiene la configuracion de Pint o de PHPCS pero
        no la herramienta, se dice (sus reglas no son las de PSR-12).

        Devuelve Herramienta ('pint' | 'php-cs-fixer' | 'phpcs'), Script
        (vendor\bin\..., o $null para el phar del kit), Corrector (phpcbf, con
        PHPCS), Config (la del proyecto, o $null), Rutas (sin Config: las del
        autoload y autoload-dev del composer.json, o src, app, lib y tests) y
        Error.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [string]$Herramienta)
    $en = { param($rel) Test-Path -LiteralPath (Join-Path $Proyecto $rel) }
    $cfgFixer = @($PhpCsFixerConfigs | Where-Object { & $en $_ })[0]
    $cfgPhpcs = @($PhpcsConfigs | Where-Object { & $en $_ })[0]
    $cfgPint  = $(if (& $en 'pint.json') { 'pint.json' } else { $null })
    $plan = [PSCustomObject]@{ Herramienta = $null; Script = $null; Corrector = $null; Config = $null; Rutas = @(); Error = $null }

    $h = "$Herramienta".Trim().ToLowerInvariant()
    if ($h -and @('pint', 'php-cs-fixer', 'phpcs') -notcontains $h) { $plan.Error = "Herramienta: pint, php-cs-fixer o phpcs; no '$Herramienta'."; return $plan }
    if (-not $h) {
        $h = if (& $en 'vendor\bin\pint') { 'pint' } elseif (& $en 'vendor\bin\php-cs-fixer') { 'php-cs-fixer' } elseif (& $en 'vendor\bin\phpcs') { 'phpcs' }
             elseif ($cfgPint) { 'pint' } elseif ($cfgPhpcs) { 'phpcs' } else { 'php-cs-fixer' }
    }
    $plan.Herramienta = $h
    if ($h -eq 'pint') {
        if (-not (& $en 'vendor\bin\pint')) { $plan.Error = "El proyecto usa Laravel Pint$(if ($cfgPint) { ' (pint.json)' }) pero no esta en vendor\bin: prepara sus dependencias (opcion 82)." }
        $plan.Script = 'vendor\bin\pint'; $plan.Config = $cfgPint
        return $plan
    }
    if ($h -eq 'phpcs') {
        if (-not (& $en 'vendor\bin\phpcs')) { $plan.Error = "El proyecto usa PHPCS$(if ($cfgPhpcs) { " ($cfgPhpcs)" }) pero no esta en vendor\bin: prepara sus dependencias (opcion 82)." }
        $plan.Script = 'vendor\bin\phpcs'; $plan.Corrector = 'vendor\bin\phpcbf'; $plan.Config = $cfgPhpcs
    }
    else {
        $plan.Script = $(if (& $en 'vendor\bin\php-cs-fixer') { 'vendor\bin\php-cs-fixer' } else { $null })
        $plan.Config = $cfgFixer
    }
    if (-not $plan.Config) {
        $json = $(if (& $en 'composer.json') { [IO.File]::ReadAllText((Join-Path $Proyecto 'composer.json')) } else { $null })
        $plan.Rutas = @(Get-ComposerAutoloadRutas -Json $json -Proyecto $Proyecto -ConDev)
        if (-not $plan.Rutas.Count) { $plan.Rutas = @('src', 'app', 'lib', 'tests' | Where-Object { Test-Path -LiteralPath (Join-Path $Proyecto $_) -PathType Container }) }
    }
    return $plan
}

function Get-PhpFinDeLinea {
    <#
        El salto de linea que usa el proyecto: "`r`n" si la mayoria de sus .php
        (de -Rutas, hasta -Max) lo llevan; si no, "`n". PSR-12 pide LF, y en un
        proyecto de Windows con CRLF daria por mal formateados TODOS los archivos,
        y al arreglar mezclaria los dos en el mismo archivo.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [AllowEmptyCollection()][string[]]$Rutas = @(), [int]$Max = 50)
    $crlf = 0; $lf = 0
    foreach ($r in $Rutas) {
        $d = Join-Path $Proyecto $r
        $archivos = if (Test-Path -LiteralPath $d -PathType Leaf) { @(Get-Item -LiteralPath $d) } else { @(Get-ChildItem -LiteralPath $d -Filter '*.php' -File -Recurse -ErrorAction SilentlyContinue) }
        foreach ($f in $archivos) {
            if ($crlf + $lf -ge $Max) { break }
            $t = [IO.File]::ReadAllText($f.FullName)
            if ($t.Contains("`r`n")) { $crlf++ } elseif ($t.Contains("`n")) { $lf++ }
        }
    }
    if ($crlf -gt $lf) { return "`r`n" }
    return "`n"
}

function Get-PhpCsFixerConfigTexto {
    <#
        La configuracion de PHP-CS-Fixer que pone el kit cuando el proyecto no
        trae la suya: PSR-12, sin cache, con el salto de linea del proyecto, y
        solo -Carpetas y -Archivos (rutas absolutas). Se escribe FUERA del
        proyecto: sin configuracion, PHP-CS-Fixer 3.9x ofrece crear una y, sin
        nadie que conteste, la crea EN el proyecto junto con un .gitignore.
    #>
    param(
        [AllowEmptyCollection()][string[]]$Carpetas = @(),
        [AllowEmptyCollection()][string[]]$Archivos = @(),
        [string]$FinDeLinea = "`n"
    )
    $lit = { param($s) "'" + (("$s" -replace '\\', '/') -replace "'", "\'") + "'" }
    $finder = 'PhpCsFixer\Finder::create()'
    if (@($Carpetas).Count) { $finder += '->in([' + ((@($Carpetas) | ForEach-Object { & $lit $_ }) -join ', ') + '])' }
    if (@($Archivos).Count) { $finder += '->append([' + ((@($Archivos) | ForEach-Object { & $lit $_ }) -join ', ') + '])' }
    $fin = if ($FinDeLinea -eq "`r`n") { '"\r\n"' } else { '"\n"' }
    return (@(
        '<?php'
        '// Generado por CriisDevKit (Start-PhpStyle) para un proyecto sin configuracion propia.'
        'return (new PhpCsFixer\Config())'
        "    ->setRules(['@PSR12' => true])"
        '    ->setUsingCache(false)'
        "    ->setLineEnding($fin)"
        "    ->setFinder($finder);"
    ) -join "`r`n") + "`r`n"
}

function Get-PhpEstiloArgs {
    <#
        Lo que se le pasa a php para revisar (o, con -Arreglar, arreglar) el
        estilo. Siempre en JSON para poder resumirlo, y sin preguntar nada.

          php-cs-fixer  fix --dry-run --diff (revisar) o fix (arreglar), con
                        -Config; -Solo limita a esas rutas dentro de lo que diga
                        la configuracion.
          pint          --test (revisar) o nada (arreglar); -Solo, sus rutas.
          phpcs         --report=json (revisar); con -Arreglar, el Script es
                        phpcbf, que no tiene informe. Sin la configuracion del
                        proyecto, PSR-12 sobre -Rutas, y -SinFinDeLinea quita la
                        regla de LF (proyecto con CRLF).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Herramienta,
        [Parameter(Mandatory=$true)][string]$Script,
        [string]$Config,
        [AllowEmptyCollection()][string[]]$Rutas = @(),
        [AllowEmptyCollection()][string[]]$Solo = @(),
        [switch]$Arreglar,
        [switch]$SinFinDeLinea
    )
    if ($Herramienta -eq 'php-cs-fixer') {
        $a = @($Script, 'fix', '--format=json', '--no-interaction', '--show-progress=none')
        if ($Config) { $a += "--config=$Config" }
        if (-not $Arreglar) { $a += @('--dry-run', '--diff') }
        if (@($Solo).Count) { $a += @('--path-mode=intersection') + @($Solo) }
        return $a
    }
    if ($Herramienta -eq 'pint') {
        $a = @($Script, '--format=json')
        if (-not $Arreglar) { $a += '--test' }
        return $a + @($Solo)
    }
    $a = @($Script, '-q', '--no-colors')
    if (-not $Arreglar) { $a += '--report=json' }
    if (-not $Config) {
        $a += '--standard=PSR12'
        if ($SinFinDeLinea) { $a += '--exclude=Generic.Files.LineEndings' }
    }
    $paths = if (@($Solo).Count) { @($Solo) } elseif (-not $Config) { @($Rutas) } else { @() }
    return $a + $paths
}

function ConvertFrom-PhpCsFixerJson {
    <#
        La salida JSON de "php-cs-fixer fix" (y de "pint --format=json", que usa
        el mismo informe): Leido ($false si no era ese JSON) y Archivos: los que
        hay (o habia) que arreglar, con Archivo (relativo al proyecto) y Diff
        (con --diff).
    #>
    param([AllowEmptyString()][string]$Salida, [Parameter(Mandatory=$true)][string]$Proyecto)
    $no = [PSCustomObject]@{ Leido = $false; Archivos = @() }
    $i = "$Salida".IndexOf('{"')
    if ($i -lt 0) { return $no }
    try { $o = "$Salida".Substring($i) | ConvertFrom-Json } catch { return $no }
    if (-not $o -or -not $o.PSObject.Properties['files']) { return $no }
    $archivos = @(@($o.files) | Where-Object { $_ -and $_.name } | ForEach-Object {
        [PSCustomObject]@{ Archivo = (ConvertTo-PhpRutaRelativa -Ruta ([string]$_.name) -Proyecto $Proyecto); Diff = $(if ($_.PSObject.Properties['diff']) { [string]$_.diff } else { $null }) }
    })
    return [PSCustomObject]@{ Leido = $true; Archivos = $archivos }
}

function ConvertFrom-PhpcsJson {
    <#
        La salida de "phpcs --report=json": Leido, Archivos (solo los que tienen
        algo: Archivo relativo y Mensajes con Linea, Mensaje, Regla, Arreglable y
        Tipo ERROR o WARNING), Total y Arreglables (los que phpcbf puede
        arreglar solo).
    #>
    param([AllowEmptyString()][string]$Salida, [Parameter(Mandatory=$true)][string]$Proyecto)
    $no = [PSCustomObject]@{ Leido = $false; Archivos = @(); Total = 0; Arreglables = 0 }
    $i = "$Salida".IndexOf('{"totals"')
    if ($i -lt 0) { return $no }
    try { $o = "$Salida".Substring($i) | ConvertFrom-Json } catch { return $no }
    $archivos = @(); $total = 0; $arr = 0
    foreach ($f in @($o.files.PSObject.Properties)) {
        $ms = @(@($f.Value.messages) | Where-Object { $_ } | ForEach-Object {
            [PSCustomObject]@{ Linea = [int]$_.line; Mensaje = [string]$_.message; Regla = [string]$_.source; Arreglable = [bool]$_.fixable; Tipo = [string]$_.type }
        })
        if (-not $ms.Count) { continue }
        $total += $ms.Count; $arr += @($ms | Where-Object { $_.Arreglable }).Count
        $archivos += [PSCustomObject]@{ Archivo = (ConvertTo-PhpRutaRelativa -Ruta $f.Name -Proyecto $Proyecto); Mensajes = $ms }
    }
    return [PSCustomObject]@{ Leido = $true; Archivos = $archivos; Total = $total; Arreglables = $arr }
}

function Backup-PhpEstilo {
    <#
        Copia -Archivos (relativos al proyecto) a una carpeta propia en -Base
        (<proyecto>-<fecha>) ANTES de arreglarlos: para volver atras aunque el
        proyecto no este en git. Deja las -Max copias mas nuevas. Devuelve la
        carpeta, o $null si no habia nada que copiar.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [AllowEmptyCollection()][string[]]$Archivos = @(),
        [string]$Base = $PhpEstiloCopias,
        [int]$Max = $PhpEstiloCopiasMax,
        [datetime]$Ahora = (Get-Date)
    )
    $dest = Join-Path $Base ((Split-Path -Leaf $Proyecto.TrimEnd('\')) + '-' + $Ahora.ToString('yyyyMMdd-HHmmss'))
    $n = 0
    foreach ($a in @($Archivos | Where-Object { $_ })) {
        $o = Join-Path $Proyecto $a
        if (-not (Test-Path -LiteralPath $o -PathType Leaf)) { continue }
        $d = Join-Path $dest $a
        New-Item -ItemType Directory -Path (Split-Path -Parent $d) -Force | Out-Null
        Copy-Item -LiteralPath $o -Destination $d -Force
        $n++
    }
    if (-not $n) { return $null }
    $viejas = @(Get-ChildItem -LiteralPath $Base -Directory | Sort-Object LastWriteTimeUtc -Descending | Select-Object -Skip $Max)
    foreach ($v in $viejas) { Remove-Item -LiteralPath $v.FullName -Recurse -Force -ErrorAction SilentlyContinue }
    return $dest
}

# --------------------------------------------------------------------------
# La consola del framework (opcion 86): php artisan, php bin/console...
# --------------------------------------------------------------------------

# Donde tiene cada framework su consola, en el orden en que se mira. La de
# CakePHP es bin\cake.php (bin\cake es para bash y bin\cake.bat llama a esa).
$PhpConsolas = @(
    [PSCustomObject]@{ Framework = 'Laravel';       Script = 'artisan' }
    [PSCustomObject]@{ Framework = 'Symfony';       Script = 'bin\console' }
    [PSCustomObject]@{ Framework = 'CodeIgniter 4'; Script = 'spark' }
    [PSCustomObject]@{ Framework = 'CakePHP';       Script = 'bin\cake.php' }
    [PSCustomObject]@{ Framework = 'Yii 2';         Script = 'yii' }
)

function Get-PhpConsolaFramework {
    <# La consola del framework de un proyecto (Framework y Script relativo), o $null si no hay ninguna. #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    return @($PhpConsolas | Where-Object { Test-Path -LiteralPath (Join-Path $Proyecto $_.Script) -PathType Leaf })[0]
}

function Split-PhpConsolaArgs {
    <#
        Separa, de lo que se le pasa al comando, las opciones del kit y lo que va
        al framework (opcion 86) o al script de Composer (opcion 87, donde
        -ConProxy no hace falta: Composer siempre lleva el proxy). Las del kit
        solo cuentan AL PRINCIPIO y con su nombre
        entero (-Path <carpeta>, -Version <linea de PHP>, -ConProxy); lo demas,
        desde el primer argumento que no es del kit, va tal cual. Un -- corta
        tambien (y no se pasa): para darle al framework algo que se llame igual.

        No se declaran como param() a proposito: PowerShell acepta abreviaturas
        y se quedaria el -v (verbose) de Symfony o de artisan como -Version.

        Devuelve Path, Version, ConProxy, Resto (para el framework) y Error.
    #>
    param([AllowEmptyCollection()][string[]]$Argumentos = @())
    $r = [PSCustomObject]@{ Path = $null; Version = $null; ConProxy = $false; Resto = @(); Error = $null }
    $a = @($Argumentos)
    $i = 0
    while ($i -lt $a.Count) {
        $x = "$($a[$i])"
        if ($x -eq '--') { $i++; break }
        if ($x -eq '-ConProxy') { $r.ConProxy = $true; $i++; continue }
        if ($x -eq '-Path' -or $x -eq '-Version') {
            if ($i + 1 -ge $a.Count) { $r.Error = "Falta el valor de $x."; return $r }
            if ($x -eq '-Path') { $r.Path = $a[$i + 1] } else { $r.Version = $a[$i + 1] }
            $i += 2; continue
        }
        break
    }
    if ($i -lt $a.Count) { $r.Resto = @($a[$i..($a.Count - 1)]) }
    return $r
}

function ConvertFrom-PhpConsolaTexto {
    <#
        Lo que se escribe en el menu ("make:model Factura -m", con "comillas"
        para lo que lleve espacios) como la lista de argumentos para el
        framework.
    #>
    param([AllowEmptyString()][string]$Texto)
    return @([regex]::Matches("$Texto", '"([^"]*)"|(\S+)') | ForEach-Object { if ($_.Groups[1].Success) { $_.Groups[1].Value } else { $_.Groups[2].Value } })
}

function Get-PhpConsolaEntorno {
    <#
        Las variables de entorno para el framework. Con -ConProxy, las del proxy
        de la empresa (-Proxy, ya resuelto) para lo que la app saque a internet:
        las de Get-PhpProxyVariables, con NO_PROXY para lo de esta maquina y lo
        que ya tuviera el usuario. Sin -ConProxy, nada: casi ningun comando de
        consola sale a internet.
    #>
    param([switch]$ConProxy, [AllowEmptyString()][string]$Proxy)
    if (-not $ConProxy) { return [ordered]@{} }
    return (Get-PhpProxyVariables -Proxy $Proxy)
}

# --------------------------------------------------------------------------
# Los scripts de Composer (opcion 87): composer run-script con el PHP del
# proyecto
# --------------------------------------------------------------------------

# Los que Composer lanza solo (al instalar, actualizar, crear el autoload...): se
# pueden lanzar a mano, pero se ensenan aparte. De su documentacion (Scripts > Event names).
$ComposerEventos = @(
    'pre-install-cmd', 'post-install-cmd', 'pre-update-cmd', 'post-update-cmd', 'pre-status-cmd', 'post-status-cmd',
    'pre-archive-cmd', 'post-archive-cmd', 'pre-autoload-dump', 'post-autoload-dump', 'post-root-package-install',
    'post-create-project-cmd', 'pre-operations-exec', 'pre-package-install', 'post-package-install',
    'pre-package-update', 'post-package-update', 'pre-package-uninstall', 'post-package-uninstall',
    'init', 'command', 'pre-file-download', 'post-file-download', 'pre-command-run', 'pre-pool-create'
)

function Get-ComposerEntorno {
    <#
        Las variables con las que el kit llama a Composer, las mismas que pone su
        shell (Write-PhpShell): COMPOSER_HOME y COMPOSER_CACHE_DIR dentro del kit,
        COMPOSER_CAFILE (con la CA de la empresa) y, si hay proxy (-Proxy, ya
        resuelto), las de Get-PhpProxyVariables: HTTP_PROXY, HTTPS_PROXY y
        NO_PROXY con lo de esta maquina (un script que arranca un servidor local,
        como composer run dev, no debe mandar al proxy sus llamadas a localhost)
        SIN pisar el NO_PROXY que ya tuviera el usuario (lo de su intranet).
    #>
    param([Parameter(Mandatory=$true)][string]$PhpPath, [AllowEmptyString()][string]$Proxy)
    $e = [ordered]@{
        COMPOSER_HOME      = $ComposerHome
        COMPOSER_CACHE_DIR = $ComposerCacheDir
        COMPOSER_CAFILE    = (Get-PhpCafile -PhpPath $PhpPath)
    }
    $pv = Get-PhpProxyVariables -Proxy $Proxy
    foreach ($k in $pv.Keys) { $e[$k] = $pv[$k] }
    return $e
}

function Get-ComposerScripts {
    <#
        Los scripts del composer.json: Nombre, Descripcion (la de su
        "scripts-descriptions", o lo que lanza) y Evento ($true si es de los que
        Composer lanza solo). Primero los del proyecto, en su orden, y despues
        los eventos. Lista vacia si no hay o si el JSON no se lee.
    #>
    param([AllowEmptyString()][string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json)) { return @() }
    try { $o = $Json | ConvertFrom-Json } catch { return @() }
    if (-not $o -or -not $o.scripts) { return @() }
    $desc = $o.'scripts-descriptions'
    $todos = foreach ($p in $o.scripts.PSObject.Properties) {
        $d = if ($desc -and $desc.PSObject.Properties[$p.Name]) { [string]$desc.($p.Name) } else { (@($p.Value) | ForEach-Object { "$_" }) -join ' && ' }
        [PSCustomObject]@{ Nombre = $p.Name; Descripcion = $d; Evento = ($ComposerEventos -contains $p.Name) }
    }
    return @(@($todos | Where-Object { -not $_.Evento }) + @($todos | Where-Object { $_.Evento }))
}

function Get-ComposerScriptArgs {
    <#
        Lo que se le pasa a php para lanzar un script: composer run-script desde
        la carpeta del proyecto y SIN el limite de tiempo de Composer (300 s por
        defecto: cortaria a los cinco minutos un servidor o un "watch"). Lo que
        vaya para el script, detras de -- (si no, Composer se lo quedaria como
        opciones suyas).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Phar,
        [Parameter(Mandatory=$true)][string]$Carpeta,
        [Parameter(Mandatory=$true)][string]$Nombre,
        [AllowEmptyCollection()][string[]]$Argumentos = @()
    )
    $a = @($Phar, 'run-script', '--timeout=0', "--working-dir=$Carpeta", $Nombre)
    if (@($Argumentos).Count) { $a += @('--') + @($Argumentos) }
    return $a
}
