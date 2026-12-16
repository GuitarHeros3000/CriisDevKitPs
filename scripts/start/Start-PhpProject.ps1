<#
.SYNOPSIS
    Start-PhpProject.ps1 - Prepara un proyecto PHP con Composer: instala sus
    dependencias, o empieza uno nuevo de un framework.
.DESCRIPTION
    Usa el Composer del kit (con su cache, su CA y, si hay, el proxy de la empresa,
    puestos al vuelo) sin tener que abrir antes el shell.

    Sin -Nuevo: 'composer install' en un proyecto que ya tiene composer.json.
    Con -Nuevo <framework>: 'composer create-project' del framework (laravel,
    symfony o slim) en la carpeta -Path.
.PARAMETER Path
    Con install, la carpeta del proyecto (por defecto la actual). Con -Nuevo, la
    carpeta NUEVA donde crear el proyecto.
.PARAMETER Nuevo
    Empieza un proyecto nuevo de ese framework: laravel, symfony o slim.
.PARAMETER Version
    Usa esa linea de PHP (ej: -Version 8.3). Sin ella, para instalar, la mas alta
    instalada que encaje con el composer.json del proyecto; con -Nuevo (aun no
    hay composer.json), la mas reciente.
.EXAMPLE
    .\Start-PhpProject.ps1
.EXAMPLE
    .\Start-PhpProject.ps1 -Path C:\proyectos\mi-api
.EXAMPLE
    .\Start-PhpProject.ps1 -Nuevo laravel -Path C:\proyectos\blog
#>
#Requires -Version 5.1

param(
    [string]$Path,
    [string]$Nuevo,
    [string]$Version
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-Host ""
Write-KitTitulo "Preparar un proyecto PHP (Composer)"
Write-Host ""

# --------------------------------------------------------------------------
# El PHP y su Composer
# --------------------------------------------------------------------------
# El proyecto, una sola vez (sin -Nuevo; con -Nuevo aun no existe). Para instalar
# sus dependencias, el PHP que pide su composer.json: con uno que no encaja,
# 'composer install' falla por los requisitos de plataforma. Un proyecto nuevo
# aun no tiene composer.json: el mas reciente.
$carpeta = $null
if ([string]::IsNullOrWhiteSpace($Nuevo)) { $carpeta = Resolve-PhpProyecto -Path $Path; if (-not $carpeta) { exit 1 } }
$sel = Select-KitPhp -Version $Version -Proyecto $carpeta
if (-not (Write-KitPhpSeleccion -Seleccion $sel)) { exit 1 }
$elegido = $sel.Php
$phpExe = Join-Path $elegido.FullName 'php.exe'
$phar   = Join-Path $elegido.FullName 'composer.phar'
if (-not (Test-Path -LiteralPath $phar)) {
    Write-Host "No esta Composer (composer.phar) en $($elegido.Name)." -ForegroundColor Red
    Write-Host "  Reinstala:  .\bin\setup\Setup-PhpEnv.bat" -ForegroundColor White
    Write-Host ""
    exit 1
}

# El mismo entorno que el shell del kit (ver Write-PhpShell): config y cache
# dentro del kit, la CA, y el proxy de la empresa si lo hay. Composer solo lee el
# proxy del entorno, asi que se le pone aqui al vuelo.
$ce = Get-ComposerEntorno -PhpPath $elegido.FullName -Proxy (Resolve-DownloadProxy -Uri ([Uri]"https://repo.packagist.org"))
foreach ($k in $ce.Keys) { Set-Item -LiteralPath "Env:\$k" -Value $ce[$k] }
# Las de los repositorios privados (98), en memoria.
$null = Use-ComposerCredenciales

# --------------------------------------------------------------------------
# Crear uno nuevo, o instalar las dependencias
# --------------------------------------------------------------------------
if (-not [string]::IsNullOrWhiteSpace($Nuevo)) {
    $pkg = Get-ComposerCreatePackage -Framework $Nuevo
    if (-not $pkg) {
        Write-Host "No conozco el framework '$Nuevo'. Los que puedo empezar: laravel, symfony, slim." -ForegroundColor Red
        Write-Host ""
        exit 1
    }
    if ([string]::IsNullOrWhiteSpace($Path)) { Write-Host "Di la carpeta nueva del proyecto:  -Nuevo $Nuevo -Path C:\ruta" -ForegroundColor Red; Write-Host ""; exit 1 }
    $destino = $Path.Trim().Trim('"')
    Write-Host "Creando un proyecto $Nuevo ($pkg) en:" -ForegroundColor Yellow
    Write-Host "  $destino" -ForegroundColor White
    Write-Host ""
    & $phpExe $phar 'create-project' $pkg $destino
    $rc = $LASTEXITCODE
}
else {
    if (-not (Test-Path -LiteralPath (Join-Path $carpeta 'composer.json'))) {
        Write-Host "No hay composer.json en:" -ForegroundColor Red
        Write-Host "  $carpeta"
        Write-Host ""
        Write-Host "Para empezar uno nuevo:  -Nuevo laravel|symfony|slim -Path <carpeta>" -ForegroundColor White
        Write-Host ""
        exit 1
    }
    # Un repositorio privado sin credenciales: Composer las pedira, y si le dices
    # que si a guardarlas, quedan EN CLARO en su auth.json.
    $sinCredenciales = @(Get-ComposerRepositoriosEstado -Proyecto $carpeta | Where-Object { -not $_.Credencial })
    if ($sinCredenciales.Count) {
        Write-Host "Repositorios privados sin credenciales guardadas: $(($sinCredenciales | ForEach-Object { $_.Servidor }) -join ', ')." -ForegroundColor Yellow
        Write-Host "  Composer te las pedira. Para no darlas cada vez, guardalas cifradas:  .\bin\env\Set-ComposerAuth.bat -Path `"$carpeta`"" -ForegroundColor Yellow
        Write-Host ""
    }
    Write-Host "Instalando las dependencias (composer install) en:" -ForegroundColor Yellow
    Write-Host "  $carpeta" -ForegroundColor White
    Write-Host ""
    & $phpExe $phar 'install' '--working-dir' $carpeta
    $rc = $LASTEXITCODE
}

Write-Host ""
if ($rc -eq 0) { Write-Log "Listo." "SUCCESS" }
else { Write-Log "Composer termino con error (codigo $rc). Arriba esta el detalle." "ERROR" }
# Si Composer pidio una clave y la guardo, esta en claro: que se sepa.
$enClaro = @(Get-ComposerAuthEnClaro)
if ($enClaro.Count) {
    Write-Log "Composer tiene credenciales EN CLARO en su auth.json ($(($enClaro | ForEach-Object { $_.Servidor }) -join ', ')): pasalas a cifradas con  .\bin\env\Set-ComposerAuth.bat -Importar" "WARN"
}
Write-Host ""
exit $rc
