#Requires -Version 5.1
<#
    PHP: instalar las dependencias de un proyecto con una COPIA de paquetes (82,
    -Copia): la carpeta vendor de otro equipo o de otro proyecto, para cuando los
    repositorios privados del proyecto (un Nexus, un GitLab) no responden o ya no
    existen, y lo que solo estaba alli (el framework de la casa) no se puede bajar.

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).

    De la copia sale SOLO lo que no esta en Packagist (lo de la casa): lo publico
    se baja de Packagist, al dia. Probado: las versiones viejas de una copia
    traen avisos de seguridad y el Composer de ahora se niega a instalarlas, y
    alguna (mpdf 8.0) ya no va con el PHP de ahora. A Packagist se le pregunta
    por cada nombre; si no responde, sale de la copia todo lo que tenga (sin
    red, los avisos no se pueden mirar y se instala igual).

    El composer.json del proyecto NO se toca: Composer lee uno temporal
    ($ComposerCopiaJson, junto al del proyecto, por la variable COMPOSER) que se
    borra al terminar, con su .lock. En el temporal:
      - un repositorio "path" por cada paquete que sale de la copia, con su
        version (options.versions) y copiado, no enlazado (symlink false): el
        vendor que queda no depende de la copia. Salen de la copia los que pide
        el proyecto, si encajan con lo que pide, y los que esos necesitan;
      - ninguno de los repositorios de fuera (composer, vcs...) y Packagist
        encendido aunque el proyecto lo apagara;
      - el que se pidio usar aunque no encaje (-Forzar) se pide en esa version
        exacta: Composer instala la de la copia y el vendor dice cual es.

    Los JSON, con el lector del kit (lib\php\Json.ps1).
#>

function Resolve-ComposerCopia {
    <#
        La carpeta vendor de una copia de paquetes: -Path es la propia vendor o la
        carpeta que la tiene (el proyecto de otro). Se reconoce por su
        composer\installed.json, que es lo que dice que hay dentro. $null si no lo es.
    #>
    param([AllowEmptyString()][string]$Path)
    $p = "$Path".Trim().Trim('"').Trim()
    if (-not $p) { return $null }
    foreach ($c in @($p, (Join-Path $p 'vendor'))) {
        if (Test-Path -LiteralPath (Join-Path $c 'composer\installed.json') -PathType Leaf) {
            return (Resolve-Path -LiteralPath $c).ProviderPath.TrimEnd('\')
        }
    }
    return $null
}

function Get-ComposerCopiaPaquetes {
    <#
        Los paquetes de una copia (-Vendor, una carpeta vendor), de su
        composer\installed.json: el de Composer 2 ({"packages": [...]}, con la
        carpeta de cada uno en install-path) o el de Composer 1 (una lista; la
        carpeta es vendor\<nombre>). Nombre, Version, Carpeta, Requiere (los
        paquetes que pide, en minusculas -> restriccion; sin php ni ext-*) y
        Usable ($false si su carpeta no tiene composer.json: Composer no lo podria
        leer). Los metapaquetes, que no tienen carpeta, no salen. Lista vacia si
        no se puede leer.
    #>
    param([Parameter(Mandatory=$true)][string]$Vendor)
    $f = Join-Path $Vendor 'composer\installed.json'
    if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { return @() }
    $j = ConvertFrom-PhpJson -Texto ([IO.File]::ReadAllText($f))
    $uno = $j -is [array]
    $lista = if ($uno) { $j } elseif ($j -is [System.Collections.IDictionary] -and $j['packages'] -is [array]) { $j['packages'] } else { @() }
    $r = @()
    foreach ($p in $lista) {
        if ($p -isnot [System.Collections.IDictionary] -or -not "$($p['name'])" -or "$($p['type'])" -eq 'metapackage') { continue }
        $rel = if (-not $uno -and $p['install-path']) { "$($p['install-path'])" } else { "../$($p['name'])" }
        $carpeta = [IO.Path]::GetFullPath((Join-Path (Join-Path $Vendor 'composer') $rel)).TrimEnd('\')
        $req = @{}
        if ($p['require'] -is [System.Collections.IDictionary]) {
            foreach ($k in @($p['require'].Keys)) { if ($k -like '*/*') { $req[$k.ToLowerInvariant()] = "$($p['require'][$k])" } }
        }
        $r += [PSCustomObject]@{
            Nombre   = "$($p['name'])"
            Version  = "$($p['version'])"
            Carpeta  = $carpeta
            Requiere = $req
            Usable   = Test-Path -LiteralPath (Join-Path $carpeta 'composer.json') -PathType Leaf
        }
    }
    return $r
}

function Test-ComposerCopiaEncaja {
    <#
        Si la version de un paquete de la copia cumple lo que pide el proyecto.
        Como Test-PhpVersionSatisface (lo que no sabe leer, dev-main o @dev, le
        vale: lo dira Composer), pero una version suelta (v6.8.0) es exactamente
        esa, como en Composer, y no "no se"; y "|" es O, como "||".
    #>
    param([AllowEmptyString()][string]$Version, [AllowEmptyString()][string]$Restriccion)
    $grupos = @("$Restriccion" -replace '(?<!\|)\|(?!\|)', '||' -split '\|\|' | ForEach-Object {
        @($_ -split '[\s,]+' | Where-Object { $_ } | ForEach-Object { if ($_ -match '^v?\d+(\.\d+){0,2}$') { '=' + $_.TrimStart('v') } else { $_ } }) -join ' '
    } | Where-Object { $_ })
    if (-not $grupos.Count -or -not "$Version") { return $true }
    return (Test-PhpVersionSatisface -Version $Version -Restriccion ($grupos -join ' || '))
}

function Test-ComposerEnPackagist {
    <#
        Si un paquete esta en Packagist: $true (su p2/<nombre>.json existe), $false
        (404: no esta, es de un repositorio privado) o $null si no se pudo
        preguntar (sin red, el proxy...). Con HEAD: no se baja nada.
    #>
    param([Parameter(Mandatory=$true)][string]$Nombre, [int]$TimeoutSec = 15)
    $params = New-ComposerPeticionPackagist -Nombre $Nombre -TimeoutSec $TimeoutSec
    try { Invoke-WebRequest @params | Out-Null; return $true }
    catch { return (ConvertFrom-ComposerRespuestaPackagist -Fallo $_) }
}

function New-ComposerPeticionPackagist {
    <# Los parametros de Invoke-WebRequest para preguntar a Packagist por -Nombre: HEAD a su p2/<nombre>.json, con el espejo y el proxy del kit. #>
    param([Parameter(Mandatory=$true)][string]$Nombre, [int]$TimeoutSec = 15)
    $uri = Resolve-KitUrl -Uri ('{0}/p2/{1}.json' -f $ComposerPackagistUrl, $Nombre.ToLowerInvariant()) -Quiet
    $params = @{ Uri = $uri; Method = 'Head'; UseBasicParsing = $true; TimeoutSec = $TimeoutSec }
    Add-ProxyToRequest -Params $params -Uri ([Uri]$uri)
    return $params
}

function ConvertFrom-ComposerRespuestaPackagist {
    <# De un error al preguntar a Packagist: $false si fue un 404 (no esta: es de un repositorio privado), $null si no se pudo preguntar. #>
    param($Fallo)
    $resp = $Fallo.Exception.Response
    if ($resp -and [int]$resp.StatusCode -eq 404) { return $false }
    return $null
}

function Test-ComposerEnPackagistVarios {
    <#
        Test-ComposerEnPackagist de varios paquetes a la vez (Invoke-ParallelProbes):
        nombre (en minusculas) -> $true, $false o $null. Una por una, una copia
        de decenas de paquetes eran decenas de esperas seguidas. -Probar, para
        probarlo sin red.
    #>
    param(
        [AllowEmptyCollection()][string[]]$Nombres = @(),
        [int]$TimeoutSec = 15,
        [scriptblock]$Probar = { param($Peticiones) Invoke-ParallelProbes -Peticiones $Peticiones }
    )
    $r = @{}
    $unicos = @($Nombres | Where-Object { $_ } | ForEach-Object { $_.ToLowerInvariant() } | Select-Object -Unique)
    if (-not $unicos.Count) { return $r }
    $peticiones = @($unicos | ForEach-Object { [PSCustomObject]@{ Name = $_; Params = (New-ComposerPeticionPackagist -Nombre $_ -TimeoutSec $TimeoutSec) } })
    foreach ($x in @(& $Probar $peticiones)) {
        $r[$x.Name] = if ($x.Ok) { $true } else { ConvertFrom-ComposerRespuestaPackagist -Fallo $x.Error }
    }
    return $r
}

function Split-ComposerCopiaRepositorios {
    <#
        Los repositorios de un composer.json (-Composer, ya leido con
        ConvertFrom-PhpJson), en lo que se queda con la copia (Quedan:
        los de una carpeta, path y artifact, y los package escritos en el propio
        composer.json) y lo que no: Quitados (la URL de cada uno de fuera:
        composer, vcs, git...) y PackagistApagado ("packagist": false o
        "packagist.org": false, en lista o en objeto). Packagist mismo, si esta
        escrito, ni se queda ni se dice: va encendido igual.
    #>
    param([Parameter(Mandatory=$true)]$Composer)
    # Remotos: los de fuera, tal cual (para dejar los que responden, -Vivos).
    $r = [PSCustomObject]@{ Quedan = @(); Quitados = @(); Remotos = @(); PackagistApagado = $false }
    $repos = $Composer['repositories']
    $elementos = @()
    if ($repos -is [System.Collections.IDictionary]) {
        foreach ($k in @($repos.Keys)) {
            if ($repos[$k] -is [bool]) {
                if (-not $repos[$k] -and $k -in @('packagist', 'packagist.org')) { $r.PackagistApagado = $true }
                continue
            }
            $elementos += , $repos[$k]
        }
    }
    elseif ($repos -is [array]) { $elementos = $repos }
    foreach ($e in $elementos) {
        if ($e -isnot [System.Collections.IDictionary]) { continue }
        $claves = @($e.Keys)
        if ($claves.Count -eq 1 -and $claves[0] -in @('packagist', 'packagist.org') -and $e[$claves[0]] -eq $false) { $r.PackagistApagado = $true; continue }
        $tipo = "$($e['type'])"
        if ($tipo -in @('path', 'artifact', 'package')) { $r.Quedan += , $e; continue }
        $url = "$($e['url'])"
        if ($url -match '^(https?://)?(repo\.)?packagist\.org(/|$)') { continue }
        $r.Remotos += , $e
        $r.Quitados += $(if ($url) { $url } else { "($tipo)" })
    }
    return $r
}

function Test-ComposerMismaUrl {
    <# Si -Url es una de -Lista: sin la barra final y sin mirar mayusculas. #>
    param([AllowEmptyString()][string]$Url, [string[]]$Lista = @())
    foreach ($l in $Lista) { if ("$l".TrimEnd('/') -eq "$Url".TrimEnd('/')) { return $true } }
    return $false
}

function ConvertTo-ComposerJsonSinMuertos {
    <#
        El composer.json temporal sin los repositorios que no responden (-Muertos,
        sus URL): para que Composer no se pare en uno muerto (un GitLab que ya no
        existe) y saque lo suyo de los que si responden. Si con eso no le queda
        ninguno de fuera y el proyecto apagaba Packagist, se enciende: lo publico,
        al menos, se baja. Devuelve Json y PackagistEncendido; $null si -Json no
        se puede leer. Lo demas, igual.
    #>
    param([Parameter(Mandatory=$true)][string]$Json, [string[]]$Muertos = @())
    $j = ConvertFrom-PhpJson -Texto $Json
    if ($j -isnot [System.Collections.IDictionary]) { return $null }
    $repos = $j['repositories']
    $elementos = @()
    if ($repos -is [System.Collections.IDictionary]) { foreach ($k in @($repos.Keys)) { if ($repos[$k] -is [bool]) { $elementos += , @{ $k = $repos[$k] } } else { $elementos += , $repos[$k] } } }
    elseif ($repos -is [array]) { $elementos = $repos }
    $quedan = @(); $apagado = @(); $remotos = 0
    foreach ($e in $elementos) {
        if ($e -isnot [System.Collections.IDictionary]) { $quedan += , $e; continue }
        $claves = @($e.Keys)
        if ($claves.Count -eq 1 -and $claves[0] -in @('packagist', 'packagist.org') -and $e[$claves[0]] -eq $false) { $apagado += , $e; continue }
        if (Test-ComposerMismaUrl -Url "$($e['url'])" -Lista $Muertos) { continue }
        if ("$($e['type'])" -notin @('path', 'artifact', 'package')) { $remotos++ }
        $quedan += , $e
    }
    $encendido = $apagado.Count -and -not $remotos
    if (-not $encendido) { $quedan = @($apagado) + $quedan }
    if ($quedan.Count) { $j['repositories'] = $quedan } else { [void]$j.Remove('repositories') }
    return [PSCustomObject]@{ Json = (New-PhpJsonSerializer).Serialize($j); PackagistEncendido = [bool]$encendido }
}

function Get-ComposerCopiaPlan {
    <#
        Que sale de la copia al instalar un proyecto (-Json, el texto de su
        composer.json) con los paquetes de una o varias copias (-Paquetes, de
        Get-ComposerCopiaPaquetes; los no Usable no cuentan):

          DeLaCopia    los que salen de ella: Nombre, Version, Carpeta, Pide (lo
                       que pide el proyecto; '' si no lo pide el), Por (el de la
                       copia que lo necesita, si no lo pide el proyecto) y Forzada
                       (no encaja y se pide en su version). De cada nombre, la
                       version mas alta que encaje.
          NoEncajan    los que no estan en Packagist y la copia trae en versiones
                       que no encajan (Nombre, Trae, Pide). Con -Forzar, salen de
                       la copia igual (la mas alta, Forzada).
          DePackagist  los que pide el proyecto y se bajan de Packagist (Nombre,
                       Pide, EnLaCopia): no estan en la copia, o estan pero
                       Packagist los tiene, al dia.
          NoForzados   lo de -Forzar que no esta en la copia.
          SinRed       Packagist no respondio: de la copia, todo lo que tenga.
          Quitados, PackagistApagado   ver Split-ComposerCopiaRepositorios.
          Relevante    si la copia tiene algo que no este en Packagist y pida el
                       proyecto (aunque no encaje): sin eso, usarla solo quitaria
                       sus repositorios.

        Lo que necesita uno que sale de la copia (su require) sale tambien de
        ella si no esta en Packagist y encaja con lo que pide ese; si no, de
        Packagist. Lo de -Forzar sale siempre de la copia. -EnPackagist pregunta
        por un nombre ($true, $false o $null = no responde; ver
        Test-ComposerEnPackagist): una vez por nombre, y ni una mas desde que no
        responde. Con -EnPackagistVarios (nombres -> nombre: respuesta; ver
        Test-ComposerEnPackagistVarios), todas las que puede necesitar de golpe y a
        la vez: los de la copia que pide el proyecto y lo que estos necesitan de
        ella. -Respuestas guarda lo preguntado entre llamadas (la 82 hace el plan
        dos veces). -Vivos: los repositorios de fuera que responden (sus URL), que
        se quedan y no salen en Quitados. $null si -Json no se puede leer.
    #>
    param(
        [AllowEmptyString()][string]$Json,
        [object[]]$Paquetes = @(),
        [string[]]$Forzar = @(),
        [scriptblock]$EnPackagist = { param($n) Test-ComposerEnPackagist -Nombre $n },
        [scriptblock]$EnPackagistVarios,
        [hashtable]$Respuestas = @{},
        [string[]]$Vivos = @()
    )
    $j = ConvertFrom-PhpJson -Texto $Json
    if ($j -isnot [System.Collections.IDictionary]) { return $null }

    # Lo que pide el proyecto: los paquetes (vendor/nombre) de require y require-dev.
    $pide = @{}; $orden = @()
    foreach ($sec in 'require', 'require-dev') {
        $s = $j[$sec]
        if ($s -isnot [System.Collections.IDictionary]) { continue }
        foreach ($k in @($s.Keys)) {
            $n = $k.ToLowerInvariant()
            if ($k -like '*/*' -and -not $pide.ContainsKey($n)) { $pide[$n] = "$($s[$k])"; $orden += $n }
        }
    }

    # De la copia, por nombre, de la version mas alta a la mas baja.
    $porNombre = @{}
    foreach ($p in @($Paquetes | Where-Object { $_ -and $_.Usable })) {
        $n = $p.Nombre.ToLowerInvariant()
        if (-not $porNombre.ContainsKey($n)) { $porNombre[$n] = @() }
        $porNombre[$n] += $p
    }
    foreach ($n in @($porNombre.Keys)) {
        $porNombre[$n] = @($porNombre[$n] | Sort-Object -Descending -Property @{ Expression = {
            $v = ConvertTo-PhpVersionParts -Version $_.Version
            if ($v) { '{0:D9}.{1:D9}.{2:D9}' -f $v[0], $v[1], $v[2] } else { '' } } })
    }

    function filaCopia { param($Paquete, [string]$Pedido, [bool]$EsForzada, [string]$NecesitadoPor)
        [PSCustomObject]@{ Nombre = $Paquete.Nombre; Version = $Paquete.Version; Carpeta = $Paquete.Carpeta; Pide = $Pedido; Por = $NecesitadoPor; Forzada = $EsForzada } }

    # Si esta en Packagist: una pregunta por nombre (guardada en -Respuestas), y
    # ninguna mas si no responde (sin red, cada una esperaria su tiempo de espera).
    $sinRed = @{ Ya = $false }
    function estaEnPackagist { param([string]$Nombre)
        if ($sinRed.Ya) { return $null }
        $n = $Nombre.ToLowerInvariant()
        if (-not $Respuestas.ContainsKey($n)) { $Respuestas[$n] = & $EnPackagist $Nombre }
        if ($null -eq $Respuestas[$n]) { $sinRed.Ya = $true }
        return $Respuestas[$n] }

    # De golpe, si se puede: los de la copia que pide el proyecto y, de esos, lo
    # que necesitan de la copia (todo lo que se podria llegar a preguntar).
    if ($EnPackagistVarios) {
        $visto = @{}; $cola = New-Object System.Collections.Queue
        foreach ($n in $orden) { if ($porNombre.ContainsKey($n)) { $cola.Enqueue($n) } }
        while ($cola.Count) {
            $n = $cola.Dequeue()
            if ($visto.ContainsKey($n)) { continue }
            $visto[$n] = $true
            foreach ($p in $porNombre[$n]) { foreach ($dep in @($p.Requiere.Keys)) { if ($porNombre.ContainsKey($dep) -and -not $visto.ContainsKey($dep)) { $cola.Enqueue($dep.ToLowerInvariant()) } } }
        }
        $faltan = @($visto.Keys | Where-Object { -not $Respuestas.ContainsKey($_) })
        if ($faltan.Count) {
            $de = & $EnPackagistVarios $faltan
            foreach ($k in @($de.Keys)) { $Respuestas[$k.ToLowerInvariant()] = $de[$k] }
        }
    }

    $aForzar = @($Forzar | Where-Object { "$_".Trim() } | ForEach-Object { "$_".Trim().ToLowerInvariant() })
    $usados = [ordered]@{}; $origen = @{}
    $noEncajan = @(); $dePackagist = @()
    foreach ($n in $orden) {
        $hay = $porNombre[$n]
        if (-not $hay) { $dePackagist += [PSCustomObject]@{ Nombre = $n; Pide = $pide[$n]; EnLaCopia = $false }; continue }
        $forzado = $aForzar -contains $n
        if (-not $forzado -and (estaEnPackagist $n) -eq $true) { $dePackagist += [PSCustomObject]@{ Nombre = $hay[0].Nombre; Pide = $pide[$n]; EnLaCopia = $true }; continue }
        $vale = @($hay | Where-Object { Test-ComposerCopiaEncaja -Version $_.Version -Restriccion $pide[$n] })[0]
        if ($vale) { $usados[$n] = filaCopia $vale $pide[$n] $false ''; $origen[$n] = $vale }
        elseif ($forzado) { $usados[$n] = filaCopia $hay[0] $pide[$n] $true ''; $origen[$n] = $hay[0] }
        else { $noEncajan += [PSCustomObject]@{ Nombre = $hay[0].Nombre; Trae = (@($hay | ForEach-Object { $_.Version }) -join ', '); Pide = $pide[$n] } }
    }

    # Lo que necesitan los que salen de la copia, y lo que necesitan esos.
    $pendientes = New-Object System.Collections.Queue
    foreach ($n in @($usados.Keys)) { $pendientes.Enqueue($n) }
    while ($pendientes.Count) {
        $de = $origen[$pendientes.Dequeue()]
        foreach ($dep in @($de.Requiere.Keys)) {
            # Lo que pide el proyecto ya se decidio arriba.
            if ($usados.Contains($dep) -or $pide.ContainsKey($dep) -or -not $porNombre.ContainsKey($dep)) { continue }
            if ((estaEnPackagist $dep) -eq $true) { continue }
            $vale = @($porNombre[$dep] | Where-Object { Test-ComposerCopiaEncaja -Version $_.Version -Restriccion $de.Requiere[$dep] })[0]
            if (-not $vale) { continue }
            $usados[$dep] = filaCopia $vale '' $false $de.Nombre
            $origen[$dep] = $vale
            $pendientes.Enqueue($dep)
        }
    }

    $rep = Split-ComposerCopiaRepositorios -Composer $j
    return [PSCustomObject]@{
        DeLaCopia        = @($usados.Values)
        NoEncajan        = $noEncajan
        DePackagist      = $dePackagist
        NoForzados       = @($aForzar | Where-Object { -not $porNombre.ContainsKey($_) })
        SinRed           = [bool]$sinRed.Ya
        Quitados         = @($rep.Quitados | Where-Object { -not (Test-ComposerMismaUrl -Url $_ -Lista $Vivos) })
        PackagistApagado = $rep.PackagistApagado
        Relevante        = [bool](@($usados.Values | Where-Object { $_.Pide }).Count + $noEncajan.Count)
    }
}

function ConvertTo-ComposerJsonConCopia {
    <#
        El composer.json temporal (texto) para instalar -Json con el plan de
        Get-ComposerCopiaPlan: primero un repositorio path por cada paquete de la
        copia (por eso mandan sobre Packagist), luego los repositorios locales que
        ya tenia y los de fuera que responden (-Vivos, sus URL); ni los demas de
        fuera ni el "packagist": false. Lo forzado se pide en la version de la
        copia, en require o require-dev, donde estuviera. Lo demas, igual. $null
        si -Json no se puede leer.
    #>
    param([Parameter(Mandatory=$true)][string]$Json, [Parameter(Mandatory=$true)]$Plan, [string[]]$Vivos = @())
    $j = ConvertFrom-PhpJson -Texto $Json
    if ($j -isnot [System.Collections.IDictionary]) { return $null }
    $repos = @()
    foreach ($p in @($Plan.DeLaCopia)) {
        $repos += , ([ordered]@{ type = 'path'; url = $p.Carpeta.Replace('\', '/'); options = [ordered]@{ symlink = $false; versions = @{ ($p.Nombre) = $p.Version } } })
    }
    $rep = Split-ComposerCopiaRepositorios -Composer $j
    $repos += @($rep.Quedan)
    # Con foreach y no con Where-Object: la tuberia los envuelve (PSObject) y el
    # serializador de .NET no sabe con ellos.
    foreach ($x in @($rep.Remotos)) { if (Test-ComposerMismaUrl -Url "$($x['url'])" -Lista $Vivos) { $repos += , $x } }
    if ($repos.Count) { $j['repositories'] = $repos } else { [void]$j.Remove('repositories') }
    foreach ($p in @($Plan.DeLaCopia | Where-Object { $_.Forzada })) {
        foreach ($sec in 'require', 'require-dev') {
            $s = $j[$sec]
            if ($s -isnot [System.Collections.IDictionary]) { continue }
            foreach ($k in @($s.Keys)) { if ($k -ieq $p.Nombre) { $s[$k] = $p.Version } }
        }
    }
    return (New-PhpJsonSerializer).Serialize($j)
}

function Invoke-ComposerConCopia {
    <#
        Lanza -Comando (lo que llama a Composer en -Proyecto) con el composer.json
        temporal (-Json, el texto) junto al del proyecto y COMPOSER apuntandole.
        Despues lo borra, con el .lock que haya escrito Composer, y deja COMPOSER
        como estaba, aunque Composer falle o se corte.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)][string]$Json,
        [Parameter(Mandatory=$true)][scriptblock]$Comando
    )
    $f = Join-Path $Proyecto $ComposerCopiaJson
    $lock = [IO.Path]::ChangeExtension($f, '.lock')
    $antes = $env:COMPOSER
    [IO.File]::WriteAllText($f, $Json, (New-Object System.Text.UTF8Encoding($false)))
    try {
        $env:COMPOSER = $ComposerCopiaJson
        & $Comando
    }
    finally {
        if ($null -eq $antes) { Remove-Item -LiteralPath Env:\COMPOSER -ErrorAction SilentlyContinue } else { $env:COMPOSER = $antes }
        Remove-Item -LiteralPath $f, $lock -Force -ErrorAction SilentlyContinue
    }
}

function Get-ComposerCopias {
    <# Las copias de paquetes guardadas (82, -Copia): sus carpetas vendor, la ultima que se dio la primera. #>
    param([string]$Archivo = $ComposerCopiasArchivo)
    if (-not (Test-Path -LiteralPath $Archivo -PathType Leaf)) { return @() }
    return @([IO.File]::ReadAllLines($Archivo) | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

function Add-ComposerCopia {
    <# Guarda una copia (su carpeta vendor) la primera; si ya estaba, sube (sin mirar mayusculas). #>
    param([Parameter(Mandatory=$true)][string]$Vendor, [string]$Archivo = $ComposerCopiasArchivo)
    $nueva = $Vendor.TrimEnd('\')
    $resto = @(Get-ComposerCopias -Archivo $Archivo | Where-Object { $_.TrimEnd('\') -ne $nueva })
    $dir = Split-Path -Parent $Archivo
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [IO.File]::WriteAllLines($Archivo, [string[]](@($nueva) + $resto), (New-Object System.Text.UTF8Encoding($false)))
}

function Clear-ComposerCopias {
    <# Olvida las copias guardadas (las carpetas no se tocan). #>
    param([string]$Archivo = $ComposerCopiasArchivo)
    Remove-Item -LiteralPath $Archivo -Force -ErrorAction SilentlyContinue
}

function Get-ComposerRespuestas {
    <#
        Lo que se contesto en la 82 para -Proyecto: Forzar (los paquetes de la
        copia que se usan aunque no encajen, en minusculas) y Vulnerables (si se
        instalan las versiones con avisos de seguridad). La carpeta, sin la barra
        del final y sin distinguir mayusculas.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [string]$Archivo = $ComposerRespuestasArchivo)
    $r = [PSCustomObject]@{ Forzar = @(); Vulnerables = $false }
    if (-not (Test-Path -LiteralPath $Archivo -PathType Leaf)) { return $r }
    $k = $Proyecto.Trim().Trim('"').TrimEnd('\')
    foreach ($l in [IO.File]::ReadAllLines($Archivo)) {
        $c = @($l -split "`t")
        if ($c.Count -ne 3 -or $c[0].TrimEnd('\') -ne $k) { continue }
        if ($c[1] -eq 'forzar' -and $c[2] -like '*/*' -and $r.Forzar -notcontains $c[2]) { $r.Forzar += $c[2] }
        elseif ($c[1] -eq 'vulnerables' -and $c[2] -eq 'si') { $r.Vulnerables = $true }
    }
    return $r
}

function Add-ComposerRespuesta {
    <# Apunta lo que se contesto en la 82 para -Proyecto: un paquete que se usa de la copia aunque no encaje (-Forzar), o que se instalan las versiones con avisos (-Vulnerables). #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [string]$Forzar, [switch]$Vulnerables, [string]$Archivo = $ComposerRespuestasArchivo)
    $k = $Proyecto.Trim().Trim('"').TrimEnd('\')
    $ya = Get-ComposerRespuestas -Proyecto $k -Archivo $Archivo
    $nuevas = @()
    if ($Forzar -and $Forzar.Trim().ToLowerInvariant() -notin $ya.Forzar) { $nuevas += "$k`tforzar`t$($Forzar.Trim().ToLowerInvariant())" }
    if ($Vulnerables -and -not $ya.Vulnerables) { $nuevas += "$k`tvulnerables`tsi" }
    if (-not $nuevas.Count) { return }
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    [IO.File]::AppendAllText($Archivo, (($nuevas -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
}

function Clear-ComposerRespuestas {
    <# Olvida lo que se contesto en la 82 para -Proyecto (la proxima vez se vuelve a preguntar). Devuelve si habia algo. #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [string]$Archivo = $ComposerRespuestasArchivo)
    if (-not (Test-Path -LiteralPath $Archivo -PathType Leaf)) { return $false }
    $k = $Proyecto.Trim().Trim('"').TrimEnd('\')
    $todas = @([IO.File]::ReadAllLines($Archivo))
    $quedan = @($todas | Where-Object { $c = @($_ -split "`t"); $_ -and -not ($c.Count -eq 3 -and $c[0].TrimEnd('\') -eq $k) })
    if ($quedan.Count -eq @($todas | Where-Object { $_ }).Count) { return $false }
    if ($quedan.Count) { [IO.File]::WriteAllText($Archivo, (($quedan -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false))) }
    else { Remove-Item -LiteralPath $Archivo -Force }
    return $true
}

function Get-ComposerCopiasUsables {
    <#
        Las copias de paquetes que la 82 usa al instalar: las recordadas que
        siguen siendo una copia (Usables) y las que ya no estan (Perdidas). Solo
        si se dio una ahora (-Dada) o alguno de sus repositorios privados no
        responde (-Muertos): si todos responden, la copia solo le quitaria sus
        repositorios. Con -SinCopia, ninguna.
    #>
    param([switch]$Dada, [AllowEmptyCollection()][string[]]$Muertos = @(), [switch]$SinCopia, [string]$Archivo = $ComposerCopiasArchivo)
    $r = [PSCustomObject]@{ Usables = @(); Perdidas = @() }
    if ($SinCopia -or -not ($Dada -or @($Muertos).Count)) { return $r }
    foreach ($c in @(Get-ComposerCopias -Archivo $Archivo)) {
        if (Resolve-ComposerCopia -Path $c) { $r.Usables += $c } else { $r.Perdidas += $c }
    }
    return $r
}

function Get-ComposerJsonTemporal {
    <#
        El composer.json temporal con el que la 82 instala (el suyo no se toca):
        con la copia, si su plan (Get-ComposerCopiaPlan) tiene algo que aportar;
        si no, sin los repositorios que no responden (-Muertos); si no, ninguno.
        Devuelve Json ($null = el suyo), Con ('copia', 'sin-muertos' o $null),
        PackagistEncendido y Error (si el composer.json no es JSON valido).
    #>
    param(
        [Parameter(Mandatory=$true)][AllowEmptyString()][string]$Json,
        $Plan,
        [AllowEmptyCollection()][string[]]$Vivos = @(),
        [AllowEmptyCollection()][string[]]$Muertos = @()
    )
    $r = [PSCustomObject]@{ Json = $null; Con = $null; PackagistEncendido = $false; Error = $null }
    if ($Plan -and $Plan.Relevante) {
        $r.Json = ConvertTo-ComposerJsonConCopia -Json $Json -Plan $Plan -Vivos $Vivos; $r.Con = 'copia'
    }
    elseif (@($Muertos).Count) {
        $sin = ConvertTo-ComposerJsonSinMuertos -Json $Json -Muertos $Muertos
        if (-not $sin) { $r.Error = 'el composer.json no es JSON valido'; return $r }
        $r.Json = $sin.Json; $r.Con = 'sin-muertos'; $r.PackagistEncendido = [bool]$sin.PackagistEncendido
    }
    return $r
}
