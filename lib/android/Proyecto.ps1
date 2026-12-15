#Requires -Version 5.1
<#
    Android: la app del proyecto: la CA de la empresa para Gradle, su APK, su
    paquete y lo ya instalado.

    Parte de lib\Android.ps1, que es quien la carga (ver alli el orden).
#>

function Sync-AndroidCorpCa {
    <#
        Que el JDK con el que compila el proyecto conozca la CA de la empresa,
        si la red abre el HTTPS con ella. Windows ya la conoce (por eso las
        descargas del kit funcionan); el JDK trae su propio almacen y no.

        Por orden: con -Certificado, ese (el que da IT); si ya se guardo una
        (con Use-CorpCert o una vez anterior), esa; y si no, se busca mirando
        quien firma los sitios de los que baja Gradle, y si Java no conoce esa
        raiz, es la de la empresa. Se guarda donde la busca el resto del kit,
        asi que los JDK que se instalen despues la llevan ya.

        Nunca pone un certificado que no sea de una CA (Test-CertEsAutoridad):
        el de un sitio no arregla nada. Paso en el primer equipo del trabajo, y
        por eso una guardada que no lo sea se ignora y se vuelve a buscar.

        Devuelve Estado (puesta | sin-interceptacion | no-se-pudo) y Detalle.
    #>
    param([Parameter(Mandatory=$true)][string]$Jdk, [string]$Certificado)

    $alias = 'criisdevkit-corp'
    $guardada = $null
    if (Test-Path -LiteralPath $CorpCaFile) {
        try { $guardada = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($CorpCaFile) } catch { }
        if ($guardada -and -not (Test-CertEsAutoridad -Cert $guardada)) { $guardada = $null }
    }
    if ($Certificado) {
        if (-not (Test-Path -LiteralPath $Certificado)) { return [PSCustomObject]@{ Estado = 'no-se-pudo'; Detalle = "no existe $Certificado" } }
        try { $cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2((Resolve-Path -LiteralPath $Certificado).ProviderPath) }
        catch { return [PSCustomObject]@{ Estado = 'no-se-pudo'; Detalle = "$Certificado no es un certificado que se pueda leer (.cer o .crt)" } }
        if (-not (Test-CertEsAutoridad -Cert $cert)) {
            return [PSCustomObject]@{ Estado = 'no-se-pudo'; Detalle = "$($cert.Subject) es el certificado de un sitio, no el de una CA: hace falta el RAIZ de la empresa" }
        }
        $detalle = "el que se indico ($($cert.Subject))"
    }
    elseif ($guardada -and (Get-JdkTrustedAliases -JdkPath $Jdk) -notcontains $alias) {
        $cert = $guardada
        $detalle = "la guardada ($($cert.Subject))"
    }
    else {
        # Los sitios de los que baja Gradle, y no otros: la empresa puede
        # dejar pasar sin abrir algunos dominios y otros no.
        $h = Find-CorpCa -Hosts @('services.gradle.org', 'dl.google.com', 'repo.maven.apache.org', 'jcenter.bintray.com') -JdkPath $Jdk
        if (-not $h.Interceptado) { return [PSCustomObject]@{ Estado = 'sin-interceptacion'; Detalle = $h.Motivo } }
        if (-not $h.Cert) { return [PSCustomObject]@{ Estado = 'no-se-pudo'; Detalle = $h.Motivo } }
        $cert = $h.Cert
        $detalle = "$($cert.Subject): $($h.Motivo)"
    }

    New-Item -ItemType Directory -Path (Split-Path -Parent $CorpCaFile) -Force | Out-Null
    [IO.File]::WriteAllBytes($CorpCaFile, $cert.Export([System.Security.Cryptography.X509Certificates.X509ContentType]::Cert))
    Write-CorpCaPem | Out-Null
    $r = Import-JdkCertificate -JdkPath $Jdk -CertPath $CorpCaFile -Alias $alias
    if (-not $r.Ok) { return [PSCustomObject]@{ Estado = 'no-se-pudo'; Detalle = (@($r.Salida) | Select-Object -Last 1) } }
    Sync-JdkCertificates | Out-Null
    return [PSCustomObject]@{ Estado = 'puesta'; Detalle = $detalle }
}

function Get-AndroidBuiltApk {
    <#
        La APK compilada mas reciente de un modulo, o $null. La mas reciente y
        no "la de despues de compilar": si nada cambio, Gradle no la reescribe,
        y sigue siendo la buena. Con -Filtro, solo las que encajan
        (*-unsigned.apk: las de release sin firmar).

        Con -Tipo (debug o release), solo la que compilo Gradle de ese tipo: la
        de su carpeta (apk\debug\, o apk\<sabor>\debug\ con product flavors) o,
        en los proyectos de AGP 2 (todas en apk\), la que lo lleva en el nombre
        (app-debug.apk). Nunca la que firmo el kit despues (-signed.apk). Paso:
        tras firmar la release (73) y volver a la 60 sin cambios, la mas
        reciente era la firmada, y la 60 instalaba la release en vez de la de
        depuracion.

        Con -Sabor, solo la de ese sabor: apk\dev\debug\ (o app-dev-debug.apk en
        los de AGP 2). Si no, la de otro sabor compilado antes podia ser la mas
        reciente.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [string]$Modulo, [string]$Filtro = '*.apk', [ValidateSet('', 'debug', 'release')][string]$Tipo = '', [string]$Sabor)
    $base = if ($Modulo) { Join-Path $Proyecto $Modulo } else { $Proyecto }
    $suNombre = if ($Sabor) { '-{0}-{1}(-|$)' -f [regex]::Escape($Sabor), $(if ($Tipo) { $Tipo } else { '\w+' }) }
    return @(Get-ChildItem -LiteralPath (Join-Path $base 'build\outputs\apk') -Recurse -Filter $Filtro -File -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '\\androidTest\\' } |
        Where-Object { -not $Tipo -or (($_.Directory.Name -eq $Tipo -or $_.BaseName -match "-$Tipo(-|$)") -and $_.BaseName -notmatch '-signed$') } |
        Where-Object { -not $Sabor -or $_.Directory.Parent.Name -eq $Sabor -or $_.BaseName -match $suNombre } |
        Sort-Object LastWriteTime -Descending)[0]
}

function Resolve-AndroidSabor {
    <#
        Que sabor (product flavor) compilar: Sabor, o Error si -Pedido no es
        uno de los del proyecto (-Info, de Get-AndroidProjectInfo). Sin -Pedido,
        el de la ultima vez (-Ultima) si sigue existiendo y, si no, el que el
        proyecto marca por defecto (o el primero). Sin sabores, ninguno.

        Un -Pedido en un proyecto donde el kit no ve sabores se respeta tal
        cual: pueden declararse de una forma que no se sabe leer (en un bucle,
        en otro archivo), y si no existe ya lo dira Gradle. No distingue
        mayusculas: -Variante Dev es el sabor dev.
    #>
    param([Parameter(Mandatory=$true)]$Info, [string]$Pedido, [string]$Ultima)
    $sabores = @($Info.Sabores | Where-Object { $_ })
    $p = "$Pedido".Trim()
    if (-not $sabores.Count) { return [PSCustomObject]@{ Sabor = $(if ($p) { $p } else { $null }); Error = $null } }
    if ($p) {
        $es = @($sabores | Where-Object { $_ -eq $p })
        if ($es.Count) { return [PSCustomObject]@{ Sabor = $es[0]; Error = $null } }
        return [PSCustomObject]@{ Sabor = $null; Error = "El proyecto no tiene la variante '$p': tiene $($sabores -join ', ')." }
    }
    $u = @($sabores | Where-Object { $_ -ceq $Ultima })
    if ($Ultima -and $u.Count) { return [PSCustomObject]@{ Sabor = $u[0]; Error = $null } }
    return [PSCustomObject]@{ Sabor = $(if ($Info.SaborPorDefecto) { $Info.SaborPorDefecto } else { $sabores[0] }); Error = $null }
}

function Get-AndroidUltimaVariante {
    <#
        El sabor con el que se compilo -Proyecto la ultima vez, o $null. Solo se
        recuerda el del ultimo proyecto (una linea: carpeta<TAB>sabor), que es
        el que propone el menu.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto, [string]$Archivo = $AndroidUltimaVariante)
    if (-not (Test-Path -LiteralPath $Archivo)) { return $null }
    $partes = @(([IO.File]::ReadAllText($Archivo)).Trim() -split "`t")
    if ($partes.Count -eq 2 -and $partes[1] -and $partes[0].TrimEnd('\') -eq $Proyecto.Trim().TrimEnd('\')) { return $partes[1] }
    return $null
}

function Set-AndroidUltimaVariante {
    param([Parameter(Mandatory=$true)][string]$Proyecto, [Parameter(Mandatory=$true)][string]$Sabor, [string]$Archivo = $AndroidUltimaVariante)
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    [IO.File]::WriteAllText($Archivo, "$($Proyecto.Trim().TrimEnd('\'))`t$Sabor")
}

function Test-AndroidApkRuta {
    <#
        Si -Ruta es una APK ya hecha (un archivo .apk que existe) y no la carpeta
        de un proyecto. Start-AndroidApp la acepta en -Path igual que en -Apk: en
        el menu (opcion 60) solo se pregunta una ruta, y escribir ahi la de una APK
        decia "No existe la carpeta".
    #>
    param([AllowEmptyString()][string]$Ruta)
    $r = "$Ruta".Trim().Trim('"')
    if (-not $r -or $r -notmatch '(?i)\.apk$') { return $false }
    return (Test-Path -LiteralPath $r -PathType Leaf)
}

function Get-AndroidLastProject {
    <# La carpeta del ultimo proyecto de Start-AndroidApp, si sigue existiendo. #>
    param([string]$Archivo = $AndroidUltimoProyecto)
    return (Get-KitCarpetaGuardada -Archivo $Archivo)
}

function Set-AndroidLastProject {
    param([Parameter(Mandatory=$true)][string]$Ruta, [string]$Archivo = $AndroidUltimoProyecto)
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    [IO.File]::WriteAllText($Archivo, $Ruta)
}

function Test-AndroidApkSinCambios {
    <#
        Decide si la APK que se va a instalar ya esta puesta igual en el
        telefono, para saltarse el reinstalar (un "1, Intro" sin tocar el
        codigo se vuelve casi instantaneo).

        Solo es cierto cuando se cumplen las DOS cosas:
          - el hash de la APK coincide con el que se guardo la ultima vez, y
          - la app sigue de verdad en el telefono (la salida de
            "adb shell pm path <paquete>" trae una linea "package:...").

        Si falta cualquiera de las dos (la APK cambio, o alguien borro la app o
        reseteo el telefono), hay que instalar.
    #>
    param(
        [AllowEmptyString()][string]$HashApk,
        [AllowEmptyString()][string]$HashGuardado,
        [AllowEmptyString()][string]$SalidaPmPath
    )
    if ([string]::IsNullOrWhiteSpace($HashApk)) { return $false }
    if ($HashApk -ne $HashGuardado) { return $false }
    return ("$SalidaPmPath" -match '(?im)^\s*package:')
}

function Get-AndroidInstalledHash {
    <#
        El hash de la ultima APK que se instalo de -Paquete en el telefono
        -Serie, o cadena vacia si no hay nota. Cada linea del archivo es
        "serie<TAB>paquete<TAB>hash".
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Serie,
        [Parameter(Mandatory=$true)][string]$Paquete,
        [string]$Archivo = $AndroidInstallHashes
    )
    if (-not (Test-Path -LiteralPath $Archivo)) { return '' }
    $clave = "$Serie`t$Paquete`t"
    foreach ($linea in [IO.File]::ReadAllLines($Archivo)) {
        if ($linea.StartsWith($clave, [StringComparison]::Ordinal)) {
            return $linea.Substring($clave.Length).Trim()
        }
    }
    return ''
}

function Set-AndroidInstalledHash {
    <# Apunta que de -Paquete se instalo la APK con -Hash en el telefono -Serie. #>
    param(
        [Parameter(Mandatory=$true)][string]$Serie,
        [Parameter(Mandatory=$true)][string]$Paquete,
        [Parameter(Mandatory=$true)][string]$Hash,
        [string]$Archivo = $AndroidInstallHashes
    )
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    $clave = "$Serie`t$Paquete`t"
    $otras = @()
    if (Test-Path -LiteralPath $Archivo) {
        $otras = @([IO.File]::ReadAllLines($Archivo) | Where-Object { $_ -and -not $_.StartsWith($clave, [StringComparison]::Ordinal) })
    }
    $todas = @($otras) + @("$clave$Hash")
    [IO.File]::WriteAllText($Archivo, (($todas -join "`r`n") + "`r`n"), (New-Object Text.UTF8Encoding($false)))
}


function Get-AndroidApkDelProyecto {
    <#
        La APK compilada mas reciente de la app de un proyecto (sin -Path, el
        ultimo de Start-AndroidApp), o $null si aun no hay. Con -SinFirmar, la
        mas reciente de las que salen sin firmar (la release, "...-unsigned.apk"):
        la que se firma con Start-AndroidSign. Con -Tipo, la de ese tipo que
        compilo Gradle (ver Get-AndroidBuiltApk). Es lo que proponen, sin tener
        que escribir la ruta, inspeccionar una APK (72) y firmarla (73).
        Necesita lib\Project.ps1 cargado.
    #>
    param([string]$Path, [switch]$SinFirmar, [ValidateSet('', 'debug', 'release')][string]$Tipo = '')
    if (-not $Path) { $Path = Get-AndroidLastProject }
    if (-not $Path) { return $null }
    $info = Get-AndroidProjectInfo -Ruta $Path
    if (-not $info) { return $null }
    return (Get-AndroidBuiltApk -Proyecto $Path -Modulo (Split-Path -Parent $info.Fuente) -Tipo $Tipo -Filtro $(if ($SinFirmar) { '*-unsigned.apk' } else { '*.apk' }))
}

function Get-AndroidPaqueteDelProyecto {
    <#
        El paquete (com.empresa.app) de la app de un proyecto, leido de la APK que
        se compilo (es lo mismo que se instala), o $null si aun no hay APK. Sin
        -Path, el ultimo proyecto de Start-AndroidApp. Lo usan ver el registro
        (63), abrir un enlace (67), el idioma de los ajustes (68) y quitar la app
        (69). Necesita lib\Project.ps1 cargado.

        De la de depuracion, que es la que instala la 60: con applicationIdSuffix
        (".debug") la release se llama distinto, y la firmada (73) solia ser la
        mas reciente. Sin una de depuracion, de la que haya.
    #>
    param([string]$Path, [string]$Sdk = $AndroidSdk)
    $apk = Get-AndroidApkDelProyecto -Path $Path -Tipo debug
    if (-not $apk) { $apk = Get-AndroidApkDelProyecto -Path $Path }
    if (-not $apk) { return $null }
    $datos = Get-AndroidApkInfo -Apk $apk.FullName -Sdk $Sdk
    if ($datos) { return $datos.Paquete }
    return $null
}
