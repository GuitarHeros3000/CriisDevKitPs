#Requires -Version 5.1
<#
    Registro en archivo y en consola

    Parte de lib\Common.ps1, que es quien carga este archivo. No se toma
    por separado: los scripts siguen haciendo un unico dot-source de
    Common.ps1 y no se enteran de esta division.
#>

# --------------------------------------------------------------------------
# Registro en archivo
# --------------------------------------------------------------------------
#
# Se usa Start-Transcript y no un append dentro de Write-Log por una razon
# concreta: Doctor imprime con Write-Host casi todo (39 llamadas frente a 3 de
# Write-Log), asi que enganchar solo Write-Log dejaria el registro vacio justo en
# el caso que mas importa, que es mandarle el diagnostico a IT. El transcript
# captura toda la salida de consola sin tocar ni una de las 300 llamadas del kit.

$KitLogDir = Join-Path $env:LOCALAPPDATA "CriisDevKit\logs"

# Eran 20, y se quedaba corto de largo. Un solo rato de trabajo -instalar cuatro
# runtimes, comprobar con Doctor, desinstalar- se come esos 20 y borra todo lo
# anterior: al intentar auditar que comandos se habian ejecutado, el historial
# solo cubria los ultimos 25 minutos y no servia para nada.
#
# 200 archivos son unos pocos MB y cubren semanas de uso normal. El limite sigue
# siendo por CANTIDAD y no por antiguedad, para que la carpeta no pueda crecer
# sin tope aunque el kit se use en bucle desde un script.
$script:KitLogsToKeep = 200

# Los informes para un ticket: el del Doctor (-Report, -Json) y el de una app de
# Android (opcion 64). Se guardan los 20 ultimos de cada tipo: no se hacen cada
# dia, y uno de Android con el bugreport son decenas de MB.
$KitInformesDir     = Join-Path $env:LOCALAPPDATA "CriisDevKit\informes"
$KitInformesGuardar = 20

function Remove-KitArchivosViejos {
    <#
        Deja en -Carpeta los -Dejar archivos mas recientes (por fecha de
        modificacion) de los que se llaman como -Patron, una expresion regular
        sobre el nombre, y borra los demas. Solo los que el kit nombra asi: lo que
        el usuario deje en la carpeta no se toca. Lo que no se puede borrar
        (abierto) se queda para la proxima. Devuelve cuantos borro.

        Lo usan el registro (los 200 ultimos .log) y los informes.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Carpeta,
        [Parameter(Mandatory=$true)][string]$Patron,
        [Parameter(Mandatory=$true)][int]$Dejar
    )
    $n = 0
    $viejos = @(Get-ChildItem -LiteralPath $Carpeta -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match $Patron } | Sort-Object LastWriteTime -Descending | Select-Object -Skip $Dejar)
    foreach ($f in $viejos) {
        try { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop; $n++ } catch { }
    }
    return $n
}

function Get-KitCopiaLibre {
    <#
        Donde guardar una copia nueva en -Carpeta: -Nombre (que lleva la fecha y
        la hora) con su -Extension y, si ya hay una que se llama asi, -002, -003...
        Las copias de antes de cambiar algo se nombraban por el segundo: dos en el
        mismo segundo (dos carpetas que se llaman igual, o dos cambios seguidos)
        compartian copia, la segunda pisaba la primera y esa ya no se podia
        deshacer. Con tres cifras, las de despues ordenan despues por el nombre.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Carpeta,
        [Parameter(Mandatory=$true)][string]$Nombre,
        [string]$Extension = ''
    )
    $ruta = Join-Path $Carpeta ($Nombre + $Extension)
    for ($n = 2; Test-Path -LiteralPath $ruta; $n++) { $ruta = Join-Path $Carpeta ('{0}-{1:000}{2}' -f $Nombre, $n, $Extension) }
    return $ruta
}

function Remove-OldKitLogs {
    try { [void](Remove-KitArchivosViejos -Carpeta $KitLogDir -Patron '\.log$' -Dejar $script:KitLogsToKeep) }
    catch {
        # La rotacion nunca debe impedir que el registro se haya abierto.
    }
}

# --------------------------------------------------------------------------
# Lo que el kit guarda en %LOCALAPPDATA%\CriisDevKit
# --------------------------------------------------------------------------
#
# Que es cada cosa y si se puede borrar sin perder nada (Regenerable: se vuelve
# a bajar o a calcular cuando haga falta). Lo usa Doctor para decir cuanto ocupa
# y, con -Fix, liberar lo regenerable. Lo que no esta aqui (ajustes del kit en
# archivos sueltos, la CA de la empresa...) va junto como "lo demas" y nunca se
# borra. Una carpeta nueva del kit tiene que entrar aqui: lo vigila una prueba.
#
# Aparte: lo que es TUYO (tus telefonos, tus bases de datos, tus archivos de antes
# del estilo). Al desinstalar todo, cada una se pregunta por separado, con su
# tamano en {0}, y nunca va en "lo demas". Paso: las bases de MariaDB se borraban
# al contestar si a "la cache, el registro, los informes y lo demas".
$KitDatosDir = Join-Path $env:LOCALAPPDATA 'CriisDevKit'
$KitDatosLocales = @(
    [PSCustomObject]@{ Nombre = 'descargas';           Que = 'Cache de descargas';        Nota = 'se vuelve a bajar si hace falta';                     Regenerable = $true }
    [PSCustomObject]@{ Nombre = 'android-index-cache'; Que = 'Indice del SDK de Android'; Nota = 'se vuelve a bajar';                                   Regenerable = $true }
    [PSCustomObject]@{ Nombre = 'android-apk-badging'; Que = 'Lo leido de cada APK';      Nota = 'se vuelve a leer';                                    Regenerable = $true }
    [PSCustomObject]@{ Nombre = 'cacert-cache';        Que = 'Certificados raiz de PHP';  Nota = 'se vuelven a bajar';                                  Regenerable = $true }
    [PSCustomObject]@{ Nombre = 'estilo-cache';        Que = 'Cache del estilo de PHP';   Nota = 'se vuelve a calcular (91)';                           Regenerable = $true }
    [PSCustomObject]@{ Nombre = 'php-cobertura';       Que = 'Informes de cobertura';     Nota = 'se rehacen al medirla otra vez (88)';                 Regenerable = $true }
    [PSCustomObject]@{ Nombre = 'android-avd';         Que = 'Telefonos virtuales';       Nota = 'tuyos, con sus apps y datos (se borran desde la 71)'; Regenerable = $false; Aparte = 'los telefonos virtuales ({0}, con sus apps y sus datos)' }
    [PSCustomObject]@{ Nombre = 'android-keystore';    Que = 'Clave de firma de pruebas'; Nota = 'la de las APK que firmo el kit (73)';                 Regenerable = $false }
    [PSCustomObject]@{ Nombre = 'kit-anterior';        Que = 'Version anterior del kit';  Nota = 'para volver atras';                                   Regenerable = $false }
    [PSCustomObject]@{ Nombre = 'logs';                Que = 'Registro de ejecuciones';   Nota = 'los 200 ultimos';                                     Regenerable = $false }
    [PSCustomObject]@{ Nombre = 'informes';            Que = 'Informes para tickets';     Nota = 'los 20 ultimos de cada tipo';                         Regenerable = $false }
    [PSCustomObject]@{ Nombre = 'path-backups';        Que = 'Copias del PATH';           Nota = 'una por cada cambio';                                 Regenerable = $false }
    [PSCustomObject]@{ Nombre = 'estilo-copias';       Que = 'Copias de antes del estilo'; Nota = 'tus archivos antes de arreglarlos (91)';             Regenerable = $false; Aparte = 'las copias de tus archivos de antes de arreglar el estilo ({0})' }
    [PSCustomObject]@{ Nombre = 'adaptar-copias';      Que = 'Copias de antes de adaptar'; Nota = 'tus archivos antes de adaptarlos (83, -Deshacer)';   Regenerable = $false; Aparte = 'las copias de tus archivos de antes de adaptar el codigo ({0}; sin ellas no se puede deshacer)' }
    [PSCustomObject]@{ Nombre = 'mariadb-datos';       Que = 'Bases de datos de MariaDB'; Nota = 'tus datos (93 y 94); no se borran nunca solos';      Regenerable = $false; Aparte = 'tus bases de datos de MariaDB ({0}; borradas no se recuperan)' }
    [PSCustomObject]@{ Nombre = 'mariadb-copias';      Que = 'Copias de tus bases';       Nota = 'las de antes de importar un .sql (94), las 10 ultimas'; Regenerable = $false; Aparte = 'las copias de tus bases de antes de importar ({0})' }
    [PSCustomObject]@{ Nombre = 'env-copias';          Que = 'Copias de tus .env';        Nota = 'los de antes de escribirles la conexion (94); llevan claves'; Regenerable = $false; Aparte = 'las copias de tus .env de antes de escribirles la conexion ({0}; llevan claves)' }
    [PSCustomObject]@{ Nombre = 'conexiones-copias';   Que = 'Copias de tus config.json'; Nota = 'los de antes de escribirles las conexiones (97); llevan claves'; Regenerable = $false; Aparte = 'las copias de tus config.json de antes de escribirles las conexiones ({0}; llevan claves)' }
)

function Get-KitCarpetaGuardada {
    <#
        La carpeta que se apunto en -Archivo (el ultimo proyecto de Android, el de
        PHP...), si sigue existiendo; si no, $null. Lo comparten
        Get-AndroidLastProject, Get-PhpLastProject y la pantalla principal del
        menu, que no carga sus librerias para pintarse.
    #>
    param([Parameter(Mandatory=$true)][string]$Archivo)
    if (-not (Test-Path -LiteralPath $Archivo)) { return $null }
    $r = ([IO.File]::ReadAllText($Archivo)).Trim()
    if ($r -and (Test-Path -LiteralPath $r -PathType Container)) { return $r }
    return $null
}

function Get-KitTamano {
    <# Lo que ocupa un archivo, o una carpeta con todo lo que lleva dentro, en bytes. #>
    param([Parameter(Mandatory=$true)][string]$Ruta)
    return [long](@(Get-ChildItem -LiteralPath $Ruta -Recurse -File -Force -ErrorAction SilentlyContinue) | Measure-Object -Property Length -Sum).Sum
}

function Format-KitTamano {
    <# Un tamano para leerlo: 7,7 GB, 550 MB, 12 KB. #>
    param([long]$Bytes)
    if ($Bytes -ge 1GB) { return ('{0:N1} GB' -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ('{0:N0} MB' -f ($Bytes / 1MB)) }
    return ('{0:N0} KB' -f [math]::Ceiling($Bytes / 1KB))
}

function Get-KitDatosLocales {
    <#
        Lo que hay en -Base (la carpeta del kit en %LOCALAPPDATA%): una fila por
        cosa de $KitDatosLocales que exista, con Nombre, Que, Nota, Regenerable,
        Aparte, Ruta y Bytes; y una ultima, "Lo demas", con lo que no esta en la lista.
    #>
    param([string]$Base = $KitDatosDir)
    if (-not (Test-Path -LiteralPath $Base)) { return @() }
    $filas = @()
    foreach ($c in $KitDatosLocales) {
        $ruta = Join-Path $Base $c.Nombre
        if (-not (Test-Path -LiteralPath $ruta)) { continue }
        $filas += [PSCustomObject]@{ Nombre = $c.Nombre; Que = $c.Que; Nota = $c.Nota; Regenerable = $c.Regenerable; Aparte = $c.Aparte; Ruta = $ruta; Bytes = (Get-KitTamano -Ruta $ruta) }
    }
    $nombres = @($KitDatosLocales | ForEach-Object { $_.Nombre })
    $resto = @(Get-ChildItem -LiteralPath $Base -Force -ErrorAction SilentlyContinue | Where-Object { $nombres -notcontains $_.Name })
    if ($resto.Count) {
        $b = [long](($resto | ForEach-Object { Get-KitTamano -Ruta $_.FullName }) | Measure-Object -Sum).Sum
        $filas += [PSCustomObject]@{ Nombre = $null; Que = 'Lo demas'; Nota = 'ajustes del kit y la CA de la empresa'; Regenerable = $false; Aparte = $null; Ruta = $null; Bytes = $b }
    }
    return $filas
}

function Get-KitMariaDbEnMarcha {
    <#
        Los procesos de MariaDB (mariadbd.exe) que usan los datos de -Datos: los
        que arrancaron con su my.ini (Start-MariaDbServidor le pasa
        --defaults-file). Sin ninguno, nada. Esta aqui, con lo demas de
        %LOCALAPPDATA%, y no en lib\php: quien borra esos datos (desinstalar
        todo) no carga PHP. Con el servidor en marcha no se borran: se queda con
        unos archivos y deja borrar otros, y las bases quedarian a medias.
    #>
    param([string]$Datos = (Join-Path $KitDatosDir 'mariadb-datos'))
    $ini = Join-Path $Datos 'my.ini'
    # La linea de un proceso solo la da CIM, que tarda mas de un segundo: se
    # pregunta solo si hay algun mariadbd (Get-Process, unos 70 ms).
    if (-not (Get-Process -Name mariadbd -ErrorAction SilentlyContinue)) { return @() }
    return @(Get-CimInstance -ClassName Win32_Process -Filter "Name='mariadbd.exe'" -ErrorAction SilentlyContinue |
        Where-Object { "$($_.CommandLine)".IndexOf($ini, [StringComparison]::OrdinalIgnoreCase) -ge 0 } |
        ForEach-Object { [int]$_.ProcessId })
}

function Clear-KitDatosRegenerables {
    <#
        Vacia lo regenerable de -Base (las filas de Get-KitDatosLocales con
        Regenerable): lo de dentro, no la carpeta. Nada mas: ni telefonos, ni la
        clave de firma, ni informes, ni copias. Lo que no se puede borrar (en
        uso) se queda. Devuelve los bytes que libero.

        Un enlace (junction) dentro ni se toca. Remove-Item de PowerShell 5.1
        borra el enlace y no lo de fuera (comprobado), pero no todas las
        versiones se han portado igual, y borrar a traves de un enlace no tiene
        vuelta atras.
    #>
    param([string]$Base = $KitDatosDir)
    [long]$libres = 0
    foreach ($f in @(Get-KitDatosLocales -Base $Base | Where-Object { $_.Regenerable })) {
        foreach ($x in @(Get-ChildItem -LiteralPath $f.Ruta -Force -ErrorAction SilentlyContinue)) {
            if ($x.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            $b = Get-KitTamano -Ruta $x.FullName
            try { Remove-Item -LiteralPath $x.FullName -Recurse -Force -ErrorAction Stop; $libres += $b } catch { }
        }
    }
    return $libres
}

# Al desinstalar todo (Uninstall-Env -Everything), lo que se queda SIEMPRE aunque
# se borre lo demas: la clave con la que el kit firmo APK (una app firmada con
# ella no se puede actualizar con otra), las copias del PATH (por si hay que
# deshacer la propia desinstalacion) y el AutoRun que habia antes de Use-Env.
$KitDatosSeQuedan = @('android-keystore', 'path-backups', 'autorun-previo.txt')
# Los de Use-Env: se quedan mientras cmd los siga llamando al abrirse. El AutoRun
# llama a activate.cmd sin comprobar que exista, asi que sin el cada consola
# nueva empezaria con un error.
$KitDatosUseEnv = @('active.json', 'activate.ps1', 'activate.cmd')

function Get-KitAutoRunCmd {
    <# El AutoRun de cmd del usuario (HKCU), o '' si no hay. #>
    return "$((Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Command Processor' -Name AutoRun -ErrorAction SilentlyContinue).AutoRun)"
}

function Test-KitUseEnvEnCmd {
    <# Si el AutoRun de cmd (-AutoRun; por defecto, el del registro) llama al activate.cmd del kit en -Base. #>
    param([string]$Base = $KitDatosDir, [AllowEmptyString()][string]$AutoRun = (Get-KitAutoRunCmd))
    return ("$AutoRun".IndexOf((Join-Path $Base 'activate.cmd'), [StringComparison]::OrdinalIgnoreCase) -ge 0)
}

function Remove-KitDatosLocales {
    <#
        Borra lo que el kit guarda en -Base (%LOCALAPPDATA%\CriisDevKit), para
        Uninstall-Env -Everything: con -Aparte, las que se nombren de lo que es
        tuyo (android-avd, mariadb-datos, estilo-copias: las filas con Aparte de
        $KitDatosLocales); con -Resto, todo lo demas, que nunca incluye lo tuyo.
        Nunca lo de $KitDatosSeQuedan, ni los archivos de Use-Env si cmd todavia
        los llama (-UseEnvEnCmd).

        Solo en una carpeta que se llame CriisDevKit, y un enlace no se sigue. Lo
        que no se puede borrar (en uso: el registro de esta misma ejecucion, o
        un telefono abierto) se queda; las bases de MariaDB, con el servidor en
        marcha, ni se intentan. Devuelve Liberados (bytes) y NoSePudo.
    #>
    param([string]$Base = $KitDatosDir, [switch]$Resto, [string[]]$Aparte = @(), [switch]$UseEnvEnCmd)
    if ((Split-Path -Leaf $Base.TrimEnd('\')) -ne 'CriisDevKit') { throw "No es la carpeta del kit, no se borra nada: $Base" }
    $fuera = @($KitDatosSeQuedan)
    if ($UseEnvEnCmd) { $fuera += $KitDatosUseEnv }
    $tuyo = @($KitDatosLocales | Where-Object { $_.Aparte } | ForEach-Object { $_.Nombre })
    [long]$libres = 0; $no = @()
    foreach ($x in @(Get-ChildItem -LiteralPath $Base -Force -ErrorAction SilentlyContinue)) {
        if ($fuera -contains $x.Name -or ($x.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
        if ($(if ($tuyo -contains $x.Name) { $Aparte -notcontains $x.Name } else { -not $Resto })) { continue }
        if ($x.Name -eq 'mariadb-datos' -and @(Get-KitMariaDbEnMarcha -Datos $x.FullName).Count) { $no += $x.Name; continue }
        $b = Get-KitTamano -Ruta $x.FullName
        # Sin parar en el primer error: lo que se pueda, y lo demas se queda.
        Remove-Item -LiteralPath $x.FullName -Recurse -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $x.FullName) { $no += $x.Name; $libres += $b - (Get-KitTamano -Ruta $x.FullName) }
        else { $libres += $b }
    }
    return [PSCustomObject]@{ Liberados = $libres; NoSePudo = $no }
}

function Start-KitLog {
    <#
    .SYNOPSIS
        Abre el registro en archivo de esta ejecucion. Devuelve la ruta, o $null.
    .DESCRIPTION
        Un archivo por ejecucion, en %LOCALAPPDATA%\CriisDevKit\logs, para
        poder decir "mandame el ultimo" sin mas explicaciones.

        Se llama solo al cargar Common.ps1. Reglas que cumple:

          - NUNCA rompe nada. Disco lleno, permisos, un transcript que el usuario
            ya tenia abierto: todo se traga y la herramienta sigue.
          - Silencioso: el "Transcript started" iria a parar a la salida que leen
            otros procesos.
          - Uno por proceso. Common.ps1 se carga por dot-sourcing desde varios
            sitios y Start-Transcript da error si ya hay uno abierto.
          - Se puede desactivar con CRIISDEVKIT_NOLOG.

        La clave del proxy no acaba aqui: todo lo que la imprime pasa antes por
        Format-ProxyForDisplay, asi que al registro llega ya enmascarada.
    #>
    param([string]$Name)

    if ($env:CRIISDEVKIT_NOLOG) { return $null }
    if ($env:CRIISDEVKIT_LOGFILE) { return $env:CRIISDEVKIT_LOGFILE }

    try {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            # El frame mas externo de la pila con nombre de script es el que
            # lanzo el usuario; los de dentro son este archivo y sus funciones.
            $conNombre = @(Get-PSCallStack | Where-Object { $_.ScriptName })
            $Name = if ($conNombre.Count) {
                [IO.Path]::GetFileNameWithoutExtension($conNombre[-1].ScriptName)
            } else { 'kit' }
        }

        if (-not (Test-Path -LiteralPath $KitLogDir)) {
            New-Item -ItemType Directory -Path $KitLogDir -Force | Out-Null
        }

        $file = Join-Path $KitLogDir ("{0}-{1}.log" -f $Name, (Get-Date -Format 'yyyyMMdd-HHmmss'))
        Start-Transcript -LiteralPath $file -Force | Out-Null
        $env:CRIISDEVKIT_LOGFILE = $file

        Remove-OldKitLogs
        return $file
    }
    catch {
        return $null
    }
}

# --------------------------------------------------------------------------
# Log
# --------------------------------------------------------------------------

function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $timestamp = Get-Date -Format "HH:mm:ss"
    $color = switch ($Level) {
        "SUCCESS" { "Green" }
        "ERROR" { "Red" }
        "WARN" { "Yellow" }
        default { "White" }
    }
    # Red de seguridad, no sustituto de enmascarar en origen: la fuga que motivo
    # esto llego dentro de un mensaje de excepcion, o sea desde un sitio donde
    # nadie se habria acordado de llamar a Format-ProxyForDisplay. Sobre un texto
    # ya enmascarado no hace nada.
    Write-Host "[$timestamp] [$Level] $(Protect-ProxySecrets -Text $Message)" -ForegroundColor $color
}

function Write-KitTitulo {
    <#
        La cabecera de tres lineas de los comandos: una raya, el titulo (con dos
        espacios delante; si son varias lineas, cada una) y otra raya. Estaba
        copiada 95 veces en 63 scripts.

        Por defecto en pantalla, de 44 y en cian; -Color para otro (el resumen
        de las pruebas, en verde o en rojo) y -ColorTitulo si solo el titulo va
        de otro color (el resumen de -Fix: rojo si algo fallo). Con -Registro va
        por Write-Log, con la hora y al registro de la ejecucion, de 40: es como
        empiezan los de instalar y los de Android y MariaDB. -Ancho para otro
        ancho (Empezar, de 48).
    #>
    param(
        [Parameter(Mandatory=$true, Position=0)][AllowEmptyString()][string[]]$Titulo,
        [string]$Color = 'Cyan',
        [string]$ColorTitulo,
        [switch]$Registro,
        [int]$Ancho
    )
    if ($Registro) {
        $raya = '=' * $(if ($Ancho) { $Ancho } else { 40 })
        Write-Log $raya "INFO"
        foreach ($t in $Titulo) { Write-Log "  $t" "INFO" }
        Write-Log $raya "INFO"
        return
    }
    $raya = '=' * $(if ($Ancho) { $Ancho } else { 44 })
    Write-Host $raya -ForegroundColor $Color
    foreach ($t in $Titulo) { Write-Host "  $t" -ForegroundColor $(if ($ColorTitulo) { $ColorTitulo } else { $Color }) }
    Write-Host $raya -ForegroundColor $Color
}

function Read-KitTexto {
    <#
        Lo que se escribe a -Pregunta, sin huecos alrededor. Sin nadie delante (o
        con -NonInteractive, donde Read-Host falla), '' en vez de fallar: el
        comando sigue con lo que hace por defecto. Con -Secreto no se ve al
        escribirlo y devuelve un SecureString ($null sin nadie delante).
        Las preguntas de los comandos; las del menu son las de lib\menu\Preguntas.ps1.
    #>
    param([Parameter(Mandatory=$true)][string]$Pregunta, [switch]$Secreto)
    if ($Secreto) { try { return (Read-Host -Prompt $Pregunta -AsSecureString) } catch { return $null } }
    try { return "$(Read-Host -Prompt $Pregunta)".Trim() } catch { return '' }
}

function Read-KitSiNo {
    <#
        Si o no a -Pregunta, con no por defecto: solo s, si, y o yes (en
        mayusculas o no) es un si. Sin nadie delante, no (Read-KitTexto).
    #>
    param([Parameter(Mandatory=$true)][string]$Pregunta)
    return ((Read-KitTexto -Pregunta $Pregunta) -match '^(s|si|y|yes)$')
}

function Format-KitColumna {
    <#
        -Texto relleno con espacios hasta -Ancho columnas, para que lo de su
        derecha salga alineado; y si no cabe, entero y con un espacio detras.
        Con un "{0,-26}" a secas, una etiqueta mas larga que la columna se pegaba
        a su valor: "services.gradle.org (Gradle)alcanzable", en Doctor.
    #>
    param([AllowEmptyString()][string]$Texto, [Parameter(Mandatory=$true)][int]$Ancho)
    if ($Texto.Length -lt $Ancho) { return $Texto.PadRight($Ancho) }
    return "$Texto "
}
