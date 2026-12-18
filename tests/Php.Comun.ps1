#Requires -Version 5.1
<#
    Lo que comparten las pruebas de PHP (tests\Php*.Tests.ps1): cargar lib\Php.ps1
    y llevar a la carpeta temporal de cada archivo de pruebas lo que el kit guarda
    de quien lo usa, para que ninguna prueba vea ni toque lo suyo. No es un
    *.Tests.ps1 a proposito (como Helpers.ps1): Run-Tests no lo ejecuta; lo carga
    cada archivo.

    Cada archivo crea su carpeta temporal ($RaizTmp) ANTES de cargar esto, y la
    borra al terminar (lo vigila RunTests.Tests.ps1). Sin ella se niega: las rutas
    de quien pasa las pruebas se quedarian sin cambiar.
#>

if (-not $RaizTmp -or -not (Test-Path -LiteralPath $RaizTmp -PathType Container)) {
    throw 'Php.Comun.ps1 necesita antes la carpeta temporal del archivo de pruebas ($RaizTmp).'
}

$KitRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $KitRoot "lib\Common.ps1")
. (Join-Path $KitRoot "lib\Php.ps1")

# Las lineas de PHP fijadas por proyecto (Use-PhpVersion), en la temporal: Select-KitPhp
# las lee, y ninguna prueba debe ver (ni tocar) las de quien pasa las pruebas.
$PhpLineasProyectos = Join-Path $RaizTmp 'php-lineas.txt'
# Y las versiones de extension fijadas por proyecto (95 con -Path).
$PhpExtensionesProyectos = Join-Path $RaizTmp 'php-extensiones.txt'
# Y las variables de entorno de cada proyecto (Set-PhpVariables), igual.
$PhpVariablesProyectos = Join-Path $RaizTmp 'php-variables.txt'
# Y las credenciales de Composer (Set-ComposerAuth).
$ComposerCredencialesArchivo = Join-Path $RaizTmp 'composer-credenciales.txt'
# Y las copias de paquetes recordadas (Start-PhpProject -Copia).
$ComposerCopiasArchivo = Join-Path $RaizTmp 'composer-copias.txt'
# Y lo que se contesto en la 82 para cada proyecto.
$ComposerRespuestasArchivo = Join-Path $RaizTmp 'composer-respuestas.txt'
# Y las copias de antes de adaptar el codigo (Start-PhpCheck -Adaptar).
$PhpAdaptarCopias = Join-Path $RaizTmp 'adaptar-copias'
# Y a que servidor van las APIs de la interfaz de un sistema (99).
$PhpInterfazServidoresArchivo = Join-Path $RaizTmp 'php-interfaz-servidores.txt'
# Y las conexiones a base de datos de cada proyecto (97, b), y sus copias.
$PhpConexionesArchivo = Join-Path $RaizTmp 'php-conexiones.txt'
$PhpConexionesCopias = Join-Path $RaizTmp 'conexiones-copias'
