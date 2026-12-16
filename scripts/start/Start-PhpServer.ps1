<#
.SYNOPSIS
    Start-PhpServer.ps1 - Levanta el servidor web de desarrollo de PHP (php -S)
    sobre un proyecto.
.DESCRIPTION
    Usa el PHP del kit (con su php.ini: extensiones y CA) para servir un proyecto
    en el navegador, sin montar Apache ni Nginx. Si el proyecto tiene una carpeta
    'public' (Laravel, Symfony, Slim), sirve esa. Para con Ctrl+C.

    El servidor embebido de PHP es SOLO para desarrollo: atiende de uno en uno y
    no esta pensado para produccion.

    php -S no lee el .htaccess. Si el proyecto lo tiene, el kit hace lo que
    haria Apache con el (con su router, lib\php\servidor-router.php): lo que no
    es un archivo va a su index.php (con _url=/... si lo pide, como Phalcon), los
    archivos que no deja servir dan 404, y pone sus SetEnv y php_value. Nunca
    sirve nada que empiece por punto (.git, .env). Al arrancar dice que imita
    y que no.

    Pone tambien las variables de entorno del proyecto (opcion 97), que la app
    lee con getenv() o en $_SERVER.
.PARAMETER Path
    La carpeta del proyecto. Por defecto, la actual.
.PARAMETER Direccion
    La IP/host donde escuchar. Por defecto 127.0.0.1 (solo este equipo). Pon
    0.0.0.0 para que se vea desde otros equipos de la red.
.PARAMETER Puerto
    El puerto. Por defecto 8000. Si esta ocupado, usa el siguiente libre.
.PARAMETER Docroot
    Fuerza la carpeta que se sirve, en vez de deducirla (public o la raiz).
.PARAMETER Version
    Usa esa linea de PHP (ej: -Version 8.3). Sin ella, la mas alta instalada que
    encaje con el composer.json del proyecto (o la mas reciente si no pide nada).
.PARAMETER SinNavegador
    No abrir el navegador al arrancar (por defecto se abre en la URL del servidor).
.PARAMETER SinHtaccess
    No imitar el .htaccess del proyecto: php -S tal cual. Las variables del
    proyecto se ponen igual.
.EXAMPLE
    .\Start-PhpServer.ps1
.EXAMPLE
    .\Start-PhpServer.ps1 -Path C:\proyectos\mi-api -Puerto 8080
#>
#Requires -Version 5.1

param(
    [string]$Path,
    [string]$Direccion = '127.0.0.1',
    [int]$Puerto = 8000,
    [string]$Docroot,
    [string]$Version,
    [switch]$SinNavegador,
    [switch]$SinHtaccess
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-Host ""
Write-KitTitulo "Servidor web de desarrollo (php -S)"
Write-Host ""

# --------------------------------------------------------------------------
# El proyecto y el PHP
# --------------------------------------------------------------------------
$carpeta = Resolve-PhpProyecto -Path $Path; if (-not $carpeta) { exit 1 }

# El PHP que pide el composer.json del proyecto, o el mas reciente (Select-KitPhp).
$sel = Select-KitPhp -Version $Version -Proyecto $carpeta
if (-not (Write-KitPhpSeleccion -Seleccion $sel)) { exit 1 }
$elegido = $sel.Php
$phpExe = Join-Path $elegido.FullName 'php.exe'

# --------------------------------------------------------------------------
# Docroot y arranque
# --------------------------------------------------------------------------
$raiz = if ([string]::IsNullOrWhiteSpace($Docroot)) { Get-PhpServerDocroot -Proyecto $carpeta } else { $Docroot.Trim().Trim('"') }
if (-not (Test-Path -LiteralPath $raiz -PathType Container)) { Write-Host "No existe la carpeta que servir: $raiz" -ForegroundColor Red; Write-Host ""; exit 1 }
$raiz = (Resolve-Path -LiteralPath $raiz).ProviderPath

# Si el puerto pedido esta ocupado, buscar el siguiente libre en vez de fallar al
# arrancar (php -S da un "Failed to listen" poco claro).
if (Test-PuertoOcupado -Puerto $Puerto -Direccion $Direccion) {
    $libre = Get-PuertoLibre -Desde ($Puerto + 1)
    if (-not $libre) { Write-Host "El puerto $Puerto esta ocupado y no encontre otro libre cerca." -ForegroundColor Red; Write-Host ""; exit 1 }
    Write-Host "El puerto $Puerto esta ocupado; uso el $libre." -ForegroundColor Yellow
    $Puerto = $libre
}

$bind = "${Direccion}:$Puerto"
$urlHost = if ($Direccion -eq '0.0.0.0') { 'localhost' } else { $Direccion }
$url = "http://${urlHost}:$Puerto"

# --------------------------------------------------------------------------
# Lo que haria Apache: las variables del proyecto y su .htaccess
# --------------------------------------------------------------------------
# Las guardadas (97) mandan sobre las SetEnv del .htaccess, que son las de serie.
$variables = @(Use-PhpVariablesDelProyecto -Proyecto $carpeta)
$ht = if ($SinHtaccess) { $null } else { Get-PhpHtaccess -Docroot $raiz }
$argsPhp = @()
if ($ht) {
    foreach ($k in @($ht.Variables.Keys)) {
        if ($variables -contains $k) { continue }
        [Environment]::SetEnvironmentVariable($k, $ht.Variables[$k], 'Process')
        $variables += $k
    }
    foreach ($k in @($ht.Ini.Keys)) { $argsPhp += @('-d', "$k=$($ht.Ini[$k])") }
}
$argsPhp += @('-S', $bind, '-t', $raiz)
$plan = Get-PhpServidorPlan -Htaccess $ht -Variables $variables
if ($plan) {
    $env:CRIISDEVKIT_SERVIDOR = ConvertTo-Json -InputObject $plan -Compress -Depth 5
    $argsPhp += $PhpServidorRouter
}

Write-Host "PHP      : $($elegido.Name)" -ForegroundColor Gray
Write-Host "Sirviendo: $raiz" -ForegroundColor Gray
if ($raiz -ne $carpeta) { Write-Host "           (la subcarpeta public del proyecto)" -ForegroundColor DarkGray }
if ($ht) {
    Write-Host ".htaccess: php -S no lo lee; el kit hace lo que haria Apache:" -ForegroundColor Gray
    foreach ($l in @(Get-PhpHtaccessResumen -Htaccess $ht)) { Write-Host "           - $l" -ForegroundColor DarkGray }
}
elseif ($SinHtaccess -and (Test-Path -LiteralPath (Join-Path $raiz '.htaccess'))) {
    Write-Host ".htaccess: sin imitar (-SinHtaccess): php -S tal cual." -ForegroundColor Yellow
}
Write-Host ""
Write-Host "Abre en el navegador:" -ForegroundColor Yellow
Write-Host "  $url" -ForegroundColor White
if ($Direccion -eq '0.0.0.0') { Write-Host "  (y desde otros equipos de la red, con la IP de este)" -ForegroundColor DarkGray }
Write-Host ""
Write-Host "Para el servidor con Ctrl+C." -ForegroundColor Gray
Write-Host ""

# Abrir el navegador solo, salvo -SinNavegador. Se lanza ANTES del php -S (que
# bloquea); el navegador reintenta si llega antes de que el servidor escuche.
if (-not $SinNavegador) {
    try { Start-Process $url | Out-Null } catch { }
}

# En primer plano: php se queda sirviendo hasta Ctrl+C. Usa el php.ini de al lado
# de php.exe, que es el que preparo el kit (extensiones y CA); los php_value del
# .htaccess van con -d, solo para este servidor. La ventana se titula con el
# puerto y el proyecto: con varios a la vez (Start-PhpServicios) se distinguen.
$tituloAntes = try { $Host.UI.RawUI.WindowTitle } catch { $null }
try { $Host.UI.RawUI.WindowTitle = "php -S :$Puerto  $(Split-Path -Leaf $carpeta)" } catch { }
& $phpExe @argsPhp
$rc = $LASTEXITCODE
if ($tituloAntes) { try { $Host.UI.RawUI.WindowTitle = $tituloAntes } catch { } }
exit $rc
