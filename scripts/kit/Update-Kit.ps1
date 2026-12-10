#Requires -Version 5.1
<#
.SYNOPSIS
    Update-Kit.ps1 - Actualiza el propio kit a la ultima version publicada.
.DESCRIPTION
    Baja la ultima release de GitHub, comprueba su SHA-256 y pone sus
    archivos en su sitio. Antes guarda lo que va a cambiar, para poder volver
    atras con -Revertir.

    Las carpetas del kit (bin, scripts, lib, tests, docs) quedan exactamente
    como en la version nueva. En la raiz solo se escribe lo que trae la
    version nueva: sources.json, los bundles de Export-Env y lo demas tuyo se
    respetan. Los runtimes instalados (Python\, Java\...) no se tocan: viven
    fuera de la carpeta del kit.

    Si el kit es un clon de git, no hace nada: ahi se actualiza con git pull,
    y sobrescribir los archivos dejaria el repositorio lleno de cambios.
.PARAMETER Check
    Solo dice si hay una version nueva.
.PARAMETER Version
    Una version concreta (2.3.0) en vez de la ultima.
.PARAMETER Force
    Reinstala aunque ya este al dia, o aunque sea un clon de git.
.PARAMETER Revertir
    Vuelve a la version de antes de la ultima actualizacion.
.PARAMETER Si
    No pregunta antes de aplicar. Por defecto Update-Kit ensena las novedades y
    que archivos cambian, y pide confirmacion.
.PARAMETER Token
    Pide y guarda el token de GitHub para un repositorio privado (de solo
    lectura, de ese repositorio). Se guarda cifrado: solo lo lee tu usuario en
    este equipo. Hace falta una vez por equipo; despues Update-Kit lo usa solo.
.EXAMPLE
    .\Update-Kit.ps1 -Token
.EXAMPLE
    .\Update-Kit.ps1 -Check
.EXAMPLE
    .\Update-Kit.ps1
.EXAMPLE
    .\Update-Kit.ps1 -Revertir
#>

param(
    [switch]$Check,

    [string]$Version,

    [switch]$Force,

    [switch]$Revertir,

    # No preguntar antes de aplicar. Por defecto Update-Kit ensena las notas y
    # que archivos cambian, y pide confirmacion (no actualizar a ciegas).
    [switch]$Si,

    # Pedir y guardar el token de GitHub (repositorio privado).
    [switch]$Token
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
# Lo de actualizar (ver su cabecera: no lo carga Common).
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\KitUpdate.ps1")

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Update-Kit - Actualizar el kit" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""
Write-Log "Este kit: v$KitVersion  ($DevKitRoot)"

function Write-BatNote {
    param([object[]]$Pendientes)
    if (@($Pendientes).Count -eq 0) { return }
    Start-DeferredCopy -Pares $Pendientes
    Write-Log "  $(@($Pendientes).Count) .bat se ponen en unos segundos, cuando este haya terminado:" "INFO"
    Write-Log "  cmd lee los .bat mientras los ejecuta, y no se puede cambiar el que esta en marcha." "INFO"
}

function Show-ReleaseNotes {
    param([string]$Tag, [string]$Version, [string]$Token)
    $notas = Format-ReleaseNotes -Texto (Get-KitReleaseNotes -Tag $Tag -Token $Token)
    if (-not $notas.Count) { return }
    Write-Host ""
    Write-Host "Novedades de v${Version}:" -ForegroundColor Cyan
    foreach ($l in $notas) { Write-Host "  $l" -ForegroundColor Gray }
    Write-Host ""
}

# --------------------------------------------------------------------------
# -Revertir
# --------------------------------------------------------------------------

if ($Revertir) {
    $marca = Join-Path $KitBackupDir '.criisdevkit-version'
    if (-not (Test-Path -LiteralPath $marca)) {
        Write-Log "No hay ninguna actualizacion que deshacer." "WARN"
        exit 0
    }
    $anterior = (Get-Content -LiteralPath $marca -Raw).Trim()
    Write-Log "Volviendo a v$anterior..."
    $r = Restore-KitBackup -Respaldo $KitBackupDir -Destino $DevKitRoot
    Write-Log "Hecho: $($r.Escritos) archivo(s) repuestos y $($r.Borrados) quitados." "SUCCESS"
    Write-BatNote -Pendientes $r.BatsPendientes
    Remove-Item -LiteralPath $KitBackupDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host ""
    Write-Host "Cierra y vuelve a abrir el menu para usar la version de antes." -ForegroundColor Gray
    Write-Host ""
    exit 0
}

# --------------------------------------------------------------------------
# Que hay publicado
# --------------------------------------------------------------------------

if ((Test-Path -LiteralPath (Join-Path $DevKitRoot '.git')) -and -not $Force -and -not $Check) {
    Write-Log "Este kit es un clon de git: se actualiza con git pull, no con esto." "WARN"
    Write-Log "  cd `"$DevKitRoot`"  y  git pull" "WARN"
    Write-Log "  (Sobrescribir los archivos dejaria el repositorio lleno de cambios. Con -Force se hace igual.)" "WARN"
    exit 0
}

# Un repositorio privado: GitHub no ensena nada sin identificarse. Con -Token
# se pide y se guarda (cifrado); despues se usa solo.
if ($Token) {
    $seguro = Read-Host "Token de GitHub (de solo lectura, del repositorio $KitRepo)" -AsSecureString
    Save-KitGitHubToken -Token $seguro
    if (-not (Test-KitGitHubToken -Token (Get-KitGitHubToken -SoloGuardado))) {
        Remove-Item -LiteralPath $KitTokenFile -Force -ErrorAction SilentlyContinue
        Write-Log "Ese token no deja ver github.com/$KitRepo. No se ha guardado." "ERROR"
        Write-Log "  Tiene que ser de ese repositorio, con permiso de lectura de su contenido (Contents: Read-only)." "WARN"
        exit 1
    }
    Write-Log "Token guardado, cifrado: solo lo lee tu usuario en este equipo." "SUCCESS"
}
$tk = Get-KitGitHubToken

if ($Version) {
    if ($Version.TrimStart('v') -notmatch '^\d+\.\d+\.\d+$') {
        Write-Log "Version no valida: $Version. Tiene la forma 2.3.0." "ERROR"
        exit 1
    }
    $rel = [PSCustomObject]@{ Tag = "v$($Version.TrimStart('v'))"; Version = $Version.TrimStart('v') }
    if ($tk) {
        $rel = Get-KitReleaseApi -Tag $rel.Tag -Token $tk
        if (-not $rel) { Write-Log "No se encuentra la v$($Version.TrimStart('v')) en github.com/$KitRepo (o el token ya no vale)." "ERROR"; exit 1 }
    }
}
else {
    Write-Log "Mirando la ultima version en github.com/$KitRepo..."
    $rel = if ($tk) { Get-KitReleaseApi -Token $tk } else { Get-KitLatestRelease }
    if (-not $rel) {
        Write-Log "No hay ninguna version publicada todavia (o no se llega a github.com)." "WARN"
        Write-Log "  https://github.com/$KitRepo/releases" "WARN"
        if ($tk) { Write-Log "  Si el token caduco o lo revocaste:  .\bin\kit\Update-Kit.bat -Token" "WARN" }
        else { Write-Log "  Si el repositorio es privado, hace falta un token:  .\bin\kit\Update-Kit.bat -Token" "WARN" }
        Write-Log "  Diagnostico de la red:  .\bin\kit\Doctor-Env.bat" "WARN"
        exit 0
    }
}

$hay = [version]$rel.Version
$tengo = [version]$KitVersion
if ($hay -le $tengo -and -not $Force) {
    if ($hay -eq $tengo) { Write-Log "Ya tienes la ultima: v$KitVersion" "SUCCESS" }
    else { Write-Log "La publicada (v$($rel.Version)) es anterior a la tuya (v$KitVersion); no se toca nada." "SUCCESS" }
    exit 0
}

if ($Check) {
    Write-Log "Hay una version nueva: v$($rel.Version) (tienes v$KitVersion)" "WARN"
    Show-ReleaseNotes -Tag $rel.Tag -Version $rel.Version -Token $tk
    Write-Log "  Para ponerla:  .\bin\kit\Update-Kit.bat" "WARN"
    Write-Log "  Que trae:  https://github.com/$KitRepo/releases/tag/$($rel.Tag)" "INFO"
    exit 0
}

# --------------------------------------------------------------------------
# Bajarla, comprobarla y ponerla
# --------------------------------------------------------------------------

$archivos = Get-KitReleaseFiles -Tag $rel.Tag
$trabajo = Join-Path ([IO.Path]::GetTempPath()) ("criisdevkit-update-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $trabajo -Force | Out-Null

try {
    # Con token (repositorio privado), cada archivo se pide a la API, que da un
    # enlace firmado y temporal: por eso el del zip se pide justo antes de bajarlo.
    $urlSha = $archivos.Sha256; $urlZip = $archivos.Zip
    if ($tk) {
        $apiSha = $rel.Assets["$($archivos.FileName).sha256"]
        $urlSha = if ($apiSha) { Resolve-KitAssetDownload -Api $apiSha -Token $tk } else { $null }
    }

    # El SHA-256 lo publica el mismo flujo que crea la release. Sin el no hay
    # forma de saber que el zip llego entero, y un kit a medias no arranca.
    $textoSha = if ($urlSha) { Get-WebText -Uri $urlSha -Quiet } else { $null }
    $sha = Get-HashFromChecksumText -Text $textoSha -Algorithm SHA256
    if (-not $sha) {
        Write-Log "La release v$($rel.Version) no trae su SHA-256 ($($archivos.FileName).sha256)." "ERROR"
        Write-Log "  Sin el no se puede comprobar que el zip llegue entero; no se actualiza." "WARN"
        exit 1
    }

    $zip = Join-Path $trabajo $archivos.FileName
    Write-Log "Descargando v$($rel.Version)..."
    if ($tk) {
        $apiZip = $rel.Assets[$archivos.FileName]
        $urlZip = if ($apiZip) { Resolve-KitAssetDownload -Api $apiZip -Token $tk } else { $null }
        if (-not $urlZip) { Write-Log "La release v$($rel.Version) no trae $($archivos.FileName), o GitHub no lo da." "ERROR"; exit 1 }
    }
    if (-not (Invoke-Download -Uri $urlZip -OutFile $zip -Sha256 $sha -Description "CriisDevKit v$($rel.Version)")) { exit 1 }

    $nuevo = Join-Path $trabajo 'kit'
    Expand-ZipArchive -Path $zip -Destino $nuevo -QuitarEnvoltorio

    if (-not (Test-KitFolderLooksComplete -Raiz $nuevo)) {
        Write-Log "El zip no tiene la forma del kit (faltan archivos clave); no se toca nada." "ERROR"
        exit 1
    }
    $dentro = Get-KitVersionFromFolder -Raiz $nuevo
    if ($dentro -ne $rel.Version) {
        Write-Log "El zip dice ser v$dentro y la release es v$($rel.Version); no se toca nada." "ERROR"
        exit 1
    }

    # Ver que trae y que cambia ANTES de aplicar: no actualizar a ciegas.
    Show-ReleaseNotes -Tag $rel.Tag -Version $rel.Version -Token $tk
    $plan = Get-KitUpdatePlan -Nuevo $nuevo -Destino $DevKitRoot
    $nCambian = @($plan.Cambian).Count
    $nQuita   = @($plan.Sobran).Count
    Write-Host "Cambios en tus archivos del kit: $nCambian cambia(n), $nQuita se quita(n)." -ForegroundColor Yellow
    foreach ($rel2 in (@($plan.Cambian) | Sort-Object | Select-Object -First 30)) { Write-Host "  ~ $rel2" -ForegroundColor Gray }
    if ($nCambian -gt 30) { Write-Host "  ~ ... y $($nCambian - 30) mas" -ForegroundColor Gray }
    foreach ($rel2 in (@($plan.Sobran) | Sort-Object | Select-Object -First 30)) { Write-Host "  - $rel2" -ForegroundColor Gray }
    if ($nQuita -gt 30) { Write-Host "  - ... y $($nQuita - 30) mas" -ForegroundColor Gray }
    Write-Host ""
    if (-not ($Force -or $Si)) {
        $resp = Read-Host "Actualizar a v$($rel.Version)? (escribe SI)"
        if ($resp -ne 'SI') { Write-Log "Cancelado. No se ha tocado nada." "WARN"; exit 0 }
    }

    Write-Log "Poniendo v$($rel.Version) (lo de ahora se guarda en $KitBackupDir)..."
    $r = Update-KitFiles -Nuevo $nuevo -Destino $DevKitRoot -Respaldo $KitBackupDir -VersionAnterior $KitVersion

    Write-Log "v$KitVersion -> v$($rel.Version): $($r.Escritos) archivo(s) nuevos o cambiados, $($r.Borrados) que ya no hacian falta." "SUCCESS"
    Write-BatNote -Pendientes $r.BatsPendientes
}
finally {
    Remove-Item -LiteralPath $trabajo -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ""
Write-Host "Que trae:  https://github.com/$KitRepo/releases/tag/$($rel.Tag)" -ForegroundColor Gray
Write-Host "Si algo va peor:  .\bin\kit\Update-Kit.bat -Revertir" -ForegroundColor Gray
Write-Host "Si estabas en el menu, cierralo y vuelvelo a abrir: sigue con la version de antes." -ForegroundColor Gray
Write-Host ""
exit 0
