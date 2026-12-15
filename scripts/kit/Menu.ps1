<#
.SYNOPSIS
    Menu.ps1 - Menu de consola del kit.
.DESCRIPTION
    El kit tiene 66 comandos y nadie se los sabe de memoria. Esto los reune por
    grupos, en una pantalla que ademas dice QUE HAY INSTALADO, que es la
    pregunta con la que uno llega. Una letra abre su grupo; un numero va directo
    a su opcion desde cualquier pantalla; la t las ensena todas.

    No reimplementa nada: cada opcion llama al mismo .bat que se usaria a mano,
    asi que hereda su salida, sus confirmaciones y sus codigos de error. Si
    manana cambia un Setup, el menu no se entera y sigue funcionando.

    La lista de runtimes sale del CATALOGO, no de una lista escrita aqui: uno
    nuevo aparece en el menu por el hecho de estar en el catalogo.

    Es de consola a proposito. Una ventana tendria que capturar y repintar la
    salida del kit -que lleva color, progreso y el informe de Doctor- y eso es
    la mayor parte del trabajo, no la ventana.
.PARAMETER Once
    Ejecuta una opcion y sale, en vez de volver al menu, con el codigo de
    salida de su comando. Util para probarlo.
.EXAMPLE
    .\Menu.ps1
#>
#Requires -Version 5.1

param([switch]$Once)

$ErrorActionPreference = "Stop"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")

# --------------------------------------------------------------------------
# Estado: que hay instalado ahora mismo
# --------------------------------------------------------------------------

function Get-EstadoRuntimes {
    <#
        Devuelve una tabla clave -> version instalada (o $null). Se lee del
        disco en cada vuelta al menu, para que despues de instalar algo se vea
        reflejado sin tener que salir y volver a entrar. Con PHP, Android y
        MariaDB (Get-EstadoOtros), que no salen del catalogo: antes la pantalla
        no decia si estaban.
    #>
    $estado = @{}
    foreach ($e in (Get-RuntimeCatalog)) {
        $lineas = @(Get-InstalledRuntimeLines -Entrada $e)
        if ($lineas.Count -eq 0) { $estado[$e.Clave] = $null; continue }
        $estado[$e.Clave] = ($lineas | Sort-Object) -join ', '
    }
    $otros = Get-EstadoOtros
    foreach ($k in $otros.Keys) { $estado[$k] = $otros[$k] }
    return $estado
}

function Get-EstadoOtros {
    <#
        Lo instalado de PHP (sus lineas), del SDK de Android (sus plataformas) y
        de MariaDB (sus lineas, y si esta en marcha: sigue aunque se cierre la
        consola, y aqui se ve). Solo lo que hay: php = '8.4', android = '34',
        mariadb = '11.8 (en marcha)'.

        Sin cargar sus librerias: solo sus bases, que dicen donde viven (como
        Get-UltimosProyectos). Lo de MariaDB, por Get-Process y la carpeta del
        programa, y no por CIM (Get-KitMariaDbEnMarcha): CIM tarda mas de un
        segundo, y esto se pinta en cada vuelta. -Php, -Sdk y -MariaDb, para las
        pruebas.
    #>
    param([string]$Php, [string]$Sdk, [string]$MariaDb)
    . (Join-Path $DevKitRoot 'lib\android\Base.ps1')
    . (Join-Path $DevKitRoot 'lib\php\Base.ps1')
    if (-not $Php) { $Php = $PhpRoot }
    if (-not $Sdk) { $Sdk = $AndroidSdk }
    if (-not $MariaDb) { $MariaDb = $MariaDbRoot }
    $porVersion = { try { [version]($_ -replace '^(\d+)$', '$1.0') } catch { [version]'0.0' } }

    $r = @{}
    $p = @(Get-ChildItem -LiteralPath $Php -Directory -Filter 'php-*' -ErrorAction SilentlyContinue |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'php.exe') } | ForEach-Object { $_.Name -replace '^php-', '' })
    if ($p.Count) { $r['php'] = (@($p | Sort-Object $porVersion) -join ', ') }

    if (Test-Path -LiteralPath (Join-Path $Sdk 'platform-tools')) {
        $a = @(Get-ChildItem -LiteralPath (Join-Path $Sdk 'platforms') -Directory -Filter 'android-*' -ErrorAction SilentlyContinue | ForEach-Object { $_.Name -replace '^android-', '' })
        $r['android'] = if ($a.Count) { (@($a | Sort-Object $porVersion) -join ', ') } else { 'sdk' }
    }

    $m = @(Get-ChildItem -LiteralPath $MariaDb -Directory -Filter 'mariadb-*' -ErrorAction SilentlyContinue |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'bin\mariadbd.exe') } | ForEach-Object { $_.Name -replace '^mariadb-', '' })
    if ($m.Count) {
        $enMarcha = @(Get-Process -Name mariadbd -ErrorAction SilentlyContinue | Where-Object { "$($_.Path)".StartsWith($MariaDb.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase) }).Count -gt 0
        $r['mariadb'] = (@($m | Sort-Object $porVersion) -join ', ') + $(if ($enMarcha) { ' (en marcha)' })
    }
    return $r
}

# --------------------------------------------------------------------------
# Opciones y grupos
# --------------------------------------------------------------------------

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
        pregunta lo que haga falta y los devuelve (ver "Preguntar", mas abajo).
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
    $ops += Nueva 80 'PHP' 'Instalar y abrir' 'Instalar PHP y Composer'                      'Setup-PhpEnv.bat'     'instalar composer'
    $ops += Nueva 81 'PHP' 'Instalar y abrir' 'Abrir PHP (shell)'                            'Start-PhpEnv.bat'     'consola terminal'
    $ops += Nueva 82 'PHP' 'El proyecto'      'Preparar un proyecto (composer)'              'Start-PhpProject.bat' 'composer install laravel symfony slim nuevo' {
        Write-Ayuda "Intro = 'composer install' en un proyecto que ya tiene composer.json." 'O escribe un framework para empezar uno nuevo: laravel, symfony o slim.'
        $r = Read-Texto -Prompt 'Framework para uno nuevo, o Intro para instalar dependencias'
        if (-not $r) { return (Read-CarpetaPhp) }
        '-Nuevo', $r.ToLower(), '-Path', (Read-Ruta -Prompt 'Carpeta NUEVA del proyecto' -Obligatoria)
    }
    $ops += Nueva 83 'PHP' 'El proyecto'      'Revisar el proyecto (extensiones, seguridad)' 'Start-PhpCheck.bat'   'extensiones ext requisitos composer.json audit vulnerabilidades cve' {
        Write-Ayuda 'La carpeta del proyecto PHP (la que tiene composer.json). Revisa la version de PHP y las' 'extensiones que pide y, si quieres, si alguna dependencia tiene una vulnerabilidad conocida.'
        Read-CarpetaPhp
        if (Read-SiNo -Prompt 'Buscar tambien vulnerabilidades conocidas (composer audit, va a la red)?' -SiPorDefecto) { '-Audit' }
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

# --------------------------------------------------------------------------
# Pintado
# --------------------------------------------------------------------------
#
# Cada pantalla es una lista de lineas, y cada linea, trozos de texto con su
# color. Se construyen aparte de pintarlas (Write-MenuLineas) para que las
# pruebas comparen la maqueta del README con lo que el menu pinta de verdad.

function New-MenuLinea {
    <# Una linea: texto y color alternados (New-MenuLinea '  0  ' Cyan 'Empezar' ''). '' = el color normal. #>
    $partes = @()
    for ($i = 0; $i -lt $args.Count; $i += 2) {
        $partes += [PSCustomObject]@{ Texto = [string]$args[$i]; Color = $(if ($i + 1 -lt $args.Count) { [string]$args[$i + 1] } else { '' }) }
    }
    return [PSCustomObject]@{ Partes = $partes }
}

function Write-MenuLineas {
    param([object[]]$Lineas)
    foreach ($l in $Lineas) {
        $p = @($l.Partes)
        for ($i = 0; $i -lt $p.Count; $i++) {
            $w = @{ Object = $p[$i].Texto; NoNewline = ($i -lt $p.Count - 1) }
            if ($p[$i].Color) { $w.ForegroundColor = $p[$i].Color }
            Write-Host @w
        }
    }
}

function Get-MenuTexto {
    <# Las lineas como texto, sin colores ni espacios al final: lo que se ve. #>
    param([object[]]$Lineas)
    return (@($Lineas | ForEach-Object { ((@($_.Partes) | ForEach-Object { $_.Texto }) -join '').TrimEnd() }) -join "`n")
}

function Get-MenuCabecera {
    param([string]$Titulo)
    return @(
        (New-MenuLinea '  ============================================================' 'Cyan')
        (New-MenuLinea "   CriisDevKit v$KitVersion" 'Cyan' "   $Titulo" 'DarkGray')
        (New-MenuLinea '  ============================================================' 'Cyan')
    )
}

function Format-Opcion {
    param($Op, $Estado)

    $marca = if ($Op.Clave -and $Estado[$Op.Clave]) { "[$($Estado[$Op.Clave])]" } else { '' }
    return ("{0,2}  {1} {2}" -f $Op.Num, $Op.Texto.PadRight(10), $marca)
}

function Get-MenuLineasGrupo {
    <#
        Las opciones de un grupo, por secciones si las tiene (sin ellas con
        -SinSecciones: en la lista de todas, el titulo del grupo y el de sus
        secciones se confundian). Instalar va en dos columnas y con la version
        instalada al lado: nueve runtimes en una sola lista dejaban media
        pantalla vacia.
    #>
    param($Grupo, $Opciones, $Estado, [switch]$SinSecciones)
    $ops = @($Opciones | Where-Object { $_.Grupo -eq $Grupo.Id } | Sort-Object Num)
    if (-not $SinSecciones) {
        # Cada seccion donde empieza (su numero mas bajo) y con todas las suyas
        # juntas: una opcion nueva lleva el numero siguiente del grupo (75, 76...)
        # sin renumerar las de antes, y sale en su seccion, no en una suelta al final.
        $inicio = @{}
        foreach ($o in $ops) { if (-not $inicio.ContainsKey("$($o.Seccion)")) { $inicio["$($o.Seccion)"] = $o.Num } }
        $ops = @($ops | Sort-Object @{ Expression = { $inicio["$($_.Seccion)"] } }, Num)
    }
    $l = @()
    if ($Grupo.Id -eq 'INSTALAR') {
        $mitad = [math]::Ceiling($ops.Count / 2)
        for ($i = 0; $i -lt $mitad; $i++) {
            $linea = "    " + (Format-Opcion -Op $ops[$i] -Estado $Estado)
            if ($i + $mitad -lt $ops.Count) { $linea = $linea.PadRight(34) + (Format-Opcion -Op $ops[$i + $mitad] -Estado $Estado) }
            $l += New-MenuLinea $linea ''
        }
        return $l
    }
    $seccion = $null
    foreach ($o in $ops) {
        if (-not $SinSecciones -and $o.Seccion -and $o.Seccion -ne $seccion) {
            if ($seccion) { $l += New-MenuLinea '' }
            $l += New-MenuLinea "   $($o.Seccion)" 'DarkCyan'
            $seccion = $o.Seccion
        }
        $l += New-MenuLinea ("    {0,2}  {1}" -f $o.Num, $o.Texto) ''
    }
    return $l
}

function Get-UltimosProyectos {
    <#
        El ultimo proyecto de Android y el de PHP (sus carpetas, si siguen
        existiendo): lo que propone Intro en sus opciones. Para la pantalla
        principal: carga solo las bases de sus librerias, donde se dice en que
        archivo se apuntan (unos 60 ms), no las librerias enteras (medio segundo
        cada vez que se pinta).
    #>
    . (Join-Path $DevKitRoot 'lib\android\Base.ps1')
    . (Join-Path $DevKitRoot 'lib\php\Base.ps1')
    return [PSCustomObject]@{
        Android = Get-KitCarpetaGuardada -Archivo $AndroidUltimoProyecto
        Php     = Get-KitCarpetaGuardada -Archivo $PhpUltimoProyecto
    }
}

function Get-MenuLineasInstalado {
    <#
        Lo instalado, en las lineas que haga falta para no pasar de -Ancho
        columnas: las de debajo, alineadas con la primera. En una sola, con los
        nueve runtimes, PHP, Android y MariaDB, eran unas 150 columnas, y la
        consola la partia a mitad de palabra. Un nombre no se parte nunca.
    #>
    param($Estado, [int]$Ancho = 66)
    $puestos = @($Estado.Keys | Where-Object { $Estado[$_] } | Sort-Object)
    if ($puestos.Count -eq 0) { return @(New-MenuLinea '   Instalado: nada todavia' 'DarkGray') }
    $pre = '   Instalado: '
    $trozos = @(Split-MenuElementos -Elementos @($puestos | ForEach-Object { "$_ $($Estado[$_])" }) -Prefijo $pre.Length -Separador '   ' -Ancho $Ancho)
    $l = @()
    for ($i = 0; $i -lt $trozos.Count; $i++) { $l += New-MenuLinea $(if ($i) { ' ' * $pre.Length } else { $pre }) 'DarkGray' $trozos[$i] 'Green' }
    return $l
}

function Split-MenuElementos {
    <#
        Reparte -Elementos en lineas de -Ancho columnas como mucho, contando un
        prefijo de -Prefijo columnas, con -Separador entre ellos; ninguno se parte
        (uno mas largo que la linea va solo en la suya). Devuelve el texto de cada
        linea, sin el prefijo. Lo usan lo instalado y la ayuda de una opcion.
    #>
    param([string[]]$Elementos, [int]$Prefijo, [string]$Separador, [int]$Ancho = 66)
    $lineas = @(); $linea = @()
    foreach ($e in $Elementos) {
        if ($linea.Count -and ($Prefijo + (@($linea + $e) -join $Separador).Length) -gt $Ancho) { $lineas += ($linea -join $Separador); $linea = @() }
        $linea += $e
    }
    if ($linea.Count) { $lineas += ($linea -join $Separador) }
    return $lineas
}

function Get-MenuLineaProyectos {
    <#
        La linea de los ultimos proyectos, debajo de lo instalado: el nombre de
        su carpeta (la ruta entera sale al preguntar). Sin ninguno, nada. Cabe en
        la pantalla: un nombre largo se corta.
    #>
    param($Proyectos)
    if (-not $Proyectos -or -not ($Proyectos.Android -or $Proyectos.Php)) { return @() }
    $cuales = @(
        if ($Proyectos.Android) { [PSCustomObject]@{ Etiqueta = '  Android '; Nombre = (Split-Path -Leaf $Proyectos.Android) } }
        if ($Proyectos.Php) { [PSCustomObject]@{ Etiqueta = '  PHP '; Nombre = (Split-Path -Leaf $Proyectos.Php) } })
    # Lo que queda de las 66 columnas, a partes iguales entre los nombres que haya.
    $cabe = [math]::Floor((66 - '   Ultimo proyecto:'.Length - (($cuales | ForEach-Object { $_.Etiqueta.Length }) | Measure-Object -Sum).Sum) / $cuales.Count)
    $partes = @('   Ultimo proyecto:', 'DarkGray')
    foreach ($c in $cuales) {
        $n = if ($c.Nombre.Length -gt $cabe) { $c.Nombre.Substring(0, $cabe - 3) + '...' } else { $c.Nombre }
        $partes += @($c.Etiqueta, 'DarkGray', $n, 'Green')
    }
    return @(New-MenuLinea @partes)
}

function Get-MenuLineaRepetir {
    <#
        La linea de la r (repetir la ultima opcion con las mismas respuestas),
        solo si ya se ejecuto alguna. Cabe en la pantalla: un texto largo se corta.
    #>
    param($Ultima)
    if (-not $Ultima) { return @() }
    $linea = "     r  Repetir la $($Ultima.Num) ($($Ultima.Texto))"
    if ($linea.Length -gt 66) { $linea = $linea.Substring(0, 62) + '...)' }
    return @(New-MenuLinea $linea 'DarkGray')
}

function Get-PantallaMenu {
    <#
        La pantalla principal: lo instalado, el 0 y una linea por grupo, con su
        letra, de que va y que numeros tiene. Antes estaban todas las opciones
        aqui: 80 lineas, mas que una ventana de consola.
    #>
    param($Opciones, $Grupos, $Estado, $Ultima, $Proyectos)
    $l = @(Get-MenuCabecera -Titulo '-   entornos de desarrollo sin admin')

    # Lo instalado, arriba del todo: es la pregunta con la que uno llega. Y
    # debajo, los proyectos de la ultima vez: lo que usara Intro en la 60 o en
    # las de PHP, para no compilar el que no era.
    $l += New-MenuLinea ''
    $l += @(Get-MenuLineasInstalado -Estado $Estado)
    $l += @(Get-MenuLineaProyectos -Proyectos $Proyectos)

    # El arranque guiado, antes que nada: en un equipo nuevo es lo unico que
    # hace falta saber, y el resto del menu se puede ignorar.
    foreach ($o in @($Opciones | Where-Object { $_.Grupo -eq 'PRIMERO' })) {
        $l += New-MenuLinea ''
        $l += New-MenuLinea ("     {0}  {1}" -f $o.Num, $o.Texto) 'Cyan'
    }

    $l += New-MenuLinea ''
    foreach ($g in $Grupos) {
        $nums = @($Opciones | Where-Object { $_.Grupo -eq $g.Id } | ForEach-Object { [int]$_.Num } | Sort-Object)
        $rango = if ($nums.Count) { "$($nums[0])-$($nums[-1])" } else { '' }
        $l += New-MenuLinea "     $($g.Letra)  " 'Cyan' $g.Nombre.PadRight(10) 'Yellow' $g.Resumen.PadRight(40) '' $rango.PadLeft(5) 'DarkGray'
    }
    $l += New-MenuLinea ''
    $l += @(Get-MenuLineaRepetir -Ultima $Ultima)
    $l += New-MenuLinea '     t  Todas las opciones     ?  Ayuda     q  Salir' 'DarkGray'
    $l += New-MenuLinea ''
    return $l
}

function Get-PantallaGrupo {
    <# La pantalla de un grupo: sus opciones, y como volver. #>
    param($Grupo, $Opciones, $Estado, $Ultima)
    $l = @(Get-MenuCabecera -Titulo ">   $($Grupo.Nombre)")
    $l += New-MenuLinea ''
    $l += @(Get-MenuLineasGrupo -Grupo $Grupo -Opciones $Opciones -Estado $Estado)
    $l += New-MenuLinea ''
    $l += @(Get-MenuLineaRepetir -Ultima $Ultima)
    $l += New-MenuLinea '     Intro  volver          q  salir' 'DarkGray'
    $l += New-MenuLinea ''
    return $l
}

function Get-PantallaTodas {
    <# Todas las opciones de todos los grupos, como era el menu antes (la "t"). #>
    param($Opciones, $Grupos, $Estado, $Ultima)
    $l = @(Get-MenuCabecera -Titulo '-   todas las opciones')
    foreach ($o in @($Opciones | Where-Object { $_.Grupo -eq 'PRIMERO' })) {
        $l += New-MenuLinea ''
        $l += New-MenuLinea ("     {0}  {1}" -f $o.Num, $o.Texto) 'Cyan'
    }
    foreach ($g in $Grupos) {
        $l += New-MenuLinea ''
        $l += New-MenuLinea "   $($g.Nombre.ToUpperInvariant())" 'Yellow' "   ($($g.Letra))" 'DarkGray'
        $l += @(Get-MenuLineasGrupo -Grupo $g -Opciones $Opciones -Estado $Estado -SinSecciones)
    }
    $l += New-MenuLinea ''
    $l += @(Get-MenuLineaRepetir -Ultima $Ultima)
    $l += New-MenuLinea '     Intro  volver          q  salir' 'DarkGray'
    $l += New-MenuLinea ''
    return $l
}

function Get-AyudaComando {
    <#
        La ayuda de un comando del kit, de su propio .ps1: Resumen (la .SYNOPSIS
        sin el "Nombre.ps1 - " del principio), Descripcion, Parametros y Ruta (su
        .bat, como se escribe en una consola desde la carpeta del kit). Para la
        ayuda de una opcion (?77). $null si no la tiene.

        Con el analizador de PowerShell y no con Get-Help: tarda la decima parte
        (unos 45 ms) y no intenta ir a internet. Lee lo mismo que Get-Help.
    #>
    param([Parameter(Mandatory=$true)][string]$Bat)
    $ps1 = Resolve-KitScript -Nombre ($Bat -replace '\.bat$', '.ps1')
    if (-not $ps1) { return $null }
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($ps1, [ref]$null, [ref]$null)
    $h = $ast.GetHelpContent()
    if (-not $h -or -not "$($h.Synopsis)".Trim()) { return $null }
    $cmd = Resolve-KitCommand -Nombre $Bat
    return [PSCustomObject]@{
        Resumen     = @((("$($h.Synopsis)".Trim()) -replace '^\S+\.ps1\s+-\s+', '') -split "`r?`n" | ForEach-Object { $_.TrimEnd() })
        Descripcion = @("$($h.Description)".TrimEnd() -split "`r?`n" | ForEach-Object { $_.TrimEnd() })
        Parametros  = @($ast.ParamBlock.Parameters | ForEach-Object { '-' + $_.Name.VariablePath.UserPath })
        Ruta        = $(if ($cmd) { '.\' + $cmd.Substring($DevKitRoot.TrimEnd('\').Length).TrimStart('\') } else { $Bat })
    }
}

function Get-PantallaAyuda {
    <#
        Que hace una opcion, sin ejecutarla (?77): su ayuda, la del comando que
        lanza (la misma que da Get-Help), y como se escribe en una consola. Son
        66 comandos y el texto de una linea no siempre basta para saber si es la
        que se busca. Despues, escribir su numero la ejecuta.
    #>
    param($Op, $Grupos)
    $g = @($Grupos | Where-Object { $_.Id -eq $Op.Grupo })[0]
    $donde = @(@($(if ($g) { $g.Nombre }), $Op.Seccion) | Where-Object { $_ }) -join ', '
    $l = @(Get-MenuCabecera -Titulo "?   que hace la $($Op.Num)")
    $l += New-MenuLinea ''
    $l += New-MenuLinea ("    {0,2}  {1}" -f $Op.Num, $Op.Texto) 'Cyan' $(if ($donde) { "   ($donde)" }) 'DarkGray'
    $l += New-MenuLinea ''
    if (-not $Op.Bat) {
        # La 20: el comando sale de lo que se elige al entrar.
        $l += New-MenuLinea '   Abre la consola de uno de los runtimes instalados (lo eliges al entrar),' ''
        $l += New-MenuLinea '   con su PATH y sus variables: su Start-<Runtime>Env.bat.' ''
    }
    else {
        $a = Get-AyudaComando -Bat $Op.Bat
        if ($a) {
            foreach ($t in $a.Resumen) { $l += New-MenuLinea "   $t" 'White' }
            if (@($a.Descripcion | Where-Object { $_ }).Count) {
                $l += New-MenuLinea ''
                foreach ($t in $a.Descripcion) { $l += New-MenuLinea "   $t" '' }
            }
            $l += New-MenuLinea ''
        }
        $fijos = if ($Op.Argumentos -is [array]) { ' ' + ($Op.Argumentos -join ' ') } else { '' }
        $l += New-MenuLinea '   Por consola:  ' 'DarkGray' "$(if ($a) { $a.Ruta } else { $Op.Bat })$fijos" ''
        # Los parametros, en lineas de 66 columnas como mucho (Doctor tiene once).
        $pre = '   Admite:  '
        $trozos = @(Split-MenuElementos -Elementos @($(if ($a) { $a.Parametros })) -Prefijo $pre.Length -Separador ' ')
        for ($i = 0; $i -lt $trozos.Count; $i++) { $l += New-MenuLinea $(if ($i) { ' ' * $pre.Length } else { $pre }) 'DarkGray' $trozos[$i] '' }
    }
    $l += New-MenuLinea ''
    $l += New-MenuLinea "     Intro  volver          $($Op.Num)  ejecutarla" 'DarkGray'
    $l += New-MenuLinea ''
    return $l
}

function Get-PantallaAyudaMenu {
    <# Como se usa el menu (la ?): lo que se puede escribir en cada pantalla. #>
    $l = @(Get-MenuCabecera -Titulo '?   como se usa')
    $l += New-MenuLinea ''
    $teclas = [ordered]@{
        'a, i, p...' = 'la letra de un grupo: lo abre'
        '60'         = 'un numero: va a esa opcion, desde cualquier pantalla'
        'log, apk'   = 'una palabra: busca entre las opciones'
        '?60'        = 'que hace la 60, sin ejecutarla'
        'r'          = 'repite la ultima, con las mismas respuestas'
        't'          = 'todas las opciones'
        'Intro'      = 'vuelve atras'
        'q'          = 'sale'
    }
    foreach ($k in $teclas.Keys) { $l += New-MenuLinea ('     {0,-12}' -f $k) 'Cyan' $teclas[$k] '' }
    $l += New-MenuLinea ''
    $l += New-MenuLinea '     Intro  volver' 'DarkGray'
    $l += New-MenuLinea ''
    return $l
}

function ConvertTo-MenuBusqueda {
    <# Un texto para comparar: en minusculas y sin tildes (el menu no las lleva; quien busca, a veces si). #>
    param([AllowEmptyString()][string]$Texto)
    $d = "$Texto".ToLowerInvariant().Normalize([Text.NormalizationForm]::FormD)
    return (-join @($d.ToCharArray() | Where-Object { [Globalization.CharUnicodeInfo]::GetUnicodeCategory($_) -ne 'NonSpacingMark' })).Trim()
}

function Get-MenuPalabras {
    <#
        Las palabras de un texto para buscar: sin mayusculas ni tildes, partido
        por lo que no es letra o numero, y los nombres de comando por sus
        mayusculas (Start-AndroidLog: start, android, log).
    #>
    param([AllowEmptyString()][string]$Texto)
    return @((ConvertTo-MenuBusqueda ("$Texto" -creplace '([a-z])([A-Z])', '$1 $2')) -split '[^a-z0-9+]+' | Where-Object { $_ })
}

function Find-OpcionesMenu {
    <#
        Las opciones en las que CADA palabra de -Texto empieza alguna de las
        suyas: las de su texto, su grupo, su comando (Start-AndroidLog) o sus
        palabras de busqueda (Busca: log, logcat...). Por el principio y no en
        medio, para que "depur" encuentre depurar y "red" no encuentre
        redistribuible. Por numero.
    #>
    param([AllowEmptyString()][string]$Texto, [object[]]$Opciones, [object[]]$Grupos)
    $buscadas = @(Get-MenuPalabras $Texto)
    if (-not $buscadas.Count) { return @() }
    $res = foreach ($o in $Opciones) {
        $g = @($Grupos | Where-Object { $_.Id -eq $o.Grupo })[0]
        $suyas = @(Get-MenuPalabras "$($o.Texto) $($g.Nombre) $("$($o.Bat)" -replace '\.bat$', '') $($o.Busca)")
        $faltan = @($buscadas | Where-Object { $b = $_; -not @($suyas | Where-Object { $_.StartsWith($b) }).Count })
        if (-not $faltan.Count) { $o }
    }
    return @($res | Sort-Object Num)
}

function Get-PantallaBusqueda {
    <#
        Lo que se encontro (Find-OpcionesMenu), cada una con su grupo al lado.
        Si es una sola, Intro la abre.
    #>
    param([string]$Texto, $Opciones, $Grupos, $Ultima)
    $res = @(Find-OpcionesMenu -Texto $Texto -Opciones $Opciones -Grupos $Grupos)
    $l = @(Get-MenuCabecera -Titulo ">   buscar '$Texto'")
    $l += New-MenuLinea ''
    foreach ($o in $res) {
        $g = @($Grupos | Where-Object { $_.Id -eq $o.Grupo })[0]
        $l += New-MenuLinea ("    {0,2}  {1}" -f $o.Num, $o.Texto).PadRight(54) '' $(if ($g) { $g.Nombre } else { '' }) 'DarkGray'
    }
    $l += New-MenuLinea ''
    $l += @(Get-MenuLineaRepetir -Ultima $Ultima)
    if ($res.Count -eq 1) { $l += New-MenuLinea "     Intro  abrir la $($res[0].Num)          q  salir" 'DarkGray' }
    else { $l += New-MenuLinea '     Intro  volver          q  salir' 'DarkGray' }
    $l += New-MenuLinea ''
    return $l
}

function Resolve-EleccionMenu {
    <#
        Que hacer con lo que se escribe en el menu (-Texto), segun la pantalla en
        la que se este (-Vista: '' la principal, TODAS, BUSCAR:<texto> o el Id de
        un grupo). Devuelve Accion y, segun ella, Grupo, Opcion, Busqueda o
        Mensaje:

          salir   q
          volver  Intro dentro de un grupo, de "todas" o de una busqueda
          nada    Intro en la principal: se vuelve a pintar
          grupo   su letra o su nombre (android), desde cualquier pantalla
          todas   t
          repetir r: la ultima opcion, con las mismas respuestas
          ayudamenu  ? (o ayuda): como se usa el menu
          ayuda   ?77, ? 77 o 77?: que hace esa opcion, sin ejecutarla
          opcion  su numero, desde cualquier pantalla: quien se lo sabe no
                  tiene que pasar por el grupo. E Intro en una busqueda que
                  encontro una sola
          buscar  lo demas, si encuentra algo (Find-OpcionesMenu): log, apk...
          error   lo que no se encuentra, con el porque
    #>
    param([AllowEmptyString()][string]$Texto, [string]$Vista, [object[]]$Opciones, [object[]]$Grupos)
    # Sin pasar a minusculas: -eq e -in ya no distinguen.
    $t = "$Texto".Trim()
    $r = @{ Accion = 'error'; Grupo = $null; Opcion = $null; Busqueda = $null; Mensaje = $null }
    if (-not $t) {
        $r.Accion = $(if ($Vista) { 'volver' } else { 'nada' })
        if ($Vista -like 'BUSCAR:*') {
            $res = @(Find-OpcionesMenu -Texto $Vista.Substring(7) -Opciones $Opciones -Grupos $Grupos)
            if ($res.Count -eq 1) { $r.Accion = 'opcion'; $r.Opcion = $res[0] }
        }
    }
    elseif ($t -in @('q', 'salir', 'exit')) { $r.Accion = 'salir' }
    elseif ($t -in @('t', 'todas')) { $r.Accion = 'todas' }
    elseif ($t -in @('r', 'repetir')) { $r.Accion = 'repetir' }
    elseif ($t -in @('?', 'ayuda')) { $r.Accion = 'ayudamenu' }
    elseif ($t -match '^\?\s*(\d+)$' -or $t -match '^(\d+)\s*\?$') {
        $num = $Matches[1].TrimStart('0'); if (-not $num) { $num = '0' }
        $o = @($Opciones | Where-Object { [string]$_.Num -eq $num })[0]
        $retirada = (Get-OpcionesRetiradas)[$num]
        if ($o) { $r.Accion = 'ayuda'; $r.Opcion = $o }
        elseif ($retirada) { $r.Mensaje = $retirada }
        else { $r.Mensaje = "No hay opcion $num." }
    }
    elseif ($g = @($Grupos | Where-Object { $_.Letra -eq $t -or (ConvertTo-MenuBusqueda $_.Nombre) -eq (ConvertTo-MenuBusqueda $t) })[0]) { $r.Accion = 'grupo'; $r.Grupo = $g }
    elseif ($t -match '^\d+$') {
        # Como texto y sin ceros delante: "07" es la 7, y un numero larguisimo
        # no revienta al convertirlo.
        $num = $t.TrimStart('0'); if (-not $num) { $num = '0' }
        $o = @($Opciones | Where-Object { [string]$_.Num -eq $num })[0]
        $retirada = (Get-OpcionesRetiradas)[$num]
        if ($o) { $r.Accion = 'opcion'; $r.Opcion = $o }
        elseif ($retirada) { $r.Mensaje = $retirada }
        else { $r.Mensaje = "No hay opcion $num." }
    }
    # Una letra suelta que no es de un grupo: buscarla encontraria casi todo.
    elseif ($t.Length -lt 2) { $r.Mensaje = "'$t' no es una opcion: una letra abre su grupo, un numero va a su opcion, y una palabra la busca (? = ayuda)." }
    elseif (@(Find-OpcionesMenu -Texto $t -Opciones $Opciones -Grupos $Grupos).Count) { $r.Accion = 'buscar'; $r.Busqueda = $t }
    else { $r.Mensaje = "Nada con '$t'. Prueba con otra palabra (log, apk, proxy...), o con la t para verlas todas." }
    return [PSCustomObject]$r
}

# --------------------------------------------------------------------------
# Preguntar y ejecutar
# --------------------------------------------------------------------------
#
# Lo que pregunta cada opcion esta en su fila (Get-Opciones); aqui, lo que se
# usa para preguntar, igual en todas: una ruta (sin comillas), un si o no, un
# numero, uno de los runtimes instalados... Invoke-Opcion solo ejecuta.

function Read-Texto {
    <#
        Lo que se escribe, sin huecos alrededor; vacio es -PorDefecto (si lo
        hay, sale entre corchetes). Con -Obligatoria, vacio deja la opcion sin
        ejecutar (Stop-Pregunta): es lo que se hace para echarse atras.
    #>
    param([string]$Prompt, [string]$PorDefecto, [switch]$Obligatoria)

    $t = if ($PorDefecto) { Read-Host "   $Prompt [$PorDefecto]" } else { Read-Host "   $Prompt" }
    $t = if ([string]::IsNullOrWhiteSpace($t)) { $PorDefecto } else { $t.Trim() }
    if (-not $t -and $Obligatoria) { Stop-Pregunta }
    return $t
}

function Read-Ruta {
    <#
        Una ruta (o un enlace): como Read-Texto, y sin las comillas con que llega
        al copiarla del Explorador ("Copiar como ruta de acceso").
    #>
    param([string]$Prompt, [string]$PorDefecto, [switch]$Obligatoria)

    $r = Read-Texto -Prompt $Prompt -PorDefecto $PorDefecto
    if ($r) { $r = $r.Trim('"').Trim() }
    if (-not $r -and $Obligatoria) { Stop-Pregunta }
    return $r
}

function Read-SiNo {
    <#
        Si o no, con NO por defecto: solo lo que empieza por s es un si. Con
        -SiPorDefecto, al reves: Intro es si, y solo lo que empieza por n es un no.
    #>
    param([string]$Prompt, [switch]$SiPorDefecto)
    if ($SiPorDefecto) {
        $r = Read-Texto -Prompt "$Prompt [S/n]"
        return (-not ($r -and $r.ToLower().StartsWith('n')))
    }
    $r = Read-Texto -Prompt "$Prompt [s/N]"
    return [bool]($r -and $r.ToLower().StartsWith('s'))
}

function Read-Numero {
    <# Un numero; vacio o lo que no lo es devuelve $null, y el comando usa el suyo por defecto. #>
    param([string]$Prompt)
    $r = Read-Texto -Prompt $Prompt
    if ($r -match '^\d+$') { return $r }
    return $null
}

function Write-Ayuda {
    <#
        Lo que se explica antes de preguntar: una linea en blanco y, en gris, cada
        linea. Las vacias no salen: asi una linea que solo vale a veces (Intro =
        la del ultimo proyecto, si lo hay) se pasa con un if, sin mas.
    #>
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Lineas)
    Write-Host ""
    foreach ($l in @($Lineas | Where-Object { $_ })) { Write-Host "   $l" -ForegroundColor DarkGray }
}

function Stop-Pregunta {
    <#
        Deja la opcion sin ejecutar: quien contesta se echo atras (Intro en algo
        que hace falta) o lo que dijo no vale. Con -Mensaje, antes dice por que.
        Es una excepcion para que baste con llamarla, en cualquier punto de las
        preguntas, sin un "if (-not $r) { return }" detras de cada una;
        Invoke-Opcion la recoge.
    #>
    param([string]$Mensaje)
    if ($Mensaje) {
        Write-Host ""
        Write-Host "   $Mensaje" -ForegroundColor Yellow
    }
    # Con mensaje, el menu espera a que se lea; sin el, vuelve directo.
    $e = New-Object System.OperationCanceledException
    $e.Data['ConMensaje'] = [bool]$Mensaje
    throw $e
}

function Write-ResultadoOpcion {
    <#
        Como acabo el comando, en una linea, justo antes de la pausa del menu.
        Antes habia que deducirlo de la salida, y venian dos pausas seguidas:
        la del .bat y la del menu.
    #>
    param([int]$Codigo, [switch]$Cortado)
    Write-Host ""
    if ($Cortado) { Write-Host "   Cortado con Ctrl+C." -ForegroundColor Yellow }
    elseif ($Codigo -eq 0) { Write-Host "   Termino bien." -ForegroundColor Green }
    else { Write-Host "   Termino con error (codigo $Codigo): lo de arriba dice que paso." -ForegroundColor Red }
}

function Select-RuntimeInstalado {
    <#
        Uno de los runtimes instalados, de una lista numerada. Sin ninguno, o
        con Intro o un numero que no esta, la opcion no se ejecuta. -Para es lo
        que se iba a hacer con el (abrir, activar), para decir que no hay nada.
    #>
    param($Estado, [string]$Para)
    $puestos = @(Get-RuntimeCatalog | Where-Object { $Estado[$_.Clave] })
    if ($puestos.Count -eq 0) { Stop-Pregunta "No hay nada instalado que $Para." }
    Write-Host ""
    for ($i = 0; $i -lt $puestos.Count; $i++) {
        Write-Host ("    {0}  {1} {2}" -f ($i + 1), $puestos[$i].Nombre, $Estado[$puestos[$i].Clave])
    }
    $s = Read-Texto -Prompt 'Cual'
    $idx = 0
    if (-not [int]::TryParse("$s", [ref]$idx) -or $idx -lt 1 -or $idx -gt $puestos.Count) { Stop-Pregunta }
    return $puestos[$idx - 1]
}

function Get-NombresDesinstalables {
    <#
        Lo que se puede quitar con la 38: los valores que admite -Runtime de
        Uninstall-Env (su ValidateSet), leidos del propio comando. Asi no hay dos
        listas que mantener.
    #>
    $p = (Get-Command -Name (Resolve-KitScript -Nombre 'Uninstall-Env.ps1')).Parameters['Runtime']
    return @(@($p.Attributes | Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] })[0].ValidValues)
}

function Read-VersionRuntime {
    <# La version de un Setup del catalogo, con el parametro de ese Setup (-PythonVersion, -Channel...). #>
    param([string]$Clave)
    $e = @(Get-RuntimeCatalog | Where-Object { $_.Clave -eq $Clave })[0]
    Write-Ayuda 'Version: vacio = la ultima. Admite la linea o la exacta.'
    $v = Read-Texto -Prompt $e.Nombre
    if ($v) { "-$($e.ParamVersion)", $v }
}

function Read-CarpetaPhp {
    <#
        La carpeta del proyecto de una opcion de PHP, como argumentos (-Path ...).
        Por defecto, la de la ultima vez (Get-PhpLastProject, de lib\Php.ps1): el
        ciclo de trabajo es volver a la opcion y darle a Intro. Sin ella, hay que
        darla: vacio era "la carpeta actual", y desde el menu esa es la del kit
        (la 85 dejaba alli un .vscode\launch.json, la 94 creaba una base con su
        nombre).
    #>
    return @('-Path', (Read-Ruta -Prompt 'Carpeta del proyecto' -PorDefecto (Get-PhpLastProject) -Obligatoria))
}

function Read-ProyectoAndroid {
    <#
        La carpeta del proyecto de Android como -Path, con la del ultimo proyecto
        por defecto: el ciclo de trabajo es volver a la opcion y darle a Intro.
        Lo que se pasa se explica antes, debajo de la linea de siempre.

        Si la app tiene varios sabores (product flavors), tambien cual, como
        -Variante: por defecto el de la ultima vez (Intro, Intro).
    #>
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Ayuda)
    Write-Ayuda -Lineas (@('La carpeta del proyecto: la que tiene gradlew.bat.') + @($Ayuda))
    $ruta = Read-Ruta -Prompt 'Carpeta del proyecto' -PorDefecto (Get-AndroidLastProject) -Obligatoria
    '-Path', $ruta
    $info = if (Test-Path -LiteralPath $ruta -PathType Container) { Get-AndroidProjectInfo -Ruta $ruta }
    if ($info -and @($info.Sabores).Count -gt 1) {
        $defecto = (Resolve-AndroidSabor -Info $info -Ultima (Get-AndroidUltimaVariante -Proyecto $ruta)).Sabor
        $elegido = Resolve-AndroidSabor -Info $info -Pedido (Read-Texto -Prompt "Variante ($(@($info.Sabores) -join ', '))" -PorDefecto $defecto)
        if ($elegido.Error) { Stop-Pregunta $elegido.Error }
        '-Variante', $elegido.Sabor
    }
}

function Read-OpcionVcRuntime {
    <#
        La 51. Vaciar la ruta descargaba todo en verde y parecia que el programa
        ya estaba servido: por eso se dice antes, y se pregunta la version.
    #>
    Write-Ayuda 'Dale el .exe que falla: el kit ve que version pide y deja las DLL' 'en su carpeta. Vacio = solo descargarlas, SIN copiar nada.'
    $r = Read-Ruta -Prompt 'Ruta del .exe'
    if ($r) { return @('-App', $r) }
    $versiones = @(Get-VCRuntimeCatalog | ForEach-Object { $_.Version })
    $vc = Get-VCRuntimeEntry -Version (Read-Texto -Prompt "Version que descargar ($($versiones -join ', '))" -PorDefecto $versiones[-1])
    if (-not $vc) { Stop-Pregunta 'No conozco esa version.' }
    return @('-Version', $vc.Version)
}

function Read-OpcionAjustesAndroid {
    <#
        La 68. Los numeros y lo que significan salen de la tabla de ajustes
        (lib\android\Ajustes.ps1, $AndroidAjustes), con sus pruebas.
    #>
    Write-Ayuda "Todo se puede deshacer con la 'r'."
    foreach ($l in @(Get-AndroidAjustesMenu)) { Write-Host $l -ForegroundColor DarkGray }
    $el = ConvertFrom-AndroidAjustesEleccion -Texto (Read-Texto -Prompt 'Que cambiar (uno o varios, p. ej. 1 6)')
    if ($el.Error) { Stop-Pregunta $el.Error }
    $el.Argumentos
    if ($el.PideIdioma) { '-Idioma', (Read-Texto -Prompt "Idioma (p. ej. ar, en-US, fr; 'sistema' = el del telefono)" -Obligatoria) }
    if ($el.PideUbicacion) { '-Ubicacion', (Read-Texto -Prompt "Ubicacion: latitud,longitud con punto (p. ej. 19.4326,-99.1332; 'fabrica' = la del emulador)" -Obligatoria) }
}

function Read-OpcionWifiAndroid {
    <#
        La 75. Lo que se puede hacer y como se lee lo elegido salen de
        lib\android\Wifi.ps1 (Get-AndroidWifiMenu, ConvertFrom-AndroidWifiEleccion),
        los mismos que usa el menu del paquete. Con codigo, pregunta ademas la
        direccion de vincular, el codigo y el puerto de conectar.
    #>
    $ultima = Get-AndroidWifiUltima
    Write-Ayuda 'Un movil de verdad sin cable: el PC y el movil en la misma red (si la Wi-Fi de la empresa no deja,' 'conecta el PC al punto de acceso del movil). Despues, las opciones del telefono lo usan como uno por USB.'
    foreach ($l in @(Get-AndroidWifiMenu -Ultima $ultima)) { Write-Host $l -ForegroundColor DarkGray }
    $el = ConvertFrom-AndroidWifiEleccion -Texto (Read-Texto -Prompt 'Elige') -Ultima $ultima
    if ($el.Error) { Stop-Pregunta $el.Error }
    if ($el.Accion -ne 'emparejar') { return $el.Argumentos }
    Write-Ayuda 'En el movil: Opciones de desarrollador > Depuracion inalambrica > Vincular dispositivo con codigo.'
    '-Emparejar', (Read-Texto -Prompt 'IP y puerto que pone ahi (p. ej. 192.168.1.20:37099)' -Obligatoria)
    '-Codigo', (Read-Texto -Prompt 'Codigo de 6 cifras' -Obligatoria)
    '-Conectar', (Read-Texto -Prompt "Puerto de 'Direccion IP y puerto' (arriba en Depuracion inalambrica; no es el de vincular)" -Obligatoria)
}

function Read-OpcionPermisosAndroid {
    <#
        La 76. La app, la del ultimo proyecto por defecto (como en la 69), y que
        hacer: lo que se explica y como se lee salen de lib\android\Permisos.ps1,
        igual que en el menu del paquete.
    #>
    '-Paquete', (Read-PaqueteAndroid -Ayuda 'Para probar que hace la app cuando el usuario dice que no (camara, ubicacion, notificaciones...).')
    Write-Host ""
    foreach ($l in @(Get-AndroidPermisosMenu)) { Write-Host $l -ForegroundColor DarkGray }
    $el = ConvertFrom-AndroidPermisosEleccion -Texto (Read-Texto -Prompt 'Que hacer')
    if ($el.Error) { Stop-Pregunta $el.Error }
    $el.Argumentos
}

function Read-PaqueteAndroid {
    <#
        La app (su paquete: com.empresa.app) de la 69, la 76 y la 77: la del
        ultimo proyecto por defecto (Intro), escrita, o 'l' para elegirla de una
        lista de las instaladas en el telefono (Select-AppDelTelefono): sin
        proyecto anterior habia que saberse el paquete de memoria. Las tres lo
        hacian cada una a su manera. -Ayuda, lo que se explica antes; vacio no
        ejecuta nada. Devuelve lo que se contesto, con la 'l' ya resuelta.
    #>
    param([string]$Prompt = 'App', [string[]]$Ayuda = @(), [string]$PorDefecto = (Get-AndroidPaqueteDelProyecto))
    Write-Ayuda -Lineas (@($Ayuda) + @($(if ($PorDefecto) { "Intro = $PorDefecto, la del ultimo proyecto." })) + @("'l' = elegirla de una lista de las instaladas en el telefono."))
    return (Resolve-PaqueteElegido -Texto (Read-Texto -Prompt $Prompt -PorDefecto $PorDefecto -Obligatoria))
}

function Resolve-PaqueteElegido {
    <# Lo que se contesto como app: 'l' (o 'lista') es elegirla de la lista del telefono; lo demas, tal cual. #>
    param([AllowEmptyString()][string]$Texto)
    if ("$Texto".Trim() -in @('l', 'lista')) { return (Select-AppDelTelefono) }
    return $Texto
}

function Select-AppDelTelefono {
    <#
        Una de las apps instaladas en el telefono que no son del sistema
        (Get-AndroidAppsDelUsuario), de una lista numerada. Del mismo telefono que
        usara el comando (Resolve-AndroidDeviceSerie, sin -Usb). Sin adb, sin
        telefono, sin ninguna app, o con Intro o un numero que no esta, la opcion
        no se ejecuta (Stop-Pregunta, con el porque).
    #>
    $adb = Get-AndroidAdbPath
    if (-not (Test-Path -LiteralPath $adb)) { Stop-Pregunta 'Sin adb no se puede mirar el telefono: instala Android con la 60.' }
    $apps = @(Invoke-AdbSinMdns {
        $sel = Resolve-AndroidDeviceSerie -Adb $adb -Callado
        if (-not $sel.Serie) { Stop-Pregunta "$($sel.Motivo)" }
        Get-AndroidAppsDelUsuario -Adb $adb -Serie $sel.Serie
    })
    if (-not $apps.Count) { Stop-Pregunta 'En el telefono no hay ninguna app instalada aparte de las del sistema.' }
    Write-Host ""
    for ($i = 0; $i -lt $apps.Count; $i++) { Write-Host ("    {0,2}  {1}" -f ($i + 1), $apps[$i]) }
    $s = Read-Texto -Prompt 'Cual' -Obligatoria
    $idx = 0
    if (-not [int]::TryParse($s, [ref]$idx) -or $idx -lt 1 -or $idx -gt $apps.Count) { Stop-Pregunta "'$s' no es ninguna de la lista." }
    return $apps[$idx - 1]
}

function Resolve-TelefonoVirtual {
    <#
        Cual de -Lista (los telefonos virtuales) dice -Texto: su numero en la
        lista (1, 2...) o su nombre, sin distinguir mayusculas. Devuelve el nombre
        como esta. Si no es ninguno, la opcion no se ejecuta (Stop-Pregunta, con
        cuantos hay).
    #>
    param([AllowEmptyString()][string]$Texto, [AllowEmptyCollection()][string[]]$Lista = @())
    $n = 0
    if ([int]::TryParse($Texto, [ref]$n) -and $n -ge 1 -and $n -le $Lista.Count) { return $Lista[$n - 1] }
    $m = @($Lista | Where-Object { $_ -eq $Texto })[0]
    if ($m) { return $m }
    Stop-Pregunta "'$Texto' no es ninguno de la lista$(if ($Lista.Count) { " (del 1 al $($Lista.Count))." } else { ': no hay ningun telefono virtual.' })"
}

function Invoke-AdbSinMdns {
    <#
        Ejecuta -Bloque con ADB_MDNS=0, y la deja como estaba: si ese adb arranca
        el servidor, sin eso abriria un puerto y saltaria el aviso del cortafuegos
        de Windows. Solo esa variable: las demas del entorno de Android no son
        cosa del menu. Lo usan mirar si hay telefono y la lista de apps.
    #>
    param([Parameter(Mandatory=$true)][scriptblock]$Bloque)
    $antes = $env:ADB_MDNS
    $env:ADB_MDNS = '0'
    try { & $Bloque }
    finally {
        if ($null -eq $antes) { Remove-Item -LiteralPath Env:\ADB_MDNS -ErrorAction SilentlyContinue }
        else { $env:ADB_MDNS = $antes }
    }
}

function Initialize-MenuCtrlC {
    <#
        Ctrl+C mientras corre un comando es para el comando (parar el registro,
        el servidor de PHP...), no para el menu. Sin esto, Windows lo manda a
        todos los procesos de la ventana: el comando paraba, pero PowerShell
        paraba tambien el menu, y Menu.bat preguntaba dos veces "Desea terminar
        el trabajo por lotes" antes de cerrar la ventana.

        Un manejador propio, registrado despues del de PowerShell (asi se le
        llama antes): mientras Activo, se queda con el Ctrl+C y apunta que lo
        hubo (Visto, ver Close-MenuBat). Fuera de un comando no lo toca: Ctrl+C
        en el menu sale, como siempre. En C# y no en PowerShell: Windows llama
        al manejador desde otro hilo, sin un PowerShell en el que ejecutarlo.
    #>
    if (-not ('CriisDevKitMenuCtrlC' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class CriisDevKitMenuCtrlC {
    delegate bool Manejador(uint tipo);
    [DllImport("kernel32.dll")] static extern bool SetConsoleCtrlHandler(Manejador h, bool add);
    static readonly Manejador manejador = Atender;
    static bool instalado;
    public static volatile bool Activo;
    public static volatile bool Visto;
    public static volatile int Veces;
    // 0 = Ctrl+C, 1 = Ctrl+Inter. Cerrar la ventana o apagar (2, 5, 6) siguen su curso.
    public static bool Atender(uint tipo) {
        if (tipo > 1 || !Activo) { return false; }
        Visto = true;
        Veces++;
        return true;
    }
    public static void Instalar() {
        if (instalado) { return; }
        instalado = SetConsoleCtrlHandler(manejador, true);
    }
}
'@
    }
    [CriisDevKitMenuCtrlC]::Instalar()
}

function Invoke-AvisoMariaDbAlSalir {
    <#
        Al salir con la q: si la MariaDB del kit sigue en marcha, decirlo y
        ofrecer pararla. Arranca en segundo plano (94) y sigue aunque se cierre
        la ventana, gastando memoria, y no se veia en ningun sitio. Con NO por
        defecto: esta pensada para seguir en marcha, y esto avisa, no la para
        por sorpresa. Pararla es lo mismo que la 94 con 'p'.
    #>
    if ("$((Get-EstadoOtros).mariadb)" -notlike '*(en marcha)') { return }
    Write-Host ""
    Write-Host "   MariaDB sigue en marcha: lo sigue aunque cierres esta ventana." -ForegroundColor Yellow
    if (-not (Read-SiNo -Prompt 'La paro?')) {
        Write-Host "   Se queda en marcha. Para pararla despues: opcion 94, 'p'." -ForegroundColor DarkGray
        return
    }
    Invoke-KitBat -Nombre 'Start-MariaDB.bat' -Argumentos @('-Parar')
}

function Close-MenuBat {
    <#
        Al salir del menu, si alguna vez se paro un comando con Ctrl+C: Windows
        tambien se lo mando a Menu.bat, y al acabar el menu preguntaria "Desea
        terminar el trabajo por lotes (S/N)?". Contestarle no se puede (la letra
        depende del idioma de Windows), asi que se cierra Menu.bat, que ya no
        tiene nada que hacer. Solo si es el que lanzo este menu (cmd /c
        ...\Menu.bat): una terminal abierta a mano no se toca nunca.
    #>
    if (-not ('CriisDevKitMenuCtrlC' -as [type]) -or -not [CriisDevKitMenuCtrlC]::Visto) { return }
    try {
        $yo = Get-CimInstance Win32_Process -Filter "ProcessId=$PID"
        $padre = Get-CimInstance Win32_Process -Filter "ProcessId=$($yo.ParentProcessId)"
        if ($padre -and $padre.Name -eq 'cmd.exe' -and (Test-LanzadoPorMenuBat -Linea $padre.CommandLine)) {
            Stop-Process -Id $padre.ProcessId -Force -ErrorAction SilentlyContinue
        }
    }
    catch { }
}

function Test-LanzadoPorMenuBat {
    <#
        Si la linea de un cmd es la de ejecutar Menu.bat y salir (cmd /c
        ...\Menu.bat): con doble clic, o desde PowerShell. Una terminal de cmd
        abierta a mano ("cmd.exe", sin /c) ejecuta Menu.bat dentro y no es esto.
    #>
    param([AllowEmptyString()][string]$Linea)
    return ("$Linea" -match '(?i)\s/c\s.*\\Menu\.bat\b')
}

function Test-FaltaTelefono {
    <#
        Si no hay ningun telefono abierto: ni un emulador ni un movil por USB
        (Resolve-AndroidDeviceSerie, Ninguno). Un movil sin autorizar, o varios,
        no es "ninguno": eso lo explica el comando. Sin adb (Android sin
        instalar) no se sabe, y no se pregunta: el comando lo dira.

        Con ADB_MDNS=0, como los comandos (Invoke-AdbSinMdns): si este "adb
        devices" arranca el servidor de adb, sin eso abriria un puerto y
        saltaria el aviso del cortafuegos de Windows.
    #>
    $adb = Get-AndroidAdbPath
    if (-not (Test-Path -LiteralPath $adb)) { return $false }
    return [bool](Invoke-AdbSinMdns { (Resolve-AndroidDeviceSerie -Adb $adb -Callado).Ninguno })
}

function Invoke-KitBat {
    <#
        Ejecuta un comando del kit (su .bat, por el nombre) como lo hace el menu
        y deja como acabo en el ambito del script: $script:MenuEjecutado (si el
        .bat estaba), $script:MenuCodigo y $script:MenuCortado (si se paro con
        Ctrl+C). NO devuelve nada: la salida del comando sale por aqui (ver
        Invoke-Opcion).

        Se llama al .bat y no al .ps1 para que el comando sea EXACTAMENTE el que
        se usaria a mano: misma salida y mismo codigo de salida. Su pausa no: con
        CRIISDEVKIT_NOPAUSE la hace el menu, una sola, despues de decir como acabo
        (antes eran dos seguidas). Mientras, Ctrl+C es para el comando y no para
        el menu (Initialize-MenuCtrlC).
    #>
    param([Parameter(Mandatory=$true)][string]$Nombre, [string[]]$Argumentos = @())
    $script:MenuEjecutado = $false; $script:MenuCodigo = 0; $script:MenuCortado = $false

    # Por el resolutor: la tabla de opciones nombra los .bat a secas, y estan
    # repartidos entre la raiz (Empezar, Menu) y bin\ (todos los demas).
    $bat = Resolve-KitCommand -Nombre $Nombre
    if (-not $bat) { $bat = Join-Path $DevKitRoot $Nombre }
    if (-not (Test-Path -LiteralPath $bat)) {
        Write-Host ""
        Write-Host "   Falta $Nombre en el kit." -ForegroundColor Red
        return
    }

    Write-Host ""
    Write-Host "   > $Nombre $($Argumentos -join ' ')" -ForegroundColor DarkGray
    Write-Host ""

    Initialize-MenuCtrlC
    $nopauseAntes = $env:CRIISDEVKIT_NOPAUSE
    $cortesAntes = [CriisDevKitMenuCtrlC]::Veces
    $env:CRIISDEVKIT_NOPAUSE = '1'
    $script:MenuEjecutado = $true
    [CriisDevKitMenuCtrlC]::Activo = $true
    try {
        & $bat @Argumentos
        $script:MenuCodigo = $LASTEXITCODE
    }
    finally {
        [CriisDevKitMenuCtrlC]::Activo = $false
        $script:MenuCortado = ([CriisDevKitMenuCtrlC]::Veces -ne $cortesAntes)
        if ($null -eq $nopauseAntes) { Remove-Item -LiteralPath Env:\CRIISDEVKIT_NOPAUSE -ErrorAction SilentlyContinue }
        else { $env:CRIISDEVKIT_NOPAUSE = $nopauseAntes }
    }
}

function Invoke-Opcion {
    <#
        Ejecuta la opcion elegida: pregunta lo que diga la opcion (Get-Opciones)
        y llama a su .bat. No sabe nada de ninguna opcion en concreto.

        NO devuelve nada, y es a proposito: lo que imprime el .bat sale por el
        flujo de salida de esta funcion, asi que cualquier cosa que capture ese
        flujo -un "| Out-Null", o asignar la llamada a una variable- se lleva por
        delante toda la salida del comando. Paso: se veia la linea
        "> Doctor-Env.bat" (que es Write-Host, y por eso sobrevivia) y despues nada.

        Lo que el bucle necesita saber lo deja en el ambito del script:
        $script:MenuPausa (si hay algo que leer antes de volver al menu),
        $script:MenuCodigo (el codigo de salida del comando, para -Once) y
        $script:MenuUltima (la opcion y sus argumentos, para repetirla con la r).

        Con -Repetir (los argumentos de la ultima vez) no pregunta nada: es la r.
        El telefono si se vuelve a mirar, por si se cerro.
    #>
    param($Op, $Estado, [object[]]$Repetir)

    $script:MenuPausa = $true
    $script:MenuCodigo = 0

    # $DevKitRoot y no contar Split-Path: este archivo vive en scripts\kit\ y el
    # calculo a mano se rompe en cuanto cambia de sitio.
    $raiz = $DevKitRoot

    # Las preguntas de Android y de PHP usan sus librerias: el ultimo proyecto,
    # la tabla de ajustes, partir lo escrito...
    if ($Op.Grupo -eq 'ANDROID') { . (Join-Path $raiz 'lib\Android.ps1'); . (Join-Path $raiz 'lib\Project.ps1') }
    if ($Op.Grupo -eq 'PHP') { . (Join-Path $raiz 'lib\Php.ps1') }

    # Una copia: lo que pregunta una opcion puede cambiar su .bat (la 20 abre el
    # shell del runtime elegido), y la lista de opciones no debe cambiar.
    $Op = $Op.PSObject.Copy()

    # Las que trabajan con un telefono ya abierto (-Telefono en su fila): sin
    # ninguno, en vez de dejar que el comando falle con "abre el emulador
    # (opcion 65)", se ofrece abrirlo ahora y se sigue. Antes de preguntar nada.
    if ($Op.Telefono -and (Test-FaltaTelefono)) {
        Write-Host ""
        Write-Host "   No hay ningun telefono abierto (ni un movil por USB)." -ForegroundColor Yellow
        if (-not (Read-SiNo -Prompt 'Lo abro ahora?' -SiPorDefecto)) { $script:MenuPausa = $false; return }
        Invoke-KitBat -Nombre 'Start-AndroidEmulator.bat'
        if (-not $script:MenuEjecutado) { return }
        if ($script:MenuCodigo -ne 0 -or $script:MenuCortado) {
            Write-ResultadoOpcion -Codigo $script:MenuCodigo -Cortado:$script:MenuCortado
            return
        }
    }

    $argumentos = @()
    if ($PSBoundParameters.ContainsKey('Repetir')) { $argumentos = @($Repetir) }
    elseif ($Op.Argumentos -is [scriptblock]) {
        # Siempre con @(): un argumento solo ('-Everything', '-Completo') llegaba
        # como texto, y al pasarlo con @ se partia en letras (- E v e r y...).
        try { $argumentos = @(& $Op.Argumentos $Op $Estado) }
        catch [System.OperationCanceledException] {
            # Intro en algo que hace falta: de vuelta al menu sin otra pausa.
            # Con un porque (Stop-Pregunta -Mensaje), espera a que se lea.
            $script:MenuPausa = [bool]$_.Exception.Data['ConMensaje']
            return
        }
    }
    elseif ($Op.Argumentos) { $argumentos = @($Op.Argumentos) }

    # La carpeta que se le dio a una opcion de PHP se ofrece la proxima vez
    # (Read-CarpetaPhp). Se apunta antes, porque el servidor (84) se para con
    # Ctrl+C; y otra vez despues, porque un proyecto nuevo (82) aun no existia.
    $i = [array]::IndexOf($argumentos, '-Path')
    $carpetaPhp = if ($Op.Grupo -eq 'PHP' -and $i -ge 0) { $argumentos[$i + 1] } else { $null }
    if ($carpetaPhp) { Set-PhpLastProject -Ruta $carpetaPhp }

    Invoke-KitBat -Nombre $Op.Bat -Argumentos $argumentos

    if ($carpetaPhp) { Set-PhpLastProject -Ruta $carpetaPhp }
    if ($script:MenuEjecutado) {
        # Para la r: la copia (con el .bat que se eligio, en la 20) y lo que se
        # contesto, ya convertido en argumentos.
        $script:MenuUltima = [PSCustomObject]@{ Op = $Op; Argumentos = @($argumentos) }
        Write-ResultadoOpcion -Codigo $script:MenuCodigo -Cortado:$script:MenuCortado
    }
}

# --------------------------------------------------------------------------

$opciones = Get-Opciones
$grupos = Get-Grupos

# Donde se esta: '' la pantalla principal, TODAS, BUSCAR:<texto> o el Id de un
# grupo. Despues de una opcion se vuelve a la misma pantalla: el trabajo suele
# ser ir y venir entre opciones del mismo grupo.
$vista = ''
# La ultima opcion que se ejecuto, para la r (la deja Invoke-Opcion).
$script:MenuUltima = $null

while ($true) {
    $estado = Get-EstadoRuntimes
    $ultima = if ($script:MenuUltima) { $script:MenuUltima.Op } else { $null }
    $lineas = if ($vista -eq 'TODAS') { Get-PantallaTodas -Opciones $opciones -Grupos $grupos -Estado $estado -Ultima $ultima }
              elseif ($vista -like 'BUSCAR:*') { Get-PantallaBusqueda -Texto $vista.Substring(7) -Opciones $opciones -Grupos $grupos -Ultima $ultima }
              elseif ($vista) { Get-PantallaGrupo -Grupo @($grupos | Where-Object { $_.Id -eq $vista })[0] -Opciones $opciones -Estado $estado -Ultima $ultima }
              else { Get-PantallaMenu -Opciones $opciones -Grupos $grupos -Estado $estado -Ultima $ultima -Proyectos (Get-UltimosProyectos) }
    Clear-Host
    Write-Host ""
    Write-MenuLineas -Lineas $lineas

    $sel = Read-Host $(if ($vista) { "   Opcion" } else { "   Letra, numero, o lo que buscas (log, apk, proxy...)" })
    $e = Resolve-EleccionMenu -Texto $sel -Vista $vista -Opciones $opciones -Grupos $grupos

    # Con if y no con switch: dentro de un switch, continue y break son del
    # switch, no de este bucle.
    if ($e.Accion -eq 'salir') { Invoke-AvisoMariaDbAlSalir; Write-Host ""; break }
    if ($e.Accion -eq 'volver') { $vista = ''; continue }
    if ($e.Accion -eq 'todas') { $vista = 'TODAS'; continue }
    if ($e.Accion -eq 'grupo') { $vista = $e.Grupo.Id; continue }
    if ($e.Accion -eq 'buscar') { $vista = "BUSCAR:$($e.Busqueda)"; continue }
    if ($e.Accion -eq 'nada') { continue }
    if ($e.Accion -eq 'error') {
        Write-Host ""
        Write-Host "   $($e.Mensaje)" -ForegroundColor Yellow
        Start-Sleep -Seconds 2
        continue
    }
    if ($e.Accion -eq 'ayudamenu') {
        Clear-Host; Write-Host ""
        Write-MenuLineas -Lineas (Get-PantallaAyudaMenu)
        Read-Host "   Pulsa Intro para volver" | Out-Null
        continue
    }
    # La ayuda de una opcion (?77): despues, su numero la ejecuta; lo demas vuelve.
    if ($e.Accion -eq 'ayuda') {
        Clear-Host; Write-Host ""
        Write-MenuLineas -Lineas (Get-PantallaAyuda -Op $e.Opcion -Grupos $grupos)
        if ("$(Read-Host '   Opcion')".Trim() -ne "$($e.Opcion.Num)") { continue }
        $e = [PSCustomObject]@{ Accion = 'opcion'; Opcion = $e.Opcion }
    }

    if ($e.Accion -eq 'repetir') {
        if (-not $script:MenuUltima) {
            Write-Host ""
            Write-Host "   Todavia no has ejecutado ninguna opcion: la r repite la ultima." -ForegroundColor Yellow
            Start-Sleep -Seconds 2
            continue
        }
        Write-Host ""
        Write-Host "   Repitiendo la $($script:MenuUltima.Op.Num) ($($script:MenuUltima.Op.Texto)), con las mismas respuestas." -ForegroundColor Cyan
        Invoke-Opcion -Op $script:MenuUltima.Op -Estado $estado -Repetir $script:MenuUltima.Argumentos
    }
    else { Invoke-Opcion -Op $e.Opcion -Estado $estado }

    if ($Once) { break }

    # La unica pausa: la del .bat no se hace (CRIISDEVKIT_NOPAUSE), y si se
    # cancelo una pregunta sin nada que leer, tampoco esta.
    if ($script:MenuPausa) {
        Write-Host ""
        Read-Host "   Pulsa Intro para volver al menu" | Out-Null
    }
}

Close-MenuBat
# Con -Once, el codigo del comando: para usar el menu desde un script.
if ($Once) { exit $script:MenuCodigo }
