#Requires -Version 5.1
<#
    Doctor: lanzar un programa para leer su version, sin que uno roto tumbe el
    Doctor, y varios a la vez.

    Parte de lib\Doctor.ps1, que es quien la carga (ver alli el orden).
#>

function Invoke-VersionProbe {
    <#
        Ejecuta un binario para leer su version. Devuelve $null si no arranca:
        un Doctor que revienta con el primer ejecutable corrupto no diagnostica
        nada, y justo ese caso (descarga a medias) es el que hay que detectar.
    #>
    param(
        [string]$Exe,
        [string[]]$Arguments = @('--version')
    )

    try {
        $out = & $Exe @Arguments 2>&1
        if ($LASTEXITCODE -ne 0) { return $null }
        $text = ($out | Out-String).Trim()
        if ([string]::IsNullOrWhiteSpace($text)) { return $null }

        $first = ($text -split "`n")[0].Trim()

        # Lo que un .exe escribe en stderr llega envuelto en un ErrorRecord cuyo
        # texto empieza por "<programa> : ". Pasa con "java -version", que usa
        # stderr por decision historica de sus autores.
        $leaf = Split-Path -Leaf $Exe
        if ($first.StartsWith("$leaf : ")) {
            $first = $first.Substring("$leaf : ".Length).Trim()
        }

        return $first
    }
    catch {
        return $null
    }
}

function Get-NpmScriptVersion {
    <#
        La version de ng.cmd o npm.cmd sin ejecutarlos, leida del package.json
        que tienen al lado. Ejecutar "ng --version" costaba entre 2,5 y 4 s
        (arranca Node y carga el CLI entero) y "npm --version" 1,5 s, solo para
        leer un numero que esta escrito en un archivo. Devuelve $null si no lo
        encuentra, y entonces quien llama lo pregunta como siempre.
    #>
    param([Parameter(Mandatory=$true)][string]$Exe)

    $dir = Split-Path -Parent $Exe
    $paquete = switch ((Split-Path -Leaf $Exe).ToLowerInvariant()) {
        'ng.cmd'  { Join-Path $dir 'node_modules\@angular\cli\package.json' }
        'npm.cmd' { Join-Path $dir 'node_modules\npm\package.json' }
        default   { $null }
    }
    if (-not $paquete -or -not (Test-Path -LiteralPath $paquete)) { return $null }
    try {
        $v = (Get-Content -LiteralPath $paquete -Raw | ConvertFrom-Json).version
        if ($v -match '^\d+\.\d+') { return [string]$v }
    }
    catch { }
    return $null
}

function Invoke-ParallelProbes {
    <#
        Las comprobaciones de red, a la vez en vez de una tras otra. Con un
        dominio bloqueado que no contesta, cada uno podia sumar hasta 25 s a
        Doctor; ahora el total es el del mas lento.

        Cada peticion llega con sus parametros de Invoke-WebRequest ya
        montados, proxy incluido: eso se hace en el hilo principal, porque las
        funciones del kit no existen en los otros. Devuelve, en el MISMO orden,
        Name, Ok, Ms y Error (el ErrorRecord, para traducirlo despues).
    #>
    param(
        [Parameter(Mandatory=$true)][object[]]$Peticiones,
        [int]$Hilos = 8
    )

    $pool = [RunspaceFactory]::CreateRunspacePool(1, [Math]::Max(1, [Math]::Min($Hilos, $Peticiones.Count)))
    $pool.Open()
    try {
        $trabajos = @()
        foreach ($p in $Peticiones) {
            $ps = [PowerShell]::Create()
            $ps.RunspacePool = $pool
            [void]$ps.AddScript({
                param($Params)
                $ProgressPreference = 'SilentlyContinue'
                $sw = [Diagnostics.Stopwatch]::StartNew()
                try {
                    Invoke-WebRequest @Params | Out-Null
                    [PSCustomObject]@{ Ok = $true; Ms = $sw.ElapsedMilliseconds; Error = $null }
                }
                catch {
                    [PSCustomObject]@{ Ok = $false; Ms = $sw.ElapsedMilliseconds; Error = $_ }
                }
            }).AddArgument($p.Params)
            $trabajos += [PSCustomObject]@{ Name = $p.Name; PS = $ps; Async = $ps.BeginInvoke() }
        }

        foreach ($t in $trabajos) {
            $r = @($t.PS.EndInvoke($t.Async))[0]
            $t.PS.Dispose()
            [PSCustomObject]@{ Name = $t.Name; Ok = [bool]$r.Ok; Ms = $r.Ms; Error = $r.Error }
        }
    }
    finally {
        $pool.Close()
        $pool.Dispose()
    }
}
