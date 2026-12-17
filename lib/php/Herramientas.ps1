#Requires -Version 5.1
<#
    PHP: las herramientas que baja el kit cuando el proyecto no trae la suya
    (PHPStan, PHP-CS-Fixer) y lo que comparten el analisis y el estilo.

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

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
    $o = ConvertFrom-PhpJson -Texto $Json -ComoObjeto; if ($null -eq $o) { return $null }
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
