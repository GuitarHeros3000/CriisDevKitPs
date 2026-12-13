#Requires -Version 5.1
<#
    Doctor: el estado (problemas, avisos, reparaciones que ofrece -Fix), las
    carpetas de los runtimes, y como se escribe cada comprobacion: en pantalla,
    en el informe y en el JSON. Va la primera: las demas usan lo que define al
    cargarse.

    Parte de lib\Doctor.ps1, que es quien la carga (ver alli el orden).
#>

# Reparaciones que las comprobaciones van encontrando. Se ejecutan al final y
# solo con -Fix: por defecto Doctor sigue siendo de solo lectura.
$script:Fixes = @()

# Use-Env se ofrece UNA vez por runtime aunque tape varios comandos: activar
# Java cubre java, javac y el resto de golpe.
$script:UseEnvOfrecido = @()
# Se apunta aparte porque cambia el texto de la confirmacion: una reparacion
# que toca el perfil de PowerShell y el AutoRun de cmd no es lo mismo que
# regenerar un .bat, y quien confirma tiene que saberlo.
$script:HayFixUseEnv = $false

function Add-Fix {
    <#
        Registra algo reparable. Solo se apunta lo que se puede arreglar EN LOCAL:
        nada que necesite descargar, porque Doctor debe servir igual en una
        maquina sin red.

        Los datos van en -Arguments y el bloque los recibe como parametros. NO se
        usa .GetNewClosure() para capturarlos: eso mete el bloque en un ambito de
        modulo nuevo que NO ve las funciones que Common.ps1 trajo por
        dot-sourcing, y la reparacion falla con "no se reconoce el termino".
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Description,
        [Parameter(Mandatory=$true)][scriptblock]$Action,
        [hashtable]$Arguments = @{},

        # Marca las que salen de las carpetas del kit y entran en el perfil del
        # usuario. Son de otra categoria: reescribir un .bat del kit se deshace
        # borrandolo, y engancharse al perfil de PowerShell y al AutoRun de cmd
        # no. Con -SkipUseEnv se dejan fuera.
        [switch]$TocaPerfil
    )
    $script:Fixes += [PSCustomObject]@{
        Description = $Description
        Action      = $Action
        Arguments   = $Arguments
        TocaPerfil  = [bool]$TocaPerfil
    }
}

$AngularRoot = Get-RuntimeRoot angular
$PythonRoot  = Get-RuntimeRoot python
$JavaRoot    = Get-RuntimeRoot java
$NodeRoot    = Get-RuntimeRoot node
$GitRoot     = Get-RuntimeRoot git
$MavenRoot   = Get-RuntimeRoot maven
$GradleRoot  = Get-RuntimeRoot gradle
$DotnetRoot  = Get-RuntimeRoot dotnet
$VSCodeRoot  = Get-RuntimeRoot vscode
$AppsRoot    = Join-Path $WorkspaceRoot "Apps"

# Contadores para el resumen final.
$script:Problems = 0
$script:Warnings = 0

# Lineas del informe. Se acumulan siempre (cuesta nada) y solo se escriben con
# -Report. Se engancha aqui, en las tres funciones de salida, y no con un
# transcript como el registro: alli hacia falta capturar TODO, aqui se quiere
# markdown estructurado, no un volcado de consola.
$script:ReportLines = @()

# Lo mismo, pero estructurado, para -Json. Se engancha en las MISMAS tres
# funciones de salida y por la misma razon: asi una comprobacion nueva aparece
# en pantalla, en el informe y en el JSON sin que su autor tenga que acordarse
# de nada. Cuando -Report se quedo atras en su dia fue justo por lo contrario.
#
# La clave del proxy no hace falta enmascararla aqui: a estas funciones ya llega
# enmascarada desde arriba, que es lo unico que hace segura tambien la pantalla.
$script:JsonSections = @()

function Add-JsonSection {
    param([string]$Title)
    $script:JsonSections += [PSCustomObject]@{
        titulo         = $Title
        comprobaciones = @()
        detalles       = @()
    }
}

function Write-Section {
    param([string]$Title)
    Write-Host ""
    Write-Host "-- $Title " -ForegroundColor Cyan -NoNewline
    Write-Host ("-" * [Math]::Max(0, 58 - $Title.Length)) -ForegroundColor DarkGray

    $script:ReportLines += ""
    $script:ReportLines += "## $Title"
    $script:ReportLines += ""

    Add-JsonSection -Title $Title
}

function Write-Check {
    param(
        [string]$Label,
        [string]$Value,
        [ValidateSet('ok', 'warn', 'fail', 'info')]
        [string]$State = 'info'
    )

    $mark, $color = switch ($State) {
        'ok'   { '[ok]  ', 'Green' }
        'warn' { '[!]   ', 'Yellow' }
        'fail' { '[X]   ', 'Red' }
        default { '      ', 'Gray' }
    }

    if ($State -eq 'fail') { $script:Problems++ }
    if ($State -eq 'warn') { $script:Warnings++ }

    Write-Host $mark -ForegroundColor $color -NoNewline
    Write-Host ("{0,-26}" -f $Label) -NoNewline
    Write-Host $Value -ForegroundColor $color

    # Solo ASCII: PowerShell 5.1 lee los .ps1 como ANSI si no llevan BOM, asi que
    # un guion largo o una tilde aqui corrompen el archivo y rompen el parser.
    $icono = switch ($State) { 'ok' { '`[ok]`' } 'warn' { '`[!]`' } 'fail' { '`[X]`' } default { '`[--]`' } }
    $script:ReportLines += "- $icono **$Label** : $Value"

    # Si alguien anade una comprobacion antes de la primera seccion, se le abre
    # una: perder el dato en el JSON seria peor que el titulo generico.
    if ($script:JsonSections.Count -eq 0) { Add-JsonSection -Title 'Sin seccion' }
    $script:JsonSections[-1].comprobaciones += [PSCustomObject]@{
        etiqueta = $Label
        valor    = $Value
        estado   = $State
        detalles = @()
    }
}

function Write-Detail {
    param([string]$Text)
    Write-Host "        $Text" -ForegroundColor DarkGray

    # Sangrado para que cuelgue del check anterior al renderizar el markdown.
    $script:ReportLines += "  - $Text"

    # En el JSON cuelga de verdad del check anterior, que es lo que hace que se
    # pueda leer sin adivinar a que se referia cada linea. Un detalle suelto -sin
    # check delante- se queda en la seccion en vez de perderse.
    if ($script:JsonSections.Count -eq 0) { Add-JsonSection -Title 'Sin seccion' }
    $seccion = $script:JsonSections[-1]

    if ($seccion.comprobaciones.Count -eq 0) {
        $seccion.detalles += $Text
    }
    else {
        $seccion.comprobaciones[-1].detalles += $Text
    }
}
