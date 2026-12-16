#Requires -Version 5.1
<#
    El menu del kit (scripts\kit\Menu.ps1) por dentro: lo instalado, los grupos
    y las opciones, las pantallas, lo que se escribe en ellas, las preguntas de
    cada opcion y como se ejecuta.

    NO lo carga Common.ps1: solo Menu.ps1 y sus pruebas. Se carga por
    dot-source, como Common.ps1, y por lo mismo: los bloques de las opciones
    (Get-Opciones) llaman a las preguntas (Read-Ruta, Read-SiNo...), y desde un
    modulo no las verian. Con dot-source, $script: es el script que lo carga:
    Menu.ps1 y estas funciones comparten $script:MenuUltima, $script:MenuCodigo...

    Estaba todo dentro de Menu.ps1, que al final se queda esperando una tecla.
    Para probar una funcion habia que sacarla del script con el analizador de
    sintaxis; ahora basta con cargar esto.

    Esta partido por temas en lib\menu\ (era un solo archivo de 1500 lineas y
    54 funciones), como lib\Doctor.ps1, lib\Php.ps1, lib\Android.ps1 y
    lib\Catalog.ps1: este solo los carga. Son solo funciones, asi que el orden
    no importa: va el de usar el menu, de la pantalla a ejecutar.
#>

foreach ($parteMenu in @(
    'Estado.ps1',     # lo instalado
    'Opciones.ps1',   # los grupos y la tabla de opciones
    'Pantallas.ps1',  # la principal, la de un grupo y la de todas
    'Ayuda.ps1',      # ?77 y la ? sola
    'Elegir.ps1',     # lo que se escribe, y buscar
    'Preguntas.ps1',  # una ruta, si o no, un numero...
    'Android.ps1',    # lo que preguntan las de Android, y el telefono
    'Ejecutar.ps1'    # ejecutar una opcion, Ctrl+C y salir
)) {
    $rutaMenu = Join-Path $PSScriptRoot "menu\$parteMenu"
    if (-not (Test-Path -LiteralPath $rutaMenu)) {
        throw "Falta lib\menu\$parteMenu. La instalacion del kit esta incompleta."
    }
    . $rutaMenu
}
Remove-Variable parteMenu, rutaMenu -ErrorAction SilentlyContinue
