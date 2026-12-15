<#
.SYNOPSIS
    Start-AndroidApp.ps1 - Compila una app de Android y la abre en el telefono virtual.
.DESCRIPTION
    Todo de una vez, desde la carpeta del proyecto:

      1. Lee el proyecto: con que version del plugin de Android (AGP) se
         compila, y de ahi que JDK, plataforma y build-tools pide.
      2. Si en este equipo falta algo de eso, o el emulador y su telefono, lo
         instala (Setup-AndroidEnv). Solo la primera vez: las siguientes no
         descarga nada, ni lee nada de internet.
      3. Compila (gradlew assembleDebug), sin el ruido que sueltan los
         proyectos antiguos y sin daemon de Gradle, que es lo que hacia saltar
         el aviso del firewall. Con la cache de compilacion de Gradle y los
         modulos en paralelo (--build-cache --parallel), salvo que el
         gradle.properties del proyecto o el tuyo ya digan algo de eso.
      4. Arranca el telefono, o reutiliza el que ya este abierto, instala la
         app y la abre.

    Se acuerda del proyecto: la siguiente vez basta con ejecutarlo sin nada.
    El ciclo de trabajo es cambiar el codigo y volver a ejecutar esto.
.PARAMETER Path
    La carpeta del proyecto (la que tiene gradlew.bat). Por defecto, la de la
    ultima vez. Si es un archivo .apk, es como -Apk: la instala y la abre.
.PARAMETER Api
    La version de Android del telefono. Por defecto 26 (Android 8), o la
    minima de la app si pide una mas alta.
.PARAMETER SoloCompilar
    Compila y dice donde esta la app, sin el telefono.
.PARAMETER Depurar
    La abre parada, esperando al depurador de VS Code, y prepara VS Code: un
    espacio de trabajo con el que entiende el proyecto de Android (autocompleta
    y no marca en rojo lo que compila) y depura con F5. Lo abre solo. No escribe
    nada dentro del proyecto: va a la carpeta Android\vscode.
.PARAMETER Puerto
    El puerto por el que se conecta el depurador. Por defecto 5005.
.PARAMETER Certificado
    El certificado raiz de la empresa (.cer o .crt, el que da IT), para cuando
    la red abre el HTTPS y el kit no lo encuentra solo. Normalmente no hace
    falta: si Gradle falla por eso, el kit lo busca, lo pone y lo reintenta.
.PARAMETER Rapido
    Enciende el daemon de Gradle: la segunda compilacion y las siguientes son
    bastante mas rapidas, a cambio de que la primera puede hacer saltar el aviso
    del firewall para java.exe y de que un java.exe se queda en memoria. Por
    defecto va sin daemon (sin ese aviso). Usalo solo si compilas muchas veces
    seguidas y tu firewall te lo permite.
.PARAMETER Usb
    En vez del telefono virtual, instala y abre en un telefono de verdad
    conectado por USB (con la "Depuracion por USB" activada). No hace falta el
    emulador. Depurar (-Depurar) funciona igual.
.PARAMETER Serie
    Con -Usb y varios telefonos conectados, cual (su serie de "adb devices").
.PARAMETER Apk
    Instala y abre una APK ya hecha (la que te pasaron), sin compilar ni
    proyecto. Elige el telefono segun lo que la APK pida (su minSdk). No se puede
    depurar asi: para depurar hace falta el codigo fuente.
.PARAMETER Release
    Compila en modo release (gradlew assembleRelease) en vez de debug. La APK de
    release sin firmar no se puede instalar; con -SoloCompilar solo se genera.
.PARAMETER Pruebas
    Ejecuta las pruebas unitarias del proyecto (gradlew testDebugUnitTest) y
    ensena un resumen: cuantas pasan, cuantas fallan y cuales, y donde esta el
    informe. No compila la app ni la abre; no hace falta el telefono.
.PARAMETER ConRed
    Compila consultando la red aunque no haya cambiado nada. Por defecto, si
    desde la ultima compilacion con red no cambio ningun build.gradle, catalogo
    de versiones ni el wrapper (y hace menos de 24 h), Gradle va con --offline:
    mas rapido y sin depender de la red. Sirve para refrescar ya una dependencia
    -SNAPSHOT o una version dinamica (1.+).
.PARAMETER Variante
    Con una app de varios sabores (product flavors: dev, prod...), cual
    compilar, probar o depurar: solo esa, mas rapido que todas. Por defecto, la
    de la ultima vez o, si no, la que el proyecto marca por defecto (o la
    primera). Con varias dimensiones, un sabor de cada una: devMinApi24.
.EXAMPLE
    .\Start-AndroidApp.ps1 -Path C:\proyectos\mi-app
.EXAMPLE
    .\Start-AndroidApp.ps1 -Variante dev
.EXAMPLE
    .\Start-AndroidApp.ps1
#>
#Requires -Version 5.1

param(
    [string]$Path,

    [string]$Api,

    [switch]$SoloCompilar,

    [switch]$Depurar,

    [int]$Puerto = 5005,

    [string]$Certificado,

    [switch]$Rapido,

    [switch]$Usb,

    [string]$Serie,

    [string]$Apk,

    [switch]$Release,

    [switch]$Pruebas,

    [switch]$ConRed,

    # Solo letras, numeros y _: es parte de una tarea de Gradle.
    [ValidatePattern('^[A-Za-z]\w*$')]
    [string]$Variante
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
# El SDK de Android y lo que lee el proyecto (ver sus cabeceras: no los carga Common).
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Android.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Project.ps1")

Write-Log "========================================" "INFO"
Write-Log $(if ($Pruebas) { "  Pruebas de una app de Android" } else { "  Compilar y probar una app de Android" }) "INFO"
Write-Log "========================================" "INFO"

# Una APK ya hecha dada como -Path (lo que se escribe en la opcion 60 del menu):
# es lo mismo que -Apk.
if (-not $Apk -and (Test-AndroidApkRuta -Ruta $Path)) { $Apk = $Path; $Path = $null }

# -Pruebas solo ejecuta las pruebas unitarias: no abre nada, no es para una APK
# ya hecha ni para depurar, y no usa el telefono.
if ($Pruebas -and ($Apk -or $Depurar -or $SoloCompilar -or $Release -or $Usb)) {
    Write-Log "-Pruebas va solo (ejecuta las pruebas y termina): no se combina con -Apk, -Depurar, -SoloCompilar, -Release ni -Usb." "ERROR"
    exit 1
}

# --------------------------------------------------------------------------
# Una APK ya hecha (la que te pasaron): instalar y abrir, sin compilar.
# --------------------------------------------------------------------------
if ($Apk) {
    if ($Depurar) { Write-Log "Una APK ya hecha (-Apk) no se puede depurar: no hay codigo fuente. Para depurar, compila el proyecto con -Depurar." "ERROR"; exit 1 }
    $Apk = $Apk.Trim().Trim('"')
    if (-not (Test-Path -LiteralPath $Apk -PathType Leaf)) { Write-Log "No existe la APK: $Apk" "ERROR"; exit 1 }
    $Apk = (Resolve-Path -LiteralPath $Apk).ProviderPath

    $datos = Get-AndroidApkInfo -Apk $Apk -Sdk $AndroidSdk
    if ($datos -and $datos.Paquete) {
        Write-Log "APK: $($datos.Paquete)$(if ($datos.MinSdk) { " (necesita Android $($datos.MinSdk) o mas)" })" "INFO"
    }

    $global:LASTEXITCODE = 0
    if ($Usb) {
        & (Resolve-KitScript -Nombre 'Start-AndroidEmulator.ps1') -Usb -Serie $Serie -Apk $Apk
        exit $LASTEXITCODE
    }

    $Api = Get-AndroidApiForApp -MinSdk $(if ($datos) { [int]$datos.MinSdk } else { 0 })
    # El telefono para esa API, si falta: se crea, como la opcion normal.
    if (-not (Test-Path -LiteralPath (Join-Path $AndroidSdk 'emulator\emulator.exe')) -or (Get-AndroidAvds) -notcontains "kit-api$Api") {
        Write-Log "Preparando el telefono (Android API $Api)..."
        & (Resolve-KitScript -Nombre 'Setup-AndroidEnv.ps1') -Emulador -Api $Api -SinResumen
        if ($LASTEXITCODE -ne 0) { Write-Log "No se pudo preparar el telefono (arriba esta por que)." "ERROR"; exit 1 }
    }
    $global:LASTEXITCODE = 0
    & (Resolve-KitScript -Nombre 'Start-AndroidEmulator.ps1') -Api $Api -Apk $Apk
    exit $LASTEXITCODE
}

if ([string]::IsNullOrWhiteSpace($Path)) { $Path = Get-AndroidLastProject }
if ([string]::IsNullOrWhiteSpace($Path)) {
    Write-Log "Dime la carpeta del proyecto:  .\bin\start\Start-AndroidApp.bat -Path C:\ruta\del\proyecto" "ERROR"
    exit 1
}
$Path = $Path.Trim().Trim('"')
if (-not (Test-Path -LiteralPath $Path -PathType Container)) { Write-Log "No existe la carpeta: $Path" "ERROR"; exit 1 }
$Path = (Resolve-Path -LiteralPath $Path).ProviderPath

if ($Depurar -and $SoloCompilar) { Write-Log "-Depurar necesita el telefono: no va con -SoloCompilar." "ERROR"; exit 1 }

$info = Get-AndroidProjectInfo -Ruta $Path
if (-not $info) {
    Write-Log "No parece un proyecto de Android: no encuentro un build.gradle con el plugin com.android.application." "ERROR"
    Write-Log "  Es la carpeta que tiene gradlew.bat y settings.gradle." "WARN"
    exit 1
}
# La carpeta del modulo de la app (app\build.gradle -> app). Sirve para acotar
# la compilacion a ese modulo y para encontrar la APK y los resultados despues.
$modulo = Split-Path -Parent $info.Fuente

# Con sabores (product flavors), solo uno: el pedido, el de la ultima vez o el
# de por defecto del proyecto. Sin esto, assembleDebug compilaba todos.
$elSabor = Resolve-AndroidSabor -Info $info -Pedido $Variante -Ultima (Get-AndroidUltimaVariante -Proyecto $Path)
if ($elSabor.Error) { Write-Log $elSabor.Error "ERROR"; exit 1 }
$sabor = $elSabor.Sabor

# Android 8 (API 26) es el minimo con el que se trabaja; si la app pide uno
# mas alto, el telefono tiene que ser ese o no la podria instalar.
if (-not $Api) { $Api = Get-AndroidApiForApp -MinSdk $(if ($info.MinSdk) { [int]$info.MinSdk } else { 0 }) }

# Para las pruebas no hace falta el telefono: el plan se pide como -SoloCompilar.
$sinTelefono = $SoloCompilar -or $Pruebas
$plan = Get-AndroidAppPlan -Info $info -Api $Api -SoloCompilar:$sinTelefono -Usb:$Usb
Write-Host ""
Write-Host "  Proyecto : $Path" -ForegroundColor White
Write-Host ("  Pide     : {0}JDK {1}, android-{2}{3}" -f $(if ($info.Agp) { "AGP $($info.Agp), " } else { '' }), $plan.JdkMayor, $(if ($info.CompileSdk) { $info.CompileSdk } else { '(la mas reciente)' }), $(if ($plan.BuildTools) { ", build-tools $($plan.BuildTools)" } else { '' })) -ForegroundColor Gray
$otros = @(@($info.Sabores) | Where-Object { $_ -and $_ -ne $sabor })
if ($sabor) { Write-Host ("  Variante : {0}{1}" -f $sabor, $(if ($otros.Count) { " (tambien: $($otros -join ', '); otra con -Variante)" } else { '' })) -ForegroundColor Gray }
if ($Pruebas) { Write-Host "  Pruebas  : unitarias (sin telefono)" -ForegroundColor Gray }
elseif ($Usb) { Write-Host "  Telefono : el que tengas conectado por USB" -ForegroundColor Gray }
elseif (-not $SoloCompilar) { Write-Host "  Telefono : Android API $Api (kit-api$Api)" -ForegroundColor Gray }
Write-Host ""

# --------------------------------------------------------------------------
# 1. Lo que falte, solo la primera vez
# --------------------------------------------------------------------------

if ($plan.Faltan.Count -gt 0) {
    Write-Log "Primera vez con esto: falta $($plan.Faltan -join ', ')." "INFO"
    Write-Log "  Se instala ahora; las siguientes veces ya no." "INFO"
    $global:LASTEXITCODE = 0
    $a = $plan.SetupArgs
    & (Resolve-KitScript -Nombre 'Setup-AndroidEnv.ps1') @a
    if ($LASTEXITCODE -ne 0) { Write-Log "No se pudo instalar lo que falta (arriba esta por que)." "ERROR"; exit 1 }
    $plan = Get-AndroidAppPlan -Info $info -Api $Api -SoloCompilar:$sinTelefono -Usb:$Usb
}
if (-not $plan.Jdk) { Write-Log "Sigue faltando el JDK $($plan.JdkMayor); sin el no se compila." "ERROR"; exit 1 }

# --------------------------------------------------------------------------
# 2. Compilar (o ejecutar las pruebas, con -Pruebas)
# --------------------------------------------------------------------------

$tarea = if ($Pruebas) { Get-AndroidTestTask -Sabor $sabor } else { Get-AndroidBuildTask -Release:$Release -Modulo $modulo -Sabor $sabor }
Write-Host ""
Write-Log "$(if ($Pruebas) { 'Ejecutando las pruebas' } else { 'Compilando' }) (gradlew $tarea, con el JDK $($plan.JdkMayor))..."
if (-not (Test-Path -LiteralPath (Join-Path $Path 'build')) -and -not (Test-Path -LiteralPath (Join-Path $Path 'app\build'))) {
    Write-Log "  La primera vez Gradle baja su version y las librerias del proyecto: unos minutos, a ratos sin escribir nada." "INFO"
}
if ($Certificado) {
    $ca = Sync-AndroidCorpCa -Jdk $plan.Jdk -Certificado $Certificado
    if ($ca.Estado -ne 'puesta') { Write-Log "No se pudo poner el certificado: $($ca.Detalle)" "ERROR"; exit 1 }
    Write-Log "Certificado de la empresa puesto en el JDK: $($ca.Detalle)" "SUCCESS"
}
# Los package.xml de un kit de antes llevaban un campo que un AGP antiguo no
# conoce, y por el que suelta trazas largas: tambien al abrir el proyecto en VS Code.
Repair-AndroidPackageXml -Sdk $AndroidSdk | Out-Null
if ($Rapido) {
    Write-Log "Modo rapido: con el daemon de Gradle. La primera vez puede saltar el aviso del firewall para java.exe (dale a Cancelar); un java.exe se queda en memoria entre compilaciones." "WARN"
}
$sw = [Diagnostics.Stopwatch]::StartNew()
# Sin red (--offline) si no cambio nada de las dependencias desde la ultima vez
# que compilo con red; si a la cache le falta algo, se repite con red solo.
$r = Invoke-AndroidBuildOfflineSiPuede -Proyecto $Path -Jdk $plan.Jdk -Tarea $tarea -ConDaemon:$Rapido -ConRed:$ConRed
if (-not $r) { Write-Log "El proyecto no trae gradlew.bat, y es lo que fija su version de Gradle." "ERROR"; exit 1 }

# La red de la empresa abre el HTTPS con su propio certificado: Windows lo
# conoce y el Java del proyecto no. Paso en el primer equipo del trabajo: el
# wrapper de Gradle no podia ni bajar Gradle. Se pone y se vuelve a intentar.
if (-not $r.Ok -and $r.Certificado) {
    Write-Host ""
    Write-Log "Buscando el certificado de la empresa para el Java del proyecto..."
    $ca = Sync-AndroidCorpCa -Jdk $plan.Jdk
    if ($ca.Estado -eq 'puesta') {
        Write-Log "Puesto: $($ca.Detalle)" "SUCCESS"
        Write-Log "Compilando otra vez..."
        $r = Invoke-AndroidBuildOfflineSiPuede -Proyecto $Path -Jdk $plan.Jdk -Tarea $tarea -ConDaemon:$Rapido -ConRed
        if (-not $r.Ok -and $r.Certificado) {
            Write-Log "Sigue sin fiarse del HTTPS: el certificado que se encontro no es el que hace falta." "ERROR"
            Write-Log "  Pide a IT el certificado RAIZ de la empresa (.cer) y:  Start-AndroidApp.bat -Certificado C:\ruta\empresa.cer" "WARN"
            exit 1
        }
    }
    else {
        Write-Log "No se pudo encontrar solo ($($ca.Detalle))." "ERROR"
        Write-Log "  Pide a IT el certificado raiz de la empresa (.cer) y:  Start-AndroidApp.bat -Certificado C:\ruta\empresa.cer" "WARN"
        exit 1
    }
}

# -Pruebas: no se compila una app, se ejecutan las pruebas. El codigo de salida
# de Gradle es distinto de cero tanto si algo no compilo como si una prueba
# fallo, asi que no vale fiarse de el: se miran los resultados (los XML de
# JUnit). Si no hay ninguno, es que no llego a ejecutarlas (no compilo, o no hay
# pruebas), y ahi si vale la pista del error.
if ($Pruebas) {
    Set-AndroidLastProject -Ruta $Path
    if ($sabor) { Set-AndroidUltimaVariante -Proyecto $Path -Sabor $sabor }
    # Los de esta tarea (build\test-results\testDebugUnitTest): los de otra
    # variante, o de la release que ejecuto Android Studio, se sumaban. Si esa
    # carpeta no esta (un AGP que la llame distinto), todos, como antes.
    $resultados = Join-Path $Path (Join-Path $modulo 'build\test-results')
    if (Test-Path -LiteralPath (Join-Path $resultados $tarea)) { $resultados = Join-Path $resultados $tarea }
    $xml = @(Get-ChildItem -LiteralPath $resultados -Recurse -Filter '*.xml' -File -ErrorAction SilentlyContinue | ForEach-Object { [IO.File]::ReadAllText($_.FullName) })
    if (-not $xml.Count) {
        Write-Log "No se ejecutaron pruebas: no compilaron, o el proyecto no tiene pruebas unitarias." "ERROR"
        $pista = Get-GradleErrorHint -Texto $r.Salida
        if ($pista) { Write-Log "  Pista: $pista" "WARN" }
        $sitios = @(Get-GradleErrorLocations -Texto $r.Salida)
        if ($sitios.Count) {
            Write-Log "  Primer(os) error(es) del compilador:" "WARN"
            foreach ($s in $sitios) { Write-Host "    $s" -ForegroundColor Red }
        }
        exit 1
    }
    $s = Get-AndroidTestSummary -Xml $xml
    $malas = $s.Fallos + $s.Errores
    Write-Host ""
    if ($malas -eq 0) {
        Write-Log ("Todas pasan: {0} prueba(s){1}, en {2:N0} s" -f $s.Total, $(if ($s.Saltados) { ", $($s.Saltados) saltada(s)" } else { '' }), $sw.Elapsed.TotalSeconds) "SUCCESS"
    }
    else {
        Write-Log ("Fallan {0} de {1} prueba(s):" -f $malas, $s.Total) "ERROR"
        foreach ($f in $s.Fallidos) { Write-Host "    - $f" -ForegroundColor Red }
    }
    $html = Join-Path $Path (Join-Path $modulo "build\reports\tests\$tarea\index.html")
    if (Test-Path -LiteralPath $html) { Write-Log "  Informe (abrelo en el navegador): $html" "INFO" }
    exit $(if ($malas -gt 0) { 1 } else { 0 })
}

if (-not $r.Ok) {
    Write-Log "No compilo (codigo $($r.Codigo)). Arriba, tras 'What went wrong', esta el motivo." "ERROR"
    $pista = Get-GradleErrorHint -Texto $r.Salida
    if ($pista) { Write-Log "  Pista: $pista" "WARN" }
    $sitios = @(Get-GradleErrorLocations -Texto $r.Salida)
    if ($sitios.Count) {
        Write-Log "  Primer(os) error(es) del compilador (archivo:linea):" "WARN"
        foreach ($s in $sitios) { Write-Host "    $s" -ForegroundColor Red }
    }
    exit 1
}
Set-AndroidLastProject -Ruta $Path
if ($sabor) { Set-AndroidUltimaVariante -Proyecto $Path -Sabor $sabor }

# $apkHecha y no $apk: PowerShell no distingue mayusculas, $apk ES el parametro
# -Apk ([string]), y el archivo se convertia en texto. Sin .FullName, el
# telefono se abria sin instalar la app recien compilada.
# La del tipo que se compilo: si no, tras firmar la release (73) sin cambiar nada,
# la mas reciente era la firmada y se instalaba en vez de la de depuracion.
$apkHecha = Get-AndroidBuiltApk -Proyecto $Path -Modulo $modulo -Tipo $(if ($Release) { 'release' } else { 'debug' }) -Sabor $sabor
if (-not $apkHecha) { Write-Log "Compilo, pero no encuentro la app (.apk) en $modulo\build\outputs\apk." "ERROR"; exit 1 }
Write-Log ("Compilada en {0:N0} s: {1}" -f $sw.Elapsed.TotalSeconds, $apkHecha.FullName) "SUCCESS"

# Resumen de los avisos del compilador (deprecaciones, etc.): compilo bien, pero
# conviene verlos recogidos y no perdidos entre la salida de Gradle.
$avisos = Get-GradleWarnings -Texto $r.Salida
if ($avisos.Total -gt 0) {
    Write-Log "$($avisos.Total) aviso(s) del compilador (deprecaciones y demas):" "WARN"
    foreach ($a in (@($avisos.Lineas) | Select-Object -First 8)) { Write-Host "    $a" -ForegroundColor DarkYellow }
    if ($avisos.Total -gt 8) { Write-Host "    ... y $($avisos.Total - 8) mas (la salida completa esta arriba)" -ForegroundColor DarkYellow }
}

if ($SoloCompilar) { exit 0 }

# --------------------------------------------------------------------------
# 3. Al telefono
# --------------------------------------------------------------------------

if ($plan.Faltan.Count -gt 0) {
    Write-Log "El telefono no esta listo ($($plan.Faltan -join ', ')): la app esta compilada, pero no se puede abrir." "WARN"
    exit 1
}
Write-Host ""

$vs = $null
if ($Depurar) {
    # Que VS Code entienda el proyecto y pueda depurarlo, sin escribir nada
    # dentro de el: todo va a Android\vscode (ver Write-AndroidVsCodeWorkspace).
    Write-Log "Preparando VS Code: las clases de Android y de las librerias del proyecto..."
    $cp = Get-AndroidClasspathCached -Proyecto $Path -Jdk $plan.Jdk -Modulo $modulo -Variante (Get-AndroidVariante -Sabor $sabor)
    if ($cp.Ok -and $cp.DeCache) { Write-Log "  (la lista no cambio desde la ultima vez: sin recalcular)" "INFO" }
    if (-not $cp.Ok) {
        # Depurar si se podra; entender el proyecto, solo a medias: su codigo y android.jar.
        Write-Log "  No se pudo sacar la lista ($($cp.Detalle)). VS Code podra depurar, pero no conocera las librerias." "WARN"
        $codigo = Join-Path $Path $(if ($modulo) { "$modulo\src\main\java" } else { 'src\main\java' })
        $androidJar = Join-Path $AndroidSdk "platforms\android-$($info.CompileSdk)\android.jar"
        $cp = [PSCustomObject]@{ Fuentes = @($codigo | Where-Object { Test-Path -LiteralPath $_ }); Jars = @($androidJar | Where-Object { Test-Path -LiteralPath $_ }); Java = $null }
    }
    $vs = Write-AndroidVsCodeWorkspace -Proyecto $Path -Modulo $modulo -Jdk $plan.Jdk -Puerto $Puerto -Fuentes $cp.Fuentes -Jars $cp.Jars -Java $cp.Java
    Write-Log ("VS Code: {0} carpetas de codigo y {1} librerias, en {2}" -f $vs.Fuentes, $vs.Jars, $vs.Archivo) "SUCCESS"

    # Que VS Code: se elige UNA vez y se usa para todo (extensiones y abrir), para
    # que la extension quede en el mismo editor que se abre. Primero el del equipo.
    $editor = Get-VSCodeObjetivo
    if ($editor) { Write-Log "  Editor para depurar: $($editor.Etiqueta)$(if ($editor.DelKit) { ' (no hay VS Code en el equipo: se usa el del kit)' })" "INFO" }

    # El Modo restringido desactiva las extensiones y la depuracion. En el portable
    # del kit (aislado, solo para esto) se quita directamente; en tu VS Code no se
    # toca su seguridad: al abrirlo se dice que carpetas confiar una vez.
    if ($editor -and $editor.DelKit) {
        $prox = Resolve-DownloadProxy -Uri ([Uri]"https://marketplace.visualstudio.com")
        $dirProx = if ($prox) { (Split-ProxyCredential -Proxy $prox).Direccion } else { $null }
        if (Set-VSCodePortableDebugSettings -SettingsPath $editor.Settings -Proxy $dirProx) {
            Write-Log "  VS Code del kit: sin Modo restringido$(if ($dirProx) { ' y con el proxy de la empresa' })." "INFO"
        }
    }

    # Depurar Java necesita el "Extension Pack for Java" (trae el depurador). Se
    # instala solo en ese VS Code, antes de abrirlo.
    $ext = Install-VSCodeDebugExtensions -Ids @(Get-DebugExtensionsNecesarias -Android | ForEach-Object { $_.Id }) -Editor $editor
    if (-not $ext.Editor) {
        Write-Log "  No encuentro VS Code para dejar lista la extension de Java; instalala tu desde el editor." "WARN"
    }
    else {
        foreach ($r in $ext.Resultados) {
            if ($r.Estado -eq 'instalada') { Write-Log "  Extension de Java instalada en $($ext.Editor)." "SUCCESS" }
            elseif ($r.Estado -eq 'fallo') { Write-Log "  No se pudo instalar la extension de Java en $($ext.Editor); instalala a mano (Extension Pack for Java)." "WARN" }
        }
    }

    # Se abre ya, para que vaya cargando mientras arranca el telefono.
    $abierto = Open-AndroidVsCodeWorkspace -Archivo $vs.Archivo -Editor $editor
    if ($abierto) { Write-Log "Abriendo el proyecto en $abierto..." "SUCCESS" }
    else { Write-Log "  No encuentro VS Code: abrelo y File > Open Workspace from File > $($vs.Archivo)" "WARN" }

    # En tu VS Code: que carpetas confiar una vez (tu proyecto y la del kit donde
    # van los workspaces), para no abrir en Modo restringido.
    if ($editor -and -not $editor.DelKit) {
        Show-VSCodeTrustAdvice -Carpetas (Get-VSCodeCarpetasAConfiar -Proyecto $Path -CarpetaKit (Split-Path -Parent $vs.Archivo)) | Out-Null
    }
}

$global:LASTEXITCODE = 0
if ($Usb) {
    & (Resolve-KitScript -Nombre 'Start-AndroidEmulator.ps1') -Usb -Serie $Serie -Apk $apkHecha.FullName -Depurar:$Depurar -Puerto $Puerto
}
else {
    & (Resolve-KitScript -Nombre 'Start-AndroidEmulator.ps1') -Avd "kit-api$Api" -Apk $apkHecha.FullName -Depurar:$Depurar -Puerto $Puerto
}
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host ""
if ($Depurar) {
    Write-Host "Lista para depurar. La app esta parada en el telefono hasta que VS Code se conecte:" -ForegroundColor Cyan
    Write-Host "  1. En VS Code, el espacio de trabajo del proyecto (se abre solo; si no, File > Open Workspace from File):" -ForegroundColor White
    Write-Host "       $($vs.Archivo)" -ForegroundColor White
    Write-Host "  2. Espera a que abajo diga ""Java: Ready"" y abre tus archivos desde la carpeta $(Split-Path -Leaf $Path)." -ForegroundColor White
    Write-Host "  3. Pon un punto de interrupcion: clic a la izquierda del numero de linea." -ForegroundColor White
    Write-Host "  4. F5, con ""$AndroidDepurarNombre""." -ForegroundColor White
    Write-Host "Para depurar otra version, vuelve a esta opcion: compila, instala y la deja esperando otra vez." -ForegroundColor Gray
    Write-Host "Si anades una libreria al proyecto, tambien: es cuando VS Code se entera." -ForegroundColor Gray
    exit 0
}
Write-Host "Para probar otra version: cambia el codigo y vuelve a ejecutar esto (Menu.bat, opcion 60)." -ForegroundColor Cyan
Write-Host "El telefono se queda abierto, asi que la proxima vez solo compila e instala." -ForegroundColor Gray
exit 0
