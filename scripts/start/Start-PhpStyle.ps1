#Requires -Version 5.1
<#
.SYNOPSIS
    Start-PhpStyle.ps1 - Revisa el estilo del codigo de un proyecto PHP (formato:
    espacios, llaves, lineas en blanco...) y, con -Arreglar, lo arregla.
.DESCRIPTION
    Usa el formateador del proyecto si lo trae en vendor\bin, con sus reglas:
    Laravel Pint, PHP-CS-Fixer o PHPCS (phpcbf para arreglar). Si no trae
    ninguno, el PHP-CS-Fixer del kit (el .phar oficial, bajado de GitHub y
    comprobado contra su SHA-256), con la configuracion del proyecto si la tiene
    o, si no, PSR-12 sobre las carpetas del composer.json.

    Sin -Arreglar solo revisa: dice que archivos no cumplen (con -Diff, que
    cambiaria) y no toca nada. Con -Arreglar, ANTES copia los archivos que va a
    cambiar a %LOCALAPPDATA%\CriisDevKit\estilo-copias, los arregla, y dice lo
    que quede (lo que no se arregla solo).

    No deja nada en el proyecto: la configuracion de PSR-12 del kit va fuera, y
    respeta el salto de linea que use el proyecto (CRLF o LF).
.PARAMETER Path
    La carpeta del proyecto. Por defecto, la actual.
.PARAMETER Arreglar
    Arregla el formato (despues de copiar lo que va a cambiar).
.PARAMETER Diff
    Al revisar, ensena tambien que cambiaria en cada archivo (PHP-CS-Fixer y Pint).
.PARAMETER Rutas
    Solo esas carpetas o archivos (p. ej. src\Controller). Varias separadas por
    comas.
.PARAMETER Herramienta
    pint, php-cs-fixer o phpcs, si el proyecto trae varias.
.PARAMETER Actualizar
    Pregunta ya a GitHub por la ultima version de PHP-CS-Fixer (sin esto, una vez
    por semana).
.PARAMETER Version
    La linea de PHP (ej: -Version 8.3). Sin ella, la mas alta instalada que
    encaje con el composer.json del proyecto.
.EXAMPLE
    .\Start-PhpStyle.ps1
.EXAMPLE
    .\Start-PhpStyle.ps1 -Diff
.EXAMPLE
    .\Start-PhpStyle.ps1 -Path C:\proyectos\mi-api -Arreglar
#>

param(
    [string]$Path,
    [switch]$Arreglar,
    [switch]$Diff,
    [string[]]$Rutas = @(),
    [string]$Herramienta,
    [switch]$Actualizar,
    [string]$Version
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Estilo de codigo PHP$(if ($Arreglar) { ': arreglar' } else { ': revisar' })" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

# --------------------------------------------------------------------------
# Proyecto, con que, y PHP
# --------------------------------------------------------------------------
$carpeta = if ([string]::IsNullOrWhiteSpace($Path)) { (Get-Location).Path } else { $Path.Trim().Trim('"') }
if (-not (Test-Path -LiteralPath $carpeta -PathType Container)) { Write-Host "No existe la carpeta: $carpeta" -ForegroundColor Red; Write-Host ""; exit 1 }
$carpeta = (Resolve-Path -LiteralPath $carpeta).ProviderPath
# "-Rutas a,b" desde un .bat llega como un solo texto.
$Rutas = @($Rutas | ForEach-Object { "$_".Split(',') } | ForEach-Object { $_.Trim().Trim('"') } | Where-Object { $_ })
foreach ($r in $Rutas) {
    if (-not (Test-Path -LiteralPath (Join-Path $carpeta $r))) { Write-Host "No existe en el proyecto: $r" -ForegroundColor Red; Write-Host ""; exit 1 }
}

$plan = Get-PhpEstiloPlan -Proyecto $carpeta -Herramienta $Herramienta
if ($plan.Error) { Write-Host $plan.Error -ForegroundColor Red; Write-Host ""; exit 1 }
# Con la configuracion del proyecto, -Rutas acota dentro de ella; sin ella, son
# las carpetas que se revisan.
$solo = @()
if ($Rutas.Count) { if ($plan.Config -or $plan.Herramienta -eq 'pint') { $solo = $Rutas } else { $plan.Rutas = $Rutas } }
if ($plan.Herramienta -ne 'pint' -and -not $plan.Config -and -not $plan.Rutas.Count) {
    Write-Host "No se sabe que revisar: el proyecto no tiene configuracion de estilo, ni carpetas en el composer.json, ni src\ o app\." -ForegroundColor Red
    Write-Host "Di cuales:  -Rutas src,tests" -ForegroundColor White
    Write-Host ""; exit 1
}

$sel = Select-KitPhp -Version $Version -Proyecto $carpeta
if (-not (Write-KitPhpSeleccion -Seleccion $sel)) { exit 1 }
$phpExe = Join-Path $sel.Php.FullName 'php.exe'

$quien = ''
$script = $plan.Script
if ($script) { $quien = "el del proyecto ($script)" }
else {
    $restr = $null
    $cj = Join-Path $carpeta 'composer.json'
    if (Test-Path -LiteralPath $cj) { $restr = Get-ComposerPaqueteRestriccion -Json ([IO.File]::ReadAllText($cj)) -Paquete 'friendsofphp/php-cs-fixer' }
    $phar = Resolve-PhpPhar -Herramienta 'php-cs-fixer' -Restriccion $restr -Actualizar:$Actualizar
    if ($phar.Error) { Write-Log $phar.Error "ERROR"; Write-Host ""; exit 1 }
    if ($phar.Origen -eq 'sin-red') { Write-Log "Sin respuesta de GitHub: se usa el PHP-CS-Fixer $($phar.Version) que ya habia." "WARN" }
    $script = $phar.Ruta
    $quien = "$($phar.Version), el del kit$(if ($restr) { " (el proyecto pide '$restr')" })"
}

# Sin configuracion del proyecto: PSR-12 con el salto de linea que el ya usa.
$finDeLinea = Get-PhpFinDeLinea -Proyecto $carpeta -Rutas @($(if ($plan.Rutas.Count) { $plan.Rutas } else { $Rutas }))
$crlf = ($finDeLinea -eq "`r`n")
$config = $plan.Config
$configKit = $null
if ($plan.Herramienta -eq 'php-cs-fixer' -and -not $plan.Config) {
    $abs = @($plan.Rutas | ForEach-Object { Join-Path $carpeta $_ })
    $texto = Get-PhpCsFixerConfigTexto -Carpetas @($abs | Where-Object { Test-Path -LiteralPath $_ -PathType Container }) -Archivos @($abs | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf }) -FinDeLinea $finDeLinea
    $configKit = Join-Path ([IO.Path]::GetTempPath()) ('criisdevkit-estilo-' + [Guid]::NewGuid().ToString('N').Substring(0, 8) + '.php')
    [IO.File]::WriteAllText($configKit, $texto, (New-Object System.Text.UTF8Encoding($false)))
    $config = $configKit
}

$nombre = @{ 'pint' = 'Laravel Pint'; 'php-cs-fixer' = 'PHP-CS-Fixer'; 'phpcs' = 'PHPCS' }[$plan.Herramienta]
Write-Host "Proyecto : $carpeta" -ForegroundColor Gray
Write-Host "Con      : $nombre $quien" -ForegroundColor Gray
Write-Host "Reglas   : $(if ($plan.Config) { "las del proyecto ($($plan.Config))" } elseif ($plan.Herramienta -eq 'pint') { 'las de Laravel (preset de Pint)' } else { "PSR-12 (el proyecto no trae configuracion), con saltos de linea $(if ($crlf) { 'CRLF' } else { 'LF' }) como los suyos" })" -ForegroundColor Gray
Write-Host "Revisa   : $(if ($solo.Count) { $solo -join ', ' } elseif ($plan.Rutas.Count) { $plan.Rutas -join ', ' } else { 'lo que diga su configuracion' })" -ForegroundColor Gray
Write-Host ""

# PHP-CS-Fixer se niega a correr en un PHP mas nuevo que los que conoce; el kit
# ya elige el PHP que pide el proyecto, asi que se le deja.
$entorno = @{ 'PHP_CS_FIXER_IGNORE_ENV' = '1' }

function Invoke-Revisar {
    $a = Get-PhpEstiloArgs -Herramienta $plan.Herramienta -Script $script -Config $config -Rutas @($plan.Rutas) -Solo $solo -SinFinDeLinea:$crlf
    $r = Invoke-PhpHerramienta -Php $phpExe -Argumentos $a -Carpeta $carpeta -Entorno $entorno
    $res = if ($plan.Herramienta -eq 'phpcs') { ConvertFrom-PhpcsJson -Salida $r.Salida -Proyecto $carpeta } else { ConvertFrom-PhpCsFixerJson -Salida $r.Salida -Proyecto $carpeta }
    return [PSCustomObject]@{ Res = $res; Crudo = $r }
}

function Write-NoLeido {
    param($Crudo)
    Write-Log "$nombre no llego a dar resultados (codigo $($Crudo.Codigo)). Lo que dijo:" "ERROR"
    $dijo = @((@("$($Crudo.Errores)", "$($Crudo.Salida)") -join "`n") -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 25)
    foreach ($l in $dijo) { Write-Host "  $l" -ForegroundColor DarkGray }
}

function Write-Pendiente {
    param($Res, [switch]$ConDiff)
    foreach ($f in @($Res.Archivos)) {
        Write-Host $f.Archivo -ForegroundColor Cyan
        if ($plan.Herramienta -eq 'phpcs') {
            foreach ($m in @($f.Mensajes | Sort-Object Linea)) {
                Write-Host ("  {0,5}  {1}{2}  [{3}]" -f $m.Linea, $m.Mensaje, $(if ($m.Arreglable) { '' } else { '  (a mano)' }), $m.Regla) -ForegroundColor $(if ($m.Tipo -eq 'WARNING') { 'Yellow' } else { 'Gray' })
            }
        }
        elseif ($ConDiff -and $f.Diff) {
            foreach ($l in @($f.Diff -split "`r?`n" | Where-Object { $_ -and $_ -notmatch '^(---|\+\+\+) ' })) {
                Write-Host "    $l" -ForegroundColor $(if ($l.StartsWith('+')) { 'Green' } elseif ($l.StartsWith('-')) { 'Red' } else { 'DarkGray' })
            }
        }
    }
}

try {
    # ----------------------------------------------------------------------
    # Revisar (siempre: tambien antes de arreglar, para saber que se toca)
    # ----------------------------------------------------------------------
    Write-Log "Revisando..."
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $rev = Invoke-Revisar
    if (-not $rev.Res.Leido) { Write-NoLeido -Crudo $rev.Crudo; Write-Host ""; exit 1 }
    $pend = @($rev.Res.Archivos)
    Write-Host ""
    if (-not $pend.Count) {
        Write-Log ("Todo con buen estilo, en {0:N0} s." -f $sw.Elapsed.TotalSeconds) "SUCCESS"
        Write-Host ""; exit 0
    }
    Write-Pendiente -Res $rev.Res -ConDiff:$Diff
    Write-Host ""

    if (-not $Arreglar) {
        $extra = if ($plan.Herramienta -eq 'phpcs') { " ($($rev.Res.Total) avisos; $($rev.Res.Arreglables) se arreglan solos)" } else { '' }
        Write-Log "$($pend.Count) archivo(s) con cosas de estilo$extra." "WARN"
        if (-not $Diff -and $plan.Herramienta -ne 'phpcs') { Write-Host "  Para ver que cambiaria:  -Diff" -ForegroundColor Gray }
        Write-Host "  Para arreglarlo:  -Arreglar   (antes guarda una copia de lo que toca)" -ForegroundColor Gray
        Write-Host ""; exit 1
    }

    # ----------------------------------------------------------------------
    # Arreglar: primero la copia, despues el cambio, y se vuelve a revisar
    # ----------------------------------------------------------------------
    if ($plan.Herramienta -eq 'phpcs' -and -not (Test-Path -LiteralPath (Join-Path $carpeta $plan.Corrector))) {
        Write-Log "No esta phpcbf en vendor\bin (es el que arregla lo que encuentra PHPCS): no se toca nada." "ERROR"; Write-Host ""; exit 1
    }
    $copia = Backup-PhpEstilo -Proyecto $carpeta -Archivos @($pend | ForEach-Object { $_.Archivo })
    Write-Log "Copia de como estaban: $copia"
    $corrector = if ($plan.Herramienta -eq 'phpcs') { $plan.Corrector } else { $script }
    $a = Get-PhpEstiloArgs -Herramienta $plan.Herramienta -Script $corrector -Config $config -Rutas @($plan.Rutas) -Solo $solo -SinFinDeLinea:$crlf -Arreglar
    [void](Invoke-PhpHerramienta -Php $phpExe -Argumentos $a -Carpeta $carpeta -Entorno $entorno)

    $despues = Invoke-Revisar
    $quedan = @($despues.Res.Archivos)
    $arreglados = @($pend | Where-Object { $p = $_.Archivo; -not @($quedan | Where-Object { $_.Archivo -eq $p }).Count }).Count
    Write-Host ""
    if (-not $despues.Res.Leido) { Write-NoLeido -Crudo $despues.Crudo; Write-Host ""; exit 1 }
    if (-not $quedan.Count) {
        Write-Log ("Arreglados {0} archivo(s), en {1:N0} s. Si algo no te gusta, la copia esta en:" -f $pend.Count, $sw.Elapsed.TotalSeconds) "SUCCESS"
        Write-Host "  $copia" -ForegroundColor Gray
        Write-Host ""; exit 0
    }
    Write-Log "Arreglados $arreglados de $($pend.Count) archivo(s). Lo que queda no se arregla solo:" "WARN"
    Write-Pendiente -Res $despues.Res
    Write-Host ""
    Write-Host "  La copia de como estaban: $copia" -ForegroundColor Gray
    Write-Host ""; exit 1
}
finally {
    if ($configKit) { Remove-Item -LiteralPath $configKit -Force -ErrorAction SilentlyContinue }
}
