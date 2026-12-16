<#
.SYNOPSIS
    Use-PhpVersion.ps1 - Fija con que linea de PHP trabaja un proyecto, sin tocar su composer.json.
.DESCRIPTION
    Con varias lineas de PHP instaladas, los comandos de un proyecto (servidor,
    pruebas, Composer, depurar...) usan la que pide su composer.json o, si no
    pide ninguna, la mas reciente. Un proyecto que no lo dice, o que lo dice mal,
    y que tiene que ir con otra (la de produccion, p. ej.), se fija aqui: desde
    entonces todos usan esa en esa carpeta.

    Se guarda en el kit (%LOCALAPPDATA%\CriisDevKit\php-lineas.txt), no en el
    proyecto: su repositorio, que puede ser de otros, no cambia. -Version en un
    comando sigue mandando sobre la fijada, para una vez.

    Sin -Version ni -Quitar, dice con que PHP trabaja el proyecto y por que.
.PARAMETER Path
    La carpeta del proyecto. Por defecto, la actual.
.PARAMETER Version
    La linea de PHP que fijar (p. ej. 8.3). Tiene que estar instalada.
.PARAMETER Quitar
    Quita la fijada: vuelve a decidirlo el composer.json o la mas reciente.
.PARAMETER Lista
    Los proyectos con una linea fijada.
.EXAMPLE
    .\Use-PhpVersion.ps1 -Path C:\proyectos\mi-api -Version 8.3
.EXAMPLE
    .\Use-PhpVersion.ps1 -Path C:\proyectos\mi-api
.EXAMPLE
    .\Use-PhpVersion.ps1 -Path C:\proyectos\mi-api -Quitar
.EXAMPLE
    .\Use-PhpVersion.ps1 -Lista
#>
#Requires -Version 5.1

param(
    [string]$Path,

    [string]$Version,

    [switch]$Quitar,

    [switch]$Lista
)

$ErrorActionPreference = "Stop"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-KitTitulo "Version de PHP de un proyecto"
Write-Host ""

$instaladas = @(Get-InstalledPhp | ForEach-Object { $_.Name -replace '^php-', '' } | Sort-Object { [version]$_ } -Descending)

if ($Lista) {
    $fijadas = @(Get-PhpLineasFijadas)
    if (-not $fijadas.Count) { Write-Log "Ningun proyecto tiene una linea de PHP fijada." "SUCCESS"; exit 0 }
    foreach ($f in $fijadas) {
        $nota = if (-not (Test-Path -LiteralPath $f.Proyecto -PathType Container)) { '   (la carpeta ya no existe)' }
                elseif ($instaladas -notcontains $f.Linea) { '   (esa linea no esta instalada)' } else { '' }
        Write-Log ("PHP {0}  {1}{2}" -f $f.Linea, $f.Proyecto, $nota) $(if ($nota) { 'WARN' } else { 'INFO' })
    }
    exit 0
}

$carpeta = Resolve-PhpProyecto -Path $Path; if (-not $carpeta) { exit 1 }
Write-Host "Proyecto:  $carpeta" -ForegroundColor Gray
Write-Host ""

if ($Quitar) {
    if (Get-PhpLineaFijada -Proyecto $carpeta) {
        Set-PhpLineaFijada -Proyecto $carpeta -Quitar
        Write-Log "Quitada la linea fijada: vuelve a decidirlo su composer.json, o la mas reciente." "SUCCESS"
    }
    else { Write-Log "Este proyecto no tenia ninguna linea fijada." "SUCCESS" }
}
elseif (-not [string]::IsNullOrWhiteSpace($Version)) {
    $v = $Version.Trim()
    if ($v -notmatch '^\d+\.\d+$') { Write-Log "'$v' no es una linea de PHP: escribela como 8.3." "ERROR"; exit 1 }
    if ($instaladas -notcontains $v) {
        Write-Log "PHP $v no esta instalado$(if ($instaladas.Count) { " (hay $($instaladas -join ', '))" })." "ERROR"
        Write-Log "  Instalalo antes:  .\bin\setup\Setup-PhpEnv.bat -PhpVersion $v" "WARN"
        exit 1
    }
    Set-PhpLineaFijada -Proyecto $carpeta -Linea $v
    Write-Log "Fijado PHP $v para este proyecto: lo usaran el servidor, las pruebas, Composer y los demas comandos." "SUCCESS"
}

# Con que PHP trabaja ahora, y por que.
Write-Host ""
$sel = Select-KitPhp -Proyecto $carpeta
# De Write-KitPhpSeleccion, solo los errores: el porque ya lo dice la linea de abajo.
if ($sel.Error) { [void](Write-KitPhpSeleccion -Seleccion $sel); exit 1 }
$porque = switch ($sel.Motivo) {
    'fijada'         { 'fijado aqui (Use-PhpVersion)' }
    'proyecto'       { "el que pide su composer.json ('$($sel.Restriccion)')" }
    'ninguna-encaja' { "ninguno instalado encaja con su composer.json ('$($sel.Restriccion)'): el mas reciente" }
    default          { 'su composer.json no dice version: el mas reciente instalado' }
}
Write-Log "Este proyecto trabaja con PHP $($sel.Version): $porque."
if ($sel.Motivo -ne 'fijada' -and $instaladas.Count -gt 1) {
    Write-Log "  Para fijar otro:  .\bin\env\Use-PhpVersion.bat -Path `"$carpeta`" -Version <x.y>   (hay $($instaladas -join ', '))"
}
exit 0
