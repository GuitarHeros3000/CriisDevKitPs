#Requires -Version 5.1
<#
.SYNOPSIS
    Find-Lock.ps1 - Que tiene ocupado un archivo o un puerto, sin admin.
.DESCRIPTION
    Cuando algo "no se puede borrar / esta en uso", o un puerto esta ocupado y no
    sabes por quien, esto lo dice: el proceso (nombre y PID) que lo tiene. No pide
    permisos de administrador.

      -Archivo  usa Restart Manager (lo mismo que mira un instalador antes de
                reemplazar un archivo).
      -Puerto   usa netstat; de ahi sale el PID y se le pone nombre.
.PARAMETER Archivo
    El archivo (o una carpeta) que quieres saber quien tiene abierto.
.PARAMETER Puerto
    El puerto TCP/UDP local que quieres saber quien usa.
.EXAMPLE
    .\Find-Lock.ps1 -Archivo C:\...\Android\sdk\platform-tools\adb.exe
.EXAMPLE
    .\Find-Lock.ps1 -Puerto 5037
#>

[CmdletBinding(DefaultParameterSetName = 'Archivo')]
param(
    [Parameter(ParameterSetName = 'Archivo', Position = 0)]
    [string]$Archivo,

    [Parameter(ParameterSetName = 'Puerto')]
    [int]$Puerto
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Locks.ps1")

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Find-Lock - quien tiene esto ocupado" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan

function Show-Procesos {
    param([object[]]$Procesos, [string]$Que)
    if (-not $Procesos -or $Procesos.Count -eq 0) {
        Write-Log "Nada tiene ocupado $Que (o quien lo tiene es de otro usuario y no se ve sin admin)." "SUCCESS"
        return
    }
    Write-Log "$Que lo tiene(n):" "WARN"
    foreach ($p in $Procesos) {
        $linea = "   {0}  (PID {1})" -f $p.Nombre, $p.ProcId
        if ($p.PSObject.Properties['Como'] -and $p.Como) { $linea += "  [$($p.Como)]" }
        Write-Host $linea -ForegroundColor White
        if ($p.Ruta) { Write-Host "      $($p.Ruta)" -ForegroundColor DarkGray }
    }
    Write-Host ""
    Write-Host "   Cierra ese programa (o su ventana) y vuelve a intentarlo." -ForegroundColor Gray
}

if ($PSCmdlet.ParameterSetName -eq 'Puerto' -or $PSBoundParameters.ContainsKey('Puerto')) {
    if ($Puerto -le 0 -or $Puerto -gt 65535) { Write-Log "Puerto no valido: $Puerto (1-65535)." "ERROR"; exit 1 }
    Write-Host ""
    Show-Procesos -Procesos @(Get-PortBlockers -Puerto $Puerto) -Que "El puerto $Puerto"
    exit 0
}

if ([string]::IsNullOrWhiteSpace($Archivo)) {
    Write-Log "Di que mirar:  -Archivo C:\ruta\al\archivo   o   -Puerto 5037" "ERROR"
    exit 1
}
$Archivo = $Archivo.Trim().Trim('"')
if (-not (Test-Path -LiteralPath $Archivo)) { Write-Log "No existe: $Archivo" "ERROR"; exit 1 }
$Archivo = (Resolve-Path -LiteralPath $Archivo).ProviderPath

Write-Host ""
Show-Procesos -Procesos @(Get-FileBlockers -Ruta $Archivo) -Que "$(Split-Path -Leaf $Archivo)"
exit 0
