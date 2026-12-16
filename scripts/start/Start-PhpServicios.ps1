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
.EXAMPLE
    .\Start-PhpServicios.ps1 -Agregar -Path C:\proyectos\api-uno -Puerto 8081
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

    [switch]$Parar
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
    try { Set-PhpServicio -Proyecto $carpeta -Puerto $Puerto -Sistema $nombre }
    catch { Write-Log $_.Exception.Message "ERROR"; exit 1 }
    Write-Log "Agregado a '$nombre': $carpeta, en el puerto $Puerto." "SUCCESS"
    Write-Log "  Para levantarlos todos:  .\bin\start\Start-PhpServicios.bat"
    exit 0
}

if (-not $sistemas.Count) {
    Write-Log "Todavia no hay servicios apuntados. Agrega cada uno con su puerto:" "WARN"
    Write-Log "  .\bin\start\Start-PhpServicios.bat -Agregar -Path <carpeta> -Puerto <numero>"
    exit $(if ($Lista) { 0 } else { 1 })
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
        Write-Host ("  :{0,-6} {1}  ({2})" -f $e.Puerto, $e.Proyecto, $estado) -ForegroundColor $color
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

# Levantarlos: cada uno en su ventana, con la 84 (Start-PhpServer). -NoExit: si
# uno no arranca, su ventana se queda abierta con el porque.
Write-PhpServiciosPlan -De $nombre -Servicios $plan
Write-Host ""
$servidor = Join-Path $PSScriptRoot 'Start-PhpServer.ps1'
$levantados = 0; $mal = 0
foreach ($e in $plan) {
    if ($e.Estado -eq 'listo') {
        Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-NoExit', '-ExecutionPolicy', 'Bypass', '-File', "`"$servidor`"", '-Path', "`"$($e.Proyecto)`"", '-Puerto', "$($e.Puerto)", '-SinNavegador') | Out-Null
        Write-Log "Levantado en su ventana: http://127.0.0.1:$($e.Puerto)  ($(Split-Path -Leaf $e.Proyecto))" "SUCCESS"
        $levantados++
    }
    elseif ($e.Estado -ne 'ocupado') { $mal++ }
}
Write-Host ""
if (-not $levantados -and -not $mal) { Write-Log "Ya estaban todos levantados." "SUCCESS" }
else { Write-Log "Cada uno se para con Ctrl+C en su ventana; todos a la vez:  .\bin\start\Start-PhpServicios.bat -Parar" }
exit $(if ($mal) { 1 } else { 0 })
