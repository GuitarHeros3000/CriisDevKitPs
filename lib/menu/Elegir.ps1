#Requires -Version 5.1
<#
    Menu: lo que se escribe en una pantalla (una letra, un numero, ?, r, t, q o
    una palabra que se busca) y que se hace con ello (Resolve-EleccionMenu); y
    la busqueda, con su pantalla.

    Parte de lib\Menu.ps1, que es quien la carga (ver alli el orden).
#>

function ConvertTo-MenuBusqueda {
    <# Un texto para comparar: en minusculas y sin tildes (el menu no las lleva; quien busca, a veces si). #>
    param([AllowEmptyString()][string]$Texto)
    $d = "$Texto".ToLowerInvariant().Normalize([Text.NormalizationForm]::FormD)
    return (-join @($d.ToCharArray() | Where-Object { [Globalization.CharUnicodeInfo]::GetUnicodeCategory($_) -ne 'NonSpacingMark' })).Trim()
}

function Get-MenuPalabras {
    <#
        Las palabras de un texto para buscar: sin mayusculas ni tildes, partido
        por lo que no es letra o numero, y los nombres de comando por sus
        mayusculas (Start-AndroidLog: start, android, log).
    #>
    param([AllowEmptyString()][string]$Texto)
    return @((ConvertTo-MenuBusqueda ("$Texto" -creplace '([a-z])([A-Z])', '$1 $2')) -split '[^a-z0-9+]+' | Where-Object { $_ })
}

function Find-OpcionesMenu {
    <#
        Las opciones en las que CADA palabra de -Texto empieza alguna de las
        suyas: las de su texto, su grupo, su comando (Start-AndroidLog) o sus
        palabras de busqueda (Busca: log, logcat...). Por el principio y no en
        medio, para que "depur" encuentre depurar y "red" no encuentre
        redistribuible. Por numero.
    #>
    param([AllowEmptyString()][string]$Texto, [object[]]$Opciones, [object[]]$Grupos)
    $buscadas = @(Get-MenuPalabras $Texto)
    if (-not $buscadas.Count) { return @() }
    $res = foreach ($o in $Opciones) {
        $g = @($Grupos | Where-Object { $_.Id -eq $o.Grupo })[0]
        $suyas = @(Get-MenuPalabras "$($o.Texto) $($g.Nombre) $("$($o.Bat)" -replace '\.bat$', '') $($o.Busca)")
        $faltan = @($buscadas | Where-Object { $b = $_; -not @($suyas | Where-Object { $_.StartsWith($b) }).Count })
        if (-not $faltan.Count) { $o }
    }
    return @($res | Sort-Object Num)
}

function Get-PantallaBusqueda {
    <#
        Lo que se encontro (Find-OpcionesMenu), cada una con su grupo al lado.
        Si es una sola, Intro la abre.
    #>
    param([string]$Texto, $Opciones, $Grupos, $Ultima)
    $res = @(Find-OpcionesMenu -Texto $Texto -Opciones $Opciones -Grupos $Grupos)
    $l = @(Get-MenuCabecera -Titulo ">   buscar '$Texto'")
    $l += New-MenuLinea ''
    foreach ($o in $res) {
        $g = @($Grupos | Where-Object { $_.Id -eq $o.Grupo })[0]
        $l += New-MenuLinea ("    {0,2}  {1}" -f $o.Num, $o.Texto).PadRight(54) '' $(if ($g) { $g.Nombre } else { '' }) 'DarkGray'
    }
    $l += New-MenuLinea ''
    $l += @(Get-MenuLineaRepetir -Ultima $Ultima)
    if ($res.Count -eq 1) { $l += New-MenuLinea "     Intro  abrir la $($res[0].Num)          q  salir" 'DarkGray' }
    else { $l += New-MenuLinea '     Intro  volver          q  salir' 'DarkGray' }
    $l += New-MenuLinea ''
    return $l
}

function Resolve-EleccionMenu {
    <#
        Que hacer con lo que se escribe en el menu (-Texto), segun la pantalla en
        la que se este (-Vista: '' la principal, TODAS, BUSCAR:<texto> o el Id de
        un grupo). Devuelve Accion y, segun ella, Grupo, Opcion, Busqueda o
        Mensaje:

          salir   q
          volver  Intro dentro de un grupo, de "todas" o de una busqueda
          nada    Intro en la principal: se vuelve a pintar
          grupo   su letra o su nombre (android), desde cualquier pantalla
          todas   t
          repetir r: la ultima opcion, con las mismas respuestas
          ayudamenu  ? (o ayuda): como se usa el menu
          ayuda   ?77, ? 77 o 77?: que hace esa opcion, sin ejecutarla
          opcion  su numero, desde cualquier pantalla: quien se lo sabe no
                  tiene que pasar por el grupo. E Intro en una busqueda que
                  encontro una sola
          buscar  lo demas, si encuentra algo (Find-OpcionesMenu): log, apk...
          error   lo que no se encuentra, con el porque
    #>
    param([AllowEmptyString()][string]$Texto, [string]$Vista, [object[]]$Opciones, [object[]]$Grupos)
    # Sin pasar a minusculas: -eq e -in ya no distinguen.
    $t = "$Texto".Trim()
    $r = @{ Accion = 'error'; Grupo = $null; Opcion = $null; Busqueda = $null; Mensaje = $null }
    if (-not $t) {
        $r.Accion = $(if ($Vista) { 'volver' } else { 'nada' })
        if ($Vista -like 'BUSCAR:*') {
            $res = @(Find-OpcionesMenu -Texto $Vista.Substring(7) -Opciones $Opciones -Grupos $Grupos)
            if ($res.Count -eq 1) { $r.Accion = 'opcion'; $r.Opcion = $res[0] }
        }
    }
    elseif ($t -in @('q', 'salir', 'exit')) { $r.Accion = 'salir' }
    elseif ($t -in @('t', 'todas')) { $r.Accion = 'todas' }
    elseif ($t -in @('r', 'repetir')) { $r.Accion = 'repetir' }
    elseif ($t -in @('?', 'ayuda')) { $r.Accion = 'ayudamenu' }
    elseif ($t -match '^\?\s*(\d+)$' -or $t -match '^(\d+)\s*\?$') {
        $num = $Matches[1].TrimStart('0'); if (-not $num) { $num = '0' }
        $o = @($Opciones | Where-Object { [string]$_.Num -eq $num })[0]
        $retirada = (Get-OpcionesRetiradas)[$num]
        if ($o) { $r.Accion = 'ayuda'; $r.Opcion = $o }
        elseif ($retirada) { $r.Mensaje = $retirada }
        else { $r.Mensaje = "No hay opcion $num." }
    }
    elseif ($g = @($Grupos | Where-Object { $_.Letra -eq $t -or (ConvertTo-MenuBusqueda $_.Nombre) -eq (ConvertTo-MenuBusqueda $t) })[0]) { $r.Accion = 'grupo'; $r.Grupo = $g }
    elseif ($t -match '^\d+$') {
        # Como texto y sin ceros delante: "07" es la 7, y un numero larguisimo
        # no revienta al convertirlo.
        $num = $t.TrimStart('0'); if (-not $num) { $num = '0' }
        $o = @($Opciones | Where-Object { [string]$_.Num -eq $num })[0]
        $retirada = (Get-OpcionesRetiradas)[$num]
        if ($o) { $r.Accion = 'opcion'; $r.Opcion = $o }
        elseif ($retirada) { $r.Mensaje = $retirada }
        else { $r.Mensaje = "No hay opcion $num." }
    }
    # Una letra suelta que no es de un grupo: buscarla encontraria casi todo.
    elseif ($t.Length -lt 2) { $r.Mensaje = "'$t' no es una opcion: una letra abre su grupo, un numero va a su opcion, y una palabra la busca (? = ayuda)." }
    elseif (@(Find-OpcionesMenu -Texto $t -Opciones $Opciones -Grupos $Grupos).Count) { $r.Accion = 'buscar'; $r.Busqueda = $t }
    else { $r.Mensaje = "Nada con '$t'. Prueba con otra palabra (log, apk, proxy...), o con la t para verlas todas." }
    return [PSCustomObject]$r
}
