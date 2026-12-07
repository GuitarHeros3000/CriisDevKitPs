#Requires -Version 5.1
<#
    Pruebas de lib\Locks.ps1: parsear netstat -ano (el respaldo para Windows muy
    viejos) y filtrar por puerto. Lo de Restart Manager (archivos) y
    Get-NetTCPConnection (puertos) necesita procesos y sockets de verdad, asi que
    se comprobo a mano (Find-Lock contra un archivo bloqueado y un puerto abierto)
    y aqui se cubre lo puro: leer la salida y quedarse con el puerto pedido.
#>

$KitRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $KitRoot "lib\Common.ps1")
. (Join-Path $KitRoot "lib\Locks.ps1")

Describe "ConvertFrom-NetstatLine" {

    It "una linea TCP en LISTENING: proto, puerto, estado y PID" {
        $r = ConvertFrom-NetstatLine -Linea '  TCP    0.0.0.0:5037           0.0.0.0:0              LISTENING       1234'
        $r.Proto | Should Be 'TCP'
        $r.LocalPort | Should Be 5037
        $r.Estado | Should Be 'LISTENING'
        $r.ProcId | Should Be 1234
    }

    It "IPv6 ([::]:puerto) saca el puerto igual" {
        (ConvertFrom-NetstatLine -Linea '  TCP    [::]:5037    [::]:0    LISTENING    1234').LocalPort | Should Be 5037
    }

    It "una linea UDP no lleva estado, y el PID es el ultimo" {
        $r = ConvertFrom-NetstatLine -Linea '  UDP    0.0.0.0:53    *:*    5678'
        $r.Proto | Should Be 'UDP'
        $r.LocalPort | Should Be 53
        $r.Estado | Should Be ''
        $r.ProcId | Should Be 5678
    }

    It "la cabecera y la basura no son conexiones" {
        ConvertFrom-NetstatLine -Linea '  Proto  Direccion local  Direccion remota  Estado  PID' | Should BeNullOrEmpty
        ConvertFrom-NetstatLine -Linea 'Conexiones activas' | Should BeNullOrEmpty
        ConvertFrom-NetstatLine -Linea '' | Should BeNullOrEmpty
    }
}

Describe "Select-PortRows" {

    It "se queda solo con las filas del puerto pedido" {
        $filas = @(
            [PSCustomObject]@{ Proto = 'TCP'; LocalPort = 5037; Estado = 'LISTENING'; ProcId = 11 }
            [PSCustomObject]@{ Proto = 'TCP'; LocalPort = 8080; Estado = 'LISTENING'; ProcId = 22 }
            [PSCustomObject]@{ Proto = 'UDP'; LocalPort = 5037; Estado = ''; ProcId = 33 }
        )
        $r = Select-PortRows -Filas $filas -Puerto 5037
        @($r).Count | Should Be 2
        (@($r.ProcId) | Sort-Object) -join ',' | Should Be '11,33'
        @(Select-PortRows -Filas $filas -Puerto 9999).Count | Should Be 0
    }
}
