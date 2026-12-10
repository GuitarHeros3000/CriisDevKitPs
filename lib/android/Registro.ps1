#Requires -Version 5.1
<#
    Android: el registro de la app (logcat, opcion 63) y su ultimo crash.

    Parte de lib\Android.ps1, que es quien la carga (ver alli el orden).
#>

function ConvertFrom-LogcatLine {
    <#
        Una linea de "adb logcat -v threadtime" por partes: Hora, Pid, Nivel
        (V, D, I, W, E, F), Etiqueta y Mensaje. $null si no es una linea de
        registro (las "--------- beginning of main", por ejemplo).
    #>
    param([AllowEmptyString()][string]$Linea)
    $m = [regex]::Match($Linea, '^\d\d-\d\d\s+(\d\d:\d\d:\d\d)\.\d+\s+(\d+)\s+\d+\s+([VDIWEFA])\s+(.*?)\s*: (.*)$')
    if (-not $m.Success) { return $null }
    return [PSCustomObject]@{ Hora = $m.Groups[1].Value; Pid = [int]$m.Groups[2].Value; Nivel = $m.Groups[3].Value; Etiqueta = $m.Groups[4].Value; Mensaje = $m.Groups[5].Value }
}

function Get-LogcatAppProcess {
    <#
        Si un mensaje del sistema dice que la app arranca o muere en un
        proceso: Evento (arranca | muere) y Pid, o $null. Con eso el registro
        sigue a la app aunque se cierre y se vuelva a abrir, que cambia de
        proceso (logcat --pid solo sirve para uno). Cuentan tambien sus
        subprocesos (paquete:algo).

        Android 8:  "Start proc 3263:com.app/u0a80 for activity ..."
        Android 13: "Start proc 3263:com.app/u0a80 for pre-top-activity ..."
        Muere:      "Process com.app (pid 3263) has died" (se cae)
                    "Killing 3263:com.app/u0a80 (adj 0): stop com.app" (la
                    cierran: Forzar detencion, o el sistema por memoria)
    #>
    param([AllowEmptyString()][string]$Mensaje, [Parameter(Mandatory=$true)][string]$Paquete)
    $p = [regex]::Escape($Paquete)
    $m = [regex]::Match($Mensaje, "Start proc (\d+):$p(?::[\w.]+)?/")
    if ($m.Success) { return [PSCustomObject]@{ Evento = 'arranca'; Pid = [int]$m.Groups[1].Value } }
    $m = [regex]::Match($Mensaje, "Process $p(?::[\w.]+)? \(pid (\d+)\) has died")
    if (-not $m.Success) { $m = [regex]::Match($Mensaje, "Killing (\d+):$p(?::[\w.]+)?/") }
    if ($m.Success) { return [PSCustomObject]@{ Evento = 'muere'; Pid = [int]$m.Groups[1].Value } }
    return $null
}

function Test-LogcatLinea {
    <#
        Si una linea del registro (ya partida por ConvertFrom-LogcatLine) pasa
        los filtros. -NivelMin la ensena de ese nivel para arriba, por gravedad
        (con W salen W, E y F: lo que importa al buscar un problema). -Etiqueta,
        solo las de esa etiqueta, por trozo y sin distinguir mayusculas. -Buscar,
        solo las que lleven ese texto en la etiqueta o el mensaje (un "grep"
        dentro del registro, tambien sin distinguir mayusculas). Sin filtros,
        todo pasa.
    #>
    param(
        [Parameter(Mandatory=$true)]$Linea,
        [string]$NivelMin,
        [string]$Etiqueta,
        [string]$Buscar
    )
    # Por gravedad, no alfabetico: A (Assert) es el mas grave.
    $rango = @{ V = 0; D = 1; I = 2; W = 3; E = 4; F = 5; A = 6 }
    if ($NivelMin) {
        $min = $rango["$NivelMin".ToUpperInvariant()]
        $este = $rango["$($Linea.Nivel)".ToUpperInvariant()]
        # Un nivel desconocido no recorta de mas: si no esta en la tabla, pasa.
        if ($null -ne $min -and $null -ne $este -and $este -lt $min) { return $false }
    }
    if ($Etiqueta -and ("$($Linea.Etiqueta)" -notmatch [regex]::Escape($Etiqueta))) { return $false }
    if ($Buscar -and ("$($Linea.Etiqueta) $($Linea.Mensaje)" -notmatch [regex]::Escape($Buscar))) { return $false }
    return $true
}

function Test-LogcatNivel {
    <# Si una letra es un nivel de logcat valido (para avisar antes de empezar). #>
    param([string]$Nivel)
    return ("$Nivel".ToUpperInvariant() -in @('V', 'D', 'I', 'W', 'E', 'F', 'A'))
}

function Get-LogcatLastCrash {
    <#
        El ultimo crash del registro (de "adb logcat -b crash"): el bloque que
        empieza en "FATAL EXCEPTION" y sigue con su traza (lineas de
        AndroidRuntime seguidas). Con -Paquete, el ultimo de esa app. Devuelve
        el texto del crash (sin la cabecera de cada linea, solo lo que importa),
        o $null si no hay ninguno.
    #>
    param([AllowEmptyString()][string]$Texto, [string]$Paquete)

    $crashes = New-Object System.Collections.Generic.List[object]
    $actual = $null
    foreach ($linea in @("$Texto" -split "`r?`n")) {
        $l = ConvertFrom-LogcatLine -Linea $linea
        if ($l -and $l.Etiqueta -eq 'AndroidRuntime' -and $l.Mensaje -match '^FATAL EXCEPTION') {
            $actual = [PSCustomObject]@{ Proceso = $null; Lineas = (New-Object System.Collections.Generic.List[string]) }
            [void]$actual.Lineas.Add($l.Mensaje)
            [void]$crashes.Add($actual)
        }
        elseif ($actual -and $l -and $l.Etiqueta -eq 'AndroidRuntime') {
            if ($l.Mensaje -match '^Process:\s*([^,]+)') { $actual.Proceso = $Matches[1].Trim() }
            [void]$actual.Lineas.Add($l.Mensaje)
        }
        else { $actual = $null }  # cualquier otra linea cierra el bloque
    }

    # El @() envuelve TODO el if/else: si no, un resultado de un solo elemento se
    # colapsa a escalar y $cands[-1] falla. Y .ToArray() en vez de @($crashes),
    # que @() sobre un List[object] falla en PS 5.1.
    $cands = @(if ($Paquete) { $crashes.ToArray() | Where-Object { $_.Proceso -eq $Paquete } } else { $crashes.ToArray() })
    if (-not $cands.Count) { return $null }
    return ($cands[-1].Lineas -join "`n")
}
