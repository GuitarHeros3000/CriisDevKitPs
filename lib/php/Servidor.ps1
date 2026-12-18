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

# --------------------------------------------------------------------------
# Un sistema hecho de varios servicios (cuatro APIs que usa un mismo frontal):
# se levantan a la vez (Start-PhpServicios, opcion 99), cada uno en su ventana,
# con su puerto, con la 84 de siempre: su PHP fijado, sus variables y su
# .htaccess.
# --------------------------------------------------------------------------

function Get-PhpServicios {
    <#
        Los servicios guardados: Sistema, Proyecto (su carpeta), Puerto e
        Interfaz ($true si es la web del sistema, la que llama a las APIs: una
        cuarta columna, 'interfaz'), en el orden en que se apuntaron; con
        -Sistema, solo los de ese. Lo que no tenga su forma se ignora.
    #>
    param([string]$Sistema, [string]$Archivo = $PhpServiciosArchivo)
    if (-not (Test-Path -LiteralPath $Archivo -PathType Leaf)) { return @() }
    return @([IO.File]::ReadAllLines($Archivo) | ForEach-Object {
        $c = @($_ -split "`t")
        if ($c.Count -in @(3, 4) -and $c[0].Trim() -and $c[1].Trim() -and $c[2].Trim() -match '^\d{1,5}$' -and [int]$c[2] -ge 1 -and [int]$c[2] -le 65535) {
            [PSCustomObject]@{ Sistema = $c[0].Trim(); Proyecto = $c[1].Trim(); Puerto = [int]$c[2]; Interfaz = ($c.Count -eq 4 -and $c[3].Trim() -eq 'interfaz') }
        }
    } | Where-Object { -not $Sistema -or $_.Sistema -eq $Sistema.Trim() })
}

function Set-PhpServicio {
    <#
        Apunta la carpeta -Proyecto como servicio de -Sistema en -Puerto (si ya
        estaba, en el sistema que fuera, se sustituye: un proyecto, un
        servicio), o la quita con -Quitar. Dos del mismo sistema no pueden ir en
        el mismo puerto. Con -Interfaz, es la web del sistema (la que llama a sus
        APIs). Sin ninguno, el archivo se borra.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [int]$Puerto,
        [string]$Sistema = 'principal',
        [switch]$Interfaz,
        [switch]$Quitar,
        [string]$Archivo = $PhpServiciosArchivo
    )
    $k = $Proyecto.Trim().Trim('"').TrimEnd('\')
    $s = "$Sistema".Trim()
    if (-not $Quitar) {
        if ($Puerto -lt 1 -or $Puerto -gt 65535) { throw "El puerto va de 1 a 65535 (y es $Puerto)." }
        if ($s -notmatch '^[A-Za-z0-9][A-Za-z0-9 ._-]*$') { throw "'$Sistema' no vale como nombre de sistema: letras, numeros, espacios, . _ y -." }
        $otro = @(Get-PhpServicios -Sistema $s -Archivo $Archivo | Where-Object { $_.Puerto -eq $Puerto -and $_.Proyecto.TrimEnd('\') -ne $k })[0]
        if ($otro) { throw "El puerto $Puerto ya es de $($otro.Proyecto), en '$s'." }
    }
    $lineas = @(Get-PhpServicios -Archivo $Archivo | Where-Object { $_.Proyecto.TrimEnd('\') -ne $k } |
        ForEach-Object { "$($_.Sistema)`t$($_.Proyecto)`t$($_.Puerto)$(if ($_.Interfaz) { "`tinterfaz" })" })
    if (-not $Quitar) { $lineas += "$s`t$k`t$Puerto$(if ($Interfaz) { "`tinterfaz" })" }
    if (-not $lineas.Count) { Remove-Item -LiteralPath $Archivo -Force -ErrorAction SilentlyContinue; return }
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    [IO.File]::WriteAllText($Archivo, (($lineas -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
}

function Get-PhpServiciosPlan {
    <#
        Lo que pasaria al levantar los servicios de -Sistema. De cada uno:
        Proyecto, Puerto, Php (la version con la que iria: la fijada, la de su
        composer.json o la mas reciente; Select-KitPhp), Motivo y Restriccion
        (por que esa, y lo que pide su composer.json) y Estado: 'listo',
        'ocupado' (algo ya escucha en su puerto: ya esta levantado, o es de
        otro), 'no-existe' (su carpeta ya no esta) o 'sin-php' (y Error: por
        que). -Ocupado dice si un puerto lo esta, para probarlo sin sockets.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Sistema,
        [string]$Archivo = $PhpServiciosArchivo,
        [scriptblock]$Ocupado = { param($p) Test-PuertoOcupado -Puerto $p }
    )
    foreach ($s in @(Get-PhpServicios -Sistema $Sistema -Archivo $Archivo)) {
        $e = [ordered]@{ Proyecto = $s.Proyecto; Puerto = $s.Puerto; Interfaz = $s.Interfaz; Php = $null; Motivo = $null; Restriccion = $null; Estado = 'listo'; Error = $null }
        if (-not (Test-Path -LiteralPath $s.Proyecto -PathType Container)) { $e.Estado = 'no-existe' }
        else {
            $sel = Select-KitPhp -Proyecto $s.Proyecto
            if ($sel.Error -or -not $sel.Php) {
                $e.Estado = 'sin-php'
                $e.Error = if ($sel.Error -eq 'fijada-no-instalada') { "tiene fijado PHP $($sel.Fijada), que no esta instalado:  .\bin\setup\Setup-PhpEnv.bat -PhpVersion $($sel.Fijada)" }
                           else { 'no hay ningun PHP instalado (la 80)' }
            }
            else {
                $e.Php = $sel.Version; $e.Motivo = $sel.Motivo; $e.Restriccion = $sel.Restriccion
                if (& $Ocupado $s.Puerto) { $e.Estado = 'ocupado' }
            }
        }
        [PSCustomObject]$e
    }
}

function Format-PhpServicioLinea {
    <#
        Como sale un servicio (de Get-PhpServiciosPlan) en la lista de la 99: su
        puerto, su carpeta y como esta, en Texto, y su Color. La interfaz son
        archivos estaticos (HTML, JS, CSS): el servidor de PHP los sirve tal cual,
        y su version no pinta nada (no tiene composer.json que la pida). Salia
        "PHP 8.4" como en una API; ahora, "archivos estaticos".
    #>
    param([Parameter(Mandatory=$true)]$Servicio)
    $que = if ($Servicio.Interfaz) { 'archivos estaticos' } else { "PHP $($Servicio.Php)" }
    $estado = switch ($Servicio.Estado) {
        'listo'     { $que }
        'ocupado'   { "$que; su puerto ya esta ocupado (levantado)" }
        'no-existe' { 'su carpeta ya no existe' }
        default     { $Servicio.Error }
    }
    $color = switch ($Servicio.Estado) { 'listo' { 'Gray' } 'ocupado' { 'Green' } default { 'Red' } }
    $marca = if ($Servicio.Interfaz) { '  [interfaz]' } else { '' }
    return [PSCustomObject]@{ Texto = ("  :{0,-6} {1}  ({2}){3}" -f $Servicio.Puerto, $Servicio.Proyecto, $estado, $marca); Color = $color }
}

function Resolve-PhpSistema {
    <#
        El sistema de la 99 si no se dice (-Nombre): el unico que hay; al agregar
        el primero (-AlAgregar), 'principal'. Con varios hay que decirlo. Devuelve
        Nombre y Error. Estaba dos veces en el comando (al agregar y al
        levantarlos), con un mensaje distinto en cada una.
    #>
    param([AllowEmptyString()][string]$Nombre, [AllowEmptyCollection()][string[]]$Sistemas = @(), [switch]$AlAgregar)
    $n = "$Nombre".Trim()
    $s = @($Sistemas)
    if ($n) { return [PSCustomObject]@{ Nombre = $n; Error = $null } }
    if ($s.Count -gt 1) { return [PSCustomObject]@{ Nombre = $null; Error = "Hay varios sistemas ($($s -join ', ')): di cual con  -Sistema <nombre>" } }
    if ($s.Count -eq 1) { return [PSCustomObject]@{ Nombre = $s[0]; Error = $null } }
    if ($AlAgregar) { return [PSCustomObject]@{ Nombre = 'principal'; Error = $null } }
    return [PSCustomObject]@{ Nombre = $null; Error = 'Todavia no hay servicios apuntados.' }
}

function Resolve-PhpServicioElegido {
    <#
        Cual de los servicios de -Plan (Get-PhpServiciosPlan) dice -Texto (99,
        reiniciar uno): su numero en la lista (1, 2...), su puerto, su carpeta, el
        nombre de su carpeta, o un trozo de ese nombre que solo lleve uno ('ventas'
        de 'api-ventas'). Devuelve Servicio y Error.
    #>
    param([AllowEmptyCollection()][object[]]$Plan = @(), [AllowEmptyString()][string]$Texto)
    $t = "$Texto".Trim().Trim('"').Trim()
    $todos = @($Plan)
    $nombres = { param($Lista) (@($Lista) | ForEach-Object { Split-Path -Leaf $_.Proyecto } | Select-Object -Unique) -join ', ' }
    $fallo = { param($Que) [PSCustomObject]@{ Servicio = $null; Error = $Que } }
    if (-not $t) { return & $fallo 'Di cual: su numero en la lista, su puerto o el nombre de su carpeta.' }
    $n = 0
    if ([int]::TryParse($t, [ref]$n)) {
        $dePuerto = @($todos | Where-Object { [int]$_.Puerto -eq $n })
        if ($n -ge 1 -and $n -le $todos.Count) { return [PSCustomObject]@{ Servicio = $todos[$n - 1]; Error = $null } }
        if ($dePuerto.Count) { return [PSCustomObject]@{ Servicio = $dePuerto[0]; Error = $null } }
        return & $fallo "Ninguno es el ${n}: ni su numero en la lista (del 1 al $($todos.Count)) ni su puerto."
    }
    $exactos = @($todos | Where-Object { $_.Proyecto.TrimEnd('\') -eq $t.TrimEnd('\') -or (Split-Path -Leaf $_.Proyecto) -eq $t })
    if ($exactos.Count -eq 1) { return [PSCustomObject]@{ Servicio = $exactos[0]; Error = $null } }
    $conTrozo = @($todos | Where-Object { (Split-Path -Leaf $_.Proyecto).IndexOf($t, [StringComparison]::OrdinalIgnoreCase) -ge 0 })
    if ($exactos.Count -gt 1 -or $conTrozo.Count -gt 1) { return & $fallo "'$t' lo llevan varios ($(& $nombres (@($exactos) + @($conTrozo)))): di su numero o su puerto." }
    if ($conTrozo.Count -eq 1) { return [PSCustomObject]@{ Servicio = $conTrozo[0]; Error = $null } }
    return & $fallo "Ninguno es '$t'. Los que hay: $(& $nombres $todos)."
}

function Get-PhpServiciosLocales {
    <# De un plan (Get-PhpServiciosPlan), las APIs de este equipo: puerto -> nombre de su carpeta. La interfaz no. #>
    param([AllowEmptyCollection()][object[]]$Plan = @())
    $r = @{}
    foreach ($e in @($Plan | Where-Object { -not $_.Interfaz })) { $r[[int]$e.Puerto] = Split-Path -Leaf $e.Proyecto }
    return $r
}

function Get-PhpServiciosAvisosConexiones {
    <#
        De un plan (Get-PhpServiciosPlan), lo que les falta a sus APIs en las
        conexiones a base de datos de su config.json (Get-PhpConexionesDelProyecto),
        y lo demas que lee su codigo y no encaja con el (Get-PhpConfigAvisos): un
        aviso por cosa (Texto y Grave), para decirlo antes de levantarlas y no al
        primer error. Ni la interfaz ni las que ya no existen.
    #>
    param([AllowEmptyCollection()][object[]]$Plan = @())
    foreach ($e in @($Plan | Where-Object { -not $_.Interfaz -and $_.Estado -ne 'no-existe' })) {
        $con = Get-PhpConexionesDelProyecto -Proyecto $e.Proyecto
        $servicio = Split-Path -Leaf $e.Proyecto
        $vacias = @($con.Secciones | Where-Object { @($_.Vacios).Count } | ForEach-Object { "$($_.Nombre) ($(@($_.Vacios) -join ', '))" })
        if (@($con.Faltan).Count) { [PSCustomObject]@{ Grave = $false; Texto = "${servicio}: su codigo usa conexiones que su config.json no tiene: $(@($con.Faltan) -join ', '). La 97 y b." } }
        if ($vacias.Count) { [PSCustomObject]@{ Grave = $false; Texto = "${servicio}: conexiones sin datos en su config.json: $($vacias -join '; '). La 97 y b." } }
        foreach ($a in @(Get-PhpConfigAvisos -Conexiones $con)) { [PSCustomObject]@{ Grave = $a.Grave; Texto = "${servicio}: $($a.Texto)" } }
    }
}

function Get-PhpServicioArgumentos {
    <#
        Con que se levanta un servicio (de Get-PhpServiciosPlan) en su ventana: la
        84 (-Servidor, su Start-PhpServer.ps1) con su carpeta y su puerto, -NoExit
        (si no arranca, la ventana se queda abierta con el porque) y sin
        navegador, salvo la interfaz, que se abre.
    #>
    param([Parameter(Mandatory=$true)]$Servicio, [Parameter(Mandatory=$true)][string]$Servidor)
    $a = @('-NoProfile', '-NoExit', '-ExecutionPolicy', 'Bypass', '-File', "`"$Servidor`"", '-Path', "`"$($Servicio.Proyecto)`"", '-Puerto', "$($Servicio.Puerto)")
    if (-not $Servicio.Interfaz) { $a += '-SinNavegador' }
    return $a
}

function Wait-PhpServicios {
    <#
        Despues de abrir sus ventanas (99): espera a que escuche cada puerto de
        -Puertos (su php -S arrancado), -Segundos como mucho entre todos. Abrir la
        ventana no es que responda: un PHP que no arranca deja la ventana abierta
        con el porque, y la interfaz llamaria a nada. Devuelve de cada uno Puerto
        y Responde. -Probar y -Esperar, para probarlo sin red ni esperas.
    #>
    param(
        [AllowEmptyCollection()][int[]]$Puertos = @(),
        [int]$Segundos = 15,
        [scriptblock]$Probar = { param($p) Test-PhpPuertoAbierto -Servidor '127.0.0.1' -Puerto $p -TimeoutMs 500 },
        [scriptblock]$Esperar = { Start-Sleep -Milliseconds 300 }
    )
    $faltan = New-Object 'System.Collections.Generic.List[int]'
    foreach ($p in $Puertos) { $faltan.Add($p) }
    $responden = @{}
    $reloj = [Diagnostics.Stopwatch]::StartNew()
    while ($faltan.Count) {
        foreach ($p in @($faltan)) { if (& $Probar $p) { $responden[$p] = $true; [void]$faltan.Remove($p) } }
        if (-not $faltan.Count -or $reloj.Elapsed.TotalSeconds -ge $Segundos) { break }
        & $Esperar
    }
    foreach ($p in $Puertos) { [PSCustomObject]@{ Puerto = $p; Responde = [bool]$responden[$p] } }
}

function Get-PhpProcesos {
    <#
        Los php.exe y powershell.exe en marcha (Win32_Process): ProcessId,
        ParentProcessId, Name, ExecutablePath y CommandLine, lo que lee
        Get-PhpServidoresParaParar. Para pararlos (99, -Parar) y para saber si lo
        que hay en un puerto es un php -S del kit (99, -Estado).
    #>
    return @(Get-CimInstance Win32_Process -Filter "Name='php.exe' OR Name='powershell.exe'" | ForEach-Object {
        [PSCustomObject]@{ ProcessId = $_.ProcessId; ParentProcessId = $_.ParentProcessId; Name = $_.Name; ExecutablePath = $_.ExecutablePath; CommandLine = $_.CommandLine }
    })
}

function Get-PhpServidoresParaParar {
    <#
        De -Procesos (los de Win32_Process: ProcessId, ParentProcessId, Name,
        ExecutablePath y CommandLine), los "php -S" del kit (su php.exe esta en
        -PhpRoot) que escuchan en alguno de -Puertos: Php. Y la ventana de
        PowerShell de cada uno (la de su Start-PhpServer), para cerrarla
        tambien: Ventanas. Nada que no sea del kit: un php de otro sitio en ese
        puerto no se toca.
    #>
    param([object[]]$Procesos, [int[]]$Puertos, [string]$PhpRoot = $PhpRoot)
    $raiz = $PhpRoot.TrimEnd('\') + '\'
    $php = @($Procesos | Where-Object {
        $_.Name -eq 'php.exe' -and "$($_.ExecutablePath)".StartsWith($raiz, [StringComparison]::OrdinalIgnoreCase) -and
        "$($_.CommandLine)" -match '\s-S\s+"?[^\s"]*:(\d+)' -and $Puertos -contains [int]$Matches[1]
    })
    $padres = @($php | ForEach-Object { $_.ParentProcessId })
    $ventanas = @($Procesos | Where-Object { $_.Name -eq 'powershell.exe' -and "$($_.CommandLine)" -match 'Start-PhpServer\.ps1' -and $padres -contains $_.ProcessId })
    return [PSCustomObject]@{ Php = $php; Ventanas = $ventanas }
}

function Get-PhpVentanasDelPuerto {
    <#
        De -Procesos (como en Get-PhpServidoresParaParar), las ventanas que abrio la
        99 para -Puerto (powershell -NoExit ... Start-PhpServer.ps1 ... -Puerto N),
        aunque su php ya no este: parado con Ctrl+C, la ventana se queda abierta, y
        al reiniciarlo quedaba una de mas. Una consola tuya con la 84 (sin -NoExit)
        no se toca.
    #>
    param([object[]]$Procesos, [Parameter(Mandatory=$true)][int]$Puerto)
    return @($Procesos | Where-Object {
        $_.Name -eq 'powershell.exe' -and "$($_.CommandLine)" -match 'Start-PhpServer\.ps1' -and
        "$($_.CommandLine)" -match '(^|\s)-NoExit(\s|$)' -and "$($_.CommandLine)" -match "(^|\s)-Puerto\s+`"?$Puerto`"?(\s|$)"
    })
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
