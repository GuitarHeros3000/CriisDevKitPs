#Requires -Version 5.1
<#
    Menu: lo que preguntan las opciones de Android (el proyecto y su variante,
    los ajustes, la Wi-Fi, los permisos, la app, un telefono virtual) y si hay
    un telefono abierto. Con adb, siempre sin el aviso del cortafuegos
    (Invoke-AdbSinMdns).

    Parte de lib\Menu.ps1, que es quien la carga (ver alli el orden).
#>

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
