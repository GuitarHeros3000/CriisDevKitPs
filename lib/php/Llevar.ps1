#Requires -Version 5.1
<#
    PHP y MariaDB en el bundle para llevar el entorno a otra maquina (43 y 44:
    Export-Env e Import-Env).

    No son runtimes del catalogo: no se vuelven a descargar, viajan tal cual
    (como VCRuntime\ y Apps\), con el SHA-256 de cada archivo. Asi va tambien lo
    que el kit les puso: el php.ini con sus extensiones, Xdebug y Composer.

    Lo que NO viaja: tus bases de datos (los datos de MariaDB, en
    %LOCALAPPDATA%: alli se preparan vacios), la configuracion y la cache de
    Composer (composer-home puede llevar claves), el shell de PHP (puede llevar
    la clave del proxy: alli se rehace) y el SDK de Android (varios GB).

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

# Cada pieza: su nombre para la gente, el de -Runtime, como se llama su carpeta
# (el nombre llega en el manifiesto y acaba en una ruta de destino: solo vale el
# de siempre) y lo que no se lleva de ella.
$PiezasParaLlevar = @{
    php     = [PSCustomObject]@{ Nombre = 'PHP';     Runtime = 'Php';     Patron = '^php-\d+\.\d+$';     Sin = @('php*-shell.bat') }
    mariadb = [PSCustomObject]@{ Nombre = 'MariaDB'; Runtime = 'MariaDB'; Patron = '^mariadb-\d+\.\d+$'; Sin = @('data') }
}

function Get-PiezasParaLlevar {
    <#
        Los PHP (php-X.Y con su php.exe) y las MariaDB (mariadb-X.Y con su
        mariadbd.exe) instalados: Tipo (php, mariadb), Carpeta, Version y Ruta.
        -Runtime elige uno (Php o MariaDB), como en Export-Env.
    #>
    param([string]$Runtime, [string]$PhpRaiz = $PhpRoot, [string]$MariaDbRaiz = $MariaDbRoot)
    $r = @()
    if (Test-RuntimeSelected -Name 'Php' -Selected $Runtime) {
        foreach ($d in @(Get-InstalledPhp -Raiz $PhpRaiz)) {
            $r += [PSCustomObject]@{ Tipo = 'php'; Carpeta = $d.Name; Version = (Get-PhpFullVersion -Php $d); Ruta = $d.FullName }
        }
    }
    if (Test-RuntimeSelected -Name 'MariaDB' -Selected $Runtime) {
        foreach ($d in @(Get-MariaDbInstaladas -Raiz $MariaDbRaiz)) {
            $r += [PSCustomObject]@{ Tipo = 'mariadb'; Carpeta = $d.Name; Version = (Get-MariaDbVersionDe -Carpeta $d); Ruta = $d.FullName }
        }
    }
    return $r
}

function Export-PiezaParaLlevar {
    <#
        Copia una pieza (de Get-PiezasParaLlevar) al bundle que se esta armando
        (-Bundle), en componentes\<tipo>\<carpeta>, sin lo que no viaja, y
        devuelve su entrada del manifiesto: tipo, carpeta, version, origen (su
        ruta aqui, para cambiarla alli en el php.ini) y cada archivo con su
        SHA-256. Con -SinCa (Export-Env -SkipCert), el cacert.pem de PHP va sin
        la CA de la empresa.
    #>
    param([Parameter(Mandatory=$true)]$Pieza, [Parameter(Mandatory=$true)][string]$Bundle, [switch]$SinCa)
    $dest = Join-Path $Bundle "componentes\$($Pieza.Tipo)\$($Pieza.Carpeta)"
    Copy-CarpetaParaLlevar -Origen $Pieza.Ruta -Destino $dest -Sin $PiezasParaLlevar[$Pieza.Tipo].Sin
    $ca = if ($Pieza.Tipo -eq 'php') { Get-PhpCafile -PhpPath $dest } else { $null }
    if ($SinCa -and $ca -and (Test-Path -LiteralPath $ca)) {
        $antes = [IO.File]::ReadAllText($ca)
        $sin = Remove-PhpCorpCaTexto -Texto $antes
        if ($sin -cne $antes) { [IO.File]::WriteAllText($ca, $sin, (New-Object System.Text.UTF8Encoding($false))) }
    }
    return [ordered]@{
        tipo     = $Pieza.Tipo
        carpeta  = $Pieza.Carpeta
        version  = $Pieza.Version
        origen   = $Pieza.Ruta
        archivos = @(Get-FolderManifest -Ruta $dest)
    }
}

function Test-PiezaLlevada {
    <#
        Por que no vale una pieza del manifiesto, o $null si vale: un tipo que
        este kit no conoce, o una carpeta que no es la de siempre (..\ o C:\
        sacarian la copia de su sitio).
    #>
    param($Pieza)
    $tipo = [string]$(if ($Pieza) { $Pieza.tipo })
    if (-not $tipo -or -not $PiezasParaLlevar.ContainsKey($tipo)) { return "una pieza que este kit no conoce ($tipo)" }
    if ([string]$Pieza.carpeta -cnotmatch $PiezasParaLlevar[$tipo].Patron) { return "una carpeta que no vale ($($Pieza.carpeta))" }
    return $null
}

function Import-PiezaLlevada {
    <#
        Pone una pieza del bundle (-Bundle, ya abierto) en -Raiz (la carpeta Php
        o MariaDB de aqui) tras comprobar cada archivo contra su SHA-256: si uno
        no cuadra, falta o sobra, no se pone nada. Una que ya esta se conserva.

        A PHP le cambia en el php.ini las rutas de la otra maquina por las de
        aqui, le pone la CA de la empresa si aqui la hay, y le rehace el shell
        (con el proxy de aqui). Devuelve Ok, Ruta y Path (lo que va al PATH: la
        carpeta de PHP; MariaDB no va al PATH).
    #>
    param([Parameter(Mandatory=$true)]$Pieza, [Parameter(Mandatory=$true)][string]$Bundle, [Parameter(Mandatory=$true)][string]$Raiz)
    $no = Test-PiezaLlevada -Pieza $Pieza
    if ($no) {
        Write-Log "El bundle trae $no; se ignora" "WARN"
        return [PSCustomObject]@{ Ok = $false; Ruta = $null; Path = $null }
    }
    $etiqueta = "$($PiezasParaLlevar[$Pieza.tipo].Nombre) $($Pieza.version)"
    $destino = Join-Path $Raiz $Pieza.carpeta
    if (Test-Path -LiteralPath $destino) {
        Write-Log "$etiqueta : ya existe $($Pieza.carpeta); se conserva" "WARN"
    }
    else {
        $origen = Join-Path $Bundle "componentes\$($Pieza.tipo)\$($Pieza.carpeta)"
        if (-not (Test-Path -LiteralPath $origen)) {
            Write-Log "$etiqueta : el bundle no la trae" "ERROR"
            return [PSCustomObject]@{ Ok = $false; Ruta = $null; Path = $null }
        }
        $malos = @(Test-FolderManifest -Ruta $origen -Archivos @($Pieza.archivos))
        if ($malos.Count -gt 0) {
            Write-Log "$etiqueta : $($malos.Count) archivo(s) no cuadran con el manifiesto (faltan, sobran o no coincide su SHA-256); no se pone" "ERROR"
            foreach ($b in ($malos | Select-Object -First 5)) { Write-Log "  $b" "ERROR" }
            return [PSCustomObject]@{ Ok = $false; Ruta = $null; Path = $null }
        }
        New-Item -ItemType Directory -Path $Raiz -Force | Out-Null
        Copy-Item -LiteralPath $origen -Destination $destino -Recurse -Force
        Write-Log "$etiqueta : $(@($Pieza.archivos).Count) archivo(s) verificados y en su sitio" "SUCCESS"
        if ($Pieza.tipo -eq 'php' -and $Pieza.origen) {
            $n = Update-PhpIniRutas -PhpPath $destino -Origen ([string]$Pieza.origen)
            if ($n) { Write-Log "  php.ini: $n ruta(s) de la otra maquina cambiadas por las de aqui" "SUCCESS" }
        }
    }
    if ($Pieza.tipo -ne 'php') { return [PSCustomObject]@{ Ok = $true; Ruta = $destino; Path = $null } }

    if ((Test-Path -LiteralPath $CorpCaPem) -and -not (Get-PhpCorpCa -PhpPath $destino) -and (Set-PhpCorpCa -PhpPath $destino)) {
        Write-Log "  CA de la empresa anadida a su cacert.pem" "SUCCESS"
    }
    Write-PhpShell -PhpPath $destino -Version ($Pieza.carpeta -replace '^php-', '') | Out-Null
    Write-Log "  shell regenerado con las rutas de esta maquina" "SUCCESS"
    return [PSCustomObject]@{ Ok = $true; Ruta = $destino; Path = $destino }
}

function Initialize-MariaDbTraida {
    <#
        Tras traer MariaDB, sus datos: los programas viajan y tus bases no. Si
        aqui ya hay datos, se quedan (y se dice). Si no, se preparan vacios con
        la mas nueva de las traidas (-Piezas: las del manifiesto que se
        pusieron, con su carpeta y version), como haria Setup-MariaDB la primera
        vez. Devuelve Estado (ya-habia, preparados, fallo), Puerto y Detalle.
    #>
    param(
        [Parameter(Mandatory=$true)][object[]]$Piezas,
        [Parameter(Mandatory=$true)][string]$Raiz,
        [string]$Datos = $MariaDbDatos,
        [scriptblock]$Ocupado = { param($p) Test-PuertoOcupado -Puerto $p }
    )
    if (Test-Path -LiteralPath (Join-Path $Datos 'mysql')) {
        return [PSCustomObject]@{ Estado = 'ya-habia'; Puerto = (Get-MariaDbPuerto -Datos $Datos); Detalle = $Datos }
    }
    $nueva = @($Piezas | Sort-Object { try { [version]$_.version } catch { [version]'0.0' } } -Descending)[0]
    $r = Initialize-MariaDbDatos -Bin (Join-Path (Join-Path $Raiz $nueva.carpeta) 'bin') -Version $nueva.version -Datos $Datos -Ocupado $Ocupado
    if (-not $r.Ok) { return [PSCustomObject]@{ Estado = 'fallo'; Puerto = $r.Puerto; Detalle = $r.Detalle } }
    return [PSCustomObject]@{ Estado = 'preparados'; Puerto = $r.Puerto; Detalle = $Datos }
}
