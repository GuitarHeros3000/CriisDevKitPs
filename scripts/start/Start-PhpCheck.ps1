<#
.SYNOPSIS
    Start-PhpCheck.ps1 - Revisa que el PHP del kit tenga lo que necesita un proyecto: su version y sus extensiones.
.DESCRIPTION
    Junta las extensiones que necesita el proyecto, cada una con su porque: las
    que declara su composer.json (las claves "ext-*"), las que piden sus
    dependencias (su composer.lock: mpdf pide gd...) y las que se ven en su
    codigo aunque no las declare nadie (una conexion 'pgsql:' o 'sqlsrv:', use
    Phalcon\..., la base de su .env). Las compara con las que tiene activas el
    PHP con el que trabaja el proyecto (php -m), y mira tambien que version de
    PHP aceptan el proyecto y cada dependencia.

    Solo lee, salvo con -Arreglar: entonces pone las que falten (las que vienen
    con PHP se activan; las demas, como Phalcon, se bajan: Setup-PhpExtension).
    Si tiene repositorios privados, prueba si responden (va a la red, solo a
    esos servidores): uno que no, para a Composer al instalar.
.PARAMETER Path
    La carpeta del proyecto (la que tiene composer.json). Por defecto, la actual.
.PARAMETER Version
    Revisa contra esa linea de PHP (ej: -Version 8.3). Sin ella, contra la que
    usarian los demas comandos: la mas alta instalada que encaje con el
    composer.json (o la mas reciente si no encaja ninguna).
.PARAMETER Outdated
    Ademas, lista las dependencias con version nueva (composer outdated). Esto SI
    va a la red (consulta Packagist) y necesita el proyecto con 'composer install'
    hecho; por eso no va por defecto. Solo informa, no toca nada.
.PARAMETER Audit
    Ademas, busca vulnerabilidades conocidas en las dependencias (composer audit,
    sobre el composer.lock: no hace falta vendor\). Va a la red (los avisos de
    seguridad de Packagist). Cada paquete afectado cuenta como un problema; uno
    abandonado se dice, pero no cuenta. No toca nada.
.PARAMETER Arreglar
    Pone en ese PHP las extensiones que falten: las que vienen con PHP (pdo_pgsql,
    gd...) se activan en su php.ini, y las que no (Phalcon...) se bajan, como con
    Setup-PhpExtension. Va a la red solo para las que hay que bajar.
.PARAMETER Adaptar
    Si su codigo se puede adaptar a este equipo (de Phalcon 4 a 5 con un PHP 8.x;
    de 'dblib:' a la 'sqlsrv:' comentada al lado), lo hace sin preguntar. Sin
    esto, ensena cada cambio y pregunta. Solo en tu copia: no lo subas.
.PARAMETER Deshacer
    Deja como estaba lo que adapto el kit en su codigo (lo que cambiaste despues
    a mano no se pisa).
.EXAMPLE
    .\Start-PhpCheck.ps1
.EXAMPLE
    .\Start-PhpCheck.ps1 -Path C:\proyectos\mi-api -Audit -Outdated
.EXAMPLE
    .\Start-PhpCheck.ps1 -Path C:\proyectos\mi-api -Arreglar
#>
#Requires -Version 5.1

param(
    [string]$Path,
    [string]$Version,
    [switch]$Outdated,
    [switch]$Audit,
    [switch]$Arreglar,
    [switch]$Adaptar,
    [switch]$Deshacer
)

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-Host ""
Write-KitTitulo "PHP - lo que necesita el proyecto"
Write-Host ""

function Write-PhpAdaptacionPlan {
    <# Cada cambio de Get-PhpAdaptacion (antes y despues), y lo que no sabe cambiar. #>
    param($Adaptacion, [switch]$DeCuatro, [string]$Proyecto)
    Write-Host "Se puede adaptar su codigo a este equipo, solo en tu copia (no lo subas):" -ForegroundColor Yellow
    Write-PhpCambios -Cambios @($Adaptacion.Cambios)
    foreach ($a in @($Adaptacion.Avisos)) { Write-Host "  OJO, $($a.Archivo):$($a.Linea): $($a.Que)" -ForegroundColor Yellow }
    foreach ($a in @($Adaptacion.AMano)) { Write-Host "  A mano, $($a.Archivo):$($a.Linea): $($a.Que)" -ForegroundColor Yellow }
    if ($DeCuatro) { Write-Host "  (O sin tocar el codigo: PHP 7.4 con Phalcon 4.  .\bin\env\Use-PhpVersion.bat -Path `"$Proyecto`" -Version 7.4)" -ForegroundColor DarkGray }
}

# --------------------------------------------------------------------------
# El proyecto y su composer.json
# --------------------------------------------------------------------------
$carpeta = Resolve-PhpProyecto -Path $Path; if (-not $carpeta) { exit 1 }
$composer = Join-Path $carpeta 'composer.json'
if (-not (Test-Path -LiteralPath $composer)) {
    Write-Host "No hay composer.json en:" -ForegroundColor Red
    Write-Host "  $carpeta"
    Write-Host ""
    Write-Host "Dale la carpeta del proyecto (la que tiene composer.json)." -ForegroundColor White
    Write-Host ""
    exit 1
}
Write-Host "Proyecto:" -ForegroundColor Yellow
Write-Host "  $carpeta" -ForegroundColor Gray

# Deshacer lo que adapto el kit en su codigo: no hace falta PHP para eso.
if ($Deshacer) {
    $d = Restore-PhpAdaptacion -Carpeta $carpeta
    Write-Host ""
    if (-not $d) { Write-Log "No hay nada que deshacer: el kit no ha adaptado el codigo de este proyecto (o ya se deshizo)." "SUCCESS"; Write-Host ""; exit 0 }
    foreach ($a in @($d.Restaurados)) { Write-Host "  como estaba: $a" -ForegroundColor Green }
    foreach ($a in @($d.CambiadosDespues)) { Write-Host "  NO tocado, lo cambiaste despues: $a" -ForegroundColor Yellow }
    if (@($d.CambiadosDespues).Count) { Write-Host "  Su copia de antes de adaptar esta en: $($d.Copia)" -ForegroundColor Gray }
    Write-Log "Deshecho: $(@($d.Restaurados).Count) archivo(s) como estaban." "SUCCESS"
    Write-Host ""
    exit $(if (@($d.CambiadosDespues).Count) { 1 } else { 0 })
}

$composerTxt = [IO.File]::ReadAllText($composer)
# Lo que necesita, con su porque: su composer.json, su composer.lock y su codigo.
$nec = Get-PhpProyectoNecesita -Carpeta $carpeta
if ($nec.Error) {
    Write-Host ""
    Write-Host $nec.Error -ForegroundColor Red
    Write-Host ""
    exit 1
}
$necesita = @($nec.Extensiones | ForEach-Object { $_.Nombre })

# --------------------------------------------------------------------------
# El PHP contra el que se compara
# --------------------------------------------------------------------------
# El PHP que pide el composer.json del proyecto, o el mas reciente (Select-KitPhp):
# el mismo que usarian el servidor, las pruebas o Composer en este proyecto.
Write-Host ""
$sel = Select-KitPhp -Version $Version -Proyecto $carpeta
if (-not (Write-KitPhpSeleccion -Seleccion $sel)) { exit 1 }
$elegido = $sel.Php
$exe = Join-Path $elegido.FullName 'php.exe'
$ver = (Invoke-NativeCommand -FilePath $exe -Arguments @('-r', 'echo PHP_VERSION;') -Quiet).Output.Trim()
Write-Host "PHP:" -ForegroundColor Yellow
Write-Host ("  {0}  (PHP {1})" -f $elegido.Name, $ver) -ForegroundColor Gray
Write-Host ""

# --------------------------------------------------------------------------
# Comparar
# --------------------------------------------------------------------------
$problemas = 0

# Adaptar su codigo a este equipo, solo en esta copia: de Phalcon 4 a 5 si este
# PHP es 8.x (Phalcon 4 solo existe para PHP 7.x), y de 'dblib:' a la 'sqlsrv:'
# que trae comentada al lado (en PHP para Windows no hay dblib). Primero, para que
# lo de despues ya hable del codigo adaptado. Se ensena cada cambio y se pregunta.
$lineaPhp = [version](($ver -split '\.')[0..1] -join '.')
$deCuatro = [bool]($nec.Phalcon -and ($nec.Phalcon.Mayor -eq 4 -or $nec.Phalcon.Conflicto) -and $lineaPhp -ge [version]'8.0')
$ad = Get-PhpAdaptacion -Carpeta $carpeta -Phalcon:$deCuatro -Dblib:(@($nec.Dblib).Count -gt 0)
if (@($ad.Cambios).Count -or @($ad.AMano).Count) {
    Write-PhpAdaptacionPlan -Adaptacion $ad -DeCuatro:$deCuatro -Proyecto $carpeta
    $n = @($ad.Cambios).Count
    if ($n -and ($Adaptar -or (Read-KitSiNo "  Aplicar los $n cambios? Se guarda una copia de cada archivo para deshacerlo [s/N]"))) {
        $res = Invoke-PhpAdaptacion -Carpeta $carpeta -Cambios $ad.Cambios
        foreach ($a in @($res.NoTocados)) { Write-Host "  NO tocado (cambio mientras tanto): $a" -ForegroundColor Yellow }
        if ($res.Copia) {
            Write-Log "Adaptado: $(@($res.Archivos).Count) archivo(s). La copia de antes esta en $($res.Copia)" "SUCCESS"
            # Que siga siendo PHP valido (php -l).
            foreach ($m in @(Invoke-PhpLint -Php $exe -Archivos @($res.Archivos | ForEach-Object { Join-Path $carpeta $_ }) | Where-Object { -not $_.Ok })) {
                $problemas++
                Write-Host "  php -l no lo acepta: $($m.Archivo): $($m.Error)" -ForegroundColor Red
            }
            Write-Host "  No lo subas: git lo vera como cambiado (en produccion sigue como estaba)." -ForegroundColor Gray
            Write-Host "  Para dejarlo como estaba:  .\bin\start\Start-PhpCheck.bat -Path `"$carpeta`" -Deshacer   (en el menu, la 83 y d)" -ForegroundColor Gray
            # Lo de despues, sobre el codigo ya adaptado.
            $nec = Get-PhpProyectoNecesita -Carpeta $carpeta
            $necesita = @($nec.Extensiones | ForEach-Object { $_.Nombre })
        }
    }
    elseif ($n) { Write-Host "  Para aplicarlos:  .\bin\start\Start-PhpCheck.bat -Path `"$carpeta`" -Adaptar   (en el menu, la 83 lo pregunta)" -ForegroundColor Gray }
    Write-Host ""
}
else {
    if ($Adaptar) { Write-Host "No hay nada que adaptar en su codigo." -ForegroundColor Green; Write-Host "" }
    $pend = Get-PhpAdaptacionPendiente -Carpeta $carpeta
    if ($pend) {
        Write-Host "Su codigo lo adapto el kit ($($pend.Fecha.ToString('dd/MM/yyyy HH:mm')), $(@($pend.Archivos).Count) archivo(s)): no lo subas." -ForegroundColor Yellow
        Write-Host "  Para dejarlo como estaba:  .\bin\start\Start-PhpCheck.bat -Path `"$carpeta`" -Deshacer   (en el menu, la 83 y d)" -ForegroundColor Gray
        Write-Host ""
    }
}

# La version de PHP que pide el proyecto (la clave "php" del composer.json).
$restr = Get-ComposerPhpConstraint -Json $composerTxt
if ($restr) {
    if (Test-PhpVersionSatisface -Version $ver -Restriccion $restr) {
        Write-Host ("Version de PHP: pide '{0}' y tienes {1}: encaja." -f $restr, $ver) -ForegroundColor Green
    }
    else {
        $problemas++
        Write-Host ("Version de PHP: pide '{0}' y tienes {1}: NO encaja." -f $restr, $ver) -ForegroundColor Red
        Write-Host "  Composer se quejara. Instala o usa esa linea:  .\bin\setup\Setup-PhpEnv.bat -PhpVersion <x.y>" -ForegroundColor Gray
    }
    Write-Host ""
}

# La version de PHP que acepta cada dependencia (su composer.lock): una que no
# acepta este PHP hace fallar 'composer install', o al usarla.
$noAceptan = @($nec.PhpDependencias | Where-Object { $_.Restriccion -and -not (Test-PhpVersionSatisface -Version $ver -Restriccion $_.Restriccion) })
if ($noAceptan.Count) {
    $problemas += $noAceptan.Count
    Write-Host ("{0} dependencia(s) del composer.lock no aceptan PHP {1}:" -f $noAceptan.Count, $ver) -ForegroundColor Red
    foreach ($d in $noAceptan) { Write-Host ("  - {0} pide '{1}'" -f $d.Paquete, $d.Restriccion) -ForegroundColor Gray }
    Write-Host "  Usa una linea que acepten todas:  .\bin\env\Use-PhpVersion.bat -Path `"$carpeta`" -Version <x.y>" -ForegroundColor Gray
    Write-Host ""
}
elseif (@($nec.PhpDependencias).Count) {
    Write-Host ("Las {0} dependencias del composer.lock aceptan PHP {1}." -f @($nec.PhpDependencias).Count, $ver) -ForegroundColor Green
    Write-Host ""
}

# Phalcon: la 4 solo existe para PHP 7.x y la 5 para PHP 8.0 en adelante, y un
# codigo de una no arranca con la otra (\Phalcon\DI::getDefault() no existe en la
# 5). Lo dice su codigo (Get-PhpPhalconQuePide); con -Arreglar se baja esa.
$phalcon = $nec.Phalcon
if ($phalcon -and ($phalcon.Mayor -or $phalcon.Conflicto)) {
    if ($phalcon.Conflicto) { $problemas++; Write-Host "Phalcon: $($phalcon.Conflicto)." -ForegroundColor Red }
    if ($phalcon.Mayor) {
        $mas = if (@($phalcon.Pistas).Count -gt 1) { " (y $(@($phalcon.Pistas).Count - 1) mas)" } else { '' }
        Write-Host "Phalcon $($phalcon.Mayor): lo pide su codigo ($(@($phalcon.Pistas)[0])$mas)." -ForegroundColor Gray
        $lineaPhp = [version](($ver -split '\.')[0..1] -join '.')
        $encaja = if ($phalcon.Mayor -eq 4) { $lineaPhp -lt [version]'8.0' } else { $lineaPhp -ge [version]'8.0' }
        if (-not $encaja) {
            $problemas++
            $pide = if ($phalcon.Mayor -eq 4) { 'PHP 7.4 (Phalcon 4 solo existe para PHP 7.x)' } else { 'PHP 8.0 o mas nueva' }
            $l = if ($phalcon.Mayor -eq 4) { '7.4' } else { '<8.x>' }
            Write-Host "  Phalcon $($phalcon.Mayor) necesita $pide, y este es PHP $ver." -ForegroundColor Red
            Write-Host "  Fija su linea:  .\bin\env\Use-PhpVersion.bat -Path `"$carpeta`" -Version $l   (si no la tienes:  .\bin\setup\Setup-PhpEnv.bat -PhpVersion $l)" -ForegroundColor Gray
        }
        else {
            # El que tiene este PHP, si tiene alguno: de la misma.
            $c = Test-PhpExtensionCarga -PhpPath $elegido.FullName -Nombre 'phalcon'
            if ($c.Cargada -and $c.Version -and "$($c.Version)" -notmatch "^$($phalcon.Mayor)\.") {
                $problemas++
                Write-Host "  Este PHP tiene Phalcon $($c.Version), y el codigo es de Phalcon $($phalcon.Mayor): quitala (95, 'q phalcon') y pon la suya (aqui con -Arreglar)." -ForegroundColor Red
            }
        }
    }
    Write-Host ""
}

# Las extensiones: las del composer.json, las de sus dependencias y las de su codigo.
# Las de version fijada para el proyecto (95 con -Path), en esa version.
$fijadasProyecto = Get-PhpExtensionesFijadas -Proyecto $carpeta
$faltan = @()
if ($necesita.Count -eq 0) {
    Write-Host "No necesita ninguna extension aparte: ni la pide su composer.json, ni sus dependencias, ni se ve en su codigo." -ForegroundColor Green
}
else {
    $activas = Get-PhpInstalledExtensions -Salida ([string](Invoke-NativeCommand -FilePath $exe -Arguments @('-m') -Quiet).Output)
    $faltan  = @(Get-PhpMissingExtensions -Activas $activas -Necesita $necesita)

    Write-Host ("Necesita {0} extension(es):" -f $necesita.Count)
    foreach ($e in @($nec.Extensiones | Sort-Object Nombre)) {
        $porque = @($e.Motivos | Select-Object -First 3) -join ', '
        if (@($e.Motivos).Count -gt 3) { $porque += " y $(@($e.Motivos).Count - 3) mas" }
        $color = if ($faltan -contains $e.Nombre) { 'Red' } else { 'Gray' }
        Write-Host ("  {0,-12} {1}  ({2})" -f $e.Nombre, $(if ($faltan -contains $e.Nombre) { 'FALTA ' } else { 'activa' }), $porque) -ForegroundColor $color
    }
    Write-Host ""
    if ($faltan.Count -eq 0) {
        Write-Host "Todas estan activas en este PHP." -ForegroundColor Green
    }
    elseif ($Arreglar) {
        foreach ($n in ($faltan | Sort-Object)) {
            # La fijada para el proyecto; si no, Phalcon, la que pide su codigo: 4
            # (hasta la 4.x) o 5 (desde la 5.0).
            $acotar = @{}
            if ($fijadasProyecto.Contains($n)) { $acotar.Version = $fijadasProyecto[$n] }
            elseif ($n -eq 'phalcon' -and $phalcon -and $phalcon.Mayor -eq 4) { $acotar.Maxima = [version]'4.9999' }
            elseif ($n -eq 'phalcon' -and $phalcon -and $phalcon.Mayor -eq 5) { $acotar.Minima = [version]'5.0' }
            $r = Install-PhpExtension -PhpPath $elegido.FullName -Nombre $n @acotar
            if ($r.Ok) { Write-Host ("  {0}: {1}{2}{3}" -f $n, $(if ($r.Accion -eq 'instalada') { 'bajada y activa' } else { 'activada' }), $(if ($r.Version) { " ($($r.Version))" }), $(if ($r.Tambien) { "; y $($r.Tambien), que necesita cargada antes" })) -ForegroundColor Green }
            else { $problemas++; Write-Host "  ${n}: $($r.Error)" -ForegroundColor Red }
        }
    }
    else {
        $problemas += $faltan.Count
        Write-Host ("Faltan {0}:" -f $faltan.Count) -ForegroundColor Red
        foreach ($n in ($faltan | Sort-Object)) {
            $deTrae = Test-Path -LiteralPath (Join-Path $elegido.FullName "ext\php_$n.dll")
            $cual = if ($fijadasProyecto.Contains($n)) { ", la $($fijadasProyecto[$n]) (la fijada para este proyecto)" } elseif ($n -eq 'phalcon' -and $phalcon -and $phalcon.Mayor) { ", la $($phalcon.Mayor).x" } else { '' }
            Write-Host ("  - {0}: {1}{2}" -f $n, $(if ($deTrae) { 'viene con PHP, apagada' } else { 'no viene con PHP (se baja)' }), $cual) -ForegroundColor Gray
        }
        Write-Host "Para ponerlas todas:  .\bin\start\Start-PhpCheck.bat -Path `"$carpeta`" -Arreglar   (o una a una con la 95)" -ForegroundColor White
    }
}

# Las versiones fijadas para el proyecto (95 con -Path y -Version): otra en este
# PHP es un problema (hay librerias que solo funcionan con una); con -Arreglar
# se pone la fijada. Una que falta ya se conto arriba.
$fijadas = @(Get-PhpExtensionesFijadasEstado -Proyecto $carpeta -PhpPath $elegido.FullName)
if ($fijadas.Count) {
    Write-Host ""
    foreach ($x in $fijadas) {
        if ($x.Bien) { Write-Host "$($x.Nombre) $($x.Fijada): la fijada para este proyecto, y la tiene este PHP." -ForegroundColor Green; continue }
        if ($Arreglar) {
            $r = Install-PhpExtension -PhpPath $elegido.FullName -Nombre $x.Nombre -Version $x.Fijada
            if ($r.Ok) { Write-Host "$($x.Nombre): puesta la $($x.Fijada), la fijada para este proyecto$(if ($x.Tiene) { " (tenia la $($x.Tiene))" })." -ForegroundColor Green }
            else { $problemas++; Write-Host "$($x.Nombre) $($x.Fijada): $($r.Error)" -ForegroundColor Red }
            continue
        }
        if (-not ($null -eq $x.Tiene -and $faltan -contains $x.Nombre)) { $problemas++ }
        Write-Host "$($x.Nombre): este proyecto la tiene fijada en la $($x.Fijada), y este PHP $(if ($x.Tiene) { "tiene la $($x.Tiene)" } else { 'no la tiene' })." -ForegroundColor Red
        Write-Host "  Para ponerla:  .\bin\start\Start-PhpCheck.bat -Path `"$carpeta`" -Arreglar   (o la 95 con -Path)" -ForegroundColor Gray
    }
}

# SQL Server con 'dblib:' (FreeTDS, la de Linux): en PHP para Windows no hay
# pdo_dblib. Se conecta con 'sqlsrv:', y muchos proyectos ya traen esa linea
# comentada al lado. Es un cambio en el codigo: lo hace el desarrollador, en su copia.
if (@($nec.Dblib).Count) {
    $problemas++
    Write-Host ""
    Write-Host "SQL Server con 'dblib:' (FreeTDS), que no existe en PHP para Windows: en tu copia, conecta con 'sqlsrv:' (pdo_sqlsrv)." -ForegroundColor Red
    foreach ($d in @($nec.Dblib)) {
        $alternativa = if ($d.Comentada) { ": ya tiene la de 'sqlsrv:' comentada en $($d.Comentada)" } else { '' }
        Write-Host "  $($d.Archivo):$($d.Linea)$alternativa" -ForegroundColor Gray
        if ($d.ConPuerto) { Write-Host "    Lleva el puerto (host:puerto): en 'sqlsrv:' va con coma, server=host,puerto." -ForegroundColor Gray }
    }
    Write-Host "  Ese cambio, solo en tu equipo (no lo subas): en un servidor Linux 'dblib:' si funciona." -ForegroundColor Gray
}

# SQL Server: su driver de PHP necesita ademas el ODBC Driver de Microsoft, que no
# se puede poner sin admin. Si el proyecto lo usa, se dice si esta y cual usara.
if (@($necesita | Where-Object { $_ -in @('pdo_sqlsrv', 'sqlsrv') }).Count) {
    $plan = Get-SqlServerOdbcPlan -Drivers (Get-SqlServerOdbcDrivers)
    Write-Host ""
    if (-not $plan.Usara) {
        $problemas++
        Write-Host "SQL Server: $($plan.Aviso)" -ForegroundColor Red
    }
    else {
        Write-Host "SQL Server: usara el $($plan.Usara)." -ForegroundColor $(if ($plan.Aviso) { 'Yellow' } else { 'Green' })
        if ($plan.Aviso) { Write-Host "  $($plan.Aviso)" -ForegroundColor Yellow }
    }
}

# Su config.json, contra lo que lee su codigo: lo que no tiene, y lo que tiene con
# otra forma (una conexion donde espera un texto, como la URL de un SoapClient,
# rompe la API en esa linea). Es de cada equipo (lleva claves): se dice donde, y se
# cambia a mano (las conexiones, con la 97 y b).
$conf = Get-PhpConexionesDelProyecto -Proyecto $carpeta
if ($conf.Error -and $conf.Error -ne 'no tiene config.json') {
    $problemas++
    Write-Host ""
    Write-Host "Su config.json: $($conf.Error)." -ForegroundColor Red
}
elseif (-not $conf.Error) {
    $avisos = @(Get-PhpConfigAvisos -Conexiones $conf)
    Write-Host ""
    if (-not $avisos.Count -and -not @($conf.Faltan).Count) { Write-Host "Su config.json: tiene lo que lee su codigo." -ForegroundColor Green }
    else {
        Write-Host "Su config.json, contra lo que lee su codigo:" -ForegroundColor Yellow
        if (@($conf.Faltan).Count) { Write-Host "  Le faltan conexiones que usa: $(@($conf.Faltan) -join ', '). Se las pones con la 97 y b." -ForegroundColor Yellow }
        foreach ($a in $avisos) {
            if ($a.Grave) { $problemas++ }
            Write-Host "  $($a.Texto)" -ForegroundColor $(if ($a.Grave) { 'Red' } else { 'Yellow' })
        }
        Write-Host "  Solo en tu copia (lleva claves): no lo subas." -ForegroundColor Gray
    }
}

# Repositorios privados (un Nexus, un GitLab): Composer les pide usuario y clave.
# Se dice cuales tienen credenciales (98) y si Composer necesitara git para leerlos.
# Sin credenciales no es un problema (Composer las pide); sin git, si (no instala).
$privados = @(Get-ComposerRepositoriosEstado -Proyecto $carpeta)
if ($privados.Count) {
    Write-Host ""
    Write-Host "Repositorios privados:" -ForegroundColor Yellow
    # Si responden (como la 98 -Probar): uno que no, para a Composer con un
    # "curl error" que no dice nada. Va a la red, a esos servidores. Con las
    # dependencias ya instaladas (vendor\), para arrancar no hacen falta: se
    # avisa, pero no es un problema.
    $conVendor = Test-Path -LiteralPath (Join-Path $carpeta 'vendor\autoload.php') -PathType Leaf
    $pruebas = @{}
    foreach ($e in @(Test-ComposerRepositoriosDelProyecto -Proyecto $carpeta)) { $pruebas[$e.Repo.Url] = $e }
    $hayMuertos = $false
    foreach ($r in $privados) {
        $e = $pruebas[$r.Url]
        if ($e -and $e.Muerto) {
            $hayMuertos = $true
            if (-not $conVendor) { $problemas++ }
            Write-Host "  $($r.Servidor) ($($r.Tipo)): NO responde: $($e.Prueba.Fallo.Que)." -ForegroundColor $(if ($conVendor) { 'Yellow' } else { 'Red' })
            continue
        }
        if ($e -and $e.Prueba.Credenciales -eq 'no-valen') {
            if (-not $conVendor) { $problemas++ }
            Write-Host "  $($r.Servidor) ($($r.Tipo)): responde, pero tus credenciales NO valen: vuelve a darlas con la 98." -ForegroundColor $(if ($conVendor) { 'Yellow' } else { 'Red' })
            continue
        }
        $estado = switch ($r.Credencial) {
            'cifrada'  { 'credenciales guardadas (98)' }
            'en-claro' { 'credenciales EN CLARO en el auth.json de Composer: pasalas a cifradas (Set-ComposerAuth -Importar)' }
            default    { 'sin credenciales guardadas: Composer las pedira' }
        }
        Write-Host "  $($r.Servidor) ($($r.Tipo)): responde; $estado" -ForegroundColor $(if ($r.Credencial -eq 'cifrada') { 'Green' } else { 'Yellow' })
        if ($r.Http) { Write-Host "    Va por http, sin cifrar: el usuario y la clave viajan en claro por la red." -ForegroundColor Yellow }
        if ($r.Git -and -not $r.HayGit) {
            $problemas++
            Write-Host "    Composer lo lee con git, y git no esta en el PATH: no podra instalarlo.  .\bin\setup\Setup-GitEnv.bat" -ForegroundColor Red
        }
    }
    if (@($privados | Where-Object { -not $_.Credencial }).Count) {
        Write-Host "  Para guardarlas cifradas:  .\bin\env\Set-ComposerAuth.bat -Path `"$carpeta`"" -ForegroundColor White
    }
    if ($hayMuertos -and $conVendor) {
        Write-Host "  Ya tiene sus dependencias (vendor\): para arrancar no hacen falta. Para volver a instalarlas, la 82 se los salta (y usa tu copia, si la diste)." -ForegroundColor Gray
    }
    elseif ($hayMuertos) {
        Write-Host "  La 82 se salta los que no responden. Lo que solo estaba en ellos, de una copia (la carpeta vendor de otro equipo):" -ForegroundColor White
        Write-Host "    .\bin\start\Start-PhpProject.bat -Path `"$carpeta`" -Copia <esa carpeta>   (el detalle, con la 98:  -Probar)" -ForegroundColor White
    }
}

# --------------------------------------------------------------------------
# Lo que va a la red, solo si se pide: vulnerabilidades conocidas (-Audit) y
# dependencias con version nueva (-Outdated). Las dos con el Composer del PHP
# elegido y su entorno (proxy, CA, cache), que se pone una vez.
# --------------------------------------------------------------------------
$phar = Join-Path $elegido.FullName 'composer.phar'
if (($Outdated -or $Audit) -and -not (Test-Path -LiteralPath $phar)) {
    Write-Host ""
    Write-Host "No esta Composer para mirar las dependencias (reinstala con Setup-PhpEnv)." -ForegroundColor Yellow
}
elseif ($Outdated -or $Audit) {
    $ce = Get-ComposerEntorno -PhpPath $elegido.FullName -Proxy (Resolve-DownloadProxy -Uri ([Uri]"https://repo.packagist.org"))
    foreach ($k in $ce.Keys) { Set-Item -LiteralPath "Env:\$k" -Value $ce[$k] }
    # Las de los repositorios privados (98), en memoria.
    $null = Use-ComposerCredenciales
}

if ($Audit -and (Test-Path -LiteralPath $phar)) {
    Write-Host ""
    Write-Host "Vulnerabilidades conocidas en las dependencias (composer audit)..." -ForegroundColor Yellow
    if (-not (Test-Path -LiteralPath (Join-Path $carpeta 'composer.lock'))) {
        Write-Host "  No hay composer.lock: sin el no se sabe que versiones usa el proyecto. Lo crea 'composer install' (opcion 82)." -ForegroundColor Yellow
    }
    else { $problemas += Write-ComposerAudit -Resultado (Invoke-ComposerAudit -Php $exe -Phar $phar -Carpeta $carpeta) }
}

if ($Outdated -and (Test-Path -LiteralPath $phar)) {
    Write-Host ""
    if (-not (Test-Path -LiteralPath (Join-Path $carpeta 'vendor'))) {
        Write-Host "No hay vendor\: haz antes 'composer install' (opcion 82) para poder comparar versiones." -ForegroundColor Yellow
    }
    else {
        Write-Host "Dependencias con version nueva (composer outdated)..." -ForegroundColor Yellow
        $o = Invoke-NativeCommand -FilePath $exe -Arguments @($phar, 'outdated', '--format=json', '--no-interaction', '--working-dir', $carpeta) -Quiet
        $viejas = @(Get-ComposerOutdated -Json ([string]$o.Output))
        if (-not $viejas.Count) {
            Write-Host "  Todo al dia (o nada que comparar)." -ForegroundColor Green
        }
        else {
            Write-Host ("  {0} con version nueva:" -f $viejas.Count) -ForegroundColor White
            foreach ($d in $viejas) { Write-Host ("    - {0}  {1} -> {2}" -f $d.Nombre, $d.Actual, $d.Ultima) -ForegroundColor Gray }
            Write-Host "  (solo informativo; actualizalas con 'composer update' cuando quieras)" -ForegroundColor DarkGray
        }
    }
}

Write-Host ""
exit $(if ($problemas -gt 0) { 1 } else { 0 })
