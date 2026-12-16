<#
.SYNOPSIS
    Start-PhpConsole.ps1 - La consola del framework de un proyecto PHP (php
    artisan de Laravel, php bin/console de Symfony...) con el PHP que pide el
    proyecto.
.DESCRIPTION
    Encuentra la consola del framework (artisan, bin\console, spark, bin\cake.php
    o yii) y la ejecuta desde la carpeta del proyecto con el PHP del kit que
    encaja con su composer.json. Es como escribir "php artisan ..." en el shell de
    PHP, pero sin tener que ir a la carpeta ni elegir la version de PHP.

    Todo lo que se le pase va tal cual al framework. Sin nada, el framework
    ensena la lista de sus comandos. Es interactivo como siempre: preguntas,
    tinker, serve (Ctrl+C para parar).

    Opciones del kit, solo AL PRINCIPIO y con su nombre entero:
      -Path <carpeta>    el proyecto (por defecto, la carpeta actual)
      -Version <linea>   la linea de PHP (p. ej. 8.3), si no la que encaje
      -ConProxy          pasa a la app el proxy de la empresa (HTTP_PROXY y
                         HTTPS_PROXY, con NO_PROXY para localhost), para los
                         comandos que salen a internet
    Para pasarle al framework algo que se llame igual, ponlo detras de --.
.EXAMPLE
    .\Start-PhpConsole.ps1
.EXAMPLE
    .\Start-PhpConsole.ps1 migrate --seed
.EXAMPLE
    .\Start-PhpConsole.ps1 -Path C:\proyectos\tienda make:controller FacturaController
#>
#Requires -Version 5.1

# Sin param() a proposito: PowerShell acepta abreviaturas y se quedaria el -v del
# framework como -Version. Las opciones del kit las lee Split-PhpConsolaArgs.

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

$op = Split-PhpConsolaArgs -Argumentos @($args)
if ($op.Error) { Write-Host $op.Error -ForegroundColor Red; exit 1 }

$carpeta = Resolve-PhpProyecto -Path $op.Path; if (-not $carpeta) { exit 1 }

$fw = Get-PhpConsolaFramework -Proyecto $carpeta
if (-not $fw) {
    Write-Host "En $carpeta no hay consola de un framework: ni artisan (Laravel), ni bin\console (Symfony), ni spark, bin\cake.php o yii." -ForegroundColor Red
    Write-Host "Para un script suelto, el shell de PHP (opcion 81):  php mi-script.php" -ForegroundColor White
    exit 1
}
if (-not (Test-Path -LiteralPath (Join-Path $carpeta 'vendor\autoload.php'))) {
    Write-Host "$($fw.Framework) no arranca sin sus dependencias (falta vendor\). Preparalas antes: opcion 82, o" -ForegroundColor Red
    Write-Host "  .\bin\start\Start-PhpProject.bat -Path `"$carpeta`"" -ForegroundColor White
    exit 1
}
if ($fw.Framework -eq 'Laravel' -and -not (Test-Path -LiteralPath (Join-Path $carpeta '.env')) -and (Test-Path -LiteralPath (Join-Path $carpeta '.env.example'))) {
    Write-Host "Laravel no tiene su .env: copia .env.example como .env y genera la clave con  Start-PhpConsole.bat key:generate" -ForegroundColor Yellow
}

$sel = Select-KitPhp -Version $op.Version -Proyecto $carpeta
if (-not (Write-KitPhpSeleccion -Seleccion $sel)) { exit 1 }
$phpExe = Join-Path $sel.Php.FullName 'php.exe'

$proxy = $null
if ($op.ConProxy) { $proxy = Resolve-DownloadProxy -Uri ([Uri]"https://repo.packagist.org") }
$entorno = Get-PhpConsolaEntorno -ConProxy:$op.ConProxy -Proxy $proxy
if ($op.ConProxy -and -not $entorno.Count) { Write-Host "No hay proxy de la empresa configurado: la app sale a internet directa." -ForegroundColor DarkGray }
foreach ($k in $entorno.Keys) { Set-Item -LiteralPath "Env:\$k" -Value $entorno[$k] }
# Las que la app lee con getenv() (su config, sus claves), guardadas con la 97.
$null = Use-PhpVariablesDelProyecto -Proyecto $carpeta
# Comandos del framework que lanzan npm (los instaladores de Breeze o Jetstream, p. ej.).
$null = Add-KitNodeAlPath -Proyecto $carpeta

$linea = (@('php', ($fw.Script -replace '\\', '/')) + @($op.Resto | ForEach-Object { if ("$_" -match '\s') { "`"$_`"" } else { "$_" } })) -join ' '
Write-Host "$($fw.Framework) en $carpeta  (PHP $(Get-PhpFullVersion -Php $sel.Php))" -ForegroundColor DarkGray
Write-Host "> $linea" -ForegroundColor Cyan
Write-Host ""

# Tal cual, sin capturar nada: que pueda preguntar, colorear y pararse con Ctrl+C.
Push-Location -LiteralPath $carpeta
try {
    & $phpExe $fw.Script @($op.Resto)
    $codigo = $LASTEXITCODE
}
finally { Pop-Location }
exit $codigo
