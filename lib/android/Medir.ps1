#Requires -Version 5.1
<#
    Android: medir la app (opcion 77). Cuanto tarda en abrir en frio (de
    media, varias veces), cuanta memoria usa y, si se pide, cuantos fotogramas
    van lentos mientras se usa. Y como era la vez anterior en el mismo
    telefono: lo que dice si un cambio la hizo mas pesada.

    Todo con lo que trae Android: "am start -S -W" (la cierra y la abre, y dice
    cuanto tardo), "dumpsys meminfo" y "dumpsys gfxinfo".

    Parte de lib\Android.ps1, que es quien la carga (ver alli el orden).
#>

# Las medidas de antes, una por linea (app, telefono, version, tiempos...), para
# comparar. Se guardan las ultimas $AndroidMedidasMax.
$AndroidMedidas = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-medidas.csv'
$AndroidMedidasMax = 500

function Get-AndroidActividadInicio {
    <#
        La pantalla con la que se abre la app (com.empresa.app/.MainActivity), de
        lo que dice "cmd package resolve-activity --brief -c
        android.intent.category.LAUNCHER <app>": la ultima linea. $null si no
        tiene ("No activity found").
    #>
    param([AllowEmptyString()][string]$Salida)
    $l = @("$Salida" -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if (-not $l.Count) { return $null }
    $u = $l[$l.Count - 1]
    if ($u -match '^[A-Za-z][\w.]*/[\w.$]+$') { return $u }
    return $null
}

function Get-AndroidArranqueResumen {
    <# De los tiempos de arranque (ms): Veces, Media, Mediana, Min y Max. #>
    param([Parameter(Mandatory=$true)][int[]]$Ms)
    $o = @($Ms | Sort-Object)
    $n = $o.Count
    $mediana = if ($n % 2) { $o[[int](($n - 1) / 2)] } else { [int][math]::Round(($o[$n / 2 - 1] + $o[$n / 2]) / 2) }
    return [PSCustomObject]@{
        Veces   = $n
        Media   = [int][math]::Round((($o | Measure-Object -Sum).Sum) / $n)
        Mediana = $mediana
        Min     = $o[0]
        Max     = $o[$n - 1]
    }
}

function ConvertFrom-Meminfo {
    <#
        La memoria de la app, de "dumpsys meminfo <app>" (su "App Summary"), en
        MB con un decimal: Total (PSS: lo que de verdad le toca), Java, Nativa y
        Graficos. $null si la app no esta en marcha ("No process found").
        Android 10 o mas pone "TOTAL PSS:"; los de antes, "TOTAL:".
    #>
    param([AllowEmptyString()][string]$Salida)
    $t = "$Salida"
    $total = [regex]::Match($t, 'TOTAL PSS:\s+(\d+)')
    if (-not $total.Success) { $total = [regex]::Match($t, '(?m)^\s*TOTAL:\s+(\d+)') }
    if (-not $total.Success) { return $null }
    $mb = { param($patron) $m = [regex]::Match($t, $patron); if ($m.Success) { [math]::Round([int]$m.Groups[1].Value / 1024, 1) } else { $null } }
    return [PSCustomObject]@{
        Total    = [math]::Round([int]$total.Groups[1].Value / 1024, 1)
        Java     = & $mb 'Java Heap:\s+(\d+)'
        Nativa   = & $mb 'Native Heap:\s+(\d+)'
        Graficos = & $mb 'Graphics:\s+(\d+)'
    }
}

function ConvertFrom-Gfxinfo {
    <#
        Los fotogramas desde el ultimo "dumpsys gfxinfo <app> reset": Frames,
        Lentos (los "Janky frames", que tardaron mas de lo que da la pantalla),
        Porcentaje y los percentiles P50, P90, P95 y P99 (ms). $null si no lo dice.
    #>
    param([AllowEmptyString()][string]$Salida)
    $t = "$Salida"
    $frames = [regex]::Match($t, 'Total frames rendered:\s*(\d+)')
    if (-not $frames.Success) { return $null }
    $lentos = [regex]::Match($t, 'Janky frames:\s*(\d+)\s*\(([\d.]+)%\)')
    $p = { param($n) $m = [regex]::Match($t, "(?m)^$n(?:th)? percentile:\s*(\d+)ms"); if ($m.Success) { [int]$m.Groups[1].Value } else { $null } }
    return [PSCustomObject]@{
        Frames     = [int]$frames.Groups[1].Value
        Lentos     = $(if ($lentos.Success) { [int]$lentos.Groups[1].Value } else { 0 })
        Porcentaje = $(if ($lentos.Success) { [double]::Parse($lentos.Groups[2].Value, [Globalization.CultureInfo]::InvariantCulture) } else { 0 })
        P50 = & $p 50; P90 = & $p 90; P95 = & $p 95; P99 = & $p 99
    }
}

function Get-AndroidMedidaAnterior {
    <# La ultima medida guardada de esa app en ese telefono (-Modelo), o $null. #>
    param([Parameter(Mandatory=$true)][string]$Paquete, [Parameter(Mandatory=$true)][string]$Modelo, [string]$Archivo = $AndroidMedidas)
    if (-not (Test-Path -LiteralPath $Archivo)) { return $null }
    try { $filas = @(Import-Csv -LiteralPath $Archivo) } catch { return $null }
    return @($filas | Where-Object { $_.Paquete -eq $Paquete -and $_.Modelo -eq $Modelo })[-1]
}

function Add-AndroidMedida {
    <#
        Guarda una medida (Fecha, Paquete, Version, Modelo, ArranqueMs,
        ArranqueMediana, MemoriaMb y LentosPct; los que no se midieron, vacios)
        y deja las -Max ultimas.
    #>
    param([Parameter(Mandatory=$true)]$Medida, [string]$Archivo = $AndroidMedidas, [int]$Max = $AndroidMedidasMax)
    $filas = @()
    if (Test-Path -LiteralPath $Archivo) { try { $filas = @(Import-Csv -LiteralPath $Archivo) } catch { $filas = @() } }
    $filas = @(@($filas) + @($Medida) | Select-Object -Last $Max)
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    $csv = @($filas | Select-Object Fecha, Paquete, Version, Modelo, ArranqueMs, ArranqueMediana, MemoriaMb, LentosPct | ConvertTo-Csv -NoTypeInformation)
    [IO.File]::WriteAllText($Archivo, (($csv -join "`r`n") + "`r`n"))
}

function Format-AndroidMedidaCambio {
    <#
        Como cambio una medida respecto a la anterior: "+120 (+15%)", "-30 (-4%)"
        o "igual". Vacio si no hay anterior con que comparar.
    #>
    param($Antes, [Parameter(Mandatory=$true)][double]$Ahora)
    $a = 0.0
    if ($null -eq $Antes -or "$Antes" -eq '' -or -not [double]::TryParse("$Antes", [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$a)) { return '' }
    $d = $Ahora - $a
    if ([math]::Abs($d) -lt 0.05) { return 'igual' }
    $num = if ($d -eq [math]::Round($d)) { '{0:+0;-0}' -f $d } else { ('{0:+0.0;-0.0}' -f $d).Replace(',', '.') }
    # Desde 0 (ningun fotograma lento) un porcentaje no dice nada.
    if (-not $a) { return $num }
    return "$num ($('{0:+0;-0;0}' -f [math]::Round($d * 100 / $a))%)"
}
