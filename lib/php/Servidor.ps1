#Requires -Version 5.1
<#
    PHP: el servidor web de desarrollo (php -S, opcion 84), con lo que haria
    Apache con el .htaccess del proyecto.

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

# --------------------------------------------------------------------------
# php -S no lee el .htaccess. Una app hecha para Apache (todo a index.php con
# _url=/..., archivos que no se sirven, SetEnv, php_value) no arranca con el, o
# sirve lo que no debe: su config.json, con la clave de la base. El kit lee el
# .htaccess aqui (Get-PhpHtaccess) y le da lo que hay que hacer a su router
# (servidor-router.php, junto a este), que lo hace en cada peticion.
# --------------------------------------------------------------------------

$PhpServidorRouter = Join-Path $PSScriptRoot 'servidor-router.php'

# Directivas que con php -S no cambian nada: se leen sin decir que no se imitan.
$PhpHtaccessSinEfecto = @('RewriteEngine', 'RewriteBase', 'Options', 'DirectoryIndex', 'AddDefaultCharset', 'PassEnv', 'IfModule', '/IfModule')

function ConvertFrom-ApacheComodin {
    <# Un nombre de <Files> con comodines de Apache (* y ?) como expresion regular. #>
    param([Parameter(Mandatory=$true)][string]$Comodin)
    return '^' + ([regex]::Escape($Comodin) -replace '\\\*', '.*' -replace '\\\?', '.') + '$'
}

function Get-PhpHtaccess {
    <#
        Lo que se imita del .htaccess de -Docroot, o $null si no tiene:

          Reglas     los RewriteRule que mandan a un .php (el front controller):
                     Patron, Negado, NoMayusculas, Front (index.php), Consulta
                     (_url=/$1), Qsa y NoCarpetas (con "RewriteCond ... !-d").
                     Lo que existe se sirve siempre tal cual: es el "!-f" que
                     llevan todos.
          Bloqueos   las expresiones de <FilesMatch>/<Files> que dan 404 o se
                     deniegan (RedirectMatch 404, Require all denied, Deny from
                     all).
          Variables  las de SetEnv.
          Ini        las de php_value / php_flag (on/off como 1/0).
          NoImitado  lo demas, para decirlo: Header, una redireccion...

        La cabecera Authorization ("RewriteRule .* - [E=HTTP_AUTHORIZATION...]")
        no hace falta: php -S ya la pasa. Comprobado con PHP 8.3.
    #>
    param([Parameter(Mandatory=$true)][string]$Docroot)
    $archivo = Join-Path $Docroot '.htaccess'
    if (-not (Test-Path -LiteralPath $archivo -PathType Leaf)) { return $null }

    $reglas = @(); $bloqueos = @(); $variables = [ordered]@{}; $ini = [ordered]@{}; $no = @()
    $conds = @(); $enFiles = $null; $denegado = $false
    foreach ($l in [IO.File]::ReadAllLines($archivo)) {
        $t = $l.Trim()
        if (-not $t -or $t.StartsWith('#')) { continue }

        # <FilesMatch "regex">, <Files ~ "regex"> y <Files "nombre*">: lo de dentro
        # solo importa si deniega.
        if ($t -match '^<FilesMatch\s+"?([^">]+?)"?\s*>$' -or $t -match '^<Files\s+~\s+"?([^">]+?)"?\s*>$') { $enFiles = $Matches[1]; $denegado = $false; continue }
        if ($t -match '^<Files\s+"?([^">]+?)"?\s*>$') { $enFiles = ConvertFrom-ApacheComodin -Comodin $Matches[1]; $denegado = $false; continue }
        if ($t -match '^</Files(Match)?>$') { if ($enFiles -and $denegado) { $bloqueos += $enFiles }; $enFiles = $null; continue }
        if ($null -ne $enFiles) {
            if ($t -match '^(RedirectMatch\s+(403|404|410)\b|Require\s+all\s+denied$|Deny\s+from\s+all$)') { $denegado = $true }
            elseif ($t -notmatch '^(Order|Allow|Satisfy)\b') { $no += ($t -split '\s+')[0] }
            continue
        }

        $d = ($t -split '\s+')[0].TrimStart('<').TrimEnd('>')
        if ($t -match '^RewriteCond\s+(\S+)\s+(\S+)') { $conds += , @($Matches[1], $Matches[2]); continue }
        if ($t -match '^RewriteRule\s+(\S+)\s+(\S+)(?:\s+\[([^\]]*)\])?') {
            $patron = $Matches[1]; $sust = $Matches[2]
            $flags = @("$($Matches[3])" -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
            $misConds = $conds; $conds = @()
            if ($sust -eq '-' -and @($flags | Where-Object { $_ -match '^(E|env)=HTTP_AUTHORIZATION:' }).Count) { continue }
            $redirige = @($flags | Where-Object { $_ -match '^(R|redirect)(=\d+)?$|^(F|forbidden|G|gone)$' }).Count -gt 0
            if (-not $redirige -and $sust -match '^(?:%\{ENV:BASE\}/?|/)?([A-Za-z0-9_./-]+\.php)(?:\?(.*))?$') {
                # Antes de otro -match, que pisaria $Matches.
                $front = $Matches[1]; $consulta = "$($Matches[2])"
                $negado = $patron.StartsWith('!')
                $reglas += [PSCustomObject]@{
                    Patron       = $(if ($negado) { $patron.Substring(1) } else { $patron })
                    Negado       = $negado
                    NoMayusculas = @($flags | Where-Object { $_ -match '^(NC|nocase)$' }).Count -gt 0
                    Front        = $front
                    Consulta     = $consulta
                    Qsa          = @($flags | Where-Object { $_ -match '^(QSA|qsappend)$' }).Count -gt 0
                    NoCarpetas   = @($misConds | Where-Object { $_[0] -match 'REQUEST_FILENAME' -and $_[1] -eq '!-d' }).Count -gt 0
                }
                continue
            }
            $no += "RewriteRule $patron $sust$(if ($flags.Count) { " [$($flags -join ',')]" })"
            continue
        }
        if ($t -match '^SetEnv\s+(\S+)(?:\s+(.*))?$') { $variables[$Matches[1]] = "$($Matches[2])".Trim().Trim('"'); continue }
        if ($t -match '^php_(admin_)?(value|flag)\s+(\S+)\s+(.*)$') {
            $clave = $Matches[3]; $v = $Matches[4].Trim().Trim('"')
            if ($Matches[2] -eq 'flag') { $v = if ($v -match '^(on|1|true|yes)$') { '1' } else { '0' } }
            $ini[$clave] = $v
            continue
        }
        if ($PhpHtaccessSinEfecto -notcontains $d) { $no += $d }
    }
    return [PSCustomObject]@{
        Archivo   = $archivo
        Reglas    = $reglas
        Bloqueos  = $bloqueos
        Variables = $variables
        Ini       = $ini
        NoImitado = @($no | Select-Object -Unique)
    }
}

function Get-PhpServidorPlan {
    <#
        Lo que necesita el router del kit (va en la variable CRIISDEVKIT_SERVIDOR,
        en JSON), o $null si no hace falta router: sin .htaccess (-Htaccess) ni
        variables del proyecto (-Variables, sus nombres), php -S sirve como
        siempre. Los bloqueos, en una sola expresion.
    #>
    param($Htaccess, [string[]]$Variables)
    $nombres = @($Variables | Where-Object { $_ })
    if (-not $Htaccess -and -not $nombres.Count) { return $null }
    $bloqueo = ''
    if ($Htaccess -and @($Htaccess.Bloqueos).Count) { $bloqueo = (@($Htaccess.Bloqueos) | ForEach-Object { "(?:$_)" }) -join '|' }
    $reglas = @()
    if ($Htaccess) {
        foreach ($r in @($Htaccess.Reglas)) {
            $reglas += [ordered]@{ patron = $r.Patron; negado = $r.Negado; nc = $r.NoMayusculas; front = $r.Front; consulta = $r.Consulta; qsa = $r.Qsa; noCarpetas = $r.NoCarpetas }
        }
    }
    return [ordered]@{ reglas = $reglas; bloqueo = $bloqueo; variables = $nombres }
}

function Get-PhpHtaccessResumen {
    <# Lo que el kit hace del .htaccess (-Htaccess), en lineas para ensenarlo al arrancar. #>
    param([Parameter(Mandatory=$true)]$Htaccess)
    $l = @()
    foreach ($r in @($Htaccess.Reglas)) {
        $a = if ($r.Consulta) { "$($r.Front)?$($r.Consulta)" } else { $r.Front }
        $l += "lo que no es un archivo$(if ($r.NoCarpetas) { ' ni una carpeta' }) va a $a  ($($r.Patron))"
    }
    if (@($Htaccess.Bloqueos).Count) { $l += "no sirve (404) los archivos que encajan con: $(@($Htaccess.Bloqueos) -join '  ')" }
    $l += 'no sirve nada que empiece por punto (.git, .env, el propio .htaccess)'
    if ($Htaccess.Variables.Count) { $l += "SetEnv: $(@($Htaccess.Variables.Keys) -join ', ')" }
    if ($Htaccess.Ini.Count) { $l += "php_value: $((@($Htaccess.Ini.Keys) | ForEach-Object { "$_=$($Htaccess.Ini[$_])" }) -join ', ')" }
    if (@($Htaccess.NoImitado).Count) { $l += "no se imita: $(@($Htaccess.NoImitado) -join '; ')" }
    return $l
}
