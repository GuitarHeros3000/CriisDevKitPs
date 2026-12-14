#Requires -Version 5.1
<#
    PHP: depurar con Xdebug en VS Code (opcion 85), y apagarlo donde solo
    estorba (88 a 91, Disable-PhpXdebug).

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

function Get-PhpBuildTokens {
    <#
        De que build es un PHP, leido del marcador .criisdevkit-origen que deja
        Setup-PhpEnv (p. ej. "windows.php.net php-8.4.3-nts-Win32-vs16-x64.zip"):
        PhpLine (8.4), Compiler (vs16/vs17/vc15), Arch (en el token que usa
        Xdebug: x86_64 o x86) y ThreadSafe. $null si no se puede leer. Hace falta
        para bajar la DLL de Xdebug que encaja con este PHP.
    #>
    param([AllowEmptyString()][string]$Origen)
    $t = "$Origen"
    $linea = [regex]::Match($t, 'php-(\d+\.\d+)\.')
    $comp  = [regex]::Match($t, '-(vs\d+|vc\d+)-')
    $arch  = [regex]::Match($t, '-(x64|x86)\.zip')
    if (-not ($linea.Success -and $comp.Success -and $arch.Success)) { return $null }
    return [PSCustomObject]@{
        PhpLine    = $linea.Groups[1].Value
        Compiler   = $comp.Groups[1].Value
        Arch       = $(if ($arch.Groups[1].Value -eq 'x64') { 'x86_64' } else { 'x86' })
        ThreadSafe = -not ($t -match '-nts-')
    }
}

function Get-XdebugDllFromPage {
    <#
        Busca en el HTML de la pagina de descargas de Xdebug la DLL que encaja con
        una build de PHP y su SHA-256 (que va en el title del enlace). Devuelve
        FileName y Sha256, o $null si no hay ninguna. No fija la version de Xdebug:
        coge la que la pagina ofrezca para esa linea/compilador/arquitectura.
    #>
    param(
        [AllowEmptyString()][string]$Html,
        [Parameter(Mandatory=$true)][string]$PhpLine,
        [Parameter(Mandatory=$true)][string]$Compiler,
        [Parameter(Mandatory=$true)][string]$Arch,
        [switch]$ThreadSafe
    )
    $ts = if ($ThreadSafe) { 'ts' } else { 'nts' }
    $pat = 'php_xdebug-([0-9][^-"<>\s]*)-' + [regex]::Escape($PhpLine) + "-$ts-" + [regex]::Escape($Compiler) + '-' + [regex]::Escape($Arch) + '\.dll'

    # La pagina trae la ultima estable Y la ultima pre-release (3.6.0alpha1...), y no
    # hay que fiarse del orden en que salen. Solo versiones estables (solo numeros y
    # puntos: fuera alpha/beta/RC/dev) y, de esas, la mas alta.
    $estables = @([regex]::Matches("$Html", $pat) |
        Where-Object { $_.Groups[1].Value -match '^\d+(\.\d+)*$' } |
        Sort-Object { try { [version]$_.Groups[1].Value } catch { [version]'0.0' } } -Descending)
    if (-not $estables.Count) { return $null }
    $nombre = $estables[0].Value

    # El SHA-256 esta en el mismo enlace <a> que nombra el archivo (en su title).
    $sha = $null
    foreach ($chunk in @("$Html" -split '<a\b')) {
        if ($chunk -like "*$nombre*") {
            $h = [regex]::Match($chunk, '[0-9a-fA-F]{64}')
            if ($h.Success) { $sha = $h.Value.ToLowerInvariant(); break }
        }
    }
    return [PSCustomObject]@{ FileName = $nombre; Sha256 = $sha }
}

function Get-XdebugLaunchJson {
    <#
        El contenido de .vscode\launch.json para depurar PHP con Xdebug en VS Code:
        "Listen for Xdebug" en el puerto 9003 (el de Xdebug 3). Necesita la
        extension "PHP Debug" instalada en VS Code (type: php).
    #>
    return @(
        '{',
        '    "version": "0.2.0",',
        '    "configurations": [',
        '        {',
        '            "name": "Listen for Xdebug",',
        '            "type": "php",',
        '            "request": "launch",',
        '            "port": 9003',
        '        }',
        '    ]',
        '}'
    ) -join "`r`n"
}

function Add-PhpXdebugConfig {
    <#
        Anade (o rehace) el bloque de Xdebug en el texto de un php.ini: carga la
        DLL con zend_extension y lo deja en modo debug en el puerto 9003. Va entre
        marcas propias, asi que es idempotente y no toca lo demas -en particular,
        el zend_extension de opcache, que es otra linea-.
    #>
    param([AllowEmptyString()][string]$Texto, [Parameter(Mandatory=$true)][string]$DllPath)
    $ini = '; --- criisdevkit:xdebug ---'
    $fin = '; --- /criisdevkit:xdebug ---'
    $limpio = [regex]::Replace("$Texto", '\r?\n?' + [regex]::Escape($ini) + '.*?' + [regex]::Escape($fin), '', 'Singleline')
    # Entre comillas: en php.ini &, (, ), ! o ~ son operadores, y una ruta como
    # "...\Marks & Spencer\..." rompia el archivo entero (como extension_dir y
    # openssl.cafile, que Setup-PhpEnv ya entrecomilla por lo mismo).
    $bloque = @(
        $ini,
        ('zend_extension="{0}"' -f $DllPath),
        'xdebug.mode=debug',
        'xdebug.start_with_request=yes',
        'xdebug.client_port=9003',
        $fin
    ) -join "`r`n"
    return ($limpio.TrimEnd() + "`r`n`r`n" + $bloque + "`r`n")
}

function Disable-PhpXdebug {
    <#
        Apaga Xdebug (XDEBUG_MODE=off) en este proceso y en todo lo que lance. Lo
        usan las pruebas (88), el lint (89), el analisis (90) y el estilo (91).

        Despues de la 85 el php.ini deja Xdebug en modo debug y con
        start_with_request=yes: cada php intenta conectar con VS Code al arrancar
        (y, si no esta escuchando, avisa de que no pudo), y todo va mas lento. En
        el lint es un php por archivo. XDEBUG_MODE manda sobre el php.ini, y con
        off Xdebug no hace nada. Los php del lint en paralelo (runspaces) y los de
        Invoke-PhpHerramienta lo heredan: el entorno es del proceso.

        Si ya tienes XDEBUG_MODE puesto (set XDEBUG_MODE=debug, para depurar las
        pruebas), se respeta. Solo dice algo si este PHP carga Xdebug en su
        php.ini (-PhpPath, la carpeta del PHP). Devuelve el modo que queda.
    #>
    param([Parameter(Mandatory=$true)][string]$PhpPath)

    $conXdebug = Test-PhpXdebugEnIni -PhpPath $PhpPath

    if ($env:XDEBUG_MODE) {
        if ($conXdebug -and $env:XDEBUG_MODE -ne 'off') {
            Write-Host "Xdebug en modo '$($env:XDEBUG_MODE)' (tu XDEBUG_MODE): va mas lento que apagado." -ForegroundColor DarkGray
        }
        return $env:XDEBUG_MODE
    }
    $env:XDEBUG_MODE = 'off'
    if ($conXdebug) {
        Write-Host "Xdebug apagado mientras dura, para ir mas rapido. Para usarlo aqui: en una consola, set XDEBUG_MODE=debug y lanza el comando desde ella." -ForegroundColor DarkGray
    }
    return 'off'
}

function Get-PhpXdebugModo {
    <#
        El xdebug.mode del php.ini (el texto, -Texto): debug despues de la 85,
        off si se apago (Start-PhpDebug -Apagar). $null si no lo dice. Lo mira el
        Doctor: en debug, cada php intenta conectar con VS Code al arrancar y va
        mas lento.
    #>
    param([AllowEmptyString()][string]$Texto)
    $m = [regex]::Matches("$Texto", '(?im)^\s*xdebug\.mode\s*=\s*([^\s;]+)')
    if ($m.Count) { return $m[$m.Count - 1].Groups[1].Value }
    return $null
}

function Set-PhpXdebugModo {
    <#
        Cambia el xdebug.mode del bloque del kit en el texto de un php.ini (el de
        Add-PhpXdebugConfig) y devuelve el texto. Sin el bloque, lo deja igual.
        Para apagar Xdebug sin quitarlo (Start-PhpDebug -Apagar): la DLL sigue, y
        la 85 lo vuelve a poner en debug.
    #>
    param([AllowEmptyString()][string]$Texto, [Parameter(Mandatory=$true)][ValidateSet('debug', 'off')][string]$Modo)
    $patron = '(?s)(; --- criisdevkit:xdebug ---.*?)xdebug\.mode=[^\r\n]*(.*?; --- /criisdevkit:xdebug ---)'
    if ("$Texto" -notmatch $patron) { return $Texto }
    return ([regex]$patron).Replace("$Texto", [System.Text.RegularExpressions.MatchEvaluator]{ param($m) $m.Groups[1].Value + "xdebug.mode=$Modo" + $m.Groups[2].Value }, 1)
}

function Test-PhpXdebugEnIni {
    <# Si el php.ini de ese PHP (-PhpPath, su carpeta) carga Xdebug (un zend_extension no comentado). #>
    param([Parameter(Mandatory=$true)][string]$PhpPath)
    $ini = Join-Path $PhpPath 'php.ini'
    return ((Test-Path -LiteralPath $ini) -and ([IO.File]::ReadAllText($ini) -match '(?im)^\s*zend_extension\s*=.*xdebug'))
}

function Install-PhpXdebugDll {
    <#
        La DLL de Xdebug de ese PHP (-PhpPath): ext\php_xdebug.dll si ya esta; si
        no, la que xdebug.org publica para su build (linea, compilador, NTS,
        arquitectura, del marcador .criisdevkit-origen), bajada y comprobada
        contra su SHA-256. No toca el php.ini. Devuelve la ruta, o $null (y dice
        por que). La usan depurar (85) y la cobertura de las pruebas (88).
    #>
    param([Parameter(Mandatory=$true)][string]$PhpPath)
    $dll = Join-Path $PhpPath 'ext\php_xdebug.dll'
    if (Test-Path -LiteralPath $dll) { return $dll }

    $marcador = Join-Path $PhpPath '.criisdevkit-origen'
    $origen = if (Test-Path -LiteralPath $marcador) { [IO.File]::ReadAllText($marcador) } else { '' }
    $build = Get-PhpBuildTokens -Origen $origen
    if (-not $build) {
        Write-Log "No se pudo saber de que build es este PHP (falta o no se lee el marcador de origen)." "ERROR"
        Write-Log "  Reinstala PHP para que lo deje:  .\bin\setup\Setup-PhpEnv.bat -Force" "WARN"
        return $null
    }
    Write-Log "Buscando la Xdebug que encaja con PHP $($build.PhpLine) ($($build.Compiler), $($build.Arch), $(if ($build.ThreadSafe) { 'TS' } else { 'NTS' }))..."
    $html = Get-WebText -Uri $XdebugDownloadPage -Quiet
    if (-not $html) { Write-Log "No se pudo abrir $XdebugDownloadPage (red/proxy)." "ERROR"; return $null }
    $info = Get-XdebugDllFromPage -Html $html -PhpLine $build.PhpLine -Compiler $build.Compiler -Arch $build.Arch -ThreadSafe:$build.ThreadSafe
    if (-not $info) {
        Write-Log "Xdebug no publica una DLL para esta build (PHP $($build.PhpLine) $($build.Compiler) $($build.Arch))." "ERROR"
        Write-Log "  Mira el asistente:  https://xdebug.org/wizard" "WARN"
        return $null
    }
    if (-not $info.Sha256) { Write-Log "Encontre $($info.FileName) pero no su SHA-256 en la pagina; no se baja sin poder verificarlo." "ERROR"; return $null }
    Write-Log "  $($info.FileName)"
    if (-not (Invoke-Download -Uri ($XdebugFilesBase + $info.FileName) -OutFile $dll -Sha256 $info.Sha256 -Description "Xdebug ($($info.FileName))")) {
        Write-Log "No se pudo bajar la DLL de Xdebug." "ERROR"; return $null
    }
    Write-Log "Xdebug instalado en $dll (SHA-256 comprobado)." "SUCCESS"
    return $dll
}

function Enable-PhpXdebugCobertura {
    <#
        Xdebug en modo cobertura para las pruebas (88 con -Cobertura): pone
        XDEBUG_MODE=coverage en el proceso (manda sobre el php.ini y sobre un
        XDEBUG_MODE que hubiera) y, si el php.ini no carga Xdebug, lo carga solo
        para esa ejecucion: devuelve en Argumentos el "-d zend_extension=..."
        que va delante del script de pruebas. Asi el php.ini no cambia y lo
        demas sigue sin Xdebug. Si no hay DLL, la baja (Install-PhpXdebugDll).
        Devuelve Argumentos y Error.
    #>
    param([Parameter(Mandatory=$true)][string]$PhpPath)
    $env:XDEBUG_MODE = 'coverage'
    if (Test-PhpXdebugEnIni -PhpPath $PhpPath) { return [PSCustomObject]@{ Argumentos = @(); Error = $null } }
    $dll = Install-PhpXdebugDll -PhpPath $PhpPath
    if (-not $dll) { return [PSCustomObject]@{ Argumentos = @(); Error = 'Sin Xdebug no se puede medir la cobertura.' } }
    return [PSCustomObject]@{ Argumentos = @('-d', "zend_extension=$dll"); Error = $null }
}
