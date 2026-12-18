#Requires -Version 5.1
<#
    Menu: los grupos y las opciones. Cada opcion es una fila de Get-Opciones:
    numero, grupo, seccion, texto, su .bat, palabras para buscarla y lo que
    pregunta. Una opcion nueva es una fila mas aqui, y nada mas. Y los numeros
    retirados, que no se reutilizan.

    Parte de lib\Menu.ps1, que es quien la carga (ver alli el orden).
#>

function Get-Grupos {
    <#
        Los grupos del menu, en el orden en que salen en la pantalla principal:
        la letra que abre cada uno, su nombre y de que va, en una linea. Las
        opciones de un grupo llevan numeros seguidos (Android del 60 al 77, PHP
        del 80 al 94...): el rango que se ensena al lado dice donde esta cada
        cosa sin abrirlo.
    #>
    $setup = @(Get-RuntimeCatalog | ForEach-Object { $_.Nombre })
    $instalar = if ($setup.Count -gt 3) { "$($setup[0..2] -join ', ') y $($setup.Count - 3) mas" } else { $setup -join ', ' }
    return @(
        [PSCustomObject]@{ Id = 'INSTALAR'; Letra = 'i'; Nombre = 'Instalar'; Resumen = $instalar }
        [PSCustomObject]@{ Id = 'USAR';     Letra = 'u'; Nombre = 'Usar';     Resumen = 'un shell, activarlo en toda terminal' }
        [PSCustomObject]@{ Id = 'MANTENER'; Letra = 'm'; Nombre = 'Mantener'; Resumen = 'diagnostico, actualizar, desinstalar' }
        [PSCustomObject]@{ Id = 'ENTORNO';  Letra = 'e'; Nombre = 'Entorno';  Resumen = 'devenv.json, llevarlo a otra maquina' }
        [PSCustomObject]@{ Id = 'OTROS';    Letra = 'o'; Nombre = 'Otros';    Resumen = 'software sin admin, Visual C++...' }
        [PSCustomObject]@{ Id = 'ANDROID';  Letra = 'a'; Nombre = 'Android';  Resumen = 'la app, el telefono, firmar una APK' }
        [PSCustomObject]@{ Id = 'PHP';      Letra = 'p'; Nombre = 'PHP';      Resumen = 'el proyecto, pruebas, estilo, MariaDB' }
    )
}

function Get-Opciones {
    <#
        Cada opcion es: numero, grupo, seccion dentro del grupo (o ninguna), texto,
        el .bat al que llama, otras palabras con las que se la busca (log,
        logcat...: las que no salen en su texto, ver Find-OpcionesMenu) y, al
        final, sus argumentos: ninguno, unos fijos (@('-Fix')) o un bloque que
        pregunta lo que haga falta y los devuelve (ver Preguntas.ps1 y Android.ps1).
        Los Setup salen del catalogo; el resto van a mano porque no son uno por
        runtime.

        Lo que pregunta cada opcion va aqui, con ella, y no en Invoke-Opcion:
        alli era un switch de 300 lineas por nombre ('php-servidor'...), y una
        opcion nueva se tocaba en dos sitios. Un nombre mal escrito no
        preguntaba nada, sin avisar.

        Los numeros van seguidos dentro de cada grupo y en el orden en que se
        usan. Hasta la 2.10 Android y PHP estaban intercalados (70-72 PHP, 73-74
        Android, 75-79 PHP, 80-82 Android...), porque cada opcion nueva cogia el
        siguiente numero libre.
    #>
    # -Telefono: trabaja con un telefono ya abierto. Sin ninguno, el menu ofrece
    # abrir el emulador antes (Invoke-Opcion) en vez de dejar que el comando falle.
    function Nueva { param($Num, $Grupo, $Seccion, $Texto, $Bat, $Busca, $Argumentos, [switch]$Telefono)
        [PSCustomObject]@{ Num = $Num; Grupo = $Grupo; Seccion = $Seccion; Texto = $Texto; Bat = $Bat; Clave = $null; Busca = $Busca; Argumentos = $Argumentos; Telefono = [bool]$Telefono }
    }

    # Empezar va aparte y con el 0: es lo primero que hace falta en un equipo
    # nuevo, y enterrado en un grupo no lo encontraba nadie.
    $ops = @(Nueva 0 'PRIMERO' $null 'Empezar en un equipo nuevo' 'Empezar.bat' 'inicio primeros pasos equipo nuevo')

    $n = 1
    foreach ($e in (Get-RuntimeCatalog)) {
        $o = Nueva $n 'INSTALAR' $null $e.Nombre "Setup-$($e.Carpeta)Env.bat" "$($e.Clave) $($e.Carpeta)" { param($Op) Read-VersionRuntime -Clave $Op.Clave }
        $o.Clave = $e.Clave
        $ops += $o
        $n++
    }

    $ops += Nueva 20 'USAR' $null 'Abrir un shell'             $null                'consola terminal cmd' {
        param($Op, $Estado)
        $e = Select-RuntimeInstalado -Estado $Estado -Para 'abrir'
        $Op.Bat = "Start-$($e.Carpeta)Env.bat"
    }
    $ops += Nueva 21 'USAR' $null 'Activar en toda terminal'   'Use-Env.bat'        'use-env path global' {
        param($Op, $Estado)
        $e = Select-RuntimeInstalado -Estado $Estado -Para 'activar'
        # Si hay varias lineas instaladas se toma la primera; el usuario
        # siempre puede llamar a Use-Env a mano para elegir otra.
        '-Runtime', $e.Carpeta, '-Version', ($Estado[$e.Clave] -split ',')[0].Trim()
    }
    $ops += Nueva 22 'USAR' $null 'Desactivar todo (Use-Env)'  'Use-Env.bat'        'use-env off path' @('-Off')
    $ops += Nueva 23 'USAR' $null 'Dar los JDK a VS Code'      'Use-VSCodeJava.bat' 'java jdk vscode'
    $ops += Nueva 24 'USAR' $null 'CA de la empresa en Java'   'Use-CorpCert.bat'   'certificado cacerts proxy ssl tls'

    $ops += Nueva 30 'MANTENER' 'Ver como esta' 'Diagnostico'                 'Doctor-Env.bat'    'doctor'
    $ops += Nueva 31 'MANTENER' 'Ver como esta' 'Diagnostico y reparar'       'Doctor-Env.bat'    'doctor fix arreglar' @('-Fix')
    $ops += Nueva 32 'MANTENER' 'Ver como esta' 'Informe para un ticket'      'Doctor-Env.bat'    'doctor report ticket' @('-Report')
    $ops += Nueva 33 'MANTENER' 'Ver como esta' 'Probar la red de la empresa' 'Doctor-Env.bat'    'proxy certificado ssl tls internet' @('-Red')
    $ops += Nueva 34 'MANTENER' 'Ver como esta' 'Verificar lo instalado'      'Verify-Env.bat'    'verify checksum sha'
    $ops += Nueva 35 'MANTENER' 'Actualizar'    'Ver actualizaciones'         'Update-Env.bat'    'update versiones nuevas'
    $ops += Nueva 36 'MANTENER' 'Actualizar'    'Aplicar actualizaciones'     'Update-Env.bat'    'update' @('-Apply')
    $ops += Nueva 38 'MANTENER' 'Quitar'        'Desinstalar'                 'Uninstall-Env.bat' 'uninstall borrar quitar eliminar php mariadb android' {
        # Los nombres, los que admite Uninstall-Env (una sola lista): asi PHP,
        # MariaDB y Android tambien se quitan desde aqui, y una errata se dice en
        # vez de acabar en un error de PowerShell.
        $nombres = @(Get-NombresDesinstalables)
        $mitad = [math]::Ceiling($nombres.Count / 2)
        Write-Ayuda "Uno: $(($nombres[0..($mitad - 1)] | ForEach-Object { $_.ToLowerInvariant() }) -join ', '),"  "$(($nombres[$mitad..($nombres.Count - 1)] | ForEach-Object { $_.ToLowerInvariant() }) -join ', ')." 'Vacio = TODO lo que instalo el kit (tus telefonos, tus bases y tus copias se preguntan aparte).'
        $r = Read-Texto -Prompt 'Que quitar'
        if (-not $r) { return '-Everything' }
        $n = @($nombres | Where-Object { $_ -eq $r })[0]
        if (-not $n) { Stop-Pregunta "'$r' no es ninguno de los de la lista." }
        '-Runtime', $n, '-All'
    }

    # El devenv.json va en el proyecto, y desde el menu "la carpeta actual" es la
    # del kit: la carpeta se pide siempre (antes la 41 y la 42 lo escribian en el kit).
    $ops += Nueva 40 'ENTORNO' $null 'Reproducir un devenv.json' 'Restore-Env.bat'   'devenv restore' {
        '-Path', (Read-Ruta -Prompt 'Carpeta del proyecto (o la ruta de su devenv.json)' -Obligatoria)
    }
    $ops += Nueva 41 'ENTORNO' $null 'Guardar devenv.json'       'Restore-Env.bat'   'devenv save' {
        Write-Ayuda 'Escribe un devenv.json con lo que tienes instalado, en la carpeta del proyecto (va con su codigo).'
        '-Save', '-Path', (Read-Ruta -Prompt 'Carpeta del proyecto' -Obligatoria)
    }
    $ops += Nueva 42 'ENTORNO' $null 'Fijar versiones (lock)'    'Restore-Env.bat'   'devenv lock lockfile' {
        Write-Ayuda 'Escribe el devenv.lock.json (las versiones exactas) junto al devenv.json del proyecto.'
        '-Lock', '-Path', (Read-Ruta -Prompt 'Carpeta del proyecto' -Obligatoria)
    }
    $ops += Nueva 43 'ENTORNO' $null 'Llevar a otra maquina'     'Export-Env.bat'    'export zip offline sin internet'
    $ops += Nueva 44 'ENTORNO' $null 'Traer de otra maquina'     'Import-Env.bat'    'import zip offline sin internet' {
        '-Path', (Read-Ruta -Prompt 'Ruta del .zip' -Obligatoria)
    }
    $ops += Nueva 45 'ENTORNO' $null 'Dejar listo un proyecto'   'Setup-Project.bat' 'proyecto setup-project' {
        '-Path', (Read-Ruta -Prompt 'Carpeta del proyecto' -Obligatoria)
    }

    $ops += Nueva 50 'OTROS' $null 'Instalar software sin admin'        'Install-NoAdmin.bat'   'portable instalador msi exe programa' {
        '-Path', (Read-Ruta -Prompt 'Ruta del instalador' -Obligatoria)
    }
    $ops += Nueva 51 'OTROS' $null 'Runtime de Visual C++'              'Install-VCRuntime.bat' 'dll msvcp vcruntime visual' { Read-OpcionVcRuntime }
    $ops += Nueva 52 'OTROS' $null 'Por que no arranca un programa'     'Doctor-App.bat'        'dll error exe falta' {
        '-Path', (Read-Ruta -Prompt 'Ruta del .exe (o de su carpeta)' -Obligatoria)
    }
    $ops += Nueva 53 'OTROS' $null 'Pruebas del kit'                    'Run-Tests.bat'         'tests pester'
    $ops += Nueva 54 'OTROS' $null 'Que bloquea un archivo o un puerto' 'Find-Lock.bat'         'lock bloqueado proceso puerto archivo' {
        Write-Ayuda 'Un puerto (un numero, p. ej. 5037) o un archivo (su ruta).'
        $r = Read-Ruta -Prompt 'Archivo o puerto' -Obligatoria
        if ($r -match '^\d+$') { '-Puerto', $r } else { '-Archivo', $r }
    }

    # Grupo propio y no INSTALAR: aquel sale del catalogo de runtimes, y el SDK
    # de Android no es un runtime con versiones que elegir. La 60 hace todo
    # (instala lo que falte la primera vez, compila y abre la app); el resto es
    # trabajar con la app, con el telefono y con las APK.
    $ops += Nueva 60 'ANDROID' 'La app'       'Compilar y probar una app'               'Start-AndroidApp.bat'      'build compilar run gradle apk emulador instalar' {
        Read-ProyectoAndroid 'La primera vez instala lo que falte (puede ser 1 GB); despues, solo compila y abre.' 'O la ruta de una .apk ya hecha (la que te pasaron): la instala y la abre sin compilar.'
    }
    $ops += Nueva 61 'ANDROID' 'La app'       'Depurar la app en VS Code'               'Start-AndroidApp.bat'      'debug depurar breakpoint' {
        Read-ProyectoAndroid 'La primera vez instala lo que falte (puede ser 1 GB); despues, solo compila y abre.'
        '-Depurar'
    }
    $ops += Nueva 62 'ANDROID' 'La app'       'Ejecutar las pruebas de la app'          'Start-AndroidApp.bat'      'tests unitarias junit' {
        Read-ProyectoAndroid 'Ejecuta las pruebas unitarias y ensena cuantas pasan y cuantas fallan.'
        '-Pruebas'
    }
    $ops += Nueva 63 'ANDROID' 'La app'       'Ver el registro de la app'               'Start-AndroidLog.bat'      'log logcat crash' -Telefono
    $ops += Nueva 64 'ANDROID' 'La app'       'Informe de la app para un ticket'        'Start-AndroidReport.bat'   'bugreport ticket zip crash' -Telefono {
        Write-Ayuda 'Junta en un .zip el registro, el ultimo crash,' 'los datos del telefono y de la app, y una foto de la pantalla.'
        if (Read-SiNo -Prompt 'Anadir el informe completo de Android (bugreport: 1-3 min, decenas de MB)?') { '-Completo' }
    }
    $ops += Nueva 65 'ANDROID' 'El telefono'  'Abrir el telefono'                       'Start-AndroidEmulator.bat' 'emulador avd'
    $ops += Nueva 66 'ANDROID' 'El telefono'  'Captura o video de la pantalla'          'Start-AndroidCapture.bat'  'screenshot foto video screenrecord' -Telefono {
        Write-Ayuda "Intro = una foto; 'v' = grabar un video."
        $r = Read-Texto -Prompt 'Foto [Intro] o video (v)'
        if ($r -and $r.ToLower().StartsWith('v')) {
            '-Video'
            $s = Read-Numero -Prompt 'Segundos de video [30]'
            if ($s) { '-Segundos', $s }
        }
    }
    $ops += Nueva 67 'ANDROID' 'El telefono'  'Abrir un enlace en la app (deep link)'   'Start-AndroidLink.bat'     'deep link intent url' -Telefono {
        Write-Ayuda 'Se abre con la app del ultimo proyecto compilado.' 'Te dice que pantalla lo abrio y cuanto tardo, o si nadie lo abre (el intent-filter no encaja).'
        '-Url', (Read-Ruta -Prompt 'Enlace (p. ej. miapp://producto/42)' -Obligatoria)
    }
    $ops += Nueva 68 'ANDROID' 'El telefono'  'Ajustes del telefono para probar'        'Start-AndroidSettings.bat' 'tema oscuro dark idioma letra avion animaciones red' -Telefono { Read-OpcionAjustesAndroid }
    $ops += Nueva 69 'ANDROID' 'El telefono'  'Quitar la app o borrar sus datos'        'Start-AndroidEmulator.bat' 'desinstalar uninstall borrar datos clear' -Telefono {
        # La del ultimo proyecto por defecto, como en la 60: Intro y listo. O de
        # la lista del telefono: 'l' (quitarla) o 'd l' (solo sus datos).
        $paquete = Get-AndroidPaqueteDelProyecto
        $r = Read-PaqueteAndroid -PorDefecto $paquete -Prompt "App que quitar (o 'd' y la app para solo borrar datos)" -Ayuda @('El nombre de la app es su paquete (com.empresa.app).', "Pon 'd' delante para solo borrar sus datos (la deja como recien instalada, sin quitarla): 'd' sola, los de la del ultimo proyecto.")
        $t = @($r -split '\s+', 2)
        if ($t[0] -in @('d', 'datos', 'limpiar')) {
            $p = if ($t.Count -ge 2) { Resolve-PaqueteElegido -Texto $t[1].Trim() } else { $paquete }
            if (-not $p) { Stop-Pregunta "Falta la app: d com.empresa.app" }
            return @('-Limpiar', '-Paquete', $p)
        }
        '-Desinstalar', '-Paquete', $r
    }
    $ops += Nueva 70 'ANDROID' 'El telefono'  'Traer un archivo del telefono (o shell)' 'Start-AndroidPull.bat'     'pull adb shell' -Telefono {
        Write-Ayuda 'Da la ruta del archivo EN EL TELEFONO (p. ej. /sdcard/Download/x.txt), o de la carpeta de' 'tu app (p. ej. /data/data/com.empresa.app/databases/app.db, si es de depuracion).' "Escribe 's' para abrir en su lugar un shell de adb en el telefono."
        $r = Read-Texto -Prompt "Ruta en el telefono (o 's' para shell)" -Obligatoria
        if ($r -in @('s', 'shell')) { return '-Shell' }
        '-Remoto', $r
        $d = Read-Ruta -Prompt 'Carpeta del PC donde dejarlo' -PorDefecto (Get-AndroidCarpetaTraidos)
        if ($d) { '-Local', $d }
    }
    $ops += Nueva 71 'ANDROID' 'El telefono'  'Gestionar los telefonos virtuales'       'Start-AndroidPhones.bat'   'avd emulador ram' {
        # Por su numero en la lista (o por su nombre): escribir "kit-api34" exacto
        # era facil de errar, y el error salia despues, en el comando.
        $avds = @(Get-AndroidAvds)
        if ($avds.Count) { Write-Host ""; for ($i = 0; $i -lt $avds.Count; $i++) { Write-Host ("    {0,2}  {1}" -f ($i + 1), $avds[$i]) } }
        Write-Ayuda 'Intro = verlos con su RAM, su pantalla y su Android.' 'b y su numero = borrarlo;  r y su numero = rehacerlo con otra RAM (vale tambien su nombre).'
        $t = @("$(Read-Texto -Prompt 'Opcion')" -split '\s+', 2)
        if (-not $t[0]) { return }
        if ($t[0] -notin @('b', 'borrar', 'r', 'rehacer')) { Stop-Pregunta "'$($t[0])' no es ninguna: Intro, b y su numero, o r y su numero." }
        if ($t.Count -lt 2) { Stop-Pregunta "Falta cual: $($t[0]) 1" }
        $avd = Resolve-TelefonoVirtual -Texto $t[1].Trim() -Lista $avds
        if ($t[0] -in @('b', 'borrar')) { return @('-Borrar', $avd) }
        '-Rehacer', $avd
        $ram = Read-Numero -Prompt 'RAM en MB [la que tenga]'
        if ($ram) { '-Ram', $ram }
    }
    $ops += Nueva 72 'ANDROID' 'APK y Gradle' 'Inspeccionar una APK (sin instalar)'     'Start-AndroidApkInfo.bat'  'aapt manifest permisos version' {
        # Por defecto, la ultima que se compilo del ultimo proyecto.
        $hecha = Get-AndroidApkDelProyecto
        Write-Ayuda 'La APK a mirar (un .apk; no se instala, solo se lee).' $(if ($hecha) { 'Intro = la ultima que compilaste.' })
        '-Apk', (Read-Ruta -Prompt 'Ruta de la APK' -PorDefecto $(if ($hecha) { $hecha.FullName }) -Obligatoria)
    }
    $ops += Nueva 73 'ANDROID' 'APK y Gradle' 'Firmar una APK'                          'Start-AndroidSign.bat'     'apksigner keystore release firma' {
        # Por defecto, la release sin firmar del ultimo proyecto.
        $hecha = Get-AndroidApkDelProyecto -SinFirmar
        Write-Ayuda 'La APK a firmar: normalmente la de release sin firmar' '(app\build\outputs\apk\release\app-release-unsigned.apk).' 'Se firma con el keystore de PRUEBAS del kit: vale para instalar o compartir, no para Play Store.' $(if ($hecha) { 'Intro = la release sin firmar del ultimo proyecto.' })
        '-Apk', (Read-Ruta -Prompt 'Ruta de la APK' -PorDefecto $(if ($hecha) { $hecha.FullName }) -Obligatoria)
    }
    $ops += Nueva 74 'ANDROID' 'APK y Gradle' 'Limpiar la cache de Gradle'              'Clear-AndroidGradle.bat'   'gradle cache'
    # Las nuevas, con el numero siguiente (las de antes no cambian de numero) y
    # en su seccion: la pantalla del grupo las pone con las suyas.
    $ops += Nueva 75 'ANDROID' 'El telefono'  'Conectar un movil por Wi-Fi'             'Start-AndroidWifi.bat'     'wifi inalambrico wireless sin cable adb pair connect tcpip' { Read-OpcionWifiAndroid }
    $ops += Nueva 76 'ANDROID' 'La app'       'Permisos de la app (dar, quitar)'        'Start-AndroidPermissions.bat' 'permisos permissions camara ubicacion notificaciones grant revoke' -Telefono { Read-OpcionPermisosAndroid }
    $ops += Nueva 77 'ANDROID' 'La app'       'Medir la app (arranque, memoria)'        'Start-AndroidMeasure.bat'  'medir rendimiento performance arranque startup memoria meminfo fluidez jank gfxinfo' -Telefono {
        # La del ultimo proyecto por defecto, como en la 69 y la 76.
        '-Paquete', (Read-PaqueteAndroid -Ayuda 'Cuanto tarda en abrir (de media), cuanta memoria usa y, si quieres, si va fluida; y como era la vez anterior en este telefono.')
        $n = Read-Numero -Prompt 'Cuantas veces abrirla para medir el arranque [5]'
        if ($n) {
            if ([int]$n -lt 1 -or [int]$n -gt 20) { Stop-Pregunta 'Entre 1 y 20 veces.' }
            '-Veces', $n
        }
        if (Read-SiNo -Prompt 'Medir tambien la fluidez (usar la app 15 segundos mientras mide)?') { '-Fluidez' }
    }

    # Grupo propio y no INSTALAR, como Android: PHP no sale del catalogo de
    # runtimes (lleva su propio Composer y su CA en php.ini). Las de proyecto
    # preguntan la carpeta con Read-CarpetaPhp: la de la ultima vez por defecto.
    $ops += Nueva 80 'PHP' 'Instalar y abrir' 'Instalar PHP y Composer'                      'Setup-PhpEnv.bat'     'instalar composer version' {
        # La version se elegia solo por consola (-PhpVersion): desde el menu era
        # siempre la por defecto, y un proyecto que pide otra no tenia como.
        Write-Ayuda "Version: Intro = la $PhpLineaPorDefecto. O la linea que pida tu proyecto (p. ej. 8.3): va al lado de las que ya tengas."
        $v = Read-Texto -Prompt 'Version de PHP'
        if ($v) {
            if ($v -notmatch '^\d+\.\d+$') { Stop-Pregunta "'$v' no es una linea de PHP (como 8.3)." }
            '-PhpVersion', $v
        }
    }
    $ops += Nueva 81 'PHP' 'Instalar y abrir' 'Abrir PHP (shell)'                            'Start-PhpEnv.bat'     'consola terminal'
    # 'c': lo que no se puede bajar (un Nexus que no responde) sale de la carpeta
    # vendor de otro equipo. Se recuerda: la proxima vez, Intro ya la usa.
    $ops += Nueva 82 'PHP' 'El proyecto'      'Preparar un proyecto (composer)'              'Start-PhpProject.bat' 'composer install laravel symfony slim nuevo copia vendor nexus vulnerables' {
        Write-Ayuda "Intro = 'composer install' en un proyecto que ya tiene composer.json." "'c' = instalarlo con una copia de paquetes (la carpeta vendor de otro equipo), para lo que no se puede" "bajar; se recuerda, y la proxima vez Intro ya la usa. 'sin' = esta vez sin ella. 'p' = volver a preguntar lo que contestaste la otra vez." 'O escribe un framework para empezar uno nuevo: laravel, symfony o slim.'
        $r = Read-Texto -Prompt 'Framework para uno nuevo, c, sin, p, o Intro para instalar dependencias'
        if (-not $r) { return (Read-CarpetaPhp) }
        if ($r -eq 'c') { return @('-Copia', (Read-Ruta -Prompt 'Copia de paquetes (la carpeta vendor, o la que la tiene)' -Obligatoria)) + @(Read-CarpetaPhp) }
        if ($r -eq 'sin') { return @('-SinCopia') + @(Read-CarpetaPhp) }
        if ($r -eq 'p') { return @('-Preguntar') + @(Read-CarpetaPhp) }
        '-Nuevo', $r.ToLower(), '-Path', (Read-Ruta -Prompt 'Carpeta NUEVA del proyecto' -Obligatoria)
    }
    $ops += Nueva 83 'PHP' 'El proyecto'      'Revisar el proyecto (extensiones, seguridad)' 'Start-PhpCheck.bat'   'extensiones ext requisitos composer.json composer.lock audit vulnerabilidades cve adaptar phalcon dblib deshacer' {
        Write-Ayuda 'Revisa la version de PHP y las extensiones que necesita el proyecto (su composer.json, sus dependencias' 'y su codigo) y, si quieres, si alguna dependencia tiene una vulnerabilidad conocida. Si su codigo se puede' 'adaptar a este equipo (de Phalcon 4 a 5, de dblib a sqlsrv), ensena cada cambio y pregunta.' "'d' en vez de la carpeta = deshacer lo que el kit adapto en su codigo."
        # La carpeta, de primeras (lo normal es revisarlo): 'd' ahi mismo, deshacer.
        $c = @(Read-CarpetaPhp -Prompt 'Carpeta del proyecto (o d para deshacer lo adaptado)')
        if ($c[1] -eq 'd') { return @('-Deshacer') + @(Read-CarpetaPhp) }
        $c
        if (Read-SiNo -Prompt 'Buscar tambien vulnerabilidades conocidas (composer audit, va a la red)?' -SiPorDefecto) { '-Audit' }
        if (Read-SiNo -Prompt 'Y poner las extensiones que falten (las de PHP se activan; las demas, como Phalcon, se bajan)?') { '-Arreglar' }
    }
    $ops += Nueva 84 'PHP' 'El proyecto'      'Servidor web de desarrollo (php -S)'          'Start-PhpServer.bat'  'servidor web localhost' {
        Write-Ayuda "La carpeta del proyecto PHP. Si tiene 'public', sirve esa (Laravel/Symfony)." 'Se abre en http://localhost:PUERTO; para el servidor con Ctrl+C.'
        Read-CarpetaPhp
        $p = Read-Numero -Prompt 'Puerto [8000]'
        if ($p) { '-Puerto', $p }
    }
    $ops += Nueva 85 'PHP' 'El proyecto'      'Depurar con Xdebug en VS Code'                'Start-PhpDebug.bat'   'xdebug debug depurar breakpoint' {
        Write-Ayuda 'Baja Xdebug, lo activa en el php.ini y escribe el .vscode\launch.json del proyecto.' 'Da la carpeta del proyecto donde dejar el launch.json.'
        Read-CarpetaPhp
    }
    $ops += Nueva 86 'PHP' 'El proyecto'      'Consola del framework (artisan, bin/console)' 'Start-PhpConsole.bat' 'artisan bin/console migrate laravel symfony' {
        Write-Ayuda 'php artisan (Laravel), php bin/console (Symfony)... con el PHP que pide el proyecto.'
        Read-CarpetaPhp
        $c = Read-Texto -Prompt 'Comando (p. ej. migrate, make:controller Factura; vacio = la lista)'
        if ($c) { '--'; ConvertFrom-PhpConsolaTexto -Texto $c }
    }
    $ops += Nueva 87 'PHP' 'El proyecto'      'Scripts de Composer (composer run)'           'Start-PhpScript.bat'  'composer run scripts' {
        Write-Ayuda 'Los scripts del composer.json (test, lint, dev...). Vacio = ver cuales hay.'
        Read-CarpetaPhp
        $c = Read-Texto -Prompt 'Script, y lo que quieras pasarle (vacio = la lista)'
        if ($c) { '--'; ConvertFrom-PhpConsolaTexto -Texto $c }
    }
    $ops += Nueva 88 'PHP' 'El codigo'        'Ejecutar las pruebas (PHPUnit/Pest)'          'Start-PhpTest.bat'    'phpunit pest tests' {
        Write-Ayuda 'La carpeta del proyecto PHP (con PHPUnit o Pest en vendor\bin).'
        Read-CarpetaPhp
        if (Read-SiNo -Prompt 'Con cobertura (que lineas de tu codigo ejecutan las pruebas; tarda mas)?') { '-Cobertura' }
    }
    $ops += Nueva 89 'PHP' 'El codigo'        'Revisar sin ejecutar (lint + validate)'       'Start-PhpLint.bat'    'lint sintaxis validate' {
        Write-Ayuda 'La carpeta del proyecto PHP. Revisa la sintaxis (.php) y el composer.json, sin ejecutar nada.'
        Read-CarpetaPhp
    }
    $ops += Nueva 90 'PHP' 'El codigo'        'Analisis estatico (PHPStan)'                  'Start-PhpAnalyze.bat' 'phpstan psalm' {
        Write-Ayuda 'Busca errores sin ejecutar nada (metodos que no existen, tipos que no encajan...).' 'Usa el PHPStan del proyecto si lo trae; si no, uno comprobado del kit.'
        Read-CarpetaPhp
        $n = Read-Texto -Prompt 'Nivel, de 0 (lo basico) a 10 (vacio = el del proyecto, o 2)'
        if ($n) { '-Nivel', $n }
    }
    $ops += Nueva 91 'PHP' 'El codigo'        'Estilo de codigo (revisar o arreglar)'        'Start-PhpStyle.bat'   'php-cs-fixer pint phpcs formato psr-12' {
        Write-Ayuda 'Revisa el formato (espacios, llaves, lineas en blanco...) con el formateador del proyecto,' 'o con PSR-12 si no trae ninguno. Revisar no cambia nada.'
        Read-CarpetaPhp
        if (Read-SiNo -Prompt 'Arreglarlo ademas de revisarlo? Antes guarda una copia de lo que cambie') { '-Arreglar' }
    }
    # Con el numero siguiente del grupo; la pantalla la pone con las de su seccion.
    $ops += Nueva 92 'PHP' 'El proyecto'      'Ver el registro del proyecto (log)'           'Start-PhpLog.bat'     'log registro laravel.log dev.log errores tail' {
        Write-Ayuda 'El registro del framework (laravel.log, var\log\dev.log...) en vivo, con los errores en rojo.' 'Ctrl+C para parar y volver al menu.'
        Read-CarpetaPhp
        if (Read-SiNo -Prompt 'Solo avisos y errores?') { '-Nivel', 'warning' }
    }
    $ops += Nueva 93 'PHP' 'La base de datos' 'Instalar MariaDB (sin admin)'                'Setup-MariaDB.bat'    'mariadb mysql base de datos bd sql instalar'
    $ops += Nueva 94 'PHP' 'La base de datos' 'MariaDB: arrancar, parar, crear una base'     'Start-MariaDB.bat'    'mariadb mysql base de datos bd sql arrancar parar consola' {
        Write-Ayuda 'Intro = arrancarla (si no lo esta) y ver como esta y que bases hay.' 'b = crear la base de un proyecto (con su usuario y lo del .env);  c = su consola;  p = pararla.' 'e = copiar la base de un proyecto a un .sql;  i = cargar un .sql en ella (antes guarda una copia).'
        $e = "$(Read-Texto -Prompt 'Que hacer')".ToLowerInvariant()
        if (-not $e) { return }
        if ($e -in @('p', 'parar')) { return '-Parar' }
        if ($e -in @('c', 'consola')) { return '-Consola' }
        if ($e -in @('b', 'base', 'crear')) {
            '-CrearBase'; Read-CarpetaPhp
            if (Read-SiNo -Prompt 'Escribir la conexion en el .env del proyecto (guarda antes una copia del que hay)?' -SiPorDefecto) { '-EscribirEnv' }
            return
        }
        if ($e -in @('e', 'exportar')) { '-Exportar'; Read-CarpetaPhp; return }
        if ($e -in @('i', 'importar')) { '-Importar', (Read-Ruta -Prompt 'El .sql que cargar' -Obligatoria); Read-CarpetaPhp; return }
        Stop-Pregunta "'$e' no es ninguna: Intro, b, c, e, i o p."
    }
    # Las extensiones que no vienen con PHP (Phalcon...) son de una linea de PHP:
    # con varias instaladas, se pregunta en cual (Read-LineaPhpInstalada).
    $ops += Nueva 95 'PHP' 'Instalar y abrir' 'Extensiones (Phalcon, pdo_pgsql...)'          'Setup-PhpExtension.bat' 'extension extensiones phalcon pecl apcu pgsql postgres postgresql dll' {
        Write-Ayuda 'Una extension que no viene con PHP (phalcon, redis, apcu...): la que encaja con tu PHP.' "O una que viene apagada (pdo_pgsql, gd): solo la activa. 'l' = las que puso el kit; 'q phalcon' = quitarla."
        $r = Read-Texto -Prompt 'Extension' -Obligatoria
        if ($r -in @('l', 'lista')) { return @('-Lista') }
        $quitar = $r -match '^q\s+(\S+)$'
        if ($quitar) { $r = $Matches[1] }
        $r = $r.ToLowerInvariant()
        if (-not (Test-PhpExtensionNombre -Nombre $r)) { Stop-Pregunta "'$r' no es un nombre de extension (como phalcon o pdo_pgsql)." }
        $a = @('-Nombre', $r)
        if ($quitar) { $a += '-Quitar' }
        else {
            $v = Read-Texto -Prompt 'Version (Intro = la mas nueva que haya para tu PHP)'
            if ($v) {
                if ($v -notmatch '^\d+(\.\d+)+$') { Stop-Pregunta "'$v' no es una version (como 5.9.3)." }
                $a += @('-Version', $v)
                # Fijada para un proyecto: en su PHP, y la 83 la vigila.
                $p = Read-Ruta -Prompt 'Fijarla para un proyecto (su carpeta; Intro = no)'
                if ($p) { return ($a + @('-Path', $p)) }
            }
        }
        $a + @(Read-LineaPhpInstalada)
    }
    # Un proyecto que no dice su version de PHP (o la dice mal) iba siempre con la
    # mas reciente: aqui se fija la suya, sin tocar su composer.json.
    $ops += Nueva 96 'PHP' 'El proyecto'      'Version de PHP de un proyecto (fijarla)'      'Use-PhpVersion.bat'   'version linea fijar php-version composer' {
        Read-CarpetaPhp
        $lineas = @(Get-InstalledPhp | ForEach-Object { $_.Name -replace '^php-', '' } | Sort-Object { [version]$_ } -Descending)
        Write-Ayuda "Intro = ver con cual trabaja y por que. Una linea instalada ($(if ($lineas.Count) { $lineas -join ', ' } else { 'ninguna todavia' })) = fijarla para este proyecto; 'q' = quitar la fijada."
        $r = Read-Texto -Prompt 'Version'
        if (-not $r) { return }
        if ($r -in @('q', 'quitar')) { '-Quitar'; return }
        if ($r -notmatch '^\d+\.\d+$') { Stop-Pregunta "'$r' no es una linea de PHP (como 8.3)." }
        '-Version', $r
    }
    # Lo que la app lee con getenv() (la ruta de su config, sus claves), fuera de
    # su repositorio. El valor lo pregunta el propio comando: una clave, sin que se vea.
    $ops += Nueva 97 'PHP' 'El proyecto'      'Variables de entorno de un proyecto'          'Set-PhpVariables.bat' 'variables entorno env getenv setenv config clave secreto' {
        Read-CarpetaPhp
        Write-Ayuda "Intro = ver las suyas. Un NOMBRE = darle valor (lo pregunta; las claves, cifradas y sin que se vean)." "'c NOMBRE' = guardarla cifrada aunque no lo parezca; 'q NOMBRE' = quitarla; 'l' = las de todos los proyectos." "'b' = sus conexiones a base de datos (su config.json: servidor, puerto, base, usuario y clave); 'b d' = su config.json como estaba."
        $r = Read-Texto -Prompt 'Variable'
        if (-not $r) { return }
        if ($r -match '^b(\s+d)?$') { return @('-Conexiones') + @($(if ($Matches[1]) { '-Deshacer' })) }
        if ($r -in @('l', 'lista')) { return @('-Lista') }
        $a = @()
        if ($r -match '^([cq])\s+(\S+)$') { $a += $(if ($Matches[1] -eq 'q') { '-Quitar' } else { '-Secreta' }); $r = $Matches[2] }
        if (-not (Test-PhpVariableNombre -Nombre $r)) { Stop-Pregunta "'$r' no vale como nombre de variable (letras, numeros y _, como APP_CONFIG)." }
        @('-Nombre', $r) + $a
    }
    # Las de un Nexus o un GitLab de la empresa: cifradas, fuera de Php\. La clave la
    # pregunta el propio comando, sin que se vea (aqui saldria en la linea que se ejecuta).
    $ops += Nueva 98 'PHP' 'El proyecto'      'Credenciales de Composer (repos privados)'    'Set-ComposerAuth.bat' 'credenciales usuario clave token nexus gitlab github privado auth.json 401 403 probar responde curl' {
        Write-Ayuda "Intro = las que pide un proyecto (las que falten, las pregunta). Un servidor (o la URL de su composer.json) = darle usuario y clave." "'p' = probar los repositorios privados del proyecto (si responden, si las credenciales valen y si tienen lo suyo)." "'github' = un token de GitHub; 'q servidor' = quitarla; 'l' = las guardadas; 'i' = cifrar las que Composer guardo en claro."
        $r = Read-Texto -Prompt 'Servidor'
        if (-not $r) { return (Read-CarpetaPhp) }
        if ($r -in @('p', 'probar')) { return @('-Probar') + @(Read-CarpetaPhp) }
        if ($r -in @('l', 'lista')) { return @('-Lista') }
        if ($r -in @('i', 'importar')) { return @('-Importar') }
        $quitar = $r -match '^q\s+(\S+)$'
        if ($quitar) { $r = $Matches[1] }
        if ($r -eq 'github') { $a = @('-Tipo', 'github') }
        else {
            $s = ConvertTo-ComposerServidor -Texto $r
            if (-not $s) { Stop-Pregunta "'$r' no es un servidor (como repo.empresa.com, o la URL de su composer.json)." }
            $a = @('-Servidor', $s)
        }
        if ($quitar) { $a += '-Quitar' }
        $a
    }
    # Un sistema de varios servicios (las APIs de un mismo frontal): todos a la vez,
    # cada uno en su ventana, con su PHP y su puerto (la 84 de siempre, por dentro).
    $ops += Nueva 99 'PHP' 'El proyecto'      'Varios servicios a la vez (un sistema)'       'Start-PhpServicios.bat' 'servicios sistema varios apis microservicios levantar todos puertos interfaz frontal web estado' {
        Write-Ayuda 'Intro = levantarlos todos (cada uno en su ventana, con su PHP y su puerto; la interfaz, en el navegador).' "a = agregar un proyecto (o la interfaz: la web que llama a las APIs), con su puerto;  q = quitar uno;" "l = la lista (y cuales estan en marcha);  p = pararlos;  d = la interfaz como estaba (que vuelva a llamar a su servidor);" "s = levantarlos preguntando otra vez a que servidor van las APIs de la interfaz que no estan en este equipo;" "e = el estado de cada uno, todo junto (PHP, vendor, repositorios, conexiones, codigo adaptado, a donde llama la interfaz)."
        $e = "$(Read-Texto -Prompt 'Que hacer')".ToLowerInvariant()
        if (-not $e) { return }
        if ($e -in @('s', 'servidor')) { return '-CambiarServidor' }
        if ($e -in @('l', 'lista')) { return '-Lista' }
        if ($e -in @('e', 'estado')) { return '-Estado' }
        if ($e -in @('p', 'parar')) { return '-Parar' }
        if ($e -in @('d', 'deshacer')) { return '-Desapuntar' }
        if ($e -in @('q', 'quitar')) { '-Quitar'; Read-CarpetaPhp; return }
        if ($e -in @('a', 'agregar')) {
            '-Agregar'; Read-CarpetaPhp
            $p = Read-Numero -Prompt 'Su puerto (el de produccion, si lo sabes)'
            if (-not $p) { Stop-Pregunta 'Falta el puerto (un numero).' }
            '-Puerto', $p
            if (Read-SiNo -Prompt 'Es la interfaz (la web que llama a las APIs)?') { '-Interfaz' }
            return
        }
        Stop-Pregunta "'$e' no es ninguna: Intro, a, q, l, p, d, s o e."
    }

    return $ops
}

function Get-OpcionesRetiradas {
    <#
        Los numeros que ya no estan en el menu, con lo que se dice al
        escribirlos. No se reutilizan: quien se sabe uno de memoria acabaria en
        otra cosa sin darse cuenta. Por eso la 38 sigue siendo la 38.
    #>
    return @{
        '37' = 'La 37 (actualizar el propio kit) ya no esta en el menu. Sigue por consola:  .\bin\kit\Update-Kit.bat'
    }
}
