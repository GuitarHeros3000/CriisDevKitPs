#Requires -Version 5.1
<#
    El SDK de Android: leer el indice de Google e instalar sus paquetes sin
    sdkmanager, el emulador, compilar la app y todo lo que se hace con ella y
    con el telefono.

    NO lo carga Common.ps1: lo cargan los comandos de Android, Doctor y sus
    pruebas.

    Por que sin sdkmanager. Es lo que usa Android Studio, y son 148 MB de Java
    que hacen falta solo para descargar. Ademas no sabe pasar por un proxy que
    pide usuario y clave, que es justo el de la empresa. El kit ya descarga con
    proxy, reanudando y con cache; aqui solo hace falta leer el mismo indice que
    lee sdkmanager (repository2-3.xml y los de imagenes del sistema), bajar cada
    paquete contra el SHA-1 que publica Google, y dejar junto a el el
    package.xml que dejaria sdkmanager, que es por donde Gradle y el emulador
    saben que esta instalado. Comprobado contra el sdkmanager oficial: lista
    como instalado lo que pone el kit.

    Esta partido por temas en lib\android\ (era un solo archivo de 3700
    lineas). Este solo los carga, igual que Common.ps1 carga los suyos, y quien
    lo usa sigue cargando lib\Android.ps1 y nada mas. Base va la primera: tiene
    las rutas y constantes que las demas leen al cargarse. El orden de las
    demas da igual: definen funciones y sus propias constantes, sin leer las de
    otra parte al cargarse.
#>

foreach ($parteAndroid in @(
    'Base.ps1',      # rutas, versiones y constantes
    'Sdk.ps1',       # el indice de Google, los paquetes, las licencias
    'Emulador.ps1',  # el emulador y los telefonos virtuales
    'Entorno.ps1',   # el JDK, las variables, el shell
    'Apk.ps1',       # leer y firmar una APK
    'Compilar.ps1',  # Gradle: compilar, probar, sin red
    'Proyecto.ps1',  # la app del proyecto: su APK, su paquete
    'Telefono.ps1',  # elegir el telefono, adb, capturas
    'Wifi.ps1',      # un movil por Wi-Fi, sin cable (75)
    'Permisos.ps1',  # los permisos de la app (76)
    'Medir.ps1',     # medir la app: arranque, memoria, fluidez (77)
    'Registro.ps1',  # logcat
    'Ajustes.ps1',   # los ajustes de prueba (68)
    'Informe.ps1',   # el informe para un ticket (64)
    'Depurar.ps1'    # depurar en VS Code (61)
)) {
    $rutaAndroid = Join-Path $PSScriptRoot "android\$parteAndroid"
    if (-not (Test-Path -LiteralPath $rutaAndroid)) {
        throw "Falta lib\android\$parteAndroid. La instalacion del kit esta incompleta."
    }
    . $rutaAndroid
}
Remove-Variable parteAndroid, rutaAndroid -ErrorAction SilentlyContinue
