#Requires -Version 5.1
<#
.SYNOPSIS
    Start-PhpAnalyze.ps1 - Analisis estatico de un proyecto PHP (PHPStan, o el
    Psalm del proyecto) y un resumen de lo que encuentra.
.DESCRIPTION
    Encuentra errores sin ejecutar nada: metodos que no existen, argumentos del
    tipo equivocado, variables sin definir, codigo que nunca se ejecuta...

    Usa el analizador del proyecto si lo trae en vendor\bin (su version y su
    configuracion son las que valen). Si no, el PHPStan del kit: el phpstan.phar
    oficial, bajado de GitHub y comprobado contra su SHA-256, de la version que
    pida el composer.json (phpstan/phpstan) o la ultima.

    Con el phpstan.neon del proyecto, revisa lo que diga el. Sin el, las
    carpetas del autoload del composer.json, al nivel 2 (metodos y propiedades
    que no existen, argumentos de mas o de menos; se cambia con -Nivel).

    Al terminar ensena los errores por archivo y linea, cuantos hay, y los que
    mas se repiten.
.PARAMETER Path
    La carpeta del proyecto. Por defecto, la actual.
.PARAMETER Nivel
    El nivel de PHPStan: de 0 (lo basico) a 10 (lo mas estricto), o max. Sin el,
    el del phpstan.neon del proyecto, o 2.
.PARAMETER Rutas
    Que revisar, en vez de lo del phpstan.neon o del composer.json (p. ej.
    src\Controller). Varias separadas por comas.
.PARAMETER Herramienta
    phpstan o psalm, para elegir cuando el proyecto trae los dos (por defecto,
    PHPStan).
.PARAMETER Actualizar
    Pregunta ya a GitHub por la ultima version de PHPStan (sin esto, una vez por
    semana).
.PARAMETER Memoria
    La memoria que puede usar PHPStan (por defecto 1G).
.PARAMETER Version
    La linea de PHP (ej: -Version 8.3). Sin ella, la mas alta instalada que
    encaje con el composer.json del proyecto.
.EXAMPLE
    .\Start-PhpAnalyze.ps1
.EXAMPLE
    .\Start-PhpAnalyze.ps1 -Path C:\proyectos\mi-api -Nivel 5
.EXAMPLE
    .\Start-PhpAnalyze.ps1 -Rutas src\Controller
#>

param(
    [string]$Path,
    [string]$Nivel,
    [string[]]$Rutas = @(),
    [string]$Herramienta,
    [switch]$Actualizar,
    [string]$Memoria = '1G',
    [string]$Version
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Analisis estatico PHP (PHPStan / Psalm)" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

# --------------------------------------------------------------------------
# Proyecto, que pide, y PHP
# --------------------------------------------------------------------------
$carpeta = if ([string]::IsNullOrWhiteSpace($Path)) { (Get-Location).Path } else { $Path.Trim().Trim('"') }
if (-not (Test-Path -LiteralPath $carpeta -PathType Container)) { Write-Host "No existe la carpeta: $carpeta" -ForegroundColor Red; Write-Host ""; exit 1 }
$carpeta = (Resolve-Path -LiteralPath $carpeta).ProviderPath

if ($Nivel -and -not (Test-PhpStanNivel -Nivel $Nivel)) {
    Write-Host "Nivel no valido: '$Nivel'. De 0 (lo basico) a 10 (lo mas estricto), o max." -ForegroundColor Red; Write-Host ""; exit 1
}
# "-Rutas a,b" desde un .bat llega como un solo texto.
$Rutas = @($Rutas | ForEach-Object { "$_".Split(',') } | ForEach-Object { $_.Trim().Trim('"') } | Where-Object { $_ })

$plan = Get-PhpAnalisisPlan -Proyecto $carpeta -Herramienta $Herramienta
if ($plan.Error) { Write-Host $plan.Error -ForegroundColor Red; Write-Host ""; exit 1 }
if ($Rutas.Count) { $plan.Rutas = $Rutas }
if ($plan.Herramienta -eq 'phpstan' -and -not $plan.Config -and -not $plan.Rutas.Count) {
    Write-Host "No se sabe que revisar: el proyecto no tiene phpstan.neon, ni carpetas en el autoload del composer.json, ni src\ o app\." -ForegroundColor Red
    Write-Host "Di cuales:  -Rutas src,lib" -ForegroundColor White
    Write-Host ""; exit 1
}
if ($plan.Herramienta -eq 'psalm' -and $Nivel) { Write-Host "Psalm no tiene -Nivel: su nivel va en el psalm.xml del proyecto (errorLevel). Se ignora." -ForegroundColor Yellow }

$sel = Select-KitPhp -Version $Version -Proyecto $carpeta
if (-not (Write-KitPhpSeleccion -Seleccion $sel)) { exit 1 }
$phpExe = Join-Path $sel.Php.FullName 'php.exe'

# El script: el del proyecto, o el phpstan.phar del kit (bajado si hace falta).
$quien = ''
if ($plan.Script) {
    $script = $plan.Script
    $quien = "el del proyecto ($($plan.Script))"
}
else {
    $restr = $null
    $cj = Join-Path $carpeta 'composer.json'
    if (Test-Path -LiteralPath $cj) { $restr = Get-ComposerPaqueteRestriccion -Json ([IO.File]::ReadAllText($cj)) -Paquete 'phpstan/phpstan' }
    $phar = Resolve-PhpPhar -Herramienta phpstan -Restriccion $restr -Actualizar:$Actualizar
    if ($phar.Error) { Write-Log $phar.Error "ERROR"; Write-Host ""; exit 1 }
    if ($phar.Origen -eq 'sin-red') { Write-Log "Sin respuesta de GitHub: se usa el PHPStan $($phar.Version) que ya habia." "WARN" }
    $script = $phar.Ruta
    $quien = "$($phar.Version), el del kit$(if ($restr) { " (el proyecto pide '$restr')" })"
}

# Sin phpstan.neon ni -Nivel, el del kit: el 0 de PHPStan no ve ni un metodo que
# no existe.
$nivelUsado = if ($plan.Herramienta -eq 'phpstan') { Get-PhpStanNivel -Nivel $Nivel -Config $plan.Config } else { $null }

Write-Host "Proyecto   : $carpeta" -ForegroundColor Gray
Write-Host "Analizador : $(if ($plan.Herramienta -eq 'psalm') { 'Psalm' } else { 'PHPStan' }) $quien" -ForegroundColor Gray
if ($plan.Herramienta -eq 'phpstan') {
    $nv = if ($Nivel) { "$Nivel (-Nivel)" } elseif ($plan.Config) { "el de $($plan.Config)" } else { "$nivelUsado (de 0 a 10; cambialo con -Nivel)" }
    Write-Host "Nivel      : $nv" -ForegroundColor Gray
    Write-Host "Revisa     : $(if ($plan.Rutas.Count) { $plan.Rutas -join ', ' } else { "lo que dice $($plan.Config)" })" -ForegroundColor Gray
}
if ($plan.SinVendor) {
    Write-Host ""
    Write-Host "Sin vendor\ (composer install), el analizador no conoce las clases de las dependencias:" -ForegroundColor Yellow
    Write-Host "saldran como que no existen. Preparalo antes con la opcion 76 (Start-PhpProject)." -ForegroundColor Yellow
}
Write-Host ""

# --------------------------------------------------------------------------
# Analizar
# --------------------------------------------------------------------------
$argumentos = Get-PhpAnalisisArgs -Herramienta $plan.Herramienta -Script $script -Nivel $nivelUsado -Rutas @($plan.Rutas) -Memoria $Memoria
Write-Log "Analizando (puede tardar un poco la primera vez)..."
$sw = [Diagnostics.Stopwatch]::StartNew()
$r = Invoke-PhpHerramienta -Php $phpExe -Argumentos $argumentos -Carpeta $carpeta
$sw.Stop()

$res = if ($plan.Herramienta -eq 'psalm') { ConvertFrom-PsalmJson -Salida $r.Salida -Proyecto $carpeta } else { ConvertFrom-PhpStanJson -Salida $r.Salida -Proyecto $carpeta }
if (-not $res.Leido) {
    Write-Log "El analizador no llego a dar resultados (codigo $($r.Codigo)). Lo que dijo:" "ERROR"
    $dijo = @((@("$($r.Errores)", "$($r.Salida)") -join "`n") -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 25)
    foreach ($l in $dijo) { Write-Host "  $l" -ForegroundColor DarkGray }
    Write-Host ""; exit 1
}

Write-Host ""
foreach ($l in @(Format-PhpAnalisis -Errores @($res.Errores))) {
    if ($l -match '^\s') { Write-Host "  $l" } else { Write-Host $l -ForegroundColor Cyan }
}
foreach ($g in @($res.Generales)) { Write-Host "  $g" -ForegroundColor Yellow }
Write-Host ""

$n = @($res.Errores).Count + @($res.Generales).Count
$archivos = @($res.Errores | ForEach-Object { $_.Archivo } | Select-Object -Unique).Count
if (-not $n) {
    Write-Log ("Sin errores, en {0:N0} s." -f $sw.Elapsed.TotalSeconds) "SUCCESS"
    if ($plan.Herramienta -eq 'phpstan' -and -not $Nivel -and -not $plan.Config) {
        Write-Host "  Era el nivel $nivelUsado. Mas estricto:  -Nivel 5  (comprueba tambien los tipos de los argumentos; hasta 10)" -ForegroundColor Gray
    }
    Write-Host ""; exit 0
}
Write-Log ("{0} error(es) en {1} archivo(s), en {2:N0} s." -f $n, $archivos, $sw.Elapsed.TotalSeconds) "ERROR"
$top = @(Get-PhpAnalisisTop -Errores @($res.Errores))
if ($top.Count) { Write-Host "  Los que mas se repiten: $($top -join ', ')" -ForegroundColor Gray }
Write-Host ""
exit 1
