#Requires -Version 5.1
<#
    PHP: la consola del framework (artisan, bin/console..., opcion 86).

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

# --------------------------------------------------------------------------
# La consola del framework (opcion 86): php artisan, php bin/console...
# --------------------------------------------------------------------------

# Donde tiene cada framework su consola, en el orden en que se mira. La de
# CakePHP es bin\cake.php (bin\cake es para bash y bin\cake.bat llama a esa).
$PhpConsolas = @(
    [PSCustomObject]@{ Framework = 'Laravel';       Script = 'artisan' }
    [PSCustomObject]@{ Framework = 'Symfony';       Script = 'bin\console' }
    [PSCustomObject]@{ Framework = 'CodeIgniter 4'; Script = 'spark' }
    [PSCustomObject]@{ Framework = 'CakePHP';       Script = 'bin\cake.php' }
    [PSCustomObject]@{ Framework = 'Yii 2';         Script = 'yii' }
)

function Get-PhpConsolaFramework {
    <# La consola del framework de un proyecto (Framework y Script relativo), o $null si no hay ninguna. #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    return @($PhpConsolas | Where-Object { Test-Path -LiteralPath (Join-Path $Proyecto $_.Script) -PathType Leaf })[0]
}

function Split-PhpConsolaArgs {
    <#
        Separa, de lo que se le pasa al comando, las opciones del kit y lo que va
        al framework (opcion 86) o al script de Composer (opcion 87, donde
        -ConProxy no hace falta: Composer siempre lleva el proxy). Las del kit
        solo cuentan AL PRINCIPIO y con su nombre
        entero (-Path <carpeta>, -Version <linea de PHP>, -ConProxy); lo demas,
        desde el primer argumento que no es del kit, va tal cual. Un -- corta
        tambien (y no se pasa): para darle al framework algo que se llame igual.

        No se declaran como param() a proposito: PowerShell acepta abreviaturas
        y se quedaria el -v (verbose) de Symfony o de artisan como -Version.

        Devuelve Path, Version, ConProxy, Resto (para el framework) y Error.
    #>
    param([AllowEmptyCollection()][string[]]$Argumentos = @())
    $r = [PSCustomObject]@{ Path = $null; Version = $null; ConProxy = $false; Resto = @(); Error = $null }
    $a = @($Argumentos)
    $i = 0
    while ($i -lt $a.Count) {
        $x = "$($a[$i])"
        if ($x -eq '--') { $i++; break }
        if ($x -eq '-ConProxy') { $r.ConProxy = $true; $i++; continue }
        if ($x -eq '-Path' -or $x -eq '-Version') {
            if ($i + 1 -ge $a.Count) { $r.Error = "Falta el valor de $x."; return $r }
            if ($x -eq '-Path') { $r.Path = $a[$i + 1] } else { $r.Version = $a[$i + 1] }
            $i += 2; continue
        }
        break
    }
    if ($i -lt $a.Count) { $r.Resto = @($a[$i..($a.Count - 1)]) }
    return $r
}

function ConvertFrom-PhpConsolaTexto {
    <#
        Lo que se escribe en el menu ("make:model Factura -m", con "comillas"
        para lo que lleve espacios) como la lista de argumentos para el
        framework.
    #>
    param([AllowEmptyString()][string]$Texto)
    return @([regex]::Matches("$Texto", '"([^"]*)"|(\S+)') | ForEach-Object { if ($_.Groups[1].Success) { $_.Groups[1].Value } else { $_.Groups[2].Value } })
}

function Get-PhpConsolaEntorno {
    <#
        Las variables de entorno para el framework. Con -ConProxy, las del proxy
        de la empresa (-Proxy, ya resuelto) para lo que la app saque a internet:
        las de Get-PhpProxyVariables, con NO_PROXY para lo de esta maquina y lo
        que ya tuviera el usuario. Sin -ConProxy, nada: casi ningun comando de
        consola sale a internet.
    #>
    param([switch]$ConProxy, [AllowEmptyString()][string]$Proxy)
    if (-not $ConProxy) { return [ordered]@{} }
    return (Get-PhpProxyVariables -Proxy $Proxy)
}
