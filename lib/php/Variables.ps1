#Requires -Version 5.1
<#
    PHP: las variables de entorno de un proyecto (opcion 97).

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

# --------------------------------------------------------------------------
# Una app que lee su configuracion con getenv() (la ruta de su config, la
# clave de la base...) la espera del servidor: el SetEnv de Apache, el -e de
# Docker. Aqui se guardan por proyecto, FUERA de el ($PhpVariablesProyectos), y
# se ponen al servidor (84), la consola (86), los scripts de Composer (87) y
# las pruebas (88).
# --------------------------------------------------------------------------

# Trozos del nombre (separados por _) que dicen que el valor es una clave: se
# guarda cifrado y no se ensena. DB_PASSWORD, APP_KEY, API_TOKEN, MAIL_PASS...
$PhpVariablesSecretas = @('PASS', 'PASSWORD', 'PASSWD', 'PWD', 'SECRET', 'TOKEN', 'KEY', 'APIKEY', 'CLAVE', 'CREDENTIALS', 'CREDENCIALES', 'PRIVATE')

function Test-PhpVariableNombre {
    <#
        Si -Nombre vale para una variable de entorno de un proyecto: letras,
        numeros y _, sin empezar por numero. Ni PATH (el kit pone en el el PHP
        que toca) ni las CRIISDEVKIT_* (son del kit).
    #>
    param([AllowEmptyString()][string]$Nombre)
    if ($Nombre -cnotmatch '^[A-Za-z_][A-Za-z0-9_]*$') { return $false }
    if ($Nombre -eq 'PATH' -or $Nombre -like 'CRIISDEVKIT_*') { return $false }
    return $true
}

function Test-PhpVariableSecreta {
    <#
        Si una variable es una clave: por su nombre (algun trozo de
        $PhpVariablesSecretas), o por su valor: una URL con usuario y clave
        (pgsql://usuario:clave@servidor/base), o algo que LLEVA una clave
        dentro: el JSON de la configuracion de una app ("password": "...", que
        es lo que puede ser la variable de config de un framework) o una cadena de conexion
        (Server=x;Password=y).
    #>
    param([Parameter(Mandatory=$true)][string]$Nombre, [AllowEmptyString()][string]$Valor)
    foreach ($t in ($Nombre.ToUpperInvariant() -split '_')) { if ($PhpVariablesSecretas -contains $t) { return $true } }
    $v = "$Valor"
    if ($v -match '^[A-Za-z][A-Za-z0-9+.-]*://[^/\s:@]+:[^/\s@]+@') { return $true }
    # Una clave dentro: "password": (tambien "dbPassword":), Password=, "pass":...
    # "pass" y "pwd", como palabra suelta: "bypass=" no lo es.
    return ($v -match '(?i)(password|passwd|secret|token|apikey|api_key|clave|contrasena)["'']?\s*[=:]|\b(pass|pwd)["'']?\s*[=:]')
}

function ConvertTo-PhpJsonEnUnaLinea {
    <#
        Un JSON (-Texto, un objeto o una lista) en una linea, sin cambiarle nada
        mas: fuera de las cadenas se quitan los espacios y los saltos; dentro, no
        se toca nada. $null si no es JSON. (ConvertTo-Json de PowerShell 5.1
        cambiaba cosas: <, > y ' salian como <, >, '.)
    #>
    param([AllowEmptyString()][string]$Texto)
    $t = "$Texto".Trim()
    if ($t -notmatch '^[\[{]') { return $null }
    if ($null -eq (ConvertFrom-PhpJson -Texto $t)) { return $null }
    $sb = New-Object System.Text.StringBuilder
    $enCadena = $false; $escapado = $false
    foreach ($c in $t.ToCharArray()) {
        if ($enCadena) {
            [void]$sb.Append($c)
            if ($escapado) { $escapado = $false }
            elseif ($c -eq [char]'\') { $escapado = $true }
            elseif ($c -eq [char]'"') { $enCadena = $false }
        }
        elseif ($c -eq [char]'"') { $enCadena = $true; [void]$sb.Append($c) }
        elseif (-not [char]::IsWhiteSpace($c)) { [void]$sb.Append($c) }
    }
    return $sb.ToString()
}

function Get-PhpVariableDeArchivo {
    <#
        El valor de una variable leido de -Ruta. Un JSON (la configuracion de una
        app: un config.json en varias lineas) se deja en una
        (ConvertTo-PhpJsonEnUnaLinea); otra cosa tiene que ser ya una sola
        linea. Asi se da una variable de config que sea el JSON entero: pegado en la
        pregunta, la consola solo leia su primera linea.
    #>
    param([Parameter(Mandatory=$true)][string]$Ruta)
    $r = $Ruta.Trim().Trim('"')
    if (-not (Test-Path -LiteralPath $r -PathType Leaf)) { throw "No existe el archivo: $r" }
    # ReadAllText ya quita el BOM de un UTF-8 con BOM (el Bloc de notas los guarda asi).
    $t = [IO.File]::ReadAllText($r).Trim()
    if (-not $t) { throw "El archivo esta vacio: $r" }
    $json = ConvertTo-PhpJsonEnUnaLinea -Texto $t
    if ($json) { $t = $json }
    elseif ($t -match "[`r`n]") { throw "$r no es JSON y tiene varias lineas: una variable de entorno va en una." }
    # Windows no deja una variable de entorno mas larga.
    if ($t.Length -gt 32000) { throw "$r es demasiado largo para una variable de entorno ($($t.Length) caracteres; el maximo ronda 32000)." }
    return $t
}

function Get-PhpVariablesGuardadas {
    <#
        Todas las guardadas, de todos los proyectos: Proyecto, Nombre, Guardado
        (el valor tal cual esta en el archivo) y Secreta (va cifrada). Lo que no
        tenga esa forma se ignora.
    #>
    param([string]$Archivo = $PhpVariablesProyectos)
    if (-not (Test-Path -LiteralPath $Archivo -PathType Leaf)) { return @() }
    return @([IO.File]::ReadAllLines($Archivo) | ForEach-Object {
        $c = @($_ -split "`t", 3)
        if ($c.Count -eq 3 -and $c[0].Trim() -and (Test-PhpVariableNombre -Nombre $c[1]) -and $c[2]) {
            [PSCustomObject]@{ Proyecto = $c[0].Trim(); Nombre = $c[1]; Guardado = $c[2]; Secreta = $c[2].StartsWith('dpapi:') }
        }
    })
}

function Get-PhpVariablesDelProyecto {
    <#
        Las de la carpeta -Proyecto, en el orden en que se guardaron. La carpeta
        se compara sin la barra del final y sin distinguir mayusculas, como
        Windows (igual que las lineas fijadas).
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [string]$Archivo = $PhpVariablesProyectos)
    $k = $Proyecto.Trim().Trim('"').TrimEnd('\')
    return @(Get-PhpVariablesGuardadas -Archivo $Archivo | Where-Object { $_.Proyecto.TrimEnd('\') -eq $k })
}

function Protect-PhpClave {
    <#
        Una clave, cifrada para guardarla: "dpapi:" y lo que da
        ConvertFrom-SecureString (DPAPI: solo la descifra el mismo usuario de
        Windows en el mismo equipo, con Get-PhpVariableValor). De -Texto, o de
        -Seguro si se pregunto sin ensenarla. La usan las variables (97), las
        conexiones (97 b) y las credenciales de Composer (98): se cifraba a mano
        en cada una.
    #>
    param([AllowEmptyString()][string]$Texto, [Security.SecureString]$Seguro)
    if (-not $Seguro) { $Seguro = ConvertTo-SecureString -String $Texto -AsPlainText -Force }
    return 'dpapi:' + (ConvertFrom-SecureString -SecureString $Seguro)
}

function Get-PhpVariableValor {
    <#
        El valor de una guardada: tal cual, o descifrado si es una clave
        (Protect-PhpClave). $null si no se puede descifrar: DPAPI solo deja al
        mismo usuario de Windows en el mismo equipo (el archivo copiado a otro no
        sirve, y es lo que se busca).
    #>
    param([Parameter(Mandatory=$true)][string]$Guardado)
    if (-not $Guardado.StartsWith('dpapi:')) { return $Guardado }
    $bstr = [IntPtr]::Zero
    try {
        $ss = ConvertTo-SecureString -String $Guardado.Substring(6) -ErrorAction Stop
        $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($ss)
        return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    }
    catch { return $null }
    finally { if ($bstr -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) } }
}

function Set-PhpVariableDelProyecto {
    <#
        Guarda -Nombre para la carpeta -Proyecto (la de antes con ese nombre, si
        la habia, se sustituye), o la quita con -Quitar; -Quitar sin -Nombre
        quita todas las del proyecto. Sin ninguna, el archivo se borra.

        El valor, en -Valor, o en -ValorSeguro si se pregunto sin ensenarlo. Va
        cifrado (DPAPI) si viene en -ValorSeguro, con -Secreta, o si parece una
        clave (Test-PhpVariableSecreta). Una variable de entorno es una linea:
        sin saltos ni tabuladores. Y vacia no existe (Windows la borra).
        Devuelve si se guardo cifrada.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [string]$Nombre,
        [AllowEmptyString()][string]$Valor,
        [Security.SecureString]$ValorSeguro,
        [switch]$Secreta,
        [switch]$Quitar,
        [string]$Archivo = $PhpVariablesProyectos
    )
    $k = $Proyecto.Trim().Trim('"').TrimEnd('\')
    if (-not $Quitar -or $Nombre) {
        if (-not (Test-PhpVariableNombre -Nombre $Nombre)) { throw "'$Nombre' no vale como nombre de variable: letras, numeros y _ (ni PATH ni CRIISDEVKIT_...)." }
    }
    $cifrada = $false
    if (-not $Quitar) {
        if ($ValorSeguro) {
            if ($ValorSeguro.Length -eq 0) { throw "El valor de $Nombre esta vacio: para quitarla, -Quitar." }
            $guardado = Protect-PhpClave -Seguro $ValorSeguro; $cifrada = $true
        }
        else {
            if ([string]::IsNullOrEmpty($Valor)) { throw "El valor de $Nombre esta vacio: para quitarla, -Quitar." }
            if ($Valor -match "[`t`r`n]") { throw "El valor de $Nombre lleva saltos de linea o tabuladores: una variable de entorno va en una linea." }
            if ($Secreta -or (Test-PhpVariableSecreta -Nombre $Nombre -Valor $Valor)) { $guardado = Protect-PhpClave -Texto $Valor; $cifrada = $true }
            else { $guardado = $Valor }
        }
    }
    $lineas = @(Get-PhpVariablesGuardadas -Archivo $Archivo |
        Where-Object { -not ($_.Proyecto.TrimEnd('\') -eq $k -and (-not $Nombre -or $_.Nombre -eq $Nombre)) } |
        ForEach-Object { "$($_.Proyecto)`t$($_.Nombre)`t$($_.Guardado)" })
    if (-not $Quitar) { $lineas += "$k`t$Nombre`t$guardado" }
    if (-not $lineas.Count) { Remove-Item -LiteralPath $Archivo -Force -ErrorAction SilentlyContinue; return $cifrada }
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    [IO.File]::WriteAllText($Archivo, (($lineas -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
    return $cifrada
}

function Use-PhpVariablesDelProyecto {
    <#
        Pone las variables de -Proyecto en este proceso, y con eso en lo que
        lance (el php del servidor, de la consola, de las pruebas): nada se
        escribe en el entorno del usuario. Cuenta en una linea cuales (sus
        nombres, nunca sus valores) y devuelve los nombres que puso.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [string]$Archivo = $PhpVariablesProyectos)
    $puestas = @(); $rotas = @()
    foreach ($v in @(Get-PhpVariablesDelProyecto -Proyecto $Proyecto -Archivo $Archivo)) {
        $valor = Get-PhpVariableValor -Guardado $v.Guardado
        if ($null -eq $valor) { $rotas += $v.Nombre; continue }
        [Environment]::SetEnvironmentVariable($v.Nombre, $valor, 'Process')
        $puestas += $v.Nombre
    }
    if ($puestas.Count) { Write-Host "Variables del proyecto (97): $($puestas -join ', ')" -ForegroundColor DarkGray }
    if ($rotas.Count) {
        Write-Host "No pude descifrar $($rotas -join ', '): se guardaron con otro usuario de Windows o en otro equipo. Vuelve a darlas con la 97." -ForegroundColor Yellow
    }
    return $puestas
}
