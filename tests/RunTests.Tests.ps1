#Requires -Version 5.1
<#
    Pruebas de lib\TestRunner.ps1: sumar los resultados por archivo cuando la
    suite corre en paralelo. Lo de arrancar los procesos (Invoke-TestsEnParalelo)
    no se prueba aqui -lo comprueba la propia suite al ejecutarse en paralelo-;
    lo que se fija es que el conteo no se trague ningun fallo.
#>

$KitRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $KitRoot "lib\Common.ps1")
. (Join-Path $KitRoot "lib\TestRunner.ps1")

Describe "Merge-PesterResults" {

    It "suma passed y failed, y junta los nombres de los fallidos" {
        $r = @(
            [PSCustomObject]@{ Archivo = 'A'; Passed = 10; Failed = 0; Fallidos = @() }
            [PSCustomObject]@{ Archivo = 'B'; Passed = 5;  Failed = 2; Fallidos = @('B > uno', 'B > dos') }
            [PSCustomObject]@{ Archivo = 'C'; Passed = 3;  Failed = 1; Fallidos = @('C > tres') }
        )
        $m = Merge-PesterResults -Resultados $r
        $m.Passed | Should Be 18
        $m.Failed | Should Be 3
        @($m.Fallidos).Count | Should Be 3
        ($m.Fallidos -join '|') | Should Be 'B > uno|B > dos|C > tres'
    }

    It "sin resultados, todo a cero" {
        $m = Merge-PesterResults -Resultados @()
        $m.Passed | Should Be 0
        $m.Failed | Should Be 0
        @($m.Fallidos).Count | Should Be 0
    }

    It "un resultado nulo no cuenta ni rompe" {
        $m = Merge-PesterResults -Resultados @($null, [PSCustomObject]@{ Passed = 4; Failed = 0; Fallidos = @() })
        $m.Passed | Should Be 4
        $m.Failed | Should Be 0
    }

    # Las del router del servidor necesitan un php.exe: sin el se saltan, y
    # Run-Tests lo dice en vez de darlas por probadas.
    It "suma las saltadas, para que Run-Tests las diga" {
        $m = Merge-PesterResults -Resultados @(
            [PSCustomObject]@{ Passed = 4; Failed = 0; Fallidos = @(); Saltadas = 3 }
            [PSCustomObject]@{ Passed = 2; Failed = 0; Fallidos = @() }
            [PSCustomObject]@{ Passed = 1; Failed = 0; Fallidos = @(); Saltadas = 2 })
        $m.Saltadas | Should Be 5
        $m.Passed | Should Be 7
    }

    It "Run-Tests dice las saltadas, en paralelo y en serie" {
        $t = Get-Content -LiteralPath (Join-Path $KitRoot 'scripts\kit\Run-Tests.ps1') -Raw
        $t | Should Match '\$saltadas = \$agg\.Saltadas'
        $t | Should Match '\$saltadas = \[int\]\$resultado\.SkippedCount'
        $t | Should Match 'if \(\$saltadas -gt 0\)'
        $r = Get-Content -LiteralPath (Join-Path $KitRoot 'lib\TestRunner.ps1') -Raw
        ([regex]::Matches($r, 'Saltadas = \[int\]\$r\.SkippedCount')).Count | Should Be 2
    }
}

Describe "Las pruebas no dejan nada en %TEMP%" {

    # Php.Tests.ps1 creaba su carpeta temporal y no la borraba: 250 en %TEMP% en
    # ocho meses, una por ejecucion. Todo archivo de pruebas que crea la suya al
    # empezar ($X = Join-Path ([IO.Path]::GetTempPath()) ...) la borra al final,
    # fuera de cualquier Describe.
    It "cada archivo que crea su carpeta temporal la borra al terminar" {
        $vistos = 0; $mal = @()
        foreach ($f in Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.Tests.ps1') {
            $t = [IO.File]::ReadAllText($f.FullName)
            foreach ($m in [regex]::Matches($t, '(?m)^\$(\w+)\s*=\s*Join-Path \(\[(?:System\.)?IO\.Path\]::GetTempPath\(\)\)')) {
                $vistos++
                $v = $m.Groups[1].Value
                if (-not [regex]::IsMatch($t, "(?m)^Remove-Item -LiteralPath \`$$v\b[^\r\n]*-Recurse")) { $mal += "$($f.Name) (`$$v)" }
            }
        }
        $vistos | Should BeGreaterThan 3
        ($mal -join ', ') | Should Be ''
    }
}
