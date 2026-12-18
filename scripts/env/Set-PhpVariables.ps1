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
.PARAMETER Conexiones
    Las conexiones a base de datos de su config.json (servidor, puerto, base,
    usuario y clave de cada una): las pregunta (Intro deja la que tiene; la
    clave, sin que se vea), las recuerda (las claves, cifradas) y las escribe en
    su config.json con una copia. Si su codigo lee una seccion que no esta, la
    ofrece crear. Las claves nunca se ensenan.
.PARAMETER Deshacer
    Con -Conexiones: deja su config.json como estaba.
.EXAMPLE
    .\Set-PhpVariables.ps1 -Path C:\proyectos\mi-api -Conexiones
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

    [switch]$Lista,

    [switch]$Conexiones,

    [switch]$Deshacer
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

# --------------------------------------------------------------------------
# Las conexiones a base de datos de su config.json (b en el menu)
# --------------------------------------------------------------------------
if ($Conexiones) {
    if ($Deshacer) {
        $hechos = @(Restore-PhpAdaptacionTodas -Carpeta $carpeta -Base $PhpConexionesCopias)
        foreach ($d in $hechos) { foreach ($a in @($d.CambiadosDespues)) { Write-Host "  NO tocado, lo cambiaste despues: $a  (su copia: $($d.Copia))" -ForegroundColor Yellow } }
        if (@($hechos | Where-Object { @($_.Borrados).Count }).Count) { Write-Log "No tenia config.json: se quita el que le hizo el kit al escribirle las conexiones." "SUCCESS" }
        elseif ($hechos.Count) { Write-Log "Su config.json, como estaba antes de escribirle las conexiones." "SUCCESS" }
        else { Write-Log "El kit no le habia escrito conexiones a su config.json: nada que deshacer." "SUCCESS" }
        exit 0
    }
    $con = Get-PhpConexionesDelProyecto -Proyecto $carpeta
    if ($con.Error -and $con.Error -ne 'no tiene config.json') { Write-Log "$(Split-Path -Leaf $carpeta): $($con.Error)." "ERROR"; exit 1 }
    # Lo demas que lee su codigo de su config.json no son conexiones: aqui no se
    # pregunta (una URL, un texto), se dice que falta o que no encaja, y donde.
    $avisos = @(Get-PhpConfigAvisos -Conexiones $con)
    foreach ($a in $avisos) { Write-Host $a.Texto -ForegroundColor $(if ($a.Grave) { 'Red' } else { 'Yellow' }) }
    if ($avisos.Count) { Write-Host "  Eso no es una conexion: se cambia a mano en su config.json." -ForegroundColor Gray; Write-Host "" }
    $guardadas = Get-PhpConexionesGuardadas -Proyecto $carpeta
    # Las que lee su codigo y no estan: se ofrecen crear, con los cinco campos.
    $secciones = @($con.Secciones | ForEach-Object { [PSCustomObject]@{ Nombre = $_.Nombre; Campos = $_.Campos; Valores = $_.Valores } })
    foreach ($n in @($con.Faltan)) {
        if (Read-KitSiNo "Su codigo lee la seccion '$n' de su config.json, y no esta. Crearla como conexion (servidor, puerto, base, usuario y clave)? [s/N]") { $secciones +=[PSCustomObject]@{ Nombre = $n; Campos = $PhpConexionCampos; Valores = [ordered]@{} } }
    }
    if (-not $secciones.Count) { Write-Log "Su config.json no tiene conexiones a base de datos (secciones con dbname, username o password)." "WARN"; exit 0 }
    Write-Host "Intro deja lo que tiene (o lo que contestaste la ultima vez); la clave no se ve al escribirla." -ForegroundColor Gray
    $valores = @{}; $resumen = @()
    foreach ($s in $secciones) {
        Write-Host ""
        Write-Host "Conexion '$($s.Nombre)':" -ForegroundColor Yellow
        $valores[$s.Nombre] = [ordered]@{}
        foreach ($c in $s.Campos) {
            $actual = "$($s.Valores[$c])"
            $recordado = $guardadas["$($s.Nombre)|$c"]
            $propuesto = if ($recordado) { $recordado } else { $actual }
            if ($c -eq 'password') {
                $estado = if ($recordado) { 'la que contestaste' } elseif ($actual) { 'la que tiene' } else { 'vacia' }
                $ss = Read-KitTexto "  password (no se ve; Intro = $estado)" -Secreto
                $nuevo = if ($ss -and $ss.Length) { (New-Object System.Net.NetworkCredential('', $ss)).Password } else { $propuesto }
            }
            else {
                $r = Read-KitTexto "  $c [$propuesto]"
                $nuevo = if ($r) { $r } else { $propuesto }
            }
            if ($nuevo -ne $actual) {
                $valores[$s.Nombre][$c] = $nuevo
                $resumen += "  $($s.Nombre).$c" + $(if ($c -eq 'password') { ': cambiada' } else { ": $(if ($actual) { $actual } else { '(vacio)' }) -> $nuevo" })
            }
            if ($nuevo) { Set-PhpConexionGuardada -Proyecto $carpeta -Seccion $s.Nombre -Campo $c -Valor $nuevo }
            $nuevo = $null; $ss = $null
        }
        if (-not $valores[$s.Nombre].Count) { $valores.Remove($s.Nombre) }
    }
    Write-Host ""
    if (-not $valores.Count) { Write-Log "Su config.json ya tiene eso: nada que escribir." "SUCCESS"; exit 0 }
    Write-Host "Se escribe en su config.json (solo en tu copia: no lo subas, lleva claves):" -ForegroundColor Yellow
    $resumen | ForEach-Object { Write-Host $_ -ForegroundColor White }
    # Antes de escribir: si el servidor de cada una contesta (el usuario y la
    # clave no se prueban). Avisa; escribirlo lo decides tu.
    foreach ($alcance in @(Test-PhpConexionesAEscribir -Secciones $secciones -Valores $valores -Motores @(Get-PhpMotoresDelCodigo -Proyecto $carpeta))) {
        if ($alcance.EnPuerto) { Write-Host "  $($alcance.Seccion): $($alcance.Servidor) contesta en el puerto $($alcance.EnPuerto) (el usuario y la clave no se prueban)." -ForegroundColor Green }
        else { Write-Host "  $($alcance.Seccion): $($alcance.Servidor) NO contesta en el puerto $($alcance.Puertos -join ' ni en el ')$(if ($alcance.Instancia) { " (es la instancia $($alcance.Instancia): puede estar en otro puerto)" }). Revisa la IP y el puerto (o la VPN); se puede escribir igual." -ForegroundColor Yellow }
    }
    if (-not (Read-KitSiNo '  Escribirlo? Se guarda una copia para deshacerlo (97, b d) [s/N]')) { Write-Log "Sin escribir (lo que contestaste se recuerda para la proxima)." "INFO"; exit 0 }
    $f = Join-Path $carpeta 'config.json'
    $bytes = if (Test-Path -LiteralPath $f -PathType Leaf) { [IO.File]::ReadAllBytes($f) } else { [byte[]]@() }
    $bom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    $texto = (New-Object System.Text.UTF8Encoding($false)).GetString($bytes, $(if ($bom) { 3 } else { 0 }), $bytes.Length - $(if ($bom) { 3 } else { 0 }))
    $nuevoTexto = Get-PhpConfigConConexiones -Texto $texto -Valores $valores
    $copia = Invoke-PhpArchivoConCopia -Carpeta $carpeta -Archivo 'config.json' -Texto $nuevoTexto.Texto -Base $PhpConexionesCopias -ConBom:$bom
    $valores = $null
    Write-Log "Escritas en su config.json$(if ($nuevoTexto.Reescrito) { ' (reescrito entero, ordenado: habia que crear secciones)' }). Para dejarlo como estaba: la 97 y 'b d'." "SUCCESS"
    exit 0
}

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
