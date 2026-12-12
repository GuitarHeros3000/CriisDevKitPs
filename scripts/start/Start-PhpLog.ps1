#Requires -Version 5.1
<#
.SYNOPSIS
    Start-PhpLog.ps1 - El registro (log) del proyecto PHP, en vivo, mientras
    pruebas la app.
.DESCRIPTION
    Encuentra el registro del framework (storage\logs de Laravel, var\log de
    Symfony, writable\logs de CodeIgniter 4, logs de CakePHP, runtime\logs de
    Yii 2: el .log que se escribio el ultimo), ensena las ultimas lineas y se
    queda mirando lo que llega, hasta Ctrl+C.

    Los errores en rojo y los avisos en amarillo. De las trazas de una
    excepcion, las lineas de vendor\ se resumen en una ("... 14 lineas de
    vendor\"): lo que importa es por donde paso tu codigo. Con -Completo, todas.

    Si el framework escribe un archivo por dia (laravel-2026-12-11.log), cuando
    empieza uno nuevo pasa a el solo. Si todavia no hay registro, espera a que
    aparezca. No bloquea el archivo: la app sigue escribiendo, y se puede borrar.
.PARAMETER Path
    La carpeta del proyecto. Por defecto, la actual.
.PARAMETER Archivo
    Un registro concreto (cualquier .log), en vez de buscarlo.
.PARAMETER Lineas
    Cuantas lineas de las de antes ensenar al empezar (por defecto 30; 0 = solo
    lo nuevo).
.PARAMETER Nivel
    Solo de ese nivel para arriba: debug (todo, por defecto), info, notice,
    warning (avisos y errores) o error.
.PARAMETER Completo
    Las trazas enteras, tambien las lineas de vendor\.
.PARAMETER SinSeguir
    Ensena las ultimas lineas y termina, sin quedarse mirando.
.EXAMPLE
    .\Start-PhpLog.ps1
.EXAMPLE
    .\Start-PhpLog.ps1 -Path C:\proyectos\tienda -Nivel warning
.EXAMPLE
    .\Start-PhpLog.ps1 -Archivo C:\proyectos\tienda\storage\logs\worker.log
#>

param(
    [string]$Path,
    [string]$Archivo,
    [ValidateRange(0, 1000)][int]$Lineas = 30,
    [ValidateSet('debug', 'info', 'notice', 'warning', 'error')][string]$Nivel = 'debug',
    [switch]$Completo,
    [switch]$SinSeguir
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Php.ps1")

# --------------------------------------------------------------------------
# Cual
# --------------------------------------------------------------------------
$ruta = $null; $carpetaLogs = $null; $siguePorDia = $false
if ($Archivo) {
    $ruta = $Archivo.Trim().Trim('"')
    if (-not (Test-Path -LiteralPath (Split-Path -Parent $ruta) -PathType Container)) { Write-Host "No existe la carpeta de $ruta" -ForegroundColor Red; exit 1 }
    $ruta = [IO.Path]::GetFullPath($ruta)
    Write-Host "Registro: $ruta" -ForegroundColor Cyan
}
else {
    $carpeta = Resolve-PhpProyecto -Path $Path; if (-not $carpeta) { exit 1 }
    $reg = Get-PhpLogArchivo -Proyecto $carpeta
    if (-not $reg) {
        Write-Host "En $carpeta no hay un framework con registro conocido (Laravel, Symfony, CodeIgniter 4, CakePHP o Yii 2)." -ForegroundColor Red
        Write-Host "Para otro archivo:  .\bin\start\Start-PhpLog.bat -Archivo <ruta del .log>" -ForegroundColor White
        exit 1
    }
    $ruta = $reg.Ruta; $carpetaLogs = $reg.Carpeta; $siguePorDia = $true
    Write-Host "Registro de $($reg.Framework): $ruta" -ForegroundColor Cyan
}
if ($Nivel -ne 'debug') { Write-Host "Solo de $Nivel para arriba." -ForegroundColor DarkGray }

$estado = New-PhpLogEstado
function Write-Trozo {
    param([string[]]$L)
    foreach ($s in @(ConvertTo-PhpLogSalida -Lineas $L -Estado $estado -NivelMinimo $Nivel -Completo:$Completo)) { Write-Host $s.Texto -ForegroundColor $s.Color }
}

# --------------------------------------------------------------------------
# Lo de antes
# --------------------------------------------------------------------------
$pos = 0
if (Test-Path -LiteralPath $ruta -PathType Leaf) {
    Write-Host ""
    Write-Trozo -L @(Read-PhpLogFinal -Ruta $ruta -Lineas $Lineas)
    $pos = (Get-Item -LiteralPath $ruta).Length
}
elseif ($SinSeguir) { Write-Host "Todavia no hay registro ($ruta)." -ForegroundColor Yellow; exit 0 }
else { Write-Host "Todavia no hay registro: en cuanto la app escriba algo, saldra aqui." -ForegroundColor Yellow }
if ($SinSeguir) { exit 0 }

# --------------------------------------------------------------------------
# Lo que llega, hasta Ctrl+C
# --------------------------------------------------------------------------
Write-Host ""
Write-Host "--- Mirando lo que llega (Ctrl+C para parar) ---" -ForegroundColor DarkGray
$resto = ''
$vueltas = 0
while ($true) {
    Start-Sleep -Milliseconds 500
    $vueltas++
    # Un archivo por dia: cuando aparece uno nuevo en la carpeta, se pasa a el.
    if ($siguePorDia -and ($vueltas % 10 -eq 0)) {
        $nuevo = Get-PhpLogMasReciente -Carpeta $carpetaLogs
        if ($nuevo -and $nuevo -ne $ruta) {
            $ruta = $nuevo; $pos = 0; $resto = ''
            Write-Host "--- Ahora en $(Split-Path -Leaf $ruta) ---" -ForegroundColor DarkGray
        }
    }
    if (-not (Test-Path -LiteralPath $ruta -PathType Leaf)) { continue }
    try {
        $fs = [IO.File]::Open($ruta, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
        try {
            if ($fs.Length -lt $pos) {
                # Se vacio o se cambio por otro (lo hace logrotate, o borrarlo a mano).
                Write-Host "--- El registro se vacio: desde el principio ---" -ForegroundColor DarkGray
                $pos = 0; $resto = ''
            }
            if ($fs.Length -eq $pos) { continue }
            $fs.Position = $pos
            $buf = New-Object byte[] ([int]($fs.Length - $pos))
            $leidos = $fs.Read($buf, 0, $buf.Length)
            $pos += $leidos
        }
        finally { $fs.Dispose() }
    }
    catch [IO.IOException] { continue }   # la app lo tiene bloqueado justo ahora: la siguiente vuelta
    $texto = $resto + [Text.Encoding]::UTF8.GetString($buf, 0, $leidos)
    $partes = @($texto -split "`r?`n")
    # La ultima, si no acaba en salto de linea, esta a medio escribir: espera.
    $resto = $partes[-1]
    if ($partes.Count -gt 1) { Write-Trozo -L @($partes[0..($partes.Count - 2)]) }
}
