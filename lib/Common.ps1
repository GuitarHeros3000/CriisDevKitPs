#Requires -Version 5.1
<#
.SYNOPSIS
    Common.ps1 - Funciones compartidas por todas las herramientas del kit.
.DESCRIPTION
    Se carga con dot-sourcing desde los scripts de la carpeta scripts\:

        . (Join-Path (Split-Path -Parent $PSScriptRoot) "lib\Common.ps1")

    Expone:
      $DevKitRoot            Carpeta raiz del kit (la que contiene lib\ y scripts\).
      $WorkspaceRoot         Carpeta madre, donde viven Angular\, Python\ y Apps\.

      Write-Log              Log con timestamp y color.
      Invoke-Download        Descarga con proxy corporativo, TLS 1.2, reintentos,
                             verificacion SHA-256 y diagnostico de errores.
      Get-FileSha256         SHA-256 de un archivo local.
      Get-Sha256FromShasums  Lee un SHASUMS256.txt remoto (formato de nodejs.org).
      Test-ZipIntegrity      Comprueba que un .zip no llego truncado.
      Add-UserPathEntry      Agrega rutas al PATH de usuario sin duplicar ni romper.
#>

# --------------------------------------------------------------------------
# Rutas base
# --------------------------------------------------------------------------

# lib\ vive dentro del kit, y el kit vive al lado de las carpetas que crea
# (Angular\, Python\, Apps\). Estas dos rutas son el unico punto donde se
# decide "donde se instala todo": los scripts no vuelven a calcularlo.
$DevKitRoot    = Split-Path -Parent $PSScriptRoot
$WorkspaceRoot = Split-Path -Parent $DevKitRoot

# Las carpetas que el kit crea ahi sin ser runtimes del catalogo (las de esos
# salen de su Carpeta: Get-RuntimeRoot). Aqui y no en sus librerias porque las
# leen tambien quienes no cargan esas librerias: la CA y el proxy de cada
# herramienta (lib\CorpNet.ps1), Doctor, Install-NoAdmin, desinstalar. Estaban
# escritas a mano en esos sitios.
function Get-KitCarpeta {
    <#
        Una de esas carpetas, con el $WorkspaceRoot de ESE momento, como
        Get-RuntimeRoot: las pruebas lo cambian por una carpeta temporal, y lo
        que escribe (rehacer los shells de PHP y de Android, poner las DLL de
        Visual C++) no debe acabar en la de verdad. Por eso no hay aqui
        variables fijadas al cargar: $PhpRoot, $MariaDbRoot y $AndroidRoot se
        fijan al cargar SUS librerias (lib\php\Base.ps1, lib\android\Base.ps1),
        que CorpNet carga dentro de la funcion que rehace los shells.
    #>
    param([Parameter(Mandatory=$true)][ValidateSet('Apps', 'VCRuntime', 'Php', 'MariaDB', 'Android')][string]$Nombre)
    return (Join-Path $WorkspaceRoot $Nombre)
}

# Version del kit. No es lo mismo que $ManifestVersion de Export-Env: aquella
# describe el FORMATO del env.json y decide si un bundle se puede importar; esta
# identifica el kit que lo genero y sirve para diagnosticar ("que version tienes"
# en un informe) y para saber con que se creo un bundle.
#
# Subela al cambiar comportamiento visible; Doctor la muestra y Export-Env la
# anota en el manifiesto.
#
# 2.0.0 y no 1.x: se quedo en 1.0.0 durante mucho tiempo mientras el kit pasaba
# de 4 runtimes a 9, ganaba seis comandos y cambiaba el formato del bundle. Eso
# no es cosmetico: Export-Env estampa este numero en cada bundle e Import-Env
# avisa si no coincide con el suyo, asi que un bundle de hoy y uno de hace meses
# decian ser lo mismo y ese aviso no podia funcionar.
$KitVersion = "2.12.0"

# Los protocolos de TLS de las descargas: ver Get-KitProtocolosTls (lib\Download.ps1),
# que se aplica en cuanto se cargan los modulos, abajo.

# --------------------------------------------------------------------------
# Los modulos
# --------------------------------------------------------------------------
#
# Esto era un solo archivo de 4783 lineas y 132 funciones. Se partio por
# responsabilidad, pero SIN convertirlo en un modulo de PowerShell (.psm1) a
# proposito: un modulo crea un ambito propio, y los scripts del kit cuentan
# con que $WorkspaceRoot, $CorpCaFile y las funciones lleguen a SU ambito por
# dot-source. Doctor-Env depende de eso de forma explicita -sus bloques de
# reparacion fallan si se ejecutan en un ambito de modulo- y ya nos costo un
# fallo en su dia.
#
# Asi que se sigue con dot-source, y quien usa la libreria no se entera: los
# 25 scripts siguen cargando Common.ps1 y nada mas.
#
# El ORDEN importa poco -PowerShell resuelve las llamadas cuando se ejecutan,
# no cuando se carga- salvo por las variables de modulo, que si tienen que
# existir antes de que alguien las lea al cargar. Las de arriba (rutas,
# version) ya estan definidas a estas alturas.

foreach ($modulo in @(
    'Log.ps1',        # registro, informes y lo que el kit guarda en %LOCALAPPDATA%
    'Arch.ps1',       # x64 o arm64, y como lo llama cada fuente
    'Proxy.ps1',      # proxy corporativo y espejo interno
    'Download.ps1',   # descargas, checksums, firmas
    'Semver.ps1',     # rangos de version de npm
    'Shells.ps1',     # los .bat que genera el kit
    'Tools.ps1',      # 7z, innoextract, Node
    'Installers.ps1', # leer .exe, bundles Burn y MSI sin ejecutarlos
    'VCRuntime.ps1',  # runtimes de Visual C++ para programas ajenos
    'Runtimes.ps1',   # Git, Maven, Gradle, .NET, VS Code
    'CorpNet.ps1',    # la CA de la empresa y el proxy por herramienta
    'VSCode.ps1',     # ajustes y extensiones de VS Code
    'Catalog.ps1',    # catalogo, devenv.json y lockfile
    'UserPath.ps1'    # PATH de usuario
)) {
    $ruta = Join-Path $PSScriptRoot $modulo
    if (-not (Test-Path -LiteralPath $ruta)) {
        throw "Falta lib\$modulo. La instalacion del kit esta incompleta."
    }
    . $ruta
}

# TLS para las descargas, antes de que nadie descargue nada. Con TLS 1.3, y si
# este Windows no lo tiene (lo dice al ponerlo), solo con 1.2.
try { [Net.ServicePointManager]::SecurityProtocol = Get-KitProtocolosTls -Actual ([Net.ServicePointManager]::SecurityProtocol) }
catch {
    try { [Net.ServicePointManager]::SecurityProtocol = Get-KitProtocolosTls -Actual ([Net.ServicePointManager]::SecurityProtocol) -SinTls13 }
    catch { }   # .NET demasiado antiguo para TLS 1.2: seguimos con lo que haya.
}
