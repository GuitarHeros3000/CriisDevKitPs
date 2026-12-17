#Requires -Version 5.1
<#
    PHP: los scripts de Composer (composer run, opcion 87).

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

# --------------------------------------------------------------------------
# Los scripts de Composer (opcion 87): composer run-script con el PHP del
# proyecto
# --------------------------------------------------------------------------

# Los que Composer lanza solo (al instalar, actualizar, crear el autoload...): se
# pueden lanzar a mano, pero se ensenan aparte. De su documentacion (Scripts > Event names).
$ComposerEventos = @(
    'pre-install-cmd', 'post-install-cmd', 'pre-update-cmd', 'post-update-cmd', 'pre-status-cmd', 'post-status-cmd',
    'pre-archive-cmd', 'post-archive-cmd', 'pre-autoload-dump', 'post-autoload-dump', 'post-root-package-install',
    'post-create-project-cmd', 'pre-operations-exec', 'pre-package-install', 'post-package-install',
    'pre-package-update', 'post-package-update', 'pre-package-uninstall', 'post-package-uninstall',
    'init', 'command', 'pre-file-download', 'post-file-download', 'pre-command-run', 'pre-pool-create'
)

function Get-ComposerEntorno {
    <#
        Las variables con las que el kit llama a Composer, las mismas que pone su
        shell (Write-PhpShell): COMPOSER_HOME y COMPOSER_CACHE_DIR dentro del kit,
        COMPOSER_CAFILE (con la CA de la empresa) y, si hay proxy (-Proxy, ya
        resuelto), las de Get-PhpProxyVariables: HTTP_PROXY, HTTPS_PROXY y
        NO_PROXY con lo de esta maquina (un script que arranca un servidor local,
        como composer run dev, no debe mandar al proxy sus llamadas a localhost)
        SIN pisar el NO_PROXY que ya tuviera el usuario (lo de su intranet).
    #>
    param([Parameter(Mandatory=$true)][string]$PhpPath, [AllowEmptyString()][string]$Proxy)
    $e = [ordered]@{
        COMPOSER_HOME      = $ComposerHome
        COMPOSER_CACHE_DIR = $ComposerCacheDir
        COMPOSER_CAFILE    = (Get-PhpCafile -PhpPath $PhpPath)
    }
    $pv = Get-PhpProxyVariables -Proxy $Proxy
    foreach ($k in $pv.Keys) { $e[$k] = $pv[$k] }
    return $e
}

function Get-ComposerScripts {
    <#
        Los scripts del composer.json: Nombre, Descripcion (la de su
        "scripts-descriptions", o lo que lanza) y Evento ($true si es de los que
        Composer lanza solo). Primero los del proyecto, en su orden, y despues
        los eventos. Lista vacia si no hay o si el JSON no se lee.
    #>
    param([AllowEmptyString()][string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json)) { return @() }
    $o = ConvertFrom-PhpJson -Texto $Json -ComoObjeto; if ($null -eq $o) { return @() }
    if (-not $o -or -not $o.scripts) { return @() }
    $desc = $o.'scripts-descriptions'
    $todos = foreach ($p in $o.scripts.PSObject.Properties) {
        $d = if ($desc -and $desc.PSObject.Properties[$p.Name]) { [string]$desc.($p.Name) } else { (@($p.Value) | ForEach-Object { "$_" }) -join ' && ' }
        [PSCustomObject]@{ Nombre = $p.Name; Descripcion = $d; Evento = ($ComposerEventos -contains $p.Name) }
    }
    return @(@($todos | Where-Object { -not $_.Evento }) + @($todos | Where-Object { $_.Evento }))
}

function Get-ComposerScriptArgs {
    <#
        Lo que se le pasa a php para lanzar un script: composer run-script desde
        la carpeta del proyecto y SIN el limite de tiempo de Composer (300 s por
        defecto: cortaria a los cinco minutos un servidor o un "watch"). Lo que
        vaya para el script, detras de -- (si no, Composer se lo quedaria como
        opciones suyas).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Phar,
        [Parameter(Mandatory=$true)][string]$Carpeta,
        [Parameter(Mandatory=$true)][string]$Nombre,
        [AllowEmptyCollection()][string[]]$Argumentos = @()
    )
    $a = @($Phar, 'run-script', '--timeout=0', "--working-dir=$Carpeta", $Nombre)
    if (@($Argumentos).Count) { $a += @('--') + @($Argumentos) }
    return $a
}
