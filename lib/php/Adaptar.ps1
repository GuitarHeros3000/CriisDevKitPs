#Requires -Version 5.1
<#
    PHP: adaptar el codigo de un proyecto para que arranque en este equipo, solo
    en la copia de quien trabaja (83, -Adaptar):
      - de Phalcon 4 a Phalcon 5, cuando el PHP es 8.x (Phalcon 4 solo existe
        para PHP 7.x): los nombres que cambiaron (Phalcon\Di es Phalcon\Di\Di,
        registerNamespaces es setNamespaces...);
      - de 'dblib:' a 'sqlsrv:' (en PHP para Windows no hay pdo_dblib), cuando el
        proyecto ya trae al lado la linea de 'sqlsrv:' comentada.

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).

    Con cuidado:
      - Solo cambios mecanicos (un nombre por otro). Lo que no sabe cambiar con
        seguridad lo dice, para hacerlo a mano.
      - Los comentarios no se tocan: ni las lineas comentadas ni lo que va detras
        de // o # ni lo de dentro de /* */ (aunque ocupe varias lineas). La unica
        excepcion es la linea de 'sqlsrv:' comentada junto a una de 'dblib:': se
        le quita el // (y a la de 'dblib:' se le pone), con su sangria.
      - Los archivos se leen y se escriben byte a byte (Latin-1): lo que no cambia
        queda igual, con sus tildes, su BOM y sus fines de linea.
      - Antes de escribir se copia cada archivo fuera del proyecto
        ($PhpAdaptarCopias). -Deshacer los deja como estaban; uno que se cambio
        despues a mano no se pisa.
#>

# Las copias de antes de adaptar: aqui y no en el proyecto (se subirian al
# repositorio sin querer). Una carpeta por vez (<proyecto>-<fecha>), con su
# adaptacion.txt; se guardan las ultimas.
$PhpAdaptarCopias    = Join-Path $env:LOCALAPPDATA 'CriisDevKit\adaptar-copias'
$PhpAdaptarCopiasMax = 10

# De Phalcon 4 a 5: lo que solo cambio de nombre. Sin distinguir mayusculas, como
# PHP con los nombres de clase y de metodo (\Phalcon\DI es Phalcon\Di).
$PhpPhalcon5Cambios = @(
    @{ P = '\bPhalcon\\Di(?=\s*(::|;|\(|,|\)|[''"])|\s+(as\b|\$))'; Por = 'Phalcon\Di\Di';           Que = 'Phalcon\Di es Phalcon\Di\Di en Phalcon 5' }
    @{ P = '\bPhalcon\\Loader\b(?!\\)';                             Por = 'Phalcon\Autoload\Loader'; Que = 'Phalcon\Loader es Phalcon\Autoload\Loader en Phalcon 5' }
    @{ P = '(?<=->)registerNamespaces(?=\s*\()';                    Por = 'setNamespaces';           Que = 'registerNamespaces es setNamespaces en Phalcon 5' }
    @{ P = '(?<=->)registerDirs(?=\s*\()';                          Por = 'setDirectories';          Que = 'registerDirs es setDirectories en Phalcon 5' }
    @{ P = '(?<=->)registerClasses(?=\s*\()';                       Por = 'setClasses';              Que = 'registerClasses es setClasses en Phalcon 5' }
    @{ P = '(?<=->)registerFiles(?=\s*\()';                         Por = 'setFiles';                Que = 'registerFiles es setFiles en Phalcon 5' }
    @{ P = '(?<=->)registerExtensions(?=\s*\()';                    Por = 'setExtensions';           Que = 'registerExtensions es setExtensions en Phalcon 5' }
)
# Lo que se movio Y cambio por dentro: se dice, para hacerlo a mano.
$PhpPhalcon5AMano = @(
    @{ P = '\bPhalcon\\Text\b(?!\\)';    Que = 'Phalcon\Text no esta en Phalcon 5: sus funciones estan en Phalcon\Support\Helper\Str\ (una clase por funcion)' }
    @{ P = '\bPhalcon\\Escaper\b(?!\\)'; Que = 'Phalcon\Escaper es Phalcon\Html\Escaper en Phalcon 5, y sus metodos cambian de nombre (escapeHtml es html...)' }
    @{ P = '\bPhalcon\\Crypt\b(?!\\)';   Que = 'Phalcon\Crypt es Phalcon\Encryption\Crypt en Phalcon 5, y cambia como se crea' }
    @{ P = '\bPhalcon\\Version\b(?!\\)'; Que = 'Phalcon\Version es Phalcon\Support\Version en Phalcon 5' }
)

function Get-PhpComentarios {
    <#
        De cada linea de -Lineas, los tramos que son comentario (@(inicio, fin),
        fin sin incluir): lo que va detras de // o de # (fuera de una cadena; #[
        es un atributo de PHP 8, no un comentario) y lo de dentro de /* */, aunque
        ocupe varias lineas. Lo de dentro de una cadena ('...' o "...", con sus \,
        aunque siga en la linea de abajo) no es comentario aunque lleve // (una
        URL). Devuelve una lista por linea. Con -Js, como en JavaScript: # no es
        comentario, y `...` tambien es una cadena.
    #>
    param([AllowEmptyCollection()][string[]]$Lineas = @(), [switch]$Js)
    $r = New-Object 'System.Collections.Generic.List[object]'
    $enBloque = $false; $comilla = [char]0
    # Se salta de un caracter que importa al siguiente (IndexOf), no uno a uno: en
    # PowerShell, mirar cada caracter de un proyecto entero tardaba segundos.
    $especiales = if ($Js) { [char[]]@("'", '"', '`', '/') } else { [char[]]@("'", '"', '#', '/') }
    foreach ($l in $Lineas) {
        $tramos = @(); $n = $l.Length; $i = 0; $ini = 0
        while ($i -lt $n) {
            if ($enBloque) {
                $fin = $l.IndexOf('*/', $i, [StringComparison]::Ordinal)
                if ($fin -lt 0) { break }
                $tramos += , @($ini, ($fin + 2)); $enBloque = $false; $i = $fin + 2; continue
            }
            if ($comilla -ne [char]0) {
                $i = $l.IndexOfAny([char[]]@('\', $comilla), $i)
                if ($i -lt 0) { break }
                if ($l[$i] -eq [char]'\') { $i += 2; continue }
                $comilla = [char]0; $i++; continue
            }
            $i = $l.IndexOfAny($especiales, $i)
            if ($i -lt 0) { break }
            $c = $l[$i]
            $sig = if ($i + 1 -lt $n) { $l[$i + 1] } else { [char]0 }
            if ($c -eq [char]"'" -or $c -eq [char]'"' -or ($Js -and $c -eq [char]'`')) { $comilla = $c; $i++; continue }
            if ((-not $Js -and $c -eq [char]'#' -and $sig -ne [char]'[') -or ($c -eq [char]'/' -and $sig -eq [char]'/')) { $tramos += , @($i, $n); break }
            if ($c -eq [char]'/' -and $sig -eq [char]'*') { $enBloque = $true; $ini = $i; $i += 2; continue }
            $i++
        }
        # Un /* que sigue abierto: hasta el final de esta, y en la de abajo desde el principio.
        if ($enBloque) { $tramos += , @($ini, $n) }
        $r.Add($tramos)
    }
    return , $r.ToArray()
}

function Test-PhpEnComentario {
    <# Si la posicion -Indice cae en alguno de -Tramos (de Get-PhpComentarios). #>
    param([object[]]$Tramos = @(), [int]$Indice)
    foreach ($t in $Tramos) { if ($Indice -ge $t[0] -and $Indice -lt $t[1]) { return $true } }
    return $false
}

function ConvertTo-PhpTextoLegible {
    <# Una linea leida byte a byte (Latin-1), para ensenarla: si es UTF-8, con sus tildes. #>
    param([AllowEmptyString()][string]$Linea)
    $b = [Text.Encoding]::GetEncoding(28591).GetBytes($Linea)
    try { return (New-Object System.Text.UTF8Encoding($false, $true)).GetString($b) } catch { return $Linea }
}

function Format-PhpRecorte {
    <#
        De una linea (que puede ser enorme: la de un .js minificado ocupa miles de
        caracteres), el trozo donde cambia: -Desde es donde empieza el cambio. Una
        corta sale entera, sin huecos alrededor.
    #>
    param([AllowEmptyString()][string]$Linea, [int]$Desde)
    $ini = [Math]::Max(0, $Desde - 40)
    $t = $Linea.Substring($ini, [Math]::Min(110, $Linea.Length - $ini)).Trim()
    return "$(if ($ini -gt 0) { '...' })$t$(if ($ini + 110 -lt $Linea.Length) { '...' })"
}

function Write-PhpCambios {
    <#
        Cada cambio de -Cambios (Archivo, Linea, Que, Antes y Despues): donde, y
        el antes (- en rojo) y el despues (+ en verde), con sus tildes y solo el
        trozo donde cambian. Lo ensenan la 83 (adaptar el codigo) y la 99 (la
        interfaz), antes de preguntar.
    #>
    param([AllowEmptyCollection()][object[]]$Cambios = @())
    foreach ($c in $Cambios) {
        $antes = ConvertTo-PhpTextoLegible -Linea $c.Antes; $despues = ConvertTo-PhpTextoLegible -Linea $c.Despues
        $k = 0; while ($k -lt $antes.Length -and $k -lt $despues.Length -and $antes[$k] -eq $despues[$k]) { $k++ }
        Write-Host "  $($c.Archivo):$($c.Linea)  ($($c.Que))" -ForegroundColor White
        Write-Host "    - $(Format-PhpRecorte -Linea $antes -Desde $k)" -ForegroundColor Red
        Write-Host "    + $(Format-PhpRecorte -Linea $despues -Desde $k)" -ForegroundColor Green
    }
}

function Get-PhpAdaptacion {
    <#
        Lo que se puede adaptar en el codigo de -Carpeta (sin vendor ni caches,
        Get-PhpArchivosDelProyecto): con -Phalcon, los nombres de Phalcon 4 que en
        la 5 son otros ($PhpPhalcon5Cambios); con -Dblib, cada 'dblib:' que tenga
        a 3 lineas como mucho la de 'sqlsrv:' comentada con //.

        Devuelve Cambios (Archivo, Linea, Antes, Despues y Que; una por linea,
        aunque cambie varias cosas, y de cada archivo en orden), AMano (Archivo,
        Linea y Que: lo que no sabe cambiar) y Avisos (Archivo, Linea y Que). Las
        lineas, tal cual estan en el archivo (byte a byte), sin el fin de linea.
    #>
    param([Parameter(Mandatory=$true)][string]$Carpeta, [switch]$Phalcon, [switch]$Dblib, [int]$Max = 5000)
    $raiz = $Carpeta.TrimEnd('\')
    $latin = [Text.Encoding]::GetEncoding(28591)
    $cambios = @(); $aMano = @(); $avisos = @()
    if (-not $Phalcon -and -not $Dblib) { return [PSCustomObject]@{ Cambios = $cambios; AMano = $aMano; Avisos = $avisos } }
    foreach ($f in @(Get-PhpArchivosDelProyecto -Carpeta $Carpeta -Max $Max)) {
        $texto = try { $latin.GetString([IO.File]::ReadAllBytes($f)) } catch { continue }
        # Solo se mira linea a linea lo que puede tener algo.
        $hay = ($Phalcon -and $texto -match '(?i)Phalcon\\|->register(Namespaces|Dirs|Classes|Files|Extensions)\b') -or ($Dblib -and $texto -match '(?i)[''"]dblib:')
        if (-not $hay) { continue }
        $rel = $f.Substring($raiz.Length + 1)
        $lineas = $texto.Split([char]"`n")
        for ($i = 0; $i -lt $lineas.Count; $i++) { $lineas[$i] = $lineas[$i].TrimEnd([char]"`r") }
        $coment = Get-PhpComentarios -Lineas $lineas
        $nuevas = @{}; $ques = @{}

        if ($Phalcon) {
            for ($i = 0; $i -lt $lineas.Count; $i++) {
                $l = $lineas[$i]
                # Las expresiones de cada cambio, solo en las lineas que pueden
                # tener alguno (las demas eran miles de llamadas para nada).
                if ($l -notmatch '(?i)Phalcon\\|->register') { continue }
                foreach ($c in $PhpPhalcon5Cambios) {
                    # De derecha a izquierda: cambiar una no mueve las de antes.
                    $ms = @([regex]::Matches($l, $c.P, 'IgnoreCase') | Where-Object { -not (Test-PhpEnComentario -Tramos $coment[$i] -Indice $_.Index) })
                    if (-not $ms.Count) { continue }
                    [array]::Reverse($ms)
                    foreach ($m in $ms) { $l = $l.Substring(0, $m.Index) + $c.Por + $l.Substring($m.Index + $m.Length) }
                    if (-not $ques.ContainsKey($i)) { $ques[$i] = @() }
                    $ques[$i] += $c.Que
                }
                if ($l -ne $lineas[$i]) { $nuevas[$i] = $l }
                foreach ($a in $PhpPhalcon5AMano) {
                    $m = [regex]::Match($lineas[$i], $a.P, 'IgnoreCase')
                    if ($m.Success -and -not (Test-PhpEnComentario -Tramos $coment[$i] -Indice $m.Index)) { $aMano += [PSCustomObject]@{ Archivo = $rel; Linea = $i + 1; Que = $a.Que } }
                }
            }
        }

        if ($Dblib) {
            $usadas = @{}
            for ($i = 0; $i -lt $lineas.Count; $i++) {
                $m = [regex]::Match($lineas[$i], '[''"]dblib:', 'IgnoreCase')
                if (-not $m.Success -or (Test-PhpEnComentario -Tramos $coment[$i] -Indice $m.Index)) { continue }
                $alt = $null
                for ($j = [Math]::Max(0, $i - 3); $j -le [Math]::Min($lineas.Count - 1, $i + 3); $j++) {
                    if ($j -ne $i -and -not $usadas.ContainsKey($j) -and $lineas[$j] -match '^\s*//' -and $lineas[$j] -match '[''"]sqlsrv:') { $alt = $j; break }
                }
                if ($null -eq $alt -or $nuevas.ContainsKey($i)) {
                    $aMano += [PSCustomObject]@{ Archivo = $rel; Linea = $i + 1; Que = "'dblib:' sin la de 'sqlsrv:' comentada al lado: cambiala a mano (sqlsrv:server=host,puerto;Database=base)" }
                    continue
                }
                $usadas[$alt] = $true
                $nuevas[$alt] = $lineas[$alt] -replace '^(\s*)//[ \t]?', '$1'
                $ques[$alt] = @("la de 'sqlsrv:', que estaba comentada (en PHP para Windows no hay 'dblib:')")
                $nuevas[$i] = $lineas[$i] -replace '^(\s*)', '$1//'
                $ques[$i] = @("la de 'dblib:', comentada")
                $conPuerto = $lineas[$i] -match '(?i)dblib:host=[^;''"]*:'
                $sqlsrvConPuerto = $lineas[$alt] -match '(?i)server=[^;''"]*,'
                if ($conPuerto -and -not $sqlsrvConPuerto) {
                    $avisos += [PSCustomObject]@{ Archivo = $rel; Linea = $alt + 1; Que = "la de 'dblib:' lleva el puerto (host:puerto) y la de 'sqlsrv:' no: si tu SQL Server no esta en el de siempre (1433), ponlo con coma, server=host,puerto" }
                }
            }
        }

        foreach ($i in @($nuevas.Keys | Sort-Object)) {
            $cambios += [PSCustomObject]@{ Archivo = $rel; Linea = $i + 1; Antes = $lineas[$i]; Despues = $nuevas[$i]; Que = (@($ques[$i] | Select-Object -Unique) -join '; ') }
        }
    }
    return [PSCustomObject]@{ Cambios = $cambios; AMano = $aMano; Avisos = $avisos }
}

function Get-PhpInterfazArchivos {
    <#
        Los .js y .json de una interfaz (-Carpeta), sin sus librerias (lib, libs,
        bower_components, node_modules, vendor) ni .git: donde esta su
        configuracion. -Max como mucho.
    #>
    param([Parameter(Mandatory=$true)][string]$Carpeta, [int]$Max = 5000)
    return Get-PhpArchivosDeCarpeta -Carpeta $Carpeta -Extensiones @('.js', '.json') -Max $Max `
        -Fuera @('lib', 'libs', 'bower_components', 'node_modules', 'vendor', '.git')
}

# Una direccion de una API en la configuracion de una interfaz: con su puerto
# (las que no lo llevan, como el inicio de sesion o la Intranet, no son APIs).
$PhpInterfazUrl = '(?i)\b(https?)://([A-Za-z0-9.-]+):(\d{1,5})(?=[/''"`\s?#,;)]|$)'

function Get-PhpInterfazDirecciones {
    <#
        Las direcciones de APIs ($PhpInterfazUrl: con puerto) de la interfaz
        -Carpeta (sus .js y .json, Get-PhpInterfazArchivos), sin las comentadas.
        De cada una: Archivo (relativo), Linea, Texto (la linea, byte a byte),
        Indice, Largo, Esquema, Host (en minusculas) y Puerto. La interfaz se lee
        una vez: de aqui salen a que servidores llama (Get-PhpInterfazServidores)
        y que cambiar (Get-PhpInterfazCambios). La 99 la leia y analizaba dos
        veces en cada arranque.
    #>
    param([Parameter(Mandatory=$true)][string]$Carpeta, [int]$Max = 5000)
    $raiz = $Carpeta.TrimEnd('\')
    $latin = [Text.Encoding]::GetEncoding(28591)
    $r = New-Object 'System.Collections.Generic.List[object]'
    foreach ($f in @(Get-PhpInterfazArchivos -Carpeta $raiz -Max $Max)) {
        $texto = try { $latin.GetString([IO.File]::ReadAllBytes($f)) } catch { continue }
        if ($texto -notmatch $PhpInterfazUrl) { continue }
        $lineas = $texto.Split([char]"`n")
        for ($i = 0; $i -lt $lineas.Count; $i++) { $lineas[$i] = $lineas[$i].TrimEnd([char]"`r") }
        $coment = Get-PhpComentarios -Lineas $lineas -Js
        $rel = $f.Substring($raiz.Length + 1)
        for ($i = 0; $i -lt $lineas.Count; $i++) {
            if ($lineas[$i].IndexOf('://', [StringComparison]::Ordinal) -lt 0) { continue }
            foreach ($m in [regex]::Matches($lineas[$i], $PhpInterfazUrl)) {
                if (Test-PhpEnComentario -Tramos $coment[$i] -Indice $m.Index) { continue }
                $r.Add([PSCustomObject]@{ Archivo = $rel; Linea = $i + 1; Texto = $lineas[$i]; Indice = $m.Index; Largo = $m.Length; Esquema = $m.Groups[1].Value; Host = $m.Groups[2].Value.ToLowerInvariant(); Puerto = [int]$m.Groups[3].Value })
            }
        }
    }
    return $r.ToArray()
}

function Get-PhpInterfazServidores {
    <#
        A que servidores llama la interfaz (-Carpeta) aparte de los de este
        equipo: de cada uno, Host y Direcciones (cuantas). Solo las direcciones
        con puerto (las APIs) que no son de un servicio de este equipo (-Puertos)
        ni ya de 127.0.0.1 o localhost, y sin lo comentado. -Direcciones, si ya
        se leyeron (Get-PhpInterfazDirecciones): asi no se vuelve a leer.
    #>
    param([Parameter(Mandatory=$true)][string]$Carpeta, [int[]]$Puertos = @(), [int]$Max = 5000, [object[]]$Direcciones)
    if (-not $PSBoundParameters.ContainsKey('Direcciones')) { $Direcciones = Get-PhpInterfazDirecciones -Carpeta $Carpeta -Max $Max }
    $cuenta = [ordered]@{}
    foreach ($d in @($Direcciones)) {
        if ($d.Host -in @('127.0.0.1', 'localhost') -or $Puertos -contains $d.Puerto) { continue }
        $cuenta[$d.Host] = 1 + $(if ($cuenta.Contains($d.Host)) { $cuenta[$d.Host] } else { 0 })
    }
    return @($cuenta.Keys | ForEach-Object { [PSCustomObject]@{ Host = $_; Direcciones = $cuenta[$_] } })
}

function Get-PhpInterfazCambios {
    <#
        Lo que hay que cambiar en la interfaz de un sistema (-Carpeta: la web
        estatica que llama a sus APIs; 99), en sus .js y .json
        (Get-PhpInterfazArchivos), sin tocar lo comentado:
          - cada direccion http(s)://<servidor>:<puerto> cuyo puerto es el de un
            servicio de -Servicios (puerto -> nombre) pasa a
            http://127.0.0.1:<puerto> (este equipo; php -S no habla https);
          - y la de un servidor de -Servidores (servidor -> otro) pasa a ese otro,
            con su mismo puerto y su http o https.
        Las demas no se tocan. Devuelve cambios como Get-PhpAdaptacion (Archivo,
        Linea, Antes, Despues, Que), para Invoke-PhpAdaptacion. -Direcciones, si
        ya se leyeron (Get-PhpInterfazDirecciones): asi no se vuelve a leer.
    #>
    param([Parameter(Mandatory=$true)][string]$Carpeta, [hashtable]$Servicios = @{}, [hashtable]$Servidores = @{}, [int]$Max = 5000, [object[]]$Direcciones)
    $cambios = @()
    $mapa = @{}
    foreach ($k in @($Servidores.Keys)) { if ("$($Servidores[$k])" -and "$($Servidores[$k])" -ne "$k") { $mapa["$k".ToLowerInvariant()] = "$($Servidores[$k])" } }
    if (-not $Servicios.Count -and -not $mapa.Count) { return $cambios }
    if (-not $PSBoundParameters.ContainsKey('Direcciones')) { $Direcciones = Get-PhpInterfazDirecciones -Carpeta $Carpeta -Max $Max }
    # Las de una misma linea van seguidas: se cambian juntas, de derecha a
    # izquierda (cambiar una no mueve las de antes).
    $todas = @($Direcciones); $k = 0
    while ($k -lt $todas.Count) {
        $j = $k
        while ($j + 1 -lt $todas.Count -and $todas[$j + 1].Archivo -eq $todas[$k].Archivo -and $todas[$j + 1].Linea -eq $todas[$k].Linea) { $j++ }
        $antes = $todas[$k].Texto; $l = $antes; $ques = @()
        for ($x = $j; $x -ge $k; $x--) {
            $d = $todas[$x]
            if ($d.Host -in @('127.0.0.1', 'localhost')) { continue }
            if ($Servicios.ContainsKey($d.Puerto)) { $por = "http://127.0.0.1:$($d.Puerto)"; $ques += "a tu $($Servicios[$d.Puerto]) de este equipo (:$($d.Puerto))" }
            elseif ($mapa.ContainsKey($d.Host)) { $por = "$($d.Esquema)://$($mapa[$d.Host]):$($d.Puerto)"; $ques += "al servidor $($mapa[$d.Host]) (antes $($d.Host))" }
            else { continue }
            $l = $l.Substring(0, $d.Indice) + $por + $l.Substring($d.Indice + $d.Largo)
        }
        if ($l -ne $antes) {
            [array]::Reverse($ques)
            $cambios += [PSCustomObject]@{ Archivo = $todas[$k].Archivo; Linea = $todas[$k].Linea; Antes = $antes; Despues = $l; Que = (@($ques | Select-Object -Unique) -join '; ') }
        }
        $k = $j + 1
    }
    return $cambios
}

function Get-PhpInterfazServidoresGuardados {
    <#
        Lo que se dijo para cada servidor de la interfaz -Interfaz (99): servidor ->
        al que va (el mismo, si se dijo que se quedara). Sin mirar mayusculas.
    #>
    param([Parameter(Mandatory=$true)][string]$Interfaz, [string]$Archivo = $PhpInterfazServidoresArchivo)
    $r = @{}
    if (-not (Test-Path -LiteralPath $Archivo -PathType Leaf)) { return $r }
    $k = $Interfaz.TrimEnd('\')
    foreach ($l in [IO.File]::ReadAllLines($Archivo)) {
        $c = @($l -split "`t")
        if ($c.Count -eq 3 -and $c[0].TrimEnd('\') -eq $k -and $c[1] -and $c[2]) { $r[$c[1].ToLowerInvariant()] = $c[2] }
    }
    return $r
}

function Set-PhpInterfazServidorGuardado {
    <#
        Apunta que las APIs de la interfaz -Interfaz que iban a -Viejo van a -Nuevo
        (el mismo: que se queden). Tambien que -Nuevo se queda: cuando la interfaz
        ya llama a -Nuevo, no se vuelve a preguntar.
    #>
    param([Parameter(Mandatory=$true)][string]$Interfaz, [Parameter(Mandatory=$true)][string]$Viejo, [Parameter(Mandatory=$true)][string]$Nuevo, [string]$Archivo = $PhpInterfazServidoresArchivo)
    $k = $Interfaz.TrimEnd('\'); $v = $Viejo.ToLowerInvariant(); $n = $Nuevo.Trim()
    $lineas = @()
    if (Test-Path -LiteralPath $Archivo -PathType Leaf) {
        $lineas = @([IO.File]::ReadAllLines($Archivo) | Where-Object { $c = @($_ -split "`t"); -not ($c.Count -eq 3 -and $c[0].TrimEnd('\') -eq $k -and $c[1] -in @($v, $n.ToLowerInvariant())) })
    }
    $lineas += "$k`t$v`t$n"
    if ($n.ToLowerInvariant() -ne $v) { $lineas += "$k`t$($n.ToLowerInvariant())`t$n" }
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    [IO.File]::WriteAllLines($Archivo, [string[]]$lineas, (New-Object System.Text.UTF8Encoding($false)))
}

function Test-PhpNombreServidor {
    <# Si -Texto es un servidor (un nombre o una IP, sin puerto ni http). #>
    param([AllowEmptyString()][string]$Texto)
    return ("$Texto" -match '^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$')
}

function Resolve-PhpInterfazServidores {
    <#
        A que servidor van las APIs de la interfaz -Interfaz que no estan en este
        equipo (no son de -Puertos): servidor de la interfaz -> al que van, solo
        los que cambian. Lo dicho antes vale sin preguntar (-CambiarServidor
        vuelve a preguntarlo); lo que no se sabe se pregunta con -Preguntar (con
        -Apuntar no: se quedan donde estan) y se recuerda. Intro es lo de antes, o
        el mismo; lo que no es un servidor (con http o con puerto) se dice, y se
        quedan donde estan.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Interfaz,
        [AllowEmptyCollection()][int[]]$Puertos = @(),
        [switch]$CambiarServidor,
        [switch]$Apuntar,
        [scriptblock]$Preguntar = { param($p) Read-KitTexto -Pregunta $p },
        [string]$Archivo = $PhpInterfazServidoresArchivo,
        [object[]]$Direcciones
    )
    if (-not $PSBoundParameters.ContainsKey('Direcciones')) { $Direcciones = Get-PhpInterfazDirecciones -Carpeta $Interfaz }
    $guardados = Get-PhpInterfazServidoresGuardados -Interfaz $Interfaz -Archivo $Archivo
    $nuevos = @{}
    foreach ($h in @(Get-PhpInterfazServidores -Carpeta $Interfaz -Puertos $Puertos -Direcciones $Direcciones)) {
        $dicho = $guardados[$h.Host]
        if ($dicho -and -not $CambiarServidor) { if ($dicho -ne $h.Host) { $nuevos[$h.Host] = $dicho }; continue }
        if ($Apuntar) { continue }
        $r = & $Preguntar "Las demas APIs de la interfaz ($($h.Direcciones) direcciones) van a $($h.Host). A que servidor? [Intro = $(if ($dicho) { $dicho } else { 'ese mismo' })]"
        if (-not $r) { $r = if ($dicho) { $dicho } else { $h.Host } }
        if (-not (Test-PhpNombreServidor $r)) { Write-Host "  '$r' no es un servidor (un nombre o una IP, sin http ni puerto): se quedan en $($h.Host)." -ForegroundColor Yellow; $r = $h.Host }
        Set-PhpInterfazServidorGuardado -Interfaz $Interfaz -Viejo $h.Host -Nuevo $r -Archivo $Archivo
        if ($r -ne $h.Host) { $nuevos[$h.Host] = $r }
    }
    return $nuevos
}

function Invoke-PhpAdaptacion {
    <#
        Aplica -Cambios (de Get-PhpAdaptacion) en -Carpeta. Antes, copia cada
        archivo que va a cambiar a una carpeta nueva de -Base (<proyecto>-<fecha>)
        con un adaptacion.txt (la carpeta del proyecto y, de cada archivo, el
        SHA-256 de como queda: para deshacerlo sin pisar lo que se cambie despues).
        Cada linea se cambia solo si sigue siendo la que se ensenio (Antes); si en
        un archivo alguna ya no lo es, ese archivo no se toca. Byte a byte: lo
        demas queda igual (tildes, BOM, fines de linea).

        Devuelve Copia (la carpeta; $null si no se cambio nada), Archivos (los
        cambiados, relativos) y NoTocados (los que habian cambiado).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Carpeta,
        [AllowEmptyCollection()][object[]]$Cambios = @(),
        [string]$Base = $PhpAdaptarCopias,
        [int]$MaxCopias = $PhpAdaptarCopiasMax,
        [datetime]$Ahora = (Get-Date)
    )
    $latin = [Text.Encoding]::GetEncoding(28591)
    $raiz = $Carpeta.TrimEnd('\')
    $dest = Get-KitCopiaLibre -Carpeta $Base -Nombre ((Split-Path -Leaf $raiz) + '-' + $Ahora.ToString('yyyyMMdd-HHmmss'))
    $hechos = @(); $noTocados = @(); $manifiesto = @("proyecto`t$raiz")
    foreach ($g in @($Cambios | Group-Object Archivo)) {
        $f = Join-Path $raiz $g.Name
        if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { $noTocados += $g.Name; continue }
        $bytes = [IO.File]::ReadAllBytes($f)
        $trozos = $latin.GetString($bytes).Split([char]"`n")
        $vale = $true
        foreach ($c in $g.Group) {
            $k = $c.Linea - 1
            if ($k -ge $trozos.Count -or $trozos[$k].TrimEnd([char]"`r") -cne $c.Antes) { $vale = $false; break }
            $cr = if ($trozos[$k].EndsWith("`r")) { "`r" } else { '' }
            $trozos[$k] = $c.Despues + $cr
        }
        if (-not $vale) { $noTocados += $g.Name; continue }
        $copia = Join-Path $dest $g.Name
        New-Item -ItemType Directory -Path (Split-Path -Parent $copia) -Force | Out-Null
        [IO.File]::WriteAllBytes($copia, $bytes)
        $nuevo = $latin.GetBytes(($trozos -join "`n"))
        [IO.File]::WriteAllBytes($f, $nuevo)
        $sha = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($nuevo)).Replace('-', '')
        $manifiesto += "$($g.Name)`t$sha"
        $hechos += $g.Name
    }
    if (-not $hechos.Count) { return [PSCustomObject]@{ Copia = $null; Archivos = @(); NoTocados = $noTocados } }
    [IO.File]::WriteAllLines((Join-Path $dest 'adaptacion.txt'), [string[]]$manifiesto, (New-Object System.Text.UTF8Encoding($false)))
    $viejas = @(Get-ChildItem -LiteralPath $Base -Directory | Sort-Object LastWriteTimeUtc -Descending | Select-Object -Skip $MaxCopias)
    foreach ($v in $viejas) { Remove-Item -LiteralPath $v.FullName -Recurse -Force -ErrorAction SilentlyContinue }
    return [PSCustomObject]@{ Copia = $dest; Archivos = $hechos; NoTocados = $noTocados }
}

function Get-PhpAdaptacionPendiente {
    <#
        La ultima adaptacion de -Carpeta que no se ha deshecho: Copia (su
        carpeta en -Base), Fecha y Archivos (relativo, SHA-256 de como lo dejo el
        kit y Nuevo: si no existia antes). $null si no hay.
    #>
    param([Parameter(Mandatory=$true)][string]$Carpeta, [string]$Base = $PhpAdaptarCopias)
    if (-not (Test-Path -LiteralPath $Base -PathType Container)) { return $null }
    $raiz = $Carpeta.TrimEnd('\')
    foreach ($d in @(Get-ChildItem -LiteralPath $Base -Directory | Sort-Object Name -Descending)) {
        $m = Join-Path $d.FullName 'adaptacion.txt'
        if (-not (Test-Path -LiteralPath $m -PathType Leaf)) { continue }
        $lineas = @([IO.File]::ReadAllLines($m))
        if (-not $lineas.Count -or ($lineas[0] -split "`t", 2)[1] -ne $raiz) { continue }
        $archivos = @($lineas | Select-Object -Skip 1 | Where-Object { $_ -match "`t" } | ForEach-Object { $p = $_ -split "`t"; [PSCustomObject]@{ Archivo = $p[0]; Sha = $p[1]; Nuevo = ($p.Count -gt 2 -and $p[2] -eq 'nuevo') } })
        return [PSCustomObject]@{ Copia = $d.FullName; Fecha = (Get-Item -LiteralPath $m).LastWriteTime; Archivos = $archivos }
    }
    return $null
}

function Restore-PhpAdaptacion {
    <#
        Deja como estaban los archivos de la ultima adaptacion de -Carpeta
        (Get-PhpAdaptacionPendiente): los que siguen como los dejo el kit (mismo
        SHA-256) vuelven a su copia, y los que no existian (los creo el kit) se
        quitan; los que se cambiaron despues no se tocan. Esa copia queda como
        deshecha (adaptacion-deshecha.txt) y no se vuelve a usar. Devuelve Copia,
        Restaurados (tambien los quitados), Borrados (los quitados) y
        CambiadosDespues; $null si no habia ninguna.
    #>
    param([Parameter(Mandatory=$true)][string]$Carpeta, [string]$Base = $PhpAdaptarCopias)
    $p = Get-PhpAdaptacionPendiente -Carpeta $Carpeta -Base $Base
    if (-not $p) { return $null }
    $raiz = $Carpeta.TrimEnd('\')
    $restaurados = @(); $borrados = @(); $cambiados = @()
    foreach ($a in $p.Archivos) {
        $f = Join-Path $raiz $a.Archivo
        $ahora = if (Test-Path -LiteralPath $f -PathType Leaf) { (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash } else { '' }
        if ($ahora -ne $a.Sha) { $cambiados += $a.Archivo; continue }
        if ($a.Nuevo) { Remove-Item -LiteralPath $f -Force; $borrados += $a.Archivo }
        else { Copy-Item -LiteralPath (Join-Path $p.Copia $a.Archivo) -Destination $f -Force }
        $restaurados += $a.Archivo
    }
    Move-Item -LiteralPath (Join-Path $p.Copia 'adaptacion.txt') -Destination (Join-Path $p.Copia 'adaptacion-deshecha.txt') -Force
    return [PSCustomObject]@{ Copia = $p.Copia; Restaurados = $restaurados; Borrados = $borrados; CambiadosDespues = $cambiados }
}

function Restore-PhpAdaptacionTodas {
    <#
        Deshace todas las veces que el kit cambio -Carpeta (Restore-PhpAdaptacion),
        de la ultima a la primera: la 99 apunta la interfaz a este equipo y despues
        a otro servidor, y la 97 escribe las conexiones mas de una vez. -Max como
        mucho, por si acaso. Devuelve lo de cada una, en ese orden (vacio si no
        habia nada).
    #>
    param([Parameter(Mandatory=$true)][string]$Carpeta, [string]$Base = $PhpAdaptarCopias, [int]$Max = 20)
    $r = @()
    while ($r.Count -lt $Max -and ($d = Restore-PhpAdaptacion -Carpeta $Carpeta -Base $Base)) { $r += $d }
    return $r
}
