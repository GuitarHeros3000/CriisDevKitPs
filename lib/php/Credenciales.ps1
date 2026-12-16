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
        $lineas += "$Tipo`t$s`t$u`tdpapi:$(ConvertFrom-SecureString -SecureString $Clave)"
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
    try { $j = [IO.File]::ReadAllText($f) | ConvertFrom-Json } catch { return @() }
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
    $j = [IO.File]::ReadAllText($f) | ConvertFrom-Json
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
    try { $j = [IO.File]::ReadAllText($f) | ConvertFrom-Json } catch { return @() }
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
