<#
.SYNOPSIS
    Clear-AndroidGradle.ps1 - Limpia la cache de Gradle cuando una compilacion se queda rara.
.DESCRIPTION
    Para los daemon de Gradle en marcha (que bloquean los archivos; tambien los
    de Android Studio, y lo dice antes de preguntar) y borra lo que se corrompe
    o se atasca: `caches\` y `daemon\` de la carpeta de Gradle (la de
    GRADLE_USER_HOME, o `%USERPROFILE%\.gradle` si no esta puesta), y el
    `build\` y el `.gradle\` del proyecto. La siguiente compilacion vuelve a
    resolver las dependencias (las baja otra vez, por el proxy si lo hay).

    NO borra las distribuciones de Gradle (`wrapper\dists`) salvo que se pida con
    -ConGradle: volver a bajar Gradle entero por el proxy de la empresa es lento.
.PARAMETER Proyecto
    La carpeta del proyecto, para limpiar tambien su `build\` y `.gradle\`. Por
    defecto, el ultimo que se compilo.
.PARAMETER ConGradle
    Tambien las distribuciones de Gradle (se vuelven a bajar). Solo si hace falta.
.PARAMETER Force
    No preguntar.
.EXAMPLE
    .\Clear-AndroidGradle.ps1
.EXAMPLE
    .\Clear-AndroidGradle.ps1 -ConGradle
#>
#Requires -Version 5.1

param(
    [string]$Proyecto,

    [switch]$ConGradle,

    [switch]$Force
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Android.ps1")

Write-KitTitulo -Registro "Limpiar la cache de Gradle"

if ([string]::IsNullOrWhiteSpace($Proyecto)) { $Proyecto = Get-AndroidLastProject }
elseif (-not (Test-Path -LiteralPath $Proyecto -PathType Container)) { Write-Log "No existe la carpeta: $Proyecto" "ERROR"; exit 1 }

$targets = @(Get-AndroidGradleCacheTargets -Proyecto $Proyecto -ConGradle:$ConGradle)
if (-not $targets.Count) { Write-Log "No hay nada que limpiar: la cache de Gradle ya esta vacia." "SUCCESS"; exit 0 }

Write-Host ""
Write-Host "Se va a borrar:" -ForegroundColor Yellow
foreach ($t in $targets) { Write-Host "  $t" }
if (-not $ConGradle) { Write-Host "  (se conservan las distribuciones de Gradle: no hay que volver a bajarlo)" -ForegroundColor DarkGray }
# Se cierran todos, tambien los de Android Studio: si esta compilando, se corta.
$daemons = @(Get-GradleDaemons).Count
if ($daemons) {
    Write-Host ""
    Write-Host "Y se cierran los daemon de Gradle en marcha ($daemons), tambien los de Android Studio:" -ForegroundColor Yellow
    Write-Host "  si esta compilando algo, se corta (al volver a compilar arranca otro solo)." -ForegroundColor Yellow
}
Write-Host ""
Write-Host "La siguiente compilacion volvera a resolver las dependencias (las baja otra vez)." -ForegroundColor DarkGray
Write-Host ""

if (-not $Force) {
    if ((Read-Host "Confirmas? (escribe SI)") -ne 'SI') { Write-Host "Cancelado." -ForegroundColor Yellow; exit 0 }
}

Write-Log "Parando los daemon de Gradle y borrando..."
$r = Clear-AndroidGradleCache -Proyecto $Proyecto -ConGradle:$ConGradle
if ($r.DaemonsParados -gt 0) { Write-Log "Daemon de Gradle cerrados: $($r.DaemonsParados)" "SUCCESS" }
foreach ($d in $r.Borradas) { Write-Log "Borrado: $d" "SUCCESS" }
if ($r.NoSePudo.Count) {
    foreach ($d in $r.NoSePudo) { Write-Log "No se pudo borrar: $d" "ERROR" }
    Write-Log "Algo lo tiene abierto (una consola en esa carpeta, Android Studio, VS Code...): cierralo y repite." "WARN"
    exit 1
}
Write-Log ("Limpio: {0:N0} MB liberados. La proxima compilacion tarda un poco mas (vuelve a bajar lo del proyecto)." -f $r.LiberadoMb) "SUCCESS"
exit 0
