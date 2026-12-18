#Requires -Version 5.1
<#
    PHP: el estado de un sistema (99, -Estado), todo junto y por servicio. Lo que
    se sabe de cada uno estaba repartido entre la 82 (su vendor), la 83 (su codigo
    adaptado), la 97 (sus conexiones), la 98 (sus repositorios privados) y la 99
    (su PHP, su puerto, si esta levantado y a donde llama la interfaz). Aqui no se
    cambia nada: solo se mira.

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden). Usa lo de
    Servidor, Copia, Credenciales, Adaptar y Conexiones: va despues de ellas.
#>

function Get-ComposerVendorEstado {
    <#
        Si el vendor de -Proyecto esta como lo pide su composer.lock. Estado:
          - 'no-hace-falta': su composer.json no pide paquetes (o no lo tiene);
          - 'falta': no hay vendor\autoload.php (la 82 lo instala);
          - 'al-dia': tiene todos los del composer.lock, con su version;
          - 'distinto': le faltan, o tiene otra version (alguien actualizo el
            composer.lock y aqui no se volvio a instalar);
          - 'sin-lock': no hay composer.lock con que compararlo, o no se lee.
        Paquetes (cuantos hay en vendor), Faltan (nombres) y OtraVersion
        (nombre, la del composer.lock y la que hay).
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    $r = [ordered]@{ Estado = 'no-hace-falta'; Paquetes = 0; Faltan = @(); OtraVersion = @() }
    $cj = Join-Path $Proyecto 'composer.json'
    if (-not (Test-Path -LiteralPath $cj -PathType Leaf)) { return [PSCustomObject]$r }
    if (-not @(Get-ComposerPaquetesPedidos -Json ([IO.File]::ReadAllText($cj))).Count) { return [PSCustomObject]$r }
    $vendor = Join-Path $Proyecto 'vendor'
    if (-not (Test-Path -LiteralPath (Join-Path $vendor 'autoload.php') -PathType Leaf)) { $r.Estado = 'falta'; return [PSCustomObject]$r }
    # Lo que hay, de su composer\installed.json (como una copia de la 82). @{} no
    # distingue mayusculas, como Composer en los nombres de paquete.
    $hay = @{}
    foreach ($p in @(Get-ComposerCopiaPaquetes -Vendor $vendor)) { $hay[$p.Nombre] = $p.Version }
    $r.Paquetes = $hay.Count
    $lock = Join-Path $Proyecto 'composer.lock'
    $j = if (Test-Path -LiteralPath $lock -PathType Leaf) { ConvertFrom-PhpJson -Texto ([IO.File]::ReadAllText($lock)) } else { $null }
    if ($j -isnot [System.Collections.IDictionary]) { $r.Estado = 'sin-lock'; return [PSCustomObject]$r }
    foreach ($sec in 'packages', 'packages-dev') {
        if ($j[$sec] -isnot [array]) { continue }
        foreach ($p in $j[$sec]) {
            # Los metapaquetes no tienen carpeta: en vendor no estan.
            if ($p -isnot [System.Collections.IDictionary] -or -not "$($p['name'])" -or "$($p['type'])" -eq 'metapackage') { continue }
            $n = "$($p['name'])"
            if (-not $hay.ContainsKey($n)) { $r.Faltan += $n }
            elseif ("$($p['version'])" -ne $hay[$n]) { $r.OtraVersion += [PSCustomObject]@{ Nombre = $n; EnLock = "$($p['version'])"; Hay = $hay[$n] } }
        }
    }
    $r.Estado = if ($r.Faltan.Count -or $r.OtraVersion.Count) { 'distinto' } else { 'al-dia' }
    return [PSCustomObject]$r
}

function Get-PhpSistemaEstado {
    <#
        El estado de los servicios de -Sistema (99, -Estado). De cada uno, lo de
        su plan (Get-PhpServiciosPlan: Proyecto, Puerto, Interfaz, Php, Motivo,
        Restriccion, Estado y Error) y:
          - Levantado: 'kit' (un php -S del kit en su puerto), 'otro' (lo ocupa
            otro programa) o $null (parado);
          - Adaptado: lo que cambio el kit en su carpeta y sigue sin deshacer
            (Get-PhpAdaptacionPendiente: la 83 en una API, la 99 en la interfaz);
          - de una API: Vendor (Get-ComposerVendorEstado), Repos (sus
            repositorios privados, probados con su credencial como la 98:
            Test-ComposerRepositoriosDelProyecto) y Conexiones
            (Get-PhpConexionesDelProyecto);
          - de la interfaz: ALocal (direcciones que ya van a este equipo),
            SinCambiar (las de tus APIs de este equipo que aun van a su
            servidor) y Servidores (a que otros llama: Host, Direcciones y Pasan,
            a donde iran al levantarla si en la 99 se dijo otro).
        Cada direccion de repositorio se pide una vez aunque la usen varias APIs
        (suelen compartir uno). -Ocupado, -Procesos y -Pedir, para probarlo sin
        puertos, procesos ni red.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Sistema,
        [string]$Archivo = $PhpServiciosArchivo,
        [scriptblock]$Ocupado = { param($p) Test-PuertoOcupado -Puerto $p },
        [object[]]$Procesos,
        [scriptblock]$Pedir = { param($u, $c) Invoke-ComposerPeticion -Uri $u -Cabeceras $c }
    )
    $plan = @(Get-PhpServiciosPlan -Sistema $Sistema -Archivo $Archivo -Ocupado $Ocupado)
    $ocupados = @($plan | Where-Object { $_.Estado -eq 'ocupado' } | ForEach-Object { [int]$_.Puerto })
    $delKit = @()
    if ($ocupados.Count) {
        if (-not $PSBoundParameters.ContainsKey('Procesos')) { $Procesos = Get-PhpProcesos }
        $delKit = @((Get-PhpServidoresParaParar -Procesos $Procesos -Puertos $ocupados).Php | ForEach-Object {
            [int][regex]::Match("$($_.CommandLine)", '\s-S\s+"?[^\s"]*:(\d+)').Groups[1].Value })
    }
    $locales = Get-PhpServiciosLocales -Plan $plan

    # Una vez por direccion. El bloque se ejecuta dentro de Test-ComposerRepositorio
    # y ve estas variables por su nombre: por eso no se llaman como las suyas
    # ($Pedir, $base...), o se llamaria a si mismo.
    $estadoVistas = @{}
    $estadoPedirDe = $Pedir
    $estadoPedir = {
        param($u, $c)
        if (-not $estadoVistas.ContainsKey($u)) {
            try { $estadoVistas[$u] = @{ R = (& $estadoPedirDe $u $c) } }
            catch { $estadoVistas[$u] = @{ Fallo = $_.Exception } }
        }
        if ($estadoVistas[$u].Fallo) { throw $estadoVistas[$u].Fallo }
        return $estadoVistas[$u].R
    }

    foreach ($e in $plan) {
        $s = [ordered]@{
            Proyecto = $e.Proyecto; Puerto = $e.Puerto; Interfaz = $e.Interfaz; Php = $e.Php; Motivo = $e.Motivo
            Restriccion = $e.Restriccion; Estado = $e.Estado; Error = $e.Error
            Levantado = $(if ($e.Estado -eq 'ocupado') { if ($delKit -contains [int]$e.Puerto) { 'kit' } else { 'otro' } })
            Adaptado = $null; Vendor = $null; Repos = @(); Conexiones = $null; ALocal = 0; SinCambiar = 0; Servidores = @()
        }
        if ($e.Estado -ne 'no-existe') {
            $s.Adaptado = Get-PhpAdaptacionPendiente -Carpeta $e.Proyecto
            if ($e.Interfaz) {
                $dirs = @(Get-PhpInterfazDirecciones -Carpeta $e.Proyecto)
                $s.ALocal = @($dirs | Where-Object { $_.Host -in @('127.0.0.1', 'localhost') }).Count
                $s.SinCambiar = @($dirs | Where-Object { $_.Host -notin @('127.0.0.1', 'localhost') -and $locales.ContainsKey($_.Puerto) }).Count
                $dichos = Get-PhpInterfazServidoresGuardados -Interfaz $e.Proyecto
                $s.Servidores = @(Get-PhpInterfazServidores -Carpeta $e.Proyecto -Puertos @($locales.Keys) -Direcciones $dirs | ForEach-Object {
                    [PSCustomObject]@{ Host = $_.Host; Direcciones = $_.Direcciones; Pasan = $(if ($dichos[$_.Host] -and $dichos[$_.Host] -ne $_.Host) { $dichos[$_.Host] }) }
                })
            }
            else {
                $s.Vendor = Get-ComposerVendorEstado -Proyecto $e.Proyecto
                $s.Repos = @(Test-ComposerRepositoriosDelProyecto -Proyecto $e.Proyecto -Pedir $estadoPedir)
                $s.Conexiones = Get-PhpConexionesDelProyecto -Proyecto $e.Proyecto
            }
        }
        [PSCustomObject]$s
    }
}

function Format-PhpSistemaEstado {
    <#
        Lo de Get-PhpSistemaEstado, en lineas para ensenarlo: Texto y Color (verde
        lo que esta bien, gris lo que solo informa, amarillo lo que pide hacer algo
        y rojo lo que no va). Cada cosa dice con que opcion se arregla.
    #>
    param([AllowEmptyCollection()][object[]]$Servicios = @())
    $l = { param($t, $c) [PSCustomObject]@{ Texto = "         $t"; Color = $c } }
    foreach ($s in $Servicios) {
        [PSCustomObject]@{ Texto = ("  :{0,-6} {1}{2}" -f $s.Puerto, $s.Proyecto, $(if ($s.Interfaz) { '  [interfaz]' })); Color = 'White' }
        if ($s.Estado -eq 'no-existe') { & $l 'Su carpeta ya no existe: quitalo con la 99 y q.' 'Red'; continue }

        # Su PHP (la interfaz no tiene: son archivos estaticos) y si esta levantado.
        if ($s.Estado -eq 'sin-php') { & $l "Sin PHP: $($s.Error)." 'Red' }
        elseif ($s.Interfaz) { & $l 'Archivos estaticos (el servidor de PHP los sirve tal cual).' 'Gray' }
        else {
            switch ("$($s.Motivo)") {
                'fijada'         { & $l "PHP $($s.Php), el fijado para este proyecto (la 96)." 'Gray' }
                'proyecto'       { & $l "PHP $($s.Php), el que pide su composer.json ($($s.Restriccion))." 'Gray' }
                'ninguna-encaja' { & $l "PHP $($s.Php): su composer.json pide $($s.Restriccion) y no tienes ninguno que encaje (la 80)." 'Yellow' }
                default          { & $l "PHP $($s.Php), el mas reciente." 'Gray' }
            }
        }
        # Con "$()": un $(if) sin salida no es $null, y un switch sobre el no entra ni en default.
        switch ("$($s.Levantado)") {
            'kit'   { & $l 'Levantado (php -S del kit).' 'Green' }
            'otro'  { & $l "Su puerto lo usa otro programa: la 99 no puede levantarlo ahi." 'Yellow' }
            default { & $l 'Parado.' 'Gray' }
        }

        if ($s.Interfaz) {
            if ($s.Adaptado) { & $l "Llama a tus APIs de este equipo ($($s.ALocal) direcciones): lo cambio el kit el $($s.Adaptado.Fecha.ToString('dd/MM/yyyy HH:mm')). No lo subas; la 99 y d la deja como estaba." 'Yellow' }
            elseif ($s.ALocal) { & $l "Llama a este equipo en $($s.ALocal) direcciones." 'Gray' }
            if ($s.SinCambiar) { & $l "$($s.SinCambiar) direcciones de tus APIs de este equipo aun van a su servidor: al levantarla, la 99 las cambia." 'Yellow' }
            foreach ($h in @($s.Servidores)) {
                & $l "Las demas APIs ($($h.Direcciones) direcciones) van a $($h.Host)$(if ($h.Pasan) { "; al levantarla pasan a $($h.Pasan) (lo dijiste en la 99)" })." 'Gray'
            }
            if (-not $s.ALocal -and -not $s.SinCambiar -and -not @($s.Servidores).Count) { & $l 'No llama a ninguna API con puerto (en sus .js y .json).' 'Gray' }
            continue
        }

        # Su vendor (82).
        $v = $s.Vendor
        switch ("$($v.Estado)") {
            'falta'    { & $l 'Sin vendor: instala sus paquetes con la 82.' 'Yellow' }
            'al-dia'   { & $l "vendor al dia con su composer.lock ($($v.Paquetes) paquetes)." 'Green' }
            'sin-lock' { & $l "vendor con $($v.Paquetes) paquetes (sin composer.lock con que compararlo)." 'Gray' }
            'distinto' {
                $que = @()
                if (@($v.Faltan).Count) { $que += "le faltan $(@($v.Faltan).Count) ($((@($v.Faltan) | Select-Object -First 3) -join ', ')$(if (@($v.Faltan).Count -gt 3) { '...' }))" }
                if (@($v.OtraVersion).Count) { $que += "$(@($v.OtraVersion).Count) con otra version ($((@($v.OtraVersion) | Select-Object -First 3 | ForEach-Object { "$($_.Nombre) $($_.Hay) y no $($_.EnLock)" }) -join ', ')$(if (@($v.OtraVersion).Count -gt 3) { '...' }))" }
                & $l "vendor NO coincide con su composer.lock: $($que -join '; '). Vuelve a instalar con la 82." 'Yellow'
            }
        }

        # Sus repositorios privados (98), como los prueba la 98 -Probar.
        foreach ($x in @($s.Repos)) {
            $srv = $x.Repo.Servidor
            if ($x.NoDescifrada) { & $l "Repositorio ${srv}: su credencial guardada no se puede descifrar (es de otro usuario de Windows u otro equipo): vuelve a darla con la 98." 'Yellow' }
            if (-not $x.Prueba.Responde) { & $l "Repositorio $srv NO responde: $($x.Prueba.Fallo.Que). La 98 y p lo mira." 'Red' }
            elseif ($x.Prueba.Fallo) { & $l "Repositorio ${srv}: $($x.Prueba.Fallo.Que)." 'Red' }
            else {
                switch ("$($x.Prueba.Credenciales)") {
                    'no-valen'   { & $l "Repositorio $srv responde, pero tu credencial no vale: la 98." 'Yellow' }
                    'faltan'     { & $l "Repositorio $srv responde y pide credenciales: dalas con la 98." 'Yellow' }
                    'sin-probar' { & $l "Repositorio $srv responde (va por http: tu credencial no se envia en claro)." 'Yellow' }
                    default      { & $l "Repositorio $srv responde." 'Green' }
                }
            }
        }

        # Sus conexiones a base de datos (97 y b).
        $c = $s.Conexiones
        if ($c) {
            $vacias = @($c.Secciones | Where-Object { @($_.Vacios).Count } | ForEach-Object { "$($_.Nombre) ($(@($_.Vacios) -join ', '))" })
            if (@($c.Faltan).Count) { & $l "Su codigo usa conexiones que su config.json no tiene: $(@($c.Faltan) -join ', '). La 97 y b." 'Yellow' }
            if ($vacias.Count) { & $l "Conexiones sin datos en su config.json: $($vacias -join '; '). La 97 y b." 'Yellow' }
            if ($c.Error -and $c.Error -ne 'no tiene config.json') { & $l "Conexiones: $($c.Error)." 'Red' }
            elseif (@($c.Secciones).Count -and -not @($c.Faltan).Count -and -not $vacias.Count) { & $l "Conexiones: $(@($c.Secciones).Count) en su config.json, con todos sus datos." 'Green' }
            # Lo demas que lee su codigo de su config.json, si no encaja.
            foreach ($a in @(Get-PhpConfigAvisos -Conexiones $c)) { & $l $a.Texto $(if ($a.Grave) { 'Red' } else { 'Yellow' }) }
        }

        # Lo que cambio la 83 en su codigo.
        if ($s.Adaptado) { & $l "Codigo adaptado por el kit el $($s.Adaptado.Fecha.ToString('dd/MM/yyyy HH:mm')) ($(@($s.Adaptado.Archivos).Count) archivos): no lo subas; la 83 y d lo deshace." 'Yellow' }
    }
}
