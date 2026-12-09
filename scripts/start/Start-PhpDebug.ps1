#Requires -Version 5.1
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
    Usa esa linea de PHP (ej: -Version 8.3) en vez de la mas reciente instalada.
.EXAMPLE
    .\Start-PhpDebug.ps1
.EXAMPLE
    .\Start-PhpDebug.ps1 -Path C:\proyectos\mi-api
#>

param(
    [string]$Path,
    [string]$Version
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
# PHP y su build (linea, compilador, arquitectura)
# --------------------------------------------------------------------------
$phps = @(Get-InstalledPhp | Sort-Object { try { [version]($_.Name -replace 'php-', '') } catch { [version]'0.0' } } -Descending)
if ($phps.Count -eq 0) {
    Write-Host "No hay PHP instalado." -ForegroundColor Red
    Write-Host "  Instalalo:  .\bin\setup\Setup-PhpEnv.bat" -ForegroundColor White
    Write-Host ""
    exit 1
}
$elegido = $phps[0]
if (-not [string]::IsNullOrWhiteSpace($Version)) {
    $m = @($phps | Where-Object { ($_.Name -replace 'php-', '') -eq $Version })
    if (-not $m.Count) { Write-Host "PHP $Version no esta instalado." -ForegroundColor Red; Write-Host ""; exit 1 }
    $elegido = $m[0]
}

$origen = ''
$marcador = Join-Path $elegido.FullName '.criisdevkit-origen'
if (Test-Path -LiteralPath $marcador) { $origen = (Get-Content -LiteralPath $marcador -Raw) }
$build = Get-PhpBuildTokens -Origen $origen
if (-not $build) {
    Write-Log "No se pudo saber de que build es $($elegido.Name) (falta o no se lee el marcador de origen)." "ERROR"
    Write-Log "  Reinstala PHP para que lo deje:  .\bin\setup\Setup-PhpEnv.bat -Force" "WARN"
    exit 1
}
Write-Log "PHP $($build.PhpLine) ($($build.Compiler), $($build.Arch), $(if ($build.ThreadSafe) { 'TS' } else { 'NTS' }))"

# --------------------------------------------------------------------------
# La DLL de Xdebug (bajada y verificada por SHA-256)
# --------------------------------------------------------------------------
$extDir = Join-Path $elegido.FullName 'ext'
$dll = Join-Path $extDir 'php_xdebug.dll'
if (-not (Test-Path -LiteralPath $dll)) {
    Write-Log "Buscando la Xdebug que encaja con este PHP..."
    $html = Get-WebText -Uri $XdebugDownloadPage -Quiet
    if (-not $html) { Write-Log "No se pudo abrir $XdebugDownloadPage (red/proxy)." "ERROR"; exit 1 }
    $info = Get-XdebugDllFromPage -Html $html -PhpLine $build.PhpLine -Compiler $build.Compiler -Arch $build.Arch -ThreadSafe:$build.ThreadSafe
    if (-not $info) {
        Write-Log "Xdebug no publica una DLL para esta build (PHP $($build.PhpLine) $($build.Compiler) $($build.Arch))." "ERROR"
        Write-Log "  Mira el asistente:  https://xdebug.org/wizard" "WARN"
        exit 1
    }
    if (-not $info.Sha256) {
        Write-Log "Encontre $($info.FileName) pero no su SHA-256 en la pagina; no se baja sin poder verificarlo." "ERROR"
        exit 1
    }
    Write-Log "  $($info.FileName)"
    if (-not (Invoke-Download -Uri ($XdebugFilesBase + $info.FileName) -OutFile $dll -Sha256 $info.Sha256 -Description "Xdebug ($($info.FileName))")) {
        Write-Log "No se pudo bajar la DLL de Xdebug." "ERROR"; exit 1
    }
    Write-Log "Xdebug instalado en $dll (SHA-256 comprobado)." "SUCCESS"
}
else {
    Write-Log "Xdebug ya estaba en $dll." "SUCCESS"
}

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
$carpeta = if ([string]::IsNullOrWhiteSpace($Path)) { (Get-Location).Path } else { $Path.Trim().Trim('"') }
if (-not (Test-Path -LiteralPath $carpeta -PathType Container)) { Write-Log "No existe la carpeta del proyecto: $carpeta" "ERROR"; exit 1 }
$carpeta = (Resolve-Path -LiteralPath $carpeta).ProviderPath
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
