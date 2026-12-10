#Requires -Version 5.1
<#
.SYNOPSIS
    Start-AndroidApkInfo.ps1 - Lo que es una APK, sin instalarla.
.DESCRIPTION
    Lee una APK (la que te pasaron, o la que compilaste) y dice que es sin
    tocarla ni meterla en el telefono: el paquete, la version, el nombre que se
    ve, desde que Android funciona (minSdk) y para cual esta pensada (targetSdk),
    las arquitecturas que trae, el tamano y los permisos que pide.

    Lo lee con aapt, de las build-tools del SDK: hace falta tener Android
    instalado (la opcion de instalar, o compilar una app una vez).
.PARAMETER Apk
    La APK a mirar. Sin ella, la ultima que se compilo del ultimo proyecto
    (el de Start-AndroidApp).
.EXAMPLE
    .\Start-AndroidApkInfo.ps1 -Apk C:\descargas\app.apk
.EXAMPLE
    .\Start-AndroidApkInfo.ps1
#>

param(
    [Parameter(Position = 0)]
    [string]$Apk
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
# El SDK de Android (ver su cabecera: no lo carga Common).
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Android.ps1")
# Para saber cual es la app del ultimo proyecto (Get-AndroidProjectInfo).
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Project.ps1")

Write-Log "========================================" "INFO"
Write-Log "  Que es una APK (sin instalarla)" "INFO"
Write-Log "========================================" "INFO"

if ([string]::IsNullOrWhiteSpace($Apk)) {
    $hecha = Get-AndroidApkDelProyecto
    if (-not $hecha) { Write-Log "Di que APK mirar:  -Apk C:\ruta\app.apk  (del ultimo proyecto aun no hay ninguna compilada)." "ERROR"; exit 1 }
    $Apk = $hecha.FullName
    Write-Log "La ultima compilada del ultimo proyecto: $Apk" "INFO"
}
$Apk = $Apk.Trim().Trim('"')
if (-not (Test-Path -LiteralPath $Apk -PathType Leaf)) { Write-Log "No existe esa APK: $Apk" "ERROR"; exit 1 }
$Apk = (Resolve-Path -LiteralPath $Apk).ProviderPath

$bt = Join-Path $AndroidSdk 'build-tools'
if (-not (Test-Path -LiteralPath $bt)) {
    Write-Log "No hay build-tools para leerla: instala Android primero (la opcion de instalar, o compila una app)." "ERROR"
    exit 1
}

$info = Get-AndroidApkInfo -Apk $Apk -Sdk $AndroidSdk
if (-not $info -or -not $info.Paquete) {
    Write-Log "No se pudo leer la APK (puede estar corrupta, o no ser una APK)." "ERROR"
    exit 1
}

$tam = (Get-Item -LiteralPath $Apk).Length
Write-Host ""
Write-Host "  $(Split-Path -Leaf $Apk)" -ForegroundColor Cyan
Write-Host ""
Write-Host ("  Paquete    : {0}" -f $info.Paquete) -ForegroundColor White
if ($info.Etiqueta)    { Write-Host ("  Nombre     : {0}" -f $info.Etiqueta) -ForegroundColor White }
Write-Host ("  Version    : {0}{1}" -f $(if ($info.VersionName) { $info.VersionName } else { '?' }), $(if ($info.VersionCode) { " (codigo $($info.VersionCode))" } else { '' })) -ForegroundColor White
Write-Host ("  Android    : desde API {0}{1}" -f $(if ($info.MinSdk) { $info.MinSdk } else { '?' }), $(if ($info.TargetSdk) { ", pensada para API $($info.TargetSdk)" } else { '' })) -ForegroundColor White
if ($info.Actividad)   { Write-Host ("  Arranca en : {0}" -f $info.Actividad) -ForegroundColor White }
Write-Host ("  Codigo     : {0}" -f $(if ($info.Abis.Count) { $info.Abis -join ', ' } else { 'solo Java/Kotlin (sin codigo nativo)' })) -ForegroundColor White
Write-Host ("  Tamano     : {0:N1} MB" -f ($tam / 1MB)) -ForegroundColor White
Write-Host ""
if ($info.Permisos.Count) {
    Write-Host ("  Permisos ({0}):" -f $info.Permisos.Count) -ForegroundColor White
    foreach ($p in $info.Permisos) { Write-Host "    - $p" -ForegroundColor Gray }
}
else { Write-Host "  Permisos   : ninguno" -ForegroundColor White }

# --------------------------------------------------------------------------
# La firma: con que certificado esta firmada y sus huellas (las que piden
# Google Play y Firebase). Necesita apksigner (build-tools) y un JDK; si falta
# alguno, no se corta la inspeccion, solo se dice.
# --------------------------------------------------------------------------
Write-Host ""
$apksignerJar = Get-AndroidBuildToolExe -Sdk $AndroidSdk -Nombre 'lib\apksigner.jar'
$jdk = Get-KitJdkForAndroid
if (-not $apksignerJar -or -not $jdk) {
    Write-Host "  Firma      : no se pudo leer (falta apksigner o un JDK; instala/compila Android)" -ForegroundColor DarkGray
}
else {
    $java = Join-Path $jdk 'bin\java.exe'
    $vf = Invoke-NativeCommand -FilePath $java -Arguments @('-jar', $apksignerJar, 'verify', '--print-certs', $Apk) -Quiet
    $firmantes = @(Get-ApkSignerInfo -Salida ([string]$vf.Output))
    if (-not $firmantes.Count) {
        Write-Host "  Firma      : sin firmar (o no verificable)" -ForegroundColor Yellow
    }
    else {
        Write-Host "  Firma      :" -ForegroundColor White
        foreach ($f in $firmantes) {
            if ($firmantes.Count -gt 1) { Write-Host ("    Firmante #{0}" -f $f.Numero) -ForegroundColor Gray }
            if ($f.Dn)     { Write-Host ("    Certificado : {0}" -f $f.Dn) -ForegroundColor Gray }
            if ($f.Sha256) { Write-Host ("    SHA-256     : {0}" -f $f.Sha256) -ForegroundColor Gray }
            if ($f.Sha1)   { Write-Host ("    SHA-1       : {0}" -f $f.Sha1) -ForegroundColor Gray }
        }
    }
}
Write-Host ""
exit 0
