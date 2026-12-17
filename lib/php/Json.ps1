#Requires -Version 5.1
<#
    PHP: el lector de JSON del kit. Uno solo, para todo lo de PHP: el composer.json
    y el composer.lock de un proyecto, su config.json, el auth.json de Composer y lo
    que sacan PHPStan, Psalm, PHP-CS-Fixer, PHPCS y el propio Composer.

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).

    Con el JavaScriptSerializer de .NET y no con ConvertFrom-Json: el de PowerShell
    5.1 no lee una clave vacia ("psr-4": {"": "src/"}, normal en un composer.json y
    en muchos composer.lock) ni dos que solo cambian en mayusculas. Con
    ConvertFrom-Json, un composer.json asi se quedaba sin leer y el kit no veia ni
    el PHP que pide, ni sus extensiones, sus scripts o sus repositorios privados.
#>

function New-PhpJsonSerializer {
    <# El lector y escritor de JSON de .NET, sin el limite de tamano (2 MB) de serie. #>
    Add-Type -AssemblyName System.Web.Extensions
    $js = New-Object System.Web.Script.Serialization.JavaScriptSerializer
    $js.MaxJsonLength = [int]::MaxValue
    return $js
}

function ConvertTo-PhpJsonObjeto {
    <#
        De diccionarios y listas (lo que da el lector) a objetos con propiedades,
        como los da ConvertFrom-Json: $o.require.php. La clave vacia, que una
        propiedad no puede llamarse asi, pasa a ser '(vacia)'; de dos que solo
        cambian en mayusculas, la primera. Una lista sigue siendo una lista.
    #>
    param($Valor)
    if ($Valor -is [System.Collections.IDictionary]) {
        $h = [ordered]@{}
        foreach ($k in $Valor.Keys) {
            $n = if ("$k" -eq '') { '(vacia)' } else { "$k" }
            if (-not $h.Contains($n)) { $h[$n] = ConvertTo-PhpJsonObjeto -Valor $Valor[$k] }
        }
        return [PSCustomObject]$h
    }
    if ($Valor -is [array]) {
        $l = New-Object object[] $Valor.Count
        for ($i = 0; $i -lt $Valor.Count; $i++) { $l[$i] = ConvertTo-PhpJsonObjeto -Valor $Valor[$i] }
        return , $l
    }
    return $Valor
}

function ConvertFrom-PhpJson {
    <#
        Un JSON (-Texto) como diccionarios (las claves tal cual, con las vacias) y
        listas (object[]); con -ComoObjeto, como los objetos de ConvertFrom-Json
        (ConvertTo-PhpJsonObjeto). $null si esta vacio o no es JSON. Una lista de
        un elemento sigue siendo una lista.
    #>
    param([AllowEmptyString()][string]$Texto, [switch]$ComoObjeto)
    try { $d = (New-PhpJsonSerializer).DeserializeObject($Texto) } catch { return $null }
    if ($ComoObjeto) { return , (ConvertTo-PhpJsonObjeto -Valor $d) }
    return , $d
}