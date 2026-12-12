#Requires -Version 5.1
<#
    PHP: el registro (log) del proyecto en vivo (opcion 92). El laravel.log de
    Laravel, el var\log\dev.log de Symfony y los de CodeIgniter 4, CakePHP y
    Yii 2: los errores en rojo, los avisos en amarillo, y de las trazas solo lo
    que es del proyecto (lo de vendor\ se resume en una linea).

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

# Donde escribe su registro cada framework (por el nombre de $PhpConsolas) y como
# se llama el archivo si todavia no hay ninguno. Con varios .log en la carpeta
# (uno por dia, el de errores y el de debug...), el que se escribio el ultimo.
$PhpRegistros = @(
    [PSCustomObject]@{ Framework = 'Laravel';       Carpeta = 'storage\logs';   Nombre = 'laravel.log' }
    [PSCustomObject]@{ Framework = 'Symfony';       Carpeta = 'var\log';        Nombre = 'dev.log' }
    [PSCustomObject]@{ Framework = 'CodeIgniter 4'; Carpeta = 'writable\logs';  Nombre = $null }
    [PSCustomObject]@{ Framework = 'CakePHP';       Carpeta = 'logs';           Nombre = 'error.log' }
    [PSCustomObject]@{ Framework = 'Yii 2';         Carpeta = 'runtime\logs';   Nombre = 'app.log' }
)

# Los niveles de PSR-3 (los de Monolog), de menos a mas grave. El trace de Yii
# es su debug.
$PhpLogNiveles = @('debug', 'info', 'notice', 'warning', 'error', 'critical', 'alert', 'emergency')

function Get-PhpLogArchivo {
    <#
        El registro del proyecto: el .log mas reciente de la carpeta de su
        framework. Devuelve Ruta, Framework, Carpeta y Existe; si todavia no hay
        ninguno, Ruta es el que se espera (laravel.log...) y Existe $false: se
        puede esperar a que aparezca. $null si no es de ningun framework conocido.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    $fw = Get-PhpConsolaFramework -Proyecto $Proyecto
    if (-not $fw) { return $null }
    $r = @($PhpRegistros | Where-Object { $_.Framework -eq $fw.Framework })[0]
    if (-not $r) { return $null }
    $carpeta = Join-Path $Proyecto $r.Carpeta
    $ultimo = Get-PhpLogMasReciente -Carpeta $carpeta
    $nombre = if ($r.Nombre) { $r.Nombre } else { 'log-' + (Get-Date).ToString('yyyy-MM-dd') + '.log' }
    return [PSCustomObject]@{
        Ruta      = $(if ($ultimo) { $ultimo } else { Join-Path $carpeta $nombre })
        Framework = $fw.Framework
        Carpeta   = $carpeta
        Existe    = [bool]$ultimo
    }
}

function Get-PhpLogMasReciente {
    <# El .log de -Carpeta que se escribio el ultimo, o $null. #>
    param([Parameter(Mandatory=$true)][string]$Carpeta)
    $f = @(Get-ChildItem -LiteralPath $Carpeta -Filter '*.log' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending)[0]
    if ($f) { return $f.FullName }
    return $null
}

function Get-PhpLogNivel {
    <#
        El nivel de una linea que empieza una entrada del registro, o $null si es
        la continuacion de la anterior (la traza de una excepcion). Entiende:
          Monolog (Laravel, Symfony)  [2026-12-11 10:23:45] local.ERROR: ...
          CodeIgniter 4               ERROR - 2026-12-11 10:23:45 --> ...
          CakePHP                     2026-12-11 10:23:45 error: ...
          Yii 2                       2026-12-11 10:23:45 [ip][usuario][sesion][error][categoria] ...
    #>
    param([AllowEmptyString()][string]$Linea)
    $l = "$Linea"
    $m = [regex]::Match($l, '^\[[^\]]+\]\s+[\w.-]+\.(DEBUG|INFO|NOTICE|WARNING|ERROR|CRITICAL|ALERT|EMERGENCY):')
    if (-not $m.Success) { $m = [regex]::Match($l, '^(DEBUG|INFO|NOTICE|WARNING|ERROR|CRITICAL|ALERT|EMERGENCY) - \d{4}-\d\d-\d\d') }
    if (-not $m.Success) { $m = [regex]::Match($l, '^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d (debug|info|notice|warning|error|critical|alert|emergency):') }
    if (-not $m.Success) { $m = [regex]::Match($l, '^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d (?:\[[^\]]*\]){3}\[(error|warning|info|trace)\]') }
    if (-not $m.Success) { return $null }
    $n = $m.Groups[1].Value.ToLowerInvariant()
    if ($n -eq 'trace') { return 'debug' }
    return $n
}

function Get-PhpLogColor {
    <# El color de un nivel: rojo de error para arriba, amarillo los avisos, gris lo de depurar. #>
    param([string]$Nivel)
    $i = [array]::IndexOf($PhpLogNiveles, "$Nivel")
    if ($i -ge 4) { return 'Red' }
    if ($i -eq 3) { return 'Yellow' }
    if ($i -eq 0) { return 'DarkGray' }
    return 'Gray'
}

function New-PhpLogEstado {
    <# Lo que ConvertTo-PhpLogSalida recuerda de un trozo al siguiente. #>
    return @{ Nivel = $null; Vendor = 0 }
}

function ConvertTo-PhpLogSalida {
    <#
        Las lineas del registro tal como se ensenan: Texto y Color. Una entrada
        con nivel por debajo de -NivelMinimo no sale (ni su traza). En las trazas
        ("#12 C:\app\vendor\laravel\..."), las lineas seguidas de vendor\ se
        resumen en una ("... 14 lineas de vendor\"), salvo con -Completo: lo
        que importa es donde toca el codigo del proyecto. -Estado lleva de un
        trozo al siguiente la entrada en curso (New-PhpLogEstado).
    #>
    param(
        [AllowEmptyCollection()][string[]]$Lineas = @(),
        [Parameter(Mandatory=$true)][hashtable]$Estado,
        [string]$NivelMinimo = 'debug',
        [switch]$Completo
    )
    $minimo = [math]::Max(0, [array]::IndexOf($PhpLogNiveles, $NivelMinimo))
    $res = New-Object System.Collections.Generic.List[object]
    $soltar = {
        if ($Estado.Vendor) {
            $res.Add([PSCustomObject]@{ Texto = "        ... $($Estado.Vendor) linea(s) de vendor\"; Color = 'DarkGray' })
            $Estado.Vendor = 0
        }
    }
    foreach ($l in $Lineas) {
        $n = Get-PhpLogNivel -Linea $l
        if ($n) { & $soltar; $Estado.Nivel = $n }
        # Una entrada filtrada se salta entera, con su traza.
        if ([array]::IndexOf($PhpLogNiveles, "$($Estado.Nivel)") -lt $minimo -and ($Estado.Nivel -or $minimo -gt 0)) { continue }
        if (-not $n -and -not $Completo -and $l -match '^\s*#\d+ .*[\\/]vendor[\\/]') { $Estado.Vendor++; continue }
        & $soltar
        $color = if ($n) { Get-PhpLogColor -Nivel $n } elseif ($Estado.Nivel -and [array]::IndexOf($PhpLogNiveles, $Estado.Nivel) -ge 4) { 'DarkRed' } else { 'DarkGray' }
        $res.Add([PSCustomObject]@{ Texto = $l; Color = $color })
    }
    & $soltar
    return $res.ToArray()
}

function Read-PhpLogFinal {
    <#
        Las ultimas -Lineas lineas de un archivo, sin leerlo entero (un
        laravel.log de meses puede tener cientos de MB): lee hacia atras por
        trozos. Abre el archivo dejando que la app siga escribiendo en el.
    #>
    param([Parameter(Mandatory=$true)][string]$Ruta, [int]$Lineas = 30)
    if ($Lineas -le 0) { return @() }
    $fs = [IO.File]::Open($Ruta, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
    try {
        $trozo = 65536
        $desde = $fs.Length
        $texto = ''
        do {
            $desde = [math]::Max(0, $desde - $trozo)
            $fs.Position = $desde
            $buf = New-Object byte[] ([int]([math]::Min($trozo, $fs.Length - $desde)))
            $leidos = $fs.Read($buf, 0, $buf.Length)
            $texto = [Text.Encoding]::UTF8.GetString($buf, 0, $leidos) + $texto
            $todas = @($texto -split "`r?`n")
        } while ($desde -gt 0 -and $todas.Count -le $Lineas + 1)
    }
    finally { $fs.Dispose() }
    if ($todas.Count -and $todas[-1] -eq '') { $todas = @($todas | Select-Object -SkipLast 1) }
    return @($todas | Select-Object -Last $Lineas)
}
