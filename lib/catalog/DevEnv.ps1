#Requires -Version 5.1
<#
    Catalogo: leer el devenv.json de un proyecto y su lock (devenv.lock.json).

    Parte de lib\Catalog.ps1, que es quien la carga (ver alli el orden).
#>

function Read-DevEnvManifest {
    <#
    .SYNOPSIS
        Valida un devenv.json ya cargado y devuelve lo que hay que instalar.
    .DESCRIPTION
        Separada de la lectura del archivo para poder probarla. Devuelve un
        objeto con Runtimes (lista ordenada segun el catalogo) y Errores.

        Un runtime desconocido no se ignora en silencio: se devuelve como error.
        Un devenv.json con una errata dejaria el entorno a medias sin decir por
        que, y este comando existe justo para lo contrario.

        El valor de un runtime puede ser una lista: "java": ["21", "25"] instala
        las dos. Hacia falta para describir el caso real de trabajar en proyectos
        con Javas distintos; con un solo valor por runtime, el manifiesto no
        sabia reproducir esa maquina.

        La seccion "java" ata el shell por defecto de Maven o Gradle a un JDK
        concreto: sin ella se quedarian con el mas alto instalado.
    #>
    param([AllowNull()]$Config)

    $errores  = @()
    $avisos   = @()
    $runtimes = @()

    if (-not $Config) {
        return [PSCustomObject]@{ Runtimes = @(); Errores = @('el manifiesto esta vacio o no es JSON valido'); Avisos = @() }
    }

    if ($Config.version -and [int]$Config.version -gt 1) {
        $errores += "el manifiesto declara version $($Config.version) y este kit entiende hasta la 1"
    }

    if (-not $Config.runtimes) {
        $errores += "no hay ninguna seccion 'runtimes'"
        return [PSCustomObject]@{ Runtimes = @(); Errores = $errores; Avisos = $avisos }
    }

    $catalogo = Get-RuntimeCatalog
    $pedidos  = @{}
    foreach ($p in $Config.runtimes.PSObject.Properties) {
        $clave = $p.Name.ToLowerInvariant()
        if (-not ($catalogo | Where-Object { $_.Clave -eq $clave })) {
            $errores += "runtime desconocido: '$($p.Name)'  (conocidos: $(($catalogo.Clave) -join ', '))"
            continue
        }

        # Un valor suelto y una lista se tratan igual a partir de aqui.
        $lista = @(@($p.Value) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } |
                   ForEach-Object { ([string]$_).Trim() })
        if ($lista.Count -eq 0) {
            $errores += "$clave : no dice ninguna version"
            continue
        }

        $repes = @($lista | Group-Object | Where-Object { $_.Count -gt 1 })
        if ($repes.Count -gt 0) {
            $errores += "$clave : la version $($repes[0].Name) esta repetida"
            continue
        }

        $pedidos[$clave] = $lista
    }

    # La seccion java se valida contra lo que se va a instalar: atar Maven a un
    # JDK que el manifiesto no instala fallaria a mitad de la reproduccion, y es
    # justo lo que este validador existe para evitar.
    $ataduras = @{}
    if ($Config.java) {
        foreach ($p in $Config.java.PSObject.Properties) {
            $clave = $p.Name.ToLowerInvariant()
            $e = @($catalogo | Where-Object { $_.Clave -eq $clave })

            if ($e.Count -eq 0) {
                $errores += "seccion 'java': runtime desconocido '$($p.Name)'"
                continue
            }
            if (-not $e[0].ParamJava) {
                $conJava = ($catalogo | Where-Object { $_.ParamJava }).Clave -join ', '
                $errores += "seccion 'java': $clave no elige JDK  (solo lo hacen: $conJava)"
                continue
            }
            if (-not $pedidos.ContainsKey($clave)) {
                $avisos += "seccion 'java': se ata $clave a un JDK pero el manifiesto no instala $clave"
                continue
            }

            $linea = ([string]$p.Value).Trim()
            if ($linea -notmatch '^\d+$') {
                $errores += "seccion 'java': '$linea' no es una linea de JDK (se espera 21, 25...)"
                continue
            }
            if ($pedidos.ContainsKey('java') -and $pedidos['java'] -notcontains $linea) {
                $errores += "seccion 'java': se ata $clave al JDK $linea, que el manifiesto no instala (instala: $($pedidos['java'] -join ', '))"
                continue
            }
            if (-not $pedidos.ContainsKey('java')) {
                $avisos += "seccion 'java': se ata $clave al JDK $linea, que el manifiesto no instala; tendra que estar ya en la maquina"
            }

            $ataduras[$clave] = $linea
        }
    }

    # Se recorre el CATALOGO y no lo pedido, para que el orden de instalacion
    # sea siempre el mismo: Java antes que Maven y Gradle, que lo necesitan.
    foreach ($e in $catalogo) {
        if (-not $pedidos.ContainsKey($e.Clave)) { continue }

        $paquetes = $null
        if ($e.ParamPaquetes -and $Config.paquetes) {
            $prop = $Config.paquetes.PSObject.Properties[$e.Clave]
            if ($prop -and $prop.Value) { $paquetes = @($prop.Value) -join ',' }
        }

        # De menor a mayor: si el Setup ordena el PATH por orden de llegada, la
        # version mas alta acaba delante, que es la que se espera por defecto.
        $ordenadas = @($pedidos[$e.Clave] | Sort-Object {
            try { [version]($_ -replace '^(\d+)$', '$1.0') } catch { [version]'0.0' }
        })

        foreach ($v in $ordenadas) {
            $runtimes += [PSCustomObject]@{
                Clave    = $e.Clave
                Nombre   = $e.Nombre
                Version  = $v
                Paquetes = $paquetes
                Java     = $(if ($ataduras.ContainsKey($e.Clave)) { $ataduras[$e.Clave] } else { $null })
                Entrada  = $e
            }
        }
    }

    return [PSCustomObject]@{ Runtimes = $runtimes; Errores = $errores; Avisos = $avisos }
}

function Read-DevEnvLock {
    <#
    .SYNOPSIS
        Valida un devenv.lock.json ya cargado y devuelve que instalar.
    .DESCRIPTION
        El lockfile es al devenv.json lo que un package-lock.json al package.json:
        el manifiesto dice "Python 3.12", el lock dice "3.12.10". Sirve para que
        dos maquinas monten lo MISMO y no dos parches distintos de la misma linea.

        Cada entrada trae linea y exacta. Se usa la exacta solo si el Setup de
        ese runtime la admite -lo dice Fijable en el catalogo-; si no, se cae a
        la linea y se avisa, porque prometer un pin que no se puede cumplir es
        peor que no tenerlo.

        Un runtime puede traer varias entradas en una lista, igual que en el
        manifiesto: una maquina con dos JDK no se describe con una sola.
    #>
    param([AllowNull()]$Config)

    $errores  = @()
    $runtimes = @()

    if (-not $Config) {
        return [PSCustomObject]@{ Runtimes = @(); Errores = @('el lock esta vacio o no es JSON valido') }
    }
    if ($Config.version -and [int]$Config.version -gt 1) {
        $errores += "el lock declara version $($Config.version) y este kit entiende hasta la 1"
    }
    if (-not $Config.runtimes) {
        $errores += "el lock no tiene seccion 'runtimes'"
        return [PSCustomObject]@{ Runtimes = @(); Errores = $errores }
    }

    $catalogo = Get-RuntimeCatalog
    $pedidos  = @{}
    foreach ($p in $Config.runtimes.PSObject.Properties) {
        $clave = $p.Name.ToLowerInvariant()
        $e = @($catalogo | Where-Object { $_.Clave -eq $clave })
        if ($e.Count -eq 0) {
            $errores += "runtime desconocido en el lock: '$($p.Name)'"
            continue
        }
        # Una entrada suelta y una lista se tratan igual a partir de aqui.
        $pedidos[$clave] = @($p.Value)
    }

    foreach ($e in $catalogo) {
        if (-not $pedidos.ContainsKey($e.Clave)) { continue }

        foreach ($v in $pedidos[$e.Clave]) {
            $linea  = if ($v.linea)  { [string]$v.linea }  else { $null }
            $exacta = if ($v.exacta) { [string]$v.exacta } else { $null }

            if (-not $linea -and -not $exacta) {
                $errores += "$($e.Clave): la entrada del lock no trae ni linea ni exacta"
                continue
            }

            $usar = if ($e.Fijable -and $exacta) { $exacta } else { $linea }
            if (-not $usar) { $usar = $exacta }

            $runtimes += [PSCustomObject]@{
                Clave    = $e.Clave
                Nombre   = $e.Nombre
                Version  = $usar
                Exacta   = $exacta
                Linea    = $linea
                Fijado   = [bool]($e.Fijable -and $exacta)
                Sha256   = if ($v.sha256) { [string]$v.sha256 } else { $null }
                Paquetes = $null
                Java     = $(if ($v.java) { [string]$v.java } else { $null })
                Entrada  = $e
            }
        }
    }

    return [PSCustomObject]@{ Runtimes = $runtimes; Errores = $errores }
}
