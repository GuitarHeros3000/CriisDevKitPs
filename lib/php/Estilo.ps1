#Requires -Version 5.1
<#
    PHP: el estilo del codigo (PHP-CS-Fixer, Pint o PHPCS, opcion 91).

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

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
# La cache de PHP-CS-Fixer con la configuracion del kit: que archivos ya estaban
# bien, para no volver a mirarlos mientras no cambien. Una por proyecto, aqui y
# no en el proyecto.
$PhpEstiloCache     = Join-Path $env:LOCALAPPDATA 'CriisDevKit\estilo-cache'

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

function Get-PhpEstiloCacheArchivo {
    <#
        El archivo de cache de PHP-CS-Fixer de un proyecto, en -Base:
        <carpeta>-<8 hex>.cache. El nombre de la carpeta, para reconocerlo; el
        hash de su ruta completa (sin distinguir mayusculas), para que dos
        proyectos que se llaman igual no compartan cache.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [string]$Base = $PhpEstiloCache)
    $ruta = $Proyecto.TrimEnd('\', '/')
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $bytes = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($ruta.ToLowerInvariant())) }
    finally { $sha.Dispose() }
    $hash = -join ($bytes[0..3] | ForEach-Object { $_.ToString('x2') })
    $nombre = (Split-Path -Leaf $ruta) -replace '[^A-Za-z0-9._-]', '_'
    return (Join-Path $Base "$nombre-$hash.cache")
}

function Get-PhpCsFixerConfigTexto {
    <#
        La configuracion de PHP-CS-Fixer que pone el kit cuando el proyecto no
        trae la suya: PSR-12, con el salto de linea del proyecto, y solo
        -Carpetas y -Archivos (rutas absolutas). Se escribe FUERA del proyecto:
        sin configuracion, PHP-CS-Fixer 3.9x ofrece crear una y, sin nadie que
        conteste, la crea EN el proyecto junto con un .gitignore.

        Con -Cache, su cache va en ese archivo (Get-PhpEstiloCacheArchivo, fuera
        del proyecto): la segunda vez solo mira lo que cambio. Es segura tambien
        al revisar (--dry-run): de un archivo con algo que arreglar apunta como
        quedaria arreglado, no como esta, asi que se vuelve a mirar. Y se
        invalida sola si cambian las reglas, el salto de linea, PHP o
        PHP-CS-Fixer. Sin -Cache, sin cache.
    #>
    param(
        [AllowEmptyCollection()][string[]]$Carpetas = @(),
        [AllowEmptyCollection()][string[]]$Archivos = @(),
        [string]$FinDeLinea = "`n",
        [string]$Cache
    )
    $lit = { param($s) "'" + (("$s" -replace '\\', '/') -replace "'", "\'") + "'" }
    $finder = 'PhpCsFixer\Finder::create()'
    if (@($Carpetas).Count) { $finder += '->in([' + ((@($Carpetas) | ForEach-Object { & $lit $_ }) -join ', ') + '])' }
    if (@($Archivos).Count) { $finder += '->append([' + ((@($Archivos) | ForEach-Object { & $lit $_ }) -join ', ') + '])' }
    $fin = if ($FinDeLinea -eq "`r`n") { '"\r\n"' } else { '"\n"' }
    $cacheLineas = if ($Cache) { @('    ->setUsingCache(true)', "    ->setCacheFile($(& $lit $Cache))") } else { @('    ->setUsingCache(false)') }
    $lineas = @(
        '<?php'
        '// Generado por CriisDevKit (Start-PhpStyle) para un proyecto sin configuracion propia.'
        'return (new PhpCsFixer\Config())'
        "    ->setRules(['@PSR12' => true])"
    ) + $cacheLineas + @(
        "    ->setLineEnding($fin)"
        "    ->setFinder($finder);"
    )
    return ($lineas -join "`r`n") + "`r`n"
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
