<#
.SYNOPSIS
    Start-PhpScript.ps1 - Los scripts del composer.json de un proyecto PHP: los
    ensena y lanza el que se diga (composer run-script) con el PHP del proyecto.
.DESCRIPTION
    Sin nombre, ensena los scripts del composer.json con lo que hace cada uno
    (su descripcion, si la tiene) y, aparte, los que Composer lanza solo.

    Con un nombre, lo lanza con el Composer del kit y el PHP que encaja con el
    composer.json, desde la carpeta del proyecto y con el entorno del kit (su
    cache de Composer, la CA y el proxy de la empresa). Lo que vaya detras del
    nombre, se le pasa al script. Sin el limite de 5 minutos de Composer, para
    los que arrancan un servidor o se quedan vigilando cambios (Ctrl+C para
    parar). Sale con el codigo del script.

    Opciones del kit, solo AL PRINCIPIO y con su nombre entero:
      -Path <carpeta>    el proyecto (por defecto, la carpeta actual)
      -Version <linea>   la linea de PHP (p. ej. 8.3), si no la que encaje
    Para pasar algo que se llame igual, ponlo detras de --.
.EXAMPLE
    .\Start-PhpScript.ps1
.EXAMPLE
    .\Start-PhpScript.ps1 test
.EXAMPLE
    .\Start-PhpScript.ps1 -Path C:\proyectos\tienda test --filter=Factura
#>
#Requires -Version 5.1

# Sin param() a proposito, como Start-PhpConsole: PowerShell acepta abreviaturas y
# se quedaria un -v del script como -Version.

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

$op = Split-PhpConsolaArgs -Argumentos @($args)
if ($op.Error) { Write-Host $op.Error -ForegroundColor Red; exit 1 }

$carpeta = Resolve-PhpProyecto -Path $op.Path; if (-not $carpeta) { exit 1 }
$cj = Join-Path $carpeta 'composer.json'
if (-not (Test-Path -LiteralPath $cj)) { Write-Host "No hay composer.json en: $carpeta" -ForegroundColor Red; exit 1 }

$scripts = @(Get-ComposerScripts -Json ([IO.File]::ReadAllText($cj)))
$nombre = @($op.Resto)[0]
$resto = @($op.Resto | Select-Object -Skip 1)

function Write-Lista {
    $propios = @($scripts | Where-Object { -not $_.Evento })
    $eventos = @($scripts | Where-Object { $_.Evento })
    $ancho = [Math]::Max(10, @($scripts | ForEach-Object { $_.Nombre.Length } | Measure-Object -Maximum).Maximum)
    $corta = { param($t) if ($t.Length -gt 90) { $t.Substring(0, 87) + '...' } else { $t } }
    Write-Host ""
    Write-Host "  Scripts del composer.json  ($carpeta)" -ForegroundColor Cyan
    Write-Host ""
    if ($propios.Count) { foreach ($s in $propios) { Write-Host ("    {0}  {1}" -f $s.Nombre.PadRight($ancho), (& $corta $s.Descripcion)) } }
    else { Write-Host "    (ninguno propio)" -ForegroundColor DarkGray }
    if ($eventos.Count) {
        Write-Host ""
        Write-Host "  Los que Composer lanza solo (al instalar, actualizar...):" -ForegroundColor DarkGray
        foreach ($s in $eventos) { Write-Host ("    {0}  {1}" -f $s.Nombre.PadRight($ancho), (& $corta $s.Descripcion)) -ForegroundColor DarkGray }
    }
    Write-Host ""
    $ej = if ($propios.Count) { $propios[0].Nombre } else { 'nombre' }
    Write-Host "  Para lanzar uno:  Start-PhpScript.bat $ej   (lo que pongas detras, se le pasa)" -ForegroundColor Gray
    Write-Host ""
}

if (-not $scripts.Count) { Write-Host "El composer.json de $carpeta no tiene scripts." -ForegroundColor Yellow; exit 0 }
if (-not $nombre) { Write-Lista; exit 0 }
# -ceq: para Composer, "Test" y "test" son scripts distintos.
if (-not @($scripts | Where-Object { $_.Nombre -ceq $nombre }).Count) {
    Write-Host "No hay ningun script '$nombre' en el composer.json." -ForegroundColor Red
    Write-Lista; exit 1
}
if (-not (Test-Path -LiteralPath (Join-Path $carpeta 'vendor'))) {
    Write-Host "Ojo: no hay vendor\ (composer install, opcion 82); si el script usa algo de las dependencias, fallara." -ForegroundColor Yellow
}

# El PHP que pide el proyecto, su Composer, y el entorno del kit.
$sel = Select-KitPhp -Version $op.Version -Proyecto $carpeta
if (-not (Write-KitPhpSeleccion -Seleccion $sel)) { exit 1 }
$phpExe = Join-Path $sel.Php.FullName 'php.exe'
$phar = Join-Path $sel.Php.FullName 'composer.phar'
if (-not (Test-Path -LiteralPath $phar)) { Write-Host "No esta Composer (composer.phar) en $($sel.Php.Name). Reinstala:  .\bin\setup\Setup-PhpEnv.bat" -ForegroundColor Red; exit 1 }
$ce = Get-ComposerEntorno -PhpPath $sel.Php.FullName -Proxy (Resolve-DownloadProxy -Uri ([Uri]"https://repo.packagist.org"))
foreach ($k in $ce.Keys) { Set-Item -LiteralPath "Env:\$k" -Value $ce[$k] }
# Las de los repositorios privados de Composer (98), en memoria.
$null = Use-ComposerCredenciales
# Las que la app lee con getenv() (su config, sus claves), guardadas con la 97.
$null = Use-PhpVariablesDelProyecto -Proyecto $carpeta
# Uno que llama a npm o npx (el "dev" de Laravel lanza "npm run dev"): la Node del kit.
$null = Add-KitNodeAlPath -Proyecto $carpeta
# Un script que llama a "php" a secas (no "@php") usa el del PATH: que sea este.
$env:Path = $sel.Php.FullName + ';' + $env:Path

$verArgs = @($resto | ForEach-Object { if ("$_" -match '\s') { "`"$_`"" } else { "$_" } }) -join ' '
Write-Host "> composer run-script $nombre$(if ($resto.Count) { " -- $verArgs" })   (PHP $(Get-PhpFullVersion -Php $sel.Php), en $carpeta)" -ForegroundColor Cyan
Write-Host ""
# Tal cual, sin capturar nada: que pueda preguntar, colorear y pararse con Ctrl+C.
& $phpExe @(Get-ComposerScriptArgs -Phar $phar -Carpeta $carpeta -Nombre $nombre -Argumentos $resto)
exit $LASTEXITCODE
