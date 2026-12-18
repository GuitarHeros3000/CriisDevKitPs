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
        Read-Accion @(
            New-Accion 'Una foto de la pantalla'
            New-Accion 'Un video de la pantalla' -Letras 'v', 'video' -Hacer {
                '-Video'
                $s = Read-Numero -Prompt 'Segundos de video [30]'
                if ($s) { '-Segundos', $s }
            }
        )
    }
    $ops += Nueva 67 'ANDROID' 'El telefono'  'Abrir un enlace en la app (deep link)'   'Start-AndroidLink.bat'     'deep link intent url' -Telefono {
        Write-Ayuda 'Se abre con la app del ultimo proyecto compilado.' 'Te dice que pantalla lo abrio y cuanto tardo, o si nadie lo abre (el intent-filter no encaja).'
        '-Url', (Read-Ruta -Prompt 'Enlace (p. ej. miapp://producto/42)' -Obligatoria)
    }
    $ops += Nueva 68 'ANDROID' 'El telefono'  'Ajustes del telefono para probar'        'Start-AndroidSettings.bat' 'tema oscuro dark idioma letra avion animaciones red' -Telefono { Read-OpcionAjustesAndroid }
    $ops += Nueva 69 'ANDROID' 'El telefono'  'Quitar la app o borrar sus datos'        'Start-AndroidEmulator.bat' 'desinstalar uninstall borrar datos clear' -Telefono {
        # La app: la del ultimo proyecto por defecto, como en la 60, o de la lista
        # del telefono ('l'). Escrita detras ('d com.empresa.app'), no se pregunta.
        $app = { param($Resto) if ($Resto) { Resolve-PaqueteElegido -Texto $Resto } else { Read-PaqueteAndroid -Ayuda 'El nombre de la app es su paquete (com.empresa.app).' } }
        Read-Accion @(
            New-Accion 'Quitar la app' -Libre -Hacer { param($Resto) '-Desinstalar', '-Paquete', (& $app $Resto) }
            New-Accion 'Borrar solo sus datos (como recien instalada)' -Letras 'd', 'datos', 'limpiar' -Hacer { param($Resto) '-Limpiar', '-Paquete', (& $app $Resto) }
        )
    }
    $ops += Nueva 70 'ANDROID' 'El telefono'  'Traer un archivo del telefono (o shell)' 'Start-AndroidPull.bat'     'pull adb shell' -Telefono {
        Read-Accion @(
            # La ruta tambien vale escrita aqui mismo, como antes.
            New-Accion 'Traer un archivo del telefono' -Libre -Hacer {
                param($Resto)
                if (-not $Resto) {
                    Write-Ayuda 'La ruta EN EL TELEFONO (p. ej. /sdcard/Download/x.txt), o la de un archivo de' 'tu app (p. ej. /data/data/com.empresa.app/databases/app.db, si es de depuracion).'
                    $Resto = Read-Texto -Prompt 'Ruta en el telefono' -Obligatoria
                }
                '-Remoto', $Resto
                $d = Read-Ruta -Prompt 'Carpeta del PC donde dejarlo' -PorDefecto (Get-AndroidCarpetaTraidos)
                if ($d) { '-Local', $d }
            }
            New-Accion 'Abrir un shell de adb en el telefono' -Letras 's', 'shell' -Hacer { '-Shell' }
        )
    }
    $ops += Nueva 71 'ANDROID' 'El telefono'  'Gestionar los telefonos virtuales'       'Start-AndroidPhones.bat'   'avd emulador ram' {
        # Por su numero en la lista (o por su nombre): escribir "kit-api34" exacto
        # era facil de errar, y el error salia despues, en el comando.
        $avds = @(Get-AndroidAvds)
        if ($avds.Count) {
            Write-Ayuda 'Tus telefonos virtuales:'
            for ($i = 0; $i -lt $avds.Count; $i++) { Write-Host ("    {0,2}  {1}" -f ($i + 1), $avds[$i]) }
        }
        # Cual: escrito detras ('b 2', 'r kit-api34') o, si no, se pregunta.
        $cual = { param($Resto) Resolve-TelefonoVirtual -Lista $avds -Texto $(if ($Resto) { $Resto } else { Read-Texto -Prompt 'Cual (su numero en la lista, o su nombre)' -Obligatoria }) }
        Read-Accion @(
            New-Accion 'Verlos con su RAM, su pantalla y su Android'
            New-Accion 'Borrar uno' -Letras 'b', 'borrar' -Hacer { param($Resto) '-Borrar', (& $cual $Resto) }
            New-Accion 'Rehacer uno con otra RAM' -Letras 'r', 'rehacer' -Hacer {
                param($Resto)
                '-Rehacer', (& $cual $Resto)
                $ram = Read-Numero -Prompt 'RAM en MB [la que tenga]'
                if ($ram) { '-Ram', $ram }
            }
        )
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
        Write-Ayuda 'La copia de paquetes es la carpeta vendor de otro equipo, para lo que no se puede bajar (un Nexus que' 'no responde). Se recuerda: la proxima vez, instalar ya la usa.'
        Read-Accion @(
            New-Accion 'Instalar sus dependencias (composer install)' -Hacer { Read-CarpetaPhp }
            New-Accion 'Instalarlas con una copia de paquetes' -Letras 'c' -Hacer { '-Copia', (Read-Ruta -Prompt 'Copia de paquetes (la carpeta vendor, o la que la tiene)' -Obligatoria); Read-CarpetaPhp }
            New-Accion 'Instalarlas esta vez sin la copia' -Letras 'sin' -Hacer { '-SinCopia'; Read-CarpetaPhp }
            New-Accion 'Volver a preguntar lo que contestaste' -Letras 'p' -Hacer { '-Preguntar'; Read-CarpetaPhp }
            # El framework tambien vale escrito aqui mismo, como antes ('laravel').
            New-Accion 'Empezar uno nuevo (laravel, symfony o slim)' -Libre -Hacer {
                param($Resto)
                $f = if ($Resto) { $Resto } else { Read-Texto -Prompt 'Framework (laravel, symfony o slim)' -Obligatoria }
                '-Nuevo', $f.ToLower(), '-Path', (Read-Ruta -Prompt 'Carpeta NUEVA del proyecto' -Obligatoria)
            }
        )
    }
    $ops += Nueva 83 'PHP' 'El proyecto'      'Revisar el proyecto (extensiones, seguridad)' 'Start-PhpCheck.bat'   'extensiones ext requisitos composer.json composer.lock audit vulnerabilidades cve adaptar phalcon dblib deshacer' {
        Write-Ayuda 'Revisa la version de PHP y las extensiones que necesita el proyecto (su composer.json, sus dependencias' 'y su codigo). Si su codigo se puede adaptar a este equipo (de Phalcon 4 a 5, de dblib a sqlsrv), ensena' 'cada cambio y pregunta. Poner las que falten cambia tu PHP: las de PHP se activan; Phalcon y las demas, se bajan.'
        # Lo que eran dos preguntas de si o no (buscar vulnerabilidades, poner las
        # que falten), en la lista: revisarlo es Intro y la carpeta, nada mas. La
        # carpeta tambien vale escrita aqui mismo, como antes.
        Read-Accion @(
            New-Accion 'Revisarlo y buscar vulnerabilidades (va a la red)' -Libre -Hacer { param($Resto) Read-CarpetaPhp -Escrita $Resto; '-Audit' }
            New-Accion 'Revisarlo sin ir a la red' -Hacer { Read-CarpetaPhp }
            New-Accion 'Revisarlo y poner las extensiones que falten' -Hacer { Read-CarpetaPhp; '-Audit'; '-Arreglar' }
            New-Accion 'Deshacer lo que el kit adapto en su codigo' -Letras 'd' -Hacer { '-Deshacer'; Read-CarpetaPhp }
        )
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
        Read-Accion @(
            New-Accion 'Arrancarla (si no lo esta) y ver como esta y que bases hay'
            New-Accion 'Crear la base de un proyecto (con su usuario)' -Letras 'b', 'base', 'crear' -Hacer {
                '-CrearBase'; Read-CarpetaPhp
                if (Read-SiNo -Prompt 'Escribir la conexion en el .env del proyecto (guarda antes una copia del que hay)?' -SiPorDefecto) { '-EscribirEnv' }
            }
            New-Accion 'Su consola' -Letras 'c', 'consola' -Hacer { '-Consola' }
            New-Accion 'Copiar la base de un proyecto a un .sql' -Letras 'e', 'exportar' -Hacer { '-Exportar'; Read-CarpetaPhp }
            New-Accion 'Cargar un .sql en ella (antes guarda una copia)' -Letras 'i', 'importar' -Hacer { '-Importar', (Read-Ruta -Prompt 'El .sql que cargar' -Obligatoria); Read-CarpetaPhp }
            New-Accion 'Pararla' -Letras 'p', 'parar' -Hacer { '-Parar' }
        )
    }
    # Las extensiones que no vienen con PHP (Phalcon...) son de una linea de PHP:
    # con varias instaladas, se pregunta en cual (Read-LineaPhpInstalada).
    $ops += Nueva 95 'PHP' 'Instalar y abrir' 'Extensiones (Phalcon, pdo_pgsql...)'          'Setup-PhpExtension.bat' 'extension extensiones phalcon pecl apcu pgsql postgres postgresql dll' {
        Write-Ayuda 'Una extension que no viene con PHP (phalcon, redis, apcu...): la que encaja con tu PHP.' 'O una que viene apagada (pdo_pgsql, gd): solo la activa.'
        # Su nombre: escrito aqui mismo, como antes ('phalcon', 'q phalcon'), o se pregunta.
        $extension = {
            param($Resto)
            $n = $(if ($Resto) { $Resto } else { Read-Texto -Prompt 'Extension' -Obligatoria }).ToLowerInvariant()
            if (-not (Test-PhpExtensionNombre -Nombre $n)) { Stop-Pregunta "'$n' no es un nombre de extension (como phalcon o pdo_pgsql)." }
            $n
        }
        Read-Accion @(
            New-Accion 'Poner o activar una (la mas nueva para tu PHP)' -Libre -Hacer { param($Resto) '-Nombre', (& $extension $Resto); Read-LineaPhpInstalada }
            New-Accion 'Poner una version concreta (y fijarla)' -Hacer {
                param($Resto)
                $a = @('-Nombre', (& $extension $Resto))
                $v = Read-Texto -Prompt 'Version (como 5.9.3)' -Obligatoria
                if ($v -notmatch '^\d+(\.\d+)+$') { Stop-Pregunta "'$v' no es una version (como 5.9.3)." }
                $a += @('-Version', $v)
                # Fijada para un proyecto: en su PHP, y la 83 la vigila.
                $p = Read-Ruta -Prompt 'Fijarla para un proyecto (su carpeta; Intro = no)'
                if ($p) { return ($a + @('-Path', $p)) }
                $a + @(Read-LineaPhpInstalada)
            }
            New-Accion 'Ver las que puso el kit' -Letras 'l', 'lista' -Hacer { '-Lista' }
            New-Accion 'Quitar una' -Letras 'q', 'quitar' -Hacer { param($Resto) '-Nombre', (& $extension $Resto), '-Quitar'; Read-LineaPhpInstalada }
        )
    }
    # Un proyecto que no dice su version de PHP (o la dice mal) iba siempre con la
    # mas reciente: aqui se fija la suya, sin tocar su composer.json.
    $ops += Nueva 96 'PHP' 'El proyecto'      'Version de PHP de un proyecto (fijarla)'      'Use-PhpVersion.bat'   'version linea fijar php-version composer' {
        Read-Accion @(
            New-Accion 'Ver con cual trabaja, y por que' -Hacer { Read-CarpetaPhp }
            # La linea tambien vale escrita aqui mismo ('8.3'): se mira antes de pedir la carpeta.
            New-Accion 'Fijarle una version' -Libre -Hacer {
                param($Resto)
                if ($Resto -and $Resto -notmatch '^\d+\.\d+$') { Stop-Pregunta "'$Resto' no es una linea de PHP (como 8.3)." }
                Read-CarpetaPhp
                if (-not $Resto) {
                    $lineas = @(Get-InstalledPhp | ForEach-Object { $_.Name -replace '^php-', '' } | Sort-Object { [version]$_ } -Descending)
                    $Resto = Read-Texto -Prompt "Version ($(if ($lineas.Count) { $lineas -join ', ' } else { 'ninguna instalada todavia' }))" -Obligatoria
                    if ($Resto -notmatch '^\d+\.\d+$') { Stop-Pregunta "'$Resto' no es una linea de PHP (como 8.3)." }
                }
                '-Version', $Resto
            }
            New-Accion 'Quitarle la fijada' -Letras 'q', 'quitar' -Hacer { Read-CarpetaPhp; '-Quitar' }
        )
    }
    # Lo que la app lee con getenv() (la ruta de su config, sus claves), fuera de
    # su repositorio. El valor lo pregunta el propio comando: una clave, sin que se vea.
    $ops += Nueva 97 'PHP' 'El proyecto'      'Variables de entorno de un proyecto'          'Set-PhpVariables.bat' 'variables entorno env getenv setenv config clave secreto' {
        # Una variable: su nombre escrito aqui mismo, como antes ('APP_CONFIG', 'q
        # APP_CONFIG': se mira antes de pedir la carpeta), o se pregunta despues de ella.
        $variable = {
            param($Resto, [string[]]$Mas = @())
            $valida = { param($n) if (-not (Test-PhpVariableNombre -Nombre $n)) { Stop-Pregunta "'$n' no vale como nombre de variable (letras, numeros y _, como APP_CONFIG)." } }
            if ($Resto) { & $valida $Resto }
            Read-CarpetaPhp
            $n = if ($Resto) { $Resto } else { Read-Texto -Prompt 'Nombre de la variable (como APP_CONFIG)' -Obligatoria }
            & $valida $n
            @('-Nombre', $n) + $Mas
        }
        Read-Accion @(
            New-Accion 'Ver las suyas' -Hacer { Read-CarpetaPhp }
            New-Accion 'Darle valor a una (las claves, cifradas)' -Libre -Hacer { param($Resto) & $variable $Resto }
            New-Accion 'Guardar una cifrada aunque no lo parezca' -Letras 'c' -Hacer { param($Resto) & $variable $Resto '-Secreta' }
            New-Accion 'Quitar una' -Letras 'q', 'quitar' -Hacer { param($Resto) & $variable $Resto '-Quitar' }
            New-Accion 'Ver las de todos los proyectos' -Letras 'l', 'lista' -Hacer { '-Lista' }
            New-Accion 'Sus conexiones a base de datos (su config.json)' -Letras 'b' -Hacer { Read-CarpetaPhp; '-Conexiones' }
            New-Accion 'Su config.json como estaba' -Letras 'b d' -Hacer { Read-CarpetaPhp; '-Conexiones'; '-Deshacer' }
        )
    }
    # Las de un Nexus o un GitLab de la empresa: cifradas, fuera de Php\. La clave la
    # pregunta el propio comando, sin que se vea (aqui saldria en la linea que se ejecuta).
    $ops += Nueva 98 'PHP' 'El proyecto'      'Credenciales de Composer (repos privados)'    'Set-ComposerAuth.bat' 'credenciales usuario clave token nexus gitlab github privado auth.json 401 403 probar responde curl' {
        # Un servidor: escrito aqui mismo, como antes (la URL de su composer.json, 'q
        # servidor'), o se pregunta. 'github' es el token de GitHub.
        $servidor = {
            param($Resto)
            $t = if ($Resto) { $Resto } else { Read-Texto -Prompt 'Servidor (o la URL de su composer.json)' -Obligatoria }
            if ($t -eq 'github') { return @('-Tipo', 'github') }
            $s = ConvertTo-ComposerServidor -Texto $t
            if (-not $s) { Stop-Pregunta "'$t' no es un servidor (como repo.empresa.com, o la URL de su composer.json)." }
            '-Servidor', $s
        }
        Read-Accion @(
            New-Accion 'Las que pide un proyecto (pregunta las que falten)' -Hacer { Read-CarpetaPhp }
            New-Accion 'Probar los repositorios privados de un proyecto' -Letras 'p', 'probar' -Hacer { '-Probar'; Read-CarpetaPhp }
            New-Accion 'Darle usuario y clave a un servidor' -Libre -Hacer { param($Resto) & $servidor $Resto }
            New-Accion 'Un token de GitHub' -Letras 'github' -Hacer { '-Tipo', 'github' }
            New-Accion 'Ver las guardadas' -Letras 'l', 'lista' -Hacer { '-Lista' }
            New-Accion 'Quitar una (de un servidor, o la de github)' -Letras 'q', 'quitar' -Hacer { param($Resto) & $servidor $Resto; '-Quitar' }
            New-Accion 'Cifrar las que Composer guardo en claro' -Letras 'i', 'importar' -Hacer { '-Importar' }
        )
    }
    # Un sistema de varios servicios (las APIs de un mismo frontal): todos a la vez,
    # cada uno en su ventana, con su PHP y su puerto (la 84 de siempre, por dentro).
    $ops += Nueva 99 'PHP' 'El proyecto'      'Varios servicios a la vez (un sistema)'       'Start-PhpServicios.bat' 'servicios sistema varios apis microservicios levantar todos puertos interfaz frontal web estado' {
        Write-Ayuda 'Cada uno en su ventana, con su PHP y su puerto; la interfaz (la web que llama a las APIs), en el navegador.'
        Read-Accion @(
            New-Accion 'Levantarlos todos'
            New-Accion 'El estado de cada uno, todo junto' -Letras 'e', 'estado' -Hacer { '-Estado' }
            New-Accion 'La lista (y cuales estan en marcha)' -Letras 'l', 'lista' -Hacer { '-Lista' }
            New-Accion 'Agregar un proyecto, o la interfaz' -Letras 'a', 'agregar' -Hacer {
                '-Agregar'; Read-CarpetaPhp
                $p = Read-Numero -Prompt 'Su puerto (el de produccion, si lo sabes)'
                if (-not $p) { Stop-Pregunta 'Falta el puerto (un numero).' }
                '-Puerto', $p
                if (Read-SiNo -Prompt 'Es la interfaz (la web que llama a las APIs)?') { '-Interfaz' }
            }
            New-Accion 'Quitar uno' -Letras 'q', 'quitar' -Hacer { '-Quitar'; Read-CarpetaPhp }
            New-Accion 'Pararlos' -Letras 'p', 'parar' -Hacer { '-Parar' }
            New-Accion 'La interfaz como estaba (que llame a su servidor)' -Letras 'd', 'deshacer' -Hacer { '-Desapuntar' }
            # Las APIs de la interfaz que no estan en este equipo: a que servidor van.
            New-Accion 'Levantarlos preguntando otra vez el servidor' -Letras 's', 'servidor' -Hacer { '-CambiarServidor' }
            # Uno solo, sin bajar los demas (r, o r y su nombre: "r api-uno").
            New-Accion 'Reiniciar uno (lo para y lo vuelve a levantar)' -Letras 'r', 'reiniciar' -Hacer { param($Resto) '-Reiniciar'; if ($Resto) { '-Path', $Resto } }
        )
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
