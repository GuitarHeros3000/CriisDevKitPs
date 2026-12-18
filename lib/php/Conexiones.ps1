#Requires -Version 5.1
<#
    PHP: las conexiones a base de datos de un proyecto, en su config.json (97, b):
    a que servidor, puerto, base, usuario y clave pregunta cada API. Se preguntan,
    se recuerdan (las claves, cifradas con la cuenta de Windows, como la 97 y la
    98) y se escriben en su config.json con una copia para deshacerlo; las claves
    nunca se ensenan.

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).

    Una conexion es una seccion del config.json (un objeto) con dbname, username
    o password. Si el codigo usa como conexion una seccion que el config.json no
    tiene (lee sus campos, $config->db->dbname, o se la pasa entera a un
    adaptador de base de datos), se puede crear (con host, port, dbname, username
    y password); lo demas que lea ($config->apiUrl) no es una conexion. Al
    escribir: si solo cambian valores, se cambian en su sitio (lo demas del
    archivo queda igual); si hay que crear secciones, el archivo se reescribe
    entero, ordenado. Siempre en UTF-8, que es lo que lee json_decode.
#>

$PhpConexionCampos = @('host', 'port', 'dbname', 'username', 'password')

function Get-PhpConexionesDelProyecto {
    <#
        Las conexiones de -Proyecto: Secciones (las de su config.json: Nombre,
        Campos -los que tiene de host, port, dbname, username y password, en su
        orden-, Valores -campo -> texto- y Vacios -los que estan vacios-), Faltan
        (las que su codigo usa como conexion y no estan: lee sus campos,
        $config->X->dbname o get('config')->X->username, o la pasa entera a un
        adaptador en esa linea, new DbAdapter($config->X->toArray())) y Error (sin
        config.json, o no es JSON).
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    $r = [PSCustomObject]@{ Secciones = @(); Faltan = @(); Error = $null }
    $f = Join-Path $Proyecto 'config.json'
    $j = $null
    if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { $r.Error = 'no tiene config.json' }
    else {
        $texto = [IO.File]::ReadAllText($f)
        $j = if ([string]::IsNullOrWhiteSpace($texto)) { New-Object 'System.Collections.Generic.Dictionary[string,object]' } else { ConvertFrom-PhpJson -Texto $texto }
        if ($j -isnot [System.Collections.IDictionary]) { $r.Error = 'su config.json no es JSON valido'; $j = $null }
    }
    if ($j) {
        foreach ($k in @($j.Keys)) {
            $v = $j[$k]
            if ($v -isnot [System.Collections.IDictionary]) { continue }
            $campos = @($v.Keys | Where-Object { $PhpConexionCampos -contains $_ })
            if (-not @($campos | Where-Object { $_ -in @('dbname', 'username', 'password') }).Count) { continue }
            $valores = [ordered]@{}
            foreach ($c in $campos) { $valores[$c] = if ($null -eq $v[$c]) { '' } else { "$($v[$c])" } }
            $r.Secciones += [PSCustomObject]@{ Nombre = $k; Campos = $campos; Valores = $valores; Vacios = @($campos | Where-Object { -not $valores[$_] }) }
        }
    }
    # Lo que el codigo usa como conexion: $config->X (o get('config')->X) con uno
    # de sus campos detras (->dbname...), o entera ($config->X->toArray(), o
    # $config->X cerrando el parentesis) para un adaptador de base de datos en la
    # misma linea. Antes contaba cualquier $config->X, y la 97 ofrecia crear con
    # usuario y clave una URL ($config->apiUrl).
    $lee = "(?:\`$config|get\(\s*['""]config['""]\s*\))->(?<n>\w+)(?!\w)(?:->(?<campo>\w+)|(?<cierra>\s*\)))?"
    $adaptador = '(?i)\bpdo|\bdb\\?adapter|\b(mysql|postgresql|sqlite|sqlsrv)\b'
    $leidas = @()
    foreach ($a in @(Get-PhpArchivosDelProyecto -Carpeta $Proyecto)) {
        $t = try { [IO.File]::ReadAllText($a) } catch { '' }
        foreach ($linea in ($t -split "`n")) {
            $conAdaptador = $linea -match $adaptador
            foreach ($m in [regex]::Matches($linea, $lee)) {
                $n = $m.Groups['n'].Value; $campo = $m.Groups['campo'].Value
                $entera = $m.Groups['cierra'].Success -or $campo -eq 'toArray'
                $esConexion = ($campo -and $PhpConexionCampos -contains $campo) -or ($conAdaptador -and $entera)
                if ($esConexion -and $PhpConexionCampos -notcontains $n -and $leidas -notcontains $n) { $leidas += $n }
            }
        }
    }
    $tiene = if ($j) { @($j.Keys) } else { @() }
    $r.Faltan = @($leidas | Where-Object { $tiene -notcontains $_ })
    return $r
}

# Los puertos de siempre de cada tipo de base, por como empieza su DSN.
$PhpBasePuertos = [ordered]@{ pgsql = 5432; sqlsrv = 1433; dblib = 1433; mysql = 3306 }

function Get-PhpMotoresDelCodigo {
    <# Los tipos de base que usa el codigo de -Proyecto, por como empiezan sus DSN ('pgsql:', 'sqlsrv:', 'dblib:', 'mysql:'), sin los comentados. #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    $vistos = [ordered]@{}
    foreach ($f in @(Get-PhpArchivosDelProyecto -Carpeta $Proyecto)) {
        $t = try { [IO.File]::ReadAllText($f) } catch { '' }
        foreach ($m in [regex]::Matches($t, "(?i)['""](pgsql|sqlsrv|dblib|mysql):")) {
            if (-not (Test-PhpLineaComentada -Texto $t -Indice $m.Index)) { $vistos[$m.Groups[1].Value.ToLowerInvariant()] = $true }
        }
    }
    return @($vistos.Keys)
}

function Get-PhpConexionDestino {
    <#
        A que servidor y puertos probar una conexion: de -Servidor (el host, que
        puede llevar el puerto: "srv,1433", como SQL Server, o "srv:5432") y de
        -Puerto; sin puerto, los de siempre de -Motores (los tipos de base de su
        codigo), o los de todos si no se sabe. Devuelve Servidor, Puertos e
        Instancia (de un "srv\INSTANCIA" de SQL Server, que puede no estar en el
        1433).
    #>
    param([AllowEmptyString()][string]$Servidor, [AllowEmptyString()][string]$Puerto, [AllowEmptyCollection()][string[]]$Motores = @())
    $s = "$Servidor".Trim(); $p = "$Puerto".Trim(); $instancia = $null
    if ($s -match '^(.+?)[,:](\d{1,5})$') { $s = $Matches[1]; if (-not $p) { $p = $Matches[2] } }
    if ($s -match '^([^\\]+)\\(.+)$') { $s = $Matches[1]; $instancia = $Matches[2] }
    $puertos = @()
    if ($p -match '^\d{1,5}$') { $puertos = @([int]$p) }
    else { $puertos = @($Motores | Where-Object { $PhpBasePuertos.Contains($_) } | ForEach-Object { $PhpBasePuertos[$_] } | Select-Object -Unique) }
    if (-not $puertos.Count) { $puertos = @($PhpBasePuertos.Values | Select-Object -Unique) }
    return [PSCustomObject]@{ Servidor = $s; Puertos = $puertos; Instancia = $instancia }
}

function Test-PhpPuertoAbierto {
    <# Si algo escucha en -Puerto de -Servidor: una conexion TCP, sin mandar nada, de -TimeoutMs como mucho. #>
    param([Parameter(Mandatory=$true)][string]$Servidor, [Parameter(Mandatory=$true)][int]$Puerto, [int]$TimeoutMs = 3000)
    $c = New-Object System.Net.Sockets.TcpClient
    try {
        $a = $c.BeginConnect($Servidor, $Puerto, $null, $null)
        if (-not $a.AsyncWaitHandle.WaitOne($TimeoutMs)) { return $false }
        $c.EndConnect($a)
        return $true
    }
    catch { return $false }
    finally { $c.Close() }
}

function Test-PhpConexionAlcanzable {
    <#
        Si el servidor de una conexion contesta (Get-PhpConexionDestino): sus
        puertos, hasta que uno conteste. Devuelve Servidor, Puertos, EnPuerto (el
        que contesto, o $null) e Instancia. Solo eso: el usuario y la clave no se
        prueban (para eso habria que saber el tipo de cada base y su DSN entero, y
        una opcion de cifrado haria fallar una clave buena). -Probar, sin red.
    #>
    param(
        [AllowEmptyString()][string]$Servidor,
        [AllowEmptyString()][string]$Puerto,
        [AllowEmptyCollection()][string[]]$Motores = @(),
        [scriptblock]$Probar = { param($s, $p) Test-PhpPuertoAbierto -Servidor $s -Puerto $p }
    )
    $d = Get-PhpConexionDestino -Servidor $Servidor -Puerto $Puerto -Motores $Motores
    $en = $null
    if ($d.Servidor) { foreach ($p in $d.Puertos) { if (& $Probar $d.Servidor $p) { $en = $p; break } } }
    return [PSCustomObject]@{ Servidor = $d.Servidor; Puertos = $d.Puertos; EnPuerto = $en; Instancia = $d.Instancia }
}

function Test-PhpConexionesAEscribir {
    <#
        Antes de escribir (97, b): de cada seccion de -Secciones que se va a
        escribir (esta en -Valores: seccion -> campos que cambian), si contesta su
        servidor, con su host y su puerto como quedaran (Test-PhpConexionAlcanzable).
        Devuelve Seccion, Servidor, Puertos, EnPuerto e Instancia. Las que no
        tienen servidor, no.
    #>
    param(
        [AllowEmptyCollection()][object[]]$Secciones = @(),
        [hashtable]$Valores = @{},
        [AllowEmptyCollection()][string[]]$Motores = @(),
        [scriptblock]$Probar
    )
    foreach ($s in $Secciones) {
        if (-not $Valores.ContainsKey($s.Nombre)) { continue }
        $v = $Valores[$s.Nombre]
        $servidor = if ($v.Contains('host')) { "$($v['host'])" } else { "$($s.Valores['host'])" }
        $puerto = if ($v.Contains('port')) { "$($v['port'])" } else { "$($s.Valores['port'])" }
        if (-not $servidor) { continue }
        $prueba = @{ Servidor = $servidor; Puerto = $puerto; Motores = $Motores }
        if ($Probar) { $prueba.Probar = $Probar }
        $a = Test-PhpConexionAlcanzable @prueba
        [PSCustomObject]@{ Seccion = $s.Nombre; Servidor = $a.Servidor; Puertos = $a.Puertos; EnPuerto = $a.EnPuerto; Instancia = $a.Instancia }
    }
}

function Get-PhpConexionesGuardadas {
    <#
        Lo que se contesto para las conexiones de -Proyecto: "seccion|campo" ->
        valor; las claves, descifradas (o $null si no se pueden: de otro usuario
        de Windows). No sale de quien lo pide.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [string]$Archivo = $PhpConexionesArchivo)
    $r = @{}
    if (-not (Test-Path -LiteralPath $Archivo -PathType Leaf)) { return $r }
    $k = $Proyecto.TrimEnd('\')
    foreach ($l in [IO.File]::ReadAllLines($Archivo)) {
        $c = @($l -split "`t", 4)
        if ($c.Count -ne 4 -or $c[0].TrimEnd('\') -ne $k) { continue }
        $r["$($c[1])|$($c[2])"] = if ($c[3].StartsWith('dpapi:')) { Get-PhpVariableValor -Guardado $c[3] } else { $c[3] }
    }
    return $r
}

function Set-PhpConexionGuardada {
    <#
        Recuerda el -Valor del campo -Campo de la conexion -Seccion de -Proyecto
        (el password, cifrado con la cuenta de Windows, "dpapi:"). Uno por campo.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)][string]$Seccion,
        [Parameter(Mandatory=$true)][string]$Campo,
        [Parameter(Mandatory=$true)][AllowEmptyString()][string]$Valor,
        [string]$Archivo = $PhpConexionesArchivo
    )
    if ("$Seccion$Campo$Valor" -match "[`t`r`n]") { throw 'Ni la seccion, ni el campo, ni el valor pueden llevar tabuladores o saltos de linea.' }
    $k = $Proyecto.TrimEnd('\')
    $guardado = if ($Campo -eq 'password' -and $Valor) { Protect-PhpClave -Texto $Valor } else { $Valor }
    $lineas = @()
    if (Test-Path -LiteralPath $Archivo -PathType Leaf) {
        $lineas = @([IO.File]::ReadAllLines($Archivo) | Where-Object { $c = @($_ -split "`t", 4); -not ($c.Count -eq 4 -and $c[0].TrimEnd('\') -eq $k -and $c[1] -eq $Seccion -and $c[2] -eq $Campo) })
    }
    $lineas += "$k`t$Seccion`t$Campo`t$guardado"
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    [IO.File]::WriteAllLines($Archivo, [string[]]$lineas, (New-Object System.Text.UTF8Encoding($false)))
}

function ConvertTo-PhpJsonOrdenado {
    <# Un JSON (diccionarios, listas y valores) en texto con sangria de 4, como lo escribe una persona. #>
    param($Valor, [int]$Nivel = 0)
    $js = New-PhpJsonSerializer
    $sangria = ' ' * (4 * ($Nivel + 1)); $cierre = ' ' * (4 * $Nivel)
    if ($Valor -is [System.Collections.IDictionary]) {
        if (-not $Valor.Count) { return '{}' }
        $partes = @(foreach ($k in @($Valor.Keys)) { "$sangria$($js.Serialize([string]$k)): $(ConvertTo-PhpJsonOrdenado -Valor $Valor[$k] -Nivel ($Nivel + 1))" })
        return "{`r`n$($partes -join ",`r`n")`r`n$cierre}"
    }
    if ($Valor -is [array]) {
        if (-not $Valor.Count) { return '[]' }
        $partes = @(foreach ($x in $Valor) { "$sangria$(ConvertTo-PhpJsonOrdenado -Valor $x -Nivel ($Nivel + 1))" })
        return "[`r`n$($partes -join ",`r`n")`r`n$cierre]"
    }
    return $js.Serialize($Valor)
}

function Get-PhpConfigConConexiones {
    <#
        El texto de un config.json (-Texto) con los valores de -Valores
        (seccion -> campo -> valor). Si todas sus secciones y campos estan, se
        cambia cada valor en su sitio y lo demas queda igual; si hay que crear
        alguno, se reescribe entero (ordenado). Un valor que era un numero, si el
        nuevo tambien lo es, sigue siendo numero. Devuelve Texto y Reescrito.
    #>
    param([AllowEmptyString()][string]$Texto, [Parameter(Mandatory=$true)][hashtable]$Valores)
    $js = New-PhpJsonSerializer
    $j = if ([string]::IsNullOrWhiteSpace($Texto)) { New-Object 'System.Collections.Generic.Dictionary[string,object]' } else { ConvertFrom-PhpJson -Texto $Texto }
    if ($j -isnot [System.Collections.IDictionary]) { throw 'El config.json no es JSON valido.' }
    $falta = $false
    foreach ($s in @($Valores.Keys)) {
        if ($j[$s] -isnot [System.Collections.IDictionary]) { $falta = $true; break }
        foreach ($c in @($Valores[$s].Keys)) { if (-not $j[$s].ContainsKey($c)) { $falta = $true } }
    }
    if ($falta) {
        foreach ($s in @($Valores.Keys)) {
            if ($j[$s] -isnot [System.Collections.IDictionary]) { $j[$s] = [ordered]@{} }
            foreach ($c in @($Valores[$s].Keys)) { $j[$s][$c] = "$($Valores[$s][$c])" }
        }
        return [PSCustomObject]@{ Texto = (ConvertTo-PhpJsonOrdenado -Valor $j) + "`r`n"; Reescrito = $true }
    }
    $t = $Texto
    foreach ($s in @($Valores.Keys)) {
        # El objeto de la seccion: desde su { hasta el } que lo cierra (sin contar los de las cadenas).
        $m = [regex]::Match($t, '"' + [regex]::Escape($s) + '"\s*:\s*\{')
        if (-not $m.Success) { continue }
        $ini = $m.Index + $m.Length; $nivel = 1; $i = $ini; $enCadena = $false
        while ($i -lt $t.Length -and $nivel -gt 0) {
            $ch = $t[$i]
            if ($enCadena) { if ($ch -eq [char]'\') { $i += 2; continue }; if ($ch -eq [char]'"') { $enCadena = $false } }
            elseif ($ch -eq [char]'"') { $enCadena = $true }
            elseif ($ch -eq [char]'{') { $nivel++ }
            elseif ($ch -eq [char]'}') { $nivel-- }
            $i++
        }
        $bloque = $t.Substring($ini, $i - 1 - $ini)
        foreach ($c in @($Valores[$s].Keys)) {
            $nuevo = "$($Valores[$s][$c])"
            $bloque = [regex]::Replace($bloque, '("' + [regex]::Escape($c) + '"\s*:\s*)("(?:[^"\\]|\\.)*"|-?\d+(?:\.\d+)?|null|true|false)', {
                param($x)
                $eraNumero = $x.Groups[2].Value -match '^-?\d'
                $x.Groups[1].Value + $(if ($eraNumero -and $nuevo -match '^-?\d+(\.\d+)?$') { $nuevo } else { $js.Serialize($nuevo) })
            })
        }
        $t = $t.Substring(0, $ini) + $bloque + $t.Substring($i - 1)
    }
    return [PSCustomObject]@{ Texto = $t; Reescrito = $false }
}

function Invoke-PhpArchivoConCopia {
    <#
        Escribe -Texto en -Archivo (relativo a -Carpeta) despues de copiar el de
        antes a una carpeta nueva de -Base, con el mismo adaptacion.txt que
        Invoke-PhpAdaptacion: se deshace igual, con Restore-PhpAdaptacion -Base.
        Si no existia, en vez de copia se apunta "nuevo" y deshacer lo quita (con
        una copia vacia, deshacer lo dejaba vacio). En UTF-8 (lo que pide
        json_decode), con BOM si -ConBom (si lo tenia). Devuelve la carpeta de la
        copia.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Carpeta,
        [Parameter(Mandatory=$true)][string]$Archivo,
        [Parameter(Mandatory=$true)][string]$Texto,
        [Parameter(Mandatory=$true)][string]$Base,
        [switch]$ConBom,
        [datetime]$Ahora = (Get-Date)
    )
    $raiz = $Carpeta.TrimEnd('\')
    $f = Join-Path $raiz $Archivo
    $dest = Get-KitCopiaLibre -Carpeta $Base -Nombre ((Split-Path -Leaf $raiz) + '-' + $Ahora.ToString('yyyyMMdd-HHmmss'))
    $copia = Join-Path $dest $Archivo
    New-Item -ItemType Directory -Path (Split-Path -Parent $copia) -Force | Out-Null
    $nuevo = -not (Test-Path -LiteralPath $f -PathType Leaf)
    if (-not $nuevo) { Copy-Item -LiteralPath $f -Destination $copia -Force }
    $bytes = [byte[]]((New-Object System.Text.UTF8Encoding($false)).GetBytes($Texto))
    if ($ConBom) { $bytes = [byte[]](@(0xEF, 0xBB, 0xBF) + $bytes) }
    [IO.File]::WriteAllBytes($f, $bytes)
    $sha = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes)).Replace('-', '')
    $linea = "$Archivo`t$sha" + $(if ($nuevo) { "`tnuevo" })
    [IO.File]::WriteAllLines((Join-Path $dest 'adaptacion.txt'), [string[]]@("proyecto`t$raiz", $linea), (New-Object System.Text.UTF8Encoding($false)))
    return $dest
}
