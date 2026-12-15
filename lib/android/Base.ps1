#Requires -Version 5.1
<#
    Android: las rutas, las versiones y lo que leen las demas partes al
    cargarse.

    Parte de lib\Android.ps1, que es quien la carga (ver alli el orden).
#>

$AndroidRepoBase = 'https://dl.google.com/android/repository/'
$AndroidRoot     = Join-Path $WorkspaceRoot 'Android'
# El SDK propio del kit (donde instala lo que baja): no cambia nunca.
$AndroidSdkKit   = Join-Path $AndroidRoot 'sdk'

# Un SDK de Android ya instalado (p. ej. el de Android Studio) que el usuario
# eligio reutilizar: se apunta su ruta aqui y el kit lo usa en vez de bajar el
# suyo (ver Set-AndroidExternalSdk / Get-AndroidExternalSdk y la resolucion de
# $AndroidSdk justo debajo).
$AndroidSdkExterno = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-sdk-externo.txt'

# $AndroidSdk es el SDK que usa el kit: el externo elegido, si sigue valiendo, o
# el propio. Se resuelve al cargar, y asi todos los scripts (Start-*, Doctor) y
# los valores por defecto "$Sdk = $AndroidSdk" lo cogen sin cambiar nada. Setup
# instala siempre en $AndroidSdkKit, no aqui. La comprobacion va en linea (no por
# Test-AndroidSdkDir) porque esa funcion aun no esta definida en este punto.
$AndroidSdk = $AndroidSdkKit
if (Test-Path -LiteralPath $AndroidSdkExterno) {
    $__ext = ([IO.File]::ReadAllText($AndroidSdkExterno)).Trim()
    if ($__ext -and (Test-Path -LiteralPath (Join-Path $__ext 'platform-tools')) -and (Test-Path -LiteralPath (Join-Path $__ext 'platforms'))) {
        $AndroidSdk = $__ext
    }
    Remove-Variable __ext -ErrorAction SilentlyContinue
}

# Los telefonos virtuales escriben gigas mientras funcionan. Van fuera de la
# carpeta de trabajo, que puede estar en OneDrive, y fuera del perfil movil.
$AndroidAvdHome  = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-avd'

# Lo que Gradle busca en sdk\licenses para saber que se acepto cada licencia.
# Se fijan aqui y no se calculan: el valor es el que escribe el sdkmanager
# oficial (comprobado con su version 19), y no sale de ninguna cuenta evidente
# sobre el texto. Texto es el SHA-256 del texto al que corresponde: si Google
# lo cambia, el kit lo nota y no escribe una aceptacion que ya no vale.
$AndroidLicenseHashes = @{
    'android-sdk-license' = [PSCustomObject]@{
        Aceptacion = '24333f8a63b6825ea9c5514f83c2829b004d1fee'
        Texto      = '1f8729233617b193fd619213792ae16a41b95d2bbbf525dfe66998252ba68b16'
    }
    'android-sdk-preview-license' = [PSCustomObject]@{
        Aceptacion = '84831b9409646a918e30573bab4c9c91346d8abd'
        Texto      = 'a7d8b9f305bf049f683cbf7ca694184c84736275cf9371377084913648bca5ec'
    }
}

# Lo que pide cada version del plugin de Android para Gradle (AGP), de la mas
# nueva a la mas vieja: desde que version rige cada fila.
#
# BuildTools es la que usa si el proyecto no dice otra, que no es la mas
# reciente (AGP 9.5.1 usa las 36.0.0 aunque esten las 37). Si el kit pusiera
# otras, AGP bajaria las suyas por su cuenta la primera vez. Sacadas de los
# propios JAR de AGP, la ultima de cada rama desde la 3.2 (ToolsRevisionUtils,
# o AndroidBuilder hasta la 3.4); la 3.0 y la 3.1 las guardan como numeros
# sueltos y no se leen, y para esas no se fija ninguna.
#
# Jdk es el que hace falta para ejecutar Gradle con ese AGP: la 7.0 pide 11 y
# la 8.0 pide 17, y antes de la 7 lo suyo es el 8 (un Gradle 5 no arranca con
# un JDK de despues del 11). Paso con un proyecto de 2019, AGP 3.4.2 y Gradle
# 5.1.1: con el JDK 21 del kit no compilaba.
$AndroidAgpRequisitos = @(
    [PSCustomObject]@{ Desde = '9.0'; BuildTools = '36.0.0'; Jdk = 17 }
    [PSCustomObject]@{ Desde = '8.8'; BuildTools = '35.0.0'; Jdk = 17 }
    [PSCustomObject]@{ Desde = '8.2'; BuildTools = '34.0.0'; Jdk = 17 }
    [PSCustomObject]@{ Desde = '8.1'; BuildTools = '33.0.1'; Jdk = 17 }
    [PSCustomObject]@{ Desde = '8.0'; BuildTools = '30.0.3'; Jdk = 17 }
    [PSCustomObject]@{ Desde = '7.1'; BuildTools = '30.0.3'; Jdk = 11 }
    [PSCustomObject]@{ Desde = '7.0'; BuildTools = '30.0.2'; Jdk = 11 }
    [PSCustomObject]@{ Desde = '4.2'; BuildTools = '30.0.2'; Jdk = 8 }
    [PSCustomObject]@{ Desde = '4.0'; BuildTools = '29.0.2'; Jdk = 8 }
    [PSCustomObject]@{ Desde = '3.2'; BuildTools = '28.0.3'; Jdk = 8 }
)

# Las del AGP actual: las que se instalan si no se sabe de que proyecto se trata.
$AndroidBuildToolsAgp = $AndroidAgpRequisitos[0].BuildTools

# Gradle con tope de memoria (1,5 GB, 2 procesos) y SIN daemon. El daemon se
# queda escuchando en todas las direcciones del equipo, y eso es lo que hacia
# saltar el aviso del firewall en cada compilacion; sin el no se abre ningun
# puerto (comprobado con un java.exe que el firewall no conocia, con Gradle 5
# y con Gradle 9), y la memoria se libera al terminar. -Xmx va igual en la JVM
# que arranca y en org.gradle.jvmargs: si no coinciden, Gradle abre otra JVM
# aparte para respetar los segundos.
$AndroidGradleOptsBase = '-Xmx1536m -Dorg.gradle.jvmargs=-Xmx1536m -Dorg.gradle.workers.max=2'
# Por defecto sin daemon (el modo normal). El "modo rapido" (Start-AndroidApp
# -Rapido) lo enciende, para quien compila muchas veces seguidas y su firewall
# lo permite: ver Get-AndroidGradleOpts.
$AndroidGradleOpts = "$AndroidGradleOptsBase -Dorg.gradle.daemon=false"

# El ultimo proyecto que se compilo con Start-AndroidApp: el menu lo ofrece.
$AndroidUltimoProyecto = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-proyecto.txt'
# Y con que sabor (product flavor), si tiene: el menu lo propone la siguiente vez.
$AndroidUltimaVariante = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-variante.txt'

# El hash de la ultima APK instalada en cada telefono, por serie y paquete: si la
# nueva es identica y la app sigue ahi, no hace falta reinstalar (ver
# Test-AndroidApkSinCambios).
$AndroidInstallHashes = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-apk-instaladas.txt'

# La huella de lo que decide las dependencias de cada proyecto (por tarea) tras la
# ultima compilacion CON red que salio bien: mientras no cambie, y durante 24 h
# -lo mismo que Gradle guarda las versiones dinamicas y los -SNAPSHOT-, se compila
# con --offline (ver Invoke-AndroidBuildOfflineSiPuede).
$AndroidOfflineNotas = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-gradle-offline.txt'
$AndroidOfflineMaxHoras = 24

# Lo que dijo aapt de cada APK, guardado por el SHA-256 de la APK: una identica
# (compilar sin tocar nada, abrir los logs, inspeccionarla) no vuelve a lanzar
# aapt. Se guardan las ultimas $AndroidApkBadgingMax (ver Get-AndroidApkInfo).
$AndroidApkBadgingCache = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-apk-badging'
$AndroidApkBadgingMax = 100

# El keystore de PRUEBAS del kit, para firmar una APK y poder instalarla o pasarla
# sin Play Store. NO sirve para publicar en Play Store (ahi la firma la gestiona
# Google y hay que subir una clave propia). Clave fija y conocida a proposito: es
# de pruebas, no guarda nada sensible.
$AndroidTestKeystore  = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-keystore\kit-test.jks'
$AndroidTestKeystorePass  = 'criisdevkit'
$AndroidTestKeystoreAlias = 'kit'

# El indice del SDK de Google (repository2-3.xml y los de imagenes) se guarda en
# disco un rato: cambia poco -una release nueva cada pocas semanas- y cada
# Start-AndroidApp es un proceso nuevo que, sin esto, lo volvia a bajar entero.
# En la red del trabajo, por el proxy, ese re-bajar se notaba.
$AndroidIndexCacheDir = Join-Path $env:LOCALAPPDATA 'CriisDevKit\android-index-cache'
$AndroidIndexMaxEdadHoras = 6

$script:AndroidIndexCache = @{}
