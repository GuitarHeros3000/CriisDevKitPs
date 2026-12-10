#Requires -Version 5.1
<#
    PHP: las pruebas (PHPUnit/Pest, opcion 88) y revisar la sintaxis sin
    ejecutar (89).

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

function Get-PhpTestRunner {
    <#
        El runner de pruebas de un proyecto PHP, mirando vendor\bin: Pest si esta
        (lo eligio el proyecto; va sobre PHPUnit), y si no PHPUnit. Devuelve Runner
        ('pest'|'phpunit') y Script (la ruta relativa del binario, para pasarselo
        a php), o $null si no hay ninguno (falta 'composer install', o el proyecto
        no trae pruebas).
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    foreach ($r in @(
        [PSCustomObject]@{ Runner = 'pest';    Rel = 'vendor\bin\pest' },
        [PSCustomObject]@{ Runner = 'phpunit'; Rel = 'vendor\bin\phpunit' }
    )) {
        if (Test-Path -LiteralPath (Join-Path $Proyecto $r.Rel)) {
            return [PSCustomObject]@{ Runner = $r.Runner; Script = $r.Rel }
        }
    }
    return $null
}

function Get-PhpTestSummary {
    <#
        Resume la salida de PHPUnit o Pest: Parseado (si se pudo leer), Total,
        Pasan y Fallos (fallos + errores). Tolera los formatos de PHPUnit 9
        ("OK (5 tests, 9 assertions)" o "Tests: 5, Assertions: 9, Failures: 2,
        Errors: 1.") y de Pest / PHPUnit 10 ("Tests: 2 failed, 3 passed").
    #>
    param([AllowEmptyString()][string]$Salida)
    $t = "$Salida"

    # PHPUnit, todo bien: "OK (5 tests, 9 assertions)".
    $ok = [regex]::Match($t, '(?im)^\s*OK\s*\((\d+)\s+tests?')
    if ($ok.Success) {
        $n = [int]$ok.Groups[1].Value
        return [PSCustomObject]@{ Parseado = $true; Total = $n; Pasan = $n; Fallos = 0 }
    }

    # La ultima linea "Tests: ..." que haya.
    $lineas = @([regex]::Matches($t, '(?im)^\s*Tests:\s*(.+)$') | ForEach-Object { $_.Groups[1].Value })
    if ($lineas.Count) {
        $txt = $lineas[-1]

        # Estilo Pest / PHPUnit 10: "2 failed, 3 passed, 1 skipped (...)".
        $pares = [regex]::Matches($txt, '(?i)(\d+)\s+(passed|failed|errored|error|skipped|incomplete|risky|warned|deprecated)')
        if ($pares.Count) {
            $pasan = 0; $fallos = 0; $total = 0
            foreach ($p in $pares) {
                $num = [int]$p.Groups[1].Value
                $total += $num
                switch -regex ($p.Groups[2].Value.ToLowerInvariant()) {
                    '^passed$'                  { $pasan  += $num }
                    '^(failed|errored|error)$'  { $fallos += $num }
                }
            }
            return [PSCustomObject]@{ Parseado = $true; Total = $total; Pasan = $pasan; Fallos = $fallos }
        }

        # Estilo PHPUnit 9 con fallos: "5, Assertions: 9, Failures: 2, Errors: 1.".
        $mt = [regex]::Match($txt, '^\s*(\d+)')
        if ($mt.Success) {
            $total = [int]$mt.Groups[1].Value
            $f = [regex]::Match($txt, '(?i)Failures:\s*(\d+)')
            $e = [regex]::Match($txt, '(?i)Errors:\s*(\d+)')
            $fallos = $(if ($f.Success) { [int]$f.Groups[1].Value } else { 0 }) + $(if ($e.Success) { [int]$e.Groups[1].Value } else { 0 })
            return [PSCustomObject]@{ Parseado = $true; Total = $total; Pasan = [Math]::Max(0, $total - $fallos); Fallos = $fallos }
        }
    }
    return [PSCustomObject]@{ Parseado = $false; Total = 0; Pasan = 0; Fallos = 0 }
}

function Test-PhpLintExcluida {
    <#
        Si una ruta relativa de un .php queda FUERA del lint: lo de 'vendor' (los
        paquetes de terceros) y 'node_modules' no es codigo del proyecto y no toca
        revisarlo. Compara por segmento de ruta, asi que una carpeta
        'vendor-propio' no cae por error.
    #>
    param([Parameter(Mandatory=$true)][string]$Relativa)
    foreach ($seg in @(($Relativa -replace '/', '\').Split('\') | Where-Object { $_ })) {
        if ($seg -ieq 'vendor' -or $seg -ieq 'node_modules') { return $true }
    }
    return $false
}

function Get-PhpLintError {
    <#
        De la salida de "php -l", el mensaje del error (la linea "Parse error: ..."
        o "Fatal error: ..."), o $null si no hay (la sintaxis es correcta: php -l
        dice "No syntax errors detected"). El texto de php -l va en ingles pase lo
        que pase, asi que no depende del idioma del sistema.
    #>
    param([AllowEmptyString()][string]$Salida)
    # Fatal error: los de compilacion, que php -l tambien caza (una funcion
    # declarada dos veces, un 'break' fuera de un bucle...).
    $m = [regex]::Match("$Salida", '(?im)^\s*(?:PHP\s+)?((?:Parse|Fatal) error:.*)$')
    if ($m.Success) { return $m.Groups[1].Value.Trim() }
    return $null
}

function Get-PhpLintHilos {
    <#
        Cuantos "php -l" a la vez con Start-PhpLint -Paralelo: uno por nucleo, como
        mucho -Max (mas procesos que nucleos no acelera y en un portatil justo lo
        satura), y al menos 1.
    #>
    param([int]$Nucleos = [Environment]::ProcessorCount, [int]$Max = 8)
    return [Math]::Max(1, [Math]::Min($Nucleos, $Max))
}

function Invoke-PhpLint {
    <#
        "php -l" a cada uno de -Archivos. Devuelve, en el MISMO orden, Archivo, Ok
        y Error (el "Parse error: ..." de php, o 'error de sintaxis' si no lo dice).

        Con -Hilos 1 (lo normal) van uno tras otro, como siempre. Con mas, los
        archivos se reparten entre -Hilos runspaces que los revisan a la vez. El
        trabajo de cada uno es el MISMO bloque que en serie, asi que el resultado
        no puede cambiar por ir en paralelo: solo el tiempo.

        Un archivo que no se pudo revisar (php no arranca, un hilo que se cae)
        sale como fallo, nunca como correcto.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Php,
        [AllowEmptyCollection()][string[]]$Archivos = @(),
        [int]$Hilos = 1
    )

    # Revisa una lista de @{ I; Ruta } y devuelve I, Codigo y Salida de cada uno.
    $trabajo = {
        param([string]$Php, [object[]]$Lista)
        $ErrorActionPreference = 'Continue'
        foreach ($t in $Lista) {
            $codigo = -1; $salida = ''; $arranco = $false
            try {
                $o = @(& $Php -l $t.Ruta 2>&1 | ForEach-Object {
                    if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.Exception.Message } else { "$_" }
                })
                $codigo = $LASTEXITCODE
                $salida = $o -join "`n"
                $arranco = $true
            }
            catch { $salida = $_.Exception.Message }
            [PSCustomObject]@{ I = $t.I; Codigo = $codigo; Salida = $salida; Arranco = $arranco }
        }
    }

    $items = @(for ($i = 0; $i -lt $Archivos.Count; $i++) { [PSCustomObject]@{ I = $i; Ruta = $Archivos[$i] } })
    $n = [Math]::Max(1, [Math]::Min($Hilos, $items.Count))
    $crudos = @()
    if ($n -eq 1) {
        $crudos = @(& $trabajo $Php $items)
    }
    else {
        # Reparto alterno (0,n,2n... al primero): los archivos grandes suelen ir
        # juntos en la misma carpeta, y asi no caen todos en el mismo hilo.
        $trozos = @(for ($k = 0; $k -lt $n; $k++) { , (New-Object System.Collections.Generic.List[object]) })
        foreach ($it in $items) { $trozos[$it.I % $n].Add($it) }
        $pool = [RunspaceFactory]::CreateRunspacePool(1, $n)
        $pool.Open()
        try {
            $tareas = @(foreach ($tr in $trozos) {
                $ps = [PowerShell]::Create()
                $ps.RunspacePool = $pool
                [void]$ps.AddScript($trabajo.ToString()).AddArgument($Php).AddArgument($tr.ToArray())
                [PSCustomObject]@{ PS = $ps; Async = $ps.BeginInvoke() }
            })
            foreach ($t in $tareas) {
                try { $crudos += @($t.PS.EndInvoke($t.Async)) } catch { }
                $t.PS.Dispose()
            }
        }
        finally { $pool.Close(); $pool.Dispose() }
    }

    return @(ConvertTo-PhpLintResultado -Archivos $Archivos -Crudos $crudos)
}

function ConvertTo-PhpLintResultado {
    <#
        De lo que devolvieron los trabajos de Invoke-PhpLint (I, Codigo, Salida,
        Arranco, en el orden en que acabaron), el resultado por archivo en el
        orden de -Archivos. El que no tenga resultado sale como fallo: no
        revisado no es correcto.
    #>
    param([AllowEmptyCollection()][string[]]$Archivos = @(), [AllowEmptyCollection()][object[]]$Crudos = @())
    $porIndice = @{}
    foreach ($c in $Crudos) { if ($null -ne $c -and $null -ne $c.I) { $porIndice[[int]$c.I] = $c } }
    return @(for ($i = 0; $i -lt $Archivos.Count; $i++) {
        $c = $porIndice[$i]
        if (-not $c) {
            [PSCustomObject]@{ Archivo = $Archivos[$i]; Ok = $false; Error = 'no se pudo revisar (php no llego a ejecutarse)' }
            continue
        }
        if (-not $c.Arranco) {
            [PSCustomObject]@{ Archivo = $Archivos[$i]; Ok = $false; Error = "no se pudo revisar: $($c.Salida)" }
            continue
        }
        $ok = ($c.Codigo -eq 0)
        $err = if ($ok) { $null } else { Get-PhpLintError -Salida $c.Salida }
        if (-not $ok -and -not $err) { $err = 'error de sintaxis' }
        [PSCustomObject]@{ Archivo = $Archivos[$i]; Ok = $ok; Error = $err }
    })
}
