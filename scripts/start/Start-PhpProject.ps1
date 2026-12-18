<#
.SYNOPSIS
    Start-PhpProject.ps1 - Prepara un proyecto PHP con Composer: instala sus
    dependencias, o empieza uno nuevo de un framework.
.DESCRIPTION
    Usa el Composer del kit (con su cache, su CA y, si hay, el proxy de la empresa,
    puestos al vuelo) sin tener que abrir antes el shell.

    Sin -Nuevo: 'composer install' en un proyecto que ya tiene composer.json.
    Con -Nuevo <framework>: 'composer create-project' del framework (laravel,
    symfony o slim) en la carpeta -Path.

    Antes de instalar prueba sus repositorios privados (un Nexus, un GitLab),
    como la 98 -Probar, y se salta los que no responden: Composer se pararia en
    ellos con un "curl error" que no dice nada. Lo que solo estaba alli se puede
    sacar de una COPIA (-Copia): la carpeta vendor de otro equipo o de otro
    proyecto. De la copia sale lo que no esta en Packagist; lo demas, de
    Packagist, al dia. El composer.json del proyecto no se toca (ver
    lib\php\Copia.ps1). La copia se recuerda: la proxima vez se usa sola si
    alguno de sus repositorios privados no responde.

    Si Composer no instala versiones porque tienen avisos de seguridad (Composer
    2.9 o mas), lo dice y pregunta si instalarlas igual, solo en este equipo.

    Lo que se contesta (usar igual un paquete de la copia que no encaja,
    instalar igual las versiones con avisos) se recuerda para ese proyecto: la
    proxima vez no se pregunta, y se dice. -Preguntar lo olvida.
.PARAMETER Path
    Con install, la carpeta del proyecto (por defecto la actual). Con -Nuevo, la
    carpeta NUEVA donde crear el proyecto.
.PARAMETER Nuevo
    Empieza un proyecto nuevo de ese framework: laravel, symfony o slim.
.PARAMETER Version
    Usa esa linea de PHP (ej: -Version 8.3). Sin ella, para instalar, la mas alta
    instalada que encaje con el composer.json del proyecto; con -Nuevo (aun no
    hay composer.json), la mas reciente.
.PARAMETER Copia
    Una copia de paquetes: la carpeta vendor (con su composer\installed.json), o
    la carpeta que la tiene. Se usa ahora y se recuerda.
.PARAMETER SinCopia
    Esta vez, sin las copias recordadas.
.PARAMETER Forzar
    Paquetes de la copia que se usan aunque su version no encaje con lo que pide
    el proyecto (ej: -Forzar vendor/paquete). Sin esto, se pregunta.
.PARAMETER OlvidarCopias
    Olvida las copias recordadas (las carpetas no se tocan).
.PARAMETER PermitirVulnerables
    Instalar aunque las versiones tengan avisos de seguridad, sin preguntar. Solo
    para un equipo de desarrollo que tiene que tener lo mismo que produccion.
.PARAMETER Preguntar
    Olvida lo que se contesto la otra vez para este proyecto, y vuelve a
    preguntarlo.
.EXAMPLE
    .\Start-PhpProject.ps1
.EXAMPLE
    .\Start-PhpProject.ps1 -Path C:\proyectos\mi-api
.EXAMPLE
    .\Start-PhpProject.ps1 -Path C:\proyectos\mi-api -Copia C:\copias\vendor
.EXAMPLE
    .\Start-PhpProject.ps1 -Nuevo laravel -Path C:\proyectos\blog
#>
#Requires -Version 5.1

param(
    [string]$Path,
    [string]$Nuevo,
    [string]$Version,
    [string]$Copia,
    [switch]$SinCopia,
    [string[]]$Forzar,
    [switch]$OlvidarCopias,
    [switch]$PermitirVulnerables,
    [switch]$Preguntar
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-Host ""
Write-KitTitulo "Preparar un proyecto PHP (Composer)"
Write-Host ""

function Write-ComposerCopiaPlan {
    <# Lo que sale de la copia y lo que no (Get-ComposerCopiaPlan), antes de instalar. #>
    param($Plan, [string[]]$Carpetas, [string]$Proyecto)
    Write-Host "Con la copia de paquetes:" -ForegroundColor Yellow
    foreach ($c in $Carpetas) { Write-Host "  $c" -ForegroundColor White }
    foreach ($p in @($Plan.DeLaCopia | Where-Object { $_.Pide })) {
        if ($p.Forzada) { Write-Host "  de la copia: $($p.Nombre) $($p.Version), aunque el proyecto pide $($p.Pide)" -ForegroundColor Yellow }
        else { Write-Host "  de la copia: $($p.Nombre) $($p.Version)" -ForegroundColor Green }
    }
    $debajo = @($Plan.DeLaCopia | Where-Object { -not $_.Pide })
    if ($debajo.Count) { Write-Host "  y lo que esos necesitan: $(($debajo | ForEach-Object { "$($_.Nombre) $($_.Version)" }) -join ', ')" -ForegroundColor Gray }
    foreach ($x in @($Plan.NoEncajan)) {
        Write-Host "  NO encaja: $($x.Nombre) (el proyecto pide $($x.Pide); la copia trae $($x.Trae)). Para usarla igual:  -Forzar $($x.Nombre)" -ForegroundColor Red
    }
    if (@($Plan.DePackagist).Count) { Write-Host "  de Packagist, al dia: $((@($Plan.DePackagist) | ForEach-Object { $_.Nombre }) -join ', ')" -ForegroundColor Gray }
    if ($Plan.SinRed) { Write-Host "  Packagist no respondio: de la copia sale todo lo que tenga." -ForegroundColor Yellow }
    $sin = @($Plan.Quitados)
    if ($Plan.PackagistApagado) { $sin += 'y con Packagist, que el proyecto apagaba' }
    if ($sin.Count) { Write-Host "  sin los repositorios del proyecto: $($sin -join ', ')" -ForegroundColor Gray }
    foreach ($n in @($Plan.NoForzados)) { Write-Host "  -Forzar $n : no esta en la copia" -ForegroundColor Yellow }
    Write-Host "  Tu composer.json no se toca: Composer lee uno temporal ($ComposerCopiaJson) que se borra al terminar." -ForegroundColor DarkGray
    if (Test-Path -LiteralPath (Join-Path $Proyecto 'composer.lock')) { Write-Host "  Tu composer.lock no se usa: con la copia, las versiones se eligen otra vez." -ForegroundColor DarkGray }
    Write-Host ""
}

# --------------------------------------------------------------------------
# Las copias de paquetes: olvidarlas, o la que se da ahora (se recuerda)
# --------------------------------------------------------------------------
if ($OlvidarCopias) {
    Clear-ComposerCopias
    Write-Log "Olvidadas las copias de paquetes (las carpetas siguen donde estaban)." "SUCCESS"
    Write-Host ""
    exit 0
}
if ($Copia) {
    if (-not [string]::IsNullOrWhiteSpace($Nuevo)) { Write-Host "-Copia es para instalar las dependencias de un proyecto, no para empezar uno (-Nuevo)." -ForegroundColor Red; Write-Host ""; exit 1 }
    $copiaDada = Resolve-ComposerCopia -Path $Copia
    if (-not $copiaDada) {
        Write-Host "No es una copia de paquetes: $Copia" -ForegroundColor Red
        Write-Host "  Tiene que ser una carpeta vendor (con su composer\installed.json), o la carpeta que la tiene." -ForegroundColor White
        Write-Host ""
        exit 1
    }
    Add-ComposerCopia -Vendor $copiaDada
}

# --------------------------------------------------------------------------
# El PHP y su Composer
# --------------------------------------------------------------------------
# El proyecto, una sola vez (sin -Nuevo; con -Nuevo aun no existe). Para instalar
# sus dependencias, el PHP que pide su composer.json: con uno que no encaja,
# 'composer install' falla por los requisitos de plataforma. Un proyecto nuevo
# aun no tiene composer.json: el mas reciente.
$carpeta = $null
if ([string]::IsNullOrWhiteSpace($Nuevo)) { $carpeta = Resolve-PhpProyecto -Path $Path; if (-not $carpeta) { exit 1 } }
# Lo que se contesto la otra vez para este proyecto (-Preguntar: se olvida).
$recordado = [PSCustomObject]@{ Forzar = @(); Vulnerables = $false }
if ($carpeta) {
    if ($Preguntar -and (Clear-ComposerRespuestas -Proyecto $carpeta)) { Write-Host "Olvidado lo que contestaste la otra vez para este proyecto: se vuelve a preguntar." -ForegroundColor Gray; Write-Host "" }
    $recordado = Get-ComposerRespuestas -Proyecto $carpeta
}
$sinBloqueo = [bool]($PermitirVulnerables -or $recordado.Vulnerables)
$sel = Select-KitPhp -Version $Version -Proyecto $carpeta
if (-not (Write-KitPhpSeleccion -Seleccion $sel)) { exit 1 }
$elegido = $sel.Php
$phpExe = Join-Path $elegido.FullName 'php.exe'
$phar   = Join-Path $elegido.FullName 'composer.phar'
if (-not (Test-Path -LiteralPath $phar)) {
    Write-Host "No esta Composer (composer.phar) en $($elegido.Name)." -ForegroundColor Red
    Write-Host "  Reinstala:  .\bin\setup\Setup-PhpEnv.bat" -ForegroundColor White
    Write-Host ""
    exit 1
}

# El mismo entorno que el shell del kit (ver Write-PhpShell): config y cache
# dentro del kit, la CA, y el proxy de la empresa si lo hay. Composer solo lee el
# proxy del entorno, asi que se le pone aqui al vuelo.
$ce = Get-ComposerEntorno -PhpPath $elegido.FullName -Proxy (Resolve-DownloadProxy -Uri ([Uri]"https://repo.packagist.org"))
foreach ($k in $ce.Keys) { Set-Item -LiteralPath "Env:\$k" -Value $ce[$k] }
# Las de los repositorios privados (98), en memoria.
$null = Use-ComposerCredenciales
if ($sinBloqueo) {
    Use-ComposerSinBloqueo
    if (-not $PermitirVulnerables) { Write-Host "Instala igual las versiones con avisos de seguridad, como contestaste la otra vez (para que vuelva a preguntar: -Preguntar; en el menu, la 82 y 'p')." -ForegroundColor Yellow; Write-Host "" }
}

# --------------------------------------------------------------------------
# Crear uno nuevo, o instalar las dependencias
# --------------------------------------------------------------------------
if (-not [string]::IsNullOrWhiteSpace($Nuevo)) {
    $pkg = Get-ComposerCreatePackage -Framework $Nuevo
    if (-not $pkg) {
        Write-Host "No conozco el framework '$Nuevo'. Los que puedo empezar: laravel, symfony, slim." -ForegroundColor Red
        Write-Host ""
        exit 1
    }
    if ([string]::IsNullOrWhiteSpace($Path)) { Write-Host "Di la carpeta nueva del proyecto:  -Nuevo $Nuevo -Path C:\ruta" -ForegroundColor Red; Write-Host ""; exit 1 }
    $destino = $Path.Trim().Trim('"')
    Write-Host "Creando un proyecto $Nuevo ($pkg) en:" -ForegroundColor Yellow
    Write-Host "  $destino" -ForegroundColor White
    Write-Host ""
    & $phpExe $phar 'create-project' $pkg $destino
    $rc = $LASTEXITCODE
}
else {
    $composerJson = Join-Path $carpeta 'composer.json'
    if (-not (Test-Path -LiteralPath $composerJson)) {
        Write-Host "No hay composer.json en:" -ForegroundColor Red
        Write-Host "  $carpeta"
        Write-Host ""
        Write-Host "Para empezar uno nuevo:  -Nuevo laravel|symfony|slim -Path <carpeta>" -ForegroundColor White
        Write-Host ""
        exit 1
    }
    $privados = @(Get-ComposerRepositoriosEstado -Proyecto $carpeta)

    # Antes de Composer, si sus repositorios privados responden (como la 98
    # -Probar): en uno que no, Composer se para con un "curl error" que no dice nada.
    $muertos = @(); $vivos = @()
    if ($privados.Count) {
        Write-Host "Probando sus repositorios privados..." -ForegroundColor Gray
        foreach ($e in @(Test-ComposerRepositoriosDelProyecto -Proyecto $carpeta)) {
            if ($e.Muerto) { $muertos += $e.Repo.Url; Write-Host "  $($e.Repo.Servidor): NO responde: $($e.Prueba.Fallo.Que)." -ForegroundColor Yellow; continue }
            $vivos += $e.Repo.Url
            if ($e.Prueba.Credenciales -eq 'no-valen') { Write-Host "  $($e.Repo.Servidor): responde, pero tus credenciales no valen (vuelve a darlas con la 98)" -ForegroundColor Yellow }
            else { Write-Host "  $($e.Repo.Servidor): responde" -ForegroundColor Green }
        }
        Write-Host ""
    }

    # Con una copia de paquetes, si se dio ahora o alguno de sus repositorios
    # privados no responde, y si en ella hay algo de lo que pide y no esta en
    # Packagist: sin eso, usarla solo le quitaria sus repositorios. Los que
    # responden se quedan.
    $textoJson = [IO.File]::ReadAllText($composerJson)
    $plan = $null
    $usables = Get-ComposerCopiasUsables -Dada:([bool]$Copia) -Muertos $muertos -SinCopia:$SinCopia
    foreach ($c in @($usables.Perdidas)) { Write-Host "La copia de paquetes recordada ya no esta: $c  (para olvidarlas: -OlvidarCopias)" -ForegroundColor Yellow }
    $copias = @($usables.Usables)
    if ($copias.Count) {
        $paquetes = @(foreach ($c in $copias) { Get-ComposerCopiaPaquetes -Vendor $c })
        # Las preguntas a Packagist, a la vez, y una por nombre aunque el plan se
        # haga dos veces (-Respuestas).
        $respuestasPackagist = @{}
        $varios = { param($ns) Test-ComposerEnPackagistVarios -Nombres $ns }
        Write-Host "Mirando que paquetes de la copia estan en Packagist..." -ForegroundColor Gray
        # Los que se dijo la otra vez que se usaran aunque no encajen, sin preguntar.
        $forzados = @(@($Forzar) + @($recordado.Forzar) | Where-Object { $_ } | ForEach-Object { "$_".Trim().ToLowerInvariant() } | Select-Object -Unique)
        if (@($recordado.Forzar).Count) { Write-Host "De la copia aunque no encajen, como contestaste la otra vez: $(@($recordado.Forzar) -join ', ')  (para que vuelva a preguntar: -Preguntar; en el menu, la 82 y 'p')" -ForegroundColor Yellow }
        $plan = Get-ComposerCopiaPlan -Json $textoJson -Paquetes $paquetes -Forzar $forzados -EnPackagistVarios $varios -Respuestas $respuestasPackagist -Vivos $vivos
        if (-not $plan) { Write-Host "No pude leer el composer.json (no es JSON valido): $composerJson" -ForegroundColor Red; Write-Host ""; exit 1 }
        # Los que no encajan: si hay alguien delante, si usar igual la de la copia (y se recuerda).
        $aceptados = @()
        foreach ($x in @($plan.NoEncajan)) {
            Write-Host ""
            Write-Host "La copia trae $($x.Nombre) $($x.Trae), y el proyecto pide $($x.Pide)." -ForegroundColor Yellow
            if (Read-KitSiNo "  La uso igual? Si le falta algo, se vera al probar el proyecto (se recuerda) [s/N]") { $aceptados += $x.Nombre; Add-ComposerRespuesta -Proyecto $carpeta -Forzar $x.Nombre }
        }
        if ($aceptados.Count) { $plan = Get-ComposerCopiaPlan -Json $textoJson -Paquetes $paquetes -Forzar (@($forzados) + $aceptados) -EnPackagistVarios $varios -Respuestas $respuestasPackagist -Vivos $vivos }
        Write-Host ""
        if ($plan.Relevante) { Write-ComposerCopiaPlan -Plan $plan -Carpetas $copias -Proyecto $carpeta }
        elseif ($Copia) {
            Write-Host "En la copia no hay nada de lo que pide el proyecto y no esta en Packagist: instalo sin ella." -ForegroundColor Yellow
            Write-Host ""
        }
    }

    # El composer.json con el que se instala: con la copia; si no, sin los que no
    # responden (si no le queda ninguno y apagaba Packagist, se enciende); si no,
    # el suyo. El suyo no se toca nunca: el otro es temporal.
    $tmp = Get-ComposerJsonTemporal -Json $textoJson -Plan $plan -Vivos $vivos -Muertos $muertos
    if ($tmp.Error) { Write-Host "No pude leer el composer.json (no es JSON valido): $composerJson" -ForegroundColor Red; Write-Host ""; exit 1 }
    $temporal = $tmp.Json
    if ($tmp.Con -eq 'sin-muertos') {
        Write-Host "Composer se salta los que no responden: $($muertos -join ', ')" -ForegroundColor Yellow
        if ($tmp.PackagistEncendido) { Write-Host "  Y con Packagist, que el proyecto apagaba (ninguno de sus repositorios responde): lo publico se baja de alli." -ForegroundColor Yellow }
        Write-Host "  Lo que solo estaba en ellos no se podra bajar. Si tienes la carpeta vendor de otro equipo:  -Copia <esa carpeta>" -ForegroundColor Gray
        Write-Host "  Tu composer.json no se toca: Composer lee uno temporal ($ComposerCopiaJson) que se borra al terminar." -ForegroundColor DarkGray
        Write-Host ""
    }

    # Un repositorio privado que responde y sin credenciales: Composer las pedira.
    $sinCredenciales = @(Get-ComposerSinCredenciales -Privados $privados -Vivos $vivos)
    if ($sinCredenciales.Count) {
        Write-Host "Repositorios privados sin credenciales guardadas: $(($sinCredenciales | ForEach-Object { $_.Servidor }) -join ', ')." -ForegroundColor Yellow
        Write-Host "  Composer te las pedira. Para no darlas cada vez, guardalas cifradas:  .\bin\env\Set-ComposerAuth.bat -Path `"$carpeta`"" -ForegroundColor Yellow
        Write-Host "  Si no responden, y tienes la carpeta vendor de otro equipo:  -Copia <esa carpeta>" -ForegroundColor Yellow
        Write-Host ""
    }
    Write-Host "Instalando las dependencias (composer install) en:" -ForegroundColor Yellow
    Write-Host "  $carpeta" -ForegroundColor White
    Write-Host ""

    # El install sale como siempre, sin capturar (si Composer pregunta algo, se
    # ve). Si falla, se mira por que: si fue por avisos de seguridad, se dice y
    # se pregunta si instalarlas igual.
    $script:rcInstalar = 0
    $instalar = {
        & $phpExe $phar 'install' '--working-dir' $carpeta
        $script:rcInstalar = $LASTEXITCODE
        if ($script:rcInstalar -eq 0 -or $sinBloqueo) { return }
        Write-Host ""
        Write-Host "Mirando por que fallo..." -ForegroundColor Gray
        $bloqueados = @(Get-ComposerBloqueados -PhpExe $phpExe -Phar $phar -Proyecto $carpeta)
        if (-not $bloqueados.Count) { return }
        Write-Host ""
        Write-Host "Composer no instalo estas versiones porque tienen avisos de seguridad (vulnerabilidades conocidas):" -ForegroundColor Yellow
        foreach ($b in $bloqueados) { Write-Host "  $($b.Paquete)  ($($b.Versiones))" -ForegroundColor White }
        Write-Host "  Son las que pide el proyecto. Lo seguro es subirlas en su composer.json; para tener en este" -ForegroundColor Gray
        Write-Host "  equipo lo mismo que en produccion, se pueden instalar igual." -ForegroundColor Gray
        if (-not (Read-KitSiNo "  Instalarlas igual, solo en este equipo (se recuerda para este proyecto)? [s/N]")) {
            Write-Host "  Sin instalar. Para no preguntar:  -PermitirVulnerables" -ForegroundColor Gray
            return
        }
        Add-ComposerRespuesta -Proyecto $carpeta -Vulnerables
        Use-ComposerSinBloqueo
        Write-Host ""
        & $phpExe $phar 'install' '--working-dir' $carpeta
        $script:rcInstalar = $LASTEXITCODE
    }
    if ($temporal) { Invoke-ComposerConCopia -Proyecto $carpeta -Json $temporal -Comando $instalar }
    else { & $instalar }
    $rc = $script:rcInstalar
}

Write-Host ""
if ($rc -eq 0) { Write-Log "Listo." "SUCCESS" }
else { Write-Log "Composer termino con error (codigo $rc). Arriba esta el detalle." "ERROR" }
# Si Composer pidio una clave y la guardo, esta en claro: que se sepa.
$enClaro = @(Get-ComposerAuthEnClaro)
if ($enClaro.Count) {
    Write-Log "Composer tiene credenciales EN CLARO en su auth.json ($(($enClaro | ForEach-Object { $_.Servidor }) -join ', ')): pasalas a cifradas con  .\bin\env\Set-ComposerAuth.bat -Importar" "WARN"
}
Write-Host ""
exit $rc
