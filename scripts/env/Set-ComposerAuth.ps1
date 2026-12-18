<#
.SYNOPSIS
    Set-ComposerAuth.ps1 - Las credenciales de Composer para los repositorios privados (un Nexus, un GitLab de la empresa), cifradas y sin ensenarlas.
.DESCRIPTION
    Un repositorio privado de Composer pide usuario y clave. Composer las
    guarda en claro en su auth.json; el kit, cifradas con tu cuenta de Windows
    (DPAPI: solo tu usuario, en este equipo, las descifra) en
    %LOCALAPPDATA%\CriisDevKit\composer-credenciales.txt, nunca en el proyecto
    ni en la carpeta del kit. Se las da a Composer en memoria (la variable
    COMPOSER_AUTH) la consola de PHP (81), preparar el proyecto (82), revisarlo
    (83) y los scripts de Composer (87).

    La clave (o el token) se pregunta siempre, sin que se vea al escribirla:
    no hay parametro para darla, asi no queda en el historial de la consola.

    Un GitLab de la empresa: tu usuario y, como clave, un token personal con
    permiso read_repository; Composer lo lee con git (hace falta Git). Un
    token de GitHub: -Tipo github.

    Sin nada, ensena las guardadas (los servidores y los usuarios, nunca las
    claves) y las que haya en claro en el auth.json de Composer.
.PARAMETER Servidor
    El servidor (repo.empresa.com) o la URL del repositorio, tal cual esta en
    el composer.json.
.PARAMETER Tipo
    basic (usuario y clave: un Nexus, un Satis, un GitLab por git; por
    defecto) o github (un token de github.com).
.PARAMETER Usuario
    El usuario, para basic. Sin el, lo pregunta.
.PARAMETER Path
    Un proyecto: ensena sus repositorios privados y, de los que no tengan
    credenciales, las pregunta.
.PARAMETER Quitar
    Quita la de -Servidor.
.PARAMETER Importar
    Pasa a cifradas las que Composer guardo en claro en su auth.json, y las
    borra de el.
.PARAMETER Lista
    Las guardadas.
.PARAMETER Probar
    Con -Path: prueba cada repositorio privado del proyecto sin pasar por
    Composer: si responde (y si no, por que), si sus credenciales valen y si
    tiene lo de la casa (lo que pide el proyecto y no esta en Packagist).
.EXAMPLE
    .\Set-ComposerAuth.ps1 -Path C:\proyectos\mi-api
.EXAMPLE
    .\Set-ComposerAuth.ps1 -Path C:\proyectos\mi-api -Probar
.EXAMPLE
    .\Set-ComposerAuth.ps1 -Servidor https://nexus.empresa.com/repository/composer/ -Usuario mi.usuario
.EXAMPLE
    .\Set-ComposerAuth.ps1 -Tipo github
.EXAMPLE
    .\Set-ComposerAuth.ps1 -Servidor nexus.empresa.com -Quitar
.EXAMPLE
    .\Set-ComposerAuth.ps1 -Importar
#>
#Requires -Version 5.1

param(
    [string]$Servidor,

    [ValidateSet('basic', 'github')]
    [string]$Tipo = 'basic',

    [string]$Usuario,

    [string]$Path,

    [switch]$Quitar,

    [switch]$Importar,

    [switch]$Lista,

    [switch]$Probar
)

$ErrorActionPreference = "Stop"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-KitTitulo "Credenciales de Composer (repositorios privados)"
Write-Host ""

function Read-ComposerCredencial {
    <# Pregunta lo que falta de la de -Servidor (el usuario, y la clave sin que se vea) y la guarda. $false si se dejo en blanco. #>
    param([string]$Servidor, [string]$Tipo, [string]$Usuario)
    if ($Tipo -eq 'basic' -and [string]::IsNullOrWhiteSpace($Usuario)) {
        $Usuario = Read-KitTexto "Usuario para $Servidor (Intro = dejarlo)"
        if ([string]::IsNullOrWhiteSpace($Usuario)) { return $false }
    }
    $que = if ($Tipo -eq 'github') { 'Token de GitHub' } else { 'Clave (o token)' }
    $clave = Read-KitTexto "$que para $Servidor (no se ve al escribirla)" -Secreto
    if (-not $clave -or $clave.Length -eq 0) { Write-Log "Sin clave: no se guarda nada para $Servidor." "WARN"; return $false }
    $s = Set-ComposerCredencial -Servidor $Servidor -Tipo $Tipo -Usuario $Usuario -Clave $clave
    Write-Log "Guardada la de $s$(if ($Tipo -eq 'basic') { " (usuario $($Usuario.Trim()))" }), cifrada con tu usuario de Windows." "SUCCESS"
    return $true
}

function Write-ComposerGuardadas {
    <# Las guardadas, y las que hay en claro en el auth.json de Composer. Nunca las claves. #>
    $g = @(Get-ComposerCredenciales)
    if (-not $g.Count) { Write-Log "No hay credenciales guardadas." "SUCCESS" }
    foreach ($c in $g) {
        $quien = if ($c.Tipo -eq 'github') { 'token de GitHub' } else { "usuario $($c.Usuario)" }
        Write-Log "$($c.Servidor): $quien (cifrada)"
    }
    $claro = @(Get-ComposerAuthEnClaro)
    if ($claro.Count) {
        Write-Host ""
        Write-Log "En claro en el auth.json de Composer ($(Join-Path $ComposerHome 'auth.json')): $(($claro | ForEach-Object { "$($_.Servidor) ($($_.Tipo))" }) -join ', ')" "WARN"
        Write-Log "  Para pasarlas a cifradas y borrarlas de ahi:  .\bin\env\Set-ComposerAuth.bat -Importar" "WARN"
    }
}

if ($Importar) {
    if (-not @(Get-ComposerAuthEnClaro).Count) { Write-Log "No hay credenciales en claro en el auth.json de Composer: nada que pasar." "SUCCESS"; exit 0 }
    try { $pasadas = @(Import-ComposerAuthEnClaro) }
    catch { Write-Log "No pude leer el auth.json de Composer: $($_.Exception.Message)" "ERROR"; exit 1 }
    if ($pasadas.Count) { Write-Log "Pasadas a cifradas, y borradas del auth.json: $($pasadas -join ', ')" "SUCCESS" }
    $quedan = @(Get-ComposerAuthEnClaro)
    if ($quedan.Count) { Write-Log "Siguen en el auth.json (el kit no sabe guardarlas): $(($quedan | ForEach-Object { "$($_.Servidor) ($($_.Tipo))" }) -join ', ')" "WARN" }
    exit 0
}

if ($Probar) {
    if (-not $Path) { Write-Log "Di el proyecto:  -Path <carpeta> -Probar" "ERROR"; exit 1 }
    $carpeta = Resolve-PhpProyecto -Path $Path; if (-not $carpeta) { exit 1 }
    Write-Host "Proyecto:  $carpeta" -ForegroundColor Gray
    Write-Host ""
    $repos = @(Get-ComposerRepositoriosPrivados -Proyecto $carpeta)
    if (-not $repos.Count) { Write-Log "Su composer.json no usa repositorios privados: nada que probar." "SUCCESS"; exit 0 }
    # Packagist primero, de referencia: si tampoco llegas a el, el problema no es
    # solo el repositorio privado.
    $pk = Test-ComposerRepositorio -Url $ComposerPackagistUrl
    $pkNombre = ([Uri]$ComposerPackagistUrl).Authority
    if ($pk.Responde) { Write-Host "Packagist ($pkNombre): responde (HTTP $($pk.Codigo))" -ForegroundColor Green }
    else { Write-Host "Packagist ($pkNombre): NO responde. $($pk.Fallo.Que)." -ForegroundColor Red }
    Write-Host ""
    # Lo de la casa: lo que pide y no esta en Packagist (es lo que tiene que dar un
    # repositorio privado), preguntado a la vez. Sin Packagist, todo lo que pide.
    $pedidos = @(Get-ComposerPaquetesPedidos -Json ([IO.File]::ReadAllText((Join-Path $carpeta 'composer.json'))))
    $deLaCasa = @($pedidos)
    if ($pk.Responde -and $pedidos.Count) {
        $en = Test-ComposerEnPackagistVarios -Nombres $pedidos
        $deLaCasa = @($pedidos | Where-Object { $en[$_.ToLowerInvariant()] -ne $true })
        if (@($en.Values | Where-Object { $null -eq $_ }).Count) { Write-Log "Packagist no respondio por algunos: se miran en cada repositorio." "WARN"; Write-Host "" }
    }
    $mal = 0
    $probados = @(Test-ComposerRepositoriosDelProyecto -Proyecto $carpeta -Paquetes $deLaCasa)
    foreach ($e in $probados) {
        $r = $e.Repo; $p = $e.Prueba
        Write-Host "$($r.Servidor) ($($r.Tipo)):  $($r.Url)" -ForegroundColor Yellow
        if ($e.NoDescifrada) { Write-Host "  No pude descifrar su credencial (de otro usuario de Windows u otro equipo): vuelve a darla con la 98." -ForegroundColor Yellow }
        if (-not $p.Responde) { $mal++; Write-Host "  responde: NO. $($p.Fallo.Que)." -ForegroundColor Red; Write-Host ""; continue }
        Write-Host "  responde: si (HTTP $($p.Codigo))" -ForegroundColor Green
        switch ($p.Credenciales) {
            'valen'          { Write-Host "  credenciales: valen (usuario $($e.Usuario))" -ForegroundColor Green }
            'no-valen'       { $mal++; Write-Host "  credenciales: NO valen (HTTP $($p.Codigo)): vuelve a darlas con la 98, o tu usuario no tiene permiso en ese servidor." -ForegroundColor Red }
            'faltan'         { $mal++; Write-Host "  credenciales: las pide y no hay guardadas:  .\bin\env\Set-ComposerAuth.bat -Path `"$carpeta`"" -ForegroundColor Red }
            'no-hacen-falta' { Write-Host "  credenciales: no las pide" -ForegroundColor Gray }
            'sin-probar'     { Write-Host "  credenciales: sin probar (va por http: viajarian en claro)" -ForegroundColor Yellow }
        }
        if ($p.Fallo) { $mal++; Write-Host "  $($p.Fallo.Que)." -ForegroundColor Red }
        foreach ($q in @($p.Paquetes)) {
            if ($q.Tiene -eq $true) { Write-Host "  $($q.Nombre): lo tiene" -ForegroundColor Green }
            elseif ($q.Tiene -eq $false) { $mal++; Write-Host "  $($q.Nombre): NO lo tiene" -ForegroundColor Red }
            else { Write-Host "  $($q.Nombre): no se pudo mirar (Composer lo vera al instalar)" -ForegroundColor Gray }
        }
        if ($r.Git) { Write-Host "  (un vcs es un paquete: si entra, Composer lo lee, con git)" -ForegroundColor DarkGray }
        Write-Host ""
    }
    # Que quiere decir, con Packagist de referencia.
    if (-not $pk.Responde) { $mal++ }
    $diagnostico = Get-ComposerDiagnosticoRed -Packagist $pk -Repos $probados
    if ($diagnostico) { Write-Host $diagnostico -ForegroundColor Yellow; Write-Host "" }
    if ($mal) { Write-Log "$mal problema(s). Si un repositorio no responde y tienes la carpeta vendor de otro equipo:  .\bin\start\Start-PhpProject.bat -Path `"$carpeta`" -Copia <esa carpeta>" "WARN" }
    else { Write-Log "Todo responde, y con lo que hace falta." "SUCCESS" }
    exit $(if ($mal) { 1 } else { 0 })
}

if ($Path) {
    $carpeta = Resolve-PhpProyecto -Path $Path; if (-not $carpeta) { exit 1 }
    Write-Host "Proyecto:  $carpeta" -ForegroundColor Gray
    Write-Host ""
    $repos = @(Get-ComposerRepositoriosEstado -Proyecto $carpeta)
    if (-not $repos.Count) { Write-Log "Su composer.json no usa repositorios privados: no le hacen falta credenciales." "SUCCESS"; exit 0 }
    foreach ($r in $repos) {
        $estado = switch ($r.Credencial) { 'cifrada' { 'guardada (cifrada)' } 'en-claro' { 'en claro en el auth.json de Composer (-Importar para cifrarla)' } default { 'sin credenciales' } }
        Write-Log "$($r.Servidor) ($($r.Tipo)): $estado" $(if ($r.Credencial -eq 'cifrada') { 'SUCCESS' } else { 'WARN' })
        if ($r.Http) { Write-Log "  Va por http, sin cifrar: el usuario y la clave viajarian en claro por la red." "WARN" }
        if ($r.Git -and -not $r.HayGit) { Write-Log "  Composer lo lee con git, y git no esta en el PATH:  .\bin\setup\Setup-GitEnv.bat" "WARN" }
    }
    $faltan = @($repos | Where-Object { -not $_.Credencial })
    if ($faltan.Count) {
        Write-Host ""
        foreach ($r in $faltan) { [void](Read-ComposerCredencial -Servidor $r.Servidor -Tipo $(if ($r.Servidor -eq 'github.com') { 'github' } else { 'basic' })) }
    }
    exit 0
}

if ($Servidor -or $Tipo -eq 'github') {
    $s = ConvertTo-ComposerServidor -Texto $(if ($Servidor) { $Servidor } else { 'github.com' })
    if (-not $s) { Write-Log "'$Servidor' no es un servidor (como repo.empresa.com, o su URL)." "ERROR"; exit 1 }
    if ($Quitar) {
        if (-not @(Get-ComposerCredenciales | Where-Object { $_.Servidor -eq $s }).Count) { Write-Log "No habia credenciales guardadas para $($s): nada que quitar." "SUCCESS"; exit 0 }
        [void](Set-ComposerCredencial -Servidor $s -Quitar)
        Write-Log "Quitada la de $s." "SUCCESS"
        exit 0
    }
    try { $ok = Read-ComposerCredencial -Servidor $s -Tipo $Tipo -Usuario $Usuario }
    catch { Write-Log $_.Exception.Message "ERROR"; exit 1 }
    exit $(if ($ok) { 0 } else { 1 })
}

if ($Quitar) { Write-Log "Di de que servidor:  -Servidor <servidor> -Quitar" "ERROR"; exit 1 }
Write-ComposerGuardadas
exit 0
