#Requires -Version 5.1
<#
    PHP: la carpeta del proyecto, el PHP que le toca, sus extensiones y el
    puerto del servidor (84).

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

function Get-InstalledPhp {
    <# Las carpetas php-X.Y instaladas, con su php.exe. #>
    if (-not (Test-Path -LiteralPath $PhpRoot)) { return @() }
    return @(Get-ChildItem -LiteralPath $PhpRoot -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^php-\d+\.\d+$' -and (Test-Path -LiteralPath (Join-Path $_.FullName 'php.exe')) })
}

function Get-PhpFullVersion {
    <#
        La version completa (8.2.27) de un PHP del kit. Hace falta la completa y no
        la linea de la carpeta: una restriccion como ">=8.2.5" no se puede decidir
        con "8.2". Se lee del marcador .criisdevkit-origen que deja Setup-PhpEnv
        ("windows.php.net php-8.2.27-nts-...zip"), sin lanzar php; si no esta (una
        instalacion de antes), se le pregunta a php; si tampoco, la linea.
    #>
    param([Parameter(Mandatory=$true)]$Php)
    $marcador = Join-Path $Php.FullName '.criisdevkit-origen'
    if (Test-Path -LiteralPath $marcador) {
        $m = [regex]::Match([IO.File]::ReadAllText($marcador), 'php-(\d+\.\d+\.\d+)')
        if ($m.Success) { return $m.Groups[1].Value }
    }
    $exe = Join-Path $Php.FullName 'php.exe'
    if (Test-Path -LiteralPath $exe) {
        $r = Invoke-NativeCommand -FilePath $exe -Arguments @('-r', 'echo PHP_VERSION;') -Quiet
        $v = [regex]::Match("$($r.Output)", '\d+\.\d+\.\d+')
        if ($r.ExitCode -eq 0 -and $v.Success) { return $v.Value }
    }
    return ($Php.Name -replace '^php-', '')
}

function Resolve-PhpProyecto {
    <#
        La carpeta del proyecto de un comando de PHP: la de -Path (sin comillas ni
        huecos alrededor) o, si no se da, la actual; como ruta completa. Si no
        existe, o es un archivo, lo dice y devuelve $null, y el comando sale:

            $carpeta = Resolve-PhpProyecto -Path $Path; if (-not $carpeta) { exit 1 }

        La comparten los comandos de PHP que trabajan sobre un proyecto (82 a
        91), que antes la resolvian cada uno a su manera: revisar (83) aceptaba
        un archivo como carpeta.
    #>
    param([string]$Path)
    $c = if ([string]::IsNullOrWhiteSpace($Path)) { (Get-Location).Path } else { $Path.Trim().Trim('"') }
    if (-not (Test-Path -LiteralPath $c -PathType Container)) {
        Write-Host "No existe la carpeta: $c" -ForegroundColor Red
        Write-Host ""
        return $null
    }
    return (Resolve-Path -LiteralPath $c).ProviderPath
}

function Get-PhpLastProject {
    <# La carpeta del ultimo proyecto PHP que se dio en el menu, si sigue existiendo. #>
    param([string]$Archivo = $PhpUltimoProyecto)
    if (-not (Test-Path -LiteralPath $Archivo)) { return $null }
    $r = ([IO.File]::ReadAllText($Archivo)).Trim()
    if ($r -and (Test-Path -LiteralPath $r -PathType Container)) { return $r }
    return $null
}

function Set-PhpLastProject {
    <#
        Recuerda la carpeta de un proyecto PHP (-Ruta, relativa a la actual o no)
        como ruta completa, para que el menu la ofrezca la proxima vez. Si no es
        una carpeta que exista, no la recuerda: se queda la de antes.
    #>
    param([Parameter(Mandatory=$true)][string]$Ruta, [string]$Archivo = $PhpUltimoProyecto)
    $c = $Ruta.Trim().Trim('"')
    if (-not $c -or -not (Test-Path -LiteralPath $c -PathType Container)) { return }
    New-Item -ItemType Directory -Path (Split-Path -Parent $Archivo) -Force | Out-Null
    [IO.File]::WriteAllText($Archivo, (Resolve-Path -LiteralPath $c).ProviderPath)
}

function Select-KitPhp {
    <#
        El PHP del kit que usa cada comando de PHP, en UN sitio (antes cada uno
        llevaba su copia):
          - con -Version, esa linea (si no esta: Error 'no-instalada');
          - si no, y el composer.json de -Proyecto pide una version de PHP, la MAS
            ALTA instalada que la cumple (Motivo 'proyecto'): con 8.4 y 8.2 y un
            proyecto que pide "^8.1 <8.4", la 8.2, en vez de una con la que
            Composer y el codigo fallarian;
          - si ninguna la cumple, la mas reciente (Motivo 'ninguna-encaja', para
            avisar);
          - sin proyecto o sin restriccion, la mas reciente ('mas-reciente'), como
            siempre.
        Devuelve Php (la carpeta), Version (la completa), Motivo, Restriccion,
        MasReciente, Todos (de la mas nueva a la mas vieja), Pedida y Error
        ('sin-php' | 'no-instalada' | $null). No escribe nada: eso lo hace
        Write-KitPhpSeleccion. -Instalados es para las pruebas.
    #>
    param([string]$Version, [string]$Proyecto, [object[]]$Instalados)
    $lista = if ($PSBoundParameters.ContainsKey('Instalados')) { @($Instalados) } else { @(Get-InstalledPhp) }
    $todos = @($lista | Sort-Object { try { [version]($_.Name -replace 'php-', '') } catch { [version]'0.0' } } -Descending)
    $res = [ordered]@{ Php = $null; Version = $null; Motivo = $null; Restriccion = $null; MasReciente = $null; Todos = $todos; Pedida = $Version; Error = $null }
    if (-not $todos.Count) { $res.Error = 'sin-php'; return [PSCustomObject]$res }
    $res.MasReciente = $todos[0]

    if (-not [string]::IsNullOrWhiteSpace($Version)) {
        $m = @($todos | Where-Object { ($_.Name -replace 'php-', '') -eq $Version.Trim() })
        if (-not $m.Count) { $res.Error = 'no-instalada'; return [PSCustomObject]$res }
        $res.Php = $m[0]; $res.Motivo = 'pedida'; $res.Version = Get-PhpFullVersion -Php $m[0]
        return [PSCustomObject]$res
    }

    if (-not [string]::IsNullOrWhiteSpace($Proyecto)) {
        $cj = Join-Path $Proyecto 'composer.json'
        if (Test-Path -LiteralPath $cj -PathType Leaf) {
            try { $res.Restriccion = Get-ComposerPhpConstraint -Json ([IO.File]::ReadAllText($cj)) } catch { }
        }
    }
    if ($res.Restriccion) {
        foreach ($p in $todos) {
            $v = Get-PhpFullVersion -Php $p
            if (Test-PhpVersionSatisface -Version $v -Restriccion $res.Restriccion) {
                $res.Php = $p; $res.Version = $v; $res.Motivo = 'proyecto'
                return [PSCustomObject]$res
            }
        }
        $res.Motivo = 'ninguna-encaja'
    }
    else { $res.Motivo = 'mas-reciente' }
    $res.Php = $todos[0]; $res.Version = Get-PhpFullVersion -Php $todos[0]
    return [PSCustomObject]$res
}

function Write-KitPhpSeleccion {
    <#
        Lo que hay que decir de Select-KitPhp. Los errores, y devuelve $false (quien
        llama sale con 1). Si el proyecto hizo elegir un PHP distinto del mas
        reciente, cual y por que; si ninguno encaja, el aviso. Si es el de siempre,
        nada: no hay novedad que contar.
    #>
    param([Parameter(Mandatory=$true)]$Seleccion)
    $s = $Seleccion
    if ($s.Error -eq 'sin-php') {
        Write-Host "No hay PHP instalado." -ForegroundColor Red
        Write-Host "  Instalalo:  .\bin\setup\Setup-PhpEnv.bat" -ForegroundColor White
        Write-Host ""
        return $false
    }
    if ($s.Error -eq 'no-instalada') {
        Write-Host "PHP $($s.Pedida) no esta instalado." -ForegroundColor Red
        Write-Host "  Instalalo:  .\bin\setup\Setup-PhpEnv.bat -PhpVersion $($s.Pedida)" -ForegroundColor White
        Write-Host ""
        return $false
    }
    $reciente = $s.MasReciente.Name -replace '^php-', ''
    if ($s.Motivo -eq 'proyecto' -and $s.Php.Name -ne $s.MasReciente.Name) {
        Write-Host ("PHP {0}: el que pide el composer.json ('{1}'); el {2} no encaja." -f $s.Version, $s.Restriccion, $reciente) -ForegroundColor Cyan
        Write-Host "  Para usar otro:  -Version <x.y>" -ForegroundColor DarkGray
    }
    elseif ($s.Motivo -eq 'ninguna-encaja') {
        Write-Host ("El composer.json pide PHP '{0}' y ninguno de los instalados encaja: se usa el {1}." -f $s.Restriccion, $s.Version) -ForegroundColor Yellow
        Write-Host "  Instala uno que encaje:  .\bin\setup\Setup-PhpEnv.bat -PhpVersion <x.y>" -ForegroundColor Gray
    }
    return $true
}

function Get-PhpInstalledExtensions {
    <#
        Las extensiones activas de un PHP, leidas de la salida de "php -m": una
        por linea, en minusculas, saltando las cabeceras de seccion ("[PHP
        Modules]", "[Zend Modules]").
    #>
    param([AllowEmptyString()][string]$Salida)
    $ext = @()
    foreach ($l in @("$Salida" -split "`r?`n")) {
        $t = $l.Trim()
        if (-not $t -or $t -match '^\[.*\]$') { continue }
        $ext += $t.ToLowerInvariant()
    }
    return @($ext | Select-Object -Unique)
}

function Get-PhpMissingExtensions {
    <# De -Necesita, las que NO estan en -Activas (sin distinguir mayusculas). #>
    param(
        [AllowEmptyCollection()][string[]]$Activas = @(),
        [AllowEmptyCollection()][string[]]$Necesita = @()
    )
    $set = @{}
    foreach ($a in $Activas) { if ($a) { $set[$a.ToLowerInvariant()] = $true } }
    return @($Necesita | Where-Object { -not $set.ContainsKey($_.ToLowerInvariant()) })
}

function Test-PuertoOcupado {
    <#
        Si algo ya escucha en ese puerto TCP de -Direccion, de modo que php -S no
        podria abrirse ahi. Se comprueba intentando RESERVAR el puerto: si no
        deja, esta ocupado. No necesita admin ni deja nada escuchando.
    #>
    param([Parameter(Mandatory=$true)][int]$Puerto, [string]$Direccion = '127.0.0.1')
    $ip = try { [Net.IPAddress]::Parse($Direccion) } catch { [Net.IPAddress]::Loopback }
    $listener = $null
    try {
        $listener = New-Object System.Net.Sockets.TcpListener($ip, $Puerto)
        $listener.Start()
        return $false
    }
    catch { return $true }   # no pudo reservarlo: ocupado
    finally { if ($listener) { $listener.Stop() } }
}

function Get-PuertoLibre {
    <#
        El primer puerto libre desde -Desde (incluido), probando hasta -Max
        puertos seguidos; $null si ninguno. -Ocupado permite inyectar como se
        decide si uno esta ocupado (para poder probarlo sin abrir sockets); por
        defecto usa Test-PuertoOcupado.
    #>
    param(
        [Parameter(Mandatory=$true)][int]$Desde,
        [int]$Max = 20,
        [scriptblock]$Ocupado = { param($p) Test-PuertoOcupado -Puerto $p }
    )
    for ($p = $Desde; $p -lt $Desde + $Max; $p++) {
        if ($p -gt 65535) { break }
        if (-not (& $Ocupado $p)) { return $p }
    }
    return $null
}

function Get-PhpServerDocroot {
    <#
        La carpeta que debe servir "php -S" para un proyecto: su subcarpeta
        'public' si la tiene (Laravel, Symfony y Slim ponen ahi el index.php y el
        resto queda fuera del alcance web), o el propio proyecto si no.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    $public = Join-Path $Proyecto 'public'
    if (Test-Path -LiteralPath $public -PathType Container) { return $public }
    return $Proyecto
}
