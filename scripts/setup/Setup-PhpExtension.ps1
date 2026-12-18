<#
.SYNOPSIS
    Setup-PhpExtension.ps1 - Pone en un PHP del kit una extension que no viene con el (Phalcon, redis...), o activa una que viene apagada.
.DESCRIPTION
    Una extension que no viene con PHP (phalcon, redis, apcu...) la compila
    para Windows el propio equipo de PHP, una por linea de PHP y por
    compilador. Esto busca la que encaja con TU PHP (su linea, su compilador,
    NTS y 64 bits): por defecto la version estable mas nueva que la tenga; con
    -Version, esa. La baja de downloads.php.net, la deja en ext\ y la activa en
    su php.ini.

    Ese servidor no publica el SHA-256 de lo que sirve, asi que se comprueba lo
    que se puede: que el zip esta entero, que la DLL es de 64 bits y esta hecha
    para esa linea de PHP, y que PHP la carga. Si no la carga, todo vuelve a
    como estaba. Lo que se baja se apunta (version y SHA-256) junto a ese PHP,
    y se conserva al actualizarlo.

    Una que ya viene con PHP pero apagada (pdo_pgsql, gd...) solo se activa.

    Cada extension es de una linea de PHP: con varias instaladas, va a la mas
    reciente salvo que digas otra con -PhpVersion, o un proyecto con -Path (el
    PHP de ese proyecto).

    Con -Path y -Version, esa version queda fijada para el proyecto: hay
    librerias que solo funcionan con una (Phalcon 5.9.3 y no la mas nueva). La
    83 la vigila (otra en su PHP es un problema) y la pone con -Arreglar; y aqui,
    -Path sin -Version pone la fijada (en otro equipo, por ejemplo).
.PARAMETER Nombre
    La extension, como la llama PECL y el php.ini: phalcon, redis, pdo_pgsql...
.PARAMETER Version
    La version de la extension (p. ej. 5.9.3). Por defecto, la estable mas
    nueva que haya para tu PHP (o la fijada para el proyecto de -Path).
.PARAMETER PhpVersion
    En que PHP del kit (su linea, p. ej. 8.3). Por defecto, el mas reciente (o
    el del proyecto de -Path).
.PARAMETER Path
    La carpeta de un proyecto: su PHP; con -Version, la fija para el.
.PARAMETER Soltar
    Con -Path: deja de fijar la version de -Nombre para ese proyecto (no toca
    el PHP).
.PARAMETER Quitar
    La apaga en el php.ini; si la puso el kit, borra tambien su DLL.
.PARAMETER Force
    Vuelve a bajarla aunque su DLL ya este.
.PARAMETER Lista
    Las extensiones que puso el kit en cada PHP, con su version; con -Path,
    tambien las fijadas para ese proyecto.
.EXAMPLE
    .\Setup-PhpExtension.ps1 phalcon
.EXAMPLE
    .\Setup-PhpExtension.ps1 -Nombre phalcon -Version 5.9.3 -PhpVersion 8.3
.EXAMPLE
    .\Setup-PhpExtension.ps1 -Nombre phalcon -Version 5.9.3 -Path C:\proyectos\mi-api
.EXAMPLE
    .\Setup-PhpExtension.ps1 pdo_pgsql
.EXAMPLE
    .\Setup-PhpExtension.ps1 -Lista
#>
#Requires -Version 5.1

param(
    [Parameter(Position = 0)][string]$Nombre,

    [string]$Version,

    [string]$PhpVersion,

    [string]$Path,

    [switch]$Soltar,

    [switch]$Quitar,

    [switch]$Force,

    [switch]$Lista
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-KitTitulo -Registro "Extensiones de PHP"

# Un proyecto: su PHP, y lo fijado para el.
$carpeta = $null
if (-not [string]::IsNullOrWhiteSpace($Path)) { $carpeta = Resolve-PhpProyecto -Path $Path; if (-not $carpeta) { exit 1 } }
if ($Soltar) {
    if (-not $carpeta -or [string]::IsNullOrWhiteSpace($Nombre)) { Write-Log "Para soltarla:  -Nombre <extension> -Path <proyecto> -Soltar" "ERROR"; exit 1 }
    $n = $Nombre.Trim().ToLowerInvariant()
    if (-not (Get-PhpExtensionesFijadas -Proyecto $carpeta).Contains($n)) { Write-Log "$n no estaba fijada para $(Split-Path -Leaf $carpeta): nada que soltar." "SUCCESS"; exit 0 }
    Set-PhpExtensionFijada -Proyecto $carpeta -Nombre $n -Quitar
    Write-Log "$n ya no esta fijada para $(Split-Path -Leaf $carpeta) (su PHP no se toca)." "SUCCESS"
    exit 0
}

if ($Lista) {
    if ($carpeta) {
        $f = Get-PhpExtensionesFijadas -Proyecto $carpeta
        if ($f.Count) { Write-Log "Fijadas para $(Split-Path -Leaf $carpeta): $((@($f.Keys) | ForEach-Object { "$_ $($f[$_])" }) -join ', ')" "SUCCESS" }
        else { Write-Log "Ninguna fijada para $(Split-Path -Leaf $carpeta)." }
    }
    $phps = @(Get-InstalledPhp | Sort-Object { [version]($_.Name -replace '^php-', '') } -Descending)
    if ($PhpVersion) { $phps = @($phps | Where-Object { $_.Name -eq "php-$($PhpVersion.Trim())" }) }
    if (-not $phps.Count) { Write-Log "No hay PHP$(if ($PhpVersion) { " $PhpVersion" }) instalado." "WARN"; exit 0 }
    foreach ($p in $phps) {
        $ext = @(Get-PhpExtensionesKit -PhpPath $p.FullName)
        $v = Get-PhpFullVersion -Php $p
        if ($ext.Count) { Write-Log ("PHP {0}: {1}" -f $v, (($ext | ForEach-Object { "$($_.Nombre) $($_.Version)" }) -join ', ')) "SUCCESS" }
        else { Write-Log "PHP $($v): ninguna puesta por el kit" }
    }
    exit 0
}

if ([string]::IsNullOrWhiteSpace($Nombre)) {
    Write-Log "Di que extension:  .\bin\setup\Setup-PhpExtension.bat phalcon   (o -Lista, para ver las que puso el kit)" "ERROR"
    exit 1
}
$Nombre = $Nombre.Trim().ToLowerInvariant()
# Con -Path y sin -Version, la fijada para ese proyecto (si la hay).
$fijada = if ($carpeta) { (Get-PhpExtensionesFijadas -Proyecto $carpeta)[$Nombre] } else { $null }
if (-not $Version -and $fijada -and -not $Quitar) { $Version = $fijada; Write-Log "$Nombre $fijada, la fijada para $(Split-Path -Leaf $carpeta)." }

$sel = Select-KitPhp -Version $PhpVersion -Proyecto $carpeta
if (-not (Write-KitPhpSeleccion -Seleccion $sel)) { exit 1 }
$php = $sel.Php
$linea = $php.Name -replace '^php-', ''
Write-Log "PHP $($sel.Version) ($($php.FullName))"
if (@($sel.Todos).Count -gt 1 -and -not $PhpVersion -and -not $carpeta) {
    Write-Log "  Es el mas reciente de los $(@($sel.Todos).Count) instalados; para otro:  -PhpVersion <x.y>"
}

if ($Quitar) {
    $q = Uninstall-PhpExtension -PhpPath $php.FullName -Nombre $Nombre
    switch ($q.Accion) {
        'quitada' { Write-Log "$Nombre quitada de PHP $($sel.Version): apagada en su php.ini y su DLL borrada." "SUCCESS" }
        'apagada' { Write-Log "$Nombre apagada en el php.ini de PHP $($sel.Version) (viene con PHP: su DLL se queda)." "SUCCESS" }
        'la-necesitan' {
            Write-Log "$Nombre no se quita: sin ella no cargaria $(@($q.LaNecesitan) -join ', ') (la necesita cargada antes). Quita antes esa." "ERROR"
            exit 1
        }
        default   { Write-Log "$Nombre no estaba activa en PHP $($sel.Version): nada que quitar." "SUCCESS" }
    }
    exit 0
}

# Esa version, si ya la carga este PHP, no se vuelve a bajar (salvo -Force).
$r = $null
if ($Version -and -not $Force) {
    $ya = Test-PhpExtensionCarga -PhpPath $php.FullName -Nombre $Nombre
    if ($ya.Cargada -and "$($ya.Version)" -eq $Version) { $r = [PSCustomObject]@{ Ok = $true; Accion = 'ya-estaba'; Version = $Version; Error = $null; Aviso = $null; Tambien = $null } }
}
if (-not $r) { $r = Install-PhpExtension -PhpPath $php.FullName -Nombre $Nombre -Version $Version -Force:$Force }
# Lo que hay que saber (el ODBC Driver de SQL Server), se haya puesto o no.
if ($r.Aviso) { Write-Log $r.Aviso "WARN" }
if (-not $r.Ok) { Write-Log $r.Error "ERROR"; exit 1 }
$v = if ($r.Version) { " $($r.Version)" } else { '' }
switch ($r.Accion) {
    'instalada' {
        Write-Log "$Nombre$v instalada y activa en PHP $($sel.Version)." "SUCCESS"
        Write-Log "  downloads.php.net no publica su SHA-256: se comprobo que el zip esta entero, que la DLL es de 64 bits para PHP $linea y que PHP la carga."
    }
    'activada' { Write-Log "$Nombre$v activada en el php.ini de PHP $($sel.Version) (su DLL ya estaba)." "SUCCESS" }
    default    { Write-Log "$Nombre$v ya estaba activa en PHP $($sel.Version)." "SUCCESS" }
}
# Phalcon 4 necesita psr cargada antes: se puso tambien, y va delante en el php.ini.
if ($r.Tambien) { Write-Log "  Tambien $($r.Tambien): $Nombre la necesita cargada antes, y va delante en el php.ini." "SUCCESS" }
# Con -Path y una version: queda fijada para el proyecto (la 83 la vigila).
if ($carpeta -and $Version) {
    Set-PhpExtensionFijada -Proyecto $carpeta -Nombre $Nombre -Version $Version
    Write-Log "  $Nombre $Version fijada para $(Split-Path -Leaf $carpeta): la 83 avisa si su PHP tiene otra, y la pone con -Arreglar. Para soltarla:  -Path <proyecto> -Nombre $Nombre -Soltar" "SUCCESS"
}
Write-Log "  Es de la linea $linea de PHP: para otra, repitelo con  -PhpVersion <x.y>"
exit 0
