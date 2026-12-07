#Requires -Version 5.1
<#
.SYNOPSIS
    Menu-Android.ps1 - El menu del paquete de Android de CriisDevKit.
.DESCRIPTION
    Lo de Android y nada mas: compilar una app y abrirla en el telefono
    virtual, abrir solo el telefono, ver lo que escribe la app, depurarla en
    VS Code, y quitar todo lo que el paquete instalo (Android y el Java que
    trajo para compilar).

    Cada opcion llama al mismo script que el kit completo, en su propio
    proceso: lo que ese script cambie de su entorno no se queda en el menu.

    Vive en tools\paquete-android del kit, y Build-PaqueteAndroid lo pone en
    scripts\kit\ del paquete: de ahi que suba dos carpetas para llegar a lib.
#>

$ErrorActionPreference = "Stop"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
# El SDK de Android, y donde recuerda el ultimo proyecto (tampoco lo carga Common).
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Android.ps1")

function Invoke-PaqueteScript {
    param([Parameter(Mandatory=$true)][string]$Nombre, [string[]]$Argumentos = @())
    $ps = Resolve-KitScript -Nombre $Nombre
    if (-not $ps) { Write-Host "   Falta $Nombre en el paquete." -ForegroundColor Red; return }
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps @Argumentos
}

while ($true) {
    $ultimo = Get-AndroidLastProject
    $avds = @(Get-AndroidAvds)

    # Sin ventana de verdad (la salida redirigida, como al comprobar el
    # paquete) Clear-Host falla, y con Stop se llevaria el menu por delante.
    try { Clear-Host } catch { }
    Write-Host ""
    Write-Host "  ============================================================" -ForegroundColor Cyan
    Write-Host "   CriisDevKit - Android   v$KitVersion" -ForegroundColor Cyan
    Write-Host "  ============================================================" -ForegroundColor Cyan
    Write-Host ""
    Write-Host ("   Telefono : " + $(if ($avds.Count) { $avds -join ', ' } else { 'todavia ninguno (se crea la primera vez)' })) -ForegroundColor DarkGray
    Write-Host ("   Proyecto : " + $(if ($ultimo) { $ultimo } else { 'ninguno todavia' })) -ForegroundColor DarkGray
    Write-Host ""
    Write-Host "    1  Compilar y probar una app"
    Write-Host "    2  Abrir el telefono"
    Write-Host "    3  Ver el registro de la app"
    Write-Host "    4  Depurar la app en VS Code"
    Write-Host ""
    Write-Host "    5  Quitar Android (y el Java que instalo)"
    Write-Host "    6  Limpiar la cache de Gradle (si una compilacion se queda rara)"
    Write-Host "    7  Quitar la app del telefono"
    Write-Host "    8  Captura o video de la pantalla"
    Write-Host "    9  Ejecutar las pruebas de la app"
    Write-Host "   10  Inspeccionar una APK (sin instalar)"
    Write-Host "   11  Gestionar los telefonos virtuales"
    Write-Host ""
    Write-Host "    q  Salir" -ForegroundColor DarkGray
    Write-Host ""

    $op = ([string](Read-Host "   Opcion")).Trim()
    if ($op -in @('q', 'Q', 'salir', 'exit')) { break }

    switch ($op) {
        { $_ -in '1', '4' } {
            Write-Host ""
            Write-Host "   La carpeta del proyecto: la que tiene gradlew.bat." -ForegroundColor DarkGray
            Write-Host "   La primera vez instala lo que falte (puede ser 1 GB); despues, solo compila y abre." -ForegroundColor DarkGray
            $p = if ($ultimo) { Read-Host "   Carpeta del proyecto [$ultimo]" } else { Read-Host "   Carpeta del proyecto" }
            if ([string]::IsNullOrWhiteSpace($p)) { $p = $ultimo }
            if ($p) {
                $a = @('-Path', $p.Trim().Trim('"'))
                if ($op -eq '4') { $a += '-Depurar' }
                Invoke-PaqueteScript -Nombre 'Start-AndroidApp.ps1' -Argumentos $a
            }
        }
        '2' { Invoke-PaqueteScript -Nombre 'Start-AndroidEmulator.ps1' }
        '3' {
            Write-Host "   Ctrl+C para volver al menu." -ForegroundColor DarkGray
            Invoke-PaqueteScript -Nombre 'Start-AndroidLog.ps1'
        }
        '5' { Invoke-PaqueteScript -Nombre 'Setup-AndroidEnv.ps1' -Argumentos @('-Quitar', '-ConJava') }
        '6' { Invoke-PaqueteScript -Nombre 'Clear-AndroidGradle.ps1' }
        '7' {
            Write-Host "   El telefono tiene que estar abierto. El nombre es el paquete (com.empresa.app)." -ForegroundColor DarkGray
            $p = Read-Host "   Nombre de la app"
            if ($p) { Invoke-PaqueteScript -Nombre 'Start-AndroidEmulator.ps1' -Argumentos @('-Desinstalar', '-Paquete', $p.Trim()) }
        }
        '8' {
            Write-Host "   El telefono tiene que estar abierto. Intro = una foto; 'v' = grabar un video." -ForegroundColor DarkGray
            $r = ([string](Read-Host "   Foto [Intro] o video (v)")).Trim()
            $a = @()
            if ($r -and $r.ToLower().StartsWith('v')) {
                $a = @('-Video')
                $s = ([string](Read-Host "   Segundos de video [30]")).Trim()
                if ($s -match '^\d+$') { $a += @('-Segundos', $s) }
            }
            Invoke-PaqueteScript -Nombre 'Start-AndroidCapture.ps1' -Argumentos $a
        }
        '9' {
            Write-Host "   La carpeta del proyecto: la que tiene gradlew.bat. Ejecuta las pruebas unitarias." -ForegroundColor DarkGray
            $p = if ($ultimo) { Read-Host "   Carpeta del proyecto [$ultimo]" } else { Read-Host "   Carpeta del proyecto" }
            if ([string]::IsNullOrWhiteSpace($p)) { $p = $ultimo }
            if ($p) { Invoke-PaqueteScript -Nombre 'Start-AndroidApp.ps1' -Argumentos @('-Path', $p.Trim().Trim('"'), '-Pruebas') }
        }
        '10' {
            Write-Host "   La APK a mirar (un .apk; no se instala, solo se lee)." -ForegroundColor DarkGray
            $p = ([string](Read-Host "   Ruta de la APK")).Trim().Trim('"')
            if ($p) { Invoke-PaqueteScript -Nombre 'Start-AndroidApkInfo.ps1' -Argumentos @('-Apk', $p) }
        }
        '11' {
            Write-Host "   Intro = ver la lista. Para borrar: b <nombre>. Para rehacer: r <nombre>." -ForegroundColor DarkGray
            $r = ([string](Read-Host "   Opcion")).Trim()
            $a = @()
            if ($r) {
                $t = @($r -split '\s+', 2)
                if ($t[0] -in @('b', 'borrar') -and $t.Count -ge 2) { $a = @('-Borrar', $t[1].Trim()) }
                elseif ($t[0] -in @('r', 'rehacer') -and $t.Count -ge 2) {
                    $a = @('-Rehacer', $t[1].Trim())
                    $ram = ([string](Read-Host "   RAM en MB [la que tenga]")).Trim()
                    if ($ram -match '^\d+$') { $a += @('-Ram', $ram) }
                }
            }
            Invoke-PaqueteScript -Nombre 'Start-AndroidPhones.ps1' -Argumentos $a
        }
        default { Write-Host "   '$op' no es una opcion." -ForegroundColor Yellow }
    }

    Write-Host ""
    Read-Host "   Pulsa Intro para volver al menu" | Out-Null
}
