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

    Y lo demas que su codigo lee del config.json, para decir lo que no encaja
    antes del primer error: lo que no tiene, y lo que tiene con otra forma (una
    conexion donde el codigo espera un texto, como la URL de un SoapClient, o un
    texto donde lee campos). Lo dicen la 83, la 97 b y la 99.
#>

$PhpConexionCampos = @('host', 'port', 'dbname', 'username', 'password')

function Get-PhpConfigUsos {
    <#
        Lo que el codigo de -Proyecto lee de su config (el config.json, que el
        framework le da como 'config'): cada vez que lee algo de su primer nivel,
        con $config->X o get('config')->X, o con una variable que lo guarda ($uri =
        $config->X, y despues $uri). De cada vez: Nombre (X), Uso ('conexion': lee
        sus campos de conexion -host, port, dbname, username, password- o la pasa
        entera a un adaptador de base de datos en esa linea; 'seccion': lee otros
        campos suyos, la recorre o la pasa a (array); 'valor': la usa tal cual,
        como un texto, p. ej. a un SoapClient), Opcional (en esa linea hay isset(),
        empty() o ??: el codigo cuenta con que falte), Archivo (desde la carpeta del
        proyecto) y Linea. Sin las lineas comentadas.

        $config es la config entera, salvo que el archivo le de otra cosa
        ($config = $di->get('config')->db la hace la seccion db, y $config->host es
        entonces un campo de db). Un campo de conexion suelto ($config->host) no
        cuenta: suele ser de una seccion que llego por otro camino.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    $raiz = $Proyecto.TrimEnd('\')
    $adaptador = '(?i)\bpdo|\bdb\\?adapter|\b(mysql|postgresql|sqlite|sqlsrv)\b'
    $get = "get\(\s*['""]config['""]\s*\)"
    # $v = <la config>; o $v = <la config o una variable que la guarda>->X;
    $asigna = "\`$(?<v>\w+)\s*=(?![=>])\s*(?:(?<get>[^;=]*?$get)|\`$(?<src>\w+))(?:\s*->\s*(?<n>\w+))?\s*;"
    $otraAsigna = "\`$(?<v>\w+)\s*=(?![=>])"
    $detras = "(?!\w)(?<metodo>\s*\()?(?:->(?<campo>\w+)|(?<cierra>\s*\)))?"
    $leeGet = "$get->(?<n>\w+)$detras"
    $leeVar = "\`$(?<v>\w+)->(?<n>\w+)$detras"
    $usos = New-Object System.Collections.ArrayList
    $uso = { param($Nombre, $Uso, $Opcional, $Linea) [void]$usos.Add([PSCustomObject]@{ Nombre = $Nombre; Uso = $Uso; Opcional = [bool]$Opcional; Archivo = $rel; Linea = $Linea }) }
    # De lo que se lee entero (sin campo detras): conexion si va a un adaptador en
    # esa linea, seccion si se recorre o se pasa a (array), y si no, un valor.
    $entera = {
        param($m, $linea)
        $antes = $linea.Substring(0, $m.Index)
        $alArray = $antes -match '\(array\)\s*$'
        if ($conAdaptador -and ($m.Groups['cierra'].Success -or $alArray)) { return 'conexion' }
        if ($alArray -or $antes -match 'foreach\s*\(\s*$') { return 'seccion' }
        return 'valor'
    }
    foreach ($a in @(Get-PhpArchivosDelProyecto -Carpeta $Proyecto)) {
        $rel = if ($a.StartsWith("$raiz\", [StringComparison]::OrdinalIgnoreCase)) { $a.Substring($raiz.Length + 1) } else { $a }
        $t = try { [IO.File]::ReadAllText($a) } catch { '' }
        # Que guarda cada variable: '' la config entera; un nombre, eso de ella. En
        # PHP las variables distinguen mayusculas: diccionarios, no @{}.
        $es = New-Object 'System.Collections.Generic.Dictionary[string,string]'
        $es['config'] = ''
        # Las que guardan algo de la config ($uri = $config->X) y aun no se sabe
        # como se usa: si despues se lee $uri->campo, es una seccion; si no, un valor.
        $guardada = New-Object 'System.Collections.Generic.Dictionary[string,object]'
        $soltar = {
            param($v)
            if ($guardada.ContainsKey($v)) {
                $g = $guardada[$v]
                if (-not $g.Usada) { & $uso $g.Nombre 'valor' $g.Opcional $g.Linea }
                [void]$guardada.Remove($v)
            }
            [void]$es.Remove($v)
        }
        $numero = 0
        foreach ($linea in ($t -split "`n")) {
            $numero++
            if ($linea -match '^\s*(//|#|\*|/\*)') { continue }
            $conAdaptador = $linea -match $adaptador
            $opcional = $linea -match '\b(isset|empty|property_exists)\s*\(|\?\?'

            # Lo que se guarda en variables en esta linea (se aplica al final: lo de la
            # derecha se lee con lo que habia antes).
            $cambios = @(); $saltar = @()
            foreach ($m in [regex]::Matches($linea, $asigna)) {
                $v = $m.Groups['v'].Value; $n = $m.Groups['n'].Value
                $base = if ($m.Groups['get'].Success) { '' } elseif ($es.ContainsKey($m.Groups['src'].Value)) { $es[$m.Groups['src'].Value] } else { $null }
                if ($null -eq $base -or ($base -eq '' -and $PhpConexionCampos -contains $n) -or ($base -ne '' -and $n)) { continue }
                if ($base -eq '' -and $n) { $cambios += @{ V = $v; Es = $n; Guarda = $true }; $saltar += $m }
                else { $cambios += @{ V = $v; Es = $base; Guarda = ($base -ne '') } }
            }
            $enSaltar = { param($x) @($saltar | Where-Object { $x.Index -ge $_.Index -and $x.Index -lt $_.Index + $_.Length }).Count -gt 0 }

            # Las dos formas de leer, en el orden en que estan en la linea.
            $lecturas = @(@([regex]::Matches($linea, $leeGet) | ForEach-Object { @{ M = $_; Get = $true } }) +
                          @([regex]::Matches($linea, $leeVar) | ForEach-Object { @{ M = $_; Get = $false } }) | Sort-Object { $_.M.Index })
            foreach ($lectura in $lecturas) {
                $m = $lectura.M; $n = $m.Groups['n'].Value
                if ($lectura.Get) {
                    if ((& $enSaltar $m) -or $m.Groups['metodo'].Success -or $PhpConexionCampos -contains $n) { continue }
                    $campo = $m.Groups['campo'].Value
                    $u = if (-not $campo) { & $entera $m $linea } elseif ($PhpConexionCampos -contains $campo -or ($campo -eq 'toArray' -and $conAdaptador)) { 'conexion' } else { 'seccion' }
                    & $uso $n $u $opcional $numero
                    continue
                }
                $v = $m.Groups['v'].Value
                if (-not $es.ContainsKey($v) -or (& $enSaltar $m)) { continue }
                if ($es[$v] -eq '') {
                    if ($m.Groups['metodo'].Success -or $PhpConexionCampos -contains $n) { continue }
                    $campo = $m.Groups['campo'].Value
                    $u = if (-not $campo) { & $entera $m $linea } elseif ($PhpConexionCampos -contains $campo -or ($campo -eq 'toArray' -and $conAdaptador)) { 'conexion' } else { 'seccion' }
                    & $uso $n $u $opcional $numero
                    continue
                }
                # Un campo de lo que guarda: es una seccion (o una conexion).
                $u = if ($PhpConexionCampos -contains $n -or ($n -eq 'toArray' -and $conAdaptador)) { 'conexion' } else { 'seccion' }
                & $uso $es[$v] $u $opcional $numero
                if ($guardada.ContainsKey($v)) { $guardada[$v].Usada = $true }
            }
            # Las guardadas de antes, usadas enteras como seccion: $v[...], foreach
            # ($v as ...), (array) $v, o a un adaptador.
            foreach ($v in @($guardada.Keys)) {
                $g = $guardada[$v]
                if ($g.Usada) { continue }
                $u = if ($conAdaptador -and $linea -match "(\(array\)\s*\`$$v(?!\w)|\`$$v\s*\))") { 'conexion' }
                     elseif ($linea -match "\`$$v\s*\[|foreach\s*\(\s*\`$$v\s+as\b|\(array\)\s*\`$$v(?!\w)") { 'seccion' }
                if ($u) { & $uso $g.Nombre $u $opcional $numero; $g.Usada = $true }
            }

            # Y ahora, lo que guarda cada variable desde esta linea.
            $nuevas = @($cambios | ForEach-Object { $_.V })
            foreach ($m in [regex]::Matches($linea, $otraAsigna)) { if ($nuevas -cnotcontains $m.Groups['v'].Value) { & $soltar $m.Groups['v'].Value } }
            foreach ($c in $cambios) {
                & $soltar $c.V
                $es[$c.V] = $c.Es
                if ($c.Guarda) { $guardada[$c.V] = [PSCustomObject]@{ Nombre = $c.Es; Linea = $numero; Opcional = $opcional; Usada = $false } }
            }
        }
        foreach ($v in @($guardada.Keys)) { & $soltar $v }
    }
    return $usos.ToArray()
}

function Get-PhpConexionesDelProyecto {
    <#
        Las conexiones de -Proyecto: Secciones (las de su config.json: Nombre,
        Campos -los que tiene de host, port, dbname, username y password, en su
        orden-, Valores -campo -> texto- y Vacios -los que estan vacios-), Faltan
        (las que su codigo usa como conexion y no estan: lee sus campos,
        $config->X->dbname o get('config')->X->username, o la pasa entera a un
        adaptador en esa linea, new DbAdapter($config->X->toArray())) y Error (sin
        config.json, o no es JSON).

        Y lo demas que lee su codigo (Get-PhpConfigUsos), si tiene config.json:
          - FaltanValores: lo que lee y no tiene, sin ser una conexion (Nombre,
            Archivo y Linea de la primera vez; no si siempre lo mira con isset);
          - ComoValor: lo que tiene como una conexion (con dbname, username o
            password) y su codigo usa como un valor (Nombre, Campos, Archivo,
            Linea). Asi creaba la 97 b antigua lo que no era una conexion (la URL
            de un SoapClient): no esta en Secciones, no se pregunta;
          - NoEsSeccion: lo que tiene como un valor y su codigo lee sus campos
            (Nombre, Es -que es-, Archivo, Linea).
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    $r = [PSCustomObject]@{ Secciones = @(); Faltan = @(); FaltanValores = @(); ComoValor = @(); NoEsSeccion = @(); Error = $null }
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
    $usos = @(Get-PhpConfigUsos -Proyecto $Proyecto)
    $leidas = @()
    foreach ($u in $usos) { if ($u.Uso -eq 'conexion' -and $leidas -cnotcontains $u.Nombre) { $leidas += $u.Nombre } }
    $tiene = if ($j) { @($j.Keys) } else { @() }
    $r.Faltan = @($leidas | Where-Object { $tiene -notcontains $_ })
    if (-not $j) { return $r }

    # Lo demas que lee, contra lo que tiene (sus nombres distinguen mayusculas, como en PHP).
    $nombres = @(); foreach ($u in $usos) { if ($nombres -cnotcontains $u.Nombre) { $nombres += $u.Nombre } }
    foreach ($x in $nombres) {
        $de = @($usos | Where-Object { $_.Nombre -ceq $x })
        $conCampos = @($de | Where-Object { $_.Uso -ne 'valor' })
        if (-not $j.ContainsKey($x)) {
            if ($leidas -ccontains $x) { continue }
            $primera = @($de | Where-Object { -not $_.Opcional }) | Select-Object -First 1
            if ($primera) { $r.FaltanValores += [PSCustomObject]@{ Nombre = $x; Archivo = $primera.Archivo; Linea = $primera.Linea } }
        }
        elseif ($j[$x] -is [System.Collections.IDictionary]) {
            $sec = @($r.Secciones | Where-Object { $_.Nombre -ceq $x }) | Select-Object -First 1
            if ($sec -and -not $conCampos.Count) { $r.ComoValor += [PSCustomObject]@{ Nombre = $x; Campos = $sec.Campos; Archivo = $de[0].Archivo; Linea = $de[0].Linea } }
        }
        elseif ($conCampos.Count) {
            $v = $j[$x]
            $que = if ($null -eq $v) { 'null' } elseif ($v -is [string]) { 'un texto' } elseif ($v -is [bool]) { 'un true o false' } elseif ($v -is [System.Collections.IList]) { 'una lista' } else { 'un numero' }
            $r.NoEsSeccion += [PSCustomObject]@{ Nombre = $x; Es = $que; Archivo = $conCampos[0].Archivo; Linea = $conCampos[0].Linea }
        }
    }
    $comoValor = @($r.ComoValor | ForEach-Object { $_.Nombre })
    $r.Secciones = @($r.Secciones | Where-Object { $comoValor -cnotcontains $_.Nombre })
    return $r
}

function Get-PhpConfigAvisos {
    <#
        De lo que da Get-PhpConexionesDelProyecto (-Conexiones), lo que no encaja
        entre su config.json y lo que lee su codigo, fuera de las conexiones (que
        cada opcion dice a su manera): Texto y Grave (asi no va a funcionar: una
        conexion donde el codigo espera un texto, o al reves). Lo dicen igual la 83,
        la 97 b y la 99.
    #>
    param($Conexiones)
    # Sin Where-Object, una propiedad que no esta seria @($null): una vuelta con nada.
    foreach ($x in @($Conexiones.ComoValor | Where-Object { $_ })) {
        [PSCustomObject]@{ Grave = $true; Texto = "En su config.json, '$($x.Nombre)' es una conexion ($(@($x.Campos) -join ', ')), y su codigo lo usa como un valor ($($x.Archivo):$($x.Linea)): pon ahi su valor (una URL, un texto) en vez de la conexion. La 97 b antigua creaba asi lo que no era una conexion." }
    }
    foreach ($x in @($Conexiones.NoEsSeccion | Where-Object { $_ })) {
        [PSCustomObject]@{ Grave = $true; Texto = "En su config.json, '$($x.Nombre)' es $($x.Es), y su codigo lee sus campos ($($x.Archivo):$($x.Linea)): ahi va un objeto, { ... }." }
    }
    $faltan = @($Conexiones.FaltanValores | Where-Object { $_ })
    if ($faltan.Count) {
        [PSCustomObject]@{ Grave = $false; Texto = "Su codigo lee de su config.json lo que no tiene: $(($faltan | ForEach-Object { "$($_.Nombre) ($($_.Archivo):$($_.Linea))" }) -join ', ')." }
    }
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
