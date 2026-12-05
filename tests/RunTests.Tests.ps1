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
}
