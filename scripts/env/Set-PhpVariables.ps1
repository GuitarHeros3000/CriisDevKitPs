<#
.SYNOPSIS
    Set-PhpVariables.ps1 - Las variables de entorno de un proyecto PHP (la ruta de su configuracion, sus claves...), guardadas fuera de su repositorio.
.DESCRIPTION
    Una app que lee su configuracion con getenv() (APP_CONFIG con la ruta de su
    config, DB_PASSWORD...) la espera del servidor: el SetEnv de Apache, el -e
    de Docker. Aqui se guardan por proyecto, en el kit
    (%LOCALAPPDATA%\CriisDevKit\php-variables.txt), y NO en el proyecto: en su
    repositorio no entra nada. Las ponen el servidor (84), la consola del
    framework (86), los scripts de Composer (87) y las pruebas (88), solo para
    ellos: el entorno de tu usuario no cambia.

    Las que son claves (su nombre lleva PASSWORD, SECRET, TOKEN, KEY..., o su
    valor es una URL con usuario y clave) se guardan cifradas con tu cuenta de
    Windows (DPAPI: solo tu usuario, en este equipo, las descifra) y nunca se
    ensenan. -Secreta hace lo mismo con cualquier otra.

    Sin -Nombre, ensena las del proyecto (las claves, sin su valor).
.PARAMETER Path
    La carpeta del proyecto. Por defecto, la actual.
.PARAMETER Nombre
    La variable: letras, numeros y _ (p. ej. APP_CONFIG).
.PARAMETER Valor
    Su valor, en una linea. Sin -Valor, lo pregunta (sin que se vea al
    escribirlo, si es una clave): asi no queda en el historial de la consola.
    A la pregunta se puede contestar @ruta, y se lee de ese archivo (como
    -DesdeArchivo).
.PARAMETER DesdeArchivo
    El valor, leido de un archivo: un JSON (la configuracion entera de la app,
    p. ej. su config.json) se deja en una linea sin cambiarle nada; otra cosa
    tiene que ser una sola linea. Si lleva claves dentro ("password": ...), se
    guarda cifrada.
.PARAMETER Secreta
    Guardarla cifrada y no ensenarla aunque no lo parezca.
.PARAMETER Quitar
    Quita -Nombre; sin -Nombre, todas las del proyecto.
.PARAMETER Lista
    Los proyectos con variables guardadas, y sus nombres.
.EXAMPLE
    .\Set-PhpVariables.ps1 -Path C:\proyectos\mi-api -Nombre APP_CONFIG -Valor C:\config\mi-api.json
.EXAMPLE
    .\Set-PhpVariables.ps1 -Path C:\proyectos\mi-api -Nombre DB_PASSWORD
.EXAMPLE
    .\Set-PhpVariables.ps1 -Path C:\proyectos\mi-api -Nombre APP_CONFIG -DesdeArchivo C:\config\mi-api.json
.EXAMPLE
    .\Set-PhpVariables.ps1 -Path C:\proyectos\mi-api
.EXAMPLE
    .\Set-PhpVariables.ps1 -Path C:\proyectos\mi-api -Nombre APP_CONFIG -Quitar
.EXAMPLE
    .\Set-PhpVariables.ps1 -Lista
#>
#Requires -Version 5.1

param(
    [string]$Path,

    [string]$Nombre,

    [string]$Valor,

    [string]$DesdeArchivo,

    [switch]$Secreta,

    [switch]$Quitar,

    [switch]$Lista
)

$ErrorActionPreference = "Stop"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

Write-KitTitulo "Variables de entorno de un proyecto PHP"
Write-Host ""

if ($Lista) {
    $todas = @(Get-PhpVariablesGuardadas)
    if (-not $todas.Count) { Write-Log "Ningun proyecto tiene variables guardadas." "SUCCESS"; exit 0 }
    foreach ($g in @($todas | Group-Object { $_.Proyecto.TrimEnd('\').ToLowerInvariant() })) {
        $p = $g.Group[0].Proyecto
        $nombres = ($g.Group | ForEach-Object { if ($_.Secreta) { "$($_.Nombre) (cifrada)" } else { $_.Nombre } }) -join ', '
        $nota = if (-not (Test-Path -LiteralPath $p -PathType Container)) { '   (la carpeta ya no existe)' } else { '' }
        Write-Log "$($p): $nombres$nota" $(if ($nota) { 'WARN' } else { 'INFO' })
    }
    exit 0
}

$carpeta = Resolve-PhpProyecto -Path $Path; if (-not $carpeta) { exit 1 }
Write-Host "Proyecto:  $carpeta" -ForegroundColor Gray
Write-Host ""

$Nombre = "$Nombre".Trim()
if ($Nombre -and -not (Test-PhpVariableNombre -Nombre $Nombre)) {
    Write-Log "'$Nombre' no vale como nombre de variable: letras, numeros y _, sin empezar por numero (ni PATH ni CRIISDEVKIT_...)." "ERROR"
    exit 1
}

if ($Quitar) {
    $habia = @(Get-PhpVariablesDelProyecto -Proyecto $carpeta | Where-Object { -not $Nombre -or $_.Nombre -eq $Nombre })
    if (-not $habia.Count) { Write-Log "Este proyecto no tenia $(if ($Nombre) { $Nombre } else { 'variables guardadas' }): nada que quitar." "SUCCESS"; exit 0 }
    $null = Set-PhpVariableDelProyecto -Proyecto $carpeta -Nombre $Nombre -Quitar
    Write-Log "Quitada$(if ($habia.Count -gt 1) { 's' }): $(($habia | ForEach-Object { $_.Nombre }) -join ', ')." "SUCCESS"
    exit 0
}

if ($DesdeArchivo -and -not $Nombre) { Write-Log "Di que variable:  -Nombre <NOMBRE> -DesdeArchivo <ruta>" "ERROR"; exit 1 }

if ($Nombre) {
    $plano = $null
    $deArchivo = $null
    try {
        if ($DesdeArchivo) {
            $deArchivo = $DesdeArchivo.Trim().Trim('"')
            $plano = Get-PhpVariableDeArchivo -Ruta $deArchivo
            $cifrada = Set-PhpVariableDelProyecto -Proyecto $carpeta -Nombre $Nombre -Valor $plano -Secreta:$Secreta
        }
        elseif ($PSBoundParameters.ContainsKey('Valor')) {
            $plano = $Valor
            $cifrada = Set-PhpVariableDelProyecto -Proyecto $carpeta -Nombre $Nombre -Valor $Valor -Secreta:$Secreta
        }
        elseif ($Secreta -or (Test-PhpVariableSecreta -Nombre $Nombre)) {
            # Una clave se pregunta sin que se vea, y no pasa nunca a texto aqui.
            $ss = Read-Host -Prompt "Valor de $Nombre (no se ve al escribirlo)" -AsSecureString
            $cifrada = Set-PhpVariableDelProyecto -Proyecto $carpeta -Nombre $Nombre -ValorSeguro $ss
        }
        else {
            $plano = Read-Host -Prompt "Valor de $Nombre (o @ruta, para leerlo de un archivo)"
            # @ruta: de un archivo, como -DesdeArchivo (un config.json no cabe en una linea).
            if ($plano -match '^\s*@(.+)$') { $deArchivo = $Matches[1].Trim().Trim('"'); $plano = Get-PhpVariableDeArchivo -Ruta $deArchivo }
            $cifrada = Set-PhpVariableDelProyecto -Proyecto $carpeta -Nombre $Nombre -Valor $plano
        }
    }
    catch { Write-Log $_.Exception.Message "ERROR"; exit 1 }
    $origen = if ($deArchivo) { " desde $deArchivo ($($plano.Length) caracteres, en una linea)" } else { '' }
    if ($cifrada) { Write-Log "$Nombre guardada$origen, cifrada con tu usuario de Windows: no se ensena." "SUCCESS" }
    else {
        Write-Log "$Nombre guardada$origen." "SUCCESS"
        # Lo mas comun: la ruta de la configuracion de la app. Si no existe, la app no arrancara.
        if ($plano -match '^([A-Za-z]:\\|\\\\)' -and -not (Test-Path -LiteralPath $plano)) {
            Write-Log "  Esa ruta no existe (todavia): la app no la encontrara." "WARN"
        }
    }
    Write-Log "  La ponen el servidor (84), la consola (86), los scripts de Composer (87) y las pruebas (88) de este proyecto."
    Write-Host ""
}

# Las que tiene ahora el proyecto (las claves, sin su valor).
$vars = @(Get-PhpVariablesDelProyecto -Proyecto $carpeta)
if (-not $vars.Count) {
    Write-Log "Este proyecto no tiene variables guardadas." "SUCCESS"
    Write-Log "  Para poner una:  .\bin\env\Set-PhpVariables.bat -Path `"$carpeta`" -Nombre APP_CONFIG -Valor C:\config\app.json"
    exit 0
}
$ancho = (@($vars | ForEach-Object { $_.Nombre.Length }) | Measure-Object -Maximum).Maximum + 1
foreach ($v in $vars) {
    # Una larga (un JSON en una linea), recortada: entera no se leeria.
    $muestra = if ($v.Secreta) { '(cifrada; no se ensena)' }
               elseif ($v.Guardado.Length -gt 80) { "$($v.Guardado.Substring(0, 60))... ($($v.Guardado.Length) caracteres)" }
               else { $v.Guardado }
    Write-Log "$(Format-KitColumna -Texto $v.Nombre -Ancho $ancho)= $muestra"
}
exit 0
