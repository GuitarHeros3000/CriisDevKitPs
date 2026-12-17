#Requires -Version 5.1
<#
    Pruebas de lib\Android.ps1: la app. Compilarla (lo que pide cada AGP, --offline,
    la cache de compilacion, el daemon, los errores de Gradle, limpiar su cache),
    arrancarla (60), depurarla en VS Code, su registro y su ultimo crash, abrir un
    enlace en ella (67) y medirla (77).

    Las demas de Android, en los otros tests\Android*.Tests.ps1 (partidas por
    temas: con Run-Tests -Paralelo cada una va en su proceso); lo que comparten, en
    tests\Android.Comun.ps1.
#>

$RaizTmp = Join-Path ([IO.Path]::GetTempPath()) ("android-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $RaizTmp -Force | Out-Null
. (Join-Path $PSScriptRoot "Android.Comun.ps1")

Describe "Lo que pide cada version de AGP" {

    # Los valores salen de los JAR de AGP; aqui se comprueba que la tabla se
    # lee bien en sus bordes, que es donde se equivoca uno al escribirla.
    $casos = @(
        @{ Agp = '3.4.2';  BT = '28.0.3'; Jdk = 8 }
        @{ Agp = '4.1.3';  BT = '29.0.2'; Jdk = 8 }
        @{ Agp = '4.2.2';  BT = '30.0.2'; Jdk = 8 }
        @{ Agp = '7.0.4';  BT = '30.0.2'; Jdk = 11 }
        @{ Agp = '7.4.2';  BT = '30.0.3'; Jdk = 11 }
        @{ Agp = '8.0.2';  BT = '30.0.3'; Jdk = 17 }
        @{ Agp = '8.1.4';  BT = '33.0.1'; Jdk = 17 }
        @{ Agp = '8.7.3';  BT = '34.0.0'; Jdk = 17 }
        @{ Agp = '8.13.2'; BT = '35.0.0'; Jdk = 17 }
        @{ Agp = '9.5.1';  BT = '36.0.0'; Jdk = 17 }
    )
    foreach ($c in $casos) {
        It "AGP $($c.Agp): build-tools $($c.BT) y JDK $($c.Jdk)" {
            $r = Get-AgpRequirements -Agp $c.Agp
            "$($r.BuildTools) $($r.Jdk)" | Should Be "$($c.BT) $($c.Jdk)"
        }
    }

    It "antes de la 3.2 no se fija build-tools, y el JDK es el 8" {
        $r = Get-AgpRequirements -Agp '3.1.4'
        $r.BuildTools | Should BeNullOrEmpty
        $r.Jdk | Should Be 8
    }

    It "una version que no se entiende no pide nada" {
        Get-AgpRequirements -Agp 'libs.versions.agp' | Should BeNullOrEmpty
        Get-AgpRequirements -Agp '' | Should BeNullOrEmpty
    }

    It "las build-tools por defecto son las del AGP mas nuevo de la tabla" {
        $AndroidBuildToolsAgp | Should Be $AndroidAgpRequisitos[0].BuildTools
    }
}

Describe "La salida de Gradle, sin el ruido de los proyectos antiguos" {

    # Tal cual lo escribe AGP 3.4 con el SDK de ahora (recortado).
    $ruidoso = @(
        '> Configure project :app'
        'Mapping new ns http://schemas.android.com/sdk/android/repo/repository2/03 to old ns http://schemas.android.com/sdk/android/repo/repository2/01'
        "cvc-complex-type.2.4.a: Se ha encontrado contenido no valido a partir del elemento 'base-extension'. Se esperaba uno de '{layoutlib}'.:"
        "org.xml.sax.SAXParseException; lineNumber: 153; columnNumber: 23; cvc-complex-type.2.4.a: Se ha encontrado contenido no valido a partir del elemento 'base-extension'."
        '        at com.sun.org.apache.xerces.internal.util.ErrorHandlerWrapper.createSAXParseException(ErrorHandlerWrapper.java:204)'
        '        at java.lang.Thread.run(Thread.java:750)'
        ''
        'elemento inesperado (URI:"", local:"base-extension"). Los elementos esperados son <{}codename>,<{}layoutlib>,<{}api-level>'
        ''
        '> Task :app:compileDebugJavaWithJavac'
        'BUILD SUCCESSFUL in 4m 18s'
    )

    function Filtrar([string[]]$Lineas) {
        $e = @{ EnTraza = $false; Avisado = $false }
        return @($Lineas | ForEach-Object { Select-GradleLine -Linea $_ -Estado $e } | Where-Object { $null -ne $_ })
    }

    It "se queda lo que importa, con un aviso de una linea en lugar de la traza" {
        $v = Filtrar $ruidoso
        $v -contains '> Configure project :app' | Should Be $true
        $v -contains '> Task :app:compileDebugJavaWithJavac' | Should Be $true
        $v -contains 'BUILD SUCCESSFUL in 4m 18s' | Should Be $true
        @($v | Where-Object { $_ -match 'base-extension|Mapping new ns|^\s+at ' }).Count | Should Be 0
        @($v | Where-Object { $_ -match 'No afecta' }).Count | Should Be 1
    }

    # Lo que no se puede perder: si el build falla de verdad, su traza.
    It "la traza de un error de verdad se ensena entera" {
        $v = Filtrar @('* What went wrong:', 'java.lang.RuntimeException: algo de verdad', '        at com.ejemplo.Clase.metodo(Clase.java:10)', 'BUILD FAILED in 3s')
        $v -contains '        at com.ejemplo.Clase.metodo(Clase.java:10)' | Should Be $true
        @($v | Where-Object { $_ -match 'No afecta' }).Count | Should Be 0
        $v.Count | Should Be 4
    }
}

Describe "Start-AndroidApp: que falta y donde quedo la app" {

    $AndroidRoot = Join-Path $RaizTmp 'app-plan'
    $sdk = Join-Path $AndroidRoot 'sdk'
    $AndroidAvdHome = Join-Path $RaizTmp 'app-plan-avd'
    $WorkspaceRoot = Join-Path $RaizTmp 'app-plan-ws'
    New-Item -ItemType Directory -Path (Join-Path $WorkspaceRoot 'Java\jdk-8\bin') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $WorkspaceRoot 'Java\jdk-8\bin\java.exe'), '')
    function Instalado2 { param([string]$Path)
        $c = Get-AndroidPackageFolder -Sdk $sdk -Path $Path
        New-Item -ItemType Directory -Path $c -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $c 'package.xml'), "<ns2:repository xmlns:ns2=`"x`"><localPackage path=`"$Path`"><revision><major>1</major></revision></localPackage></ns2:repository>")
    }
    $viejo = [PSCustomObject]@{ Agp = '3.4.2'; CompileSdk = '28'; MinSdk = '21'; BuildTools = $null; Fuente = 'app\build.gradle' }

    It "un proyecto de AGP 3.4 en un equipo vacio: falta todo, y se pide con el JDK 8" {
        $p = Get-AndroidAppPlan -Info $viejo -Api '26' -Sdk $sdk
        $p.JdkMayor | Should Be 8
        $p.BuildTools | Should Be '28.0.3'
        ($p.Faltan -join '|') | Should Match 'platform-tools.*android-28.*28\.0\.3.*emulador.*API 26.*kit-api26'
        $p.SetupArgs['Jdk'] | Should Be 8
        $p.SetupArgs['Plataforma'] | Should Be '28'
        $p.SetupArgs['Api'] | Should Be '26'
        $p.SetupArgs['Emulador'] | Should Be $true
    }

    # La segunda vez no hay que instalar nada, ni leer el indice de Google.
    It "con todo puesto no falta nada" {
        foreach ($x in 'platform-tools', 'platforms;android-28', 'build-tools;28.0.3', 'emulator', 'system-images;android-26;default;x86_64') { Instalado2 $x }
        New-AndroidAvd -Nombre 'kit-api26' -AvdHome $AndroidAvdHome -ImagePath 'system-images;android-26;default;x86_64' | Out-Null
        $p = Get-AndroidAppPlan -Info $viejo -Api '26' -Sdk $sdk
        $p.Faltan.Count | Should Be 0
        Split-Path -Leaf $p.Jdk | Should Be 'jdk-8'
    }

    It "para solo compilar, el telefono no hace falta" {
        $p = Get-AndroidAppPlan -Info $viejo -Api '30' -SoloCompilar -Sdk $sdk
        $p.Faltan.Count | Should Be 0
        $p.SetupArgs.ContainsKey('Emulador') | Should Be $false
    }

    It "la app es la APK mas reciente del modulo, nunca la de las pruebas" {
        $mod = Join-Path $RaizTmp 'proy\app\build\outputs\apk'
        foreach ($f in 'debug\vieja.apk', 'debug\app-debug.apk', 'androidTest\debug\pruebas.apk') { New-Item -ItemType Directory -Path (Split-Path (Join-Path $mod $f)) -Force | Out-Null; [IO.File]::WriteAllText((Join-Path $mod $f), 'x') }
        (Get-Item (Join-Path $mod 'debug\vieja.apk')).LastWriteTime = (Get-Date).AddYears(-5)
        (Get-Item (Join-Path $mod 'androidTest\debug\pruebas.apk')).LastWriteTime = (Get-Date).AddMinutes(5)
        (Get-AndroidBuiltApk -Proyecto (Join-Path $RaizTmp 'proy') -Modulo 'app').Name | Should Be 'app-debug.apk'
    }

    # Con -Release, la APK esta en apk\release\: el mismo buscador la encuentra.
    It "tambien encuentra la APK de release (la mas reciente)" {
        $mod = Join-Path $RaizTmp 'proy-rel\app\build\outputs\apk'
        New-Item -ItemType Directory -Path (Join-Path $mod 'release') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $mod 'release\app-release-unsigned.apk'), 'x')
        (Get-AndroidBuiltApk -Proyecto (Join-Path $RaizTmp 'proy-rel') -Modulo 'app').Name | Should Be 'app-release-unsigned.apk'
    }

    # Paso: tras firmar la release (73) y volver a la 60 sin cambios, Gradle no
    # reescribe la de depuracion, la mas reciente era la firmada y la 60 la
    # instalaba en vez de la de depuracion.
    It "con -Tipo, la que compilo Gradle de ese tipo aunque haya otra mas nueva, y nunca la firmada por el kit" {
        $mod = Join-Path $RaizTmp 'proy-tipo\app\build\outputs\apk'
        $hace = @{ 'debug\app-debug.apk' = -30; 'release\app-release-unsigned.apk' = -10; 'release\app-release-signed.apk' = -9 }
        foreach ($f in $hace.Keys) {
            New-Item -ItemType Directory -Path (Split-Path (Join-Path $mod $f)) -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $mod $f), 'x'); (Get-Item (Join-Path $mod $f)).LastWriteTime = (Get-Date).AddMinutes($hace[$f])
        }
        $p = Join-Path $RaizTmp 'proy-tipo'
        "$((Get-AndroidBuiltApk -Proyecto $p -Modulo 'app' -Tipo debug).Name)|$((Get-AndroidBuiltApk -Proyecto $p -Modulo 'app' -Tipo release).Name)|$((Get-AndroidBuiltApk -Proyecto $p -Modulo 'app').Name)" |
            Should Be 'app-debug.apk|app-release-unsigned.apk|app-release-signed.apk'
    }

    It "con -Tipo, tambien con sabores (apk\<sabor>\debug, aunque su nombre sea otro) y en los proyectos de AGP 2 (todas en apk\, por el nombre)" {
        $sab = Join-Path $RaizTmp 'proy-sabor\app\build\outputs\apk'
        # Un nombre propio (outputFileName en el build.gradle): se reconoce por su carpeta.
        foreach ($f in 'dev\debug\tienda-1.2.apk', 'dev\release\app-dev-release-unsigned.apk') { New-Item -ItemType Directory -Path (Split-Path (Join-Path $sab $f)) -Force | Out-Null; [IO.File]::WriteAllText((Join-Path $sab $f), 'x') }
        (Get-Item (Join-Path $sab 'dev\debug\tienda-1.2.apk')).LastWriteTime = (Get-Date).AddMinutes(-5)
        (Get-AndroidBuiltApk -Proyecto (Join-Path $RaizTmp 'proy-sabor') -Modulo 'app' -Tipo debug).Name | Should Be 'tienda-1.2.apk'
        $agp2 = Join-Path $RaizTmp 'proy-agp2\app\build\outputs\apk'
        New-Item -ItemType Directory -Path $agp2 -Force | Out-Null
        foreach ($f in 'app-debug.apk', 'app-release-unsigned.apk') { [IO.File]::WriteAllText((Join-Path $agp2 $f), 'x') }
        (Get-Item (Join-Path $agp2 'app-debug.apk')).LastWriteTime = (Get-Date).AddMinutes(-5)
        "$((Get-AndroidBuiltApk -Proyecto (Join-Path $RaizTmp 'proy-agp2') -Modulo 'app' -Tipo debug).Name)|$((Get-AndroidBuiltApk -Proyecto (Join-Path $RaizTmp 'proy-agp2') -Modulo 'app' -Tipo release).Name)" |
            Should Be 'app-debug.apk|app-release-unsigned.apk'
    }

    It "con -Sabor, la de ese sabor aunque la de otro sea mas nueva (y en los de AGP 2, por el nombre)" {
        $sab = Join-Path $RaizTmp 'proy-dos-sabores\app\build\outputs\apk'
        $hace = @{ 'dev\debug\app-dev-debug.apk' = -10; 'prod\debug\app-prod-debug.apk' = -1; 'dev\release\app-dev-release-unsigned.apk' = -2 }
        foreach ($f in $hace.Keys) {
            New-Item -ItemType Directory -Path (Split-Path (Join-Path $sab $f)) -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $sab $f), 'x'); (Get-Item (Join-Path $sab $f)).LastWriteTime = (Get-Date).AddMinutes($hace[$f])
        }
        $p = Join-Path $RaizTmp 'proy-dos-sabores'
        "$((Get-AndroidBuiltApk -Proyecto $p -Modulo 'app' -Tipo debug -Sabor dev).Name)|$((Get-AndroidBuiltApk -Proyecto $p -Modulo 'app' -Tipo debug -Sabor prod).Name)|$((Get-AndroidBuiltApk -Proyecto $p -Modulo 'app' -Tipo debug).Name)|$((Get-AndroidBuiltApk -Proyecto $p -Modulo 'app' -Sabor dev).Name)" |
            Should Be 'app-dev-debug.apk|app-prod-debug.apk|app-prod-debug.apk|app-dev-release-unsigned.apk'
        $agp2 = Join-Path $RaizTmp 'proy-agp2-sabores\app\build\outputs\apk'
        New-Item -ItemType Directory -Path $agp2 -Force | Out-Null
        foreach ($f in 'app-dev-debug.apk', 'app-prod-debug.apk') { [IO.File]::WriteAllText((Join-Path $agp2 $f), 'x') }
        (Get-Item (Join-Path $agp2 'app-dev-debug.apk')).LastWriteTime = (Get-Date).AddMinutes(-5)
        (Get-AndroidBuiltApk -Proyecto (Join-Path $RaizTmp 'proy-agp2-sabores') -Modulo 'app' -Tipo debug -Sabor dev).Name | Should Be 'app-dev-debug.apk'
    }

    It "la 60 instala la del tipo que compilo: la de depuracion, o la release con -Release, del sabor elegido" {
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidApp.ps1') -Raw) |
            Should Match "\`$apkHecha = Get-AndroidBuiltApk -Proyecto \`$Path -Modulo \`$modulo -Tipo \`$\(if \(\`$Release\) \{ 'release' \} else \{ 'debug' \}\) -Sabor \`$sabor"
    }

    # No hay prueba de la 60 de principio a fin (necesita el JDK y Gradle de
    # verdad): se mira que use el sabor en cada paso.
    It "la 60 compila, prueba y depura solo el sabor elegido, y se acuerda de el" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidApp.ps1') -Raw
        $t | Should Match '\$elSabor = Resolve-AndroidSabor -Info \$info -Pedido \$Variante -Ultima \(Get-AndroidUltimaVariante -Proyecto \$Path\)'
        $t | Should Match '\$tarea = if \(\$Pruebas\) \{ Get-AndroidTestTask -Sabor \$sabor \} else \{ Get-AndroidBuildTask -Release:\$Release -Modulo \$modulo -Sabor \$sabor \}'
        $t | Should Match 'Get-AndroidClasspathCached [^\r\n]*-Variante \(Get-AndroidVariante -Sabor \$sabor\)'
        # Tras compilar bien y tras las pruebas.
        @([regex]::Matches($t, 'if \(\$sabor\) \{ Set-AndroidUltimaVariante -Proyecto \$Path -Sabor \$sabor \}')).Count | Should Be 2
        # Los resultados y el informe, de la tarea que se ejecuto.
        $t | Should Match "Join-Path \`$modulo `"build\\reports\\tests\\\`$tarea\\index\.html`""
        $t | Should Match '\$resultados = Join-Path \$resultados \$tarea'
    }

    It "Resolve-AndroidSabor: el pedido (sin mirar mayusculas), el de la ultima vez o el de por defecto" {
        $info = [PSCustomObject]@{ Sabores = @('dev', 'prod', 'qa'); SaborPorDefecto = 'prod' }
        (Resolve-AndroidSabor -Info $info -Pedido 'QA').Sabor | Should BeExactly 'qa'
        (Resolve-AndroidSabor -Info $info -Pedido 'dev' -Ultima 'qa').Sabor | Should BeExactly 'dev'
        (Resolve-AndroidSabor -Info $info -Ultima 'dev').Sabor | Should BeExactly 'dev'
        (Resolve-AndroidSabor -Info $info).Sabor | Should BeExactly 'prod'
        # Uno de la ultima vez que ya no esta en el build.gradle: el de por defecto.
        (Resolve-AndroidSabor -Info $info -Ultima 'viejo').Sabor | Should BeExactly 'prod'
        (Resolve-AndroidSabor -Info ([PSCustomObject]@{ Sabores = @('dev', 'prod'); SaborPorDefecto = $null })).Sabor | Should BeExactly 'dev'
        $mal = Resolve-AndroidSabor -Info $info -Pedido 'stage'
        "$($mal.Sabor)|$($mal.Error)" | Should Be "|El proyecto no tiene la variante 'stage': tiene dev, prod, qa."
    }

    It "Resolve-AndroidSabor sin sabores: ninguno, salvo uno pedido (puede que el kit no sepa leerlos)" {
        $sin = [PSCustomObject]@{ Sabores = @(); SaborPorDefecto = $null }
        (Resolve-AndroidSabor -Info $sin -Ultima 'dev').Sabor | Should BeNullOrEmpty
        (Resolve-AndroidSabor -Info $sin -Pedido ' dev ').Sabor | Should BeExactly 'dev'
        (Resolve-AndroidSabor -Info $sin -Pedido 'dev').Error | Should BeNullOrEmpty
    }

    It "se acuerda del proyecto, y olvida uno que ya no existe" {
        $f = Join-Path $RaizTmp 'ultimo.txt'
        Set-AndroidLastProject -Ruta $RaizTmp -Archivo $f
        Get-AndroidLastProject -Archivo $f | Should Be $RaizTmp
        Set-AndroidLastProject -Ruta (Join-Path $RaizTmp 'no-existe') -Archivo $f
        Get-AndroidLastProject -Archivo $f | Should BeNullOrEmpty
    }

    It "se acuerda del sabor del ultimo proyecto, y no lo da para otro" {
        $f = Join-Path $RaizTmp 'variante.txt'
        Set-AndroidUltimaVariante -Proyecto 'C:\proyectos\app\' -Sabor 'prod' -Archivo $f
        Get-AndroidUltimaVariante -Proyecto 'c:\proyectos\app' -Archivo $f | Should Be 'prod'
        Get-AndroidUltimaVariante -Proyecto 'C:\proyectos\otra' -Archivo $f | Should BeNullOrEmpty
        Get-AndroidUltimaVariante -Proyecto 'C:\proyectos\app' -Archivo (Join-Path $RaizTmp 'no-hay.txt') | Should BeNullOrEmpty
    }
}

Describe "El registro de la app" {

    # Tal cual las escribe "adb logcat -v threadtime" en Android 8.
    It "una linea del registro, por partes" {
        $l = ConvertFrom-LogcatLine -Linea '11-19 05:05:17.532  1976  1976 E AndroidRuntime: FATAL EXCEPTION: main'
        "$($l.Hora)|$($l.Pid)|$($l.Nivel)|$($l.Etiqueta)|$($l.Mensaje)" | Should Be '05:05:17|1976|E|AndroidRuntime|FATAL EXCEPTION: main'
    }

    It "con etiquetas raras y dos puntos en el mensaje" {
        $l = ConvertFrom-LogcatLine -Linea '11-19 06:36:01.004  3263  3290 D Mi App : url: http://servidor:8080/x'
        $l.Etiqueta | Should Be 'Mi App'
        $l.Mensaje | Should Be 'url: http://servidor:8080/x'
    }

    It "lo que no es una linea de registro se descarta" {
        ConvertFrom-LogcatLine -Linea '--------- beginning of main' | Should BeNullOrEmpty
        ConvertFrom-LogcatLine -Linea '' | Should BeNullOrEmpty
    }

    # Asi la sigue aunque se cierre y se abra: cambia de proceso, y logcat
    # --pid solo sirve para uno.
    It "se entera de cuando la app arranca y muere, en Android 8 y en los de ahora" {
        $a = Get-LogcatAppProcess -Mensaje 'Start proc 3263:com.empresa.app/u0a80 for activity com.empresa.app/.Main' -Paquete 'com.empresa.app'
        "$($a.Evento) $($a.Pid)" | Should Be 'arranca 3263'
        $b = Get-LogcatAppProcess -Mensaje 'Start proc 4410:com.empresa.app/u0a80 for pre-top-activity {com.empresa.app/com.empresa.app.Main}' -Paquete 'com.empresa.app'
        "$($b.Evento) $($b.Pid)" | Should Be 'arranca 4410'
        $c = Get-LogcatAppProcess -Mensaje 'Process com.empresa.app (pid 3263) has died: fore TOP' -Paquete 'com.empresa.app'
        "$($c.Evento) $($c.Pid)" | Should Be 'muere 3263'
    }

    # Paso: al forzar el cierre, Android 8 no dice "has died" sino esto, y el
    # registro no avisaba de que la app se habia cerrado.
    It "tambien cuando la cierran (Forzar detencion o el sistema)" {
        $d = Get-LogcatAppProcess -Mensaje 'Killing 3404:com.empresa.app/u0a65 (adj 0): stop com.empresa.app' -Paquete 'com.empresa.app'
        "$($d.Evento) $($d.Pid)" | Should Be 'muere 3404'
    }

    It "cuentan sus subprocesos, pero no otra app que empiece igual" {
        (Get-LogcatAppProcess -Mensaje 'Start proc 5000:com.empresa.app:sync/u0a80 for service' -Paquete 'com.empresa.app').Pid | Should Be 5000
        Get-LogcatAppProcess -Mensaje 'Start proc 5001:com.empresa.appotra/u0a81 for activity' -Paquete 'com.empresa.app' | Should BeNullOrEmpty
        Get-LogcatAppProcess -Mensaje 'Displayed com.empresa.app/.Main: +480ms' -Paquete 'com.empresa.app' | Should BeNullOrEmpty
    }
}

Describe "VS Code: que entienda el proyecto y lo depure" {

    # La lista de lo que usa el plugin de Android, como la escribe la tarea del
    # script de inicio. Solo cuenta lo que existe: el proyecto de 2019 no tiene
    # carpetas de aidl ni de renderscript, y enlazarlas daria error.
    $cpDir = Join-Path $RaizTmp 'clases'
    $srcDir = Join-Path $cpDir 'app\src\main\java'
    $genDir = Join-Path $cpDir 'app\build\generated\source\r'
    $jar1 = Join-Path $cpDir 'android.jar'
    $jar2 = Join-Path $cpDir 'classes.jar'
    New-Item -ItemType Directory -Path $srcDir, $genDir -Force | Out-Null
    foreach ($j in $jar1, $jar2) { [IO.File]::WriteAllText($j, 'x') }

    It "ConvertFrom-AndroidClasspath: lo que existe, sin repetir y en orden" {
        $r = ConvertFrom-AndroidClasspath -Lineas @(
            'Mapping new ns http://schemas.android.com/sdk/android/repo/repository2/03 to old ns 01',
            "KIT-JAR $jar1", "KIT-JAR $jar2", "KIT-JAR $jar1", "KIT-JAR $(Join-Path $cpDir 'no-existe.jar')",
            "KIT-SRC $srcDir", "KIT-SRC $(Join-Path $cpDir 'aidl')", "KIT-SRC $genDir",
            'KIT-JAVA 1.8')
        $r.Jars -join '|' | Should Be "$jar1|$jar2"
        $r.Fuentes -join '|' | Should Be "$srcDir|$genDir"
        $r.Java | Should Be '1.8'
        $r.Error | Should BeNullOrEmpty
    }

    # Un gradlew.bat de mentira que escribe lo que escribiria la tarea, y guarda
    # con que argumentos se le llamo.
    $proy = Join-Path $RaizTmp 'cp-proy'
    New-Item -ItemType Directory -Path $proy -Force | Out-Null
    $args_ = Join-Path $RaizTmp 'cp-args.txt'

    It "Get-AndroidClasspath: le pasa a Gradle su script de inicio y la tarea del modulo, y lee la respuesta" {
        [IO.File]::WriteAllText((Join-Path $proy 'gradlew.bat'), "@echo off`r`necho %*> `"$args_`"`r`nif exist `"%3`" echo init-existe>> `"$args_`"`r`necho KIT-JAR $jar1`r`necho KIT-SRC $srcDir`r`necho KIT-JAVA 1.8`r`nexit /b 0`r`n")
        $r = Get-AndroidClasspath -Proyecto $proy -Jdk 'C:\no-hace-falta' -Sdk 'C:\no-hace-falta' -Modulo 'app'
        $r.Ok | Should Be $true
        $r.Jars | Should Be $jar1
        $r.Fuentes | Should Be $srcDir
        $r.Java | Should Be '1.8'
        $llamada = [IO.File]::ReadAllText($args_)
        $llamada | Should Match '^-q -I \S+\.gradle :app:criisdevkitClasspath'
        $llamada | Should Match 'init-existe'
        # Y no se deja el script de inicio por ahi.
        $init = [regex]::Match($llamada, '-I (\S+\.gradle)').Groups[1].Value
        Test-Path -LiteralPath $init | Should Be $false
    }

    # Con un AGP sin la API de variantes de siempre, o un proyecto raro: Gradle
    # dice que no hay tal tarea. Se cuenta por que y no se rompe nada.
    It "Get-AndroidClasspath: si Gradle falla, Ok en falso y el motivo" {
        [IO.File]::WriteAllText((Join-Path $proy 'gradlew.bat'), "@echo off`r`necho Task 'criisdevkitClasspath' not found in project ':app'.`r`nexit /b 1`r`n")
        $r = Get-AndroidClasspath -Proyecto $proy -Jdk 'C:\no-hace-falta' -Sdk 'C:\no-hace-falta'
        $r.Ok | Should Be $false
        $r.Detalle | Should Match 'not found'
    }

    It "el script de inicio es Groovy que cualquier Gradle lee, y ASCII como el resto" {
        $AndroidClasspathScript | Should Match "tasks\.create\('criisdevkitClasspath'\)"
        $AndroidClasspathScript | Should Match 'applicationVariants'
        $AndroidClasspathScript | Should Not Match '[^\x00-\x7F]'
    }

    # Paso: buscaba siempre la variante debug, y con sabores se llama devDebug:
    # depurar (61) una app con sabores no sacaba la lista para VS Code.
    It "Get-AndroidClasspath -Variante: el script de inicio busca esa (devDebug) y, si no esta, dice cuales hay" {
        $copia = Join-Path $RaizTmp 'cp-init.gradle'
        [IO.File]::WriteAllText((Join-Path $proy 'gradlew.bat'), "@echo off`r`ntype `"%3`" > `"$copia`"`r`necho KIT-JAR $jar1`r`nexit /b 0`r`n")
        (Get-AndroidClasspath -Proyecto $proy -Jdk 'C:\no-hace-falta' -Sdk 'C:\no-hace-falta' -Variante 'devDebug').Ok | Should Be $true
        $t = [IO.File]::ReadAllText($copia)
        $t | Should Match "it\.name == 'devDebug'"
        $t | Should Match 'KIT-ERROR no hay variante devDebug \(hay: '
        $t | Should Not Match '__VARIANTE__'
        Get-AndroidClasspath -Proyecto $proy -Jdk 'C:\no-hace-falta' -Sdk 'C:\no-hace-falta' | Out-Null
        [IO.File]::ReadAllText($copia) | Should Match "it\.name == 'debug'"
    }

    It "Get-AndroidClasspath -Variante no deja meter nada en el script de Gradle" {
        { Get-AndroidClasspath -Proyecto $proy -Jdk 'C:\no-hace-falta' -Variante "dev' } ; println 'x" } | Should Throw
    }

    # Un proyecto con & en la ruta: va a XML y tiene que ir escapado.
    $raizP = Join-Path $RaizTmp 'P&R'
    $p1 = Join-Path $raizP 'mi-app'
    $ws = Join-Path $RaizTmp 'vscode'
    New-Item -ItemType Directory -Path (Join-Path $p1 'app\src\main\java'), (Join-Path $p1 'app\build\gen') -Force | Out-Null
    $fuentes = @((Join-Path $p1 'app\src\main\java'), (Join-Path $p1 'app\build\gen'))

    It "deja el proyecto sombra: enlaza cada carpeta de codigo y declara cada jar" {
        $r = Write-AndroidVsCodeWorkspace -Proyecto $p1 -Jdk 'C:\jdk-8' -Fuentes $fuentes -Jars @($jar1, $jar2) -Java '1.8' -Destino $ws
        $r.Fuentes | Should Be 2
        $r.Jars | Should Be 2
        $proj = [xml](Get-Content -LiteralPath (Join-Path $r.Sombra '.project') -Raw)
        $proj.projectDescription.name | Should Be 'mi-app (kit)'
        $proj.projectDescription.natures.nature | Should Be 'org.eclipse.jdt.core.javanature'
        $links = @($proj.projectDescription.linkedResources.link)
        @($links | ForEach-Object { $_.name }) -join '|' | Should Be 'app_src_main_java|app_build_gen'
        $links[0].location | Should Be (($fuentes[0]) -replace '\\', '/')
        $cp = [xml](Get-Content -LiteralPath (Join-Path $r.Sombra '.classpath') -Raw)
        @($cp.classpath.classpathentry | Where-Object { $_.kind -eq 'src' } | ForEach-Object { $_.path }) -join '|' | Should Be 'app_src_main_java|app_build_gen'
        @($cp.classpath.classpathentry | Where-Object { $_.kind -eq 'lib' }).Count | Should Be 2
        @($cp.classpath.classpathentry | Where-Object { $_.kind -eq 'con' }).path | Should Be 'org.eclipse.jdt.launching.JRE_CONTAINER'
        @(Get-Content -LiteralPath (Join-Path $r.Sombra '.settings\org.eclipse.jdt.core.prefs')) -contains 'org.eclipse.jdt.core.compiler.source=1.8' | Should Be $true
    }

    It "y el espacio de trabajo: las dos carpetas, sin importar por Gradle, y como depurar" {
        $r = Write-AndroidVsCodeWorkspace -Proyecto $p1 -Jdk 'C:\jdk-8' -Puerto 5006 -Fuentes $fuentes -Jars @($jar1) -Destino $ws
        $r.Archivo | Should Be (Join-Path $ws 'mi-app.code-workspace')
        $j = Get-Content -LiteralPath $r.Archivo -Raw | ConvertFrom-Json
        @($j.folders)[0].path | Should Be ($p1 -replace '\\', '/')
        @($j.folders)[1].path | Should Be ($r.Sombra -replace '\\', '/')
        $j.settings.'java.import.gradle.enabled' | Should Be $false
        $j.settings.'java.gradle.buildServer.enabled' | Should Be 'off'
        $c = @($j.launch.configurations)[0]
        "$($c.type) $($c.request) $($c.hostName) $($c.port)" | Should Be 'java attach localhost 5006'
        $c.name | Should Be $AndroidDepurarNombre
        $c.projectName | Should Be 'mi-app (kit)'
    }

    # Lo que pidio el usuario: nada del kit dentro de su repositorio.
    It "no escribe nada dentro del proyecto" {
        $antes = @(Get-ChildItem -LiteralPath $p1 -Recurse -Force | ForEach-Object { $_.FullName })
        Write-AndroidVsCodeWorkspace -Proyecto $p1 -Jdk 'C:\jdk-8' -Fuentes $fuentes -Jars @($jar1) -Destino $ws | Out-Null
        @(Get-ChildItem -LiteralPath $p1 -Recurse -Force | ForEach-Object { $_.FullName }) -join '|' | Should Be ($antes -join '|')
    }

    It "otro proyecto con el mismo nombre de carpeta no pisa el espacio de trabajo del primero" {
        $p2 = Join-Path $RaizTmp 'otra\mi-app'
        New-Item -ItemType Directory -Path $p2 -Force | Out-Null
        $r2 = Write-AndroidVsCodeWorkspace -Proyecto $p2 -Jdk 'C:\jdk-8' -Destino $ws
        $r2.Archivo | Should Match 'mi-app-[0-9a-f]{6}\.code-workspace$'
        $r2.Sombra | Should Not Be (Write-AndroidVsCodeWorkspace -Proyecto $p1 -Jdk 'C:\jdk-8' -Destino $ws).Sombra
        (Write-AndroidVsCodeWorkspace -Proyecto $p1 -Jdk 'C:\jdk-8' -Destino $ws).Archivo | Should Be (Join-Path $ws 'mi-app.code-workspace')
    }

    It "la version de Java del codigo: la que dice Gradle, y 1.8 si no dice" {
        $r = Write-AndroidVsCodeWorkspace -Proyecto $p1 -Jdk 'C:\jdk-17' -Java '17' -Destino $ws
        @(Get-Content -LiteralPath (Join-Path $r.Sombra '.settings\org.eclipse.jdt.core.prefs')) -contains 'org.eclipse.jdt.core.compiler.compliance=17' | Should Be $true
        $r = Write-AndroidVsCodeWorkspace -Proyecto $p1 -Jdk 'C:\jdk-8' -Destino $ws
        @(Get-Content -LiteralPath (Join-Path $r.Sombra '.settings\org.eclipse.jdt.core.prefs')) -contains 'org.eclipse.jdt.core.compiler.compliance=1.8' | Should Be $true
    }

    # En Pester 3.4 un Mock dentro de un It dura hasta el final de su bloque:
    # cada caso en su Context, o el Test-Path falso de uno tapa el otro.
    Context "Open-AndroidVsCodeWorkspace sin VS Code" {
        It "devuelve nulo y no lanza nada" {
            Mock Get-VSCodeObjetivo { $null }
            Mock Start-Process { }
            Open-AndroidVsCodeWorkspace -Archivo 'C:\x.code-workspace' | Should BeNullOrEmpty
            Assert-MockCalled Start-Process -Times 0 -Scope It
        }
    }

    # Antes abria el primer code.cmd del PATH; ahora el MISMO editor en el que se
    # instalaron las extensiones (el que se le pasa, o Get-VSCodeObjetivo), y dice
    # cual es para que el usuario sepa donde mirar.
    Context "Open-AndroidVsCodeWorkspace con el editor elegido" {
        It "abre en ese editor, con el espacio de trabajo entre comillas, y devuelve su nombre" {
            $ed = [PSCustomObject]@{ Etiqueta = 'VS Code del equipo'; Cli = 'D:\vs\bin\code.cmd'; Settings = 'x'; DelKit = $false }
            Mock Start-Process { }
            Open-AndroidVsCodeWorkspace -Archivo 'C:\con espacio\x.code-workspace' -Editor $ed | Should Be 'VS Code del equipo'
            Assert-MockCalled Start-Process -Times 1 -Scope It -ParameterFilter { $FilePath -eq 'D:\vs\bin\code.cmd' -and "$ArgumentList" -eq '"C:\con espacio\x.code-workspace"' }
        }
    }

    Context "Open-AndroidVsCodeWorkspace sin editor dado" {
        It "usa el que elija Get-VSCodeObjetivo" {
            Mock Get-VSCodeObjetivo { [PSCustomObject]@{ Etiqueta = 'VS Code 1.136 del kit'; Cli = 'D:\kit\bin\code.cmd'; Settings = 'x'; DelKit = $true } }
            Mock Start-Process { }
            Open-AndroidVsCodeWorkspace -Archivo 'C:\x.code-workspace' | Should Be 'VS Code 1.136 del kit'
            Assert-MockCalled Start-Process -Times 1 -Scope It -ParameterFilter { $FilePath -eq 'D:\kit\bin\code.cmd' }
        }
    }
}

Describe "Limpiar la cache de Gradle" {

    $gh = Join-Path $RaizTmp 'gradle-home'
    $proy = Join-Path $RaizTmp 'clean-proy'
    foreach ($d in (Join-Path $gh 'caches'), (Join-Path $gh 'daemon'), (Join-Path $gh 'wrapper\dists\gradle-5.1.1-all'),
                    (Join-Path $proy '.gradle'), (Join-Path $proy 'build'), (Join-Path $proy 'app\build'),
                    (Join-Path $proy 'app\src'), (Join-Path $proy '.gradle\build')) {
        New-Item -ItemType Directory -Path $d -Force | Out-Null
    }

    Context "Get-AndroidGradleCacheTargets" {
        It "por defecto: caches y daemon, NO las distribuciones de Gradle" {
            $t = @(Get-AndroidGradleCacheTargets -GradleHome $gh)
            ($t -join '|') | Should Match 'caches'
            ($t -join '|') | Should Match 'daemon'
            ($t -join '|') | Should Not Match 'dists'
        }
        It "-ConGradle: tambien las distribuciones de Gradle" {
            (@(Get-AndroidGradleCacheTargets -GradleHome $gh -ConGradle) -join '|') | Should Match '\\dists'
        }
        It "-Proyecto: su .gradle y los build (del proyecto y los modulos), nunca uno bajo .gradle" {
            $t = @(Get-AndroidGradleCacheTargets -GradleHome $gh -Proyecto $proy)
            ($t -join '|') | Should Match ([regex]::Escape((Join-Path $proy '.gradle')))
            @($t | Where-Object { $_ -eq (Join-Path $proy 'build') }).Count | Should Be 1
            @($t | Where-Object { $_ -eq (Join-Path $proy 'app\build') }).Count | Should Be 1
            @($t | Where-Object { $_ -match '\\\.gradle\\build$' }).Count | Should Be 0
        }
        It "solo lo que existe" {
            @(Get-AndroidGradleCacheTargets -GradleHome (Join-Path $RaizTmp 'no-existe-gh')).Count | Should Be 0
        }
    }

    Context "Clear-AndroidGradleCache" {
        Mock Stop-GradleDaemons { 0 }   # no tocar los daemon de verdad de la maquina

        It "borra caches y daemon, conserva las distribuciones, y dice cuanto libero" {
            $g = Join-Path $RaizTmp 'gh-clear'
            foreach ($d in (Join-Path $g 'caches'), (Join-Path $g 'daemon'), (Join-Path $g 'wrapper\dists')) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
            [IO.File]::WriteAllText((Join-Path $g 'caches\a.bin'), ('x' * (2 * 1MB)))
            $notas = Join-Path $RaizTmp 'gh-clear-notas.txt'
            [IO.File]::WriteAllText($notas, "c:\p`tassembleDebug`tabc`t2026-01-01T00:00:00Z")
            $r = Clear-AndroidGradleCache -GradleHome $g -NotasOffline $notas
            # Sin la cache, las notas de --offline mentirian: se van con ella.
            Test-Path -LiteralPath $notas | Should Be $false
            Test-Path -LiteralPath (Join-Path $g 'caches') | Should Be $false
            Test-Path -LiteralPath (Join-Path $g 'daemon') | Should Be $false
            Test-Path -LiteralPath (Join-Path $g 'wrapper\dists') | Should Be $true
            @($r.Borradas).Count | Should Be 2
            $r.LiberadoMb | Should BeGreaterThan 0
        }

        It "lo que algo tiene abierto sale en NoSePudo; lo demas se borra igual" {
            $g = Join-Path $RaizTmp 'gh-lock'
            New-Item -ItemType Directory -Path (Join-Path $g 'caches'), (Join-Path $g 'daemon') -Force | Out-Null
            $lock = [IO.File]::Open((Join-Path $g 'caches\abierto.bin'), 'Create', 'ReadWrite', 'None')
            try {
                $r = Clear-AndroidGradleCache -GradleHome $g -NotasOffline (Join-Path $RaizTmp 'gh-lock-notas.txt')
                @($r.NoSePudo | Where-Object { $_ -match 'caches' }).Count | Should Be 1
                Test-Path -LiteralPath (Join-Path $g 'daemon') | Should Be $false
            }
            finally { $lock.Dispose() }
        }

        # Con GRADLE_USER_HOME en otra carpeta, la 74 borraba %USERPROFILE%\.gradle
        # (que Gradle no usaba) y dejaba la cache rota donde estaba. USERPROFILE
        # tambien va a una temporal: si esto se rompe, la prueba no puede borrar
        # el .gradle de verdad de quien la pasa.
        It "por defecto, la cache de GRADLE_USER_HOME, y no la de %USERPROFILE%\.gradle" {
            $suya = Join-Path $RaizTmp 'gh-env'
            $perfil = Join-Path $RaizTmp 'perfil-falso'
            foreach ($d in (Join-Path $suya 'caches'), (Join-Path $suya 'daemon'), (Join-Path $perfil '.gradle\caches'), (Join-Path $perfil '.gradle\daemon')) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
            $antes = @{ G = $env:GRADLE_USER_HOME; U = $env:USERPROFILE }
            try {
                $env:GRADLE_USER_HOME = $suya; $env:USERPROFILE = $perfil
                (@(Get-AndroidGradleCacheTargets) -join '|') | Should Be "$(Join-Path $suya 'caches')|$(Join-Path $suya 'daemon')"
                $r = Clear-AndroidGradleCache -NotasOffline (Join-Path $RaizTmp 'gh-env-notas.txt')
                @($r.Borradas).Count | Should Be 2
                Test-Path -LiteralPath (Join-Path $suya 'caches') | Should Be $false
                Test-Path -LiteralPath (Join-Path $perfil '.gradle\caches') | Should Be $true
            }
            finally { $env:GRADLE_USER_HOME = $antes.G; $env:USERPROFILE = $antes.U }
        }
    }

    Context "la carpeta de Gradle (Get-GradleUserHome)" {
        It "la de GRADLE_USER_HOME si esta puesta; si no (o vacia), %USERPROFILE%\.gradle" {
            $antes = $env:GRADLE_USER_HOME
            try {
                $env:GRADLE_USER_HOME = 'D:\gradle de la empresa'
                Get-GradleUserHome | Should Be 'D:\gradle de la empresa'
                foreach ($v in @($null, '   ')) {
                    $env:GRADLE_USER_HOME = $v
                    Get-GradleUserHome | Should Be (Join-Path $env:USERPROFILE '.gradle')
                }
            }
            finally { $env:GRADLE_USER_HOME = $antes }
        }

        # Limpiar cierra todos los daemon, tambien los de Android Studio (si esta
        # compilando, se corta): lo dice ANTES de pedir la confirmacion.
        It "el comando avisa de los daemon que va a cerrar antes de preguntar" {
            $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Clear-AndroidGradle.ps1') -Raw
            $aviso = $t.IndexOf('Get-GradleDaemons')
            $aviso | Should BeGreaterThan 0
            $aviso | Should BeLessThan $t.IndexOf('Confirmas?')
            $t | Should Match 'tambien los de Android Studio'
        }
    }
}

Describe "Abrir un enlace en la app (deep link, opcion 67)" {

    # Get-AndroidProjectInfo vive en Project.ps1. Se carga UNA vez aqui y no en
    # cada Context: cargado dentro de un Context, su definicion tapaba el Mock y
    # se ejecutaba la de verdad (la prueba pasaba por casualidad).
    . (Join-Path $KitRoot 'lib\Project.ps1')

    # Lo que haria el sh del telefono con lo que le llega de adb: partir por
    # espacios, con '...' literal y \x como x fuera de las comillas. Y como sh,
    # un & ; | < > sin comillas acaba el comando: lo de detras ya no le llega a am
    # (es justo el fallo de un enlace con & sin entrecomillar).
    function Split-ComoElTelefono {
        param([string]$Linea)
        $toks = New-Object System.Collections.Generic.List[string]
        $sb = New-Object System.Text.StringBuilder; $en = $false; $hay = $false
        for ($i = 0; $i -lt $Linea.Length; $i++) {
            $c = $Linea[$i]
            if ($en) { if ($c -eq "'") { $en = $false } else { [void]$sb.Append($c) }; continue }
            if ('&;|<>'.IndexOf($c) -ge 0) { break }
            if ($c -eq "'") { $en = $true; $hay = $true; continue }
            if ($c -eq '\' -and $i + 1 -lt $Linea.Length) { $i++; [void]$sb.Append($Linea[$i]); $hay = $true; continue }
            if ($c -eq ' ') { if ($hay) { $toks.Add($sb.ToString()); [void]$sb.Clear(); $hay = $false }; continue }
            [void]$sb.Append($c); $hay = $true
        }
        if ($hay) { $toks.Add($sb.ToString()) }
        return $toks.ToArray()
    }

    Context "lo que llega al telefono, pasando de verdad por Windows" {
        # Un adb de mentira, pero un .exe de verdad: Windows le parte la linea de
        # comandos como a adb. Dice cada argumento que recibio.
        $exe = Join-Path $RaizTmp 'adb-falso\adb.exe'
        New-Item -ItemType Directory -Path (Split-Path -Parent $exe) -Force | Out-Null
        if (-not (Test-Path -LiteralPath $exe)) {
            Add-Type -OutputAssembly $exe -OutputType ConsoleApplication -TypeDefinition @'
public static class AdbFalso { public static void Main(string[] a) { foreach (var x in a) System.Console.WriteLine("ARG<" + x + ">"); } }
'@
        }
        function Recibido { param([string[]]$Args_)
            $o = (Invoke-NativeCommand -FilePath $exe -Arguments (@('-s', 'emulator-5554', 'shell') + $Args_) -Quiet).Output
            $a = @([regex]::Matches($o, 'ARG<(.*?)>\r?\n') | ForEach-Object { $_.Groups[1].Value })
            # adb junta lo de despues de "shell" con espacios, y eso lee el sh.
            Split-ComoElTelefono (($a | Select-Object -Skip 3) -join ' ')
        }

        It "un enlace con & y ? llega entero, con el paquete al final" {
            $t = Recibido (Get-AndroidIntentArgs -Url 'miapp://oferta?id=7&origen=correo' -Paquete 'com.empresa.app')
            ($t -join '|') | Should Be 'am|start|-W|-a|android.intent.action.VIEW|-d|miapp://oferta?id=7&origen=correo|com.empresa.app'
        }

        It "comillas simples, dobles y espacios tambien" {
            $url = "miapp://buscar?q=`"dos palabras`"&autor=O'Brien"
            $t = Recibido (Get-AndroidIntentArgs -Url $url -Extras @('nota=hola "tu" y yo'))
            $t[6] | Should Be $url
            ($t[7..9] -join '|') | Should Be '--es|nota|hola "tu" y yo'
            $t.Count | Should Be 10
        }
    }

    It "un intent sin enlace (solo -Accion), sin paquete y con extras" {
        $a = @(Get-AndroidIntentArgs -Accion 'com.empresa.app.SINCRONIZAR' -Extras @('modo=total', 'dias=7'))
        ($a -join ' ') | Should Be "am start -W -a 'com.empresa.app.SINCRONIZAR' --es 'modo' 'total' --es 'dias' '7'"
    }

    It "un extra sin clave=valor es un error, no un intent a medias" {
        { Get-AndroidIntentArgs -Url 'x://y' -Extras @('sinigual') } | Should Throw
        { Get-AndroidIntentArgs -Url 'x://y' -Extras @('=valor') } | Should Throw
    }

    Context "que paso (la salida de am start -W)" {
        It "abierta: la pantalla y el tiempo" {
            $s = "Starting: Intent { act=android.intent.action.VIEW dat=miapp://producto/42 pkg=com.empresa.app }`r`nStatus: ok`r`nLaunchState: COLD`r`nActivity: com.empresa.app/.DetalleActivity`r`nTotalTime: 812`r`nWaitTime: 815`r`nComplete`r`n"
            $r = ConvertFrom-AmStartOutput -Salida $s
            "$($r.Estado)|$($r.Actividad)|$($r.Ms)" | Should Be 'abierta|com.empresa.app/.DetalleActivity|812'
        }
        It "entregada: la app ya estaba delante (sin TotalTime, vale WaitTime)" {
            $s = "Starting: Intent { ... }`r`nWarning: Activity not started, intent has been delivered to currently running top-most instance.`r`nStatus: ok`r`nLaunchState: UNKNOWN (0)`r`nActivity: com.empresa.app/.MainActivity`r`nWaitTime: 5`r`nComplete`r`n"
            $r = ConvertFrom-AmStartOutput -Salida $s
            "$($r.Estado)|$($r.Ms)" | Should Be 'entregada|5'
        }
        It "sin-app: nadie lo abre, aunque am salga con 0" {
            $s = "Starting: Intent { act=android.intent.action.VIEW dat=miapp://x pkg=com.empresa.app }`r`nError: Activity not started, unable to resolve Intent { act=android.intent.action.VIEW dat=miapp://x flg=0x10000000 pkg=com.empresa.app }`r`n"
            (ConvertFrom-AmStartOutput -Salida $s).Estado | Should Be 'sin-app'
        }
        It "error: un permiso, o algo que no se entiende" {
            $r = ConvertFrom-AmStartOutput -Salida "Starting: Intent { ... }`r`njava.lang.SecurityException: Permission Denial: starting Intent { ... } not exported from uid 10123`r`n"
            $r.Estado | Should Be 'error'
            $r.Mensaje | Should Match '^java\.lang\.SecurityException: Permission Denial'
            (ConvertFrom-AmStartOutput -Salida 'algo raro').Estado | Should Be 'error'
        }
    }

    Context "el paquete de la app del proyecto" {
        Mock Get-AndroidLastProject { 'C:\proyectos\app' }
        Mock Get-AndroidProjectInfo { [PSCustomObject]@{ Fuente = 'C:\proyectos\app\app\build.gradle' } }
        Mock Get-AndroidBuiltApk { [PSCustomObject]@{ FullName = 'C:\proyectos\app\app\build\outputs\apk\debug\app-debug.apk' } }
        Mock Get-AndroidApkInfo { [PSCustomObject]@{ Paquete = 'com.empresa.app' } }
        It "sale de la APK de depuracion del ultimo proyecto (la que instala la 60; el modulo, del build.gradle)" {
            Get-AndroidPaqueteDelProyecto | Should Be 'com.empresa.app'
            Assert-MockCalled Get-AndroidBuiltApk -Scope It -Times 1 -Exactly -ParameterFilter { $Proyecto -eq 'C:\proyectos\app' -and $Modulo -eq 'C:\proyectos\app\app' -and $Tipo -eq 'debug' }
        }
    }

    Context "el paquete, si solo hay una release" {
        Mock Get-AndroidLastProject { 'C:\proyectos\app' }
        Mock Get-AndroidProjectInfo { [PSCustomObject]@{ Fuente = 'C:\proyectos\app\app\build.gradle' } }
        Mock Get-AndroidBuiltApk { $null } -ParameterFilter { $Tipo -eq 'debug' }
        Mock Get-AndroidBuiltApk { [PSCustomObject]@{ FullName = 'C:\proyectos\app\app\build\outputs\apk\release\app-release-unsigned.apk' } } -ParameterFilter { -not $Tipo }
        Mock Get-AndroidApkInfo { [PSCustomObject]@{ Paquete = "de $(Split-Path -Leaf $Apk)" } }
        It "de la que haya" {
            Get-AndroidPaqueteDelProyecto | Should Be 'de app-release-unsigned.apk'
        }
    }

    Context "la APK del ultimo proyecto (72 y 73 la proponen sin escribir la ruta)" {
        # Un proyecto de verdad: el modulo app con su build.gradle y dos APK, la
        # de depuracion (la mas nueva) y la release sin firmar.
        $proy = Join-Path $RaizTmp ('proy-apk-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
        foreach ($d in 'app\build\outputs\apk\debug', 'app\build\outputs\apk\release') { New-Item -ItemType Directory -Path (Join-Path $proy $d) -Force | Out-Null }
        [IO.File]::WriteAllText((Join-Path $proy 'app\build.gradle'), "plugins { id 'com.android.application' }`r`nandroid {`r`n    compileSdk 34`r`n}`r`n")
        $debug = Join-Path $proy 'app\build\outputs\apk\debug\app-debug.apk'
        $release = Join-Path $proy 'app\build\outputs\apk\release\app-release-unsigned.apk'
        [IO.File]::WriteAllBytes($release, [byte[]](1, 2)); (Get-Item -LiteralPath $release).LastWriteTime = (Get-Date).AddMinutes(-10)
        [IO.File]::WriteAllBytes($debug, [byte[]](3, 4))
        Mock Get-AndroidLastProject { $proy }

        It "la mas reciente que se compilo; con -SinFirmar, la release sin firmar" {
            (Get-AndroidApkDelProyecto).FullName | Should Be $debug
            (Get-AndroidApkDelProyecto -SinFirmar).FullName | Should Be $release
            (Get-AndroidApkDelProyecto -Path $proy -SinFirmar).FullName | Should Be $release
        }

        It "sin release sin firmar, o sin proyecto, nada" {
            # Y sin errores en rojo: una carpeta que no existe no es un proyecto.
            $Error.Clear()
            $r = Get-AndroidApkDelProyecto -Path (Join-Path $RaizTmp 'no-es-un-proyecto') -SinFirmar
            "$r|$($Error.Count)" | Should Be '|0'
            $vacio = Join-Path $RaizTmp ('proy-vacio-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
            New-Item -ItemType Directory -Path (Join-Path $vacio 'app') -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $vacio 'app\build.gradle'), "plugins { id 'com.android.application' }`r`nandroid {`r`n}`r`n")
            Get-AndroidApkDelProyecto -Path $vacio | Should BeNullOrEmpty
        }

        # Los comandos, sin -Apk: con el ultimo proyecto apuntado (en un
        # %LOCALAPPDATA% de prueba) dicen cual usan; sin el, piden una. Despues
        # fallan por no haber SDK aqui, y eso ya no importa.
        foreach ($c in @(
            @{ Script = 'Start-AndroidApkInfo.ps1'; Usa = 'La ultima compilada del ultimo proyecto: '; Apk = $debug; Pide = 'Di que APK mirar' }
            @{ Script = 'Start-AndroidSign.ps1';    Usa = 'La release sin firmar del ultimo proyecto: '; Apk = $release; Pide = 'Di que APK firmar' })) {
            It "$($c.Script) sin -Apk: la del ultimo proyecto, o la pide si no hay" {
                $lad = Join-Path $RaizTmp ('lad-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
                $antes = $env:LOCALAPPDATA
                try {
                    $env:LOCALAPPDATA = $lad
                    $sin = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre $c.Script) 2>&1 | Out-String
                    "$LASTEXITCODE" | Should Be '1'
                    $sin | Should Match $c.Pide
                    New-Item -ItemType Directory -Path (Join-Path $lad 'CriisDevKit') -Force | Out-Null
                    [IO.File]::WriteAllText((Join-Path $lad 'CriisDevKit\android-proyecto.txt'), $proy)
                    $con = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre $c.Script) 2>&1 | Out-String
                    $con | Should Match ([regex]::Escape($c.Usa + $c.Apk))
                }
                finally { $env:LOCALAPPDATA = $antes }
            }
        }
    }

    Context "el paquete, si aun no se compilo" {
        Mock Get-AndroidLastProject { 'C:\proyectos\app' }
        Mock Get-AndroidProjectInfo { [PSCustomObject]@{ Fuente = 'C:\proyectos\app\app\build.gradle' } }
        Mock Get-AndroidBuiltApk { $null }
        Mock Get-AndroidApkInfo { throw 'no deberia leerse' }
        It "nulo, sin intentar leer una APK que no hay" {
            Get-AndroidPaqueteDelProyecto | Should BeNullOrEmpty
            # Que de verdad llego hasta buscar la APK (la de depuracion y despues cualquiera).
            Assert-MockCalled Get-AndroidBuiltApk -Scope It -Times 2 -Exactly
        }
    }

    It "sin enlace ni accion, el comando lo pide y sale con 1 (antes de tocar adb)" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-AndroidLink.ps1') 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match 'Di que enlace abrir'
    }

    It "ver el registro (63) saca el paquete igual, del mismo sitio" {
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidLog.ps1') -Raw) | Should Match 'Get-AndroidPaqueteDelProyecto -Path \$Path'
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidLink.ps1') -Raw) | Should Match 'Get-AndroidPaqueteDelProyecto -Path \$Path'
    }
}

Describe "Una APK ya hecha desde la opcion 60 (en -Path)" {

    $d = Join-Path $RaizTmp 'apk-suelta'
    New-Item -ItemType Directory -Path (Join-Path $d 'carpeta.apk') -Force | Out-Null
    $apk = Join-Path $d 'la que me pasaron.APK'
    [IO.File]::WriteAllText($apk, 'no es una apk de verdad')
    [IO.File]::WriteAllText((Join-Path $d 'notas.txt'), 'otro archivo')

    It "reconoce una .apk que existe (con espacios, comillas o en mayusculas)" {
        Test-AndroidApkRuta -Ruta $apk | Should Be $true
        Test-AndroidApkRuta -Ruta "`"$apk`"" | Should Be $true
    }
    It "no confunde con una APK: una carpeta, una .apk que no existe, otro archivo o nada" {
        Test-AndroidApkRuta -Ruta (Join-Path $d 'carpeta.apk') | Should Be $false
        Test-AndroidApkRuta -Ruta (Join-Path $d 'no-existe.apk') | Should Be $false
        Test-AndroidApkRuta -Ruta (Join-Path $d 'notas.txt') | Should Be $false
        Test-AndroidApkRuta -Ruta $d | Should Be $false
        Test-AndroidApkRuta -Ruta '' | Should Be $false
    }

    # Sin tocar el SDK: con -Depurar, una APK se corta enseguida diciendo que no se
    # puede depurar. Si -Path no se tomara como APK, diria "No existe la carpeta".
    It "Start-AndroidApp -Path <una .apk> va por el camino de -Apk" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-AndroidApp.ps1') -Path $apk -Depurar 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match 'no se puede depurar'
        $o | Should Not Match 'No existe la carpeta'
    }

    It "el menu (60) dice que vale tambien una .apk" {
        Get-TextoDelMenu | Should Match "Nueva 60 [^\r\n]*\{\s*Read-ProyectoAndroid [^\r\n]*\.apk ya hecha"
    }
}

Describe "Compilar sin red (--offline) si no cambio nada de las dependencias" {

    Mock Write-Host { }
    Mock Write-Log { }

    function Proyecto {
        param([string]$Nombre)
        $p = Join-Path $RaizTmp "offline-$Nombre"
        foreach ($d in 'app\src\main\java', 'app\build\intermediates', 'gradle\wrapper', 'buildSrc\src\main\kotlin', 'feature\login\src') {
            New-Item -ItemType Directory -Path (Join-Path $p $d) -Force | Out-Null
        }
        [IO.File]::WriteAllText((Join-Path $p 'settings.gradle'), "include ':app', ':feature:login'")
        [IO.File]::WriteAllText((Join-Path $p 'build.gradle'), "buildscript { }")
        [IO.File]::WriteAllText((Join-Path $p 'app\build.gradle'), "dependencies { implementation 'a:b:1.0' }")
        [IO.File]::WriteAllText((Join-Path $p 'feature\login\build.gradle.kts'), 'dependencies { }')
        [IO.File]::WriteAllText((Join-Path $p 'gradle\libs.versions.toml'), '[versions]')
        [IO.File]::WriteAllText((Join-Path $p 'gradle\wrapper\gradle-wrapper.properties'), 'distributionUrl=x')
        [IO.File]::WriteAllText((Join-Path $p 'buildSrc\src\main\kotlin\Deps.kt'), 'object Deps { }')
        [IO.File]::WriteAllText((Join-Path $p 'app\src\main\java\Main.java'), 'class Main { }')
        [IO.File]::WriteAllText((Join-Path $p 'app\build\intermediates\x.gradle'), 'generado')
        # Un .gradle que la app lleva como recurso: no es un script de su build.
        New-Item -ItemType Directory -Path (Join-Path $p 'app\src\main\assets') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $p 'app\src\main\assets\plantilla.gradle'), 'recurso')
        return $p
    }
    # Un gradlew.bat de mentira: apunta con que argumentos lo llamaron y hace lo
    # que diga -Modo: 'ok', 'cache' (con --offline le falta algo) o 'codigo'
    # (un error del codigo, con o sin red).
    function Gradlew {
        param([string]$Proyecto, [string]$Modo)
        $b = "@echo off`r`necho %*>>`"%~dp0llamadas.txt`"`r`n"
        if ($Modo -eq 'cache') {
            $b += "echo %* | findstr /c:`"--offline`" >nul && goto offline`r`necho BUILD SUCCESSFUL`r`nexit /b 0`r`n:offline`r`n" +
                  "echo Could not resolve all files for configuration ':app:debugCompileClasspath'.`r`n" +
                  "echo    No cached version of com.example:lib:1.0 available for offline mode.`r`nexit /b 1`r`n"
        }
        elseif ($Modo -eq 'sinred') {
            $b += "echo %* | findstr /c:`"--offline`" >nul && goto offline`r`necho Could not GET 'https://repo/x.pom'. Connection refused`r`nexit /b 1`r`n:offline`r`n" +
                  "echo    No cached version of com.example:lib:1.0 available for offline mode.`r`nexit /b 1`r`n"
        }
        elseif ($Modo -eq 'codigo') { $b += "echo e: file:///C:/p/Foo.kt:3:5 Unresolved reference: x`r`nexit /b 1`r`n" }
        else { $b += "echo BUILD SUCCESSFUL`r`nexit /b 0`r`n" }
        [IO.File]::WriteAllText((Join-Path $Proyecto 'gradlew.bat'), $b)
        Remove-Item -LiteralPath (Join-Path $Proyecto 'llamadas.txt') -Force -ErrorAction SilentlyContinue
    }
    function Llamadas { param([string]$Proyecto) @(Get-Content -LiteralPath (Join-Path $Proyecto 'llamadas.txt') -ErrorAction SilentlyContinue) }
    function Compilar { param([string]$Proyecto, [string]$Notas, [switch]$ConRed)
        Invoke-AndroidBuildOfflineSiPuede -Proyecto $Proyecto -Jdk 'C:\no-hace-falta' -Sdk 'C:\no-hace-falta' -Notas $Notas -ConRed:$ConRed }

    Context "que archivos cuentan" {
        $p = Proyecto 'archivos'
        $f = @(Get-AndroidDependencyFiles -Proyecto $p | ForEach-Object { $_.Substring($p.Length + 1) })

        It "los build de todos los modulos, el catalogo, el wrapper y el codigo de buildSrc" {
            foreach ($e in 'settings.gradle', 'build.gradle', 'app\build.gradle', 'feature\login\build.gradle.kts',
                           'gradle\libs.versions.toml', 'gradle\wrapper\gradle-wrapper.properties', 'buildSrc\src\main\kotlin\Deps.kt') {
                "$e=$($f -contains $e)" | Should Be "$e=True"
            }
        }
        It "ni el codigo de la app ni lo generado en build\" {
            $f -contains 'app\src\main\java\Main.java' | Should Be $false
            $f -contains 'app\src\main\assets\plantilla.gradle' | Should Be $false
            $f -contains 'app\build\intermediates\x.gradle' | Should Be $false
        }
    }

    Context "la huella" {
        $p = Proyecto 'huella'
        $antes = Get-AndroidDependencyFingerprint -Proyecto $p -Tarea 'assembleDebug'

        It "es la misma si no cambia nada, y distinta para otra tarea" {
            Get-AndroidDependencyFingerprint -Proyecto $p -Tarea 'assembleDebug' | Should Be $antes
            Get-AndroidDependencyFingerprint -Proyecto $p -Tarea 'testDebugUnitTest' | Should Not Be $antes
        }
        It "tocar el codigo de la app no la cambia" {
            [IO.File]::WriteAllText((Join-Path $p 'app\src\main\java\Main.java'), 'class Main { int x; }')
            Get-AndroidDependencyFingerprint -Proyecto $p -Tarea 'assembleDebug' | Should Be $antes
        }
        It "una dependencia nueva en un modulo si" {
            [IO.File]::WriteAllText((Join-Path $p 'feature\login\build.gradle.kts'), 'dependencies { implementation("c:d:2.0") }')
            Get-AndroidDependencyFingerprint -Proyecto $p -Tarea 'assembleDebug' | Should Not Be $antes
        }
        It "y una version en buildSrc tambien" {
            $q = Proyecto 'huella-bs'
            $h = Get-AndroidDependencyFingerprint -Proyecto $q -Tarea 'assembleDebug'
            [IO.File]::WriteAllText((Join-Path $q 'buildSrc\src\main\kotlin\Deps.kt'), 'object Deps { val x = "2.0" }')
            Get-AndroidDependencyFingerprint -Proyecto $q -Tarea 'assembleDebug' | Should Not Be $h
        }
    }

    Context "cuando vale ir sin red" {
        $ahora = [datetime]'2026-12-08T12:00:00Z'
        $ahora = $ahora.ToUniversalTime()
        It "misma huella y reciente: si" {
            Test-AndroidGradleOffline -Huella 'abc' -Nota ([PSCustomObject]@{ Huella = 'abc'; Fecha = $ahora.AddHours(-23) }) -Ahora $ahora | Should Be $true
        }
        It "sin nota, otra huella, de hace 24 h o del futuro: no" {
            Test-AndroidGradleOffline -Huella 'abc' -Nota $null -Ahora $ahora | Should Be $false
            Test-AndroidGradleOffline -Huella 'abc' -Nota ([PSCustomObject]@{ Huella = 'xyz'; Fecha = $ahora }) -Ahora $ahora | Should Be $false
            Test-AndroidGradleOffline -Huella 'abc' -Nota ([PSCustomObject]@{ Huella = 'abc'; Fecha = $ahora.AddHours(-24) }) -Ahora $ahora | Should Be $false
            Test-AndroidGradleOffline -Huella 'abc' -Nota ([PSCustomObject]@{ Huella = 'abc'; Fecha = $ahora.AddHours(1) }) -Ahora $ahora | Should Be $false
            Test-AndroidGradleOffline -Huella '' -Nota ([PSCustomObject]@{ Huella = ''; Fecha = $ahora }) -Ahora $ahora | Should Be $false
        }
        It "repetir con red solo si fallo por la cache, no por el codigo" {
            Test-GradleOfflineMiss -Texto 'No cached version of com.example:lib:1.0 available for offline mode.' | Should Be $true
            Test-GradleOfflineMiss -Texto "Plugin [id: 'com.android.application', version: '8.1.0'] was not found in any of the following sources:" | Should Be $true
            Test-GradleOfflineMiss -Texto 'e: file:///C:/p/Foo.kt:3:5 Unresolved reference: x' | Should Be $false
            Test-GradleOfflineMiss -Texto 'C:\p\Foo.java:3: error: cannot find symbol' | Should Be $false
        }
    }

    Context "las notas, una por proyecto y tarea" {
        $n = Join-Path $RaizTmp 'offline-notas-unidad.txt'
        It "se leen como se escribieron, sin pisar las de otros" {
            $f = ([datetime]'2026-12-08T10:00:00Z').ToUniversalTime()
            Set-AndroidOfflineNota -Proyecto 'C:\a' -Tarea 'assembleDebug' -Huella 'h1' -Fecha $f -Archivo $n
            Set-AndroidOfflineNota -Proyecto 'C:\b' -Tarea 'assembleDebug' -Huella 'h2' -Fecha $f -Archivo $n
            Set-AndroidOfflineNota -Proyecto 'C:\A\' -Tarea 'assembleDebug' -Huella 'h3' -Fecha $f -Archivo $n
            (Get-AndroidOfflineNota -Proyecto 'C:\a' -Tarea 'assembleDebug' -Archivo $n).Huella | Should Be 'h3'
            (Get-AndroidOfflineNota -Proyecto 'C:\b' -Tarea 'assembleDebug' -Archivo $n).Huella | Should Be 'h2'
            (Get-AndroidOfflineNota -Proyecto 'C:\a' -Tarea 'assembleDebug' -Archivo $n).Fecha | Should Be $f
            Get-AndroidOfflineNota -Proyecto 'C:\a' -Tarea 'testDebugUnitTest' -Archivo $n | Should BeNullOrEmpty
            Set-AndroidOfflineNota -Proyecto 'C:\a' -Tarea 'assembleDebug' -Quitar -Archivo $n
            Get-AndroidOfflineNota -Proyecto 'C:\a' -Tarea 'assembleDebug' -Archivo $n | Should BeNullOrEmpty
            (Get-AndroidOfflineNota -Proyecto 'C:\b' -Tarea 'assembleDebug' -Archivo $n).Huella | Should Be 'h2'
        }
    }

    Context "de verdad, con un gradlew.bat" {
        $p = Proyecto 'real'
        $notas = Join-Path $RaizTmp 'offline-notas-real.txt'

        It "la primera vez va con red y deja nota; la segunda, sin red" {
            Gradlew $p 'ok'
            $r = Compilar $p $notas
            $r.Ok | Should Be $true
            $r.Offline | Should Be $false
            @(Llamadas $p)[0] | Should Not Match '--offline'
            $nota = Get-AndroidOfflineNota -Proyecto $p -Tarea 'assembleDebug' -Archivo $notas

            Gradlew $p 'ok'
            $r = Compilar $p $notas
            $r.Offline | Should Be $true
            @(Llamadas $p)[0] | Should Match '--offline'
            # Una sin red no renueva la fecha: si no, las 24 h no se acabarian nunca.
            (Get-AndroidOfflineNota -Proyecto $p -Tarea 'assembleDebug' -Archivo $notas).Fecha | Should Be $nota.Fecha
        }

        It "si cambia una dependencia, otra vez con red" {
            [IO.File]::WriteAllText((Join-Path $p 'app\build.gradle'), "dependencies { implementation 'a:b:2.0' }")
            Gradlew $p 'ok'
            (Compilar $p $notas).Offline | Should Be $false
            @(Llamadas $p)[0] | Should Not Match '--offline'
        }

        It "-ConRed va con red aunque no haya cambiado nada" {
            Gradlew $p 'ok'
            (Compilar $p $notas -ConRed).Offline | Should Be $false
            @(Llamadas $p)[0] | Should Not Match '--offline'
        }

        It "si a la cache le faltaba algo, lo repite con red solo, y sale bien" {
            Gradlew $p 'cache'
            $r = Compilar $p $notas
            $r.Ok | Should Be $true
            $r.Offline | Should Be $false
            $l = @(Llamadas $p)
            $l.Count | Should Be 2
            $l[0] | Should Match '--offline'
            $l[1] | Should Not Match '--offline'
            Assert-MockCalled Write-Log -Scope It -ParameterFilter { $Message -match 'faltaba algo' }
            # Y como compilo con red, la siguiente vuelve a ir sin red.
            (Get-AndroidOfflineNota -Proyecto $p -Tarea 'assembleDebug' -Archivo $notas) | Should Not BeNullOrEmpty
        }

        It "un error del codigo sin red NO se repite (saldria igual) ni deja nota nueva" {
            $antes = Get-AndroidOfflineNota -Proyecto $p -Tarea 'assembleDebug' -Archivo $notas
            Gradlew $p 'codigo'
            $r = Compilar $p $notas
            $r.Ok | Should Be $false
            @(Llamadas $p).Count | Should Be 1
            (Get-AndroidOfflineNota -Proyecto $p -Tarea 'assembleDebug' -Archivo $notas).Fecha | Should Be $antes.Fecha
        }

        It "si falta algo y tampoco hay red, se olvida la nota: la proxima va directa con red" {
            $q = Proyecto 'real-sinred'
            Gradlew $q 'ok'
            Compilar $q $notas | Out-Null
            Get-AndroidOfflineNota -Proyecto $q -Tarea 'assembleDebug' -Archivo $notas | Should Not BeNullOrEmpty
            Gradlew $q 'sinred'
            $r = Compilar $q $notas
            $r.Ok | Should Be $false
            @(Llamadas $q).Count | Should Be 2
            Get-AndroidOfflineNota -Proyecto $q -Tarea 'assembleDebug' -Archivo $notas | Should BeNullOrEmpty
        }

        It "un error con red tampoco deja nota" {
            $q = Proyecto 'real-falla'
            Gradlew $q 'codigo'
            (Compilar $q $notas).Ok | Should Be $false
            Get-AndroidOfflineNota -Proyecto $q -Tarea 'assembleDebug' -Archivo $notas | Should BeNullOrEmpty
        }
    }

    It "Start-AndroidApp compila asi, y el reintento del certificado va con red" {
        $txt = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidApp.ps1') -Raw
        @([regex]::Matches($txt, 'Invoke-AndroidBuildOfflineSiPuede ')).Count | Should Be 2
        $txt | Should Match 'Invoke-AndroidBuildOfflineSiPuede [^\r\n]*-ConRed:\$ConRed'
        $txt | Should Match 'Invoke-AndroidBuildOfflineSiPuede [^\r\n]*-ConRed\r?\n'
        $txt | Should Not Match 'Invoke-AndroidBuild -Proyecto'
    }
}

Describe "El ultimo crash de la app" {

    # Como lo escribe "adb logcat -b crash -v threadtime": dos crashes, de apps
    # distintas, el de com.b el mas reciente.
    $buffer = @(
        '12-04 10:00:00.100  1111  1111 E AndroidRuntime: FATAL EXCEPTION: main'
        '12-04 10:00:00.100  1111  1111 E AndroidRuntime: Process: com.a, PID: 1111'
        '12-04 10:00:00.100  1111  1111 E AndroidRuntime: java.lang.RuntimeException: boom A'
        '12-04 10:00:00.100  1111  1111 E AndroidRuntime:     at com.a.Main.onCreate(Main.java:10)'
        '12-04 10:05:00.200  2222  2222 E AndroidRuntime: FATAL EXCEPTION: main'
        '12-04 10:05:00.200  2222  2222 E AndroidRuntime: Process: com.b, PID: 2222'
        '12-04 10:05:00.200  2222  2222 E AndroidRuntime: java.lang.NullPointerException: boom B'
        '12-04 10:05:00.200  2222  2222 E AndroidRuntime:     at com.b.Main.onCreate(Main.java:20)'
    ) -join "`n"

    It "sin paquete: el ultimo crash (com.b), con su traza y sin la cabecera de cada linea" {
        $c = Get-LogcatLastCrash -Texto $buffer
        $c | Should Match 'NullPointerException: boom B'
        $c | Should Match 'at com\.b\.Main\.onCreate'
        $c | Should Not Match 'boom A'
        $c | Should Match '^FATAL EXCEPTION'   # empieza por el FATAL, sin la hora/pid delante
    }

    It "con -Paquete, el ultimo crash de esa app" {
        (Get-LogcatLastCrash -Texto $buffer -Paquete 'com.a') | Should Match 'boom A'
        (Get-LogcatLastCrash -Texto $buffer -Paquete 'com.a') | Should Not Match 'boom B'
    }

    It "si esa app no crasheo, o no hay crash, devuelve nulo" {
        Get-LogcatLastCrash -Texto $buffer -Paquete 'com.x' | Should BeNullOrEmpty
        Get-LogcatLastCrash -Texto '' | Should BeNullOrEmpty
        Get-LogcatLastCrash -Texto '12-04 10:00:00.1  1  1 I Otra: nada que ver' | Should BeNullOrEmpty
    }
}

Describe "Traducir los errores de Gradle" {

    It "SDK no encontrado -> apunta a ANDROID_HOME / Doctor" {
        (Get-GradleErrorHint -Texto 'FAILURE: ... SDK location not found. Define a valid SDK location ...') | Should Match 'ANDROID_HOME'
    }
    It "no pudo bajar una dependencia -> red/proxy o repositorio" {
        (Get-GradleErrorHint -Texto 'Could not resolve com.foo:bar:1.0') | Should Match 'dependencia'
        (Get-GradleErrorHint -Texto 'Could not GET https://repo/.../x.pom. Received status code 403') | Should Match 'dependencia'
    }
    It "version de Java que no cuadra" {
        (Get-GradleErrorHint -Texto 'Unsupported class file major version 61') | Should Match 'version de Java'
        (Get-GradleErrorHint -Texto "Could not determine java version from '17.0.1'") | Should Match 'version de Java'
    }
    It "sin espacio en disco" {
        (Get-GradleErrorHint -Texto 'java.io.IOException: No space left on device') | Should Match 'espacio'
    }
    It "clase duplicada (conflicto de dependencias del proyecto)" {
        (Get-GradleErrorHint -Texto 'Duplicate class com.x.Y found in modules a and b') | Should Match 'misma clase'
    }
    It "un error que no se reconoce no inventa pista" {
        Get-GradleErrorHint -Texto 'algo raro que no esta en la lista' | Should BeNullOrEmpty
        Get-GradleErrorHint -Texto '' | Should BeNullOrEmpty
    }
}

Describe "Compilar mas rapido: cache de compilacion y modulos en paralelo" {

    # Ni el gradle.properties de verdad del usuario ni su GRADLE_USER_HOME: uno
    # de prueba, y se deja como estaba.
    $casa = Join-Path $RaizTmp 'gradle-casa'
    New-Item -ItemType Directory -Path $casa -Force | Out-Null
    $antes = $env:GRADLE_USER_HOME
    AfterEach { $env:GRADLE_USER_HOME = $antes; Remove-Item -LiteralPath (Join-Path $casa 'gradle.properties') -ErrorAction SilentlyContinue }

    function NuevoProy { param([string]$Props)
        $p = Join-Path $RaizTmp ('acel-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        if ($null -ne $Props) { [IO.File]::WriteAllText((Join-Path $p 'gradle.properties'), $Props) }
        return $p
    }
    function Acel { param($P) (Get-AndroidGradleAceleracion -Proyecto $P -GradleHome $casa) -join ' ' }

    It "sin nada que lo diga: las dos" {
        Acel (NuevoProy $null) | Should Be '--build-cache --parallel'
        Acel (NuevoProy "android.useAndroidX=true`norg.gradle.jvmargs=-Xmx2g`n") | Should Be '--build-cache --parallel'
    }
    It "si el gradle.properties del proyecto ya lo decide (a true o a false, con = : o espacio), se respeta" {
        Acel (NuevoProy "org.gradle.caching=false`n") | Should Be '--parallel'
        Acel (NuevoProy "  org.gradle.parallel = true`r`n") | Should Be '--build-cache'
        Acel (NuevoProy "org.gradle.caching: true`norg.gradle.parallel false`n") | Should Be ''
    }
    It "los comentarios y las claves que solo empiezan igual no cuentan" {
        Acel (NuevoProy "# org.gradle.caching=false`n!org.gradle.parallel=false`n") | Should Be '--build-cache --parallel'
        Acel (NuevoProy "org.gradle.caching.debug=true`norg.gradle.parallelism=2`n") | Should Be '--build-cache --parallel'
    }
    It "el gradle.properties del usuario tambien manda; por defecto, el de GRADLE_USER_HOME" {
        [IO.File]::WriteAllText((Join-Path $casa 'gradle.properties'), "org.gradle.parallel=false`n")
        Acel (NuevoProy $null) | Should Be '--build-cache'
        $env:GRADLE_USER_HOME = $casa
        (Get-AndroidGradleAceleracion -Proyecto (NuevoProy $null)) -join ' ' | Should Be '--build-cache'
    }

    # Que llegue de verdad a Gradle: un gradlew falso que escupe sus argumentos.
    It "compilar se los pasa a gradlew, despues de la tarea; y con --offline tambien" {
        $env:GRADLE_USER_HOME = $casa
        $p = NuevoProy "org.gradle.caching=true`n"
        [IO.File]::WriteAllText((Join-Path $p 'gradlew.bat'), "@echo off`r`necho ARGUMENTOS: %*`r`nexit /b 0`r`n")
        Mock Write-Host { }
        (Invoke-AndroidBuild -Proyecto $p -Jdk 'C:\no-hace-falta' -Sdk 'C:\no-hace-falta').Salida | Should Match 'ARGUMENTOS: assembleDebug --console=plain --parallel$'
        Remove-Item -LiteralPath (Join-Path $p 'gradle.properties')
        (Invoke-AndroidBuild -Proyecto $p -Jdk 'C:\no-hace-falta' -Sdk 'C:\no-hace-falta' -Tarea 'testDebugUnitTest' -Offline).Salida |
            Should Match 'ARGUMENTOS: testDebugUnitTest --console=plain --build-cache --parallel --offline$'
    }
    $env:GRADLE_USER_HOME = $antes
}

Describe "El modo rapido (daemon de Gradle)" {

    It "Get-AndroidGradleOpts: sin daemon por defecto, con daemon si se pide, y el resto igual" {
        $sin = Get-AndroidGradleOpts
        $con = Get-AndroidGradleOpts -ConDaemon
        $sin | Should Match 'org\.gradle\.daemon=false'
        $sin | Should Not Match 'daemon=true'
        $con | Should Match 'org\.gradle\.daemon=true'
        # Lo demas (memoria, procesos) no cambia entre los dos.
        foreach ($o in $sin, $con) { $o | Should Match 'Xmx1536m'; $o | Should Match 'workers\.max=2' }
    }

    # Que el flag llegue de verdad a Gradle: un gradlew falso que escupe su
    # GRADLE_OPTS. Asi se prueba el cableado, no solo la funcion.
    $p = Join-Path $RaizTmp 'daemon-proy'
    New-Item -ItemType Directory -Path $p -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $p 'gradlew.bat'), "@echo off`r`necho GRADLE_OPTS=%GRADLE_OPTS%`r`nexit /b 0`r`n")

    function OptsDe { param([switch]$ConDaemon)
        $l = New-Object System.Collections.Generic.List[string]
        Invoke-AndroidGradle -Proyecto $p -Jdk 'C:\no-hace-falta' -Sdk 'C:\no-hace-falta' -ConDaemon:$ConDaemon -Argumentos @('tarea') -Linea { param($x) $l.Add($x) } | Out-Null
        return ($l -join "`n")
    }

    It "por defecto, Gradle recibe daemon=false" {
        OptsDe | Should Match 'GRADLE_OPTS=.*org\.gradle\.daemon=false'
    }

    It "con -ConDaemon, Gradle recibe daemon=true" {
        OptsDe -ConDaemon | Should Match 'GRADLE_OPTS=.*org\.gradle\.daemon=true'
    }

    # android-shell.bat (la consola a mano) se queda sin daemon, como siempre.
    It "la consola generada sigue sin daemon" {
        $AndroidGradleOpts | Should Match 'org\.gradle\.daemon=false'
    }
}

Describe "La cache de la lista de clases de VS Code" {

    $proy = Join-Path $RaizTmp 'cache-proy'
    New-Item -ItemType Directory -Path (Join-Path $proy 'app'), (Join-Path $proy 'app\build\x'), (Join-Path $proy '.gradle') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $proy 'build.gradle'), 'raiz')
    [IO.File]::WriteAllText((Join-Path $proy 'settings.gradle'), 'incluye app')
    [IO.File]::WriteAllText((Join-Path $proy 'app\build.gradle'), 'dependencies { }')
    [IO.File]::WriteAllText((Join-Path $proy 'app\build\x\build.gradle'), 'generado, no cuenta')
    [IO.File]::WriteAllText((Join-Path $proy '.gradle\build.gradle'), 'cache, no cuenta')

    # Un jar y una carpeta de verdad, que la cache comprueba que sigan existiendo.
    $jar = Join-Path $RaizTmp 'cache-libs\android.jar'
    $src = Join-Path $proy 'app\src\main\java'
    New-Item -ItemType Directory -Path (Split-Path $jar), $src -Force | Out-Null
    [IO.File]::WriteAllText($jar, 'x')
    $cache = Join-Path $RaizTmp 'cache.json'

    It "Get-AndroidWorkspaceHash: 6 hex, estable, sin distinguir mayusculas, distinto por ruta" {
        $h = Get-AndroidWorkspaceHash -Proyecto 'C:\Proyectos\App'
        $h | Should Match '^[0-9a-f]{6}$'
        Get-AndroidWorkspaceHash -Proyecto 'c:\proyectos\app\' | Should Be $h
        Get-AndroidWorkspaceHash -Proyecto 'C:\Proyectos\Otra' | Should Not Be $h
    }

    It "Get-AndroidBuildFingerprint: coge los build/settings/properties, no lo de build\ ni .gradle\" {
        $f = Get-AndroidBuildFingerprint -Proyecto $proy
        $f | Should Match 'build\.gradle'
        $f | Should Match 'settings\.gradle'
        $f | Should Not Match '\\build\\'
        $f | Should Not Match '\\\.gradle\\'
    }

    It "la huella cambia si cambia un archivo de build" {
        $antes = Get-AndroidBuildFingerprint -Proyecto $proy
        [IO.File]::WriteAllText((Join-Path $proy 'app\build.gradle'), 'dependencies { implementation "otra" }')
        (Get-AndroidBuildFingerprint -Proyecto $proy) | Should Not Be $antes
    }

    Context "con Gradle simulado" {
        Mock Get-AndroidClasspath {
            [PSCustomObject]@{ Ok = $true; Fuentes = @($src); Jars = @($jar); Java = '1.8'; Detalle = $null }
        }

        It "la primera vez pregunta a Gradle y guarda la cache" {
            Remove-Item -LiteralPath $cache -Force -ErrorAction SilentlyContinue
            $r = Get-AndroidClasspathCached -Proyecto $proy -Jdk 'C:\jdk' -Cache $cache
            $r.Ok | Should Be $true
            $r.DeCache | Should Be $false
            Test-Path -LiteralPath $cache | Should Be $true
            Assert-MockCalled Get-AndroidClasspath -Times 1 -Scope It
        }

        It "la segunda vez, sin cambios, no vuelve a preguntar a Gradle" {
            $r = Get-AndroidClasspathCached -Proyecto $proy -Jdk 'C:\jdk' -Cache $cache
            $r.DeCache | Should Be $true
            $r.Jars | Should Be $jar
            Assert-MockCalled Get-AndroidClasspath -Times 0 -Scope It
        }

        It "si cambia un build.gradle, recalcula" {
            [IO.File]::WriteAllText((Join-Path $proy 'app\build.gradle'), 'dependencies { implementation "nueva" }')
            $r = Get-AndroidClasspathCached -Proyecto $proy -Jdk 'C:\jdk' -Cache $cache
            $r.DeCache | Should Be $false
            Assert-MockCalled Get-AndroidClasspath -Times 1 -Scope It
        }

        It "si falta un jar de la cache, recalcula" {
            # La cache quedo recien escrita y valida; al borrar el jar, ya no vale.
            Remove-Item -LiteralPath $jar -Force
            $r = Get-AndroidClasspathCached -Proyecto $proy -Jdk 'C:\jdk' -Cache $cache
            $r.DeCache | Should Be $false
            Assert-MockCalled Get-AndroidClasspath -Times 1 -Scope It
            [IO.File]::WriteAllText($jar, 'x')  # restaurar para otras pruebas
        }

        # Otro sabor tiene otras carpetas de codigo (src\dev\java).
        It "con otra variante recalcula, y se la pide a Gradle" {
            $r = Get-AndroidClasspathCached -Proyecto $proy -Jdk 'C:\jdk' -Cache $cache -Variante 'devDebug'
            $r.DeCache | Should Be $false
            Assert-MockCalled Get-AndroidClasspath -Times 1 -Exactly -Scope It -ParameterFilter { $Variante -eq 'devDebug' }
            (Get-AndroidClasspathCached -Proyecto $proy -Jdk 'C:\jdk' -Cache $cache -Variante 'devDebug').DeCache | Should Be $true
            (Get-AndroidClasspathCached -Proyecto $proy -Jdk 'C:\jdk' -Cache $cache).DeCache | Should Be $false
        }

        It "una cache de antes (sin variante) es de la debug: no recalcula sin sabores" {
            $g = Get-Content -LiteralPath $cache -Raw | ConvertFrom-Json
            $sin = [ordered]@{ Huella = $g.Huella; Fuentes = @($g.Fuentes); Jars = @($g.Jars); Java = $g.Java }
            [IO.File]::WriteAllText($cache, ($sin | ConvertTo-Json -Depth 5))
            (Get-AndroidClasspathCached -Proyecto $proy -Jdk 'C:\jdk' -Cache $cache).DeCache | Should Be $true
            Assert-MockCalled Get-AndroidClasspath -Times 0 -Scope It
        }
    }

    It "si Gradle falla, no guarda cache" {
        Remove-Item -LiteralPath $cache -Force -ErrorAction SilentlyContinue
        Mock Get-AndroidClasspath { [PSCustomObject]@{ Ok = $false; Fuentes = @(); Jars = @(); Java = $null; Detalle = 'Gradle: error' } }
        $r = Get-AndroidClasspathCached -Proyecto $proy -Jdk 'C:\jdk' -Cache $cache
        $r.Ok | Should Be $false
        Test-Path -LiteralPath $cache | Should Be $false
    }
}

Describe "Filtrar el registro de la app" {

    function Linea { param([string]$Nivel, [string]$Etiqueta, [string]$Msg = 'hola')
        ConvertFrom-LogcatLine -Linea "11-30 15:04:05.123  3263  3263 $Nivel ${Etiqueta}: $Msg" }

    It "sin filtros, cualquier linea pasa" {
        Test-LogcatLinea -Linea (Linea 'D' 'X') | Should Be $true
        Test-LogcatLinea -Linea (Linea 'E' 'X') | Should Be $true
    }

    It "por nivel, de ese para arriba por gravedad (W deja W/E/F, no D/I)" {
        Test-LogcatLinea -Linea (Linea 'I' 'X') -NivelMin 'W' | Should Be $false
        Test-LogcatLinea -Linea (Linea 'D' 'X') -NivelMin 'W' | Should Be $false
        Test-LogcatLinea -Linea (Linea 'W' 'X') -NivelMin 'W' | Should Be $true
        Test-LogcatLinea -Linea (Linea 'E' 'X') -NivelMin 'W' | Should Be $true
        Test-LogcatLinea -Linea (Linea 'F' 'X') -NivelMin 'W' | Should Be $true
    }

    It "el nivel no distingue mayusculas" {
        Test-LogcatLinea -Linea (Linea 'E' 'X') -NivelMin 'e' | Should Be $true
        Test-LogcatLinea -Linea (Linea 'W' 'X') -NivelMin 'e' | Should Be $false
    }

    It "por etiqueta, por trozo y sin distinguir mayusculas" {
        Test-LogcatLinea -Linea (Linea 'I' 'MiActivity') -Etiqueta 'activity' | Should Be $true
        Test-LogcatLinea -Linea (Linea 'I' 'MiActivity') -Etiqueta 'Otra'     | Should Be $false
    }

    It "los dos filtros a la vez: tiene que cumplir ambos" {
        Test-LogcatLinea -Linea (Linea 'E' 'MiActivity') -NivelMin 'W' -Etiqueta 'activity' | Should Be $true
        Test-LogcatLinea -Linea (Linea 'I' 'MiActivity') -NivelMin 'W' -Etiqueta 'activity' | Should Be $false
        Test-LogcatLinea -Linea (Linea 'E' 'Otra')       -NivelMin 'W' -Etiqueta 'activity' | Should Be $false
    }

    It "por -Buscar, solo las que llevan ese texto en etiqueta o mensaje (sin mayus/minus)" {
        Test-LogcatLinea -Linea (Linea 'I' 'Red' 'timeout al conectar') -Buscar 'TIMEOUT'   | Should Be $true   # en el mensaje, sin caja
        Test-LogcatLinea -Linea (Linea 'I' 'MiTimeout' 'ok')            -Buscar 'timeout'   | Should Be $true   # o en la etiqueta
        Test-LogcatLinea -Linea (Linea 'I' 'Red' 'todo bien')          -Buscar 'timeout'   | Should Be $false
        # Se combina con los demas filtros.
        Test-LogcatLinea -Linea (Linea 'I' 'Red' 'timeout') -NivelMin 'W' -Buscar 'timeout' | Should Be $false
    }

    It "Test-LogcatNivel: V D I W E F A valen (en cualquier caja), lo demas no" {
        foreach ($n in 'V', 'D', 'I', 'W', 'E', 'F', 'A', 'w', 'e') { "$n=$(Test-LogcatNivel -Nivel $n)" | Should Be "$n=True" }
        Test-LogcatNivel -Nivel 'X' | Should Be $false
        Test-LogcatNivel -Nivel ''  | Should Be $false
    }
}

Describe "Medir la app (77)" {

    # Lo que escriben Android 14 y Android 8, tal cual (los numeros, inventados).
    $meminfo14 = @'
** MEMINFO in pid 4321 [com.empresa.app] **
                   Pss  Private  Private  SwapPss      Rss     Heap     Heap     Heap
                 Total    Dirty    Clean    Dirty    Total     Size    Alloc     Free
                ------   ------   ------   ------   ------   ------   ------   ------
  Native Heap     9876     9800        0       12    11032    16384    12000     4384
  Dalvik Heap     4652     4600        0       20    18236     8192     6000     2192
        TOTAL    34905    30000     2000       52    83566    24576    18000     6576

 App Summary
                       Pss(KB)                        Rss(KB)
                        ------                         ------
           Java Heap:     4652                          18236
         Native Heap:     9876                          11032
                Code:     5432                          48976
               Stack:      624                            632
            Graphics:     3456                           3456
       Private Other:     2100
              System:     8765

           TOTAL PSS:    34905            TOTAL RSS:    83566       TOTAL SWAP PSS:       52
'@
    $meminfo8 = " App Summary`n                       Pss(KB)`n           Java Heap:     2048`n         Native Heap:     4096`n            Graphics:     1024`n`n               TOTAL:    20480       TOTAL SWAP PSS:        0`n"
    $gfxinfo = @'
** Graphics info for pid 4321 [com.empresa.app] **

Stats since: 123456789ns
Total frames rendered: 1234
Janky frames: 56 (4.54%)
Janky frames (legacy): 60 (4.86%)
50th percentile: 7ms
90th percentile: 12ms
95th percentile: 18ms
99th percentile: 40ms
'@

    It "la pantalla de inicio, de resolve-activity; sin ella, ninguna" {
        Get-AndroidActividadInicio -Salida "priority=0 preferredOrder=0 match=0x108000 specificIndex=-1 isDefault=false`r`ncom.empresa.app/.MainActivity`r`n" | Should Be 'com.empresa.app/.MainActivity'
        Get-AndroidActividadInicio -Salida 'No activity found' | Should BeNullOrEmpty
        Get-AndroidActividadInicio -Salida '' | Should BeNullOrEmpty
    }
    It "el arranque: media, mediana, la mas rapida y la mas lenta" {
        $r = Get-AndroidArranqueResumen -Ms @(800, 760, 740, 755, 745)
        "$($r.Veces)|$($r.Media)|$($r.Mediana)|$($r.Min)|$($r.Max)" | Should Be '5|760|755|740|800'
        (Get-AndroidArranqueResumen -Ms @(400, 100, 300, 200)).Mediana | Should Be 250
        (Get-AndroidArranqueResumen -Ms @(512)).Media | Should Be 512
        # Si es o no en frio, de LaunchState (Android 10 o mas).
        (ConvertFrom-AmStartOutput -Salida "Status: ok`nLaunchState: COLD`nActivity: com.empresa.app/.MainActivity`nTotalTime: 812`nComplete").Arranque | Should Be 'COLD'
    }
    It "la memoria, del resumen, en Android 14 (TOTAL PSS) y en Android 8 (TOTAL); sin proceso, nada" {
        $m = ConvertFrom-Meminfo -Salida $meminfo14
        "$($m.Total)|$($m.Java)|$($m.Nativa)|$($m.Graficos)" | Should Be ('{0}|{1}|{2}|{3}' -f 34.1, 4.5, 9.6, 3.4)
        $m = ConvertFrom-Meminfo -Salida $meminfo8
        "$($m.Total)|$($m.Java)|$($m.Nativa)|$($m.Graficos)" | Should Be ('{0}|{1}|{2}|{3}' -f 20, 2, 4, 1)
        ConvertFrom-Meminfo -Salida 'No process found for: com.empresa.app' | Should BeNullOrEmpty
    }
    It "la fluidez: los fotogramas lentos (la primera linea: la legacy va despues) y los percentiles" {
        $g = ConvertFrom-Gfxinfo -Salida $gfxinfo
        "$($g.Frames)|$($g.Lentos)|$($g.P50)|$($g.P90)|$($g.P95)|$($g.P99)" | Should Be '1234|56|7|12|18|40'
        $g.Porcentaje | Should Be 4.54
        ConvertFrom-Gfxinfo -Salida 'No process found' | Should BeNullOrEmpty
    }
    It "como cambio respecto a la anterior" {
        Format-AndroidMedidaCambio -Antes '800' -Ahora 920 | Should Be '+120 (+15%)'
        Format-AndroidMedidaCambio -Antes '34.1' -Ahora 33.6 | Should Be '-0.5 (-1%)'
        Format-AndroidMedidaCambio -Antes '760' -Ahora 760 | Should Be 'igual'
        Format-AndroidMedidaCambio -Antes '0' -Ahora 3.2 | Should Be '+3.2'
        Format-AndroidMedidaCambio -Antes '' -Ahora 5 | Should Be ''
        Format-AndroidMedidaCambio -Antes $null -Ahora 5 | Should Be ''
    }
    It "las medidas de antes: la ultima de esa app en ese telefono, y solo las ultimas -Max" {
        $f = Join-Path $RaizTmp 'medir\medidas.csv'
        $m = { param($app, $modelo, $ms) [PSCustomObject]@{ Fecha = '2026-12-11 10:00'; Paquete = $app; Version = '1.0'; Modelo = $modelo; ArranqueMs = $ms; ArranqueMediana = $ms; MemoriaMb = '30.5'; LentosPct = '' } }
        Get-AndroidMedidaAnterior -Paquete 'com.empresa.app' -Modelo 'Pixel 7' -Archivo $f | Should BeNullOrEmpty
        Add-AndroidMedida -Medida (& $m 'com.empresa.app' 'Pixel 7' 800) -Archivo $f
        Add-AndroidMedida -Medida (& $m 'com.empresa.app' 'sdk_gphone64' 1500) -Archivo $f
        Add-AndroidMedida -Medida (& $m 'com.otra.app' 'Pixel 7' 300) -Archivo $f
        (Get-AndroidMedidaAnterior -Paquete 'com.empresa.app' -Modelo 'Pixel 7' -Archivo $f).ArranqueMs | Should Be '800'
        Add-AndroidMedida -Medida (& $m 'com.empresa.app' 'Pixel 7' 820) -Archivo $f -Max 3
        (Get-AndroidMedidaAnterior -Paquete 'com.empresa.app' -Modelo 'Pixel 7' -Archivo $f).ArranqueMs | Should Be '820'
        @(Import-Csv -LiteralPath $f).Count | Should Be 3
    }

    Context "el comando de verdad, con un telefono de mentira" {
        # Un adb de mentira con el emulador abierto y la app instalada: cada
        # "am start" tarda lo siguiente de ADB_FALSO_TIEMPOS, la memoria es
        # ADB_FALSO_PSS (KB) y contesta gfxinfo. Como los otros: SDK externo en un
        # %LOCALAPPDATA% de prueba (ahi van tambien las medidas), en otro proceso.
        $base = Join-Path $RaizTmp ('medir-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
        $sdk = Join-Path $base 'sdk'
        foreach ($d in 'platform-tools', 'platforms') { New-Item -ItemType Directory -Path (Join-Path $sdk $d) -Force | Out-Null }
        Add-Type -OutputAssembly (Join-Path $sdk 'platform-tools\adb.exe') -OutputType ConsoleApplication -TypeDefinition @'
using System; using System.IO;
public static class AdbMedir {
    public static int Main(string[] a) {
        string todo = string.Join(" ", a);
        string log = Environment.GetEnvironmentVariable("ADB_FALSO_LOG");
        File.AppendAllText(log, todo + "\r\n");
        if (todo == "devices") { Console.WriteLine("List of devices attached"); Console.WriteLine("emulator-5554\tdevice"); return 0; }
        if (todo.Contains(" emu avd path")) { Console.WriteLine("C:\\avd\\x.avd"); Console.WriteLine("OK"); return 0; }
        if (todo.Contains("shell dumpsys package com.empresa.app")) { Console.WriteLine("  Package [com.empresa.app] (5c1a2b):"); Console.WriteLine("    versionName=1.4.2"); return 0; }
        if (todo.Contains("shell dumpsys package")) { Console.WriteLine("Activity Resolver Table:"); return 0; }
        if (todo.Contains("resolve-activity")) {
            Console.WriteLine("priority=0 preferredOrder=0 match=0x108000 specificIndex=-1 isDefault=false");
            if (Environment.GetEnvironmentVariable("ADB_FALSO_SINLAUNCHER") == "1") Console.WriteLine("No activity found"); else Console.WriteLine("com.empresa.app/.MainActivity");
            return 0;
        }
        if (todo.Contains("getprop ro.product.model")) { Console.WriteLine("sdk_gphone64_x86_64"); return 0; }
        if (todo.Contains("shell am start -S -W -n com.empresa.app/.MainActivity")) {
            string[] t = Environment.GetEnvironmentVariable("ADB_FALSO_TIEMPOS").Split(',');
            int n = 0; foreach (var l in File.ReadAllLines(log)) if (l.Contains("am start")) n++;
            Console.WriteLine("Stopping: com.empresa.app");
            Console.WriteLine("Starting: Intent { act=android.intent.action.MAIN cat=[android.intent.category.LAUNCHER] cmp=com.empresa.app/.MainActivity }");
            Console.WriteLine("Status: ok"); Console.WriteLine("LaunchState: COLD"); Console.WriteLine("Activity: com.empresa.app/.MainActivity");
            Console.WriteLine("TotalTime: " + t[(n - 1) % t.Length]); Console.WriteLine("WaitTime: 900"); Console.WriteLine("Complete");
            return 0;
        }
        if (todo.Contains("shell dumpsys meminfo com.empresa.app")) {
            Console.WriteLine(" App Summary"); Console.WriteLine("           Java Heap:     4652"); Console.WriteLine("         Native Heap:     9876"); Console.WriteLine("            Graphics:     3456");
            Console.WriteLine("           TOTAL PSS:    " + Environment.GetEnvironmentVariable("ADB_FALSO_PSS") + "            TOTAL RSS:    83566");
            return 0;
        }
        if (todo.Contains("shell dumpsys gfxinfo com.empresa.app reset")) return 0;
        if (todo.Contains("shell dumpsys gfxinfo com.empresa.app")) { Console.WriteLine("Total frames rendered: 200"); Console.WriteLine("Janky frames: 10 (5.00%)"); Console.WriteLine("90th percentile: 14ms"); Console.WriteLine("99th percentile: 33ms"); return 0; }
        return 1;
    }
}
'@
        $lad = Join-Path $base 'lad'
        New-Item -ItemType Directory -Path (Join-Path $lad 'CriisDevKit') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $lad 'CriisDevKit\android-sdk-externo.txt'), $sdk)
        $log = Join-Path $base 'llamadas.txt'

        function Medir { param([string[]]$A = @(), [string]$Tiempos = '800,760,740', [string]$Pss = '34905', [switch]$SinLauncher)
            Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
            $nombres = 'LOCALAPPDATA', 'ADB_FALSO_LOG', 'ADB_FALSO_TIEMPOS', 'ADB_FALSO_PSS', 'ADB_FALSO_SINLAUNCHER'
            $antes = @{}; foreach ($n in $nombres) { $antes[$n] = [Environment]::GetEnvironmentVariable($n, 'Process') }
            try {
                $env:LOCALAPPDATA = $lad; $env:ADB_FALSO_LOG = $log; $env:ADB_FALSO_TIEMPOS = $Tiempos; $env:ADB_FALSO_PSS = $Pss
                $env:ADB_FALSO_SINLAUNCHER = $(if ($SinLauncher) { '1' } else { '0' }); $env:CRIISDEVKIT_NOLOG = '1'
                $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-AndroidMeasure.ps1') @A 2>&1 | Out-String
                $codigo = $LASTEXITCODE
            }
            finally { foreach ($n in $nombres) { [Environment]::SetEnvironmentVariable($n, $antes[$n], 'Process') } }
            [PSCustomObject]@{ Codigo = $codigo; Salida = $o; Llamadas = @(if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log }) }
        }
        $csv = Join-Path $lad 'CriisDevKit\android-medidas.csv'

        It "la primera vez: abre en frio las veces pedidas, da media y memoria, y la guarda" {
            $r = Medir -A @('-Paquete', 'com.empresa.app', '-Veces', '3')
            $r.Codigo | Should Be 0
            @($r.Llamadas | Where-Object { $_ -like '*shell am start -S -W -n com.empresa.app/.MainActivity' }).Count | Should Be 3
            $r.Salida | Should Match 'Arranque en frio: 767 ms de media \(mediana 760, de 740 a 800 ms\)'
            $r.Salida | Should Match 'Memoria:\s+34[.,]1 MB'
            $r.Salida | Should Match 'Es la primera medida'
            $f = @(Import-Csv -LiteralPath $csv)
            "$($f.Count)|$($f[0].Paquete)|$($f[0].Version)|$($f[0].Modelo)|$($f[0].ArranqueMs)|$($f[0].MemoriaMb)" | Should Be '1|com.empresa.app|1.4.2|sdk_gphone64_x86_64|767|34.1'
        }
        It "la siguiente: la compara con la anterior en ese telefono" {
            $r = Medir -A @('-Paquete', 'com.empresa.app', '-Veces', '3') -Tiempos '900,880,920' -Pss '40960'
            $r.Codigo | Should Be 0
            $r.Salida | Should Match '900 ms de media.*\(\+133 \(\+17%\) respecto a la anterior\)'
            $r.Salida | Should Match '40 MB.*\(\+5\.9 \(\+17%\) respecto a la anterior\)'
            $r.Salida | Should Match 'La anterior: version 1\.4\.2'
        }
        It "con -Fluidez: reinicia los contadores, espera y dice los fotogramas lentos" {
            $r = Medir -A @('-Paquete', 'com.empresa.app', '-Veces', '1', '-Fluidez', '-Segundos', '5')
            $r.Codigo | Should Be 0
            ($r.Llamadas -join "`n") | Should Match 'gfxinfo com\.empresa\.app reset'
            $r.Salida | Should Match '5% de fotogramas lentos \(10 de 200\)'
            (@(Import-Csv -LiteralPath $csv)[-1]).LentosPct | Should Be '5'
        }
        It "una app que no esta, o sin pantalla de inicio: lo dice sin abrir nada" {
            $r = Medir -A @('-Paquete', 'com.no.esta')
            "$($r.Codigo)" | Should Be '1'
            $r.Salida | Should Match 'no esta instalada'
            $r = Medir -A @('-Paquete', 'com.empresa.app') -SinLauncher
            "$($r.Codigo)" | Should Be '1'
            $r.Salida | Should Match 'no tiene pantalla de inicio'
            @($r.Llamadas | Where-Object { $_ -like '*am start*' }).Count | Should Be 0
        }
    }
}

Remove-Item -LiteralPath $RaizTmp -Recurse -Force -ErrorAction SilentlyContinue
