#Requires -Version 5.1
<#
    PHP: el analisis estatico (PHPStan o Psalm, opcion 90).

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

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
    $o = ConvertFrom-PhpJson -Texto $Json -ComoObjeto; if ($null -eq $o) { return @() }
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
    if ($json) { $o = ConvertFrom-PhpJson -Texto $json -ComoObjeto; if ($o -and $o.require) { $usaPaquetes = [bool]@($o.require.PSObject.Properties | Where-Object { $_.Name -like '*/*' }).Count } }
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
    $o = ConvertFrom-PhpJson -Texto "$Salida".Substring($i) -ComoObjeto; if ($null -eq $o) { return [PSCustomObject]@{ Leido = $false; Errores = @(); Generales = @() } }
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
    $o = ConvertFrom-PhpJson -Texto "$Salida".Substring($i) -ComoObjeto; if ($null -eq $o) { return [PSCustomObject]@{ Leido = $false; Errores = @(); Generales = @() } }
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
