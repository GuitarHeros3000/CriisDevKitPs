#Requires -Version 5.1
<#
    Catalogo de runtimes, y lo que se apoya en el: encontrar los comandos del
    kit, las rutas de cada runtime y lo que hay instalado, el bundle para
    llevar el entorno a otra maquina, devenv.json y su lock, Python
    (python-build-standalone), las versiones de Java y Angular y leer de la red.

    Parte de lib\Common.ps1, que es quien carga este archivo. No se toma
    por separado: los scripts siguen haciendo un unico dot-source de
    Common.ps1 y no se enteran de esta division.

    Esta partido por temas en lib\catalog\ (era un solo archivo de 1400 lineas
    y 40 funciones), como lib\Doctor.ps1, lib\Php.ps1 y lib\Android.ps1: este
    solo los carga. Base va la primera: el catalogo, del que tiran las demas.
#>

foreach ($parteCatalogo in @(
    'Base.ps1',       # los runtimes, sus rutas y lo instalado
    'Comandos.ps1',   # encontrar los comandos del kit
    'Llevar.ps1',     # lo que va en el bundle (Export-Env e Import-Env)
    'DevEnv.ps1',     # devenv.json y su lock
    'Python.ps1',     # python-build-standalone
    'Versiones.ps1',  # linea o version exacta; Java y Angular
    'Red.ps1'         # leer de la red y comprobar un zip
)) {
    $rutaCatalogo = Join-Path $PSScriptRoot "catalog\$parteCatalogo"
    if (-not (Test-Path -LiteralPath $rutaCatalogo)) {
        throw "Falta lib\catalog\$parteCatalogo. La instalacion del kit esta incompleta."
    }
    . $rutaCatalogo
}
Remove-Variable parteCatalogo, rutaCatalogo -ErrorAction SilentlyContinue
