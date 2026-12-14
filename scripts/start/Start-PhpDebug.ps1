<#
.SYNOPSIS
    Start-PhpDebug.ps1 - Deja listo depurar PHP paso a paso con Xdebug en VS Code.
.DESCRIPTION
    Baja la DLL de Xdebug que encaja con el PHP del kit (verificada por SHA-256),
    la activa en el php.ini en modo debug (puerto 9003) y escribe un
    .vscode\launch.json de "Listen for Xdebug" en el proyecto. Luego solo falta la
    extension "PHP Debug" en VS Code, poner breakpoints y darle a F5.
.PARAMETER Path
    La carpeta del proyecto donde dejar el .vscode\launch.json. Por defecto, la
    actual.
.PARAMETER Version
    Usa esa linea de PHP (ej: -Version 8.3). Sin ella, la mas alta instalada que
    encaje con el composer.json del proyecto (o la mas reciente si no pide nada).
.PARAMETER Apagar
    Cuando acabes de depurar: apaga Xdebug en el php.ini de ese PHP
    (xdebug.mode=off), sin quitarlo. En modo debug, cada php (el servidor,
    composer, artisan) intenta conectar con VS Code al arrancar y va mas lento.
    Volver a ejecutar esto sin -Apagar lo enciende otra vez.
.EXAMPLE
    .\Start-PhpDebug.ps1
.EXAMPLE
    .\Start-PhpDebug.ps1 -Path C:\proyectos\mi-api
.EXAMPLE
    .\Start-PhpDebug.ps1 -Apagar -Version 8.4
#>
#Requires -Version 5.1

param(
    [string]$Path,
    [string]$Version,
    [switch]$Apagar
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Depurar PHP con Xdebug en VS Code" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

# --------------------------------------------------------------------------
# El proyecto, su PHP y la build de ese PHP (linea, compilador, arquitectura)
# --------------------------------------------------------------------------
$carpeta = Resolve-PhpProyecto -Path $Path; if (-not $carpeta) { exit 1 }

# El PHP que pide el composer.json del proyecto: Xdebug tiene que ir en el MISMO
# PHP con el que el servidor (Start-PhpServer) sirve este proyecto.
$sel = Select-KitPhp -Version $Version -Proyecto $carpeta
if (-not (Write-KitPhpSeleccion -Seleccion $sel)) { exit 1 }
$elegido = $sel.Php

# --------------------------------------------------------------------------
# -Apagar: Xdebug sigue, pero sin hacer nada (y sin frenar cada php)
# --------------------------------------------------------------------------
if ($Apagar) {
    $ini = Join-Path $elegido.FullName 'php.ini'
    $texto = if (Test-Path -LiteralPath $ini) { [IO.File]::ReadAllText($ini) } else { '' }
    if (-not (Test-PhpXdebugEnIni -PhpPath $elegido.FullName)) { Write-Log "Este PHP no carga Xdebug en su php.ini: no hay nada que apagar." "SUCCESS"; exit 0 }
    $nuevo = Set-PhpXdebugModo -Texto $texto -Modo off
    if ($nuevo -eq $texto) {
        if ((Get-PhpXdebugModo -Texto $texto) -eq 'off') { Write-Log "Xdebug ya estaba apagado en $ini." "SUCCESS"; exit 0 }
        Write-Log "Xdebug no lo puso el kit en este php.ini (sin su bloque): apagalo a mano con xdebug.mode=off en $ini" "WARN"
        exit 1
    }
    [IO.File]::WriteAllText($ini, $nuevo, (New-Object System.Text.UTF8Encoding($false)))
    Write-Log "Xdebug apagado en $ini (xdebug.mode=off): sigue instalado. Para depurar otra vez, la 85." "SUCCESS"
    exit 0
}

# --------------------------------------------------------------------------
# La DLL de Xdebug (bajada y verificada por SHA-256), la misma que usa la
# cobertura de las pruebas (88)
# --------------------------------------------------------------------------
$dll = Install-PhpXdebugDll -PhpPath $elegido.FullName
if (-not $dll) { exit 1 }
Write-Log "Xdebug: $dll" "SUCCESS"

# --------------------------------------------------------------------------
# php.ini en modo debug
# --------------------------------------------------------------------------
$ini = Join-Path $elegido.FullName 'php.ini'
$texto = if (Test-Path -LiteralPath $ini) { [IO.File]::ReadAllText($ini) } else { '' }
$texto = Add-PhpXdebugConfig -Texto $texto -DllPath $dll
[IO.File]::WriteAllText($ini, $texto, (New-Object System.Text.UTF8Encoding($false)))
Write-Log "php.ini en modo debug (xdebug.mode=debug, puerto 9003)." "SUCCESS"

# --------------------------------------------------------------------------
# .vscode\launch.json en el proyecto
# --------------------------------------------------------------------------
$vscode = Join-Path $carpeta '.vscode'
New-Item -ItemType Directory -Path $vscode -Force | Out-Null
$launch = Join-Path $vscode 'launch.json'
if (Test-Path -LiteralPath $launch) {
    Write-Log "Ya hay un .vscode\launch.json; no se toca (revisa que tenga 'Listen for Xdebug' en el 9003)." "WARN"
}
else {
    [IO.File]::WriteAllText($launch, (Get-XdebugLaunchJson), (New-Object System.Text.UTF8Encoding($false)))
    Write-Log "Escrito: $launch" "SUCCESS"
}

# Depurar PHP necesita la extension "PHP Debug". Se instala sola en el VS Code que
# usas (el del equipo primero; el del kit solo si no hay otro), en vez de dejartelo
# a ti. Se elige una vez y se nombra, para que sepas en cual abrir el proyecto.
$editor = Get-VSCodeObjetivo
$ext = Install-VSCodeDebugExtensions -Ids @(Get-DebugExtensionsNecesarias -Php | ForEach-Object { $_.Id }) -Editor $editor

# El Modo restringido tambien desactiva la depuracion de PHP. En el portable del kit
# se quita; en tu VS Code se dice que carpeta confiar una vez (mas abajo).
if ($editor -and $editor.DelKit) {
    $prox = Resolve-DownloadProxy -Uri ([Uri]"https://marketplace.visualstudio.com")
    $dirProx = if ($prox) { (Split-ProxyCredential -Proxy $prox).Direccion } else { $null }
    Set-VSCodePortableDebugSettings -SettingsPath $editor.Settings -Proxy $dirProx | Out-Null
}
$pasoExt = "En VS Code, instala la extension 'PHP Debug' (de Xdebug)."
if ($ext.Editor) {
    foreach ($r in $ext.Resultados) {
        if ($r.Estado -eq 'ya')        { $pasoExt = "La extension 'PHP Debug' ya esta en $($ext.Editor)." }
        elseif ($r.Estado -eq 'instalada') { $pasoExt = "Extension 'PHP Debug' instalada en $($ext.Editor)." }
        elseif ($r.Estado -eq 'fallo') { $pasoExt = "No se pudo instalar 'PHP Debug' en $($ext.Editor): instalala a mano desde VS Code." }
    }
}

Write-Host ""
Write-Host "Ya casi:" -ForegroundColor Yellow
$dondeAbrir = if ($editor) { " en $($editor.Etiqueta)" } else { '' }
Write-Host "  1. $pasoExt" -ForegroundColor White
Write-Host "  2. Abre la carpeta del proyecto$dondeAbrir, pon un breakpoint y pulsa F5 ('Listen for Xdebug')." -ForegroundColor White
Write-Host "  3. Lanza tu PHP (p. ej. el servidor:  .\bin\start\Start-PhpServer.bat) y navega: el breakpoint parara." -ForegroundColor White
if ($editor -and -not $editor.DelKit) {
    Show-VSCodeTrustAdvice -Carpetas (Get-VSCodeCarpetasAConfiar -Proyecto $carpeta) | Out-Null
}
Write-Host ""
exit 0
