#Requires -Version 5.1
<#
.SYNOPSIS
    Start-AndroidLink.ps1 - Abre un enlace (deep link) o lanza un intent en el
    telefono, para probar que la app lo abre.
.DESCRIPTION
    Hace el "adb shell am start -W -a ... -d <enlace> <paquete>" de la
    documentacion de Android, sin tener que acordarse de el ni de como
    entrecomillarlo: un enlace con '&' o '?' llega entero.

    Dice que paso: que pantalla lo abrio y cuanto tardo, si la app ya estaba
    delante y le llego el intent, o si nadie lo abre (el <intent-filter> del
    AndroidManifest no encaja: scheme, host, path).

    Usa el telefono que ya este abierto (el emulador del kit) o, con -Usb, uno de
    verdad por cable. No arranca ni instala nada.
.PARAMETER Url
    El enlace: miapp://producto/42, https://www.empresa.com/oferta?id=7...
.PARAMETER Paquete
    La app que tiene que abrirlo (com.empresa.app). Por defecto, la del ultimo
    proyecto compilado: asi lo abre TU app y no el navegador.
.PARAMETER SinPaquete
    No decir que app: que Android elija, como cuando el usuario pulsa el enlace.
    Sirve para ver si tus App Links estan verificados (si no, sale el navegador
    o el selector).
.PARAMETER Accion
    La accion del intent. Por defecto android.intent.action.VIEW (la de abrir un
    enlace).
.PARAMETER Extras
    Datos de texto para el intent, como clave=valor (--es). Varios separados por
    comas.
.PARAMETER Path
    El proyecto del que sacar el paquete, si no es el ultimo.
.PARAMETER Usb
    Un telefono de verdad por USB aunque haya un emulador abierto. Sin
    ninguno abierto, el movil conectado se usa solo, sin -Usb.
.PARAMETER Serie
    Con -Usb y varios conectados, cual (su serie de "adb devices").
.EXAMPLE
    .\Start-AndroidLink.ps1 miapp://producto/42
.EXAMPLE
    .\Start-AndroidLink.ps1 "https://www.empresa.com/oferta?id=7&origen=correo"
.EXAMPLE
    .\Start-AndroidLink.ps1 -Accion com.empresa.app.SINCRONIZAR -Extras modo=total
#>

param(
    [Parameter(Position = 0)]
    [string]$Url,
    [string]$Paquete,
    [switch]$SinPaquete,
    [string]$Accion = 'android.intent.action.VIEW',
    [string[]]$Extras = @(),
    [string]$Path,
    [switch]$Usb,
    [string]$Serie
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Android.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Project.ps1")

Write-Log "========================================" "INFO"
Write-Log "  Abrir un enlace en la app" "INFO"
Write-Log "========================================" "INFO"

$porDefecto = ($Accion -eq 'android.intent.action.VIEW')
if ([string]::IsNullOrWhiteSpace($Url) -and $porDefecto) {
    Write-Log "Di que enlace abrir:  Start-AndroidLink.bat miapp://producto/42   (o -Accion <accion> para un intent sin enlace)" "ERROR"; exit 1
}

$adb = Join-Path $AndroidSdk 'platform-tools\adb.exe'
if (-not (Test-Path -LiteralPath $adb)) {
    Write-Log "No esta adb (platform-tools): instalalo con  .\bin\setup\Setup-AndroidEnv.bat" "ERROR"; exit 1
}
$e = Get-AndroidEnvironment -Sdk $AndroidSdk -Jdk (Get-KitJdkForAndroid)
foreach ($k in $e.Variables.Keys) { Set-Item -LiteralPath "Env:\$k" -Value $e.Variables[$k] }

# Que app: la que se diga, la del ultimo proyecto, o ninguna (-SinPaquete).
if ($SinPaquete) { $Paquete = $null }
elseif ([string]::IsNullOrWhiteSpace($Paquete)) {
    $Paquete = Get-AndroidPaqueteDelProyecto -Path $Path
    if (-not $Paquete) {
        Write-Log "No se sabe que app tiene que abrirlo (aun no hay una APK compilada): lo elige Android." "WARN"
        Write-Log "  Para decirlo:  -Paquete com.empresa.app" "WARN"
    }
}

$sel = Resolve-AndroidDeviceSerie -Adb $adb -Usb:$Usb -Serie $Serie
if (-not $sel.Serie) { Write-Log $sel.Motivo "ERROR"; exit 1 }
$serie = $sel.Serie

try { $args_ = @(Get-AndroidIntentArgs -Url $Url -Accion $Accion -Paquete $Paquete -Extras @($Extras)) }
catch { Write-Log "$($_.Exception.Message)  (los extras van como clave=valor)" "ERROR"; exit 1 }

$que = if ($Url) { $Url.Trim() } else { $Accion }
Write-Log "Abriendo $que en $serie$(if ($Paquete) { " con $Paquete" } else { ' (elige Android)' })..."
$r = Invoke-NativeCommand -FilePath $adb -Arguments (@('-s', $serie, 'shell') + $args_) -Quiet
$res = ConvertFrom-AmStartOutput -Salida ([string]$r.Output)

Write-Host ""
switch ($res.Estado) {
    'abierta' {
        Write-Log ("Abierto{0}{1}." -f $(if ($res.Actividad) { " en $($res.Actividad)" }), $(if ($null -ne $res.Ms) { " ($($res.Ms) ms)" })) "SUCCESS"
        Write-Host ""; exit 0
    }
    'entregada' {
        Write-Log "La app ya estaba delante: le llego el enlace sin abrir otra pantalla$(if ($res.Actividad) { " ($($res.Actividad))" })." "SUCCESS"
        Write-Log "  Lo recibe su onNewIntent (no onCreate); si no reacciona, es ahi donde mirar." "INFO"
        Write-Host ""; exit 0
    }
    'sin-app' {
        if ($Paquete) {
            Write-Log "$Paquete no tiene ninguna pantalla que abra ese enlace, o no esta instalada en este telefono." "ERROR"
            Write-Log "  Revisa el <intent-filter> del AndroidManifest: action VIEW, category DEFAULT y BROWSABLE, y el scheme/host/path del enlace." "WARN"
        }
        else { Write-Log "Ninguna app del telefono abre ese enlace." "ERROR" }
        Write-Host ""; exit 1
    }
    default {
        Write-Log "No se pudo abrir$(if ($res.Mensaje) { ": $($res.Mensaje)" })." "ERROR"
        $resto = ([string]$r.Output).Trim()
        if ($resto -and -not $res.Mensaje) { Write-Host "  $resto" -ForegroundColor DarkGray }
        Write-Host ""; exit 1
    }
}
