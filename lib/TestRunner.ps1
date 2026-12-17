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
        en uno solo: Passed, Failed, Fallidos (los nombres) y Saltadas (las que
        no se corrieron porque a esta maquina le falta algo: el php.exe de las
        del router del servidor). Puro. Si CUALQUIER archivo tuvo fallos, el
        total los refleja: un runner que se tragara un archivo fallido seria
        peor que no tenerlo. Y las saltadas se cuentan, para que se vean.
    #>
    param([AllowEmptyCollection()][object[]]$Resultados = @())
    $passed = 0; $failed = 0; $fallidos = @(); $saltadas = 0
    foreach ($r in $Resultados) {
        if (-not $r) { continue }
        $passed += [int]$r.Passed
        $failed += [int]$r.Failed
        $fallidos += @($r.Fallidos)
        $saltadas += [int]$r.Saltadas
    }
    return [PSCustomObject]@{ Passed = $passed; Failed = $failed; Fallidos = @($fallidos); Saltadas = $saltadas }
}

function Invoke-UnArchivoDePrueba {
    <#
        Corre un archivo de prueba en ESTE proceso (sin paralelismo) y devuelve
        su resultado con la misma forma que el paralelo. Si revienta al cargarse,
        eso SI es un fallo de verdad (Failed=1). Pester tiene que estar ya
        importado en este proceso.
    #>
    param([Parameter(Mandatory=$true)][string]$Archivo)
    $leaf = Split-Path -Leaf $Archivo
    try {
        $r = Invoke-Pester -Path $Archivo -PassThru -Quiet
        return [PSCustomObject]@{
            Archivo  = $leaf
            Passed   = [int]$r.PassedCount
            Failed   = [int]$r.FailedCount
            Fallidos = @($r.TestResult | Where-Object { -not $_.Passed } | ForEach-Object { "$($_.Describe) > $($_.Name)" })
            Saltadas = [int]$r.SkippedCount
        }
    }
    catch {
        return [PSCustomObject]@{ Archivo = $leaf; Passed = 0; Failed = 1; Fallidos = @("$leaf > $($_.Exception.Message)") }
    }
}

function Get-PruebasEnOrden {
    <#
        Los archivos de -Archivos en el orden en que conviene arrancarlos en
        paralelo: primero los mas grandes. Por orden alfabetico, uno largo que
        caia tarde en la cola (Menu.Tests) arrancaba cuando los demas ya
        acababan, y la suite entera lo esperaba. El tamano es la mejor pista de lo
        que tarda un archivo sin haberlo corrido. Los que no existen, al final (el
        paralelo los dara por fallidos con su nombre).
    #>
    param([Parameter(Mandatory=$true)][string[]]$Archivos)
    $tamano = { $i = Get-Item -LiteralPath $_ -ErrorAction SilentlyContinue; if ($i) { $i.Length } else { -1 } }
    return @($Archivos | Sort-Object -Property $tamano -Descending)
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
            Saltadas = [int]$r.SkippedCount
        }
    }

    $cola = New-Object System.Collections.Queue
    foreach ($a in (Get-PruebasEnOrden -Archivos $Archivos)) { $cola.Enqueue($a) }
    $enMarcha = @{}   # Id del job -> @{ Job; Archivo }
    $resultados = @()
    $aSerie = @()     # los que no dieron un resultado valido: se reintentan en serie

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
            # Resultado valido = un SOLO objeto con Passed. Si viene vacio, en
            # varios trozos (algo colo por la salida) o el proceso tropezo, se
            # deja para reintentarlo en serie (abajo), no se cuenta como fallo.
            $arr = @($res)
            if ($arr.Count -eq 1 -and $null -ne $arr[0].Passed) {
                $resultados += $arr[0]
                if ($AlTerminar) { & $AlTerminar $arr[0] }
            }
            else { $aSerie += $archivo }
        }
    }

    # Lo que quede en marcha al salir por el tope de tiempo: tambien a serie.
    foreach ($e in $enMarcha.Values) {
        Stop-Job -Job $e.Job -ErrorAction SilentlyContinue
        Remove-Job -Job $e.Job -Force -ErrorAction SilentlyContinue
        $aSerie += $e.Archivo
    }

    # Reintento EN SERIE, en ESTE proceso: un tropiezo del paralelo (el runner
    # saturado, un proceso que no arranca) no debe contar como fallo. Solo cuenta
    # si al reintentarlo aqui, sin paralelismo, tambien falla. Pester ya esta
    # importado en este proceso (lo hizo quien llama).
    foreach ($archivo in $aSerie) {
        $res = Invoke-UnArchivoDePrueba -Archivo $archivo
        $resultados += $res
        if ($AlTerminar) { & $AlTerminar $res }
    }
    return $resultados
}
