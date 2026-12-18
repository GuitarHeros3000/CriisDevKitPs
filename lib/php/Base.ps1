#Requires -Version 5.1
<#
    PHP: las rutas, las fuentes y lo que leen las demas partes al cargarse.

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

$PhpRoot              = Get-KitCarpeta Php
# MariaDB (93 y 94): los programas en la carpeta de trabajo, como PHP; los datos
# en %LOCALAPPDATA% (ver lib\php\MariaDB.ps1). Aqui y no alli: los leen sin cargar
# PHP entero desinstalar (Uninstall-Env) y la pantalla del menu.
$MariaDbRoot          = Get-KitCarpeta MariaDB
$MariaDbDatos         = Join-Path $env:LOCALAPPDATA 'CriisDevKit\mariadb-datos'
# La copia que se hace sola antes de importar un .sql en una base con tablas: con
# los datos del kit (como las copias del estilo), no en Descargas, que es para lo
# que uno exporta a mano. Se quedan las ultimas de cada base.
$MariaDbCopias        = Join-Path $env:LOCALAPPDATA 'CriisDevKit\mariadb-copias'
$MariaDbCopiasGuardar = 10
# La copia del .env de un proyecto antes de que el kit le escriba la conexion
# (94, -EscribirEnv): fuera del proyecto, porque lleva claves y una copia junto
# al .env se subiria al repositorio sin querer.
$EnvCopias            = Join-Path $env:LOCALAPPDATA 'CriisDevKit\env-copias'
# COMPOSER_HOME (config, auth) y COMPOSER_CACHE_DIR (los paquetes ya bajados)
# viven dentro del kit y los comparten TODAS las lineas de PHP y TODOS los
# proyectos: lo que Composer baja en un proyecto se reaprovecha en los demas. La
# cache va en su propia carpeta, aparte del home, para poder vaciarla sin tocar
# la config.
$ComposerHome     = Join-Path $PhpRoot 'composer-home'
$ComposerCacheDir = Join-Path $PhpRoot 'composer-cache'
$PhpWindowsReleasesApi = 'https://windows.php.net/downloads/releases/releases.json'
$PhpWindowsBase        = 'https://windows.php.net/downloads/releases/'
$ComposerVersionsApi   = 'https://getcomposer.org/versions'
$ComposerBase          = 'https://getcomposer.org'
$CacertUrl             = 'https://curl.se/ca/cacert.pem'
$CacertShaUrl          = 'https://curl.se/ca/cacert.pem.sha256'

# cacert.pem (las raices publicas) cambia pocas veces al ano, pero cada linea de
# PHP tiene el suyo: instalar una segunda linea -o reinstalar con -Force- lo
# volvia a bajar. Se guarda una copia en el kit y se reutiliza unos dias; en la
# red del trabajo, por el proxy, ese re-bajar se notaba.
$CacertCacheFile    = Join-Path $env:LOCALAPPDATA 'CriisDevKit\cacert-cache\cacert.pem'
$CacertCacheMaxDias = 7

# La carpeta del ultimo proyecto PHP que se dio en el menu: la que ofrece por
# defecto la proxima vez (Get-PhpLastProject). Desde Menu.bat, "la actual" es
# la carpeta del kit, que nunca es la del proyecto.
$PhpUltimoProyecto  = Join-Path $env:LOCALAPPDATA 'CriisDevKit\php-proyecto.txt'

# La linea de PHP fijada para cada proyecto (Use-PhpVersion, opcion 96): una por
# linea, carpeta<TAB>linea. Aqui y no en el proyecto: no se escribe nada en su
# repositorio, que puede ser de otros, y su composer.json no se toca. Manda sobre
# lo que pida el composer.json y sobre "la mas reciente" (Select-KitPhp).
$PhpLineasProyectos = Join-Path $env:LOCALAPPDATA 'CriisDevKit\php-lineas.txt'

# La version de una extension fijada para un proyecto (95 con -Path y -Version): una
# por linea, carpeta<TAB>extension<TAB>version. Como las lineas: fuera del proyecto.
# La 83 la vigila (otra en su PHP es un problema) y la pone con -Arreglar: hay
# librerias que solo funcionan con una (Phalcon 5.9.3, y no con la mas nueva).
$PhpExtensionesProyectos = Join-Path $env:LOCALAPPDATA 'CriisDevKit\php-extensiones.txt'

# Las variables de entorno de cada proyecto (Set-PhpVariables, opcion 97): una por
# linea, carpeta<TAB>NOMBRE<TAB>valor. Como las lineas fijadas, fuera del proyecto:
# en su repositorio no entra nada (y alguna es una clave). Las claves van cifradas
# con la cuenta de Windows (DPAPI): "dpapi:" y lo que da ConvertFrom-SecureString.
$PhpVariablesProyectos = Join-Path $env:LOCALAPPDATA 'CriisDevKit\php-variables.txt'

# Las credenciales de Composer para los repositorios privados (Set-ComposerAuth,
# opcion 98): tipo<TAB>servidor<TAB>usuario<TAB>dpapi:clave, una por servidor. Cifradas
# con la cuenta de Windows y fuera de Php\ (que puede estar en OneDrive): Composer
# las guardaria en claro en el auth.json de su COMPOSER_HOME. Le llegan en memoria,
# en COMPOSER_AUTH (Use-ComposerCredenciales).
$ComposerCredencialesArchivo = Join-Path $env:LOCALAPPDATA 'CriisDevKit\composer-credenciales.txt'

# Las copias de paquetes (Start-PhpProject -Copia, opcion 82): carpetas vendor de
# otro equipo o proyecto, de donde sale lo que pide un proyecto cuyos repositorios
# privados no responden. Una por linea, la ultima que se dio la primera. Y el
# composer.json temporal (con su .lock) que se escribe junto al del proyecto
# mientras Composer instala con ellas, y se borra al terminar: el del proyecto no
# se toca (ver lib\php\Copia.ps1).
$ComposerCopiasArchivo = Join-Path $env:LOCALAPPDATA 'CriisDevKit\composer-copias.txt'
# Lo que se contesto en la 82 para cada proyecto, para no preguntarlo otra vez: los
# paquetes de la copia que se usan aunque no encajen (forzar) y si se instalan las
# versiones con avisos de seguridad (vulnerables). carpeta<TAB>clave<TAB>valor.
$ComposerRespuestasArchivo = Join-Path $env:LOCALAPPDATA 'CriisDevKit\composer-respuestas.txt'
$ComposerCopiaJson     = 'composer.criisdevkit-copia.json'
# Packagist, al que preguntan la 82 (si un paquete de una copia esta alli) y la 98
# (-Probar, de referencia). CRIISDEVKIT_PACKAGIST lo cambia, para las pruebas del kit:
# un servidor de mentira (ninguna prueba sale a la red).
$ComposerPackagistUrl = if ($env:CRIISDEVKIT_PACKAGIST) { $env:CRIISDEVKIT_PACKAGIST.Trim().TrimEnd('/') } else { 'https://repo.packagist.org' }

# Los servicios de un sistema (Start-PhpServicios, opcion 99): varios proyectos que
# se levantan a la vez, cada uno en su puerto. sistema<TAB>carpeta<TAB>puerto.
$PhpServiciosArchivo = Join-Path $env:LOCALAPPDATA 'CriisDevKit\php-servicios.txt'
# Y, de la interfaz de un sistema, a que servidor van las APIs que no estan en este
# equipo (lo que se contesto en la 99): interfaz<TAB>servidor<TAB>al que va.
$PhpInterfazServidoresArchivo = Join-Path $env:LOCALAPPDATA 'CriisDevKit\php-interfaz-servidores.txt'

# Las conexiones a base de datos de cada proyecto, como se contestaron (97, b):
# carpeta<TAB>seccion<TAB>campo<TAB>valor, las claves cifradas ("dpapi:"). Y las
# copias de su config.json de antes de escribirlas (llevan claves: fuera del
# proyecto, y aparte al desinstalar).
$PhpConexionesArchivo = Join-Path $env:LOCALAPPDATA 'CriisDevKit\php-conexiones.txt'
$PhpConexionesCopias  = Join-Path $env:LOCALAPPDATA 'CriisDevKit\conexiones-copias'

# Xdebug (depurar paso a paso en VS Code): la DLL se baja de xdebug.org, que sirve
# el .dll directo y publica su SHA-256 en el title de cada enlace de la pagina de
# descargas. El nombre depende de la build de PHP (linea, compilador vs16/vs17,
# NTS/TS y arquitectura).
$XdebugFilesBase    = 'https://xdebug.org/files/'
$XdebugDownloadPage = 'https://xdebug.org/download'

# Las extensiones que no vienen con PHP (Phalcon, redis, apcu...): las compila para
# Windows el propio equipo de PHP, por linea, compilador, NTS/TS y arquitectura, y
# las sirve en downloads.php.net (sin SHA-256); que versiones hay, el indice REST de
# PECL. Lo que pone el kit se apunta en el marcador de extensiones de cada PHP
# (junto a .criisdevkit-origen): version, el zip de donde salio y el SHA-256 de la DLL.
$PeclWindowsBase        = 'https://downloads.php.net/~windows/pecl/releases/'
$PeclRestBase           = 'https://pecl.php.net/rest/r/'
$PhpExtensionesMarcador = '.criisdevkit-extensiones'

# La linea de PHP por defecto: una estable con soporte. Se resuelve a su ultimo
# parche por el indice, asi que no se queda en un parche viejo; una linea nueva
# se pide con -PhpVersion 8.5.
$PhpLineaPorDefecto = '8.4'

# Las extensiones que Composer pide (o recomienda): HTTPS, descargas, texto, zip
# y tipos de archivo. Fuente unica: las activa Setup-PhpEnv y las comprueba el
# Doctor (Test-PhpInstall).
$PhpExtensiones = @('openssl', 'curl', 'mbstring', 'fileinfo', 'zip')

# Las de las bases de datos. En Windows vienen en ext\ pero apagadas, y sin ellas
# un proyecto da "could not find driver": Laravel 11 y posteriores usan SQLite por
# defecto (pdo_sqlite), CodeIgniter 4 tira de mysqli o sqlite3, y con la MariaDB
# del kit (93 y 94) hacen falta pdo_mysql y mysqli. Antes solo se encendian
# pdo_mysql y mysqli al crear una base (94), y no llegaban a un PHP instalado
# despues ni a uno reinstalado con -Force. Las activa Setup-PhpEnv y las
# comprueba el Doctor, como las de arriba.
$PhpExtensionesBd = @('pdo_sqlite', 'sqlite3', 'pdo_mysql', 'mysqli')
