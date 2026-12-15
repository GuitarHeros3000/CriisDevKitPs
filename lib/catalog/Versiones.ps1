#Requires -Version 5.1
<#
    Catalogo: lo que se pide (una linea o una version exacta) y las versiones de Java (Adoptium) y del Angular CLI (npm).

    Parte de lib\Catalog.ps1, que es quien la carga (ver alli el orden).
#>

function Get-LatestAngularCliVersion {
    <#
        Ultima version estable del CLI para una mayor de Angular, segun el
        registro de npm. Devuelve $null si el registro no respondio, y cadena
        vacia si respondio pero esa mayor no existe.
    #>
    param([Parameter(Mandatory=$true)][int]$Major)

    $pack = Invoke-JsonApi -Uri "https://registry.npmjs.org/@angular%2fcli" `
                           -Headers @{ Accept = 'application/vnd.npm.install-v1+json' } `
                           -TimeoutSec 120 -Quiet
    if (-not $pack -or -not $pack.versions) { return $null }

    $stable = @($pack.versions.PSObject.Properties.Name |
        Where-Object { $_ -match "^$Major\." -and $_ -notmatch '-(next|rc|beta|alpha)' } |
        Sort-Object { ConvertTo-SemverObject $_ })

    if ($stable.Count -eq 0) { return '' }
    return $stable[-1]
}

function Get-JavaArchiveInfo {
    <#
        Datos del JDK de Adoptium. Con -Major coge el ultimo de esa linea; con
        -Release, ESE exacto (ej: jdk-25.0.4.1+1), que es lo que permite fijarlo
        en un devenv.lock.json.

        Son dos endpoints distintos y la respuesta tiene distinta forma: el de
        "latest" devuelve una lista de objetos con .binary, y el de release_name
        un objeto con .binaries. Devuelve $null si la API no responde.

        Los filtros de la query no son opcionales en el segundo: sin ellos
        devuelve tambien los static-libs y el primer zip no seria el JDK.
    #>
    param(
        [int]$Major,
        [string]$Release
    )

    if (-not [string]::IsNullOrWhiteSpace($Release)) {
        $uri = "https://api.adoptium.net/v3/assets/release_name/eclipse/" +
               [Uri]::EscapeDataString($Release) +
               "?architecture=$(Get-ArchToken -Fuente adoptium)&image_type=jdk&os=windows"

        $r = Invoke-JsonApi -Uri $uri -TimeoutSec 120 -Quiet
        if (-not $r) { return $null }

        $obj = @($r)[0]
        $zip = @($obj.binaries | Where-Object { $_.package.name -like '*.zip' })
        if ($zip.Count -eq 0) { return $null }

        return [PSCustomObject]@{
            FileName = $zip[0].package.name
            Url      = $zip[0].package.link
            Sha256   = $zip[0].package.checksum
            Release  = $obj.release_name
            SizeMb   = [math]::Round($zip[0].package.size / 1MB, 1)
        }
    }

    if ($Major -le 0) { return $null }

    $uri = "https://api.adoptium.net/v3/assets/latest/$Major/hotspot" +
           "?architecture=$(Get-ArchToken -Fuente adoptium)&image_type=jdk&os=windows&vendor=eclipse"

    $assets = Invoke-JsonApi -Uri $uri -TimeoutSec 120 -Quiet
    if (-not $assets -or $assets.Count -eq 0) { return $null }

    $zip = @($assets | Where-Object { $_.binary.package.name -like '*.zip' })
    if ($zip.Count -eq 0) { return $null }

    $r = $zip[0]
    return [PSCustomObject]@{
        FileName = $r.binary.package.name
        Url      = $r.binary.package.link
        Sha256   = $r.binary.package.checksum
        Release  = $r.release_name
    }
}

function Split-RuntimeVersionSpec {
    <#
    .SYNOPSIS
        Separa lo que pide el usuario en "linea" y "exacta".
    .DESCRIPTION
        Los Setup aceptan ahora las dos formas en el MISMO parametro, para que
        un devenv.lock.json pueda fijar la version sin necesitar un parametro
        distinto por runtime:

            -JavaVersion 21              la linea: el ultimo parche de la 21
            -JavaVersion jdk-21.0.5+11   ese release exacto

        Devuelve Linea (siempre) y Exacta ($null si solo se pidio la linea).
        Reconocer una u otra depende del runtime, porque sus versiones no tienen
        la misma forma: la de Java lleva prefijo y un '+', la de Angular es un
        semver, y la de VS Code y .NET son X.Y frente a X.Y.Z.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Clave,
        [Parameter(Mandatory=$true)][AllowEmptyString()][string]$Spec
    )

    $s = $Spec.Trim()
    if ([string]::IsNullOrWhiteSpace($s)) {
        return [PSCustomObject]@{ Linea = $null; Exacta = $null }
    }

    switch ($Clave) {
        'java' {
            # jdk-25.0.4.1+1  ->  linea 25
            if ($s -match '^jdk-(\d+)') {
                return [PSCustomObject]@{ Linea = $Matches[1]; Exacta = $s }
            }
            # 25.0.4.1+1 sin prefijo: se acepta y se normaliza.
            if ($s -match '^(\d+)\.\d+.*\+') {
                return [PSCustomObject]@{ Linea = $Matches[1]; Exacta = "jdk-$s" }
            }
            return [PSCustomObject]@{ Linea = ($s -replace '^jdk-',''); Exacta = $null }
        }
        'angular' {
            # 20.3.35 -> linea 20 ;  20 -> solo linea
            if ($s -match '^(\d+)\.\d+') {
                return [PSCustomObject]@{ Linea = $Matches[1]; Exacta = $s }
            }
            return [PSCustomObject]@{ Linea = $s; Exacta = $null }
        }
        'dotnet' {
            # 10.0.400 -> canal 10.0 ;  10.0 -> solo canal
            if ($s -match '^(\d+\.\d+)\.\d+') {
                return [PSCustomObject]@{ Linea = $Matches[1]; Exacta = $s }
            }
            return [PSCustomObject]@{ Linea = $s; Exacta = $null }
        }
        'vscode' {
            # 1.135.0 -> linea 1.135 ;  1.135 -> solo linea
            if ($s -match '^(\d+\.\d+)\.\d+') {
                return [PSCustomObject]@{ Linea = $Matches[1]; Exacta = $s }
            }
            return [PSCustomObject]@{ Linea = $s; Exacta = $null }
        }
    }

    return [PSCustomObject]@{ Linea = $s; Exacta = $null }
}
