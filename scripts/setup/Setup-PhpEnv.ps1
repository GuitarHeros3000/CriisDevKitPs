#Requires -Version 5.1
<#
.SYNOPSIS
    Setup-PhpEnv.ps1 - PHP portable y Composer, sin permisos de administrador.
.DESCRIPTION
    Instala PHP para Windows (NTS, 64 bits) del indice oficial de windows.php.net,
    verificando el SHA-256 que ese indice publica, en una carpeta 'Php' junto a la
    raiz del kit (una por linea: php-8.4). Le prepara un php.ini con las extensiones
    que Composer necesita (openssl, curl, mbstring, zip, fileinfo) y baja Composer
    de getcomposer.org, tambien verificado.

    Para que el HTTPS funcione dentro y fuera de la red del trabajo, baja el bundle
    de CA raiz de curl.se (verificado) y le anade la CA de la empresa si el kit la
    tiene guardada; php.ini apunta ahi con openssl.cafile y curl.cainfo, y Composer
    la usa con COMPOSER_CAFILE.
.PARAMETER PhpVersion
    La linea de PHP (8.4, 8.3...). Por defecto la que fija el kit. Se resuelve a su
    ultimo parche por el indice.
.PARAMETER Force
    Reinstala aunque ya este esa linea (borra la carpeta: se pierde lo que hubiera).
.PARAMETER WhatIf
    Dice que haria, sin tocar nada (resuelve la version por red, solo lectura).
.PARAMETER Quitar
    Quita PHP (la carpeta Php) y sus rutas del PATH.
.PARAMETER SinResumen
    Sin el resumen final (para cuando lo llama otro script).
.EXAMPLE
    .\Setup-PhpEnv.ps1
.EXAMPLE
    .\Setup-PhpEnv.ps1 -PhpVersion 8.3
#>

param(
    [string]$PhpVersion,
    [switch]$Force,
    [switch]$WhatIf,
    [switch]$Quitar,
    [switch]$SinResumen
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
# PHP y Composer (ver su cabecera: no los carga Common).
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

$ShaMarker    = ".criisdevkit-sha256"
$OrigenMarker = ".criisdevkit-origen"
# $PhpExtensiones (las que activa el php.ini) viene de lib\php\Base.ps1: la misma lista
# que comprueba el Doctor.

Write-Log "========================================" "INFO"
Write-Log "  PHP y Composer, sin admin" "INFO"
Write-Log "========================================" "INFO"
Write-Log ""

# --------------------------------------------------------------------------
# -Quitar
# --------------------------------------------------------------------------
if ($Quitar) {
    if (-not (Test-Path -LiteralPath $PhpRoot)) { Write-Log "No hay nada que quitar: $PhpRoot no existe." "SUCCESS"; exit 0 }
    Write-Host "Se va a quitar:" -ForegroundColor Yellow
    Write-Host "  $PhpRoot  (PHP y Composer)"
    Write-Host "  sus rutas del PATH de usuario"
    Write-Host ""
    if (-not $Force) {
        if ((Read-Host "Confirmas? (escribe SI)") -ne 'SI') { Write-Host "Cancelado." -ForegroundColor Yellow; exit 0 }
    }
    Remove-UserPathEntry -UnderFolder $PhpRoot | Out-Null
    try { Remove-Item -LiteralPath $PhpRoot -Recurse -Force -ErrorAction Stop; Write-Log "Borrado: $PhpRoot" "SUCCESS" }
    catch { Write-Log "No se pudo borrar entero: cierra lo que lo use (una consola ahi) y repite." "ERROR"; exit 1 }
    exit 0
}

$linea = if ($PhpVersion) { $PhpVersion } else { $PhpLineaPorDefecto }
Write-Log "Buscando PHP $linea..."
$rel = Get-PhpRelease -Linea $linea
if (-not $rel) { exit 1 }
Write-Log "  Elegido: PHP $($rel.Version)" "SUCCESS"

$carpeta = "php-$linea"
$destino = Join-Path $PhpRoot $carpeta
$phpExe  = Join-Path $destino 'php.exe'

if ($WhatIf) {
    Write-Host ""
    Write-Host "Se va a instalar:" -ForegroundColor Yellow
    Write-Host ("  [version]  PHP {0} (NTS x64) + Composer (ultimo estable)" -f $rel.Version)
    Write-Host ("  [descarga] {0}" -f $rel.Url) -ForegroundColor DarkGray
    Write-Host ("  [sha-256]  {0}" -f $rel.Sha256) -ForegroundColor DarkGray
    Write-Host ("  [carpeta]  {0}" -f $destino)
    if ((Test-Path $phpExe) -and -not $Force) { Write-Host "             ya hay un PHP $linea; sin -Force no se tocaria" -ForegroundColor Yellow }
    Write-Host ("  [CA]       openssl.cafile y curl.cainfo -> extras\ssl\cacert.pem (+ CA de la empresa si la hay)")
    Write-Host ("  [shell]    php$($linea -replace '\.', '')-shell.bat")
    Write-Host ""
    Write-Host "-WhatIf: no se ha tocado nada." -ForegroundColor Cyan
    exit 0
}

# --------------------------------------------------------------------------
# PHP
# --------------------------------------------------------------------------
if (Test-Path -LiteralPath $phpExe) {
    $v = (Invoke-NativeCommand -FilePath $phpExe -Arguments @('-r', 'echo PHP_VERSION;') -Quiet).Output.Trim()
    if ($Force) {
        Write-Log "-Force: se reinstala $carpeta desde cero (habia $v)." "WARN"
        Remove-Item -LiteralPath $destino -Recurse -Force
    }
    elseif ($v -eq $rel.Version) { Write-Log "PHP $v ya esta instalado y al dia." "SUCCESS" }
    else {
        Write-Log "Ya hay PHP $v en $carpeta (disponible: $($rel.Version))." "WARN"
        Write-Log "  Para actualizarlo:  .\bin\setup\Setup-PhpEnv.bat -PhpVersion $linea -Force" "WARN"
    }
}

if (-not (Test-Path -LiteralPath $phpExe)) {
    New-Item -ItemType Directory -Path $PhpRoot -Force | Out-Null
    $zip = Join-Path $PhpRoot $rel.FileName
    Write-Log "Descargando PHP $($rel.Version)..."
    if (-not (Invoke-Download -Uri $rel.Url -OutFile $zip -Sha256 $rel.Sha256 -Description "PHP $($rel.Version) (windows.php.net)")) { exit 1 }
    Write-Log "Extrayendo..."
    try { Expand-ZipArchive -Path $zip -Destino $destino }
    catch { Write-Log "No se pudo extraer: $($_.Exception.Message)" "ERROR"; exit 1 }
    finally { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue }
    if (-not (Test-Path -LiteralPath $phpExe)) { Write-Log "Tras extraer no hay php.exe en $destino." "ERROR"; exit 1 }
    Set-Content -LiteralPath (Join-Path $destino $ShaMarker) -Value $rel.Sha256 -Encoding ASCII
    Set-Content -LiteralPath (Join-Path $destino $OrigenMarker) -Value "windows.php.net $($rel.FileName)" -Encoding ASCII
    Write-Log "PHP instalado en $destino (SHA-256 comprobado)." "SUCCESS"
}

# --------------------------------------------------------------------------
# El bundle de CA (raices publicas + la de la empresa)
# --------------------------------------------------------------------------
$cafile = Get-PhpCafile -PhpPath $destino
New-Item -ItemType Directory -Path (Split-Path -Parent $cafile) -Force | Out-Null
if (-not (Test-Path -LiteralPath $cafile) -or $Force) {
    # Si el kit guarda un cacert.pem reciente, se reutiliza en vez de bajarlo otra
    # vez. Con -Force se baja fresco (es lo que pide -Force) y se renueva la cache.
    $deCache = (-not $Force) -and (Get-CacertFromCache -Destino $cafile -MaxDias $CacertCacheMaxDias)
    if ($deCache) {
        Write-Log "Bundle de certificados (cacert.pem): reutilizado de la cache del kit (reciente)." "SUCCESS"
    }
    else {
        Write-Log "Bajando el bundle de certificados (cacert.pem)..."
        # El .sha256 es texto plano "<hash>  cacert.pem": se lee con el mismo lector
        # que los SHASUMS de Node.
        $shaCacert = Get-Sha256FromShasums -Uri $CacertShaUrl -FileName 'cacert.pem'
        if (Invoke-Download -Uri $CacertUrl -OutFile $cafile -Sha256 $shaCacert -Description "cacert.pem (curl.se)") {
            Save-CacertToCache -Origen $cafile | Out-Null
        }
        # Si la red falla pero hay una copia en cache -aunque no sea tan reciente-,
        # se usa: mejor un bundle de hace semanas que dejar a PHP sin CA.
        elseif (Get-CacertFromCache -Destino $cafile -MaxDias 3650) {
            Write-Log "No se pudo bajar; se usa el cacert.pem de la cache del kit." "WARN"
        }
        else {
            Write-Log "No se pudo bajar el bundle de CA; el HTTPS de PHP/Composer podria fallar." "WARN"
        }
    }
}
if (Test-Path -LiteralPath $CorpCaPem) {
    if (Set-PhpCorpCa -PhpPath $destino) { Write-Log "CA de la empresa anadida al bundle de PHP." "SUCCESS" }
}

# --------------------------------------------------------------------------
# php.ini
# --------------------------------------------------------------------------
$iniDestino = Join-Path $destino 'php.ini'
$iniBase = Join-Path $destino 'php.ini-production'
if (-not (Test-Path -LiteralPath $iniDestino)) {
    $texto = if (Test-Path -LiteralPath $iniBase) { [IO.File]::ReadAllText($iniBase) } else { '' }
    $texto = Set-PhpIniDirective -Texto $texto -Clave 'extension_dir' -Valor ('"' + (Join-Path $destino 'ext') + '"')
    $texto = Set-PhpIniDirective -Texto $texto -Clave 'openssl.cafile' -Valor ('"' + $cafile + '"')
    $texto = Set-PhpIniDirective -Texto $texto -Clave 'curl.cainfo' -Valor ('"' + $cafile + '"')
    [IO.File]::WriteAllText($iniDestino, $texto, (New-Object System.Text.UTF8Encoding($false)))
    [void](Update-PhpIniExtensiones -PhpPath $destino)
    Write-Log "php.ini preparado (extensiones, las de las bases de datos y CA)." "SUCCESS"
}
else {
    # Uno de antes: se le ponen las extensiones que el kit activa ahora y no tenia
    # (las de las bases de datos llegaron despues). Lo demas no se toca.
    $puestas = @(Update-PhpIniExtensiones -PhpPath $destino)
    if ($puestas.Count) { Write-Log "php.ini: activadas $($puestas -join ', ')." "SUCCESS" }
}

# --------------------------------------------------------------------------
# Composer
# --------------------------------------------------------------------------
$phar = Join-Path $destino 'composer.phar'
if (-not (Test-Path -LiteralPath $phar) -or $Force) {
    Write-Log "Buscando Composer..."
    $comp = Get-ComposerRelease
    if ($comp) {
        Write-Log "  Composer $($comp.Version); descargando..."
        if (Invoke-Download -Uri $comp.Url -OutFile $phar -Sha256 $comp.Sha256 -Description "Composer $($comp.Version)") {
            $bat = @(
                "@echo off",
                "`"%~dp0php.exe`" `"%~dp0composer.phar`" %*"
            ) -join "`n"
            Set-Content -LiteralPath (Join-Path $destino 'composer.bat') -Value $bat -Encoding ASCII
            Write-Log "Composer $($comp.Version) instalado." "SUCCESS"
        }
        else { Write-Log "No se pudo bajar Composer (PHP queda igualmente instalado)." "WARN" }
    }
    else { Write-Log "No se pudo resolver Composer (PHP queda igualmente instalado)." "WARN" }
}

# --------------------------------------------------------------------------
# PATH, shell, CA/proxy del resto
# --------------------------------------------------------------------------
Show-PathConflicts -Root $PhpRoot -Keep $destino -Label "PHP"
Add-UserPathEntry -Path @($destino)
$shell = Write-PhpShell -PhpPath $destino -Version $linea
Write-Log "Shell creado: $shell" "SUCCESS"
foreach ($l in @(Sync-CorpNet)) { Write-Log $l "SUCCESS" }

if ($SinResumen) { exit 0 }

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  PHP LISTO" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Consola con PHP y Composer, con doble clic:" -ForegroundColor Yellow
Write-Host "  $shell" -ForegroundColor White
Write-Host "  php --version        /  composer --version" -ForegroundColor White
Write-Host ""
exit 0
