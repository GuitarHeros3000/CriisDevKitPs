#Requires -Version 5.1
<#
    Lo que comparten las pruebas de Android (tests\Android*.Tests.ps1): cargar
    lib\Android.ps1 y las ayudas de tests\Helpers.ps1, y llevar a la carpeta
    temporal de cada archivo de pruebas los informes (64), para que ninguna prueba
    toque los de quien las pasa. No es un *.Tests.ps1 a proposito (como
    Helpers.ps1): Run-Tests no lo ejecuta; lo carga cada archivo.

    Cada archivo crea su carpeta temporal ($RaizTmp) ANTES de cargar esto, y la
    borra al terminar (lo vigila RunTests.Tests.ps1). Sin ella se niega: los
    informes de quien pasa las pruebas se quedarian sin cambiar.
#>

if (-not $RaizTmp -or -not (Test-Path -LiteralPath $RaizTmp -PathType Container)) {
    throw 'Android.Comun.ps1 necesita antes la carpeta temporal del archivo de pruebas ($RaizTmp).'
}

$KitRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $KitRoot "lib\Common.ps1")
. (Join-Path $KitRoot "lib\Android.ps1")
. (Join-Path $PSScriptRoot "Helpers.ps1")

# La carpeta de los informes, dentro de la temporal: en ella se borran los
# viejos, y ninguna prueba puede tocar los informes de quien las pasa.
$KitInformesDir = Join-Path $RaizTmp 'informes-por-defecto'
