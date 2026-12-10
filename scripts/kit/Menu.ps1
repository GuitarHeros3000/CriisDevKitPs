#Requires -Version 5.1
<#
.SYNOPSIS
    Menu.ps1 - Menu de consola del kit.
.DESCRIPTION
    El kit tiene 60 comandos y nadie se los sabe de memoria. Esto los reune por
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
    Ejecuta una opcion y sale, en vez de volver al menu. Util para probarlo.
.EXAMPLE
    .\Menu.ps1
#>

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
        reflejado sin tener que salir y volver a entrar.
    #>
    $estado = @{}
    foreach ($e in (Get-RuntimeCatalog)) {
        $lineas = @(Get-InstalledRuntimeLines -Entrada $e)
        if ($lineas.Count -eq 0) { $estado[$e.Clave] = $null; continue }
        $estado[$e.Clave] = ($lineas | Sort-Object) -join ', '
    }
    return $estado
}

# --------------------------------------------------------------------------
# Opciones y grupos
# --------------------------------------------------------------------------

function Get-Grupos {
    <#
        Los grupos del menu, en el orden en que salen en la pantalla principal:
        la letra que abre cada uno, su nombre y de que va, en una linea. Las
        opciones de un grupo llevan numeros seguidos (Android del 60 al 74, PHP
        del 80 al 91...): el rango que se ensena al lado dice donde esta cada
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
        [PSCustomObject]@{ Id = 'PHP';      Letra = 'p'; Nombre = 'PHP';      Resumen = 'el proyecto, pruebas, analisis, estilo' }
    )
}

function Get-Opciones {
    <#
        Cada opcion es: numero, grupo, seccion dentro del grupo (o ninguna), texto,
        el .bat al que llama, que hay que preguntar antes y, al final, otras
        palabras con las que se la busca (log, logcat...: las que no salen en su
        texto, ver Find-OpcionesMenu). Los Setup salen del catalogo; el resto van
        a mano porque no son uno por runtime.

        Los numeros van seguidos dentro de cada grupo y en el orden en que se
        usan. Hasta la 2.10 Android y PHP estaban intercalados (70-72 PHP, 73-74
        Android, 75-79 PHP, 80-82 Android...), porque cada opcion nueva cogia el
        siguiente numero libre.
    #>
    function Nueva { param($Num, $Grupo, $Seccion, $Texto, $Bat, $Pide, $Busca)
        [PSCustomObject]@{ Num = $Num; Grupo = $Grupo; Seccion = $Seccion; Texto = $Texto; Bat = $Bat; Clave = $null; Pide = $Pide; Busca = $Busca }
    }

    # Empezar va aparte y con el 0: es lo primero que hace falta en un equipo
    # nuevo, y enterrado en un grupo no lo encontraba nadie.
    $ops = @(Nueva 0 'PRIMERO' $null 'Empezar en un equipo nuevo' 'Empezar.bat' $null 'inicio primeros pasos equipo nuevo')

    $n = 1
    foreach ($e in (Get-RuntimeCatalog)) {
        $o = Nueva $n 'INSTALAR' $null $e.Nombre "Setup-$($e.Carpeta)Env.bat" 'version' "$($e.Clave) $($e.Carpeta)"
        $o.Clave = $e.Clave
        $ops += $o
        $n++
    }

    $ops += Nueva 20 'USAR' $null 'Abrir un shell'             $null                'runtime' 'consola terminal cmd'
    $ops += Nueva 21 'USAR' $null 'Activar en toda terminal'   'Use-Env.bat'        'useenv' 'use-env path global'
    $ops += Nueva 22 'USAR' $null 'Desactivar todo (Use-Env)'  'Use-Env.bat'        'off' 'use-env off path'
    $ops += Nueva 23 'USAR' $null 'Dar los JDK a VS Code'      'Use-VSCodeJava.bat' $null 'java jdk vscode'
    $ops += Nueva 24 'USAR' $null 'CA de la empresa en Java'   'Use-CorpCert.bat'   $null 'certificado cacerts proxy ssl tls'

    $ops += Nueva 30 'MANTENER' 'Ver como esta' 'Diagnostico'                 'Doctor-Env.bat'    $null 'doctor'
    $ops += Nueva 31 'MANTENER' 'Ver como esta' 'Diagnostico y reparar'       'Doctor-Env.bat'    'fix' 'doctor fix arreglar'
    $ops += Nueva 32 'MANTENER' 'Ver como esta' 'Informe para un ticket'      'Doctor-Env.bat'    'report' 'doctor report ticket'
    $ops += Nueva 33 'MANTENER' 'Ver como esta' 'Probar la red de la empresa' 'Doctor-Env.bat'    'red' 'proxy certificado ssl tls internet'
    $ops += Nueva 34 'MANTENER' 'Ver como esta' 'Verificar lo instalado'      'Verify-Env.bat'    $null 'verify checksum sha'
    $ops += Nueva 35 'MANTENER' 'Actualizar'    'Ver actualizaciones'         'Update-Env.bat'    $null 'update versiones nuevas'
    $ops += Nueva 36 'MANTENER' 'Actualizar'    'Aplicar actualizaciones'     'Update-Env.bat'    'apply' 'update'
    $ops += Nueva 37 'MANTENER' 'Actualizar'    'Actualizar el propio kit'    'Update-Kit.bat'    $null 'update kit version'
    $ops += Nueva 38 'MANTENER' 'Quitar'        'Desinstalar'                 'Uninstall-Env.bat' 'desinstalar' 'uninstall borrar quitar eliminar'

    $ops += Nueva 40 'ENTORNO' $null 'Reproducir un devenv.json' 'Restore-Env.bat'   'ruta' 'devenv restore'
    $ops += Nueva 41 'ENTORNO' $null 'Guardar devenv.json'       'Restore-Env.bat'   'save' 'devenv save'
    $ops += Nueva 42 'ENTORNO' $null 'Fijar versiones (lock)'    'Restore-Env.bat'   'lock' 'devenv lock lockfile'
    $ops += Nueva 43 'ENTORNO' $null 'Llevar a otra maquina'     'Export-Env.bat'    $null 'export zip offline sin internet'
    $ops += Nueva 44 'ENTORNO' $null 'Traer de otra maquina'     'Import-Env.bat'    'ruta-zip' 'import zip offline sin internet'
    $ops += Nueva 45 'ENTORNO' $null 'Dejar listo un proyecto'   'Setup-Project.bat' 'proyecto' 'proyecto setup-project'

    $ops += Nueva 50 'OTROS' $null 'Instalar software sin admin'        'Install-NoAdmin.bat'   'instalador' 'portable instalador msi exe programa'
    $ops += Nueva 51 'OTROS' $null 'Runtime de Visual C++'              'Install-VCRuntime.bat' 'vcruntime' 'dll msvcp vcruntime visual'
    $ops += Nueva 52 'OTROS' $null 'Por que no arranca un programa'     'Doctor-App.bat'        'app' 'dll error exe falta'
    $ops += Nueva 53 'OTROS' $null 'Pruebas del kit'                    'Run-Tests.bat'         $null 'tests pester'
    $ops += Nueva 54 'OTROS' $null 'Que bloquea un archivo o un puerto' 'Find-Lock.bat'         'bloqueo' 'lock bloqueado proceso puerto archivo'

    # Grupo propio y no INSTALAR: aquel sale del catalogo de runtimes, y el SDK
    # de Android no es un runtime con versiones que elegir. La 60 hace todo
    # (instala lo que falte la primera vez, compila y abre la app); el resto es
    # trabajar con la app, con el telefono y con las APK.
    $ops += Nueva 60 'ANDROID' 'La app'       'Compilar y probar una app'               'Start-AndroidApp.bat'      'android-app' 'build compilar run gradle apk emulador instalar'
    $ops += Nueva 61 'ANDROID' 'La app'       'Depurar la app en VS Code'               'Start-AndroidApp.bat'      'android-depurar' 'debug depurar breakpoint'
    $ops += Nueva 62 'ANDROID' 'La app'       'Ejecutar las pruebas de la app'          'Start-AndroidApp.bat'      'android-pruebas' 'tests unitarias junit'
    $ops += Nueva 63 'ANDROID' 'La app'       'Ver el registro de la app'               'Start-AndroidLog.bat'      $null 'log logcat crash'
    $ops += Nueva 64 'ANDROID' 'La app'       'Informe de la app para un ticket'        'Start-AndroidReport.bat'   'android-informe' 'bugreport ticket zip crash'
    $ops += Nueva 65 'ANDROID' 'El telefono'  'Abrir el telefono'                       'Start-AndroidEmulator.bat' $null 'emulador avd'
    $ops += Nueva 66 'ANDROID' 'El telefono'  'Captura o video de la pantalla'          'Start-AndroidCapture.bat'  'android-captura' 'screenshot foto video screenrecord'
    $ops += Nueva 67 'ANDROID' 'El telefono'  'Abrir un enlace en la app (deep link)'   'Start-AndroidLink.bat'     'android-enlace' 'deep link intent url'
    $ops += Nueva 68 'ANDROID' 'El telefono'  'Ajustes del telefono para probar'        'Start-AndroidSettings.bat' 'android-ajustes' 'tema oscuro dark idioma letra avion animaciones red'
    $ops += Nueva 69 'ANDROID' 'El telefono'  'Quitar la app o borrar sus datos'        'Start-AndroidEmulator.bat' 'android-app-datos' 'desinstalar uninstall borrar datos clear'
    $ops += Nueva 70 'ANDROID' 'El telefono'  'Traer un archivo del telefono (o shell)' 'Start-AndroidPull.bat'     'android-pull' 'pull adb shell'
    $ops += Nueva 71 'ANDROID' 'El telefono'  'Gestionar los telefonos virtuales'       'Start-AndroidPhones.bat'   'android-telefonos' 'avd emulador ram'
    $ops += Nueva 72 'ANDROID' 'APK y Gradle' 'Inspeccionar una APK (sin instalar)'     'Start-AndroidApkInfo.bat'  'android-apk-info' 'aapt manifest permisos version'
    $ops += Nueva 73 'ANDROID' 'APK y Gradle' 'Firmar una APK'                          'Start-AndroidSign.bat'     'android-firmar' 'apksigner keystore release firma'
    $ops += Nueva 74 'ANDROID' 'APK y Gradle' 'Limpiar la cache de Gradle'              'Clear-AndroidGradle.bat'   $null 'gradle cache'

    # Grupo propio y no INSTALAR, como Android: PHP no sale del catalogo de
    # runtimes (lleva su propio Composer y su CA en php.ini).
    $ops += Nueva 80 'PHP' 'Instalar y abrir' 'Instalar PHP y Composer'                      'Setup-PhpEnv.bat'     $null 'instalar composer'
    $ops += Nueva 81 'PHP' 'Instalar y abrir' 'Abrir PHP (shell)'                            'Start-PhpEnv.bat'     $null 'consola terminal'
    $ops += Nueva 82 'PHP' 'El proyecto'      'Preparar un proyecto (composer)'              'Start-PhpProject.bat' 'php-preparar' 'composer install laravel symfony slim nuevo'
    $ops += Nueva 83 'PHP' 'El proyecto'      'Revisar extensiones de un proyecto'           'Start-PhpCheck.bat'   'php-proyecto' 'extensiones ext requisitos composer.json'
    $ops += Nueva 84 'PHP' 'El proyecto'      'Servidor web de desarrollo (php -S)'          'Start-PhpServer.bat'  'php-servidor' 'servidor web localhost'
    $ops += Nueva 85 'PHP' 'El proyecto'      'Depurar con Xdebug en VS Code'                'Start-PhpDebug.bat'   'php-xdebug' 'xdebug debug depurar breakpoint'
    $ops += Nueva 86 'PHP' 'El proyecto'      'Consola del framework (artisan, bin/console)' 'Start-PhpConsole.bat' 'php-consola' 'artisan bin/console migrate laravel symfony'
    $ops += Nueva 87 'PHP' 'El proyecto'      'Scripts de Composer (composer run)'           'Start-PhpScript.bat'  'php-scripts' 'composer run scripts'
    $ops += Nueva 88 'PHP' 'El codigo'        'Ejecutar las pruebas (PHPUnit/Pest)'          'Start-PhpTest.bat'    'php-pruebas' 'phpunit pest tests'
    $ops += Nueva 89 'PHP' 'El codigo'        'Revisar sin ejecutar (lint + validate)'       'Start-PhpLint.bat'    'php-lint' 'lint sintaxis validate'
    $ops += Nueva 90 'PHP' 'El codigo'        'Analisis estatico (PHPStan)'                  'Start-PhpAnalyze.bat' 'php-analisis' 'phpstan psalm'
    $ops += Nueva 91 'PHP' 'El codigo'        'Estilo de codigo (revisar o arreglar)'        'Start-PhpStyle.bat'   'php-estilo' 'php-cs-fixer pint phpcs formato psr-12'

    return $ops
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

function Get-PantallaMenu {
    <#
        La pantalla principal: lo instalado, el 0 y una linea por grupo, con su
        letra, de que va y que numeros tiene. Antes estaban todas las opciones
        aqui: 80 lineas, mas que una ventana de consola.
    #>
    param($Opciones, $Grupos, $Estado)
    $l = @(Get-MenuCabecera -Titulo '-   entornos de desarrollo sin admin')

    # Lo instalado, arriba del todo: es la pregunta con la que uno llega.
    $puestos = @($Estado.Keys | Where-Object { $Estado[$_] } | Sort-Object)
    $l += New-MenuLinea ''
    if ($puestos.Count -eq 0) { $l += New-MenuLinea '   Instalado: nada todavia' 'DarkGray' }
    else { $l += New-MenuLinea '   Instalado: ' 'DarkGray' (($puestos | ForEach-Object { "$_ $($Estado[$_])" }) -join '   ') 'Green' }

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
    $l += New-MenuLinea '     t  Todas las opciones          q  Salir' 'DarkGray'
    $l += New-MenuLinea ''
    return $l
}

function Get-PantallaGrupo {
    <# La pantalla de un grupo: sus opciones, y como volver. #>
    param($Grupo, $Opciones, $Estado)
    $l = @(Get-MenuCabecera -Titulo ">   $($Grupo.Nombre)")
    $l += New-MenuLinea ''
    $l += @(Get-MenuLineasGrupo -Grupo $Grupo -Opciones $Opciones -Estado $Estado)
    $l += New-MenuLinea ''
    $l += New-MenuLinea '     Intro  volver          q  salir' 'DarkGray'
    $l += New-MenuLinea ''
    return $l
}

function Get-PantallaTodas {
    <# Todas las opciones de todos los grupos, como era el menu antes (la "t"). #>
    param($Opciones, $Grupos, $Estado)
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
    $l += New-MenuLinea '     Intro  volver          q  salir' 'DarkGray'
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
    param([string]$Texto, $Opciones, $Grupos)
    $res = @(Find-OpcionesMenu -Texto $Texto -Opciones $Opciones -Grupos $Grupos)
    $l = @(Get-MenuCabecera -Titulo ">   buscar '$Texto'")
    $l += New-MenuLinea ''
    foreach ($o in $res) {
        $g = @($Grupos | Where-Object { $_.Id -eq $o.Grupo })[0]
        $l += New-MenuLinea ("    {0,2}  {1}" -f $o.Num, $o.Texto).PadRight(54) '' $(if ($g) { $g.Nombre } else { '' }) 'DarkGray'
    }
    $l += New-MenuLinea ''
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
    elseif ($g = @($Grupos | Where-Object { $_.Letra -eq $t -or (ConvertTo-MenuBusqueda $_.Nombre) -eq (ConvertTo-MenuBusqueda $t) })[0]) { $r.Accion = 'grupo'; $r.Grupo = $g }
    elseif ($t -match '^\d+$') {
        # Como texto y sin ceros delante: "07" es la 7, y un numero larguisimo
        # no revienta al convertirlo.
        $num = $t.TrimStart('0'); if (-not $num) { $num = '0' }
        $o = @($Opciones | Where-Object { [string]$_.Num -eq $num })[0]
        if ($o) { $r.Accion = 'opcion'; $r.Opcion = $o }
        else { $r.Mensaje = "No hay opcion $num." }
    }
    # Una letra suelta que no es de un grupo: buscarla encontraria casi todo.
    elseif ($t.Length -lt 2) { $r.Mensaje = "'$t' no es una opcion: una letra abre su grupo, un numero va a su opcion, y una palabra la busca." }
    elseif (@(Find-OpcionesMenu -Texto $t -Opciones $Opciones -Grupos $Grupos).Count) { $r.Accion = 'buscar'; $r.Busqueda = $t }
    else { $r.Mensaje = "Nada con '$t'. Prueba con otra palabra (log, apk, proxy...), o con la t para verlas todas." }
    return [PSCustomObject]$r
}

# --------------------------------------------------------------------------
# Ejecucion
# --------------------------------------------------------------------------

function Read-Texto {
    param([string]$Prompt, [string]$PorDefecto)

    $t = if ($PorDefecto) { Read-Host "$Prompt [$PorDefecto]" } else { Read-Host $Prompt }
    if ([string]::IsNullOrWhiteSpace($t)) { return $PorDefecto }
    return $t.Trim()
}

function Read-CarpetaPhp {
    <#
        La carpeta del proyecto de una opcion de PHP, como argumentos (-Path ...).
        Por defecto, la de la ultima vez (Get-PhpLastProject, de lib\Php.ps1): el
        ciclo de trabajo es volver a la opcion y darle a Intro. Sin ella, vacio es
        la carpeta actual, y no devuelve nada.
    #>
    $ultimo = Get-PhpLastProject
    $r = if ($ultimo) { Read-Texto -Prompt "   Carpeta del proyecto" -PorDefecto $ultimo }
         else { Read-Texto -Prompt "   Carpeta del proyecto (vacio = la actual)" }
    if ($r) { return @('-Path', $r.Trim().Trim('"')) }
}

function Invoke-Opcion {
    <#
        Ejecuta la opcion elegida. NO devuelve nada, y es a proposito: lo que
        imprime el .bat sale por el flujo de salida de esta funcion, asi que
        cualquier cosa que capture ese flujo -un "| Out-Null", o asignar la
        llamada a una variable- se lleva por delante toda la salida del comando.
        Paso: se veia la linea "> Doctor-Env.bat" (que es Write-Host, y por eso
        sobrevivia) y despues nada.
    #>
    param($Op, $Estado)

    # $DevKitRoot y no contar Split-Path: este archivo vive en scripts\kit\ y el
    # calculo a mano se rompe en cuanto cambia de sitio.
    $raiz = $DevKitRoot
    $argumentos = @()

    # Las de PHP preguntan la carpeta del proyecto (Read-CarpetaPhp) y algunas
    # parten lo escrito: eso vive en lib\Php.ps1, con sus pruebas.
    if ($Op.Grupo -eq 'PHP') { . (Join-Path $raiz 'lib\Php.ps1') }

    switch ($Op.Pide) {
        'version' {
            $e = @(Get-RuntimeCatalog | Where-Object { $_.Clave -eq $Op.Clave })[0]
            Write-Host ""
            Write-Host "   Version: vacio = la ultima. Admite la linea o la exacta." -ForegroundColor DarkGray
            $v = Read-Texto -Prompt "   $($e.Nombre)"
            if ($v) { $argumentos = @("-$($e.ParamVersion)", $v) }
        }
        'runtime' {
            $conShell = @(Get-RuntimeCatalog | Where-Object { $Estado[$_.Clave] })
            if ($conShell.Count -eq 0) {
                Write-Host ""
                Write-Host "   No hay nada instalado que abrir." -ForegroundColor Yellow
                return
            }
            Write-Host ""
            for ($i = 0; $i -lt $conShell.Count; $i++) {
                Write-Host ("    {0}  {1} {2}" -f ($i + 1), $conShell[$i].Nombre, $Estado[$conShell[$i].Clave])
            }
            $s = Read-Texto -Prompt "   Cual"
            $idx = 0
            if (-not [int]::TryParse($s, [ref]$idx) -or $idx -lt 1 -or $idx -gt $conShell.Count) { return }
            $Op = [PSCustomObject]@{ Bat = "Start-$($conShell[$idx - 1].Carpeta)Env.bat" }
        }
        'useenv' {
            $puestos = @(Get-RuntimeCatalog | Where-Object { $Estado[$_.Clave] })
            if ($puestos.Count -eq 0) {
                Write-Host ""
                Write-Host "   No hay nada instalado que activar." -ForegroundColor Yellow
                return
            }
            Write-Host ""
            for ($i = 0; $i -lt $puestos.Count; $i++) {
                Write-Host ("    {0}  {1} {2}" -f ($i + 1), $puestos[$i].Nombre, $Estado[$puestos[$i].Clave])
            }
            $s = Read-Texto -Prompt "   Cual"
            $idx = 0
            if (-not [int]::TryParse($s, [ref]$idx) -or $idx -lt 1 -or $idx -gt $puestos.Count) { return }
            $e = $puestos[$idx - 1]
            # Si hay varias lineas instaladas se toma la primera; el usuario
            # siempre puede llamar a Use-Env a mano para elegir otra.
            $ver = ($Estado[$e.Clave] -split ',')[0].Trim()
            $argumentos = @('-Runtime', $e.Carpeta, '-Version', $ver)
        }
        'apply'        { $argumentos = @('-Apply') }
        'off'          { $argumentos = @('-Off') }
        'fix'          { $argumentos = @('-Fix') }
        'report'       { $argumentos = @('-Report') }
        'red'          { $argumentos = @('-Red') }
        'bloqueo'      {
            Write-Host ""
            Write-Host "   Un puerto (un numero, p. ej. 5037) o un archivo (su ruta)." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Archivo o puerto"
            if (-not $r) { return }
            $r = $r.Trim().Trim('"')
            $argumentos = if ($r -match '^\d+$') { @('-Puerto', $r) } else { @('-Archivo', $r) }
        }
        'save'         { $argumentos = @('-Save') }
        'lock'         { $argumentos = @('-Lock') }
        'ruta'         { $r = Read-Texto -Prompt "   Ruta del devenv.json (vacio = carpeta actual)"; if ($r) { $argumentos = @('-Path', $r) } }
        'ruta-zip'     { $r = Read-Texto -Prompt "   Ruta del .zip"; if (-not $r) { return }; $argumentos = @('-Path', $r) }
        'instalador'   { $r = Read-Texto -Prompt "   Ruta del instalador"; if (-not $r) { return }; $argumentos = @('-Path', $r) }
        'app'          { $r = Read-Texto -Prompt "   Ruta del .exe (o de su carpeta)"; if (-not $r) { return }; $argumentos = @('-Path', $r.Trim('"')) }
        'proyecto'     { $r = Read-Texto -Prompt "   Carpeta del proyecto (vacio = la actual)"; if ($r) { $argumentos = @('-Path', $r.Trim('"')) } }
        'php-proyecto' {
            Write-Host ""
            Write-Host "   La carpeta del proyecto PHP (la que tiene composer.json)." -ForegroundColor DarkGray
            $argumentos = @(Read-CarpetaPhp)
        }
        'php-servidor' {
            Write-Host ""
            Write-Host "   La carpeta del proyecto PHP. Si tiene 'public', sirve esa (Laravel/Symfony)." -ForegroundColor DarkGray
            Write-Host "   Se abre en http://localhost:PUERTO; para el servidor con Ctrl+C." -ForegroundColor DarkGray
            $argumentos = @(Read-CarpetaPhp)
            $p = Read-Texto -Prompt "   Puerto [8000]"
            if ($p -and ($p.Trim() -match '^\d+$')) { $argumentos += @('-Puerto', $p.Trim()) }
        }
        'php-preparar' {
            Write-Host ""
            Write-Host "   Intro = 'composer install' en un proyecto que ya tiene composer.json." -ForegroundColor DarkGray
            Write-Host "   O escribe un framework para empezar uno nuevo: laravel, symfony o slim." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Framework para uno nuevo, o Intro para instalar dependencias"
            if ($r) {
                $d = Read-Texto -Prompt "   Carpeta NUEVA del proyecto"
                if (-not $d) { return }
                $argumentos = @('-Nuevo', $r.Trim().ToLower(), '-Path', $d.Trim().Trim('"'))
            }
            else { $argumentos = @(Read-CarpetaPhp) }
        }
        'php-pruebas' {
            Write-Host ""
            Write-Host "   La carpeta del proyecto PHP (con PHPUnit o Pest en vendor\bin)." -ForegroundColor DarkGray
            $argumentos = @(Read-CarpetaPhp)
        }
        'php-lint' {
            Write-Host ""
            Write-Host "   La carpeta del proyecto PHP. Revisa la sintaxis (.php) y el composer.json, sin ejecutar nada." -ForegroundColor DarkGray
            $argumentos = @(Read-CarpetaPhp)
        }
        'php-analisis' {
            Write-Host ""
            Write-Host "   Busca errores sin ejecutar nada (metodos que no existen, tipos que no encajan...)." -ForegroundColor DarkGray
            Write-Host "   Usa el PHPStan del proyecto si lo trae; si no, uno comprobado del kit." -ForegroundColor DarkGray
            $argumentos = @(Read-CarpetaPhp)
            $n = Read-Texto -Prompt "   Nivel, de 0 (lo basico) a 10 (vacio = el del proyecto, o 2)"
            if ($n) { $argumentos += @('-Nivel', $n.Trim()) }
        }
        'php-estilo' {
            Write-Host ""
            Write-Host "   Revisa el formato (espacios, llaves, lineas en blanco...) con el formateador del proyecto," -ForegroundColor DarkGray
            Write-Host "   o con PSR-12 si no trae ninguno. Revisar no cambia nada." -ForegroundColor DarkGray
            $argumentos = @(Read-CarpetaPhp)
            $a = Read-Texto -Prompt "   Arreglarlo ademas de revisarlo? Antes guarda una copia de lo que cambie [s/N]"
            if ($a -and $a.Trim().ToLower().StartsWith('s')) { $argumentos += @('-Arreglar') }
        }
        'php-consola' {
            Write-Host ""
            Write-Host "   php artisan (Laravel), php bin/console (Symfony)... con el PHP que pide el proyecto." -ForegroundColor DarkGray
            $argumentos = @(Read-CarpetaPhp)
            $c = Read-Texto -Prompt "   Comando (p. ej. migrate, make:controller Factura; vacio = la lista)"
            if ($c) { $argumentos += @('--') + @(ConvertFrom-PhpConsolaTexto -Texto $c) }
        }
        'php-scripts' {
            Write-Host ""
            Write-Host "   Los scripts del composer.json (test, lint, dev...). Vacio = ver cuales hay." -ForegroundColor DarkGray
            $argumentos = @(Read-CarpetaPhp)
            $c = Read-Texto -Prompt "   Script, y lo que quieras pasarle (vacio = la lista)"
            if ($c) { $argumentos += @('--') + @(ConvertFrom-PhpConsolaTexto -Texto $c) }
        }
        'php-xdebug' {
            Write-Host ""
            Write-Host "   Baja Xdebug, lo activa en el php.ini y escribe el .vscode\launch.json del proyecto." -ForegroundColor DarkGray
            Write-Host "   Da la carpeta del proyecto donde dejar el launch.json." -ForegroundColor DarkGray
            $argumentos = @(Read-CarpetaPhp)
        }
        'vcruntime'    {
            # Vaciar la ruta descargaba todo en verde y parecia que el programa ya
            # estaba servido: por eso ahora se dice antes, y se pregunta la version.
            Write-Host ""
            Write-Host "   Dale el .exe que falla: el kit ve que version pide y deja las DLL" -ForegroundColor DarkGray
            Write-Host "   en su carpeta. Vacio = solo descargarlas, SIN copiar nada." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Ruta del .exe"
            if ($r) { $argumentos = @('-App', $r.Trim('"')) }
            else {
                $versiones = @(Get-VCRuntimeCatalog | ForEach-Object { $_.Version })
                $v = Read-Texto -Prompt "   Version que descargar ($($versiones -join ', '))" -PorDefecto $versiones[-1]
                $vc = Get-VCRuntimeEntry -Version $v
                if (-not $vc) {
                    Write-Host "   No conozco esa version." -ForegroundColor Yellow
                    return
                }
                $argumentos = @('-Version', $vc.Version)
            }
        }
        { $_ -in 'android-app', 'android-depurar', 'android-pruebas' } {
            # La del proyecto de la ultima vez, por defecto: el ciclo de trabajo
            # es volver a esta opcion y darle a Intro.
            . (Join-Path $DevKitRoot 'lib\Android.ps1')
            Write-Host ""
            Write-Host "   La carpeta del proyecto: la que tiene gradlew.bat." -ForegroundColor DarkGray
            if ($Op.Pide -eq 'android-pruebas') { Write-Host "   Ejecuta las pruebas unitarias y ensena cuantas pasan y cuantas fallan." -ForegroundColor DarkGray }
            else { Write-Host "   La primera vez instala lo que falte (puede ser 1 GB); despues, solo compila y abre." -ForegroundColor DarkGray }
            if ($Op.Pide -eq 'android-app') { Write-Host "   O la ruta de una .apk ya hecha (la que te pasaron): la instala y la abre sin compilar." -ForegroundColor DarkGray }
            $r = Read-Texto -Prompt "   Carpeta del proyecto" -PorDefecto (Get-AndroidLastProject)
            if (-not $r) { return }
            $argumentos = @('-Path', $r.Trim('"'))
            if ($Op.Pide -eq 'android-depurar') { $argumentos += '-Depurar' }
            if ($Op.Pide -eq 'android-pruebas') { $argumentos += '-Pruebas' }
        }
        'android-app-datos' {
            Write-Host ""
            Write-Host "   El telefono tiene que estar abierto (o un movil por USB). El nombre de la app es su paquete (com.empresa.app)." -ForegroundColor DarkGray
            Write-Host "   Intro = quitarla entera; pon 'd' delante para solo borrar sus datos (la deja como recien instalada, sin quitarla)." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   App (o 'd com.empresa.app' para solo borrar datos)"
            if (-not $r) { return }
            $t = @($r.Trim() -split '\s+', 2)
            if ($t[0] -in @('d', 'datos', 'limpiar') -and $t.Count -ge 2) {
                $argumentos = @('-Limpiar', '-Paquete', $t[1].Trim())
            }
            else {
                $argumentos = @('-Desinstalar', '-Paquete', $r.Trim())
            }
        }
        'android-telefonos' {
            Write-Host ""
            Write-Host "   Intro = ver la lista. Para borrar uno: b <nombre>. Para rehacerlo con otra RAM: r <nombre>." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Opcion"
            if ($r) {
                $t = @($r.Trim() -split '\s+', 2)
                if ($t[0] -in @('b', 'borrar') -and $t.Count -ge 2) { $argumentos = @('-Borrar', $t[1].Trim()) }
                elseif ($t[0] -in @('r', 'rehacer') -and $t.Count -ge 2) {
                    $argumentos = @('-Rehacer', $t[1].Trim())
                    $ram = Read-Texto -Prompt "   RAM en MB [la que tenga]"
                    if ($ram -and ($ram.Trim() -match '^\d+$')) { $argumentos += @('-Ram', $ram.Trim()) }
                }
            }
        }
        'android-apk-info' {
            Write-Host ""
            Write-Host "   La APK a mirar (un .apk; no se instala, solo se lee)." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Ruta de la APK"
            if (-not $r) { return }
            $argumentos = @('-Apk', $r.Trim().Trim('"'))
        }
        'android-firmar' {
            Write-Host ""
            Write-Host "   La APK a firmar: normalmente la de release sin firmar" -ForegroundColor DarkGray
            Write-Host "   (app\build\outputs\apk\release\app-release-unsigned.apk)." -ForegroundColor DarkGray
            Write-Host "   Se firma con el keystore de PRUEBAS del kit: vale para instalar o compartir, no para Play Store." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Ruta de la APK"
            if (-not $r) { return }
            $argumentos = @('-Apk', $r.Trim().Trim('"'))
        }
        'android-pull' {
            Write-Host ""
            Write-Host "   El telefono tiene que estar abierto (o un movil por USB). Da la ruta del archivo EN EL TELEFONO (p. ej. /sdcard/Download/x.txt)." -ForegroundColor DarkGray
            Write-Host "   Escribe 's' para abrir en su lugar un shell de adb en el telefono." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Ruta en el telefono (o 's' para shell)"
            if (-not $r) { return }
            if ($r.Trim() -in @('s', 'shell')) {
                $argumentos = @('-Shell')
            }
            else {
                $argumentos = @('-Remoto', $r.Trim())
                $d = Read-Texto -Prompt "   Carpeta del PC donde dejarlo (vacio = la actual)"
                if ($d) { $argumentos += @('-Local', $d.Trim().Trim('"')) }
            }
        }
        'android-enlace' {
            Write-Host ""
            Write-Host "   El telefono tiene que estar abierto (o un movil por USB). Se abre con la app del ultimo proyecto compilado." -ForegroundColor DarkGray
            Write-Host "   Te dice que pantalla lo abrio y cuanto tardo, o si nadie lo abre (el intent-filter no encaja)." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Enlace (p. ej. miapp://producto/42)"
            if (-not $r) { return }
            $argumentos = @('-Url', $r.Trim().Trim('"'))
        }
        'android-ajustes' {
            Write-Host ""
            # Los numeros y lo que significan salen de la tabla de ajustes
            # (lib\android\Ajustes.ps1, $AndroidAjustes), con sus pruebas.
            . (Join-Path $raiz 'lib\Android.ps1')
            Write-Host "   El telefono tiene que estar abierto (o un movil por USB). Todo se puede deshacer con la 'r'." -ForegroundColor DarkGray
            foreach ($l in @(Get-AndroidAjustesMenu)) { Write-Host $l -ForegroundColor DarkGray }
            $r = Read-Texto -Prompt "   Que cambiar (uno o varios, p. ej. 1 6)"
            $el = ConvertFrom-AndroidAjustesEleccion -Texto $r
            if ($el.Error) { Write-Host "   $($el.Error)" -ForegroundColor Yellow; return }
            $argumentos = @($el.Argumentos)
            if ($el.PideIdioma) {
                $i = Read-Texto -Prompt "   Idioma (p. ej. ar, en-US, fr; 'sistema' = el del telefono)"
                if (-not $i) { return }
                $argumentos += @('-Idioma', $i)
            }
        }
        'android-informe' {
            Write-Host ""
            Write-Host "   El telefono tiene que estar abierto (o un movil por USB). Junta en un .zip el registro, el ultimo crash," -ForegroundColor DarkGray
            Write-Host "   los datos del telefono y de la app, y una foto de la pantalla." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Anadir el informe completo de Android (bugreport: 1-3 min, decenas de MB)? [s/N]"
            $argumentos = if ($r -and $r.Trim().ToLower().StartsWith('s')) { @('-Completo') } else { @() }
        }
        'android-captura' {
            Write-Host ""
            Write-Host "   El telefono tiene que estar abierto (o un movil por USB). Intro = una foto; 'v' = grabar un video." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Foto [Intro] o video (v)"
            if ($r -and $r.Trim().ToLower().StartsWith('v')) {
                $argumentos = @('-Video')
                $s = Read-Texto -Prompt "   Segundos de video [30]"
                if ($s -and ($s.Trim() -match '^\d+$')) { $argumentos += @('-Segundos', $s.Trim()) }
            }
            else { $argumentos = @() }
        }
        'desinstalar'  {
            Write-Host ""
            Write-Host "   Vacio = TODO lo que instalo el kit." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Runtime"
            $argumentos = if ($r) { @('-Runtime', $r, '-All') } else { @('-Everything') }
        }
    }

    # Por el resolutor: la tabla de opciones nombra los .bat a secas, y estan
    # repartidos entre la raiz (Empezar, Menu) y bin\ (todos los demas).
    $bat = Resolve-KitCommand -Nombre $Op.Bat
    if (-not $bat) { $bat = Join-Path $raiz $Op.Bat }
    if (-not (Test-Path -LiteralPath $bat)) {
        Write-Host ""
        Write-Host "   Falta $($Op.Bat) en el kit." -ForegroundColor Red
        return
    }

    Write-Host ""
    Write-Host "   > $($Op.Bat) $($argumentos -join ' ')" -ForegroundColor DarkGray
    Write-Host ""

    # La carpeta que se le dio a una opcion de PHP se ofrece la proxima vez
    # (Read-CarpetaPhp). Se apunta antes, porque el servidor (84) se para con
    # Ctrl+C; y otra vez despues, porque un proyecto nuevo (82) aun no existia.
    $i = [array]::IndexOf(@($argumentos), '-Path')
    $carpetaPhp = if ($Op.Grupo -eq 'PHP' -and $i -ge 0) { $argumentos[$i + 1] } else { $null }
    if ($carpetaPhp) { Set-PhpLastProject -Ruta $carpetaPhp }

    # Se llama al .bat y no al .ps1 para que el comando sea EXACTAMENTE el que
    # se usaria a mano: mismo pause, mismo codigo de salida, misma salida.
    # CRIISDEVKIT_NOPAUSE no se define: aqui el pause es util, deja leer.
    & $bat @argumentos

    if ($carpetaPhp) { Set-PhpLastProject -Ruta $carpetaPhp }
}

# --------------------------------------------------------------------------

$opciones = Get-Opciones
$grupos = Get-Grupos

# Donde se esta: '' la pantalla principal, TODAS, BUSCAR:<texto> o el Id de un
# grupo. Despues de una opcion se vuelve a la misma pantalla: el trabajo suele
# ser ir y venir entre opciones del mismo grupo.
$vista = ''

while ($true) {
    $estado = Get-EstadoRuntimes
    $lineas = if ($vista -eq 'TODAS') { Get-PantallaTodas -Opciones $opciones -Grupos $grupos -Estado $estado }
              elseif ($vista -like 'BUSCAR:*') { Get-PantallaBusqueda -Texto $vista.Substring(7) -Opciones $opciones -Grupos $grupos }
              elseif ($vista) { Get-PantallaGrupo -Grupo @($grupos | Where-Object { $_.Id -eq $vista })[0] -Opciones $opciones -Estado $estado }
              else { Get-PantallaMenu -Opciones $opciones -Grupos $grupos -Estado $estado }
    Clear-Host
    Write-Host ""
    Write-MenuLineas -Lineas $lineas

    $sel = Read-Host $(if ($vista) { "   Opcion" } else { "   Letra, numero, o lo que buscas (log, apk, proxy...)" })
    $e = Resolve-EleccionMenu -Texto $sel -Vista $vista -Opciones $opciones -Grupos $grupos

    # Con if y no con switch: dentro de un switch, continue y break son del
    # switch, no de este bucle.
    if ($e.Accion -eq 'salir') { Write-Host ""; break }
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

    Invoke-Opcion -Op $e.Opcion -Estado $estado

    if ($Once) { break }

    Write-Host ""
    Read-Host "   Pulsa Intro para volver al menu" | Out-Null
}
