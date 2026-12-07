#Requires -Version 5.1
<#
    Que tiene ocupado un archivo o un puerto, sin admin.

    NO lo carga Common.ps1: solo Find-Lock y sus pruebas.

      - Archivo: la API Restart Manager (rstrtmgr.dll), la misma que usan los
        instaladores para saber que cerrar antes de reemplazar algo. Funciona
        sin admin para los procesos del usuario, que es el caso (el "Acceso
        denegado a adb.exe" al quitar Android era esto).
      - Puerto: netstat -ano, que tampoco pide admin (al reves que -b). De ahi
        sale el PID, y Get-Process le pone nombre.
#>

function ConvertFrom-NetstatLine {
    <#
        Una linea de "netstat -ano" -> Proto, LocalPort, Estado y ProcId, o $null
        si no es una linea de conexion. TCP lleva columna de estado y UDP no; el
        PID es siempre el ultimo numero, y el puerto local, lo que va tras el
        ultimo ':' de la segunda columna (vale IPv4 y IPv6: [::]:5037).
    #>
    param([AllowEmptyString()][string]$Linea)
    $p = @("$Linea".Trim() -split '\s+')
    if ($p.Count -lt 4) { return $null }
    if ($p[0] -ne 'TCP' -and $p[0] -ne 'UDP') { return $null }
    $idproc = $p[-1]
    if ($idproc -notmatch '^\d+$') { return $null }
    $m = [regex]::Match($p[1], ':(\d+)$')
    if (-not $m.Success) { return $null }
    $estado = if ($p[0] -eq 'TCP' -and $p.Count -ge 5) { $p[3] } else { '' }
    return [PSCustomObject]@{
        Proto     = $p[0]
        LocalPort = [int]$m.Groups[1].Value
        Estado    = $estado
        ProcId    = [int]$idproc
    }
}

function Select-PortRows {
    <# De las filas ya parseadas, las de ese puerto local. #>
    param([AllowEmptyCollection()][object[]]$Filas = @(), [Parameter(Mandatory=$true)][int]$Puerto)
    return @($Filas | Where-Object { $_ -and $_.LocalPort -eq $Puerto })
}

function Get-ProcessInfoByPid {
    <# Nombre y ruta de un PID. Sin admin, de un proceso propio salen los dos; de
       uno ajeno puede salir solo el nombre, o nada si ya termino. #>
    param([Parameter(Mandatory=$true)][int]$ProcId)
    $pr = Get-Process -Id $ProcId -ErrorAction SilentlyContinue
    return [PSCustomObject]@{
        ProcId = $ProcId
        Nombre = if ($pr) { $pr.ProcessName } else { '(ya no esta)' }
        Ruta   = if ($pr -and $pr.Path) { $pr.Path } else { '' }
    }
}

function Get-PortBlockers {
    <#
        Los procesos que usan un puerto TCP/UDP local, sin admin. Se usa
        Get-NetTCPConnection / Get-NetUDPEndpoint (la API moderna, que da el PID
        directo y es fiable); si no estan (Windows muy viejo), se cae a parsear
        netstat -ano (de ahi que ConvertFrom-NetstatLine siga existiendo).
    #>
    param([Parameter(Mandatory=$true)][int]$Puerto)
    $filas = @()
    if (Get-Command Get-NetTCPConnection -ErrorAction SilentlyContinue) {
        $filas += @(Get-NetTCPConnection -LocalPort $Puerto -ErrorAction SilentlyContinue | ForEach-Object {
            [PSCustomObject]@{ Proto = 'TCP'; LocalPort = [int]$_.LocalPort; Estado = [string]$_.State; ProcId = [int]$_.OwningProcess } })
        if (Get-Command Get-NetUDPEndpoint -ErrorAction SilentlyContinue) {
            $filas += @(Get-NetUDPEndpoint -LocalPort $Puerto -ErrorAction SilentlyContinue | ForEach-Object {
                [PSCustomObject]@{ Proto = 'UDP'; LocalPort = [int]$_.LocalPort; Estado = ''; ProcId = [int]$_.OwningProcess } })
        }
    }
    else {
        $salida = & cmd /c "netstat -ano 2>&1"
        $filas = @($salida | ForEach-Object { ConvertFrom-NetstatLine -Linea $_ } | Where-Object { $_ })
    }
    $delPuerto = Select-PortRows -Filas $filas -Puerto $Puerto
    $ids = @($delPuerto | ForEach-Object { $_.ProcId } | Select-Object -Unique)
    return @($ids | ForEach-Object {
        $info = Get-ProcessInfoByPid -ProcId $_
        $estados = @($delPuerto | Where-Object { $_.ProcId -eq $info.ProcId } | ForEach-Object { "$($_.Proto)$(if ($_.Estado) { "/$($_.Estado)" })" } | Select-Object -Unique)
        $info | Add-Member -NotePropertyName Como -NotePropertyValue ($estados -join ', ') -PassThru
    })
}

function Get-FileBlockers {
    <#
        Los procesos que tienen abierto un archivo (o algo dentro de una carpeta),
        por Restart Manager. El Add-Type se hace la primera vez que se usa, no al
        cargar la libreria, para que las pruebas de lo puro no compilen nada.
    #>
    param([Parameter(Mandatory=$true)][string]$Ruta)
    if (-not (Test-Path -LiteralPath $Ruta)) { return @() }
    $full = (Resolve-Path -LiteralPath $Ruta).ProviderPath

    if (-not ('KitRm' -as [type])) {
        $cs = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class KitRm {
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    struct RM_UNIQUE_PROCESS { public int dwProcessId; public System.Runtime.InteropServices.ComTypes.FILETIME ProcessStartTime; }
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    struct RM_PROCESS_INFO {
        public RM_UNIQUE_PROCESS Process;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=256)] public string strAppName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=64)]  public string strServiceShortName;
        public int ApplicationType; public uint AppStatus; public uint TSSessionId;
        [MarshalAs(UnmanagedType.Bool)] public bool bRestartable;
    }
    [DllImport("rstrtmgr.dll", CharSet=CharSet.Unicode)] static extern int RmStartSession(out uint h, int flags, string key);
    [DllImport("rstrtmgr.dll")] static extern int RmEndSession(uint h);
    [DllImport("rstrtmgr.dll", CharSet=CharSet.Unicode)] static extern int RmRegisterResources(uint h, uint nFiles, string[] files, uint nApp, IntPtr procs, uint nSvc, string[] svc);
    [DllImport("rstrtmgr.dll")] static extern int RmGetList(uint h, out uint nNeeded, ref uint nInfo, [In,Out] RM_PROCESS_INFO[] info, ref uint reason);
    public static List<int> Who(string path) {
        var res = new List<int>(); uint h; string key = Guid.NewGuid().ToString();
        if (RmStartSession(out h, 0, key) != 0) return res;
        try {
            if (RmRegisterResources(h, 1, new[]{ path }, 0, IntPtr.Zero, 0, null) != 0) return res;
            uint need = 0, have = 0, reason = 0;
            int rc = RmGetList(h, out need, ref have, null, ref reason);
            if (rc == 234 && need != 0) {   // ERROR_MORE_DATA: el tamano se sabe en need
                var arr = new RM_PROCESS_INFO[need]; have = need;
                if (RmGetList(h, out need, ref have, arr, ref reason) == 0)
                    for (int i = 0; i < have; i++) res.Add(arr[i].Process.dwProcessId);
            }
        }
        finally { RmEndSession(h); }
        return res;
    }
}
'@
        try { Add-Type -TypeDefinition $cs -Language CSharp -ErrorAction Stop } catch { return @() }
    }

    $ids = @()
    try { $ids = @([KitRm]::Who($full)) } catch { return @() }
    return @($ids | Select-Object -Unique | ForEach-Object { Get-ProcessInfoByPid -ProcId $_ })
}
