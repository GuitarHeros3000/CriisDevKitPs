#Requires -Version 5.1
<#
    Android: compilar y probar con Gradle (opciones 60 y 62), limpiar su cache
    (74) y compilar sin red.

    Parte de lib\Android.ps1, que es quien la carga (ver alli el orden).
#>

function Get-AndroidVariante {
    <#
        El nombre de la variante de Gradle: el sabor (product flavor) y el tipo
        juntos, devDebug o devRelease; sin sabor, solo el tipo (debug, release).
        Es el que llevan las tareas (assembleDevDebug) y el que busca la lista
        de clases para VS Code.
    #>
    param([string]$Sabor, [switch]$Release)
    $tipo = if ($Release) { 'Release' } else { 'Debug' }
    if (-not $Sabor) { return $tipo.ToLowerInvariant() }
    return $Sabor + $tipo
}

function ConvertTo-AndroidTareaVariante {
    <# La variante con la primera en mayuscula, como va dentro de una tarea: devDebug -> DevDebug. #>
    param([Parameter(Mandatory=$true)][string]$Variante)
    return $Variante.Substring(0, 1).ToUpperInvariant() + $Variante.Substring(1)
}

function Get-AndroidBuildTask {
    <#
        La tarea de Gradle: assembleDebug normalmente, assembleRelease con
        -Release. Con -Sabor (un product flavor), solo esa variante:
        assembleDevDebug. Sin el, assembleDebug compila las de depuracion de
        todos los sabores, que es mas lento y deja varias APK.

        Con -Modulo se acota al modulo de la app (:app:assembleDebug) en vez de
        lanzar el assembleDebug global del proyecto. Asi, en un proyecto con
        varios modulos, Gradle compila solo la app y lo que ella usa -arrastra
        sus dependencias el solo- y no los demas modulos (apps de ejemplo,
        librerias sueltas, variantes que no hacen falta). El resultado es el
        mismo APK, mas rapido.

        -Modulo es la carpeta del modulo relativa a la raiz (app, o apps\mobile
        anidado); se traduce a la ruta de Gradle (:app, :apps:mobile). Vacio
        -cuando el plugin de la app se aplica en la propia raiz- no acota: la
        tarea global ya es la del unico modulo.
    #>
    param([switch]$Release, [string]$Modulo, [string]$Sabor)
    $verbo = 'assemble' + (ConvertTo-AndroidTareaVariante -Variante (Get-AndroidVariante -Sabor $Sabor -Release:$Release))
    $m = ("$Modulo" -replace '/', '\').Trim('\')
    if (-not $m) { return $verbo }
    return ':' + ($m -replace '\\', ':') + ':' + $verbo
}

function Get-AndroidTestTask {
    <#
        La tarea de Gradle para las pruebas unitarias (de la variante debug: la
        rapida). Con -Sabor, las de ese sabor: testDevDebugUnitTest. Es tambien
        el nombre de la carpeta de sus resultados y de su informe.
    #>
    param([string]$Sabor)
    return 'test' + (ConvertTo-AndroidTareaVariante -Variante (Get-AndroidVariante -Sabor $Sabor)) + 'UnitTest'
}

function Get-AndroidTestSummary {
    <#
        Resume los resultados de las pruebas a partir del XML de JUnit que deja
        Gradle (build\test-results\...\*.xml). -Xml es el contenido de esos
        archivos. Devuelve Total, Fallos, Errores, Saltados y Fallidos (los
        nombres de los que fallaron, Clase.metodo).

        Se suma por <testsuite ... tests=".." failures=".." errors=".." skipped="..">,
        y los que fallaron son los <testcase> que llevan dentro un <failure> o un
        <error> (los que pasan son <testcase .../> sin cuerpo).
    #>
    param([AllowEmptyCollection()][string[]]$Xml = @())
    $total = 0; $fallos = 0; $errores = 0; $saltados = 0
    $fallidos = @()
    foreach ($x in $Xml) {
        if ([string]::IsNullOrWhiteSpace($x)) { continue }
        foreach ($ts in [regex]::Matches($x, '<testsuite\b[^>]*>')) {
            $a = $ts.Value
            $total += [int]([regex]::Match($a, 'tests="(\d+)"').Groups[1].Value)
            $fallos += [int]([regex]::Match($a, 'failures="(\d+)"').Groups[1].Value)
            $errores += [int]([regex]::Match($a, 'errors="(\d+)"').Groups[1].Value)
            $saltados += [int]([regex]::Match($a, 'skipped="(\d+)"').Groups[1].Value)
        }
        # El [^/>] final del grupo 1 excluye los <testcase .../> (los que pasan,
        # auto-cerrados): sin el, "[^>]*" se comia la "/" y una prueba que pasa
        # salia emparejada con el </testcase> del fallo siguiente.
        foreach ($tc in [regex]::Matches($x, '(?s)<testcase\b([^>]*[^/>])>(.*?)</testcase>')) {
            if ($tc.Groups[2].Value -match '<(failure|error)\b') {
                $attrs = $tc.Groups[1].Value
                $nombre = [regex]::Match($attrs, 'name="([^"]*)"').Groups[1].Value
                $clase = [regex]::Match($attrs, 'classname="([^"]*)"').Groups[1].Value
                $fallidos += $(if ($clase) { "$clase.$nombre" } else { $nombre })
            }
        }
    }
    return [PSCustomObject]@{ Total = $total; Fallos = $fallos; Errores = $errores; Saltados = $saltados; Fallidos = @($fallidos) }
}

function Get-AndroidApiForApp {
    <#
        La API del telefono para una app: Android 8 (26) es el minimo con el que
        trabaja el kit; si la app pide uno mas alto (su minSdk), ese, o no se
        podria instalar. Devuelve el numero como texto, para los nombres
        kit-apiNN.
    #>
    param([int]$MinSdk = 0)
    return "$(if ($MinSdk -gt 26) { $MinSdk } else { 26 })"
}

function Get-GradleUserHome {
    <#
        La carpeta de Gradle del usuario, la de su cache: GRADLE_USER_HOME si
        esta puesta (Gradle y Android Studio la respetan), y si no
        %USERPROFILE%\.gradle. En un solo sitio: limpiar la cache (74) usaba
        siempre la segunda, y con GRADLE_USER_HOME en otra carpeta borraba una
        cache que Gradle no usaba y dejaba la rota donde estaba.
    #>
    if (-not [string]::IsNullOrWhiteSpace($env:GRADLE_USER_HOME)) { return $env:GRADLE_USER_HOME }
    return (Join-Path $env:USERPROFILE '.gradle')
}

function Get-AndroidGradleCacheTargets {
    <#
        Las carpetas que "limpiar la cache de Gradle" borraria, de las que
        existen. Por defecto solo lo que se corrompe o se atasca: caches\ y
        daemon\ de la carpeta de Gradle (Get-GradleUserHome). Con -Proyecto,
        ademas el .gradle\ y los build\ (del proyecto y de sus modulos). Con
        -ConGradle, tambien wrapper\dists (las distribuciones de Gradle) -que NO
        se tocan por defecto: volver a bajar Gradle por el proxy de la empresa
        es lento-.
    #>
    param([string]$Proyecto, [switch]$ConGradle, [string]$GradleHome = (Get-GradleUserHome))

    $t = New-Object System.Collections.Generic.List[string]
    foreach ($sub in 'caches', 'daemon') {
        $p = Join-Path $GradleHome $sub
        if (Test-Path -LiteralPath $p) { [void]$t.Add($p) }
    }
    if ($ConGradle) {
        $p = Join-Path $GradleHome 'wrapper\dists'
        if (Test-Path -LiteralPath $p) { [void]$t.Add($p) }
    }
    if ($Proyecto) {
        $Proyecto = $Proyecto.TrimEnd('\')
        $g = Join-Path $Proyecto '.gradle'
        if (Test-Path -LiteralPath $g) { [void]$t.Add($g) }
        # El build\ del proyecto y el de cada modulo (un nivel), nunca uno que
        # cuelgue de .gradle\.
        foreach ($b in @(Get-ChildItem -LiteralPath $Proyecto -Directory -Recurse -Depth 1 -Filter 'build' -ErrorAction SilentlyContinue |
                    Where-Object { $_.FullName -notmatch '\\\.gradle\\' })) {
            [void]$t.Add($b.FullName)
        }
    }
    return $t.ToArray()
}

function Get-GradleDaemons {
    <#
        Los daemon de Gradle en marcha: java.exe cuya linea de comandos es la de
        un daemon de Gradle. Todos, tambien los de Android Studio: por eso
        limpiar la cache lo dice antes de preguntar.
    #>
    return @(Get-CimInstance Win32_Process -Filter "Name='java.exe' or Name='javaw.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -match 'GradleDaemon|org\.gradle\.launcher\.daemon' })
}

function Stop-GradleDaemons {
    <#
        Para los daemon de Gradle en marcha (Get-GradleDaemons): bloquean los
        archivos de la cache y no dejarian borrarla. Devuelve cuantos cerro.
    #>
    $procs = @(Get-GradleDaemons)
    foreach ($p in $procs) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
    if ($procs.Count) { Wait-Process -Id @($procs | ForEach-Object { $_.ProcessId }) -Timeout 10 -ErrorAction SilentlyContinue }
    return @($procs).Count
}

function Clear-AndroidGradleCache {
    <#
        Borra la cache de Gradle (ver Get-AndroidGradleCacheTargets), tras parar
        los daemon que la tienen bloqueada. La siguiente compilacion vuelve a
        resolver las dependencias (las baja otra vez, por el proxy si lo hay);
        las distribuciones de Gradle se conservan salvo -ConGradle.

        Devuelve Borradas, NoSePudo (lo que algo tenia abierto), LiberadoMb y
        DaemonsParados.

        Borra tambien las notas de --offline (-NotasOffline): sin la cache, lo
        que decian que ya estaba bajado ya no lo esta.
    #>
    param([string]$Proyecto, [switch]$ConGradle, [string]$GradleHome = (Get-GradleUserHome),
          [string]$NotasOffline = $AndroidOfflineNotas)
    Remove-Item -LiteralPath $NotasOffline -Force -ErrorAction SilentlyContinue

    $parados = Stop-GradleDaemons
    $targets = @(Get-AndroidGradleCacheTargets -Proyecto $Proyecto -ConGradle:$ConGradle -GradleHome $GradleHome)
    $bytes = 0
    foreach ($d in $targets) {
        $bytes += (@(Get-ChildItem -LiteralPath $d -Recurse -File -Force -ErrorAction SilentlyContinue) | Measure-Object -Property Length -Sum).Sum
    }
    $borradas = @(); $quedan = @()
    foreach ($d in $targets) {
        try { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction Stop; $borradas += $d }
        catch { $quedan += $d }
    }
    return [PSCustomObject]@{
        Borradas       = $borradas
        NoSePudo       = $quedan
        LiberadoMb     = [math]::Round($bytes / 1MB, 0)
        DaemonsParados = $parados
    }
}

# --------------------------------------------------------------------------
# Start-AndroidApp: de la carpeta del proyecto a la app abierta en el telefono
# --------------------------------------------------------------------------

function Get-AndroidAppPlan {
    <#
        Que necesita un proyecto (lo que devuelve Get-AndroidProjectInfo) para
        compilarse y abrirse en el telefono de -Api, y que falta de eso en este
        equipo. Solo mira el disco: sin red, y en un segundo, para que la
        segunda vez no haga falta ni leer el indice de Google.

        Devuelve JdkMayor, Jdk (la ruta, o $null), BuildTools, Faltan (para
        decirlo) y SetupArgs (lo que hay que pasarle a Setup-AndroidEnv).
    #>
    param([Parameter(Mandatory=$true)]$Info, [string]$Api = '26', [switch]$SoloCompilar, [switch]$Usb, [string]$Sdk = $AndroidSdk)

    # Con -Usb (telefono de verdad) o -SoloCompilar no hace falta el emulador ni
    # su telefono virtual; adb y lo de compilar, si.
    $sinEmulador = $SoloCompilar -or $Usb

    $req = Get-AgpRequirements -Agp $Info.Agp
    $jdkMayor = if ($req) { $req.Jdk } else { 17 }
    $bt = if ($Info.BuildTools) { $Info.BuildTools } elseif ($req) { $req.BuildTools } else { $null }
    $inst = @{}
    foreach ($p in @(Get-InstalledAndroidPackages -Sdk $Sdk)) { $inst[$p.Path] = $true }

    $faltan = @()
    $jdk = if ($jdkMayor -lt 17) { Get-KitJdkForAndroid -Mayor $jdkMayor } else { Get-KitJdkForAndroid }
    if (-not $jdk) { $faltan += "el JDK $jdkMayor" }
    if (-not $inst['platform-tools']) { $faltan += 'adb (platform-tools)' }
    if ($Info.CompileSdk) {
        if (-not ($inst["platforms;android-$($Info.CompileSdk)"] -or $inst["platforms;android-$($Info.CompileSdk).0"])) { $faltan += "la plataforma android-$($Info.CompileSdk)" }
    }
    elseif (-not @($inst.Keys | Where-Object { $_ -like 'platforms;*' }).Count) { $faltan += 'una plataforma' }
    if ($bt -and -not $inst["build-tools;$bt"]) { $faltan += "las build-tools $bt" }
    if (-not $sinEmulador) {
        if (-not $inst['emulator']) { $faltan += 'el emulador' }
        if (-not @($inst.Keys | Where-Object { $_ -match "^system-images;android-$([regex]::Escape($Api))(\.0)?;default;(x86_64|x86)$" }).Count) { $faltan += "Android API $Api para el telefono" }
        if ((Get-AndroidAvds) -notcontains "kit-api$Api") { $faltan += "el telefono kit-api$Api" }
    }

    $a = @{}
    if ($Info.CompileSdk) { $a['Plataforma'] = $Info.CompileSdk }
    if ($bt) { $a['BuildTools'] = $bt }
    if ($jdkMayor -lt 17) { $a['Jdk'] = $jdkMayor }
    if (-not $sinEmulador) { $a['Emulador'] = $true; $a['Api'] = $Api }
    $a['SinResumen'] = $true
    return [PSCustomObject]@{ JdkMayor = $jdkMayor; Jdk = $jdk; BuildTools = $bt; Faltan = $faltan; SetupArgs = $a }
}

function Select-GradleLine {
    <#
        Si una linea de la salida de Gradle se ensena o es ruido conocido. Un
        AGP de antes de 2020 se queja de cada paquete del SDK de ahora con una
        traza de un centenar de lineas (campos base-extension y extension-level
        que no conocia) y compila igual: asustaba y escondia lo que importa.

        Devuelve la linea, $null si es ruido, o un aviso de una linea la primera
        vez que oculta algo. -Estado guarda entre llamadas si se esta dentro de
        una de esas trazas. Las trazas de un error de verdad se ensenan: solo
        se ocultan las que empiezan por una de esas quejas.
    #>
    param([AllowEmptyString()][string]$Linea, [Parameter(Mandatory=$true)][hashtable]$Estado)

    # La red de la empresa abre el HTTPS con su propio certificado y el Java
    # del proyecto no lo conoce: el wrapper de Gradle suelta una traza de
    # treinta lineas. Se marca, para que Start-AndroidApp lo arregle y vuelva a
    # intentarlo, y se resume en una linea.
    if ($Linea -match 'PKIX path building failed|SunCertPathBuilderException|unable to find valid certification path') {
        $Estado.EnTraza = $true
        $Estado.Traza = 'certificado'
        if (-not $Estado.Certificado) {
            $Estado.Certificado = $true
            return '  (La red abre el HTTPS con un certificado de la empresa que el Java del proyecto no conoce: se arregla abajo.)'
        }
        return $null
    }

    $campo = '(base-extension|extension-level)'
    $ruido = ($Linea -match '^Mapping new ns http://schemas\.android\.com/') -or
             ($Linea -match "cvc-complex-type\.2\.4\.a.*$campo") -or
             ($Linea -match "(elemento inesperado|unexpected element) \(URI:`"`", local:`"$campo`"\)")
    if ($Linea -match "SAXParseException.*$campo") { $ruido = $true; $Estado.EnTraza = $true; $Estado.Traza = 'sdk' }
    elseif ($Estado.EnTraza) {
        if ($Linea -match '^\s+at |^\s*\.\.\. \d+ more|^\s*$|^Caused by: .*(Validator|CertPath|SSLHandshake)') {
            # La del certificado ya se aviso con lo suyo: sin el otro aviso.
            if ($Estado.Traza -eq 'certificado') { return $null }
            $ruido = $true
        }
        else { $Estado.EnTraza = $false }
    }
    if (-not $ruido) { return $Linea }
    if (-not $Estado.Avisado) {
        $Estado.Avisado = $true
        return '  (El plugin de Android de este proyecto no conoce el formato del SDK de ahora y lo avisa con trazas largas. No afecta: se ocultan.)'
    }
    return $null
}

function Get-AndroidGradleOpts {
    <#
        Las opciones de Gradle (GRADLE_OPTS) con o sin daemon. Por defecto SIN:
        el daemon se queda vivo en segundo plano entre compilaciones y la
        primera vez que arranca puede hacer saltar el aviso del firewall para
        java.exe. -ConDaemon lo enciende: la segunda compilacion y las siguientes
        son bastante mas rapidas (no rearranca la JVM de Gradle), a cambio de ese
        posible aviso y de un java.exe que se queda en memoria. Para quien
        compila muchas veces seguidas y su firewall se lo permite.
    #>
    param([switch]$ConDaemon)
    return "$AndroidGradleOptsBase -Dorg.gradle.daemon=$(if ($ConDaemon) { 'true' } else { 'false' })"
}

function Invoke-AndroidGradle {
    <#
        El gradlew del proyecto con el JDK que se le diga y el mismo entorno
        que android-shell.bat: con el proxy del kit y, por defecto, sin daemon
        (sin avisos del firewall). Con -ConDaemon enciende el daemon (modo
        rapido). Cada linea de la salida va a -Linea. Deja las variables del
        proceso como estaban. Devuelve el codigo de salida, o $null si el
        proyecto no trae gradlew.bat.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)][string]$Jdk,
        [string]$Sdk = $AndroidSdk,
        [Parameter(Mandatory=$true)][string[]]$Argumentos,
        [Parameter(Mandatory=$true)][scriptblock]$Linea,
        [switch]$ConDaemon
    )

    $gw = Join-Path $Proyecto 'gradlew.bat'
    if (-not (Test-Path -LiteralPath $gw)) { return $null }

    $entorno = Get-AndroidEnvironment -Sdk $Sdk -Jdk $Jdk
    $nombres = @($entorno.Variables.Keys) + @('GRADLE_OPTS', 'PATH')
    $previo = @{}
    foreach ($k in $nombres) { $previo[$k] = [Environment]::GetEnvironmentVariable($k, 'Process') }
    $salida = 1
    try {
        foreach ($k in $entorno.Variables.Keys) { Set-Item -LiteralPath "Env:\$k" -Value $entorno.Variables[$k] }
        $env:PATH = (@($entorno.Rutas) -join ';') + ';' + $env:PATH
        $env:GRADLE_OPTS = ("$(Get-AndroidGradleOpts -ConDaemon:$ConDaemon) $(Get-GradleProxyProps)").Trim()

        # Continue y no Stop: la salida de error de Gradle llega como registros
        # de error de PowerShell, y con Stop el primero cortaria la compilacion.
        $eap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        Push-Location -LiteralPath $Proyecto
        try {
            & $gw @Argumentos 2>&1 | ForEach-Object { & $Linea "$_" } | Out-Null
            $salida = $LASTEXITCODE
        }
        finally { Pop-Location; $ErrorActionPreference = $eap }
    }
    finally {
        foreach ($k in $nombres) { [Environment]::SetEnvironmentVariable($k, $previo[$k], 'Process') }
    }
    return $salida
}

function Get-GradleWarnings {
    <#
        Los avisos del compilador en la salida de una compilacion: las
        deprecaciones y warnings de Kotlin (lineas "w: ..."), de javac
        ("warning:" y los "Note: ... deprecated API") y de Gradle ("Deprecated
        Gradle features..."). Devuelve Total y Lineas (sin repetir), para
        resumirlos tras compilar sin tener que rebuscar en la salida.

        No cuenta como aviso una compilacion fallida (eso lo dice el error): solo
        los avisos de algo que compilo igual.
    #>
    param([AllowEmptyString()][string]$Texto)
    $patrones = @(
        '^w: ',                               # Kotlin: "w: file://...: ..."
        '^warning:',                          # javac
        '(?i)(use|override)s? .*deprecated',  # javac: "Note: ... use(s)/override(s) ... a deprecated API"
        '(?i)deprecated gradle features',     # Gradle
        '(?i)has been deprecated and .*scheduled to be removed'
    )
    $lineas = @()
    foreach ($l in @("$Texto" -split "`r?`n")) {
        $t = $l.Trim()
        if (-not $t) { continue }
        foreach ($p in $patrones) { if ($t -match $p) { $lineas += $t; break } }
    }
    $uniq = @($lineas | Select-Object -Unique)
    return [PSCustomObject]@{ Total = $uniq.Count; Lineas = $uniq }
}

function Get-GradleErrorHint {
    <#
        Un consejo en lenguaje claro para un fallo conocido de Gradle, mirando
        la salida de la compilacion, o $null si no se reconoce. Los mensajes de
        Gradle no suelen decir la causa de forma util; esto traduce los mas
        habituales, como ya se hace con PKIX y base-extension. Devuelve el
        primero que encaje.
    #>
    param([AllowEmptyString()][string]$Texto)
    if ([string]::IsNullOrEmpty($Texto)) { return $null }

    $reglas = [ordered]@{
        'SDK location not found|Define a valid SDK location' =
            "Gradle no encuentra el SDK de Android. El kit pone ANDROID_HOME; si falla, vuelve a instalar Android (la opcion de instalar) o revisa con el Diagnostico que ANDROID_HOME apunte al SDK del kit."
        'Failed to find Build Tools|Install Build-Tools|requires Build Tools' =
            "Faltan unas build-tools que el proyecto pide. Instalalas indicando su version con  -BuildTools <la version que diga>."
        'Unsupported class file major version|compiled by a more recent version of the Java|invalid source release|Could not determine java version' =
            "No cuadra la version de Java con la de Gradle/AGP del proyecto. El kit elige el JDK por el AGP; si el proyecto mezcla versiones, revisa su AGP y su wrapper de Gradle."
        'Minimum supported Gradle version|requires Gradle' =
            "La version de Gradle del wrapper del proyecto no cuadra con su plugin de Android (AGP). Eso lo fija el proyecto (gradle-wrapper.properties)."
        'Could not resolve|Could not find [a-z]|Could not download|Could not GET|status code 4\d\d' =
            "No pudo bajar una dependencia. Puede ser la red o el proxy de la empresa (mira si hay PKIX arriba) o que el repositorio no la tenga. El detalle esta tras 'What went wrong'."
        'Duplicate class|more than one file was found with OS independent path' =
            "Dos librerias del proyecto traen la misma clase (conflicto de dependencias). Es cosa del proyecto, no del kit."
        'No space left on device|not enough space|not enough disk space' =
            "Sin espacio en disco. Libera algo (la opcion 74 limpia la cache de Gradle) y reintenta."
        'error: failed to compile|resource .* not found|AAPT' =
            "Un error en los recursos (layouts, strings...) del proyecto. El detalle esta arriba, en la tarea process...Resources."
    }
    foreach ($p in $reglas.Keys) {
        if ($Texto -match $p) { return $reglas[$p] }
    }
    return $null
}

function Get-GradleErrorLocations {
    <#
        Los sitios (archivo:linea) de los primeros errores del compilador en la
        salida de una compilacion fallida, para ir directo al fallo en vez de
        rebuscar en la salida. Reconoce los de Kotlin ("e: file:///C:/...Foo.kt:12:5
        ..."), los de javac ("C:\...\Foo.java:12: error: ...") y los de recursos
        y AAPT ("C:\...\layout\main.xml:5: error: ..."). Devuelve una lista
        "archivo:linea" sin repetir, como mucho -Max (5 por defecto), con las
        barras normalizadas a \ para que la consola las deje clicar.
    #>
    param([AllowEmptyString()][string]$Texto, [int]$Max = 5)
    $sitios = @()
    foreach ($l in @("$Texto" -split "`r?`n")) {
        $t = $l.Trim()
        if (-not $t) { continue }
        $f = $null; $n = $null
        # Kotlin: "e: [file:///]<ruta>.kt:LINEA[:COL] ..."
        $mk = [regex]::Match($t, '^e:\s*(?:file:/{0,3})?([A-Za-z]:[\\/][^:]*?\.(?:kt|kts)):(\d+)')
        if ($mk.Success) { $f = $mk.Groups[1].Value; $n = $mk.Groups[2].Value }
        else {
            # javac / AAPT / recursos: "<ruta>.(java|kt|xml):LINEA[:COL][:] error"
            $mj = [regex]::Match($t, '([A-Za-z]:[\\/][^:]*?\.(?:java|kt|kts|xml)):(\d+)(?::\d+)?:?\s*(?i:error)')
            if ($mj.Success) { $f = $mj.Groups[1].Value; $n = $mj.Groups[2].Value }
        }
        if ($f) { $sitios += ('{0}:{1}' -f ($f -replace '/', '\'), $n) }
    }
    return @($sitios | Select-Object -Unique | Select-Object -First $Max)
}

function Get-AndroidGradleAceleracion {
    <#
        Lo que se le anade a gradlew al compilar para que tarde menos:
          --build-cache  reutiliza lo ya compilado (en la cache de Gradle del
                         usuario, que Gradle limpia sola) aunque se limpie el
                         proyecto o se cambie de rama y se vuelva;
          --parallel     compila los modulos a la vez. Como mucho los 2 procesos
                         de org.gradle.workers.max (AndroidGradleOptsBase), asi
                         que no sube el tope de memoria.

        Solo los que no decida ya un gradle.properties, el del proyecto o el del
        usuario (-GradleHome: GRADLE_USER_HOME o %USERPROFILE%\.gradle), con
        org.gradle.caching u org.gradle.parallel, a true o a false: una opcion de
        la linea de comandos los pisaria, y quien los apaga sabra por que. Los
        dos existen en todos los Gradle que pide un AGP del kit (3.2 o mas).
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [string]$GradleHome)
    if (-not $GradleHome) { $GradleHome = Get-GradleUserHome }
    $texto = ''
    foreach ($f in @((Join-Path $Proyecto 'gradle.properties'), (Join-Path $GradleHome 'gradle.properties'))) {
        if (Test-Path -LiteralPath $f -PathType Leaf) { $texto += [IO.File]::ReadAllText($f) + "`n" }
    }
    # Un .properties admite "clave=valor", "clave: valor" y "clave valor"; las
    # lineas que empiezan por # o ! son comentarios.
    $a = @()
    if ($texto -notmatch '(?m)^[ \t]*org\.gradle\.caching[ \t]*[=: \t]') { $a += '--build-cache' }
    if ($texto -notmatch '(?m)^[ \t]*org\.gradle\.parallel[ \t]*[=: \t]') { $a += '--parallel' }
    return $a
}

function Invoke-AndroidBuild {
    <#
        Compila con Invoke-AndroidGradle, ensenando la salida segun sale pero
        sin el ruido de Select-GradleLine, y con la cache de compilacion y los
        modulos en paralelo (Get-AndroidGradleAceleracion). Devuelve Ok, Codigo, Certificado (si
        fallo por el certificado de la red de la empresa) y Salida (lo que se
        mostro, para traducir el error con Get-GradleErrorHint), o $null si el
        proyecto no trae gradlew.bat.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)][string]$Jdk,
        [string]$Sdk = $AndroidSdk,
        [string]$Tarea = 'assembleDebug',
        [switch]$ConDaemon,
        [switch]$Offline
    )

    $estado = @{ EnTraza = $false; Avisado = $false; Certificado = $false }
    $lineas = New-Object System.Collections.Generic.List[string]
    $argumentos = @($Tarea, '--console=plain') + @(Get-AndroidGradleAceleracion -Proyecto $Proyecto)
    if ($Offline) { $argumentos += '--offline' }
    $codigo = Invoke-AndroidGradle -Proyecto $Proyecto -Jdk $Jdk -Sdk $Sdk -ConDaemon:$ConDaemon -Argumentos $argumentos -Linea {
        param($l)
        $v = Select-GradleLine -Linea $l -Estado $estado
        if ($null -ne $v) { Write-Host $v; [void]$lineas.Add($v) }
    }
    if ($null -eq $codigo) { return $null }
    $salida = (@($lineas | Select-Object -Last 400) -join "`n")
    return [PSCustomObject]@{ Ok = ($codigo -eq 0); Codigo = $codigo; Certificado = $estado.Certificado; Salida = $salida }
}

# --------------------------------------------------------------------------
# Compilar sin red (--offline) cuando no cambio nada de las dependencias
# --------------------------------------------------------------------------

function Get-AndroidDependencyFiles {
    <#
        Los archivos de un proyecto de Gradle que deciden sus dependencias y sus
        plugins: los *.gradle / *.gradle.kts (settings y el build de cada modulo),
        gradle.properties, los *.versions.toml (catalogo de versiones) y
        gradle-wrapper.properties. En buildSrc\ y build-logic\ TAMBIEN su codigo
        (.kt/.java/.groovy): ahi se suelen declarar las dependencias en proyectos
        con plugins propios.

        No entra en build\, .gradle\, .git\, .idea\, .vscode\, node_modules\ ni
        .cxx\ (salida y herramientas), ni en src\ de los modulos (el codigo de la
        app no cambia las dependencias, y es lo que mas archivos tiene). Hasta
        -Profundidad niveles de modulos.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [int]$Profundidad = 4)
    $fuera = @('build', '.gradle', '.git', '.idea', '.vscode', 'node_modules', '.cxx')
    $res = New-Object System.Collections.Generic.List[string]
    $pend = New-Object System.Collections.Generic.Queue[object]
    $pend.Enqueue(@($Proyecto.TrimEnd('\'), 0, $false))
    while ($pend.Count -gt 0) {
        $dir, $nivel, $logica = $pend.Dequeue()
        foreach ($f in [IO.Directory]::GetFiles($dir)) {
            $n = [IO.Path]::GetFileName($f)
            if ($n -match '\.gradle(\.kts)?$' -or $n -eq 'gradle.properties' -or $n -eq 'gradle-wrapper.properties' -or
                $n -match '\.versions\.toml$' -or ($logica -and $n -match '\.(kt|java|groovy)$')) { $res.Add($f) }
        }
        if ($nivel -ge $Profundidad -and -not $logica) { continue }
        foreach ($d in [IO.Directory]::GetDirectories($dir)) {
            $dn = [IO.Path]::GetFileName($d)
            if ($fuera -contains $dn) { continue }
            $esLogica = $logica -or ($nivel -eq 0 -and @('buildSrc', 'build-logic') -contains $dn)
            if ($dn -eq 'src' -and -not $esLogica) { continue }
            $pend.Enqueue(@($d, ($nivel + 1), $esLogica))
        }
    }
    $arr = $res.ToArray()
    [Array]::Sort($arr, [StringComparer]::OrdinalIgnoreCase)
    return $arr
}

function Get-AndroidDependencyFingerprint {
    <#
        Una huella (SHA-256) del contenido de Get-AndroidDependencyFiles y de la
        tarea: assembleDebug, assembleRelease y las pruebas resuelven
        dependencias distintas, asi que cada una lleva la suya. Por CONTENIDO, no
        por fecha: un git checkout cambia las fechas sin cambiar nada.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [Parameter(Mandatory=$true)][string]$Tarea)
    $raiz = $Proyecto.TrimEnd('\')
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("tarea=$Tarea`n")
    foreach ($f in @(Get-AndroidDependencyFiles -Proyecto $raiz)) {
        $rel = $f.Substring($raiz.Length).TrimStart('\').ToLowerInvariant()
        [void]$sb.Append("$rel=$((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash)`n")
    }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($sb.ToString()))) -replace '-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Get-AndroidOfflineNota {
    <#
        La nota de -Proyecto y -Tarea: Huella y Fecha (UTC) de su ultima
        compilacion con red que salio bien, o $null. Cada linea del archivo es
        "proyecto<TAB>tarea<TAB>huella<TAB>fecha".
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)][string]$Tarea,
        [string]$Archivo = $AndroidOfflineNotas
    )
    if (-not (Test-Path -LiteralPath $Archivo)) { return $null }
    $clave = "$($Proyecto.TrimEnd('\').ToLowerInvariant())`t$Tarea`t"
    foreach ($l in [IO.File]::ReadAllLines($Archivo)) {
        if (-not $l.StartsWith($clave, [StringComparison]::Ordinal)) { continue }
        $p = $l.Substring($clave.Length).Split("`t")
        if ($p.Count -lt 2) { return $null }
        $fecha = [datetime]::MinValue
        if (-not [datetime]::TryParse($p[1], [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]'AdjustToUniversal,AssumeUniversal', [ref]$fecha)) { return $null }
        return [PSCustomObject]@{ Huella = $p[0]; Fecha = $fecha }
    }
    return $null
}

function Set-AndroidOfflineNota {
    <# Apunta (o con -Quitar, borra) la nota de -Proyecto y -Tarea, sin tocar las demas. #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)][string]$Tarea,
        [string]$Huella,
        [datetime]$Fecha = [datetime]::UtcNow,
        [switch]$Quitar,
        [string]$Archivo = $AndroidOfflineNotas
    )
    $clave = "$($Proyecto.TrimEnd('\').ToLowerInvariant())`t$Tarea`t"
    $otras = @()
    if (Test-Path -LiteralPath $Archivo) {
        $otras = @([IO.File]::ReadAllLines($Archivo) | Where-Object { $_ -and -not $_.StartsWith($clave, [StringComparison]::Ordinal) })
    }
    elseif ($Quitar) { return }
    $todas = @($otras)
    if (-not $Quitar) { $todas += "$clave$Huella`t$($Fecha.ToUniversalTime().ToString('o'))" }
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    [IO.File]::WriteAllLines($Archivo, [string[]]$todas)
}

function Test-AndroidGradleOffline {
    <#
        Si se puede compilar con --offline: la huella de ahora es la de la nota
        (no cambio nada de las dependencias) y la nota tiene menos de -MaxHoras.
        Pasado ese tiempo se vuelve a ir con red una vez, como haria Gradle con las
        versiones dinamicas (1.+) y los -SNAPSHOT, que guarda 24 h. Una nota "del
        futuro" (reloj cambiado) no vale.
    #>
    param(
        [AllowEmptyString()][string]$Huella,
        $Nota,
        [datetime]$Ahora = [datetime]::UtcNow,
        [int]$MaxHoras = $AndroidOfflineMaxHoras
    )
    if ([string]::IsNullOrEmpty($Huella) -or -not $Nota) { return $false }
    if ($Nota.Huella -ne $Huella) { return $false }
    $horas = ($Ahora.ToUniversalTime() - $Nota.Fecha.ToUniversalTime()).TotalHours
    return ($horas -ge 0 -and $horas -lt $MaxHoras)
}

function Test-GradleOfflineMiss {
    <#
        Si una compilacion con --offline fallo porque a la cache de Gradle le
        faltaba algo (y no por el codigo): entonces se repite con red. Gradle lo
        dice con "No cached version of ... available for offline mode" o, para un
        plugin, "was not found in any of the following sources".
    #>
    param([AllowEmptyString()][string]$Texto)
    return ("$Texto" -match '(?i)available for offline mode|No cached version|Could not resolve all|Could not resolve [\w.\-]+:[\w.\-]+|was not found in any of the following sources|Could not download')
}

function Invoke-AndroidBuildOfflineSiPuede {
    <#
        Invoke-AndroidBuild, pero con --offline si no cambio nada de lo que decide
        las dependencias desde la ultima compilacion CON red que salio bien (ver
        Get-AndroidDependencyFingerprint y Test-AndroidGradleOffline). Asi no se
        consulta ningun repositorio: mas rapido por el proxy de la empresa, y
        compila igual sin red o sin VPN.

        Si con --offline faltaba algo en la cache (Test-GradleOfflineMiss), se
        repite con red, sin que haya que hacer nada. Un error del codigo NO se
        repite: saldria igual. -ConRed fuerza la red (p. ej. para refrescar un
        -SNAPSHOT). Devuelve lo de Invoke-AndroidBuild mas Offline (si la que vale
        fue sin red), o $null si el proyecto no trae gradlew.bat.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)][string]$Jdk,
        [string]$Sdk = $AndroidSdk,
        [string]$Tarea = 'assembleDebug',
        [switch]$ConDaemon,
        [switch]$ConRed,
        [string]$Notas = $AndroidOfflineNotas
    )
    # Si la huella no se puede sacar (una carpeta sin permiso...), se compila con
    # red como siempre y sin nota: esto es para ir mas rapido, nunca para fallar.
    $huella = ''
    try { $huella = Get-AndroidDependencyFingerprint -Proyecto $Proyecto -Tarea $Tarea } catch { }
    $offline = (-not $ConRed) -and (Test-AndroidGradleOffline -Huella $huella -Nota (Get-AndroidOfflineNota -Proyecto $Proyecto -Tarea $Tarea -Archivo $Notas))
    if ($offline) { Write-Log "  Sin cambios en las dependencias: sin consultar la red (--offline)." "INFO" }

    $r = Invoke-AndroidBuild -Proyecto $Proyecto -Jdk $Jdk -Sdk $Sdk -Tarea $Tarea -ConDaemon:$ConDaemon -Offline:$offline
    if (-not $r) { return $null }

    if ($offline -and -not $r.Ok -and (Test-GradleOfflineMiss -Texto $r.Salida)) {
        Write-Log "  A la cache de Gradle le faltaba algo: otra vez, con red..." "WARN"
        Set-AndroidOfflineNota -Proyecto $Proyecto -Tarea $Tarea -Quitar -Archivo $Notas
        $offline = $false
        $r = Invoke-AndroidBuild -Proyecto $Proyecto -Jdk $Jdk -Sdk $Sdk -Tarea $Tarea -ConDaemon:$ConDaemon
        if (-not $r) { return $null }
    }

    # Solo una compilacion CON red que salio bien deja nota (y la fecha es la de
    # esa): una sin red no demuestra que lo de la red siga igual.
    if ($r.Ok -and -not $offline -and $huella) {
        try { Set-AndroidOfflineNota -Proyecto $Proyecto -Tarea $Tarea -Huella $huella -Archivo $Notas } catch { }
    }
    $r | Add-Member -NotePropertyName Offline -NotePropertyValue $offline -Force
    return $r
}
