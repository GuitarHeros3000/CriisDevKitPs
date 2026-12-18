#Requires -Version 5.1
<#
    PHP: las extensiones que no vienen con PHP (Phalcon, redis, apcu...) y las
    que vienen apagadas (pdo_pgsql, gd...): ponerlas en un PHP del kit,
    activarlas, comprobar que PHP las carga y quitarlas (Setup-PhpExtension,
    opcion 95).

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

function Test-PhpExtensionNombre {
    <# Si -Nombre vale como nombre de extension: minusculas, numeros y _ (lo que admiten PECL y el extension= del php.ini). #>
    param([AllowEmptyString()][string]$Nombre)
    return ("$Nombre" -cmatch '^[a-z][a-z0-9_]*$')
}

function Get-PeclVersionesEstables {
    <#
        Las versiones estables de un paquete de PECL, de la mas nueva a la mas
        vieja, leidas de su allreleases.xml (el indice REST de PECL). Fuera las
        alpha, beta y RC: no se instala una a medias sin pedirla por su numero.
    #>
    param([AllowEmptyString()][string]$Xml)
    $vs = @([regex]::Matches("$Xml", '<r>\s*<v>([^<]+)</v>\s*<s>([^<]+)</s>') |
        Where-Object { $_.Groups[2].Value.Trim() -eq 'stable' -and $_.Groups[1].Value.Trim() -match '^\d+\.\d+(\.\d+)*$' } |
        ForEach-Object { $_.Groups[1].Value.Trim() })
    return @($vs | Select-Object -Unique | Sort-Object { [version]$_ } -Descending)
}

function Get-PeclBuildsWindows {
    <#
        Las builds para Windows de una version de un paquete, leidas del listado
        de su carpeta en downloads.php.net: Linea de PHP, Compilador y Archivo.
        Solo las NTS de 64 bits, que son las que instala el kit.
    #>
    param(
        [AllowEmptyString()][string]$Html,
        [Parameter(Mandatory=$true)][string]$Paquete,
        [Parameter(Mandatory=$true)][string]$Version
    )
    $pat = 'php_' + [regex]::Escape($Paquete) + '-' + [regex]::Escape($Version) + '-(\d+\.\d+)-nts-(v[sc]\d+)-x64\.zip'
    $vistos = @{}
    $builds = @()
    foreach ($m in [regex]::Matches("$Html", $pat)) {
        if ($vistos.ContainsKey($m.Value)) { continue }
        $vistos[$m.Value] = $true
        $builds += [PSCustomObject]@{ Linea = $m.Groups[1].Value; Compilador = $m.Groups[2].Value; Archivo = $m.Value }
    }
    return $builds
}

function Get-SqlServerOdbcDrivers {
    <#
        Los ODBC Driver for SQL Server de Microsoft instalados en el equipo, del
        mas nuevo al mas viejo: Nombre y Version. Del registro, sin admin. Solo
        cuentan los registrados para todo el equipo: Windows no mira los de un
        usuario (comprobado), y por eso instalarlo necesita admin. -Nombres, para
        las pruebas (los nombres de la lista 'ODBC Drivers').
    #>
    param([string[]]$Nombres)
    if (-not $PSBoundParameters.ContainsKey('Nombres')) {
        $k = 'HKLM:\SOFTWARE\ODBC\ODBCINST.INI\ODBC Drivers'
        $Nombres = @(if (Test-Path -LiteralPath $k) { (Get-Item -LiteralPath $k).Property })
    }
    return @($Nombres | ForEach-Object {
        $m = [regex]::Match("$_", '^ODBC Driver (\d+)(\.\d+)? for SQL Server$')
        if ($m.Success) { [PSCustomObject]@{ Nombre = "$_"; Version = [version]("$($m.Groups[1].Value)$(if ($m.Groups[2].Success) { $m.Groups[2].Value } else { '.0' })") } }
    } | Sort-Object Version -Descending)
}

function Get-SqlServerOdbcPlan {
    <#
        Con los ODBC Driver de -Drivers (Get-SqlServerOdbcDrivers), cual usara el
        driver de PHP para SQL Server (pdo_sqlsrv, sqlsrv), hasta que version de
        este vale, y que hay que decir. Si la conexion no dice cual, el de PHP
        busca el 17, luego el 18, luego el 13 (Microsoft).
          - con el 17: ninguna pega;
          - solo el 18: vale, pero cifra la conexion por defecto, y un SQL Server
            con un certificado que el equipo no reconoce la corta;
          - solo el 13: hasta la 5.12 del de PHP (las de despues no lo admiten);
          - ninguno (o solo uno viejo): el de PHP carga pero no conecta.
        Devuelve Usara (el nombre, o $null), Maxima ([version] o $null) y Aviso.
    #>
    param([AllowEmptyCollection()][object[]]$Drivers = @())
    $mayores = @($Drivers | ForEach-Object { $_.Version.Major })
    $usara = if ($mayores -contains 17) { 'ODBC Driver 17 for SQL Server' } elseif ($mayores -contains 18) { 'ODBC Driver 18 for SQL Server' } elseif ($mayores -contains 13) { 'ODBC Driver 13 for SQL Server' } else { $null }
    $pedir = "Pidele a IT el 'Microsoft ODBC Driver 18 for SQL Server' (x64): se instala con admin, y Windows no admite ponerlo solo para tu usuario."
    if (-not $usara) {
        $hay = if (@($Drivers).Count) { " (solo hay: $(@($Drivers | ForEach-Object { $_.Nombre }) -join ', '))" } else { '' }
        return [PSCustomObject]@{ Usara = $null; Maxima = $null; Aviso = "No hay un ODBC Driver for SQL Server que sirva$($hay): el driver de PHP carga, pero no podra conectar. $pedir" }
    }
    if ($usara -eq 'ODBC Driver 13 for SQL Server') {
        return [PSCustomObject]@{ Usara = $usara; Maxima = [version]'5.12.9999'; Aviso = "Solo esta el ODBC Driver 13: el driver de PHP vale hasta su 5.12 (con el 17 o el 18, cualquiera). $pedir" }
    }
    if ($usara -eq 'ODBC Driver 18 for SQL Server') {
        return [PSCustomObject]@{ Usara = $usara; Maxima = $null; Aviso = "Usara el ODBC Driver 18, que cifra la conexion por defecto: si el SQL Server tiene un certificado que este equipo no reconoce, fallara con 'The certificate chain was issued by an authority that is not trusted'. Lo bueno es que IT haga confiar ese certificado (o ponga el ODBC 17); si no, en la conexion: TrustServerCertificate=yes." }
    }
    return [PSCustomObject]@{ Usara = $usara; Maxima = $null; Aviso = $null }
}

function Find-PeclBuild {
    <#
        La build de -Paquete que encaja con un PHP: su -Linea y su -Compilador
        (los del marcador de origen, Get-PhpBuildTokens), NTS y de 64 bits. Con
        -Version, esa; si no, la estable mas nueva que tenga build para esa
        linea: una linea de PHP vieja solo la tienen versiones viejas (PHP 8.0,
        hasta Phalcon 5.9; PHP 7.4, hasta Phalcon 4.1.2).

        Mira una a una las -Max mas nuevas. Si ninguna es para esa linea y la
        mas vieja de ellas ya era solo para lineas mas nuevas, sigue hacia atras
        partiendo en dos (las versiones mas viejas son para lineas mas viejas):
        Phalcon tiene 57 y cada carpeta tarda casi un segundo, y una a una se iba
        a casi un minuto. Entonces devuelve tambien Vieja.

        Devuelve Version, Archivo y Url; o Error ('sin-indice' | 'sin-versiones'
        | 'sin-windows' | 'sin-build') y, de la version mas nueva con builds,
        para que lineas de PHP si la hay (VersionMasNueva, Lineas).

        -Maxima: sin -Version, ninguna mas nueva que esa (la de SQL Server con
        solo el ODBC 13 llega hasta la 5.12; Phalcon para un codigo de Phalcon
        4, hasta la 4.x). -Minima, ninguna mas vieja (Phalcon 5, desde la 5.0).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Paquete,
        [Parameter(Mandatory=$true)][string]$Linea,
        [Parameter(Mandatory=$true)][string]$Compilador,
        [string]$Version,
        [version]$Maxima,
        [version]$Minima,
        [int]$Max = 15
    )
    $r = [ordered]@{ Version = $null; Archivo = $null; Url = $null; Error = $null; VersionMasNueva = $null; Lineas = @(); Vieja = $false }
    $todas = @()
    if ($Version) { $versiones = @($Version.Trim()) }
    else {
        $xml = Get-WebText -Uri "$PeclRestBase$Paquete/allreleases.xml" -Quiet
        if (-not $xml) { $r.Error = 'sin-indice'; return [PSCustomObject]$r }
        $todas = @(Get-PeclVersionesEstables -Xml $xml | Where-Object { (-not $Maxima -or [version]$_ -le $Maxima) -and (-not $Minima -or [version]$_ -ge $Minima) })
        $versiones = @($todas | Select-Object -First $Max)
        if (-not $versiones.Count) { $r.Error = 'sin-versiones'; return [PSCustomObject]$r }
    }
    # Las builds de cada version, una vez (cada carpeta es una peticion).
    $vistas = @{}
    $buildsDe = { param($v) if (-not $vistas.ContainsKey($v)) { $vistas[$v] = @(Get-PeclBuildsWindows -Html (Get-WebText -Uri "$PeclWindowsBase$Paquete/$v/" -Quiet) -Paquete $Paquete -Version $v) }; $vistas[$v] }
    $minimaDeLaUltima = $null
    foreach ($v in $versiones) {
        $builds = @(& $buildsDe $v)
        # Una version sin builds para Windows (PECL las dejo de hacer un tiempo): la de antes.
        if (-not $builds.Count) { continue }
        if (-not $r.VersionMasNueva) {
            $r.VersionMasNueva = $v
            $r.Lineas = @($builds | ForEach-Object { $_.Linea } | Select-Object -Unique | Sort-Object { [version]$_ })
        }
        $minimaDeLaUltima = ($builds | ForEach-Object { [version]$_.Linea } | Measure-Object -Minimum).Minimum
        $b = @($builds | Where-Object { $_.Linea -eq $Linea -and $_.Compilador -eq $Compilador })[0]
        if ($b) {
            $r.Version = $v; $r.Archivo = $b.Archivo; $r.Url = "$PeclWindowsBase$Paquete/$v/$($b.Archivo)"
            return [PSCustomObject]$r
        }
    }

    # Hacia atras, partiendo en dos: la mas nueva de las que quedan cuya linea
    # mas vieja ya llega a la pedida. Las que no tienen builds se saltan hacia
    # la siguiente mas vieja.
    if ($todas.Count -gt $versiones.Count -and $minimaDeLaUltima -and [version]$Linea -lt $minimaDeLaUltima) {
        $resto = @($todas | Select-Object -Skip $versiones.Count)
        $lo = 0; $hi = $resto.Count - 1; $frontera = -1
        while ($lo -le $hi) {
            $j = [int][math]::Floor(($lo + $hi) / 2)
            $medio = $j
            while ($j -le $hi -and -not @(& $buildsDe $resto[$j]).Count) { $j++ }
            if ($j -gt $hi) { $hi = $medio - 1; continue }
            # (No $minima: en PowerShell es el parametro -Minima.)
            $lineaMasVieja = (@(& $buildsDe $resto[$j]) | ForEach-Object { [version]$_.Linea } | Measure-Object -Minimum).Minimum
            if ($lineaMasVieja -le [version]$Linea) { $frontera = $j; $hi = $medio - 1 }
            else { $lo = $j + 1 }
        }
        if ($frontera -ge 0) {
            $v = $resto[$frontera]
            $b = @(& $buildsDe $v | Where-Object { $_.Linea -eq $Linea -and $_.Compilador -eq $Compilador })[0]
            if ($b) {
                $r.Version = $v; $r.Archivo = $b.Archivo; $r.Url = "$PeclWindowsBase$Paquete/$v/$($b.Archivo)"; $r.Vieja = $true
                return [PSCustomObject]$r
            }
        }
    }
    $r.Error = if ($r.VersionMasNueva) { 'sin-build' } else { 'sin-windows' }
    return [PSCustomObject]$r
}

function ConvertFrom-PhpRiSalida {
    <#
        Lo que dice "php --ri <extension>": si PHP la cargo (Cargada), su version
        si la dice (Version) y, si no la cargo, por que (Error): el aviso de PHP
        al arrancar si no pudo con la DLL, o el "not present" si no esta activa.
        Una extension cargada empieza su informe con una linea que es solo su
        nombre.
    #>
    param([AllowEmptyString()][string]$Salida, [Parameter(Mandatory=$true)][string]$Nombre)
    $t = "$Salida"
    $n = [regex]::Escape($Nombre)
    $aviso = @($t -split "`r?`n" | Where-Object { $_ -match 'PHP Startup|Unable to load dynamic library|Cannot load module' } | ForEach-Object { $_.Trim() })
    $cargada = $t -match "(?mi)^\s*$n\s*$"
    $version = [regex]::Match($t, '(?mi)^\s*Version\s*=>\s*(\S+)')
    $motivo = $null
    if (-not $cargada) {
        $motivo = if ($aviso.Count) { $aviso[0] }
                  else { "$(@($t -split "`r?`n" | Where-Object { $_.Trim() })[0])".Trim() }
        if (-not $motivo) { $motivo = 'PHP no dijo nada' }
    }
    return [PSCustomObject]@{
        Cargada = [bool]$cargada
        Version = $(if ($version.Success) { $version.Groups[1].Value } else { $null })
        Error   = $motivo
    }
}

function Get-PhpExtensionRequerida {
    <#
        La extension que -Nombre necesita cargada antes, si PHP lo dijo al
        arrancar (en -Texto): "Cannot load module 'phalcon' because required
        module 'psr' is not loaded". Asi pasa con Phalcon 4, que necesita psr
        (Phalcon 5 ya no). $null si no lo dijo. Comprobado con PHP 7.4.
    #>
    param([AllowEmptyString()][string]$Texto, [Parameter(Mandatory=$true)][string]$Nombre)
    $m = [regex]::Match("$Texto", "Cannot load module [`"']" + [regex]::Escape($Nombre) + "[`"'] because required module [`"']([A-Za-z0-9_]+)[`"'] is not loaded", 'IgnoreCase')
    if ($m.Success) { return $m.Groups[1].Value.ToLowerInvariant() }
    return $null
}

function Get-PhpExtensionesQueLaNecesitan {
    <#
        Las extensiones que no cargarian sin -Nombre, segun lo que dice PHP al
        arrancar (en -Texto, la salida de "php -m" con ella ya apagada): las de
        "Cannot load module 'X' because required module '<Nombre>'".
    #>
    param([AllowEmptyString()][string]$Texto, [Parameter(Mandatory=$true)][string]$Nombre)
    $p = "Cannot load module [`"']([A-Za-z0-9_]+)[`"'] because required module [`"']" + [regex]::Escape($Nombre) + "[`"'] is not loaded"
    return @([regex]::Matches("$Texto", $p, 'IgnoreCase') | ForEach-Object { $_.Groups[1].Value.ToLowerInvariant() } | Select-Object -Unique)
}

function Set-PhpExtensionDetras {
    <#
        Deja la linea que activa -Nombre DETRAS de la que activa -Detras en el
        texto de un php.ini: PHP las carga en orden, y una que necesita otra no
        carga si va antes (Phalcon 4 antes que psr). Si ya esta detras, o falta
        alguna de las dos, el texto no cambia.
    #>
    param(
        [Parameter(Mandatory=$true)][AllowEmptyString()][string]$Texto,
        [Parameter(Mandatory=$true)][string]$Nombre,
        [Parameter(Mandatory=$true)][string]$Detras
    )
    $linea = { param($n) [regex]('(?m)^[ \t]*extension[ \t]*=[ \t]*(?:php_)?' + [regex]::Escape($n) + '(?:\.dll)?[ \t]*(?:\r?\n|$)') }
    $mN = (& $linea $Nombre).Match($Texto)
    $mD = (& $linea $Detras).Match($Texto)
    if (-not $mN.Success -or -not $mD.Success -or $mN.Index -gt $mD.Index) { return $Texto }
    $suya = $mN.Value.TrimEnd("`r", "`n")
    $sin = $Texto.Remove($mN.Index, $mN.Length)
    $mD = (& $linea $Detras).Match($sin)
    $fin = $mD.Index + $mD.Length
    $poner = if ($mD.Value.EndsWith("`n")) { "$suya`r`n" } else { "`r`n$suya" }
    return $sin.Insert($fin, $poner)
}

function Test-PhpExtensionCarga {
    <#
        Si el PHP de -PhpPath carga la extension -Nombre con SU php.ini (-c: no
        el que diga PHPRC): php --ri. Devuelve Cargada, Version y Error. Con
        --ri y no con -r: las comillas de un -r se pierden al pasarlas a php.exe
        desde PowerShell 5.1.
    #>
    param([Parameter(Mandatory=$true)][string]$PhpPath, [Parameter(Mandatory=$true)][string]$Nombre)
    $r = Invoke-NativeCommand -FilePath (Join-Path $PhpPath 'php.exe') -Arguments @('-c', (Join-Path $PhpPath 'php.ini'), '--ri', $Nombre) -Quiet
    return (ConvertFrom-PhpRiSalida -Salida $r.Output -Nombre $Nombre)
}

function Get-PhpExtensionesKit {
    <# Las extensiones que el kit puso en el PHP de -PhpPath, segun su marcador: Nombre, Version, Archivo y Sha256. #>
    param([Parameter(Mandatory=$true)][string]$PhpPath)
    $f = Join-Path $PhpPath $PhpExtensionesMarcador
    if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { return @() }
    return @([IO.File]::ReadAllLines($f) | Where-Object { $_ -cmatch '^[a-z]' } | ForEach-Object {
        $c = @($_ -split "`t")
        [PSCustomObject]@{ Nombre = $c[0]; Version = $c[1]; Archivo = $c[2]; Sha256 = $c[3] }
    })
}

function Set-PhpExtensionesKit {
    <#
        Apunta una extension en el marcador de -PhpPath (una linea por extension,
        separada por tabuladores), o la quita con -Quitar. Sin ninguna, el
        marcador se borra.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$PhpPath,
        [Parameter(Mandatory=$true)][string]$Nombre,
        [string]$Version, [string]$Archivo, [string]$Sha256,
        [switch]$Quitar
    )
    $f = Join-Path $PhpPath $PhpExtensionesMarcador
    $lineas = @(Get-PhpExtensionesKit -PhpPath $PhpPath | Where-Object { $_.Nombre -ne $Nombre } |
        ForEach-Object { "$($_.Nombre)`t$($_.Version)`t$($_.Archivo)`t$($_.Sha256)" })
    if (-not $Quitar) { $lineas += "$Nombre`t$Version`t$Archivo`t$Sha256" }
    if ($lineas.Count) { [IO.File]::WriteAllText($f, (($lineas -join "`r`n") + "`r`n"), [Text.Encoding]::ASCII) }
    else { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
}

function Get-PhpExtensionesFijadas {
    <#
        Las versiones de extension fijadas para la carpeta -Proyecto (95, -Path y
        -Version): extension -> version, en el orden en que se fijaron. La carpeta,
        sin la barra del final y sin distinguir mayusculas. Lo que no tenga esa
        forma se ignora.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [string]$Archivo = $PhpExtensionesProyectos)
    $r = [ordered]@{}
    if (-not (Test-Path -LiteralPath $Archivo -PathType Leaf)) { return $r }
    $k = $Proyecto.Trim().Trim('"').TrimEnd('\')
    foreach ($l in [IO.File]::ReadAllLines($Archivo)) {
        $c = @($l -split "`t")
        if ($c.Count -eq 3 -and $c[0].TrimEnd('\') -eq $k -and (Test-PhpExtensionNombre -Nombre $c[1]) -and $c[2] -match '^\d+(\.\d+)+$') { $r[$c[1]] = $c[2] }
    }
    return $r
}

function Set-PhpExtensionFijada {
    <#
        Fija -Version de la extension -Nombre para la carpeta -Proyecto (la de
        antes, si la habia, se sustituye), o la suelta con -Quitar. Sin ninguna,
        el archivo se borra.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)][string]$Nombre,
        [string]$Version,
        [switch]$Quitar,
        [string]$Archivo = $PhpExtensionesProyectos
    )
    $n = $Nombre.Trim().ToLowerInvariant()
    if (-not (Test-PhpExtensionNombre -Nombre $n)) { throw "'$Nombre' no es un nombre de extension (como phalcon o pdo_pgsql)." }
    if (-not $Quitar -and "$Version".Trim() -notmatch '^\d+(\.\d+)+$') { throw "'$Version' no es una version (como 5.9.3)." }
    $k = $Proyecto.Trim().Trim('"').TrimEnd('\')
    $lineas = @()
    if (Test-Path -LiteralPath $Archivo -PathType Leaf) {
        $lineas = @([IO.File]::ReadAllLines($Archivo) | Where-Object { $c = @($_ -split "`t"); $_ -and -not ($c.Count -eq 3 -and $c[0].TrimEnd('\') -eq $k -and $c[1] -eq $n) })
    }
    if (-not $Quitar) { $lineas += "$k`t$n`t$("$Version".Trim())" }
    if (-not $lineas.Count) { Remove-Item -LiteralPath $Archivo -Force -ErrorAction SilentlyContinue; return }
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    [IO.File]::WriteAllText($Archivo, (($lineas -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
}

function Get-PhpExtensionesFijadasEstado {
    <#
        Las extensiones fijadas de -Proyecto frente a lo que carga el PHP de
        -PhpPath: de cada una, Nombre, Fijada, Tiene (la version que carga, o
        $null si no la carga) y Bien (si carga la fijada). Lo mira la 83. -Carga,
        para probarlo sin PHP.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)][string]$PhpPath,
        [string]$Archivo = $PhpExtensionesProyectos,
        [scriptblock]$Carga = { param($php, $nombre) Test-PhpExtensionCarga -PhpPath $php -Nombre $nombre }
    )
    $fijadas = Get-PhpExtensionesFijadas -Proyecto $Proyecto -Archivo $Archivo
    foreach ($n in @($fijadas.Keys)) {
        $c = & $Carga $PhpPath $n
        $tiene = if ($c.Cargada) { "$($c.Version)" } else { $null }
        [PSCustomObject]@{ Nombre = $n; Fijada = $fijadas[$n]; Tiene = $tiene; Bien = [bool]($tiene -and $tiene -eq $fijadas[$n]) }
    }
}

function Get-PhpExtensionDeZip {
    <#
        De la carpeta donde se saco el zip de una extension, su DLL
        (php_<nombre>.dll) y si vale para este PHP: que este, que no venga con
        otras DLL que necesite (esas van junto a php.exe y el kit aun no sabe
        ponerlas), que sea de 64 bits y, si su recurso de version es el de PHP
        (las de downloads.php.net lo llevan), que sea de -Linea. Devuelve Dll y
        Error.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Carpeta,
        [Parameter(Mandatory=$true)][string]$Nombre,
        [Parameter(Mandatory=$true)][string]$Linea
    )
    $dlls = @(Get-ChildItem -LiteralPath $Carpeta -Recurse -Filter '*.dll' -File -ErrorAction SilentlyContinue)
    $suya = @($dlls | Where-Object { $_.Name -eq "php_$Nombre.dll" })[0]
    if (-not $suya) { return [PSCustomObject]@{ Dll = $null; Error = "el zip no trae php_$Nombre.dll" } }
    $otras = @($dlls | Where-Object { $_.FullName -ne $suya.FullName } | ForEach-Object { $_.Name })
    if ($otras.Count) { return [PSCustomObject]@{ Dll = $null; Error = "trae otras DLL que necesita ($($otras -join ', ')), y el kit aun no sabe ponerlas" } }
    $pe = Get-PeInfo -FilePath $suya.FullName
    if (-not $pe -or $pe.Arquitectura -ne 'x64') { return [PSCustomObject]@{ Dll = $null; Error = "php_$Nombre.dll no es una DLL de 64 bits" } }
    $vi = $suya.VersionInfo
    if ("$($vi.ProductName)" -eq 'PHP' -and "$($vi.FileVersion)" -match '^\d+\.\d+' -and "$($vi.FileVersion)" -notmatch ('^' + [regex]::Escape($Linea) + '\.')) {
        return [PSCustomObject]@{ Dll = $null; Error = "php_$Nombre.dll esta hecha para PHP $($vi.FileVersion), no para la $Linea" }
    }
    return [PSCustomObject]@{ Dll = $suya.FullName; Error = $null }
}

function Install-PhpExtension {
    <#
        Pone la extension -Nombre en el PHP de -PhpPath y la activa en su php.ini:
          - si su DLL ya esta en ext\ (viene con PHP, como pdo_pgsql o gd, o ya la
            puso el kit), solo se activa;
          - si no, o con -Version o -Force, la build que encaja con este PHP
            (Find-PeclBuild: linea, compilador, NTS de 64 bits), de
            downloads.php.net.
        Ese servidor no publica SHA-256, asi que se comprueba lo que se puede:
        que el zip esta entero, que la DLL es de 64 bits y hecha para esta linea
        de PHP, y que PHP la carga (php --ri). Si no la carga, el php.ini y ext\
        vuelven a como estaban. Lo que se baja se apunta en el marcador de
        extensiones, con el SHA-256 de la DLL.

        La de SQL Server (pdo_sqlsrv, sqlsrv) necesita ademas el ODBC Driver de
        Microsoft: su version se elige con el que haya (Get-SqlServerOdbcPlan), y
        lo que haya que saber va en Aviso, se ponga o no.

        Una que necesita otra cargada antes (Phalcon 4 necesita psr): PHP lo dice
        al probarla (Get-PhpExtensionRequerida). Se pone esa otra igual que esta,
        su linea queda delante (Set-PhpExtensionDetras) y se prueba otra vez; va
        en Tambien ("psr 1.2.0"). Un solo nivel (-Nivel, para la llamada de
        dentro): si esa a su vez necesitara otra, se dice y no se sigue.

        -Minima y -Maxima acotan la version que se busca (Find-PeclBuild): la 83
        las pone para Phalcon segun lo que pida el codigo del proyecto (4 o 5).

        Devuelve Ok, Accion ('activada' | 'instalada' | 'ya-estaba'), Version,
        Error, Aviso y Tambien.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$PhpPath,
        [Parameter(Mandatory=$true)][string]$Nombre,
        [string]$Version,
        [version]$Minima,
        [version]$Maxima,
        [switch]$Force,
        [int]$Nivel = 0
    )
    $res = [ordered]@{ Ok = $false; Accion = $null; Version = $null; Error = $null; Aviso = $null; Tambien = $null }
    $Nombre = "$Nombre".Trim()
    if (-not (Test-PhpExtensionNombre -Nombre $Nombre)) { $res.Error = "'$Nombre' no es un nombre de extension (minusculas, numeros y _, como phalcon o pdo_pgsql)."; return [PSCustomObject]$res }
    if ($Nombre -eq 'xdebug') { $res.Error = 'Xdebug lo pone depurar (85):  .\bin\start\Start-PhpDebug.bat'; return [PSCustomObject]$res }
    if ($Nombre -eq 'opcache') { $res.Error = 'opcache viene con PHP y es una zend_extension: se activa a mano en el php.ini (zend_extension=opcache).'; return [PSCustomObject]$res }
    $plan = if ($Nombre -in @('pdo_sqlsrv', 'sqlsrv')) { Get-SqlServerOdbcPlan -Drivers (Get-SqlServerOdbcDrivers) } else { $null }
    if ($plan) { $res.Aviso = $plan.Aviso }

    $ini = Join-Path $PhpPath 'php.ini'
    if (-not (Test-Path -LiteralPath $ini -PathType Leaf)) { $res.Error = "Este PHP no tiene php.ini ($PhpPath): reinstalalo con la 80."; return [PSCustomObject]$res }
    $dll = Join-Path $PhpPath "ext\php_$Nombre.dll"
    $iniAntes = [IO.File]::ReadAllText($ini)
    $copia = $null; $puesta = $null

    if ((Test-Path -LiteralPath $dll) -and -not $Force -and -not $Version) { $res.Accion = 'activada' }
    else {
        $marcador = Join-Path $PhpPath '.criisdevkit-origen'
        $build = Get-PhpBuildTokens -Origen $(if (Test-Path -LiteralPath $marcador) { [IO.File]::ReadAllText($marcador) } else { '' })
        if (-not $build) { $res.Error = 'No se sabe de que build es este PHP (falta su marcador de origen): reinstalalo con  .\bin\setup\Setup-PhpEnv.bat -Force'; return [PSCustomObject]$res }
        if ($build.ThreadSafe -or $build.Arch -ne 'x86_64') { $res.Error = 'Solo se ponen extensiones en un PHP NTS de 64 bits, que es el que instala el kit.'; return [PSCustomObject]$res }

        Write-Log "Buscando $Nombre$(if ($Version) { " $Version" }) para PHP $($build.PhpLine) ($($build.Compiler), NTS x64)..."
        # La mas baja de las dos maximas: la pedida y la del ODBC Driver (SQL Server).
        $tope = @(@($Maxima, $(if ($plan) { $plan.Maxima })) | Where-Object { $_ } | Sort-Object)[0]
        $b = Find-PeclBuild -Paquete $Nombre -Linea $build.PhpLine -Compilador $build.Compiler -Version $Version -Maxima $tope -Minima $Minima
        if ($b.Error) {
            $res.Error = switch ($b.Error) {
                'sin-indice'    { "No se pudo leer que versiones hay de '$Nombre' en PECL: no existe ese paquete, o falla la red o el proxy." }
                'sin-versiones' { "PECL no tiene ninguna version estable de '$Nombre'." }
                'sin-windows'   { "'$Nombre'$(if ($Version) { " $Version" }) no tiene builds para Windows en downloads.php.net." }
                default         { "No hay $Nombre$(if ($Version) { " $Version" }) para PHP $($build.PhpLine) ($($build.Compiler), NTS x64). La $($b.VersionMasNueva) la hay para PHP $($b.Lineas -join ', '): instala una de esas con  .\bin\setup\Setup-PhpEnv.bat -PhpVersion <x.y>" }
            }
            return [PSCustomObject]$res
        }
        # Una vieja (Phalcon 4.1.2 en PHP 7.4): que no sorprenda.
        if ($b.Vieja) {
            $vieja = "La mas nueva de $Nombre para PHP $($build.PhpLine) es la $($b.Version): las de despues ya no son para esa linea (la $($b.VersionMasNueva) es para PHP $($b.Lineas -join ', '))."
            $res.Aviso = (@($res.Aviso, $vieja) | Where-Object { $_ }) -join ' '
        }

        $tmp = Join-Path ([IO.Path]::GetTempPath()) ('criisdevkit-ext-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
        try {
            New-Item -ItemType Directory -Path $tmp -Force | Out-Null
            $zip = Join-Path $tmp $b.Archivo
            if (-not (Invoke-Download -Uri $b.Url -OutFile $zip -Description "$Nombre $($b.Version) para PHP $($build.PhpLine)")) { $res.Error = "No se pudo bajar $($b.Archivo)."; return [PSCustomObject]$res }
            if (-not (Test-ZipIntegrity -ZipPath $zip)) { $res.Error = "$($b.Archivo) llego roto: vuelve a intentarlo."; return [PSCustomObject]$res }
            $sacado = Join-Path $tmp 'zip'
            Expand-ZipArchive -Path $zip -Destino $sacado
            $de = Get-PhpExtensionDeZip -Carpeta $sacado -Nombre $Nombre -Linea $build.PhpLine
            if ($de.Error) { $res.Error = "$($b.Archivo): $($de.Error)."; return [PSCustomObject]$res }
            if (Test-Path -LiteralPath $dll) { $copia = "$dll.anterior"; Copy-Item -LiteralPath $dll -Destination $copia -Force }
            Copy-Item -LiteralPath $de.Dll -Destination $dll -Force
            $puesta = [PSCustomObject]@{ Version = $b.Version; Archivo = $b.Archivo; Sha256 = (Get-FileSha256 -FilePath $dll) }
            $res.Accion = 'instalada'
        }
        finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    }

    $texto = Enable-PhpExtension -Texto $iniAntes -Nombre $Nombre
    if ($texto -ne $iniAntes) { [IO.File]::WriteAllText($ini, $texto, (New-Object System.Text.UTF8Encoding($false))) }
    elseif ($res.Accion -eq 'activada') { $res.Accion = 'ya-estaba' }

    $carga = Test-PhpExtensionCarga -PhpPath $PhpPath -Nombre $Nombre
    $requerida = if ($carga.Cargada) { $null } else { Get-PhpExtensionRequerida -Texto $carga.Error -Nombre $Nombre }
    $dep = $null
    if ($requerida -and $Nivel -eq 0) {
        # La otra se pone con el php.ini de antes (sin esta, que no carga: su
        # prueba saldria con el aviso de esta) y despues esta, detras de ella.
        [IO.File]::WriteAllText($ini, $iniAntes, (New-Object System.Text.UTF8Encoding($false)))
        Write-Log "$Nombre necesita $requerida cargada antes: se pone tambien."
        $dep = Install-PhpExtension -PhpPath $PhpPath -Nombre $requerida -Nivel 1
        if ($dep.Ok) {
            $texto = Set-PhpExtensionDetras -Texto (Enable-PhpExtension -Texto ([IO.File]::ReadAllText($ini)) -Nombre $Nombre) -Nombre $Nombre -Detras $requerida
            [IO.File]::WriteAllText($ini, $texto, (New-Object System.Text.UTF8Encoding($false)))
            $carga = Test-PhpExtensionCarga -PhpPath $PhpPath -Nombre $Nombre
            if ($carga.Cargada) { $res.Tambien = "$requerida$(if ($dep.Version) { " $($dep.Version)" })" }
        }
        else { $carga = [PSCustomObject]@{ Cargada = $false; Version = $null; Error = "necesita $requerida, y no se pudo poner: $($dep.Error)" } }
    }
    if (-not $carga.Cargada) {
        # Todo como estaba: un php.ini con una extension que no carga hace que PHP
        # avise en cada comando. Y la otra que se bajo para ella, tampoco se queda.
        [IO.File]::WriteAllText($ini, $iniAntes, (New-Object System.Text.UTF8Encoding($false)))
        if ($dep -and $dep.Ok -and $dep.Accion -eq 'instalada') {
            Remove-Item -LiteralPath (Join-Path $PhpPath "ext\php_$requerida.dll") -Force -ErrorAction SilentlyContinue
            Set-PhpExtensionesKit -PhpPath $PhpPath -Nombre $requerida -Quitar
        }
        if ($puesta) {
            if ($copia) { Move-Item -LiteralPath $copia -Destination $dll -Force }
            else { Remove-Item -LiteralPath $dll -Force -ErrorAction SilentlyContinue }
        }
        $res.Error = "PHP no carga $Nombre ($($carga.Error)). Se deja como estaba."
        return [PSCustomObject]$res
    }
    if ($copia) { Remove-Item -LiteralPath $copia -Force -ErrorAction SilentlyContinue }
    if ($puesta) { Set-PhpExtensionesKit -PhpPath $PhpPath -Nombre $Nombre -Version $puesta.Version -Archivo $puesta.Archivo -Sha256 $puesta.Sha256 }
    $res.Ok = $true
    $res.Version = if ($carga.Version) { $carga.Version } elseif ($puesta) { $puesta.Version } else { $null }
    return [PSCustomObject]$res
}

function Uninstall-PhpExtension {
    <#
        Quita la extension -Nombre del PHP de -PhpPath: la apaga en su php.ini y,
        si la puso el kit (esta en su marcador), borra su DLL. Una que viene con
        PHP (pdo_pgsql, gd) solo se apaga: su DLL es de PHP.

        Una que otra necesita (psr, con Phalcon 4 activa) no se quita: sin ella
        esa otra dejaria de cargar. Se ve apagandola y preguntando a PHP
        ("php -m"); si alguna no cargaria, el php.ini vuelve a como estaba.

        Devuelve Accion ('quitada' | 'apagada' | 'no-estaba' | 'la-necesitan')
        y LaNecesitan.
    #>
    param([Parameter(Mandatory=$true)][string]$PhpPath, [Parameter(Mandatory=$true)][string]$Nombre)
    $ini = Join-Path $PhpPath 'php.ini'
    $apagada = $false
    if (Test-Path -LiteralPath $ini -PathType Leaf) {
        $antes = [IO.File]::ReadAllText($ini)
        $texto = Disable-PhpExtension -Texto $antes -Nombre $Nombre
        if ($texto -ne $antes) {
            [IO.File]::WriteAllText($ini, $texto, (New-Object System.Text.UTF8Encoding($false)))
            $m = Invoke-NativeCommand -FilePath (Join-Path $PhpPath 'php.exe') -Arguments @('-c', $ini, '-m') -Quiet
            $quien = @(Get-PhpExtensionesQueLaNecesitan -Texto ([string]$m.Output) -Nombre $Nombre)
            if ($quien.Count) {
                [IO.File]::WriteAllText($ini, $antes, (New-Object System.Text.UTF8Encoding($false)))
                return [PSCustomObject]@{ Accion = 'la-necesitan'; LaNecesitan = $quien }
            }
            $apagada = $true
        }
    }
    $delKit = @(Get-PhpExtensionesKit -PhpPath $PhpPath | Where-Object { $_.Nombre -eq $Nombre }).Count -gt 0
    if ($delKit) {
        Remove-Item -LiteralPath (Join-Path $PhpPath "ext\php_$Nombre.dll") -Force -ErrorAction SilentlyContinue
        Set-PhpExtensionesKit -PhpPath $PhpPath -Nombre $Nombre -Quitar
        return [PSCustomObject]@{ Accion = 'quitada'; LaNecesitan = @() }
    }
    return [PSCustomObject]@{ Accion = $(if ($apagada) { 'apagada' } else { 'no-estaba' }); LaNecesitan = @() }
}
