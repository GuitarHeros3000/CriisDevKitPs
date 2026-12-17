#Requires -Version 5.1
<#
    PHP: la carpeta del proyecto, el PHP que le toca, sus extensiones, el
    puerto del servidor (84) y la Node para los scripts que llaman a npm.

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

function Get-InstalledPhp {
    <# Las carpetas php-X.Y instaladas, con su php.exe. -Raiz, para las pruebas. #>
    param([string]$Raiz = $PhpRoot)
    if (-not (Test-Path -LiteralPath $Raiz)) { return @() }
    return @(Get-ChildItem -LiteralPath $Raiz -Directory -ErrorAction SilentlyContinue |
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
    return (Get-KitCarpetaGuardada -Archivo $Archivo)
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

function Get-PhpLineasFijadas {
    <#
        Las lineas de PHP fijadas por proyecto (Use-PhpVersion): Proyecto (su
        carpeta) y Linea, de -Archivo. Lo que no tenga esa forma se ignora.
    #>
    param([string]$Archivo = $PhpLineasProyectos)
    if (-not (Test-Path -LiteralPath $Archivo -PathType Leaf)) { return @() }
    return @([IO.File]::ReadAllLines($Archivo) | ForEach-Object {
        $c = @($_ -split "`t")
        if ($c.Count -eq 2 -and $c[0].Trim() -and $c[1].Trim() -match '^\d+\.\d+$') {
            [PSCustomObject]@{ Proyecto = $c[0].Trim(); Linea = $c[1].Trim() }
        }
    })
}

function Get-PhpLineaFijada {
    <#
        La linea de PHP fijada para la carpeta -Proyecto, o $null. La carpeta se
        compara sin la barra del final y sin distinguir mayusculas, como Windows.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [string]$Archivo = $PhpLineasProyectos)
    $k = $Proyecto.Trim().Trim('"').TrimEnd('\')
    return (@(Get-PhpLineasFijadas -Archivo $Archivo | Where-Object { $_.Proyecto.TrimEnd('\') -eq $k })[0]).Linea
}

function Set-PhpLineaFijada {
    <#
        Fija -Linea para la carpeta -Proyecto (la de antes, si la habia, se
        sustituye), o la quita con -Quitar. Sin ninguna fijada, el archivo se
        borra. En UTF-8: una carpeta puede llevar tildes.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [string]$Linea,
        [switch]$Quitar,
        [string]$Archivo = $PhpLineasProyectos
    )
    $k = $Proyecto.Trim().Trim('"').TrimEnd('\')
    $lineas = @(Get-PhpLineasFijadas -Archivo $Archivo | Where-Object { $_.Proyecto.TrimEnd('\') -ne $k } | ForEach-Object { "$($_.Proyecto)`t$($_.Linea)" })
    if (-not $Quitar) { $lineas += "$k`t$($Linea.Trim())" }
    if (-not $lineas.Count) { Remove-Item -LiteralPath $Archivo -Force -ErrorAction SilentlyContinue; return }
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    [IO.File]::WriteAllText($Archivo, (($lineas -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
}

function Select-KitPhp {
    <#
        El PHP del kit que usa cada comando de PHP, en UN sitio (antes cada uno
        llevaba su copia):
          - con -Version, esa linea (si no esta: Error 'no-instalada');
          - si no, la fijada para -Proyecto (Use-PhpVersion, Motivo 'fijada'),
            aunque su composer.json pida otra (FijadaNoEncaja, para avisar); si
            no esta instalada, Error 'fijada-no-instalada' (Fijada dice cual);
          - si no, y el composer.json de -Proyecto pide una version de PHP, la MAS
            ALTA instalada que la cumple (Motivo 'proyecto'): con 8.4 y 8.2 y un
            proyecto que pide "^8.1 <8.4", la 8.2, en vez de una con la que
            Composer y el codigo fallarian;
          - si ninguna la cumple, la mas reciente (Motivo 'ninguna-encaja', para
            avisar);
          - sin proyecto o sin restriccion, la mas reciente ('mas-reciente'), como
            siempre.
        Devuelve Php (la carpeta), Version (la completa), Motivo, Restriccion,
        MasReciente, Todos (de la mas nueva a la mas vieja), Pedida, Fijada,
        FijadaNoEncaja y Error ('sin-php' | 'no-instalada' |
        'fijada-no-instalada' | $null). No escribe nada: eso lo hace
        Write-KitPhpSeleccion. -Instalados es para las pruebas.
    #>
    param([string]$Version, [string]$Proyecto, [object[]]$Instalados)
    $lista = if ($PSBoundParameters.ContainsKey('Instalados')) { @($Instalados) } else { @(Get-InstalledPhp) }
    $todos = @($lista | Sort-Object { try { [version]($_.Name -replace 'php-', '') } catch { [version]'0.0' } } -Descending)
    $res = [ordered]@{ Php = $null; Version = $null; Motivo = $null; Restriccion = $null; MasReciente = $null; Todos = $todos; Pedida = $Version; Fijada = $null; FijadaNoEncaja = $false; Error = $null }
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
        # La fijada manda: se eligio a mano para este proyecto.
        $res.Fijada = Get-PhpLineaFijada -Proyecto $Proyecto
        if ($res.Fijada) {
            $m = @($todos | Where-Object { ($_.Name -replace 'php-', '') -eq $res.Fijada })
            if (-not $m.Count) { $res.Error = 'fijada-no-instalada'; return [PSCustomObject]$res }
            $res.Php = $m[0]; $res.Motivo = 'fijada'; $res.Version = Get-PhpFullVersion -Php $m[0]
            $res.FijadaNoEncaja = [bool]($res.Restriccion -and -not (Test-PhpVersionSatisface -Version $res.Version -Restriccion $res.Restriccion))
            return [PSCustomObject]$res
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
    if ($s.Error -eq 'fijada-no-instalada') {
        Write-Host "Este proyecto tiene fijado PHP $($s.Fijada), y no esta instalado." -ForegroundColor Red
        Write-Host "  Instalalo:  .\bin\setup\Setup-PhpEnv.bat -PhpVersion $($s.Fijada)" -ForegroundColor White
        Write-Host "  O quitale la fijada:  .\bin\env\Use-PhpVersion.bat -Path <carpeta> -Quitar" -ForegroundColor White
        Write-Host ""
        return $false
    }
    $reciente = $s.MasReciente.Name -replace '^php-', ''
    if ($s.Motivo -eq 'fijada') {
        # Siempre: es una decision guardada, y conviene verla cada vez.
        Write-Host ("PHP {0}: el fijado para este proyecto (Use-PhpVersion)." -f $s.Version) -ForegroundColor Cyan
        if ($s.FijadaNoEncaja) { Write-Host ("  Ojo: su composer.json pide '{0}', y el {1} no encaja: Composer se quejara." -f $s.Restriccion, $s.Fijada) -ForegroundColor Yellow }
    }
    elseif ($s.Motivo -eq 'proyecto' -and $s.Php.Name -ne $s.MasReciente.Name) {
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

function Get-PhpArchivosDeCarpeta {
    <#
        Los archivos de -Carpeta y sus subcarpetas con una de -Extensiones (.php),
        por niveles, sin bajar a las carpetas que se llamen como una de -Fuera (sin
        distinguir mayusculas) y -Max como mucho. El recorrido de
        Get-PhpArchivosDelProyecto y de Get-PhpInterfazArchivos: eran dos copias.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Carpeta,
        [Parameter(Mandatory=$true)][string[]]$Extensiones,
        [string[]]$Fuera = @(),
        [int]$Max = 5000
    )
    $pendientes = New-Object System.Collections.Generic.Queue[string]
    $pendientes.Enqueue($Carpeta)
    $archivos = New-Object System.Collections.Generic.List[string]
    while ($pendientes.Count -and $archivos.Count -lt $Max) {
        $d = $pendientes.Dequeue()
        foreach ($f in @(Get-ChildItem -LiteralPath $d -File -Force -ErrorAction SilentlyContinue)) {
            if ($archivos.Count -ge $Max) { break }
            if ($Extensiones -contains $f.Extension) { $archivos.Add($f.FullName) }
        }
        foreach ($s in @(Get-ChildItem -LiteralPath $d -Directory -Force -ErrorAction SilentlyContinue)) {
            if ($Fuera -notcontains $s.Name) { $pendientes.Enqueue($s.FullName) }
        }
    }
    return $archivos.ToArray()
}

function Get-PhpArchivosDelProyecto {
    <#
        Los .php del propio proyecto, sin bajar a vendor\ (lo de las dependencias
        lo dice el composer.lock), node_modules\, .git\, las caches ni los logs:
        en un proyecto grande, vendor\ son decenas de miles. -Max como mucho.
    #>
    param([Parameter(Mandatory=$true)][string]$Carpeta, [int]$Max = 5000)
    return Get-PhpArchivosDeCarpeta -Carpeta $Carpeta -Extensiones @('.php') -Max $Max `
        -Fuera @('vendor', 'node_modules', '.git', '.idea', '.vscode', 'storage', 'var', 'cache', 'logs', 'log')
}

function Test-PhpLineaComentada {
    <#
        Si la linea de -Texto en la que cae -Indice es un comentario: empieza por
        //, #, * (dentro de un /** ... */) o /*. Lo comentado no es lo que usa el
        proyecto: un "//return new PDO('sqlsrv:...')" junto al "dblib:" de verdad
        hacia creer a la 83 que conectaba con sqlsrv.
    #>
    param([Parameter(Mandatory=$true)][AllowEmptyString()][string]$Texto, [Parameter(Mandatory=$true)][int]$Indice)
    $inicio = if ($Indice -le 0) { 0 } else { $Texto.LastIndexOf("`n", $Indice - 1) + 1 }
    return ($Texto.Substring($inicio, $Indice - $inicio) -match '^\s*(//|#|\*|/\*)')
}

function Get-PhpDblibDelCodigo {
    <#
        Las conexiones a SQL Server con 'dblib:' (FreeTDS, la de Linux) del
        codigo del proyecto, sin las comentadas. En PHP para Windows no hay
        pdo_dblib (ni en 7.4 ni en 8.x: comprobado), y ahi se conecta con
        'sqlsrv:' (pdo_sqlsrv). De cada una: Archivo, Linea, ConPuerto (lleva
        host:puerto, que en sqlsrv va con coma: server=host,puerto) y Comentada
        (la linea con 'sqlsrv:' comentada que tenga a 3 lineas como mucho: la
        que usar en Windows, que muchos proyectos ya traen).
    #>
    param([Parameter(Mandatory=$true)][string]$Carpeta, [int]$Max = 5000)
    $raiz = $Carpeta.TrimEnd('\')
    $r = @()
    foreach ($f in @(Get-PhpArchivosDelProyecto -Carpeta $Carpeta -Max $Max)) {
        $lineas = try { @([IO.File]::ReadAllLines($f)) } catch { @() }
        for ($i = 0; $i -lt $lineas.Count; $i++) {
            if ($lineas[$i] -notmatch '[''"]dblib:' -or $lineas[$i] -match '^\s*(//|#|\*|/\*)') { continue }
            $comentada = $null
            for ($j = [Math]::Max(0, $i - 3); $j -le [Math]::Min($lineas.Count - 1, $i + 3); $j++) {
                if ($j -ne $i -and $lineas[$j] -match '^\s*(//|#|\*|/\*)' -and $lineas[$j] -match '[''"]sqlsrv:') { $comentada = $j + 1; break }
            }
            $rel = $f.Substring($raiz.Length + 1)
            $r += [PSCustomObject]@{
                Archivo   = $rel
                Linea     = $i + 1
                ConPuerto = ($lineas[$i] -match 'dblib:host=[^;''"]*:')
                Comentada = $(if ($comentada) { "$($rel):$comentada" })
            }
        }
    }
    return $r
}

function Get-PhpExtensionesDelCodigo {
    <#
        Las extensiones que usa el propio proyecto aunque no lo declare en su
        composer.json: las de sus conexiones (el DSN de PDO: 'pgsql:',
        'sqlsrv:'...), Phalcon (use Phalcon\...) y las de algunas funciones y
        clases que solo existen con su extension (imagecreate: gd; new
        SoapClient: soap...). Y la base de sus .env (DB_CONNECTION=pgsql en
        Laravel, DATABASE_URL=postgresql://... en Symfony). Devuelve, por
        extension, donde se vio la primera vez: Nombre, Archivo (relativo a
        -Carpeta) y Linea.
    #>
    param([Parameter(Mandatory=$true)][string]$Carpeta, [int]$Max = 5000)
    $pistas = @(
        @{ E = 'pdo_pgsql';  P = '[''"]pgsql:' }
        @{ E = 'pdo_sqlsrv'; P = '[''"]sqlsrv:' }
        @{ E = 'pdo_mysql';  P = '[''"]mysql:' }
        @{ E = 'pdo_sqlite'; P = '[''"]sqlite:' }
        @{ E = 'pdo_odbc';   P = '[''"]odbc:' }
        @{ E = 'pgsql';      P = '\bpg_p?connect\s*\(' }
        @{ E = 'sqlsrv';     P = '\bsqlsrv_connect\s*\(' }
        @{ E = 'mysqli';     P = '\bmysqli_connect\s*\(|\bnew\s+\\?mysqli\b' }
        @{ E = 'phalcon';    P = '\bPhalcon\\\w' }
        @{ E = 'gd';         P = '\bimagecreate\w*\s*\(' }
        @{ E = 'intl';       P = '\bnew\s+\\?(NumberFormatter|IntlDateFormatter|Collator)\b' }
        @{ E = 'soap';       P = '\bnew\s+\\?Soap(Client|Server)\b' }
        @{ E = 'ldap';       P = '\bldap_connect\s*\(' }
        @{ E = 'zip';        P = '\bnew\s+\\?ZipArchive\b' }
        @{ E = 'curl';       P = '\bcurl_init\s*\(' }
        @{ E = 'mbstring';   P = '\bmb_(strlen|substr|strtoupper|strtolower|convert_encoding|str_pad)\s*\(' }
        @{ E = 'bcmath';     P = '\bbc(add|sub|mul|div|mod|pow|sqrt|comp)\s*\(' }
        @{ E = 'sodium';     P = '\bsodium_\w+\s*\(' }
        @{ E = 'exif';       P = '\bexif_read_data\s*\(' }
        @{ E = 'xsl';        P = '\bnew\s+\\?XSLTProcessor\b' }
        @{ E = 'ftp';        P = '\bftp_(ssl_)?connect\s*\(' }
        @{ E = 'fileinfo';   P = '\bfinfo_open\s*\(|\bnew\s+\\?finfo\b' }
    )
    $raiz = $Carpeta.TrimEnd('\')
    $vistas = [ordered]@{}
    # Cada archivo se lee una vez y cada pista se busca en el texto entero (la
    # linea solo se cuenta si aparece): linea a linea, en un proyecto grande, eran
    # millones de comprobaciones.
    foreach ($f in @(Get-PhpArchivosDelProyecto -Carpeta $Carpeta -Max $Max)) {
        $texto = try { [IO.File]::ReadAllText($f) } catch { '' }
        if (-not $texto) { continue }
        foreach ($p in $pistas) {
            if ($vistas.Contains($p.E)) { continue }
            # La primera que no este comentada (Test-PhpLineaComentada).
            $m = [regex]::Match($texto, $p.P, 'IgnoreCase')
            while ($m.Success -and (Test-PhpLineaComentada -Texto $texto -Indice $m.Index)) { $m = $m.NextMatch() }
            if ($m.Success) {
                $linea = [regex]::Matches($texto.Substring(0, $m.Index), "`n").Count + 1
                $vistas[$p.E] = [PSCustomObject]@{ Nombre = $p.E; Archivo = $f.Substring($raiz.Length + 1); Linea = $linea }
            }
        }
        if ($vistas.Count -eq $pistas.Count) { break }
    }
    # La base de sus .env: Laravel la dice en DB_CONNECTION, Symfony en el
    # esquema de DATABASE_URL.
    $esquemas = @{ pgsql = 'pdo_pgsql'; postgres = 'pdo_pgsql'; postgresql = 'pdo_pgsql'; mysql = 'pdo_mysql'; mariadb = 'pdo_mysql'; sqlite = 'pdo_sqlite'; sqlsrv = 'pdo_sqlsrv'; mssql = 'pdo_sqlsrv' }
    foreach ($nombreEnv in @('.env', '.env.local', '.env.example', '.env.dist')) {
        $ruta = Join-Path $Carpeta $nombreEnv
        if (-not (Test-Path -LiteralPath $ruta -PathType Leaf)) { continue }
        $lineas = @([IO.File]::ReadAllLines($ruta))
        for ($i = 0; $i -lt $lineas.Count; $i++) {
            $m = [regex]::Match($lineas[$i], '^\s*(?:DB_CONNECTION|DATABASE_URL)\s*=\s*["'']?([a-z]+)', 'IgnoreCase')
            if (-not $m.Success) { continue }
            $e = $esquemas[$m.Groups[1].Value.ToLowerInvariant()]
            if ($e -and -not $vistas.Contains($e)) { $vistas[$e] = [PSCustomObject]@{ Nombre = $e; Archivo = $nombreEnv; Linea = $i + 1 } }
        }
    }
    return @($vistas.Values)
}

# Lo que dice que un codigo es de Phalcon 5 o de antes (4; o 3, que no esta en
# PECL: la 4 es lo mas cerca). En la 5 se movieron Phalcon\Di a Phalcon\Di\Di,
# Phalcon\Loader a Phalcon\Autoload\Loader (y su registerNamespaces paso a ser
# setNamespaces), y Version, Text, Escaper y Crypt a Phalcon\Support\,
# Phalcon\Html\ y Phalcon\Encryption\. Sin distinguir mayusculas, como PHP con
# los nombres de clase: \Phalcon\DI::getDefault() es Phalcon\Di.
$PhpPhalconPistas = @(
    @{ Mayor = 5; P = '\bPhalcon\\Di\\Di\b' }
    @{ Mayor = 5; P = '\bPhalcon\\Autoload\\Loader\b' }
    @{ Mayor = 5; P = '\bPhalcon\\(Support|Encryption)\\' }
    @{ Mayor = 5; P = '\bPhalcon\\Html\\Escaper\b' }
    @{ Mayor = 5; P = '->setNamespaces(?=\s*\()' }
    @{ Mayor = 4; P = '\bPhalcon\\Di(?=\s*(::|;|\())' }
    @{ Mayor = 4; P = '\bPhalcon\\(Loader|Version|Text|Escaper|Crypt)\b(?!\\)' }
    @{ Mayor = 4; P = '->registerNamespaces(?=\s*\()' }
)

function Get-PhpPhalconQuePide {
    <#
        Que Phalcon necesita un proyecto: 4 (que solo existe para PHP 7.x) o 5
        (PHP 8.0 en adelante). Por su codigo ($PhpPhalconPistas, sin contar las
        lineas comentadas) y por lo que piden su composer.json y su
        composer.lock ("ext-phalcon"). Manda el codigo: es lo que falla al
        ejecutarse. Sin pistas en el codigo, lo que acepten todas las
        restricciones, si es solo una de las dos.

        Devuelve Mayor (4, 5 o $null), Pistas ("Module.php:51
        \Phalcon\DI::", la primera de cada una), Restricciones (Paquete y
        Restriccion de ext-phalcon) y Conflicto (por que no se puede decidir, o
        que dependencia no acepta la que pide el codigo).
    #>
    param([Parameter(Mandatory=$true)][string]$Carpeta, [int]$Max = 5000)
    $raiz = $Carpeta.TrimEnd('\')
    $vistas = [ordered]@{}
    foreach ($f in @(Get-PhpArchivosDelProyecto -Carpeta $Carpeta -Max $Max)) {
        $lineas = try { @([IO.File]::ReadAllLines($f)) } catch { @() }
        for ($i = 0; $i -lt $lineas.Count; $i++) {
            # Lo comentado no cuenta: un "// $di = \Phalcon\DI::getDefault();" de antes
            # no hace de Phalcon 4 a un proyecto que ya es de la 5.
            if ($lineas[$i] -match '^\s*(//|#|\*|/\*)') { continue }
            foreach ($p in $PhpPhalconPistas) {
                # Las claves, como texto: con un numero, [ordered] busca por posicion.
                if ($vistas.Contains("$($p.Mayor)")) { continue }
                $m = [regex]::Match($lineas[$i], $p.P, 'IgnoreCase')
                if ($m.Success) { $vistas["$($p.Mayor)"] = "$($f.Substring($raiz.Length + 1)):$($i + 1) $($m.Value.Trim())" }
            }
        }
        if ($vistas.Count -eq 2) { break }
    }
    $restricciones = @()
    $cj = Join-Path $Carpeta 'composer.json'
    if (Test-Path -LiteralPath $cj -PathType Leaf) {
        $o = ConvertFrom-PhpJson -Texto ([IO.File]::ReadAllText($cj)) -ComoObjeto
        foreach ($s in @('require', 'require-dev')) {
            if ($o -and $o.$s -and $o.$s.PSObject.Properties['ext-phalcon']) { $restricciones += [PSCustomObject]@{ Paquete = 'composer.json'; Restriccion = "$($o.$s.'ext-phalcon')" } }
        }
    }
    $lock = Join-Path $Carpeta 'composer.lock'
    if (Test-Path -LiteralPath $lock -PathType Leaf) {
        $req = Get-ComposerLockRequisitos -Json ([IO.File]::ReadAllText($lock))
        if ($req) { $restricciones += @($req.Extensiones | Where-Object { $_.Nombre -eq 'phalcon' -and $_.Restriccion } | ForEach-Object { [PSCustomObject]@{ Paquete = $_.Paquete; Restriccion = $_.Restriccion } }) }
    }
    # Una de cada: la ultima 4 y una 5 cualquiera.
    $acepta = { param($r, $mayor) Test-PhpVersionSatisface -Version $(if ($mayor -eq 4) { '4.1.2' } else { '5.9.3' }) -Restriccion $r.Restriccion }

    $res = [ordered]@{ Mayor = $null; Pistas = @(); Restricciones = $restricciones; Conflicto = $null }
    if ($vistas.Count -eq 2) {
        $res.Conflicto = "su codigo tiene cosas de Phalcon 4 ($($vistas['4'])) y de Phalcon 5 ($($vistas['5']))"
        return [PSCustomObject]$res
    }
    if ($vistas.Count -eq 1) {
        $res.Mayor = [int]@($vistas.Keys)[0]
        $res.Pistas = @($vistas.Values)
        $no = @($restricciones | Where-Object { -not (& $acepta $_ $res.Mayor) })
        if ($no.Count) { $res.Conflicto = "su codigo es de Phalcon $($res.Mayor), y $(($no | ForEach-Object { "$($_.Paquete) pide ext-phalcon '$($_.Restriccion)'" }) -join '; ')" }
        return [PSCustomObject]$res
    }
    $valen = @(4, 5 | Where-Object { $mayor = $_; -not @($restricciones | Where-Object { -not (& $acepta $_ $mayor) }).Count })
    if ($restricciones.Count -and $valen.Count -eq 1) {
        $res.Mayor = $valen[0]
        $res.Pistas = @($restricciones | ForEach-Object { "$($_.Paquete) pide ext-phalcon '$($_.Restriccion)'" })
    }
    return [PSCustomObject]$res
}

function Get-PhpProyectoNecesita {
    <#
        Todo lo que necesita un proyecto de PHP, cada cosa con su porque: las
        extensiones de su composer.json (las suyas), las de su composer.lock (las
        de sus dependencias) y las que se ven en su codigo y en sus .env; y la
        version de PHP que acepta cada dependencia. Devuelve Extensiones (Nombre
        y Motivos: "composer.json", "mpdf/mpdf (composer.lock)", "Module.php:62"),
        PhpDependencias (Paquete, Restriccion), Phalcon (si necesita Phalcon: cual,
        Get-PhpPhalconQuePide), Dblib (sus conexiones 'dblib:', que en Windows
        son 'sqlsrv:': Get-PhpDblibDelCodigo; cuentan como pdo_sqlsrv) y Error
        (si el composer.json o el composer.lock no se pueden leer).
    #>
    param([Parameter(Mandatory=$true)][string]$Carpeta)
    $r = [ordered]@{ Extensiones = @(); PhpDependencias = @(); Phalcon = $null; Dblib = @(); Error = $null }
    $motivos = [ordered]@{}
    $poner = { param($n, $m) if (-not $motivos.Contains($n)) { $motivos[$n] = @() }; if ($motivos[$n] -notcontains $m) { $motivos[$n] += $m } }

    $cj = Join-Path $Carpeta 'composer.json'
    if (Test-Path -LiteralPath $cj -PathType Leaf) {
        $texto = [IO.File]::ReadAllText($cj)
        # Si se puede leer, aparte: Get-ComposerRequiredExtensions devuelve una
        # lista vacia si no pide ninguna, y al salir de la funcion eso llega como
        # $null, igual que un JSON roto. La 83 decia "no se pudo leer" de todo
        # composer.json sin ext-*.
        if ($null -eq (ConvertFrom-PhpJson -Texto $texto)) { $r.Error = 'El composer.json no se pudo leer (no es JSON valido).'; return [PSCustomObject]$r }
        foreach ($e in @(Get-ComposerRequiredExtensions -Json $texto)) { & $poner $e 'composer.json' }
    }
    $lock = Join-Path $Carpeta 'composer.lock'
    if (Test-Path -LiteralPath $lock -PathType Leaf) {
        $req = Get-ComposerLockRequisitos -Json ([IO.File]::ReadAllText($lock))
        if ($null -eq $req) { $r.Error = 'El composer.lock no se pudo leer (no es JSON valido).'; return [PSCustomObject]$r }
        foreach ($e in $req.Extensiones) { & $poner $e.Nombre "$($e.Paquete) (composer.lock)" }
        $r.PhpDependencias = @($req.Php)
    }
    foreach ($e in @(Get-PhpExtensionesDelCodigo -Carpeta $Carpeta)) { & $poner $e.Nombre "$($e.Archivo):$($e.Linea)" }
    $r.Dblib = @(Get-PhpDblibDelCodigo -Carpeta $Carpeta)
    foreach ($d in $r.Dblib) { & $poner 'pdo_sqlsrv' "$($d.Archivo):$($d.Linea) (dblib:)" }

    $r.Extensiones = @($motivos.Keys | ForEach-Object { [PSCustomObject]@{ Nombre = $_; Motivos = @($motivos[$_]) } })
    if ($motivos.Contains('phalcon')) { $r.Phalcon = Get-PhpPhalconQuePide -Carpeta $Carpeta }
    return [PSCustomObject]$r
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

function Add-KitNodeAlPath {
    <#
        Pone una Node del kit al principio del PATH de este proceso, y con eso en
        el de todo lo que lance. Los scripts de un proyecto PHP llaman a npm y
        npx (el "composer run dev" de Laravel lanza "npm run dev", Vite) y, sin
        Node en el PATH, fallan con un "npm no se reconoce". Lo usan el shell de
        PHP (81), la consola del framework (86) y los scripts de Composer (87).
        Pone tambien la CA de la empresa para npm, como el shell de Node.

        Si ya hay un node.exe en el PATH no toca nada: manda el que tenga puesto
        el usuario. Cual del kit: Select-KitNode (la que pide -Proyecto, o la mas
        alta). Cuenta en una linea lo que hizo y devuelve la carpeta, o $null.
    #>
    param([string]$Proyecto)

    foreach ($entrada in @("$env:Path" -split ';')) {
        $e = $entrada.Trim().Trim('"')
        if (-not $e) { continue }
        # Una entrada con caracteres raros no puede tener node.exe: se salta.
        try { if ([IO.File]::Exists([IO.Path]::Combine($e, 'node.exe'))) { return $null } } catch { }
    }

    $n = Select-KitNode -Proyecto $Proyecto
    if (-not $n) {
        if ($Proyecto -and (Test-Path -LiteralPath (Join-Path $Proyecto 'package.json'))) {
            Write-Host "El proyecto tiene package.json y no hay Node: si un script llama a npm o npx, fallara." -ForegroundColor Yellow
            Write-Host "  Instalala:  .\bin\setup\Setup-NodeEnv.bat" -ForegroundColor Gray
        }
        return $null
    }

    $env:Path = $n.Carpeta + ';' + $env:Path
    if (-not $env:NODE_EXTRA_CA_CERTS -and (Test-Path -LiteralPath $CorpCaPem)) { $env:NODE_EXTRA_CA_CERTS = $CorpCaPem }

    if ($n.Cumple) {
        Write-Host "Node del kit en el PATH: node-$($n.Mayor) (para npm y npx)." -ForegroundColor DarkGray
    }
    else {
        $p = $n.Pista
        $falta = if ($p.Tipo -eq 'mayor') { "y esa no esta" } else { "y ninguna del kit encaja" }
        $mayor = if ($p.Tipo -eq 'mayor') { $p.Valor } else { '<mayor>' }
        Write-Host "Node del kit en el PATH: node-$($n.Mayor); $($p.Fuente) pide Node '$($p.Valor)' $falta." -ForegroundColor Yellow
        Write-Host "  Instalala:  .\bin\setup\Setup-NodeEnv.bat -NodeVersion $mayor" -ForegroundColor Gray
    }
    return $n.Carpeta
}

function Get-PhpNombreDeProyecto {
    <#
        Un nombre para lo que el kit guarda de un proyecto fuera de el (la cache
        del estilo, el informe de cobertura): <carpeta>-<8 hex>. El nombre de la
        carpeta, para reconocerlo; el hash de su ruta completa (sin distinguir
        mayusculas ni la barra final), para que dos proyectos que se llaman igual
        no se pisen.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    $ruta = $Proyecto.TrimEnd('\', '/')
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $bytes = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($ruta.ToLowerInvariant())) }
    finally { $sha.Dispose() }
    $hash = -join ($bytes[0..3] | ForEach-Object { $_.ToString('x2') })
    $nombre = (Split-Path -Leaf $ruta) -replace '[^A-Za-z0-9._-]', '_'
    return "$nombre-$hash"
}