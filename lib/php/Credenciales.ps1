#Requires -Version 5.1
<#
    PHP: las credenciales de Composer para los repositorios privados (opcion 98).

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

# --------------------------------------------------------------------------
# Un repositorio privado (un Nexus, un Satis, un GitLab de la empresa) pide
# usuario y clave. Composer las guarda en claro en el auth.json de su
# COMPOSER_HOME (el del kit es Php\composer-home, que puede estar en OneDrive).
# El kit las guarda cifradas con la cuenta de Windows (DPAPI) en
# $ComposerCredencialesArchivo, y se las da a Composer en memoria, en la
# variable COMPOSER_AUTH (con la forma de un auth.json), cuando lo lanza el:
# la consola de PHP (81), preparar el proyecto (82), revisarlo (83) y los
# scripts de Composer (87).
#
# Dos tipos: 'basic' (usuario y clave, el http-basic de Composer: un Nexus, y
# tambien un GitLab por git, con un token personal como clave) y 'github' (un
# token de github.com, el github-oauth de Composer).
# --------------------------------------------------------------------------

function ConvertTo-ComposerServidor {
    <#
        El servidor como lo busca Composer en sus credenciales: el de -Texto (un
        nombre, o una URL de la que se toma su host y su puerto, sin el usuario).
        TAL CUAL esta escrito: Composer busca el host de la URL de su
        composer.json sin cambiarle las mayusculas, y con el puerto si lo lleva
        (tambien un :443). Con [Uri] salia en minusculas y sin el :443, y
        "https://Repo.Empresa.com" no habria encontrado su credencial.
        $null si no es un servidor.
    #>
    param([AllowEmptyString()][string]$Texto)
    $t = "$Texto".Trim().Trim('"').Trim("'")
    if (-not $t) { return $null }
    if ($t -match '^[A-Za-z][A-Za-z0-9+.-]*://(?:[^@/?#]*@)?([^/?#]*)') { $t = $Matches[1] }
    else { $t = $t.TrimEnd('/') }
    if ($t -notmatch '^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:\d{1,5})?$') { return $null }
    return $t
}

function Get-ComposerCredenciales {
    <#
        Las guardadas: Tipo (basic o github), Servidor, Usuario y Guardado (la
        clave, cifrada). No descifra nada. Lo que no tenga su forma se ignora.
    #>
    param([string]$Archivo = $ComposerCredencialesArchivo)
    if (-not (Test-Path -LiteralPath $Archivo -PathType Leaf)) { return @() }
    return @([IO.File]::ReadAllLines($Archivo) | ForEach-Object {
        $c = @($_ -split "`t")
        if ($c.Count -eq 4 -and $c[0] -in @('basic', 'github') -and $c[1] -and (ConvertTo-ComposerServidor -Texto $c[1]) -eq $c[1] -and $c[3].StartsWith('dpapi:')) {
            [PSCustomObject]@{ Tipo = $c[0]; Servidor = $c[1]; Usuario = $c[2]; Guardado = $c[3] }
        }
    })
}

function Set-ComposerCredencial {
    <#
        Guarda la credencial de -Servidor (la de antes, si la habia, se
        sustituye: una por servidor), o la quita con -Quitar. La clave llega
        en -Clave (SecureString, como sale de Read-Host -AsSecureString) y se
        guarda cifrada; nunca pasa por un texto aqui. 'basic' necesita
        -Usuario. Devuelve el servidor, como se guardo.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Servidor,
        [ValidateSet('basic', 'github')][string]$Tipo = 'basic',
        [string]$Usuario,
        [Security.SecureString]$Clave,
        [switch]$Quitar,
        [string]$Archivo = $ComposerCredencialesArchivo
    )
    $s = ConvertTo-ComposerServidor -Texto $Servidor
    if (-not $s) { throw "'$Servidor' no es un servidor (como repo.empresa.com, o su URL)." }
    if (-not $Quitar) {
        if ($Tipo -eq 'basic' -and [string]::IsNullOrWhiteSpace($Usuario)) { throw "Falta el usuario para $s." }
        if ("$Usuario" -match "[`t`r`n]") { throw "El usuario para $s lleva tabuladores o saltos de linea." }
        if (-not $Clave -or $Clave.Length -eq 0) { throw "Falta la clave (o el token) para $s." }
    }
    $lineas = @(Get-ComposerCredenciales -Archivo $Archivo | Where-Object { $_.Servidor -ne $s } |
        ForEach-Object { "$($_.Tipo)`t$($_.Servidor)`t$($_.Usuario)`t$($_.Guardado)" })
    if (-not $Quitar) {
        $u = if ($Tipo -eq 'basic') { $Usuario.Trim() } else { '' }
        $lineas += "$Tipo`t$s`t$u`t$(Protect-PhpClave -Seguro $Clave)"
    }
    if (-not $lineas.Count) { Remove-Item -LiteralPath $Archivo -Force -ErrorAction SilentlyContinue; return $s }
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    [IO.File]::WriteAllText($Archivo, (($lineas -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
    return $s
}

function Get-ComposerAuth {
    <#
        Lo que va en COMPOSER_AUTH: las guardadas, descifradas, con la forma del
        auth.json de Composer (http-basic y github-oauth). Json ($null sin
        ninguna), Servidores (los que van) y Rotas (las que no se pudieron
        descifrar: de otro usuario de Windows u otro equipo). Descifra con
        Get-PhpVariableValor, el mismo "dpapi:" que las variables (97).
    #>
    param([string]$Archivo = $ComposerCredencialesArchivo)
    $basic = [ordered]@{}; $github = [ordered]@{}; $van = @(); $rotas = @()
    foreach ($c in @(Get-ComposerCredenciales -Archivo $Archivo)) {
        $clave = Get-PhpVariableValor -Guardado $c.Guardado
        if ($null -eq $clave) { $rotas += $c.Servidor; continue }
        if ($c.Tipo -eq 'github') { $github[$c.Servidor] = $clave }
        else { $basic[$c.Servidor] = [ordered]@{ username = $c.Usuario; password = $clave } }
        $van += $c.Servidor
    }
    $auth = [ordered]@{}
    if ($basic.Count) { $auth['http-basic'] = $basic }
    if ($github.Count) { $auth['github-oauth'] = $github }
    $json = if ($auth.Count) { ConvertTo-Json -InputObject $auth -Compress -Depth 5 } else { $null }
    return [PSCustomObject]@{ Json = $json; Servidores = $van; Rotas = $rotas }
}

function Use-ComposerCredenciales {
    <#
        Pone COMPOSER_AUTH en este proceso, y con eso en el Composer que lance:
        en memoria, nada en el disco ni en el entorno del usuario. Si ya tienes
        tu COMPOSER_AUTH, manda el tuyo y no se toca. Dice en una linea para
        que servidores (nunca las claves) y los devuelve.
    #>
    param([string]$Archivo = $ComposerCredencialesArchivo)
    $a = Get-ComposerAuth -Archivo $Archivo
    if ($a.Rotas.Count) {
        Write-Host "No pude descifrar las credenciales de Composer de $($a.Rotas -join ', '): se guardaron con otro usuario de Windows o en otro equipo. Vuelve a darlas con la 98." -ForegroundColor Yellow
    }
    if (-not $a.Json) { return @() }
    if ($env:COMPOSER_AUTH) {
        Write-Host "Ya tienes COMPOSER_AUTH puesto: manda el tuyo, sin las credenciales de la 98 ($($a.Servidores -join ', '))." -ForegroundColor Yellow
        return @()
    }
    $env:COMPOSER_AUTH = $a.Json
    Write-Host "Credenciales de Composer (98): $($a.Servidores -join ', ')" -ForegroundColor DarkGray
    return $a.Servidores
}

function Get-ComposerAuthEnClaro {
    <#
        Lo que hay EN CLARO en el auth.json de -ComposerHome: Tipo (su seccion:
        http-basic, github-oauth, gitlab-token...) y Servidor. Lo guarda ahi el
        propio Composer cuando pide una clave y le dices que si a guardarla.
    #>
    param([string]$ComposerHome = $ComposerHome)
    $f = Join-Path $ComposerHome 'auth.json'
    if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { return @() }
    $j = ConvertFrom-PhpJson -Texto ([IO.File]::ReadAllText($f)) -ComoObjeto; if ($null -eq $j) { return @() }
    $r = @()
    foreach ($p in @($j.PSObject.Properties)) {
        if ($p.Value -isnot [PSCustomObject]) { continue }
        foreach ($h in @($p.Value.PSObject.Properties)) { $r += [PSCustomObject]@{ Tipo = $p.Name; Servidor = $h.Name } }
    }
    return $r
}

function Import-ComposerAuthEnClaro {
    <#
        Pasa a cifradas las del auth.json en claro de -ComposerHome que sabe
        guardar (http-basic y github-oauth) y las borra de el; lo demas se queda.
        Si no queda nada, el archivo se borra. Devuelve los servidores pasados.
    #>
    param([string]$ComposerHome = $ComposerHome, [string]$Archivo = $ComposerCredencialesArchivo)
    $f = Join-Path $ComposerHome 'auth.json'
    if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { return @() }
    $j = ConvertFrom-PhpJson -Texto ([IO.File]::ReadAllText($f)) -ComoObjeto; if ($null -eq $j) { throw "El auth.json de Composer ($f) no es JSON valido." }
    $pasadas = @()
    foreach ($seccion in @('http-basic', 'github-oauth')) {
        $sec = $j.$seccion
        if ($sec -isnot [PSCustomObject]) { continue }
        foreach ($h in @($sec.PSObject.Properties)) {
            $s = ConvertTo-ComposerServidor -Texto $h.Name
            if (-not $s) { continue }
            if ($seccion -eq 'http-basic') {
                if (-not $h.Value.username -or -not $h.Value.password) { continue }
                [void](Set-ComposerCredencial -Servidor $s -Tipo basic -Usuario $h.Value.username -Clave (ConvertTo-SecureString -String $h.Value.password -AsPlainText -Force) -Archivo $Archivo)
            }
            else {
                if ($h.Value -isnot [string] -or -not $h.Value) { continue }
                [void](Set-ComposerCredencial -Servidor $s -Tipo github -Clave (ConvertTo-SecureString -String $h.Value -AsPlainText -Force) -Archivo $Archivo)
            }
            $sec.PSObject.Properties.Remove($h.Name)
            $pasadas += $s
        }
        if (-not @($sec.PSObject.Properties).Count) { $j.PSObject.Properties.Remove($seccion) }
    }
    if (-not @($j.PSObject.Properties).Count) { Remove-Item -LiteralPath $f -Force }
    elseif ($pasadas.Count) { [IO.File]::WriteAllText($f, (ConvertTo-Json -InputObject $j -Depth 10), (New-Object System.Text.UTF8Encoding($false))) }
    return $pasadas
}

function Get-ComposerRepositoriosPrivados {
    <#
        Los repositorios del composer.json de -Proyecto que no son Packagist:
        Tipo (composer, vcs, git...), Url, Servidor, Http (sin cifrar: la clave
        viajaria en claro) y Git (Composer lo lee con git: un vcs o git que no
        es de github.com). Solo los que van por http(s): los de una carpeta
        (path, artifact) y los de ssh (git@..., ssh://: van con su clave ssh,
        no con estas) no salen.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    $f = Join-Path $Proyecto 'composer.json'
    if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { return @() }
    $j = ConvertFrom-PhpJson -Texto ([IO.File]::ReadAllText($f)) -ComoObjeto; if ($null -eq $j) { return @() }
    # "repositories" puede ser una lista o un objeto (nombre -> repositorio).
    $lista = if ($j.repositories -is [PSCustomObject]) { @($j.repositories.PSObject.Properties | ForEach-Object { $_.Value }) } else { @($j.repositories) }
    $r = @(); $vistos = @{}
    foreach ($repo in $lista) {
        if ($repo -isnot [PSCustomObject] -or -not $repo.url) { continue }
        $s = ConvertTo-ComposerServidor -Texto "$($repo.url)"
        if (-not $s -or $s -in @('repo.packagist.org', 'packagist.org') -or "$($repo.url)" -notmatch '^https?://') { continue }
        $tipo = "$($repo.type)"
        if ($vistos.ContainsKey("$tipo|$s")) { continue }
        $vistos["$tipo|$s"] = $true
        $r += [PSCustomObject]@{
            Tipo     = $tipo
            Url      = "$($repo.url)"
            Servidor = $s
            Http     = "$($repo.url)" -match '^http://'
            Git      = $tipo -in @('vcs', 'git') -and $s -ne 'github.com'
        }
    }
    return $r
}

function Get-ComposerSinCredenciales {
    <#
        De -Privados (Get-ComposerRepositoriosEstado), los que responden (estan en
        -Vivos) y no tienen credenciales: Composer las pedira, y si le dices que si
        a guardarlas, quedan EN CLARO en su auth.json. Los que no responden no se
        usan: no hace falta avisar de ellos.
    #>
    param([AllowEmptyCollection()][object[]]$Privados = @(), [AllowEmptyCollection()][string[]]$Vivos = @())
    return @($Privados | Where-Object { -not $_.Credencial -and (Test-ComposerMismaUrl -Url $_.Url -Lista $Vivos) })
}

function Get-ComposerRepositoriosEstado {
    <#
        Cada repositorio privado de -Proyecto (Get-ComposerRepositoriosPrivados)
        con lo que tiene para entrar: Credencial ('cifrada' = guardada con la
        98, 'en-claro' = en el auth.json de Composer, '' = ninguna) y, si
        Composer lo lee con git, HayGit. -HayGit dice si hay git (para
        probarlo sin depender de la maquina); se mira una vez.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [string]$Archivo = $ComposerCredencialesArchivo,
        [string]$ComposerHome = $ComposerHome,
        [scriptblock]$HayGit = { [bool](Get-Command git.exe -CommandType Application -ErrorAction SilentlyContinue) }
    )
    $cifradas = @(Get-ComposerCredenciales -Archivo $Archivo | ForEach-Object { $_.Servidor })
    $enClaro = @(Get-ComposerAuthEnClaro -ComposerHome $ComposerHome | ForEach-Object { ConvertTo-ComposerServidor -Texto $_.Servidor })
    $git = $null
    $r = @()
    foreach ($p in @(Get-ComposerRepositoriosPrivados -Proyecto $Proyecto)) {
        if ($p.Git -and $null -eq $git) { $git = [bool](& $HayGit) }
        $r += [PSCustomObject]@{
            Tipo       = $p.Tipo
            Url        = $p.Url
            Servidor   = $p.Servidor
            Http       = $p.Http
            Git        = $p.Git
            HayGit     = $(if ($p.Git) { $git } else { $null })
            Credencial = $(if ($cifradas -contains $p.Servidor) { 'cifrada' } elseif ($enClaro -contains $p.Servidor) { 'en-claro' } else { '' })
        }
    }
    return $r
}

# --------------------------------------------------------------------------
# Probar un repositorio privado sin pasar por Composer (98, -Probar): si
# responde y, si no, por que; si las credenciales valen; y si tiene lo de la
# casa. Composer, cuando falla, da un "curl error 35" que no dice nada.
# --------------------------------------------------------------------------

function Get-ComposerFalloDeRed {
    <#
        Por que no respondio un servidor, de la excepcion de una peticion web
        (-Excepcion): Tipo (dns, proxy, conexion, tiempo, certificado, tls u otro)
        y Que (para decirlo). Por el Status de la WebException y no por su texto,
        que va en el idioma de Windows.
    #>
    param([Parameter(Mandatory=$true)]$Excepcion)
    $tipo = switch ("$($Excepcion.Status)") {
        'NameResolutionFailure'      { 'dns' }
        'ProxyNameResolutionFailure' { 'proxy' }
        'ConnectFailure'             { 'conexion' }
        'Timeout'                    { 'tiempo' }
        'TrustFailure'               { 'certificado' }
        { $_ -in @('SecureChannelFailure', 'SendFailure', 'ReceiveFailure', 'ConnectionClosed') } { 'tls' }
        default                      { 'otro' }
    }
    $que = switch ($tipo) {
        'dns'         { 'ese nombre no existe (DNS): el servidor ya no esta, o solo se ve desde la red de la empresa (o con la VPN)' }
        'proxy'       { 'no se encuentra el proxy' }
        'conexion'    { 'no acepta la conexion: el puerto esta cerrado, o un cortafuegos la para' }
        'tiempo'      { 'no contesta: se acabo el tiempo de espera' }
        'certificado' { 'su certificado no es de confianza en este equipo (la CA de la empresa)' }
        'tls'         { 'se corta la conexion segura nada mas empezar: lo normal cuando tu usuario no tiene acceso a ese servidor (un tunel de acceso privado acepta la conexion en tu propio equipo y la corta), o cuando ya no esta' }
        default       { "$($Excepcion.Message)" }
    }
    return [PSCustomObject]@{ Tipo = $tipo; Que = $que }
}

function Invoke-ComposerPeticion {
    <#
        Un GET a -Uri, con el proxy que toque (Add-ProxyToRequest) y -Cabeceras:
        Codigo y Cuerpo. Un 401 o un 404 tambien vuelven asi (el servidor
        respondio); lo que no llega a el lanza su WebException.
    #>
    param([Parameter(Mandatory=$true)][string]$Uri, [hashtable]$Cabeceras = @{}, [int]$TimeoutSec = 15)
    $params = @{ Uri = $Uri; UseBasicParsing = $true; TimeoutSec = $TimeoutSec; Headers = $Cabeceras }
    Add-ProxyToRequest -Params $params -Uri ([Uri]$Uri)
    try {
        $w = Invoke-WebRequest @params
        $cuerpo = if ($w.Content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($w.Content) } else { "$($w.Content)" }
        return [PSCustomObject]@{ Codigo = [int]$w.StatusCode; Cuerpo = $cuerpo }
    }
    catch {
        if ($_.Exception.Response) { return [PSCustomObject]@{ Codigo = [int]$_.Exception.Response.StatusCode; Cuerpo = '' } }
        throw $_.Exception
    }
}

function Test-ComposerRepositorio {
    <#
        Prueba un repositorio privado (98, -Probar): si responde (y si no, por
        que: Get-ComposerFalloDeRed), si las credenciales valen y, si es de tipo
        composer, si tiene cada uno de -Paquetes (por su metadata-url, su lista
        de paquetes o sus available-packages). Un vcs (un GitLab) se prueba como
        lo lee git: <url>/info/refs?service=git-upload-pack.

        -Usuario y -Clave (ya descifrada por quien llama; no sale de aqui) van por
        Basic, y nunca por http: irian en claro. -Pedir hace la peticion (recibe
        la URL y las cabeceras, devuelve Codigo y Cuerpo o lanza el fallo de red),
        para probarlo sin red.

        Devuelve Url (la que se probo), Responde, Fallo (Tipo y Que), Codigo,
        Credenciales ('valen', 'no-valen', 'faltan', 'no-hacen-falta' o
        'sin-probar', por http) y Paquetes (Nombre y Tiene: $true, $false o $null
        si no se pudo mirar).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Url,
        [string]$Tipo = 'composer',
        [string]$Usuario,
        [string]$Clave,
        [string[]]$Paquetes = @(),
        [scriptblock]$Pedir = { param($u, $c) Invoke-ComposerPeticion -Uri $u -Cabeceras $c }
    )
    $base = $Url.TrimEnd('/')
    $porHttp = $Url -match '^http://'
    $cab = @{}
    $conCredencial = $Usuario -and $Clave -and -not $porHttp
    if ($conCredencial) { $cab['Authorization'] = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$($Usuario):$Clave")) }
    $esGit = $Tipo -in @('vcs', 'git', 'gitlab', 'github')
    $primera = if ($esGit) { "$base/info/refs?service=git-upload-pack" } else { "$base/packages.json" }
    $r = [ordered]@{ Url = $primera; Responde = $false; Fallo = $null; Codigo = $null; Credenciales = $null; Paquetes = @() }
    try { $resp = & $Pedir $primera $cab }
    catch { $r.Fallo = Get-ComposerFalloDeRed -Excepcion $_.Exception; return [PSCustomObject]$r }
    $r.Responde = $true
    $r.Codigo = [int]$resp.Codigo
    $sinProbar = $porHttp -and $Usuario
    if ($r.Codigo -in @(401, 403)) {
        $r.Credenciales = if ($conCredencial) { 'no-valen' } elseif ($sinProbar) { 'sin-probar' } else { 'faltan' }
        return [PSCustomObject]$r
    }
    if ($r.Codigo -eq 404) {
        $r.Fallo = [PSCustomObject]@{ Tipo = 'no-esta'; Que = $(if ($esGit) { 'ese repositorio no esta ahi (404)' } else { 'ahi no hay un repositorio de Composer (no tiene packages.json)' }) }
        return [PSCustomObject]$r
    }
    if ($r.Codigo -lt 200 -or $r.Codigo -ge 300) {
        $r.Fallo = [PSCustomObject]@{ Tipo = 'http'; Que = "responde con un $($r.Codigo)" }
        return [PSCustomObject]$r
    }
    $r.Credenciales = if ($conCredencial) { 'valen' } elseif ($sinProbar) { 'sin-probar' } else { 'no-hacen-falta' }
    if ($esGit -or -not $Paquetes.Count) { return [PSCustomObject]$r }

    # Lo que manda: available-packages (la lista entera, si la publica); si no, su
    # metadata-url (una peticion por paquete); si no, los paquetes que trae escritos.
    $j = ConvertFrom-PhpJson -Texto $resp.Cuerpo
    $esDic = $j -is [System.Collections.IDictionary]
    $disponibles = if ($esDic -and $j['available-packages'] -is [array]) { @($j['available-packages']) } else { $null }
    $escritos = if ($esDic -and $j['packages'] -is [System.Collections.IDictionary]) { @($j['packages'].Keys) } else { $null }
    $meta = if ($esDic) { "$($j['metadata-url'])" } else { '' }
    foreach ($n in $Paquetes) {
        $tiene = $null
        if ($null -ne $disponibles) { $tiene = $disponibles -contains $n }
        elseif ($meta) {
            $u = (New-Object Uri((New-Object Uri("$base/")), $meta.Replace('%package%', $n.ToLowerInvariant()))).AbsoluteUri
            try {
                $p = & $Pedir $u $cab
                $tiene = if ($p.Codigo -ge 200 -and $p.Codigo -lt 300) { $true } elseif ($p.Codigo -eq 404) { $false } else { $null }
            }
            catch { $tiene = $null }
        }
        elseif ($null -ne $escritos) { $tiene = $escritos -contains $n }
        $r.Paquetes += [PSCustomObject]@{ Nombre = $n; Tiene = $tiene }
    }
    return [PSCustomObject]$r
}

function Test-ComposerRepositoriosDelProyecto {
    <#
        Cada repositorio privado de -Proyecto (Get-ComposerRepositoriosPrivados)
        probado con su credencial guardada (98): Repo, Usuario, NoDescifrada (la
        habia y no se pudo descifrar: de otro usuario de Windows u otro equipo),
        Prueba (Test-ComposerRepositorio, con -Paquetes en los de tipo composer) y
        Muerto (no responde, o no es lo que dice: Composer se pararia en el). La
        clave descifrada no sale de aqui. -Pedir, para probarlo sin red.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [string[]]$Paquetes = @(),
        [string]$Archivo = $ComposerCredencialesArchivo,
        [scriptblock]$Pedir
    )
    $guardadas = @(Get-ComposerCredenciales -Archivo $Archivo | Where-Object { $_.Tipo -eq 'basic' })
    $r = @()
    foreach ($repo in @(Get-ComposerRepositoriosPrivados -Proyecto $Proyecto)) {
        $c = @($guardadas | Where-Object { $_.Servidor -ceq $repo.Servidor })[0]
        $clave = if ($c) { Get-PhpVariableValor -Guardado $c.Guardado } else { $null }
        $args2 = @{ Url = $repo.Url; Tipo = $repo.Tipo; Usuario = $(if ($c) { $c.Usuario }); Clave = $clave; Paquetes = $(if ($repo.Tipo -eq 'composer') { $Paquetes } else { @() }) }
        if ($Pedir) { $args2.Pedir = $Pedir }
        $p = Test-ComposerRepositorio @args2
        $noDescifrada = [bool]($c -and $null -eq $clave)
        $clave = $null; $args2 = $null
        $r += [PSCustomObject]@{
            Repo         = $repo
            Usuario      = $(if ($c) { $c.Usuario })
            NoDescifrada = $noDescifrada
            Prueba       = $p
            Muerto       = (-not $p.Responde) -or [bool]$p.Fallo
        }
    }
    return $r
}

function Get-ComposerDiagnosticoRed {
    <#
        Que quiere decir lo que respondio (98, -Probar), con Packagist (-Packagist,
        de Test-ComposerRepositorio) de referencia y los repositorios del proyecto
        (-Repos, de Test-ComposerRepositoriosDelProyecto): si llegas a Packagist y
        no a un repositorio, es ese servidor o el camino hasta el; si tampoco a
        Packagist, es la salida de este equipo. $null si todos responden.
    #>
    param($Packagist, [AllowEmptyCollection()][object[]]$Repos = @())
    $muertos = @($Repos | Where-Object { $_.Muerto -and -not $_.Prueba.Responde } | ForEach-Object { $_.Repo.Servidor } | Select-Object -Unique)
    if (-not $Packagist.Responde) {
        if ($muertos.Count) { return "Tampoco llegas a Packagist ($($Packagist.Fallo.Que)): no es solo $($muertos -join ', '), es la salida de este equipo (la red, el proxy o la CA de la empresa). La 33 (probar la red de la empresa) lo mira entero." }
        return "Packagist no responde ($($Packagist.Fallo.Que)), y los repositorios del proyecto si: Composer no podra bajar lo publico. La 33 (probar la red de la empresa) lo mira entero."
    }
    if ($muertos.Count) { return "Packagist responde: llegas a Internet. Lo que falla es $($muertos -join ', ') o el camino hasta el (la VPN, un firewall, su certificado)." }
    return $null
}

function Get-ComposerPaquetesPedidos {
    <# Los paquetes que pide un composer.json (-Json, el texto): los vendor/nombre de require y require-dev, sin php ni ext-*. #>
    param([AllowEmptyString()][string]$Json)
    $j = ConvertFrom-PhpJson -Texto $Json
    if ($j -isnot [System.Collections.IDictionary]) { return @() }
    $r = @()
    foreach ($sec in 'require', 'require-dev') {
        if ($j[$sec] -isnot [System.Collections.IDictionary]) { continue }
        foreach ($k in @($j[$sec].Keys)) { if ($k -like '*/*' -and $r -notcontains $k) { $r += $k } }
    }
    return $r
}
