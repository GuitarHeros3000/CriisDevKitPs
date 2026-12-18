#Requires -Version 5.1
<#
    PHP portable + Composer, sin admin, y lo que se hace con un proyecto PHP.

    NO lo carga Common.ps1: lo cargan los comandos de PHP, Doctor y sus pruebas
    (como lib\Android.ps1).

    De donde sale cada cosa, y como se verifica:
      - PHP (Windows, NTS x64) del indice oficial windows.php.net
        (releases.json), contra el SHA-256 que ese mismo indice publica.
      - Composer de getcomposer.org (el canal "stable" de /versions), contra el
        .sha256sum que sirve junto al propio .phar.
      - El bundle de CA raiz (cacert.pem) de curl.se, contra su .sha256. Se le
        anade la CA de la empresa (si la hay) para que el HTTPS funcione tanto
        dentro de la red del trabajo (que re-firma todo) como fuera.
      - PHPStan (analisis estatico, opcion 90) y PHP-CS-Fixer (estilo, opcion
        91), cuando el proyecto no trae los suyos: el .phar de sus releases de
        GitHub, contra el SHA-256 que GitHub publica de cada archivo (digest).

    Esta partido por temas en lib\php\ (era un solo archivo de 2000 lineas).
    Este solo los carga, igual que Common.ps1 carga los suyos, y quien lo usa
    sigue cargando lib\Php.ps1 y nada mas. Base va la primera: tiene las rutas
    que las demas leen al cargarse (Herramientas, la de Php\herramientas).

    Carga tambien lib\Project.ps1 (solo lee): Add-KitNodeAlPath elige la Node
    que pide el proyecto con su Select-KitNode.
#>

$rutaPhp = Join-Path $PSScriptRoot 'Project.ps1'
if (-not (Test-Path -LiteralPath $rutaPhp)) { throw "Falta lib\Project.ps1. La instalacion del kit esta incompleta." }
. $rutaPhp

foreach ($partePhp in @(
    'Base.ps1',          # rutas y fuentes
    'Json.ps1',          # el lector de JSON (composer.json, config.json...)
    'Instalar.ps1',      # PHP, Composer, php.ini, el shell
    'Proyecto.ps1',      # la carpeta del proyecto y su PHP
    'Variables.ps1',     # las variables de entorno del proyecto (97)
    'Servidor.ps1',      # el servidor (84) y el .htaccess
    'Composer.ps1',      # lo que pide el composer.json, el proxy
    'Credenciales.ps1',  # las de los repositorios privados de Composer (98)
    'Copia.ps1',         # instalar con una copia de paquetes (82, -Copia)
    'Adaptar.ps1',       # adaptar el codigo a este equipo: Phalcon 4 a 5, dblib (83)
    'Conexiones.ps1',    # las conexiones a base de datos de su config.json (97, b)
    'Estado.ps1',        # el estado de un sistema, todo junto (99, -Estado)
    'Revisar.ps1',       # pruebas (88) y lint (89)
    'Xdebug.ps1',        # depurar (85)
    'Extensiones.ps1',   # las que no vienen con PHP: Phalcon... (95)
    'Herramientas.ps1',  # PHPStan y PHP-CS-Fixer del kit
    'Analisis.ps1',      # analisis estatico (90)
    'Estilo.ps1',        # estilo del codigo (91)
    'Consola.ps1',       # la consola del framework (86)
    'Scripts.ps1',       # los scripts de Composer (87)
    'Registro.ps1',      # el registro del proyecto en vivo (92)
    'MariaDB.ps1',       # la base de datos: MariaDB portable (93 y 94)
    'Llevar.ps1'         # PHP y MariaDB a otra maquina (43 y 44)
)) {
    $rutaPhp = Join-Path $PSScriptRoot "php\$partePhp"
    if (-not (Test-Path -LiteralPath $rutaPhp)) {
        throw "Falta lib\php\$partePhp. La instalacion del kit esta incompleta."
    }
    . $rutaPhp
}
Remove-Variable partePhp, rutaPhp -ErrorAction SilentlyContinue
