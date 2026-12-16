#Requires -Version 5.1
<#
    Menu: lo que hay instalado ahora mismo, para la pantalla principal: los
    runtimes del catalogo, PHP, Android y MariaDB (y si esta en marcha). Se lee
    del disco en cada vuelta al menu.

    Parte de lib\Menu.ps1, que es quien la carga (ver alli el orden).
#>

function Get-EstadoRuntimes {
    <#
        Devuelve una tabla clave -> version instalada (o $null). Se lee del
        disco en cada vuelta al menu, para que despues de instalar algo se vea
        reflejado sin tener que salir y volver a entrar. Con PHP, Android y
        MariaDB (Get-EstadoOtros), que no salen del catalogo: antes la pantalla
        no decia si estaban.
    #>
    $estado = @{}
    foreach ($e in (Get-RuntimeCatalog)) {
        $lineas = @(Get-InstalledRuntimeLines -Entrada $e)
        if ($lineas.Count -eq 0) { $estado[$e.Clave] = $null; continue }
        $estado[$e.Clave] = ($lineas | Sort-Object) -join ', '
    }
    $otros = Get-EstadoOtros
    foreach ($k in $otros.Keys) { $estado[$k] = $otros[$k] }
    return $estado
}

function Get-EstadoOtros {
    <#
        Lo instalado de PHP (sus lineas), del SDK de Android (sus plataformas) y
        de MariaDB (sus lineas, y si esta en marcha: sigue aunque se cierre la
        consola, y aqui se ve). Solo lo que hay: php = '8.4', android = '34',
        mariadb = '11.8 (en marcha)'.

        Sin cargar sus librerias: solo sus bases, que dicen donde viven (como
        Get-UltimosProyectos). Lo de MariaDB, por Get-Process y la carpeta del
        programa, y no por CIM (Get-KitMariaDbEnMarcha): CIM tarda mas de un
        segundo, y esto se pinta en cada vuelta. -Php, -Sdk y -MariaDb, para las
        pruebas.
    #>
    param([string]$Php, [string]$Sdk, [string]$MariaDb)
    . (Join-Path $DevKitRoot 'lib\android\Base.ps1')
    . (Join-Path $DevKitRoot 'lib\php\Base.ps1')
    if (-not $Php) { $Php = $PhpRoot }
    if (-not $Sdk) { $Sdk = $AndroidSdk }
    if (-not $MariaDb) { $MariaDb = $MariaDbRoot }
    $porVersion = { try { [version]($_ -replace '^(\d+)$', '$1.0') } catch { [version]'0.0' } }

    $r = @{}
    $p = @(Get-ChildItem -LiteralPath $Php -Directory -Filter 'php-*' -ErrorAction SilentlyContinue |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'php.exe') } | ForEach-Object { $_.Name -replace '^php-', '' })
    if ($p.Count) { $r['php'] = (@($p | Sort-Object $porVersion) -join ', ') }

    if (Test-Path -LiteralPath (Join-Path $Sdk 'platform-tools')) {
        $a = @(Get-ChildItem -LiteralPath (Join-Path $Sdk 'platforms') -Directory -Filter 'android-*' -ErrorAction SilentlyContinue | ForEach-Object { $_.Name -replace '^android-', '' })
        $r['android'] = if ($a.Count) { (@($a | Sort-Object $porVersion) -join ', ') } else { 'sdk' }
    }

    $m = @(Get-ChildItem -LiteralPath $MariaDb -Directory -Filter 'mariadb-*' -ErrorAction SilentlyContinue |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'bin\mariadbd.exe') } | ForEach-Object { $_.Name -replace '^mariadb-', '' })
    if ($m.Count) {
        $enMarcha = @(Get-Process -Name mariadbd -ErrorAction SilentlyContinue | Where-Object { "$($_.Path)".StartsWith($MariaDb.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase) }).Count -gt 0
        $r['mariadb'] = (@($m | Sort-Object $porVersion) -join ', ') + $(if ($enMarcha) { ' (en marcha)' })
    }
    return $r
}
