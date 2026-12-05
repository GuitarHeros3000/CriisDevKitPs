#Requires -Version 5.1
<#
    Correr la suite en paralelo, en varios procesos.

    NO lo carga Common.ps1: solo Run-Tests y sus pruebas.

    En PROCESOS y no en hilos (runspaces) a proposito: varias pruebas tocan
    variables de entorno del proceso (PIP_PROXY, HTTPS_PROXY...), y en el mismo
    proceso se pisarian entre si. Cada Start-Job es su propio proceso, con su
    propio entorno, asi que una prueba no puede contaminar a otra que corre a la
    vez. Cada archivo de prueba ya es autonomo (se carga su propia lib y usa
    carpetas temporales con GUID).
#>

function Merge-PesterResults {
    <#
        Suma los resultados por archivo (lo que devuelve Invoke-TestsEnParalelo)
        en uno solo: Passed, Failed y Fallidos (los nombres). Puro. Si CUALQUIER
        archivo tuvo fallos, el total los refleja: un runner que se tragara un
        archivo fallido seria peor que no tenerlo.
    #>
    param([AllowEmptyCollection()][object[]]$Resultados = @())
    $passed = 0; $failed = 0; $fallidos = @()
    foreach ($r in $Resultados) {
        if (-not $r) { continue }
        $passed += [int]$r.Passed
        $failed += [int]$r.Failed
        $fallidos += @($r.Fallidos)
    }
    return [PSCustomObject]@{ Passed = $passed; Failed = $failed; Fallidos = @($fallidos) }
}

function Invoke-TestsEnParalelo {
    <#
        Corre cada archivo de -Archivos con Pester en su propio proceso, hasta
        -Throttle a la vez. Devuelve un resultado por archivo (Archivo, Passed,
        Failed, Fallidos). Si un proceso no devuelve nada (Pester no llego a
        arrancar, o el archivo revento al cargarse), se cuenta como UN fallo con
        ese archivo por nombre: nunca desaparece en silencio. -AlTerminar, si se
        da, se llama con cada resultado segun va llegando (para ir informando).
    #>
    param(
        [Parameter(Mandatory=$true)][string[]]$Archivos,
        [Parameter(Mandatory=$true)][string]$PesterPath,
        [int]$Throttle = 4,
        [scriptblock]$AlTerminar
    )

    $sb = {
        param($pester, $file)
        $ErrorActionPreference = 'Stop'
        Import-Module $pester -Force
        $r = Invoke-Pester -Path $file -PassThru -Quiet
        [PSCustomObject]@{
            Archivo  = (Split-Path -Leaf $file)
            Passed   = [int]$r.PassedCount
            Failed   = [int]$r.FailedCount
            Fallidos = @($r.TestResult | Where-Object { -not $_.Passed } | ForEach-Object { "$($_.Describe) > $($_.Name)" })
        }
    }

    $cola = New-Object System.Collections.Queue
    foreach ($a in $Archivos) { $cola.Enqueue($a) }
    $enMarcha = @{}   # Id del job -> @{ Job; Archivo }
    $resultados = @()

    while ($cola.Count -gt 0 -or $enMarcha.Count -gt 0) {
        while ($enMarcha.Count -lt $Throttle -and $cola.Count -gt 0) {
            $f = $cola.Dequeue()
            $j = Start-Job -ScriptBlock $sb -ArgumentList $PesterPath, $f
            $enMarcha[$j.Id] = @{ Job = $j; Archivo = $f }
        }

        $hechos = @(Wait-Job -Job @($enMarcha.Values | ForEach-Object { $_.Job }) -Any -Timeout 600)
        if ($hechos.Count -eq 0) { break }   # tope de tiempo: no colgar para siempre

        foreach ($j in $hechos) {
            $archivo = $enMarcha[$j.Id].Archivo
            $res = Receive-Job -Job $j -ErrorAction SilentlyContinue
            Remove-Job -Job $j -Force -ErrorAction SilentlyContinue
            $enMarcha.Remove($j.Id)
            if (-not $res -or $null -eq $res.Passed) {
                $res = [PSCustomObject]@{
                    Archivo  = (Split-Path -Leaf $archivo)
                    Passed   = 0; Failed = 1
                    Fallidos = @("$(Split-Path -Leaf $archivo) > no llego a ejecutarse")
                }
            }
            $resultados += $res
            if ($AlTerminar) { & $AlTerminar $res }
        }
    }

    # Lo que quedara en marcha al salir por el tope de tiempo: cuenta como fallo.
    foreach ($e in $enMarcha.Values) {
        Stop-Job -Job $e.Job -ErrorAction SilentlyContinue
        Remove-Job -Job $e.Job -Force -ErrorAction SilentlyContinue
        $resultados += [PSCustomObject]@{
            Archivo = (Split-Path -Leaf $e.Archivo); Passed = 0; Failed = 1
            Fallidos = @("$(Split-Path -Leaf $e.Archivo) > no termino a tiempo")
        }
    }
    return $resultados
}
