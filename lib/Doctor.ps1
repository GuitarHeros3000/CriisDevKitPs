#Requires -Version 5.1
<#
    Las comprobaciones de Doctor-Env, y su salida: pantalla, informe y JSON

    NO lo carga Common.ps1. Solo lo usan Doctor-Env.ps1 y sus pruebas, y no
    tiene sentido que cada comando del kit pague casi tres mil lineas que no
    va a llamar. Se carga por dot-source, igual que Common.ps1, y por lo
    mismo: los bloques de reparacion de Add-Fix necesitan ver las funciones
    de la libreria, y en un ambito de modulo no las verian.

    Estaba todo dentro de Doctor-Env.ps1, que al final ejecuta su
    diagnostico y sale con exit. Para probar una funcion habia que sacarla
    del script con el analizador de sintaxis; ahora basta con cargar esto.

    Las variables de estado ($script:Problems, $script:Fixes...) nacen al
    cargarlo (en lib\doctor\Base.ps1). Con dot-source, $script: es el script
    que lo carga, asi que Doctor-Env y las funciones comparten las mismas.

    Esta partido por temas en lib\doctor\ (era un solo archivo de 2650 lineas y
    45 funciones), como lib\Php.ps1 y lib\Android.ps1: este solo los carga, y
    quien lo usa sigue cargando lib\Doctor.ps1 y nada mas. Base va la primera:
    tiene el estado y las carpetas que las demas leen.
#>

foreach ($parteDoctor in @(
    'Base.ps1',        # el estado, -Fix y como se escribe cada comprobacion
    'Sondas.ps1',      # lanzar programas para leer su version
    'Red.ps1',         # la red, el proxy y la CA de la empresa
    'Runtimes.ps1',    # Angular, Python, Java, Node, Git, Maven, Gradle, .NET
    'AndroidPhp.ps1',  # Android y PHP
    'Editor.ps1',      # VS Code y depurar
    'Instalado.ps1',   # firmas, lock, apps portables y Visual C++
    'Entorno.ps1',     # el equipo, el PATH, lo guardado y el propio kit
    'Informe.ps1'      # el informe para un ticket y el JSON
)) {
    $rutaDoctor = Join-Path $PSScriptRoot "doctor\$parteDoctor"
    if (-not (Test-Path -LiteralPath $rutaDoctor)) {
        throw "Falta lib\doctor\$parteDoctor. La instalacion del kit esta incompleta."
    }
    . $rutaDoctor
}
Remove-Variable parteDoctor, rutaDoctor -ErrorAction SilentlyContinue
