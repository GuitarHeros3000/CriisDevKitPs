#Requires -Version 5.1
<#
    Menu: el pintado de la pantalla principal, la de un grupo y la de todas.

    Cada pantalla es una lista de lineas, y cada linea, trozos de texto con su
    color. Se construyen aparte de pintarlas (Write-MenuLineas) para que las
    pruebas comparen la maqueta del README con lo que el menu pinta de verdad.

    Parte de lib\Menu.ps1, que es quien la carga (ver alli el orden).
#>

function New-MenuLinea {
    <# Una linea: texto y color alternados (New-MenuLinea '  0  ' Cyan 'Empezar' ''). '' = el color normal. #>
    $partes = @()
    for ($i = 0; $i -lt $args.Count; $i += 2) {
        $partes += [PSCustomObject]@{ Texto = [string]$args[$i]; Color = $(if ($i + 1 -lt $args.Count) { [string]$args[$i + 1] } else { '' }) }
    }
    return [PSCustomObject]@{ Partes = $partes }
}

function Write-MenuLineas {
    param([object[]]$Lineas)
    foreach ($l in $Lineas) {
        $p = @($l.Partes)
        for ($i = 0; $i -lt $p.Count; $i++) {
            $w = @{ Object = $p[$i].Texto; NoNewline = ($i -lt $p.Count - 1) }
            if ($p[$i].Color) { $w.ForegroundColor = $p[$i].Color }
            Write-Host @w
        }
    }
}

function Get-MenuTexto {
    <# Las lineas como texto, sin colores ni espacios al final: lo que se ve. #>
    param([object[]]$Lineas)
    return (@($Lineas | ForEach-Object { ((@($_.Partes) | ForEach-Object { $_.Texto }) -join '').TrimEnd() }) -join "`n")
}

function Get-MenuCabecera {
    param([string]$Titulo)
    return @(
        (New-MenuLinea '  ============================================================' 'Cyan')
        (New-MenuLinea "   CriisDevKit v$KitVersion" 'Cyan' "   $Titulo" 'DarkGray')
        (New-MenuLinea '  ============================================================' 'Cyan')
    )
}

function Format-Opcion {
    param($Op, $Estado)

    $marca = if ($Op.Clave -and $Estado[$Op.Clave]) { "[$($Estado[$Op.Clave])]" } else { '' }
    return ("{0,2}  {1} {2}" -f $Op.Num, $Op.Texto.PadRight(10), $marca)
}

function Get-MenuLineasGrupo {
    <#
        Las opciones de un grupo, por secciones si las tiene (sin ellas con
        -SinSecciones: en la lista de todas, el titulo del grupo y el de sus
        secciones se confundian). Instalar va en dos columnas y con la version
        instalada al lado: nueve runtimes en una sola lista dejaban media
        pantalla vacia.
    #>
    param($Grupo, $Opciones, $Estado, [switch]$SinSecciones)
    $ops = @($Opciones | Where-Object { $_.Grupo -eq $Grupo.Id } | Sort-Object Num)
    if (-not $SinSecciones) {
        # Cada seccion donde empieza (su numero mas bajo) y con todas las suyas
        # juntas: una opcion nueva lleva el numero siguiente del grupo (75, 76...)
        # sin renumerar las de antes, y sale en su seccion, no en una suelta al final.
        $inicio = @{}
        foreach ($o in $ops) { if (-not $inicio.ContainsKey("$($o.Seccion)")) { $inicio["$($o.Seccion)"] = $o.Num } }
        $ops = @($ops | Sort-Object @{ Expression = { $inicio["$($_.Seccion)"] } }, Num)
    }
    $l = @()
    if ($Grupo.Id -eq 'INSTALAR') {
        $mitad = [math]::Ceiling($ops.Count / 2)
        for ($i = 0; $i -lt $mitad; $i++) {
            $linea = "    " + (Format-Opcion -Op $ops[$i] -Estado $Estado)
            if ($i + $mitad -lt $ops.Count) { $linea = $linea.PadRight(34) + (Format-Opcion -Op $ops[$i + $mitad] -Estado $Estado) }
            $l += New-MenuLinea $linea ''
        }
        return $l
    }
    $seccion = $null
    foreach ($o in $ops) {
        if (-not $SinSecciones -and $o.Seccion -and $o.Seccion -ne $seccion) {
            if ($seccion) { $l += New-MenuLinea '' }
            $l += New-MenuLinea "   $($o.Seccion)" 'DarkCyan'
            $seccion = $o.Seccion
        }
        $l += New-MenuLinea ("    {0,2}  {1}" -f $o.Num, $o.Texto) ''
    }
    return $l
}

function Get-UltimosProyectos {
    <#
        El ultimo proyecto de Android y el de PHP (sus carpetas, si siguen
        existiendo): lo que propone Intro en sus opciones. Para la pantalla
        principal: carga solo las bases de sus librerias, donde se dice en que
        archivo se apuntan (unos 60 ms), no las librerias enteras (medio segundo
        cada vez que se pinta).
    #>
    . (Join-Path $DevKitRoot 'lib\android\Base.ps1')
    . (Join-Path $DevKitRoot 'lib\php\Base.ps1')
    return [PSCustomObject]@{
        Android = Get-KitCarpetaGuardada -Archivo $AndroidUltimoProyecto
        Php     = Get-KitCarpetaGuardada -Archivo $PhpUltimoProyecto
    }
}

function Get-MenuLineasInstalado {
    <#
        Lo instalado, en las lineas que haga falta para no pasar de -Ancho
        columnas: las de debajo, alineadas con la primera. En una sola, con los
        nueve runtimes, PHP, Android y MariaDB, eran unas 150 columnas, y la
        consola la partia a mitad de palabra. Un nombre no se parte nunca.
    #>
    param($Estado, [int]$Ancho = 66)
    $puestos = @($Estado.Keys | Where-Object { $Estado[$_] } | Sort-Object)
    if ($puestos.Count -eq 0) { return @(New-MenuLinea '   Instalado: nada todavia' 'DarkGray') }
    $pre = '   Instalado: '
    $trozos = @(Split-MenuElementos -Elementos @($puestos | ForEach-Object { "$_ $($Estado[$_])" }) -Prefijo $pre.Length -Separador '   ' -Ancho $Ancho)
    $l = @()
    for ($i = 0; $i -lt $trozos.Count; $i++) { $l += New-MenuLinea $(if ($i) { ' ' * $pre.Length } else { $pre }) 'DarkGray' $trozos[$i] 'Green' }
    return $l
}

function Split-MenuElementos {
    <#
        Reparte -Elementos en lineas de -Ancho columnas como mucho, contando un
        prefijo de -Prefijo columnas, con -Separador entre ellos; ninguno se parte
        (uno mas largo que la linea va solo en la suya). Devuelve el texto de cada
        linea, sin el prefijo. Lo usan lo instalado y la ayuda de una opcion.
    #>
    param([string[]]$Elementos, [int]$Prefijo, [string]$Separador, [int]$Ancho = 66)
    $lineas = @(); $linea = @()
    foreach ($e in $Elementos) {
        if ($linea.Count -and ($Prefijo + (@($linea + $e) -join $Separador).Length) -gt $Ancho) { $lineas += ($linea -join $Separador); $linea = @() }
        $linea += $e
    }
    if ($linea.Count) { $lineas += ($linea -join $Separador) }
    return $lineas
}

function Get-MenuLineaProyectos {
    <#
        La linea de los ultimos proyectos, debajo de lo instalado: el nombre de
        su carpeta (la ruta entera sale al preguntar). Sin ninguno, nada. Cabe en
        la pantalla: un nombre largo se corta.
    #>
    param($Proyectos)
    if (-not $Proyectos -or -not ($Proyectos.Android -or $Proyectos.Php)) { return @() }
    $cuales = @(
        if ($Proyectos.Android) { [PSCustomObject]@{ Etiqueta = '  Android '; Nombre = (Split-Path -Leaf $Proyectos.Android) } }
        if ($Proyectos.Php) { [PSCustomObject]@{ Etiqueta = '  PHP '; Nombre = (Split-Path -Leaf $Proyectos.Php) } })
    # Lo que queda de las 66 columnas, a partes iguales entre los nombres que haya.
    $cabe = [math]::Floor((66 - '   Ultimo proyecto:'.Length - (($cuales | ForEach-Object { $_.Etiqueta.Length }) | Measure-Object -Sum).Sum) / $cuales.Count)
    $partes = @('   Ultimo proyecto:', 'DarkGray')
    foreach ($c in $cuales) {
        $n = if ($c.Nombre.Length -gt $cabe) { $c.Nombre.Substring(0, $cabe - 3) + '...' } else { $c.Nombre }
        $partes += @($c.Etiqueta, 'DarkGray', $n, 'Green')
    }
    return @(New-MenuLinea @partes)
}

function Get-MenuLineaRepetir {
    <#
        La linea de la r (repetir la ultima opcion con las mismas respuestas),
        solo si ya se ejecuto alguna. Cabe en la pantalla: un texto largo se corta.
    #>
    param($Ultima)
    if (-not $Ultima) { return @() }
    $linea = "     r  Repetir la $($Ultima.Num) ($($Ultima.Texto))"
    if ($linea.Length -gt 66) { $linea = $linea.Substring(0, 62) + '...)' }
    return @(New-MenuLinea $linea 'DarkGray')
}

function Get-PantallaMenu {
    <#
        La pantalla principal: lo instalado, el 0 y una linea por grupo, con su
        letra, de que va y que numeros tiene. Antes estaban todas las opciones
        aqui: 80 lineas, mas que una ventana de consola.
    #>
    param($Opciones, $Grupos, $Estado, $Ultima, $Proyectos)
    $l = @(Get-MenuCabecera -Titulo '-   entornos de desarrollo sin admin')

    # Lo instalado, arriba del todo: es la pregunta con la que uno llega. Y
    # debajo, los proyectos de la ultima vez: lo que usara Intro en la 60 o en
    # las de PHP, para no compilar el que no era.
    $l += New-MenuLinea ''
    $l += @(Get-MenuLineasInstalado -Estado $Estado)
    $l += @(Get-MenuLineaProyectos -Proyectos $Proyectos)

    # El arranque guiado, antes que nada: en un equipo nuevo es lo unico que
    # hace falta saber, y el resto del menu se puede ignorar.
    foreach ($o in @($Opciones | Where-Object { $_.Grupo -eq 'PRIMERO' })) {
        $l += New-MenuLinea ''
        $l += New-MenuLinea ("     {0}  {1}" -f $o.Num, $o.Texto) 'Cyan'
    }

    $l += New-MenuLinea ''
    foreach ($g in $Grupos) {
        $nums = @($Opciones | Where-Object { $_.Grupo -eq $g.Id } | ForEach-Object { [int]$_.Num } | Sort-Object)
        $rango = if ($nums.Count) { "$($nums[0])-$($nums[-1])" } else { '' }
        $l += New-MenuLinea "     $($g.Letra)  " 'Cyan' $g.Nombre.PadRight(10) 'Yellow' $g.Resumen.PadRight(40) '' $rango.PadLeft(5) 'DarkGray'
    }
    $l += New-MenuLinea ''
    $l += @(Get-MenuLineaRepetir -Ultima $Ultima)
    $l += New-MenuLinea '     t  Todas las opciones     ?  Ayuda     q  Salir' 'DarkGray'
    $l += New-MenuLinea ''
    return $l
}

function Get-PantallaGrupo {
    <# La pantalla de un grupo: sus opciones, y como volver. #>
    param($Grupo, $Opciones, $Estado, $Ultima)
    $l = @(Get-MenuCabecera -Titulo ">   $($Grupo.Nombre)")
    $l += New-MenuLinea ''
    $l += @(Get-MenuLineasGrupo -Grupo $Grupo -Opciones $Opciones -Estado $Estado)
    $l += New-MenuLinea ''
    $l += @(Get-MenuLineaRepetir -Ultima $Ultima)
    $l += New-MenuLinea '     Intro  volver          q  salir' 'DarkGray'
    $l += New-MenuLinea ''
    return $l
}

function Get-PantallaTodas {
    <# Todas las opciones de todos los grupos, como era el menu antes (la "t"). #>
    param($Opciones, $Grupos, $Estado, $Ultima)
    $l = @(Get-MenuCabecera -Titulo '-   todas las opciones')
    foreach ($o in @($Opciones | Where-Object { $_.Grupo -eq 'PRIMERO' })) {
        $l += New-MenuLinea ''
        $l += New-MenuLinea ("     {0}  {1}" -f $o.Num, $o.Texto) 'Cyan'
    }
    foreach ($g in $Grupos) {
        $l += New-MenuLinea ''
        $l += New-MenuLinea "   $($g.Nombre.ToUpperInvariant())" 'Yellow' "   ($($g.Letra))" 'DarkGray'
        $l += @(Get-MenuLineasGrupo -Grupo $g -Opciones $Opciones -Estado $Estado -SinSecciones)
    }
    $l += New-MenuLinea ''
    $l += @(Get-MenuLineaRepetir -Ultima $Ultima)
    $l += New-MenuLinea '     Intro  volver          q  salir' 'DarkGray'
    $l += New-MenuLinea ''
    return $l
}
