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

    Antes de abrir nada dice, de cada uno, con que PHP ira y si su puerto ya
    esta ocupado (ya levantado: no se abre otra vez). -Parar los cierra: solo
    los "php -S" del kit en esos puertos, y su ventana.

    La lista se guarda en el kit (%LOCALAPPDATA%\CriisDevKit\php-servicios.txt),
    no en los proyectos. Puede haber varios sistemas (-Sistema); si solo hay uno,
    no hace falta decirlo.
.PARAMETER Sistema
    El sistema (un nombre: letras, numeros, espacios, . _ -). Por defecto, el
    unico que haya; al agregar el primero, 'principal'.
.PARAMETER Agregar
    Apunta -Path como servicio, en -Puerto.
.PARAMETER Path
    La carpeta del proyecto (con -Agregar o -Quitar).
.PARAMETER Puerto
    Su puerto (con -Agregar). El que use en produccion, si se sabe: asi el
    frontal no cambia.
.PARAMETER Quitar
    Quita -Path de la lista.
.PARAMETER Lista
    Los sistemas y sus servicios: carpeta, puerto, PHP y si ya estan en marcha.
.PARAMETER Parar
    Cierra los servicios del sistema que esten levantados.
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
    .\Start-PhpServicios.ps1 -Parar
#>
#Requires -Version 5.1

param(
    [string]$Sistema,

    [switch]$Agregar,

    [string]$Path,

    [int]$Puerto,

    [switch]$Quitar,

    [switch]$Lista,

    [switch]$Parar,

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
    if (-not $nombre) {
        if ($sistemas.Count -gt 1) { Write-Log "Hay varios sistemas ($($sistemas -join ', ')): di en cual con  -Sistema <nombre>" "ERROR"; exit 1 }
        $nombre = if ($sistemas.Count -eq 1) { $sistemas[0] } else { 'principal' }
    }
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
    exit $(if ($Lista) { 0 } else { 1 })
}

function Read-SiNoServicios {
    <# Una pregunta de si o no; sin nadie delante (o con -NonInteractive), no. #>
    param([string]$Pregunta)
    try { return ("$(Read-Host $Pregunta)".Trim() -match '^(s|si)$') } catch { return $false }
}

function Read-TextoServicios {
    <# Lo que se escribe; sin nadie delante (o con -NonInteractive), nada. #>
    param([string]$Pregunta)
    try { return "$(Read-Host $Pregunta)".Trim() } catch { return '' }
}

function Format-PhpRecorte {
    <# De una linea (que puede ser enorme, si esta minificada), el trozo donde cambia: -Desde es donde empieza el cambio. #>
    param([string]$Linea, [int]$Desde)
    $ini = [Math]::Max(0, $Desde - 40)
    $t = $Linea.Substring($ini, [Math]::Min(110, $Linea.Length - $ini)).Trim()
    return "$(if ($ini -gt 0) { '...' })$t$(if ($ini + 110 -lt $Linea.Length) { '...' })"
}

function Write-PhpServiciosPlan {
    <# El plan de un sistema (Get-PhpServiciosPlan), una linea por servicio. #>
    param([string]$De, [object[]]$Servicios)
    Write-Host "Sistema '$De':" -ForegroundColor Yellow
    foreach ($e in $Servicios) {
        $estado = switch ($e.Estado) {
            'listo'     { "PHP $($e.Php)" }
            'ocupado'   { "PHP $($e.Php); su puerto ya esta ocupado (levantado)" }
            'no-existe' { 'su carpeta ya no existe' }
            default     { $e.Error }
        }
        $color = switch ($e.Estado) { 'listo' { 'Gray' } 'ocupado' { 'Green' } default { 'Red' } }
        Write-Host ("  :{0,-6} {1}  ({2}){3}" -f $e.Puerto, $e.Proyecto, $estado, $(if ($e.Interfaz) { '  [interfaz]' } else { '' })) -ForegroundColor $color
    }
}

if ($Lista) {
    foreach ($s in $(if ($nombre) { @($nombre) } else { $sistemas })) {
        Write-PhpServiciosPlan -De $s -Servicios @(Get-PhpServiciosPlan -Sistema $s)
        Write-Host ""
    }
    exit 0
}

if (-not $nombre) {
    if ($sistemas.Count -gt 1) { Write-Log "Hay varios sistemas ($($sistemas -join ', ')): di cual con  -Sistema <nombre>" "ERROR"; exit 1 }
    $nombre = $sistemas[0]
}
$plan = @(Get-PhpServiciosPlan -Sistema $nombre)
if (-not $plan.Count) { Write-Log "No hay ningun servicio en '$nombre'. Los que hay: $($sistemas -join ', ')" "ERROR"; exit 1 }

if ($Parar) {
    $procesos = @(Get-CimInstance Win32_Process -Filter "Name='php.exe' OR Name='powershell.exe'" | ForEach-Object {
        [PSCustomObject]@{ ProcessId = $_.ProcessId; ParentProcessId = $_.ParentProcessId; Name = $_.Name; ExecutablePath = $_.ExecutablePath; CommandLine = $_.CommandLine }
    })
    # (No $parar: en PowerShell es el parametro -Parar.)
    $enMarcha = Get-PhpServidoresParaParar -Procesos $procesos -Puertos @($plan | ForEach-Object { $_.Puerto })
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
        $vueltas = 0
        while ($vueltas -lt 20 -and ($d = Restore-PhpAdaptacion -Carpeta $i.Proyecto)) {
            $vueltas++
            foreach ($a in @($d.Restaurados)) { Write-Host "  como estaba: $a" -ForegroundColor Green }
            foreach ($a in @($d.CambiadosDespues)) { Write-Host "  NO tocado, lo cambiaste despues: $a  (su copia: $($d.Copia))" -ForegroundColor Yellow }
        }
        if (-not $vueltas) { Write-Log "La interfaz ($($i.Proyecto)) no tenia nada cambiado por el kit." "SUCCESS" }
        else { Write-Log "La interfaz vuelve a llamar a las APIs de su servidor." "SUCCESS" }
    }
    exit 0
}

# Levantarlos: cada uno en su ventana, con la 84 (Start-PhpServer). -NoExit: si
# uno no arranca, su ventana se queda abierta con el porque.
Write-PhpServiciosPlan -De $nombre -Servicios $plan
Write-Host ""

# Sus conexiones a base de datos (su config.json): si les falta algo, se dice
# antes, y no al primer error de la API.
foreach ($e in @($plan | Where-Object { -not $_.Interfaz -and $_.Estado -ne 'no-existe' })) {
    $con = Get-PhpConexionesDelProyecto -Proyecto $e.Proyecto
    $vacias = @($con.Secciones | Where-Object { @($_.Vacios).Count } | ForEach-Object { "$($_.Nombre) ($(@($_.Vacios) -join ', '))" })
    $nombreServicio = Split-Path -Leaf $e.Proyecto
    if (@($con.Faltan).Count) { Write-Host "  ${nombreServicio}: su codigo lee de su config.json $(@($con.Faltan) -join ', '), y no estan. La 97 y b." -ForegroundColor Yellow }
    if ($vacias.Count) { Write-Host "  ${nombreServicio}: conexiones sin datos en su config.json: $($vacias -join '; '). La 97 y b." -ForegroundColor Yellow }
}

# Que la interfaz llame a las APIs de este equipo (las de este sistema, por su
# puerto) y no a las de su servidor; las demas siguen yendo alli. Se ensena cada
# cambio y se pregunta (con -Apuntar, no); copia y deshacer, como la 83.
$locales = @{}
foreach ($e in @($plan | Where-Object { -not $_.Interfaz })) { $locales[[int]$e.Puerto] = Split-Path -Leaf $e.Proyecto }
foreach ($i in $interfaces) {
    # Las APIs que no estan en este equipo: a que servidor van. Se pregunta la
    # primera vez (o con -CambiarServidor) y se recuerda; Intro = el que trae.
    $guardados = Get-PhpInterfazServidoresGuardados -Interfaz $i.Proyecto
    $servidoresNuevos = @{}
    foreach ($h in @(Get-PhpInterfazServidores -Carpeta $i.Proyecto -Puertos @($locales.Keys))) {
        $dicho = $guardados[$h.Host]
        if ($dicho -and -not $CambiarServidor) { if ($dicho -ne $h.Host) { $servidoresNuevos[$h.Host] = $dicho }; continue }
        if ($Apuntar) { continue }
        $r = Read-TextoServicios "Las demas APIs de la interfaz ($($h.Direcciones) direcciones) van a $($h.Host). A que servidor? [Intro = $(if ($dicho) { $dicho } else { 'ese mismo' })]"
        if (-not $r) { $r = if ($dicho) { $dicho } else { $h.Host } }
        if (-not (Test-PhpNombreServidor $r)) { Write-Host "  '$r' no es un servidor (un nombre o una IP, sin http ni puerto): se quedan en $($h.Host)." -ForegroundColor Yellow; $r = $h.Host }
        Set-PhpInterfazServidorGuardado -Interfaz $i.Proyecto -Viejo $h.Host -Nuevo $r
        if ($r -ne $h.Host) { $servidoresNuevos[$h.Host] = $r }
    }
    $cambios = @(Get-PhpInterfazCambios -Carpeta $i.Proyecto -Servicios $locales -Servidores $servidoresNuevos)
    if (-not $cambios.Count) {
        $pend = Get-PhpAdaptacionPendiente -Carpeta $i.Proyecto
        if ($pend) { Write-Host "La interfaz llama a tus APIs de este equipo (lo cambio el kit el $($pend.Fecha.ToString('dd/MM/yyyy HH:mm'))): no lo subas. Para dejarla como estaba: la 99 y d." -ForegroundColor DarkGray; Write-Host "" }
        continue
    }
    Write-Host "La interfaz ($(Split-Path -Leaf $i.Proyecto)) llama a su servidor. Para que llame a tus APIs de este equipo, solo en tu copia (no lo subas):" -ForegroundColor Yellow
    foreach ($c in $cambios) {
        $antes = ConvertTo-PhpTextoLegible -Linea $c.Antes; $despues = ConvertTo-PhpTextoLegible -Linea $c.Despues
        $k = 0; while ($k -lt $antes.Length -and $k -lt $despues.Length -and $antes[$k] -eq $despues[$k]) { $k++ }
        Write-Host "  $($c.Archivo):$($c.Linea)  ($($c.Que))" -ForegroundColor White
        Write-Host "    - $(Format-PhpRecorte -Linea $antes -Desde $k)" -ForegroundColor Red
        Write-Host "    + $(Format-PhpRecorte -Linea $despues -Desde $k)" -ForegroundColor Green
    }
    if ($Apuntar -or (Read-SiNoServicios "  Cambiar $(if ($cambios.Count -eq 1) { 'esa' } else { "esas $($cambios.Count)" })? Se guarda una copia para deshacerlo [s/N]")) {
        $res = Invoke-PhpAdaptacion -Carpeta $i.Proyecto -Cambios $cambios
        foreach ($a in @($res.NoTocados)) { Write-Host "  NO tocado (cambio mientras tanto): $a" -ForegroundColor Yellow }
        if ($res.Copia) { Write-Log "La interfaz ya llama a tus APIs de este equipo. Para dejarla como estaba:  .\bin\start\Start-PhpServicios.bat -Desapuntar   (en el menu, la 99 y d)" "SUCCESS" }
    }
    else { Write-Host "  Sin cambiar: la interfaz seguira llamando a las APIs de su servidor." -ForegroundColor Gray }
    Write-Host ""
}

$servidor = Join-Path $PSScriptRoot 'Start-PhpServer.ps1'
$levantados = 0; $mal = 0
foreach ($e in $plan) {
    if ($e.Estado -eq 'listo') {
        # La interfaz se abre en el navegador; las APIs, no.
        $argsServidor = @('-NoProfile', '-NoExit', '-ExecutionPolicy', 'Bypass', '-File', "`"$servidor`"", '-Path', "`"$($e.Proyecto)`"", '-Puerto', "$($e.Puerto)")
        if (-not $e.Interfaz) { $argsServidor += '-SinNavegador' }
        Start-Process -FilePath 'powershell.exe' -ArgumentList $argsServidor | Out-Null
        Write-Log "Levantado en su ventana: http://127.0.0.1:$($e.Puerto)  ($(Split-Path -Leaf $e.Proyecto))" "SUCCESS"
        $levantados++
    }
    elseif ($e.Estado -ne 'ocupado') { $mal++ }
}
Write-Host ""
if (-not $levantados -and -not $mal) { Write-Log "Ya estaban todos levantados." "SUCCESS" }
else { Write-Log "Cada uno se para con Ctrl+C en su ventana; todos a la vez:  .\bin\start\Start-PhpServicios.bat -Parar" }
exit $(if ($mal) { 1 } else { 0 })
