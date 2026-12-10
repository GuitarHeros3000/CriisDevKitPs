#Requires -Version 5.1
<#
.SYNOPSIS
    Start-AndroidSign.ps1 - Firma una APK con un keystore (crea uno de pruebas si
    hace falta) y comprueba la firma.
.DESCRIPTION
    Alinea la APK (zipalign), la firma con apksigner y verifica la firma. Si no se
    da un keystore, usa el de PRUEBAS del kit y lo crea la primera vez con keytool.

    El keystore de pruebas sirve para instalar la APK en un telefono o pasarsela a
    alguien, NO para publicar en Play Store (ahi la clave la gestiona Google).
    Usa el JDK y las build-tools que ya instala el kit para Android.
.PARAMETER Apk
    La APK a firmar: normalmente la de release sin firmar que deja
    assembleRelease (app\build\outputs\apk\release\app-release-unsigned.apk).
    Sin ella, esa misma: la release sin firmar mas reciente del ultimo proyecto
    (el de Start-AndroidApp; se compila con Start-AndroidApp -Release).
.PARAMETER Keystore
    Un keystore propio (.jks/.keystore). Sin esto, el de pruebas del kit.
.PARAMETER Alias
    El alias de la clave dentro del keystore. Por defecto, el del kit ('kit').
.PARAMETER Clave
    La clave del keystore (y de la clave del alias). Para el de pruebas del kit no
    hace falta: lleva una fija. Para un keystore propio, la suya.
.PARAMETER ClaveAlias
    Si la clave del alias es distinta de la del keystore. Por defecto, la misma.
.PARAMETER Salida
    Donde dejar la APK firmada. Por defecto, al lado de la original, cambiando
    -unsigned por -signed (o anadiendo -signed).
.EXAMPLE
    .\Start-AndroidSign.ps1 -Apk app\build\outputs\apk\release\app-release-unsigned.apk
.EXAMPLE
    .\Start-AndroidSign.ps1 -Apk mi.apk -Keystore C:\claves\empresa.jks -Alias release -Clave secreta
.EXAMPLE
    .\Start-AndroidSign.ps1
#>

param(
    [string]$Apk,
    [string]$Keystore,
    [string]$Alias,
    [string]$Clave,
    [string]$ClaveAlias,
    [string]$Salida
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Android.ps1")
# Para saber cual es la app del ultimo proyecto (Get-AndroidProjectInfo).
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Project.ps1")

Write-Log "========================================" "INFO"
Write-Log "  Firmar una APK" "INFO"
Write-Log "========================================" "INFO"

# --------------------------------------------------------------------------
# La APK y las herramientas
# --------------------------------------------------------------------------
if ([string]::IsNullOrWhiteSpace($Apk)) {
    $hecha = Get-AndroidApkDelProyecto -SinFirmar
    if (-not $hecha) {
        Write-Log "Di que APK firmar:  -Apk C:\ruta\app-release-unsigned.apk" "ERROR"
        Write-Log "  Del ultimo proyecto no hay ninguna release sin firmar. Se compila con:  .\bin\start\Start-AndroidApp.bat -Release" "WARN"
        exit 1
    }
    $Apk = $hecha.FullName
    Write-Log "La release sin firmar del ultimo proyecto: $Apk" "INFO"
}
$Apk = $Apk.Trim().Trim('"')
if (-not (Test-Path -LiteralPath $Apk -PathType Leaf)) { Write-Log "No existe la APK: $Apk" "ERROR"; exit 1 }
$Apk = (Resolve-Path -LiteralPath $Apk).ProviderPath

$jdk = Get-KitJdkForAndroid
if (-not $jdk) {
    Write-Log "No hay ningun JDK del kit (hace falta para keytool y apksigner)." "ERROR"
    Write-Log "  Instalalo con:  .\bin\setup\Setup-AndroidEnv.bat" "WARN"
    exit 1
}
$java    = Join-Path $jdk 'bin\java.exe'
$keytool = Join-Path $jdk 'bin\keytool.exe'

$apksignerJar = Get-AndroidBuildToolExe -Sdk $AndroidSdk -Nombre 'lib\apksigner.jar'
if (-not $apksignerJar) {
    Write-Log "No estan las build-tools (no encuentro apksigner)." "ERROR"
    Write-Log "  Instalalas con:  .\bin\setup\Setup-AndroidEnv.bat" "WARN"
    exit 1
}
$zipalign = Get-AndroidBuildToolExe -Sdk $AndroidSdk -Nombre 'zipalign.exe'

# --------------------------------------------------------------------------
# El keystore (el de pruebas del kit, o el que se diga)
# --------------------------------------------------------------------------
$propio = -not [string]::IsNullOrWhiteSpace($Keystore)
$ks     = if ($propio) { $Keystore.Trim().Trim('"') } else { $AndroidTestKeystore }
$Alias  = if ($Alias) { $Alias.Trim() } else { $AndroidTestKeystoreAlias }

if ($propio) {
    if ([string]::IsNullOrWhiteSpace($Clave)) { Write-Log "Da la clave del keystore con  -Clave" "ERROR"; exit 1 }
    $pass = $Clave
    if (-not (Test-Path -LiteralPath $ks -PathType Leaf)) { Write-Log "No existe el keystore: $ks" "ERROR"; exit 1 }
}
else {
    $pass = if ($Clave) { $Clave } else { $AndroidTestKeystorePass }
    if (-not (Test-Path -LiteralPath $ks)) {
        Write-Log "Creando el keystore de pruebas del kit (solo la primera vez)..."
        New-Item -ItemType Directory -Path (Split-Path -Parent $ks) -Force | Out-Null
        $gen = Invoke-NativeCommand -FilePath $keytool -Arguments @(
            '-genkeypair', '-keystore', $ks, '-alias', $alias,
            '-keyalg', 'RSA', '-keysize', '2048', '-validity', '10000',
            '-storepass', $pass, '-keypass', $pass,
            '-dname', 'CN=CriisDevKit Test, OU=Dev, O=CriisDevKit, C=ES'
        ) -Quiet
        if ($gen.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $ks)) {
            Write-Log "No se pudo crear el keystore: $($gen.Output.Trim())" "ERROR"; exit 1
        }
        Write-Log "Keystore de pruebas creado: $ks" "SUCCESS"
    }
}
$passAlias = if ($ClaveAlias) { $ClaveAlias } else { $pass }

# --------------------------------------------------------------------------
# Alinear (zipalign) y firmar (apksigner)
# --------------------------------------------------------------------------
$out = if ($Salida) { $Salida.Trim().Trim('"') } else { Get-AndroidSignedApkPath -Apk $Apk }

# apksigner recomienda alinear ANTES de firmar (a 4 bytes). Si no esta zipalign,
# se firma igual la APK tal cual (funciona, pero sin alinear).
$aFirmar = $Apk
$alineada = $null
if ($zipalign) {
    $alineada = Join-Path $env:TEMP ("cdk-align-" + [Guid]::NewGuid().ToString('N').Substring(0, 8) + ".apk")
    Write-Log "Alineando (zipalign)..."
    $za = Invoke-NativeCommand -FilePath $zipalign -Arguments @('-f', '-p', '4', $Apk, $alineada) -Quiet
    if ($za.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $alineada)) {
        Write-Log "No se pudo alinear: $($za.Output.Trim())" "ERROR"
        Remove-Item -LiteralPath $alineada -Force -ErrorAction SilentlyContinue
        exit 1
    }
    $aFirmar = $alineada
}
else {
    Write-Log "zipalign no esta; se firma sin alinear (funciona, pero conviene instalar las build-tools)." "WARN"
}

Write-Log "Firmando (apksigner)..."
$firma = Invoke-NativeCommand -FilePath $java -Arguments @(
    '-jar', $apksignerJar, 'sign',
    '--ks', $ks, '--ks-key-alias', $alias,
    '--ks-pass', "pass:$pass", '--key-pass', "pass:$passAlias",
    '--out', $out, $aFirmar
) -Quiet
if ($alineada) { Remove-Item -LiteralPath $alineada -Force -ErrorAction SilentlyContinue }
if ($firma.ExitCode -ne 0) {
    Write-Log "No se pudo firmar: $($firma.Output.Trim())" "ERROR"
    Write-Log "  Si es un keystore propio, revisa el alias y la clave." "WARN"
    exit 1
}

# --------------------------------------------------------------------------
# Verificar
# --------------------------------------------------------------------------
$ver = Invoke-NativeCommand -FilePath $java -Arguments @('-jar', $apksignerJar, 'verify', $out) -Quiet
if ($ver.ExitCode -ne 0) {
    Write-Log "Se firmo pero la verificacion fallo: $($ver.Output.Trim())" "ERROR"; exit 1
}

Write-Host ""
Write-Log "APK firmada y verificada:" "SUCCESS"
Write-Host "  $out" -ForegroundColor White
if (-not $propio) {
    Write-Host ""
    Write-Host "  Firmada con el keystore de PRUEBAS del kit: vale para instalar o compartir," -ForegroundColor Gray
    Write-Host "  no para Play Store. Para eso, usa tu propio keystore con -Keystore." -ForegroundColor Gray
}
Write-Host ""
exit 0
