#Requires -Version 5.1
<#
.SYNOPSIS
    Menu-Android.ps1 - El menu del paquete de Android de CriisDevKit.
.DESCRIPTION
    Lo de Android y nada mas: compilar una app y abrirla en el telefono
    virtual, abrir solo el telefono, ver lo que escribe la app, depurarla en
    VS Code, probarla con otros ajustes, sacar un informe o un archivo del
    telefono, firmar una APK, y quitar todo lo que el paquete instalo (Android
    y el Java que trajo para compilar).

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
    Write-Host "   12  Ajustes del telefono para probar (tema, letra, sin red...)"
    Write-Host "   13  Informe de la app para un ticket"
    Write-Host "   14  Abrir un enlace en la app (deep link)"
    Write-Host "   15  Traer un archivo del telefono (o shell)"
    Write-Host "   16  Firmar una APK"
    Write-Host "   17  Conectar un movil por Wi-Fi (sin cable)"
    Write-Host "   18  Permisos de la app (dar, quitar)"
    Write-Host "   19  Medir la app (arranque, memoria)"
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
            Write-Host "   Intro = la app del ultimo proyecto que compilaste." -ForegroundColor DarkGray
            $p = ([string](Read-Host "   Nombre de la app")).Trim()
            $a = @('-Desinstalar'); if ($p) { $a += @('-Paquete', $p) }
            Invoke-PaqueteScript -Nombre 'Start-AndroidEmulator.ps1' -Argumentos $a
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
            Write-Host "   La APK a mirar (un .apk; no se instala, solo se lee). Intro = la ultima que compilaste." -ForegroundColor DarkGray
            $p = ([string](Read-Host "   Ruta de la APK")).Trim().Trim('"')
            Invoke-PaqueteScript -Nombre 'Start-AndroidApkInfo.ps1' -Argumentos $(if ($p) { @('-Apk', $p) } else { @() })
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
        '12' {
            # Los numeros y lo que significan salen de la tabla de ajustes del kit
            # ($AndroidAjustes), como en su menu.
            Write-Host "   El telefono tiene que estar abierto (o un movil por USB). Todo se puede deshacer con la 'r'." -ForegroundColor DarkGray
            foreach ($l in @(Get-AndroidAjustesMenu)) { Write-Host $l -ForegroundColor DarkGray }
            $el = ConvertFrom-AndroidAjustesEleccion -Texto ([string](Read-Host "   Que cambiar (uno o varios, p. ej. 1 6)"))
            if ($el.Error) { Write-Host "   $($el.Error)" -ForegroundColor Yellow }
            else {
                $a = @($el.Argumentos)
                $sigue = $true
                if ($el.PideIdioma) {
                    $i = ([string](Read-Host "   Idioma (p. ej. ar, en-US, fr; 'sistema' = el del telefono)")).Trim()
                    if ($i) { $a += @('-Idioma', $i) } else { $sigue = $false }
                }
                if ($sigue -and $el.PideUbicacion) {
                    $u = ([string](Read-Host "   Ubicacion: latitud,longitud con punto (p. ej. 19.4326,-99.1332; 'fabrica' = la del emulador)")).Trim()
                    if ($u) { $a += @('-Ubicacion', $u) } else { $sigue = $false }
                }
                if ($sigue) { Invoke-PaqueteScript -Nombre 'Start-AndroidSettings.ps1' -Argumentos $a }
            }
        }
        '13' {
            Write-Host "   El telefono tiene que estar abierto (o un movil por USB). Junta en un .zip el registro," -ForegroundColor DarkGray
            Write-Host "   el ultimo crash, los datos del telefono y de la app, y una foto de la pantalla." -ForegroundColor DarkGray
            $r = ([string](Read-Host "   Anadir el informe completo de Android (bugreport: 1-3 min, decenas de MB)? [s/N]")).Trim()
            Invoke-PaqueteScript -Nombre 'Start-AndroidReport.ps1' -Argumentos $(if ($r.ToLower().StartsWith('s')) { @('-Completo') } else { @() })
        }
        '14' {
            Write-Host "   El telefono tiene que estar abierto (o un movil por USB). Se abre con la app del ultimo proyecto compilado." -ForegroundColor DarkGray
            $u = ([string](Read-Host "   Enlace (p. ej. miapp://producto/42)")).Trim().Trim('"')
            if ($u) { Invoke-PaqueteScript -Nombre 'Start-AndroidLink.ps1' -Argumentos @('-Url', $u) }
        }
        '15' {
            Write-Host "   El telefono tiene que estar abierto (o un movil por USB). La ruta del archivo EN EL TELEFONO" -ForegroundColor DarkGray
            Write-Host "   (p. ej. /sdcard/Download/x.txt), o de la carpeta de tu app (/data/data/com.empresa.app/...," -ForegroundColor DarkGray
            Write-Host "   si es de depuracion), o 's' para abrir un shell de adb en el telefono." -ForegroundColor DarkGray
            $r = ([string](Read-Host "   Ruta en el telefono (o 's' para shell)")).Trim()
            if ($r -in @('s', 'shell')) { Invoke-PaqueteScript -Nombre 'Start-AndroidPull.ps1' -Argumentos @('-Shell') }
            elseif ($r) {
                $a = @('-Remoto', $r)
                $d = ([string](Read-Host "   Carpeta del PC donde dejarlo [$(Get-AndroidCarpetaTraidos)]")).Trim().Trim('"')
                if ($d) { $a += @('-Local', $d) }
                Invoke-PaqueteScript -Nombre 'Start-AndroidPull.ps1' -Argumentos $a
            }
        }
        '16' {
            Write-Host "   La APK a firmar: normalmente la de release sin firmar (app\build\outputs\apk\release\...)." -ForegroundColor DarkGray
            Write-Host "   Se firma con la clave de PRUEBAS del paquete: vale para instalar o compartir, no para Play Store." -ForegroundColor DarkGray
            Write-Host "   Intro = la release sin firmar del ultimo proyecto." -ForegroundColor DarkGray
            $p = ([string](Read-Host "   Ruta de la APK")).Trim().Trim('"')
            Invoke-PaqueteScript -Nombre 'Start-AndroidSign.ps1' -Argumentos $(if ($p) { @('-Apk', $p) } else { @() })
        }
        '17' {
            # Lo que se puede hacer y como se lee sale de lib\android\Wifi.ps1, como en el kit.
            $ultima = Get-AndroidWifiUltima
            Write-Host "   Un movil de verdad sin cable: el PC y el movil en la misma red (si la Wi-Fi de la empresa no" -ForegroundColor DarkGray
            Write-Host "   deja, conecta el PC al punto de acceso del movil). Despues, las opciones lo usan como uno por USB." -ForegroundColor DarkGray
            foreach ($l in @(Get-AndroidWifiMenu -Ultima $ultima)) { Write-Host $l -ForegroundColor DarkGray }
            $el = ConvertFrom-AndroidWifiEleccion -Texto ([string](Read-Host "   Elige")) -Ultima $ultima
            if ($el.Error) { Write-Host "   $($el.Error)" -ForegroundColor Yellow }
            elseif ($el.Accion -ne 'emparejar') { Invoke-PaqueteScript -Nombre 'Start-AndroidWifi.ps1' -Argumentos @($el.Argumentos) }
            else {
                Write-Host "   En el movil: Opciones de desarrollador > Depuracion inalambrica > Vincular dispositivo con codigo." -ForegroundColor DarkGray
                $par = ([string](Read-Host "   IP y puerto que pone ahi (p. ej. 192.168.1.20:37099)")).Trim()
                $cod = ([string](Read-Host "   Codigo de 6 cifras")).Trim()
                $con = ([string](Read-Host "   Puerto de 'Direccion IP y puerto' (arriba en Depuracion inalambrica)")).Trim()
                if ($par -and $cod -and $con) { Invoke-PaqueteScript -Nombre 'Start-AndroidWifi.ps1' -Argumentos @('-Emparejar', $par, '-Codigo', $cod, '-Conectar', $con) }
            }
        }
        '18' {
            # Lo que se explica y como se lee sale de lib\android\Permisos.ps1, como en el kit.
            Write-Host "   El telefono tiene que estar abierto (o un movil). Para probar que hace la app cuando el usuario" -ForegroundColor DarkGray
            Write-Host "   dice que no. Intro = la app del ultimo proyecto que compilaste." -ForegroundColor DarkGray
            $p = ([string](Read-Host "   App (com.empresa.app)")).Trim()
            foreach ($l in @(Get-AndroidPermisosMenu)) { Write-Host $l -ForegroundColor DarkGray }
            $el = ConvertFrom-AndroidPermisosEleccion -Texto ([string](Read-Host "   Que hacer"))
            if ($el.Error) { Write-Host "   $($el.Error)" -ForegroundColor Yellow }
            else { Invoke-PaqueteScript -Nombre 'Start-AndroidPermissions.ps1' -Argumentos (@($(if ($p) { @('-Paquete', $p) })) + @($el.Argumentos)) }
        }
        '19' {
            Write-Host "   El telefono tiene que estar abierto (o un movil), con la app instalada. Mide cuanto tarda en" -ForegroundColor DarkGray
            Write-Host "   abrir (de media) y cuanta memoria usa, y lo compara con la vez anterior en ese telefono." -ForegroundColor DarkGray
            Write-Host "   Intro = la app del ultimo proyecto que compilaste." -ForegroundColor DarkGray
            $p = ([string](Read-Host "   App (com.empresa.app)")).Trim()
            $a = @(); if ($p) { $a += @('-Paquete', $p) }
            $n = ([string](Read-Host "   Cuantas veces abrirla [5]")).Trim()
            if ($n -match '^\d+$' -and [int]$n -ge 1 -and [int]$n -le 20) { $a += @('-Veces', $n) }
            $r = ([string](Read-Host "   Medir tambien la fluidez (usar la app 15 segundos)? [s/N]")).Trim()
            if ($r.ToLower().StartsWith('s')) { $a += '-Fluidez' }
            Invoke-PaqueteScript -Nombre 'Start-AndroidMeasure.ps1' -Argumentos $a
        }
        default { Write-Host "   '$op' no es una opcion." -ForegroundColor Yellow }
    }

    Write-Host ""
    Read-Host "   Pulsa Intro para volver al menu" | Out-Null
}
