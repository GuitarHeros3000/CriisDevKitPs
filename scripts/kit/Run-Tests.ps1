<#
.SYNOPSIS
    Run-Tests.ps1 - Ejecuta las pruebas del kit con Pester.
.DESCRIPTION
    Las pruebas estan escritas para Pester 3.4, que viene de fabrica en Windows.
    Es deliberado: pedir Install-Module obligaria a salir a PSGallery, que es
    justo lo que bloquea el proxy corporativo para el que existe este kit. Unas
    pruebas que no se pueden ejecutar en la maquina de destino no sirven de nada.

    Si ademas hay una Pester 5 instalada, se fuerza igualmente la 3.x: la sintaxis
    de asercion cambio ("Should Be" paso a "Should -Be") y con la 5 fallaria todo
    con errores que no dicen lo que pasa.

    Ninguna prueba toca el registro, el PATH real ni la red: las que cubren el
    PATH sustituyen sus dos puertas al sistema por mocks.
.PARAMETER Name
    Ejecuta solo los archivos cuyo nombre contenga este texto (ej: -Name Shells).
.PARAMETER Quiet
    Solo el resumen. Por defecto Pester 3 lista cada prueba.
.PARAMETER Paralelo
    Corre los archivos de prueba en paralelo, cada uno en su propio proceso
    (hasta unos pocos a la vez, los mas grandes primero): la suite baja a la
    mitad en una maquina con varios nucleos. No va por defecto a proposito: en
    un runner de CI muy justo de recursos (2 nucleos) resulto poco fiable, y en
    el kit la fiabilidad de la suite manda sobre su velocidad. Para el dia a dia
    en tu equipo, vale la pena.
.EXAMPLE
    .\Run-Tests.ps1
.EXAMPLE
    .\Run-Tests.ps1 -Name UserPath
.EXAMPLE
    .\Run-Tests.ps1 -Paralelo
#>
#Requires -Version 5.1

param(
    [string]$Name,
    [switch]$Quiet,
    [switch]$Paralelo
)

$ProgressPreference = "SilentlyContinue"

# Sin registro en archivo: se ejecuta muchas veces mientras se desarrolla y sus
# logs desplazarian por rotacion a los de las ejecuciones reales, que son los que
# sirven para diagnosticar. Se define ANTES del dot-sourcing, que es cuando
# Common.ps1 abre el registro.
$env:CRIISDEVKIT_NOLOG = "1"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
# Correr en paralelo (ver su cabecera: no lo carga Common).
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\TestRunner.ps1")

$TestsDir = Join-Path $DevKitRoot "tests"

Write-Host ""
Write-KitTitulo "Pruebas del kit"
Write-Host ""

if (-not (Test-Path -LiteralPath $TestsDir)) {
    Write-Log "No existe la carpeta tests\: $TestsDir" "ERROR"
    exit 1
}

# --- Pester 3.x, explicitamente ---
$disponibles = @(Get-Module -ListAvailable -Name Pester -ErrorAction SilentlyContinue)
$pester3 = @($disponibles | Where-Object { $_.Version.Major -eq 3 } | Sort-Object Version -Descending)

if ($pester3.Count -eq 0) {
    Write-Log "No se encontro Pester 3.x." "ERROR"
    if ($disponibles.Count -gt 0) {
        Write-Log "  Hay instalada: $(($disponibles | ForEach-Object { $_.Version }) -join ', ')" "WARN"
        Write-Log "  Las pruebas usan la sintaxis de Pester 3 ('Should Be', sin guion)." "WARN"
    }
    Write-Log "  Pester 3.4 viene con Windows; si falta, instalalo sin admin con:" "WARN"
    Write-Log "  Install-Module Pester -RequiredVersion 3.4.0 -Scope CurrentUser -Force" "WARN"
    exit 1
}

Remove-Module Pester -Force -ErrorAction SilentlyContinue
Import-Module $pester3[0].Path -Force
Write-Log "Pester $($pester3[0].Version)" "SUCCESS"

$archivos = @(Get-ChildItem -LiteralPath $TestsDir -Filter '*.Tests.ps1' -File |
    Where-Object { [string]::IsNullOrWhiteSpace($Name) -or $_.Name -like "*$Name*" })

if ($archivos.Count -eq 0) {
    Write-Log "No hay archivos de prueba que coincidan con '$Name'" "WARN"
    exit 1
}

Write-Log "Archivos: $(($archivos | ForEach-Object { $_.Name }) -join ', ')"
Write-Host ""

# En SERIE por defecto (lo probado y estable): un unico Invoke-Pester con todos
# los archivos, que ademas lista cada prueba. En paralelo solo con -Paralelo y
# mas de un archivo: mas rapido, pero menos fiable en un CI muy justo (ver la
# cabecera). Con -Paralelo se corre cada archivo en su propio proceso.
if ($archivos.Count -gt 1 -and $Paralelo) {
    $cpu = 0; try { $cpu = [int]$env:NUMBER_OF_PROCESSORS } catch { }
    $throttle = [math]::Max(3, [math]::Min($cpu, 6))
    Write-Log "En paralelo (hasta $throttle a la vez)"
    Write-Host ""

    $perFile = Invoke-TestsEnParalelo -Archivos @($archivos | ForEach-Object { $_.FullName }) `
                                      -PesterPath $pester3[0].Path -Throttle $throttle `
                                      -AlTerminar {
        param($r)
        $estado = if ($r.Failed -gt 0) { 'ERROR' } else { 'SUCCESS' }
        Write-Log ("{0,-28} {1,4} ok / {2} fallos{3}" -f $r.Archivo, $r.Passed, $r.Failed, $(if ([int]$r.Saltadas) { " / $($r.Saltadas) saltadas" })) $estado
        foreach ($f in $r.Fallidos) { Write-Host "      - $f" -ForegroundColor Red }
    }

    $agg = Merge-PesterResults -Resultados $perFile
    $passed = $agg.Passed
    $failed = $agg.Failed
    $saltadas = $agg.Saltadas
}
else {
    $parametros = @{
        Path     = @($archivos | ForEach-Object { $_.FullName })
        PassThru = $true
    }
    # -Show no existe en Pester 3.4 (llego en la 4); el equivalente es -Quiet.
    if ($Quiet) { $parametros.Quiet = $true }

    $resultado = Invoke-Pester @parametros

    # Comprobacion imprescindible: si Invoke-Pester no llego a ejecutarse,
    # $resultado es $null y "$null.FailedCount -gt 0" es FALSO, con lo que este
    # script anunciaba "pruebas OK" y salia con 0 sin haber probado nada. Un
    # runner que miente asi es peor que no tenerlo.
    if ($null -eq $resultado) {
        Write-Host ""
        Write-KitTitulo "LAS PRUEBAS NO LLEGARON A EJECUTARSE" -Color Red
        Write-Host ""
        exit 1
    }
    $passed = [int]$resultado.PassedCount
    $failed = [int]$resultado.FailedCount
    $saltadas = [int]$resultado.SkippedCount
}

Write-Host ""

if ($failed -gt 0) {
    Write-KitTitulo "$failed PRUEBA(S) FALLIDA(S)" -Color Red
    Write-Host ""
    exit 1
}

# En el CI (.github\workflows) hay todo lo que piden, PHP incluido: alli una
# saltada es que falta algo en el runner, y no puede pasar por probada.
if ($saltadas -gt 0 -and $env:CRIISDEVKIT_SIN_SALTADAS) {
    Write-KitTitulo "$saltadas PRUEBA(S) SALTADA(S), Y AQUI NO PUEDE SALTARSE NINGUNA" -Color Red
    Write-Host "  CRIISDEVKIT_SIN_SALTADAS: les falta algo de esta maquina (ver docs\desarrollo.md, 'Pruebas que se saltan')." -ForegroundColor Yellow
    Write-Host ""
    exit 1
}

Write-KitTitulo "$passed pruebas OK" -Color Green
# Las que necesitan algo que esta maquina no tiene (un php.exe, las del router
# del servidor): no fallan, pero se dice, para que no pasen por probadas.
if ($saltadas -gt 0) {
    Write-Host "  y $saltadas saltadas: les falta algo de esta maquina (ver docs\desarrollo.md, 'Pruebas que se saltan')." -ForegroundColor Yellow
}
Write-Host ""
exit 0
