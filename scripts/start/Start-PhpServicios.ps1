<#
.SYNOPSIS
    Start-PhpServicios.ps1 - Levanta a la vez los servicios PHP de un sistema (varias APIs que usa un mismo frontal), cada uno en su ventana y su puerto.
.DESCRIPTION
    Un sistema hecho de varios proyectos PHP (cuatro APIs, cada una con su
    puerto) se levantaba de uno en uno con la 84, una ventana cada vez. Aqui se
    apunta una vez cada proyecto con su puerto (-Agregar) y despues se levantan
    todos de golpe: cada uno en su ventana, con el servidor de siempre
    (Start-PhpServer), asi que cada uno usa su PHP (el fijado con la 96, o el
    que pide su composer.json), sus variables de entorno (97) y su .htaccess.

    Antes de abrir nada dice, de cada uno, con que PHP ira (de la interfaz no:
    son archivos estaticos) y si su puerto ya esta ocupado (ya levantado: no se
    abre otra vez). -Parar los cierra: solo los "php -S" del kit en esos
    puertos, y su ventana.

    La lista se guarda en el kit (%LOCALAPPDATA%\CriisDevKit\php-servicios.txt),
    no en los proyectos. Puede haber varios sistemas (-Sistema); si solo hay uno,
    no hace falta decirlo.
.PARAMETER Sistema
    El sistema (un nombre: letras, numeros, espacios, . _ -). Por defecto, el
    unico que haya; al agregar el primero, 'principal'.
.PARAMETER Agregar
    Apunta -Path como servicio, en -Puerto.
.PARAMETER Path
    La carpeta del proyecto (con -Agregar o -Quitar). Con -Reiniciar vale
    tambien su numero en la lista, su puerto o el nombre de su carpeta (o un
    trozo que solo lleve uno).
.PARAMETER Puerto
    Su puerto (con -Agregar). El que use en produccion, si se sabe: asi el
    frontal no cambia.
.PARAMETER Quitar
    Quita -Path de la lista.
.PARAMETER Lista
    Los sistemas y sus servicios: carpeta, puerto, PHP (la interfaz, "archivos
    estaticos") y si ya estan en marcha.
.PARAMETER Estado
    El estado del sistema, todo junto y por servicio: su PHP y por que ese, si
    esta levantado (y si es el kit u otro programa), si su vendor coincide con
    su composer.lock, si sus repositorios privados responden (como la 98 -Probar:
    va a la red), si le faltan conexiones en su config.json, si tiene codigo
    adaptado por el kit y, de la interfaz, a donde llama. No cambia nada.
.PARAMETER Parar
    Cierra los servicios del sistema que esten levantados.
.PARAMETER Reiniciar
    Para uno solo (el de -Path; sin -Path, lo pregunta con la lista) y lo
    vuelve a levantar, sin tocar los demas ni abrir otra vez el navegador. Es
    para lo que el servidor lee al arrancar: las variables de la 97, el
    .htaccess, su PHP y su php.ini. El codigo, el config.json y los archivos
    nuevos no lo necesitan: se leen en cada peticion.
.PARAMETER Interfaz
    Con -Agregar: -Path es la web del sistema (la interfaz, unos archivos que se
    sirven tal cual y que llaman a las APIs). Al levantarlos, el kit busca en
    ella las direcciones de las APIs que tienes en este equipo (por su puerto) y
    ensena el cambio a 127.0.0.1 de cada una, para que llame a las tuyas y no a
    las de su servidor; lo demas sigue yendo alli. Pregunta, guarda una copia y
    se deshace con -Desapuntar. Se abre en el navegador.
.PARAMETER Apuntar
    Hace ese cambio sin preguntar.
.PARAMETER Desapuntar
    Deja la interfaz como estaba (lo que cambiaste despues a mano no se pisa).
.PARAMETER CambiarServidor
    Al levantarlos, vuelve a preguntar a que servidor van las APIs de la
    interfaz que no estan en este equipo (la primera vez se pregunta sola; la
    respuesta se recuerda).
.EXAMPLE
    .\Start-PhpServicios.ps1 -Agregar -Path C:\proyectos\api-uno -Puerto 8081
.EXAMPLE
    .\Start-PhpServicios.ps1 -Agregar -Path C:\proyectos\web\dist -Puerto 8000 -Interfaz
.EXAMPLE
    .\Start-PhpServicios.ps1
.EXAMPLE
    .\Start-PhpServicios.ps1 -Lista
.EXAMPLE
    .\Start-PhpServicios.ps1 -Estado
.EXAMPLE
    .\Start-PhpServicios.ps1 -Parar
.EXAMPLE
    .\Start-PhpServicios.ps1 -Reiniciar -Path api-uno
#>
#Requires -Version 5.1

param(
    [string]$Sistema,

    [switch]$Agregar,

    [string]$Path,

    [int]$Puerto,

    [switch]$Quitar,

    [switch]$Lista,

    [switch]$Estado,

    [switch]$Parar,

    [switch]$Reiniciar,

    [switch]$Interfaz,

    [switch]$Apuntar,

    [switch]$Desapuntar,

    [switch]$CambiarServidor
)

$ErrorActionPreference = "Stop"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-KitTitulo "Servicios de un sistema (varios php -S a la vez)"
Write-Host ""

$sistemas = @(Get-PhpServicios | ForEach-Object { $_.Sistema } | Select-Object -Unique)
$nombre = "$Sistema".Trim()

if ($Agregar -or $Quitar) {
    $carpeta = Resolve-PhpProyecto -Path $Path; if (-not $carpeta) { exit 1 }
    if ($Quitar) {
        if (-not @(Get-PhpServicios | Where-Object { $_.Proyecto.TrimEnd('\') -eq $carpeta.TrimEnd('\') }).Count) { Write-Log "No estaba en ningun sistema: nada que quitar." "SUCCESS"; exit 0 }
        Set-PhpServicio -Proyecto $carpeta -Quitar
        Write-Log "Quitado: $carpeta" "SUCCESS"
        exit 0
    }
    if (-not $Puerto) { Write-Log "Falta su puerto:  -Agregar -Path <carpeta> -Puerto <numero>" "ERROR"; exit 1 }
    $cual = Resolve-PhpSistema -Nombre $nombre -Sistemas $sistemas -AlAgregar
    if ($cual.Error) { Write-Log $cual.Error "ERROR"; exit 1 }
    $nombre = $cual.Nombre
    try { Set-PhpServicio -Proyecto $carpeta -Puerto $Puerto -Sistema $nombre -Interfaz:$Interfaz }
    catch { Write-Log $_.Exception.Message "ERROR"; exit 1 }
    Write-Log "Agregado a '$nombre'$(if ($Interfaz) { ' como su interfaz (la web que llama a las APIs)' }): $carpeta, en el puerto $Puerto." "SUCCESS"
    if ($Interfaz) { Write-Log "  Al levantarlos, el kit te ensena que direcciones de la interfaz cambiar para que llame a tus APIs de este equipo." }
    Write-Log "  Para levantarlos todos:  .\bin\start\Start-PhpServicios.bat"
    exit 0
}

if (-not $sistemas.Count) {
    Write-Log "Todavia no hay servicios apuntados. Agrega cada uno con su puerto:" "WARN"
    Write-Log "  .\bin\start\Start-PhpServicios.bat -Agregar -Path <carpeta> -Puerto <numero>"
    exit $(if ($Lista -or $Estado) { 0 } else { 1 })
}

function Write-PhpServiciosPlan {
    <# El plan de un sistema (Get-PhpServiciosPlan), una linea por servicio. #>
    param([string]$De, [object[]]$Servicios)
    Write-Host "Sistema '$De':" -ForegroundColor Yellow
    foreach ($e in $Servicios) {
        $l = Format-PhpServicioLinea -Servicio $e
        Write-Host $l.Texto -ForegroundColor $l.Color
    }
}

if ($Lista) {
    foreach ($s in $(if ($nombre) { @($nombre) } else { $sistemas })) {
        Write-PhpServiciosPlan -De $s -Servicios @(Get-PhpServiciosPlan -Sistema $s)
        Write-Host ""
    }
    exit 0
}

# Todo lo de cada servicio junto (estaba repartido entre la 82, 83, 97, 98 y 99).
if ($Estado) {
    foreach ($s in $(if ($nombre) { @($nombre) } else { $sistemas })) {
        $servicios = @(Get-PhpSistemaEstado -Sistema $s)
        if (-not $servicios.Count) { Write-Log "No hay ningun servicio en '$s'. Los que hay: $($sistemas -join ', ')" "ERROR"; exit 1 }
        Write-Host "Sistema '$s':" -ForegroundColor Yellow
        foreach ($l in @(Format-PhpSistemaEstado -Servicios $servicios)) { Write-Host $l.Texto -ForegroundColor $l.Color }
        Write-Host ""
    }
    exit 0
}

$cual = Resolve-PhpSistema -Nombre $nombre -Sistemas $sistemas
if ($cual.Error) { Write-Log $cual.Error "ERROR"; exit 1 }
$nombre = $cual.Nombre
$plan =@(Get-PhpServiciosPlan -Sistema $nombre)
if (-not $plan.Count) { Write-Log "No hay ningun servicio en '$nombre'. Los que hay: $($sistemas -join ', ')" "ERROR"; exit 1 }

# Uno solo: se para (si lo levanto el kit) y se vuelve a levantar, sin tocar los
# demas. Bajarlos todos para eso era lo lento: cada uno abre su ventana y se
# espera a que responda.
if ($Reiniciar) {
    $elegido = "$Path".Trim()
    if (-not $elegido) {
        Write-Host "Sistema '$nombre':" -ForegroundColor Yellow
        $numero = 0
        foreach ($e in $plan) { $numero++; $l = Format-PhpServicioLinea -Servicio $e; Write-Host ("{0,3}{1}" -f $numero, $l.Texto) -ForegroundColor $l.Color }
        Write-Host ""
        $elegido = Read-KitTexto 'Cual reiniciar (su numero, su puerto o el nombre de su carpeta)'
    }
    $cualUno = Resolve-PhpServicioElegido -Plan $plan -Texto $elegido
    if ($cualUno.Error) { Write-Log $cualUno.Error "ERROR"; exit 1 }
    $e = $cualUno.Servicio
    $quien = "http://127.0.0.1:$($e.Puerto)  ($(Split-Path -Leaf $e.Proyecto))"
    if ($e.Estado -eq 'no-existe') { Write-Log "No se puede levantar ${quien}: su carpeta ya no existe (quitalo con la 99 y q)." "ERROR"; exit 1 }
    if ($e.Estado -eq 'sin-php') { Write-Log "No se puede levantar ${quien}: $($e.Error)." "ERROR"; exit 1 }
    $procesos = @(Get-PhpProcesos)
    $enMarcha = Get-PhpServidoresParaParar -Procesos $procesos -Puertos @([int]$e.Puerto)
    if (-not @($enMarcha.Php).Count -and $e.Estado -eq 'ocupado') { Write-Log "El puerto de $quien lo usa otro programa (no un php -S del kit): no se toca, y ahi no se puede levantar." "ERROR"; exit 1 }
    # Su php y su ventana; y la ventana de antes aunque su php ya no este (parado
    # con Ctrl+C, se queda abierta): si no, quedaria una de mas.
    foreach ($proceso in @($enMarcha.Php) + @($enMarcha.Ventanas) + @(Get-PhpVentanasDelPuerto -Procesos $procesos -Puerto ([int]$e.Puerto))) {
        Stop-Process -Id $proceso.ProcessId -Force -ErrorAction SilentlyContinue
    }
    if (@($enMarcha.Php).Count) {
        # Hasta que suelte el puerto (en un momento; 5 s como mucho).
        for ($espera = 0; $espera -lt 25 -and (Test-PuertoOcupado -Puerto ([int]$e.Puerto)); $espera++) { Start-Sleep -Milliseconds 200 }
        Write-Log "Parado: $quien" "SUCCESS"
    }
    # Sin abrir otra vez el navegador: la interfaz ya estaba abierta.
    $argumentos = @(Get-PhpServicioArgumentos -Servicio $e -Servidor (Join-Path $PSScriptRoot 'Start-PhpServer.ps1'))
    if ($argumentos -notcontains '-SinNavegador') { $argumentos += '-SinNavegador' }
    Start-Process -FilePath 'powershell.exe' -ArgumentList $argumentos | Out-Null
    Write-Log "Abierto en su ventana: $quien"
    if (@(Wait-PhpServicios -Puertos @([int]$e.Puerto) | Where-Object { $_.Responde }).Count) { Write-Log "Responde: $quien" "SUCCESS"; exit 0 }
    Write-Log "NO responde: $quien. Mira su ventana: se queda abierta con el porque." "ERROR"
    exit 1
}

if ($Parar) {
    # (No $parar: en PowerShell es el parametro -Parar.)
    $enMarcha = Get-PhpServidoresParaParar -Procesos (Get-PhpProcesos) -Puertos @($plan | ForEach-Object { $_.Puerto })
    if (-not @($enMarcha.Php).Count) { Write-Log "Ninguno de '$nombre' estaba levantado por el kit." "SUCCESS"; exit 0 }
    foreach ($p in @($enMarcha.Php) + @($enMarcha.Ventanas)) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
    foreach ($p in @($enMarcha.Php)) {
        $puertoDe = [regex]::Match("$($p.CommandLine)", ':(\d+)').Groups[1].Value
        Write-Log "Parado el de :$puertoDe$(@($plan | Where-Object { "$($_.Puerto)" -eq $puertoDe } | ForEach-Object { " ($($_.Proyecto))" })[0])" "SUCCESS"
    }
    exit 0
}

# La interfaz (la web del sistema): dejarla como estaba.
$interfaces = @($plan | Where-Object { $_.Interfaz -and $_.Estado -ne 'no-existe' })
if ($Desapuntar) {
    if (-not $interfaces.Count) { Write-Log "'$nombre' no tiene interfaz (se apunta con  -Agregar -Path <carpeta> -Puerto <numero> -Interfaz)." "WARN"; exit 0 }
    foreach ($i in $interfaces) {
        # Todas las veces que se cambio (127.0.0.1, otro servidor), de la ultima a la primera.
        $hechos = @(Restore-PhpAdaptacionTodas -Carpeta $i.Proyecto)
        foreach ($d in $hechos) {
            foreach ($a in @($d.Restaurados)) { Write-Host "  como estaba: $a" -ForegroundColor Green }
            foreach ($a in @($d.CambiadosDespues)) { Write-Host "  NO tocado, lo cambiaste despues: $a  (su copia: $($d.Copia))" -ForegroundColor Yellow }
        }
        if (-not $hechos.Count) { Write-Log "La interfaz ($($i.Proyecto)) no tenia nada cambiado por el kit." "SUCCESS" }
        else { Write-Log "La interfaz vuelve a llamar a las APIs de su servidor." "SUCCESS" }
    }
    exit 0
}

# Levantarlos: cada uno en su ventana, con la 84 (Start-PhpServer). -NoExit: si
# uno no arranca, su ventana se queda abierta con el porque.
Write-PhpServiciosPlan -De $nombre -Servicios $plan
Write-Host ""

# Sus conexiones a base de datos (su config.json), y lo demas que lee su codigo:
# si les falta algo, se dice antes, y no al primer error de la API.
foreach ($aviso in @(Get-PhpServiciosAvisosConexiones -Plan $plan)) { Write-Host "  $($aviso.Texto)" -ForegroundColor $(if ($aviso.Grave) { 'Red' } else { 'Yellow' }) }

# Que la interfaz llame a las APIs de este equipo (las de este sistema, por su
# puerto) y no a las de su servidor; las demas siguen yendo alli. Se ensena cada
# cambio y se pregunta (con -Apuntar, no); copia y deshacer, como la 83.
$locales = Get-PhpServiciosLocales -Plan $plan
foreach ($i in $interfaces) {
    # Las APIs que no estan en este equipo: a que servidor van. Se pregunta la
    # primera vez (o con -CambiarServidor) y se recuerda; Intro = el que trae.
    # La interfaz se lee una vez: de ahi salen sus servidores y lo que cambia.
    $direcciones = @(Get-PhpInterfazDirecciones -Carpeta $i.Proyecto)
    $servidoresNuevos = Resolve-PhpInterfazServidores -Interfaz $i.Proyecto -Puertos @($locales.Keys) -CambiarServidor:$CambiarServidor -Apuntar:$Apuntar -Direcciones $direcciones
    $cambios = @(Get-PhpInterfazCambios -Carpeta $i.Proyecto -Servicios $locales -Servidores $servidoresNuevos -Direcciones $direcciones)
    if (-not $cambios.Count) {
        $pend = Get-PhpAdaptacionPendiente -Carpeta $i.Proyecto
        if ($pend) { Write-Host "La interfaz llama a tus APIs de este equipo (lo cambio el kit el $($pend.Fecha.ToString('dd/MM/yyyy HH:mm'))): no lo subas. Para dejarla como estaba: la 99 y d." -ForegroundColor DarkGray; Write-Host "" }
        continue
    }
    Write-Host "La interfaz ($(Split-Path -Leaf $i.Proyecto)) llama a su servidor. Para que llame a tus APIs de este equipo, solo en tu copia (no lo subas):" -ForegroundColor Yellow
    Write-PhpCambios -Cambios $cambios
    if ($Apuntar -or (Read-KitSiNo "  Cambiar $(if ($cambios.Count -eq 1) { 'esa' } else { "esas $($cambios.Count)" })? Se guarda una copia para deshacerlo [s/N]")) {
        $res = Invoke-PhpAdaptacion -Carpeta $i.Proyecto -Cambios $cambios
        foreach ($a in @($res.NoTocados)) { Write-Host "  NO tocado (cambio mientras tanto): $a" -ForegroundColor Yellow }
        if ($res.Copia) { Write-Log "La interfaz ya llama a tus APIs de este equipo. Para dejarla como estaba:  .\bin\start\Start-PhpServicios.bat -Desapuntar   (en el menu, la 99 y d)" "SUCCESS" }
    }
    else { Write-Host "  Sin cambiar: la interfaz seguira llamando a las APIs de su servidor." -ForegroundColor Gray }
    Write-Host ""
}

$servidor = Join-Path $PSScriptRoot 'Start-PhpServer.ps1'
$abiertos = @(); $mal = 0
foreach ($e in $plan) {
    if ($e.Estado -eq 'listo') {
        # La interfaz se abre en el navegador; las APIs, no.
        Start-Process -FilePath 'powershell.exe' -ArgumentList (Get-PhpServicioArgumentos -Servicio $e -Servidor $servidor) | Out-Null
        Write-Log "Abierto en su ventana: http://127.0.0.1:$($e.Puerto)  ($(Split-Path -Leaf $e.Proyecto))"
        $abiertos += $e
    }
    elseif ($e.Estado -ne 'ocupado') { $mal++ }
}
# Que respondan de verdad: abrir la ventana no es que arranque.
if ($abiertos.Count) {
    Write-Host ""
    Write-Host "Esperando a que respondan..." -ForegroundColor Gray
    $respuestas = @(Wait-PhpServicios -Puertos @($abiertos | ForEach-Object { [int]$_.Puerto }))
    foreach ($e in $abiertos) {
        if (@($respuestas | Where-Object { $_.Puerto -eq [int]$e.Puerto -and $_.Responde }).Count) { Write-Log "Responde: http://127.0.0.1:$($e.Puerto)  ($(Split-Path -Leaf $e.Proyecto))" "SUCCESS" }
        else { $mal++; Write-Log "NO responde: http://127.0.0.1:$($e.Puerto)  ($(Split-Path -Leaf $e.Proyecto)). Mira su ventana: se queda abierta con el porque." "ERROR" }
    }
}
Write-Host ""
if (-not $abiertos.Count -and -not $mal) { Write-Log "Ya estaban todos levantados." "SUCCESS" }
else { Write-Log "Cada uno se para con Ctrl+C en su ventana; todos a la vez:  .\bin\start\Start-PhpServicios.bat -Parar" }
exit $(if ($mal) { 1 } else { 0 })
