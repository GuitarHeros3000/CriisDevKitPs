#Requires -Version 5.1
<#
    Las comprobaciones de Doctor-Env, y su salida: pantalla, informe y JSON

    NO lo carga Common.ps1. Solo lo usan Doctor-Env.ps1 y sus pruebas, y no
    tiene sentido que cada comando del kit pague casi dos mil lineas que no
    va a llamar. Se carga por dot-source, igual que Common.ps1, y por lo
    mismo: los bloques de reparacion de Add-Fix necesitan ver las funciones
    de la libreria, y en un ambito de modulo no las verian.

    Estaba todo dentro de Doctor-Env.ps1, que al final ejecuta su
    diagnostico y sale con exit. Para probar una funcion habia que sacarla
    del script con el analizador de sintaxis; ahora basta con cargar esto.

    Las variables de estado ($script:Problems, $script:Fixes...) nacen aqui
    al cargarlo. Con dot-source, $script: es el script que lo carga, asi que
    Doctor-Env y las funciones comparten las mismas.
#>

# Reparaciones que las comprobaciones van encontrando. Se ejecutan al final y
# solo con -Fix: por defecto Doctor sigue siendo de solo lectura.
$script:Fixes = @()

# Use-Env se ofrece UNA vez por runtime aunque tape varios comandos: activar
# Java cubre java, javac y el resto de golpe.
$script:UseEnvOfrecido = @()
# Se apunta aparte porque cambia el texto de la confirmacion: una reparacion
# que toca el perfil de PowerShell y el AutoRun de cmd no es lo mismo que
# regenerar un .bat, y quien confirma tiene que saberlo.
$script:HayFixUseEnv = $false

function Add-Fix {
    <#
        Registra algo reparable. Solo se apunta lo que se puede arreglar EN LOCAL:
        nada que necesite descargar, porque Doctor debe servir igual en una
        maquina sin red.

        Los datos van en -Arguments y el bloque los recibe como parametros. NO se
        usa .GetNewClosure() para capturarlos: eso mete el bloque en un ambito de
        modulo nuevo que NO ve las funciones que Common.ps1 trajo por
        dot-sourcing, y la reparacion falla con "no se reconoce el termino".
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Description,
        [Parameter(Mandatory=$true)][scriptblock]$Action,
        [hashtable]$Arguments = @{},

        # Marca las que salen de las carpetas del kit y entran en el perfil del
        # usuario. Son de otra categoria: reescribir un .bat del kit se deshace
        # borrandolo, y engancharse al perfil de PowerShell y al AutoRun de cmd
        # no. Con -SkipUseEnv se dejan fuera.
        [switch]$TocaPerfil
    )
    $script:Fixes += [PSCustomObject]@{
        Description = $Description
        Action      = $Action
        Arguments   = $Arguments
        TocaPerfil  = [bool]$TocaPerfil
    }
}

$AngularRoot = Join-Path $WorkspaceRoot "Angular"
$PythonRoot  = Join-Path $WorkspaceRoot "Python"
$JavaRoot    = Join-Path $WorkspaceRoot "Java"
$NodeRoot    = Join-Path $WorkspaceRoot "Node"
$GitRoot     = Join-Path $WorkspaceRoot "Git"
$MavenRoot   = Join-Path $WorkspaceRoot "Maven"
$GradleRoot  = Join-Path $WorkspaceRoot "Gradle"
$DotnetRoot  = Join-Path $WorkspaceRoot "Dotnet"
$VSCodeRoot  = Join-Path $WorkspaceRoot "VSCode"
$AppsRoot    = Join-Path $WorkspaceRoot "Apps"

# Contadores para el resumen final.
$script:Problems = 0
$script:Warnings = 0

# Lineas del informe. Se acumulan siempre (cuesta nada) y solo se escriben con
# -Report. Se engancha aqui, en las tres funciones de salida, y no con un
# transcript como el registro: alli hacia falta capturar TODO, aqui se quiere
# markdown estructurado, no un volcado de consola.
$script:ReportLines = @()

# Lo mismo, pero estructurado, para -Json. Se engancha en las MISMAS tres
# funciones de salida y por la misma razon: asi una comprobacion nueva aparece
# en pantalla, en el informe y en el JSON sin que su autor tenga que acordarse
# de nada. Cuando -Report se quedo atras en su dia fue justo por lo contrario.
#
# La clave del proxy no hace falta enmascararla aqui: a estas funciones ya llega
# enmascarada desde arriba, que es lo unico que hace segura tambien la pantalla.
$script:JsonSections = @()

function Add-JsonSection {
    param([string]$Title)
    $script:JsonSections += [PSCustomObject]@{
        titulo         = $Title
        comprobaciones = @()
        detalles       = @()
    }
}

function Write-Section {
    param([string]$Title)
    Write-Host ""
    Write-Host "-- $Title " -ForegroundColor Cyan -NoNewline
    Write-Host ("-" * [Math]::Max(0, 58 - $Title.Length)) -ForegroundColor DarkGray

    $script:ReportLines += ""
    $script:ReportLines += "## $Title"
    $script:ReportLines += ""

    Add-JsonSection -Title $Title
}

function Write-Check {
    param(
        [string]$Label,
        [string]$Value,
        [ValidateSet('ok', 'warn', 'fail', 'info')]
        [string]$State = 'info'
    )

    $mark, $color = switch ($State) {
        'ok'   { '[ok]  ', 'Green' }
        'warn' { '[!]   ', 'Yellow' }
        'fail' { '[X]   ', 'Red' }
        default { '      ', 'Gray' }
    }

    if ($State -eq 'fail') { $script:Problems++ }
    if ($State -eq 'warn') { $script:Warnings++ }

    Write-Host $mark -ForegroundColor $color -NoNewline
    Write-Host ("{0,-26}" -f $Label) -NoNewline
    Write-Host $Value -ForegroundColor $color

    # Solo ASCII: PowerShell 5.1 lee los .ps1 como ANSI si no llevan BOM, asi que
    # un guion largo o una tilde aqui corrompen el archivo y rompen el parser.
    $icono = switch ($State) { 'ok' { '`[ok]`' } 'warn' { '`[!]`' } 'fail' { '`[X]`' } default { '`[--]`' } }
    $script:ReportLines += "- $icono **$Label** : $Value"

    # Si alguien anade una comprobacion antes de la primera seccion, se le abre
    # una: perder el dato en el JSON seria peor que el titulo generico.
    if ($script:JsonSections.Count -eq 0) { Add-JsonSection -Title 'Sin seccion' }
    $script:JsonSections[-1].comprobaciones += [PSCustomObject]@{
        etiqueta = $Label
        valor    = $Value
        estado   = $State
        detalles = @()
    }
}

function Write-Detail {
    param([string]$Text)
    Write-Host "        $Text" -ForegroundColor DarkGray

    # Sangrado para que cuelgue del check anterior al renderizar el markdown.
    $script:ReportLines += "  - $Text"

    # En el JSON cuelga de verdad del check anterior, que es lo que hace que se
    # pueda leer sin adivinar a que se referia cada linea. Un detalle suelto -sin
    # check delante- se queda en la seccion en vez de perderse.
    if ($script:JsonSections.Count -eq 0) { Add-JsonSection -Title 'Sin seccion' }
    $seccion = $script:JsonSections[-1]

    if ($seccion.comprobaciones.Count -eq 0) {
        $seccion.detalles += $Text
    }
    else {
        $seccion.comprobaciones[-1].detalles += $Text
    }
}

function Invoke-VersionProbe {
    <#
        Ejecuta un binario para leer su version. Devuelve $null si no arranca:
        un Doctor que revienta con el primer ejecutable corrupto no diagnostica
        nada, y justo ese caso (descarga a medias) es el que hay que detectar.
    #>
    param(
        [string]$Exe,
        [string[]]$Arguments = @('--version')
    )

    try {
        $out = & $Exe @Arguments 2>&1
        if ($LASTEXITCODE -ne 0) { return $null }
        $text = ($out | Out-String).Trim()
        if ([string]::IsNullOrWhiteSpace($text)) { return $null }

        $first = ($text -split "`n")[0].Trim()

        # Lo que un .exe escribe en stderr llega envuelto en un ErrorRecord cuyo
        # texto empieza por "<programa> : ". Pasa con "java -version", que usa
        # stderr por decision historica de sus autores.
        $leaf = Split-Path -Leaf $Exe
        if ($first.StartsWith("$leaf : ")) {
            $first = $first.Substring("$leaf : ".Length).Trim()
        }

        return $first
    }
    catch {
        return $null
    }
}

function Get-NpmScriptVersion {
    <#
        La version de ng.cmd o npm.cmd sin ejecutarlos, leida del package.json
        que tienen al lado. Ejecutar "ng --version" costaba entre 2,5 y 4 s
        (arranca Node y carga el CLI entero) y "npm --version" 1,5 s, solo para
        leer un numero que esta escrito en un archivo. Devuelve $null si no lo
        encuentra, y entonces quien llama lo pregunta como siempre.
    #>
    param([Parameter(Mandatory=$true)][string]$Exe)

    $dir = Split-Path -Parent $Exe
    $paquete = switch ((Split-Path -Leaf $Exe).ToLowerInvariant()) {
        'ng.cmd'  { Join-Path $dir 'node_modules\@angular\cli\package.json' }
        'npm.cmd' { Join-Path $dir 'node_modules\npm\package.json' }
        default   { $null }
    }
    if (-not $paquete -or -not (Test-Path -LiteralPath $paquete)) { return $null }
    try {
        $v = (Get-Content -LiteralPath $paquete -Raw | ConvertFrom-Json).version
        if ($v -match '^\d+\.\d+') { return [string]$v }
    }
    catch { }
    return $null
}

function Invoke-ParallelProbes {
    <#
        Las comprobaciones de red, a la vez en vez de una tras otra. Con un
        dominio bloqueado que no contesta, cada uno podia sumar hasta 25 s a
        Doctor; ahora el total es el del mas lento.

        Cada peticion llega con sus parametros de Invoke-WebRequest ya
        montados, proxy incluido: eso se hace en el hilo principal, porque las
        funciones del kit no existen en los otros. Devuelve, en el MISMO orden,
        Name, Ok, Ms y Error (el ErrorRecord, para traducirlo despues).
    #>
    param(
        [Parameter(Mandatory=$true)][object[]]$Peticiones,
        [int]$Hilos = 8
    )

    $pool = [RunspaceFactory]::CreateRunspacePool(1, [Math]::Max(1, [Math]::Min($Hilos, $Peticiones.Count)))
    $pool.Open()
    try {
        $trabajos = @()
        foreach ($p in $Peticiones) {
            $ps = [PowerShell]::Create()
            $ps.RunspacePool = $pool
            [void]$ps.AddScript({
                param($Params)
                $ProgressPreference = 'SilentlyContinue'
                $sw = [Diagnostics.Stopwatch]::StartNew()
                try {
                    Invoke-WebRequest @Params | Out-Null
                    [PSCustomObject]@{ Ok = $true; Ms = $sw.ElapsedMilliseconds; Error = $null }
                }
                catch {
                    [PSCustomObject]@{ Ok = $false; Ms = $sw.ElapsedMilliseconds; Error = $_ }
                }
            }).AddArgument($p.Params)
            $trabajos += [PSCustomObject]@{ Name = $p.Name; PS = $ps; Async = $ps.BeginInvoke() }
        }

        foreach ($t in $trabajos) {
            $r = @($t.PS.EndInvoke($t.Async))[0]
            $t.PS.Dispose()
            [PSCustomObject]@{ Name = $t.Name; Ok = [bool]$r.Ok; Ms = $r.Ms; Error = $r.Error }
        }
    }
    finally {
        $pool.Close()
        $pool.Dispose()
    }
}

# --------------------------------------------------------------------------

function Test-Host {
    Write-Section "Sistema"

    Write-Check "PowerShell" "$($PSVersionTable.PSVersion)" 'ok'
    Write-Check "Windows" "$([Environment]::OSVersion.Version)" 'info'
    # La del SISTEMA, no la del proceso. En Windows on ARM un PowerShell x64
    # emulado pone "AMD64" en PROCESSOR_ARCHITECTURE, y por ahi es por donde el
    # kit se bajaria binarios x64 en una maquina ARM sin que nadie lo notara.
    $arch = Get-KitArchitecture
    if ($env:CRIISDEVKIT_ARCH) {
        Write-Check "Arquitectura" "$arch (forzada con CRIISDEVKIT_ARCH)" 'warn'
        Write-Detail "El kit se descargara binarios de $arch aunque la maquina sea otra cosa."
    }
    else {
        Write-Check "Arquitectura" $arch 'info'
    }

    if ($arch -eq 'arm64') {
        # Se dice aqui y no solo al instalar: quien mire este informe dentro de
        # un mes tiene que poder saber que su Git no es nativo.
        $noNativos = @(Get-RuntimeCatalog | Where-Object { -not (Test-ArchSoportada -Clave $_.Clave -Arch $arch).Soportada })
        foreach ($e in $noNativos) {
            Write-Detail "$($e.Nombre): $((Test-ArchSoportada -Clave $e.Clave -Arch $arch).Motivo)"
        }
    }
    Write-Check "Usuario" "$env:USERNAME" 'info'

    # La persistida, no la de este proceso (ver Get-PersistedExecutionPolicy).
    $pol = Get-PersistedExecutionPolicy
    $effective = $pol.Politica
    $source = $pol.Origen

    if ($pol.BloqueaPerfil) {
        Write-Check "ExecutionPolicy" "$effective ($source)" 'warn'
        Write-Detail "Con esta politica, el perfil de PowerShell no se ejecuta, asi que"
        Write-Detail "Use-Env no podria enganchar PowerShell (el de cmd.exe si)."
        if ($pol.DeGrupo) {
            Write-Detail "Viene de politica de grupo: no se puede cambiar sin IT."
        }
        else {
            Write-Detail "Se puede cambiar sin admin:"
            Write-Detail "  Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned"
        }
    }
    else {
        Write-Check "ExecutionPolicy" "$effective ($source)" 'ok'
    }

    # Los scripts asumen que se puede escribir junto al kit.
    $probe = Join-Path $WorkspaceRoot ".doctor-write-test"
    try {
        Set-Content -LiteralPath $probe -Value "x" -ErrorAction Stop
        Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
        Write-Check "Escritura en workspace" "OK" 'ok'
    }
    catch {
        Write-Check "Escritura en workspace" "SIN PERMISO" 'fail'
        Write-Detail $WorkspaceRoot
    }

    try {
        $drive = (Get-Item $WorkspaceRoot).PSDrive
        $freeGb = [Math]::Round($drive.Free / 1GB, 1)
        # Node + Angular CLI + un proyecto rondan los 2 GB.
        $state = if ($freeGb -lt 2) { 'fail' } elseif ($freeGb -lt 5) { 'warn' } else { 'ok' }
        Write-Check "Espacio libre" "$freeGb GB en $($drive.Name):" $state
        if ($state -ne 'ok') { Write-Detail "Node + Angular CLI + un proyecto ocupan ~2 GB." }
    }
    catch {
        Write-Check "Espacio libre" "no se pudo calcular" 'warn'
    }
}

function Get-CorpNetTargets {
    <#
        Los dominios de los que depende el kit, con para que sirve cada uno. Es
        lo que prueba el diagnostico de red de la empresa: si se llega a cada uno
        (y si no, por que). Adoptium y GitHub van aparte porque los binarios de
        Java salen de GitHub, y en un cortafuegos corporativo son permisos
        distintos. Cada URL es un recurso pequeno que de verdad usa el kit.
    #>
    return @(
        [PSCustomObject]@{ Name = 'dl.google.com';         Grupo = 'Android';          Url = 'https://dl.google.com/android/repository/repository2-3.xml' }
        [PSCustomObject]@{ Name = 'services.gradle.org';   Grupo = 'Gradle';           Url = 'https://services.gradle.org/versions/current' }
        [PSCustomObject]@{ Name = 'repo.maven.apache.org'; Grupo = 'Maven';            Url = 'https://repo.maven.apache.org/maven2/' }
        [PSCustomObject]@{ Name = 'nodejs.org';            Grupo = 'Node';             Url = 'https://nodejs.org/dist/index.json' }
        [PSCustomObject]@{ Name = 'registry.npmjs.org';    Grupo = 'npm / Angular';    Url = 'https://registry.npmjs.org/@angular%2fcli' }
        [PSCustomObject]@{ Name = 'pypi.org';              Grupo = 'Python (pip)';     Url = 'https://pypi.org/simple/' }
        [PSCustomObject]@{ Name = 'api.adoptium.net';      Grupo = 'Java';             Url = 'https://api.adoptium.net/v3/info/available_releases' }
        [PSCustomObject]@{ Name = 'github.com';            Grupo = 'JDK, Python, kit'; Url = 'https://github.com/astral-sh/python-build-standalone' }
        [PSCustomObject]@{ Name = 'windows.php.net';       Grupo = 'PHP';              Url = 'https://windows.php.net/downloads/releases/releases.json' }
        [PSCustomObject]@{ Name = 'getcomposer.org';       Grupo = 'PHP (Composer)';   Url = 'https://getcomposer.org/versions' }
    )
}

function Test-Network {
    Write-Section "Red"

    # Las reglas de espejo se anuncian SIEMPRE, incluso con -SkipNetwork: no son
    # una prueba de red sino configuracion, y de donde descarga el kit no puede
    # quedar invisible en un informe. Ademas cambian como se lee todo lo demas
    # de esta seccion.
    $reglas = @(Get-SourceRules)
    if ($reglas.Count -gt 0) {
        Write-Check "Fuentes" "$($reglas.Count) regla(s) de espejo activas" 'warn'
        foreach ($r in $reglas) { Write-Detail "$($r.De)  ->  $($r.A)" }
        Write-Detail "Definidas en $SourcesFile"
        Write-Detail "El checksum tambien viene del espejo: se confia en el como en el proxy."
    }
    else {
        Write-Check "Fuentes" "oficiales (sin sources.json)" 'ok'
    }

    if ($SkipNetwork) {
        Write-Check "Pruebas de red" "omitidas (-SkipNetwork)" 'info'
        return
    }

    $proxy = Resolve-DownloadProxy -Uri ([Uri]"https://nodejs.org")
    if ($proxy) {
        Write-Check "Proxy" (Format-ProxyForDisplay $proxy) 'info'
        $fromEnv = $env:HTTPS_PROXY, $env:HTTP_PROXY, $env:ALL_PROXY | Where-Object { $_ }
        Write-Detail $(if ($fromEnv) { "origen: variable de entorno" } else { "origen: configuracion del sistema" })
    }
    else {
        Write-Check "Proxy" "ninguno (salida directa)" 'info'
    }

    Write-Check "TLS negociable" "$([Net.ServicePointManager]::SecurityProtocol)" 'ok'

    # Todos los dominios de los que depende el kit, con para que sirve cada uno
    # (Get-CorpNetTargets): asi el diagnostico de la red de la empresa cubre lo
    # de Android (dl.google.com), Gradle, Maven, PHP... y no solo unos pocos.
    $peticiones = @()
    foreach ($t in (Get-CorpNetTargets)) {
        # Se comprueba la URL por la que el kit saldria de verdad. Con un espejo
        # configurado, decir que nodejs.org es alcanzable no significaria nada:
        # el kit no va a ir ahi.
        $url = Resolve-KitUrl -Uri $t.Url -Quiet

        $params = @{
            Uri             = $url
            UseBasicParsing = $true
            TimeoutSec      = 25
            Method          = 'Head'
        }
        # Add-ProxyToRequest y no las dos lineas de siempre: si el proxy lleva
        # usuario y clave en la URL hay que enviarlos aparte. Poniendo la URL
        # entera en -Proxy se descartan, el proxy responde 407 a todo, y este
        # diagnostico acusaba al cortafuegos de bloquear todos los dominios.
        Add-ProxyToRequest -Params $params -Uri ([Uri]$url)
        $peticiones += [PSCustomObject]@{ Name = "$($t.Name) ($($t.Grupo))"; Params = $params }
    }

    # A la vez; los resultados se cuentan en el orden de siempre.
    foreach ($r in (Invoke-ParallelProbes -Peticiones $peticiones)) {
        if ($r.Ok) {
            Write-Check $r.Name "alcanzable ($($r.Ms) ms)" 'ok'
        }
        else {
            Write-Check $r.Name "NO alcanzable" 'fail'
            $hint = if ($r.Error) { Get-DownloadErrorHint -ErrorRecord $r.Error } else { $null }
            if ($hint) { Write-Detail $hint }
            elseif ($r.Error) { Write-Detail (Get-WebErrorText -ErrorRecord $r.Error) }
        }
    }
}

function Test-AngularInstall {
    Write-Section "Angular"

    if (-not (Test-Path $AngularRoot)) {
        Write-Check "Instalado" "no ($AngularRoot no existe)" 'info'
        Write-Detail "Instala con:  .\bin\setup\Setup-AngularEnv.bat -AngularVersion 20"
        return
    }

    $nodes = @(Get-ChildItem $AngularRoot -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^node-v(.+)-win-(?:x64|arm64)$' })

    if ($nodes.Count -eq 0) {
        Write-Check "Node.js" "ninguno en $AngularRoot" 'fail'
    }
    foreach ($n in $nodes) {
        $exe = Join-Path $n.FullName "node.exe"
        if (-not (Test-Path $exe)) {
            Write-Check "Node.js" "carpeta sin node.exe: $($n.Name)" 'fail'
            continue
        }

        $ver = Invoke-VersionProbe -Exe $exe
        if ($ver) {
            Write-Check "Node.js" "$ver  ($($n.Name))" 'ok'
        }
        else {
            Write-Check "Node.js" "node.exe no arranca ($($n.Name))" 'fail'
            Write-Detail "Instalacion corrupta; borra la carpeta y reejecuta el setup."
        }
    }

    $versions = @(Get-ChildItem $AngularRoot -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^angular-v(\d+)$' })

    if ($versions.Count -eq 0) {
        Write-Check "Angular CLI" "ninguno instalado" 'info'
        return
    }

    foreach ($v in ($versions | Sort-Object { [int]($_.Name -replace 'angular-v', '') })) {
        $num   = $v.Name -replace 'angular-v', ''
        $ngCmd = Join-Path $v.FullName "npm-global\ng.cmd"
        $shell = Join-Path $v.FullName "shell-v$num.bat"

        if (Test-Path $ngCmd) {
            Write-Check "Angular v$num" "instalado" 'ok'
        }
        else {
            Write-Check "Angular v$num" "falta ng.cmd en npm-global" 'fail'
            Write-Detail "Reejecuta:  .\bin\setup\Setup-AngularEnv.bat -AngularVersion $num"
        }

        if (-not (Test-Path $shell)) {
            Write-Check "  shell-v$num.bat" "falta" 'warn'

            # El Node con el que se instalo esta en el nombre de su carpeta; si
            # hay varias, se usa la unica que quede o se deja sin reparar.
            $nodeDirs = @(Get-ChildItem $AngularRoot -Directory -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match '^node-v(.+)-win-(?:x64|arm64)$' })
            if ($nodeDirs.Count -eq 1) {
                $nodePath = $nodeDirs[0].FullName
                $nodeVer  = $nodeDirs[0].Name -replace '^node-v|-win-(?:x64|arm64)$', ''
                Add-Fix -Description "regenerar shell-v$num.bat de Angular" `
                        -Arguments @{ AngularPath = $v.FullName; NodePath = $nodePath; Version = $num; NodeVersion = $nodeVer } `
                        -Action {
                    param($AngularPath, $NodePath, $Version, $NodeVersion)
                    Write-AngularShell -AngularPath $AngularPath -NodePath $NodePath -Version $Version -NodeVersion $NodeVersion | Out-Null
                }
            }
            else {
                Write-Detail "hay $($nodeDirs.Count) versiones de Node: no se puede deducir cual usaba"
                Write-Detail "reejecuta:  .\bin\setup\Setup-AngularEnv.bat -AngularVersion $num"
            }
        }
    }
}

function Test-PythonInstall {
    Write-Section "Python"

    if (-not (Test-Path $PythonRoot)) {
        Write-Check "Instalado" "no ($PythonRoot no existe)" 'info'
        Write-Detail "Instala con:  .\bin\setup\Setup-PythonEnv.bat -PythonVersion 3.12"
        return
    }

    $versions = @(Get-ChildItem $PythonRoot -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^python-\d+\.\d+$' })

    if ($versions.Count -eq 0) {
        Write-Check "Instalado" "ninguna version en $PythonRoot" 'info'
        return
    }

    foreach ($v in $versions) {
        $num = $v.Name -replace 'python-', ''
        $exe = Join-Path $v.FullName "python.exe"

        if (-not (Test-Path $exe)) {
            Write-Check "Python v$num" "falta python.exe" 'fail'
            continue
        }

        $tag = $num -replace '\.', ''

        $ver = Invoke-VersionProbe -Exe $exe
        $exeOk = [bool]$ver
        if ($exeOk) {
            Write-Check "Python v$num" "$ver" 'ok'
        }
        else {
            Write-Check "Python v$num" "python.exe no arranca" 'fail'
            Write-Detail "Instalacion corrupta; borra la carpeta y reejecuta el setup."
        }

        # SHA-256 del archivo con que se instalo. Con python-build-standalone se
        # comprobo contra su SHA256SUMS; con el embeddable de antes, python.org
        # no publicaba hash y era solo trazabilidad.
        $shaFile = Join-Path $v.FullName ".criisdevkit-sha256"
        if (Test-Path $shaFile) {
            Write-Check "  SHA-256 al instalar" (Get-Content -LiteralPath $shaFile -Raw).Trim() 'info'
        }

        # Las comprobaciones de fichero valen aunque el binario este roto: dicen
        # si ademas hay que rehacer la configuracion, no solo la descarga.
        $pth = Join-Path $v.FullName "python$tag._pth"
        $origenFile = Join-Path $v.FullName ".criisdevkit-origen"
        if (Test-Path $pth) {
            # El embeddable de python.org: es lo que instalaba el kit antes, y
            # funciona, pero sin venv ni tkinter.
            Write-Check "  tipo" "embeddable de python.org: sin venv ni tkinter" 'warn'
            Write-Detail "Para el completo:  .\bin\setup\Setup-PythonEnv.bat -PythonVersion $num -Force"
            Write-Detail "(-Force borra la carpeta; anota antes tus paquetes:  pip freeze > requirements.txt)"
        }
        elseif (Test-Path $origenFile) {
            Write-Check "  tipo" "completo, de $((Get-Content -LiteralPath $origenFile -Raw).Trim())" 'ok'
            if ($exeOk) {
                $mods = Invoke-NativeCommand -FilePath $exe -Arguments @('-I', '-c', 'import venv, tkinter, sqlite3, ssl') -Quiet
                if ($mods.ExitCode -eq 0) { Write-Check "  venv, tkinter, ssl" "disponibles" 'ok' }
                else {
                    Write-Check "  venv, tkinter, ssl" "falta alguno" 'fail'
                    Write-Detail "Instalacion incompleta. Reinstala con:  -PythonVersion $num -Force"
                }
            }
        }

        if (Test-Path $pth) {
            $content = Get-Content $pth -Raw
            $siteOk = $content -match '(?m)^\s*import site\s*$'
            $pkgOk  = $content -match '(?m)^\s*Lib\\site-packages\s*$'
            if ($siteOk -and $pkgOk) {
                Write-Check "  ._pth" "configurado" 'ok'
            }
            else {
                Write-Check "  ._pth" "sin parchear (pip no importara)" 'fail'
                Add-Fix -Description "parchear python$tag._pth (site + site-packages)" `
                        -Arguments @{ PthFile = $pth } -Action {
                    param($PthFile)
                    $l = Get-Content $PthFile
                    $l = $l | ForEach-Object { $_ -replace '^\s*#\s*import site\s*$', 'import site' }
                    if ($l -notcontains 'Lib\site-packages') { $l += 'Lib\site-packages' }
                    if ($l -notcontains 'import site') { $l += 'import site' }
                    Set-Content -Path $PthFile -Value $l -Encoding ASCII
                }
            }
        }
        elseif (-not (Test-Path $origenFile)) {
            # Ni embeddable ni con marca: una copia hecha a mano o de una version
            # del kit que no la dejaba. Se dice, sin darlo por roto.
            Write-Check "  tipo" "sin ._pth ni marca de origen" 'info'
        }

        $shell = Join-Path $v.FullName "py$tag-shell.bat"
        if (-not (Test-Path $shell)) {
            Write-Check "  py$tag-shell.bat" "falta" 'warn'
            Add-Fix -Description "regenerar py$tag-shell.bat" `
                    -Arguments @{ PythonPath = $v.FullName; Version = $num } -Action {
                param($PythonPath, $Version)
                Write-PythonShell -PythonPath $PythonPath -Version $Version | Out-Null
            }
        }

        # pip solo tiene sentido probarlo si el interprete arranca.
        if ($exeOk) {
            $pipVer = Invoke-VersionProbe -Exe $exe -Arguments @('-m', 'pip', '--version')
            if ($pipVer) {
                Write-Check "  pip" $pipVer 'ok'
            }
            else {
                Write-Check "  pip" "no responde" 'fail'
            }
        }
    }
}

function Test-JavaInstall {
    Write-Section "Java"

    # El estado de JAVA_HOME se revisa SIEMPRE, aunque el kit no haya instalado
    # ningun JDK: es una propiedad de la maquina, no del kit. Antes vivia dentro
    # de este bloque y los "return" de aqui abajo lo saltaban, justo en el caso
    # en que mas falta hace: un equipo sin nada del kit y con un JAVA_HOME
    # heredado apuntando a un JDK antiguo.
    try {
        if (-not (Test-Path $JavaRoot)) {
            Write-Check "Instalado" "no ($JavaRoot no existe)" 'info'
            Write-Detail "Instala con:  .\bin\setup\Setup-JavaEnv.bat -JavaVersion 21"
            return
        }

        $versions = @(Get-ChildItem $JavaRoot -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^jdk-(\d+)$' })

        if ($versions.Count -eq 0) {
            Write-Check "Instalado" "ninguna version en $JavaRoot" 'info'
            return
        }

        Show-JavaVersions -Versions $versions
    }
    finally {
        Test-JavaHome
    }
}

function Show-JavaVersions {
    param($Versions)

    foreach ($v in ($Versions | Sort-Object { [int]($_.Name -replace 'jdk-', '') })) {
        $num = $v.Name -replace 'jdk-', ''
        $exe = Join-Path $v.FullName "bin\java.exe"

        if (-not (Test-Path $exe)) {
            Write-Check "JDK $num" "falta bin\java.exe" 'fail'
            continue
        }

        # java -version escribe en stderr, de ahi que se lea la salida completa.
        $ver = Invoke-VersionProbe -Exe $exe -Arguments @('-version')
        if ($ver) {
            Write-Check "JDK $num" $ver 'ok'
        }
        else {
            Write-Check "JDK $num" "java.exe no arranca" 'fail'
            Write-Detail "Instalacion corrupta; reinstala con -JavaVersion $num -Force"
        }

        $shell = Join-Path $v.FullName "java$num-shell.bat"
        if (-not (Test-Path $shell)) {
            Write-Check "  java$num-shell.bat" "falta" 'warn'
            $rel = $null
            $mk = Join-Path $v.FullName ".criisdevkit-release"
            if (Test-Path $mk) { $rel = (Get-Content $mk -Raw).Trim() }
            Add-Fix -Description "regenerar java$num-shell.bat" `
                    -Arguments @{ JdkPath = $v.FullName; Major = $num; Release = $rel } -Action {
                param($JdkPath, $Major, $Release)
                Write-JavaShell -JdkPath $JdkPath -Major $Major -Release $Release | Out-Null
            }
        }
    }

}

function Test-JavaHome {
    # JAVA_HOME decide con que JDK compilan Maven, Gradle y los IDE, asi que
    # importa mas que el PATH y conviene decir cual manda y de donde sale.
    $userHome    = [Environment]::GetEnvironmentVariable('JAVA_HOME', 'User')
    $machineHome = [Environment]::GetEnvironmentVariable('JAVA_HOME', 'Machine')

    if ($userHome) {
        $exists = Test-Path -LiteralPath $userHome
        Write-Check "JAVA_HOME (usuario)" $userHome $(if ($exists) { 'ok' } else { 'fail' })
        if (-not $exists) {
            Write-Detail "La carpeta no existe: Maven y Gradle fallarian."
            Add-Fix -Description "retirar JAVA_HOME de usuario (apunta a una carpeta borrada)" -Action {
                [Environment]::SetEnvironmentVariable('JAVA_HOME', $null, 'User')
            }
        }
        if ($machineHome) { Write-Detail "tapa al de maquina: $machineHome" }
    }
    elseif ($machineHome) {
        Write-Check "JAVA_HOME (maquina)" $machineHome 'info'
        Write-Detail "Para que Maven/Gradle usen el JDK del kit:  -SetJavaHome"
    }
    else {
        Write-Check "JAVA_HOME" "sin definir" 'info'
    }

    # JAVA_HOME OBSOLETO. Es un fallo silencioso y muy comun: 'java' en consola
    # responde una version y Maven, Gradle o un IDE compilan con OTRA, porque
    # ellos leen JAVA_HOME y no el PATH. Visto en un equipo real donde 'java'
    # daba 24 y JAVA_HOME apuntaba a un jdk1.8.0_202 de 2019: todo se compilaba
    # contra Java 8 y nada lo decia.
    $homeEfectivo = if ($userHome) { $userHome } else { $machineHome }
    if ($homeEfectivo) {
        $verHome = Get-JdkVersionAt -JavaHome $homeEfectivo
        $mayHome = Get-JavaMajor -Version $verHome
        if ($verHome) { Write-Detail "el JDK de JAVA_HOME es $verHome" }

        $verPath = $null
        $javaPath = Get-Command java -ErrorAction SilentlyContinue
        if ($javaPath) {
            $run = Invoke-NativeCommand -FilePath $javaPath.Source -Arguments @('-version') -Quiet
            if ($run.Output -match 'version "([^"]+)"') { $verPath = $Matches[1] }
        }
        $mayPath = Get-JavaMajor -Version $verPath

        if ($mayHome -and $mayPath -and $mayHome -eq $mayPath) {
            Write-Check "JAVA_HOME vs java" "coinciden (Java $mayHome)" 'ok'
        }
        elseif ($mayHome -and $mayPath -and $mayHome -lt $mayPath) {
            # El caso peligroso: compilas con un Java MAS VIEJO del que crees.
            Write-Check "JAVA_HOME vs java" "descuadrados: $verHome frente a $verPath" 'warn'
            Write-Detail "'java' en consola responde $verPath, pero Maven, Gradle y los IDE"
            Write-Detail "leen JAVA_HOME: compilarian con Java $mayHome."
            Write-Detail "Alinearlo NO necesita admin, el JAVA_HOME de usuario gana al de maquina:"
            Write-Detail "  .\bin\setup\Setup-JavaEnv.bat -SetJavaHome"
            Write-Detail "OJO: cambia con que JDK compilan TODOS tus proyectos."
        }
        elseif ($mayHome -and $mayPath) {
            # JAVA_HOME es MAS NUEVO que el java del PATH. Menos peligroso que
            # al reves -compilas con el moderno- pero siguen sin coincidir, y
            # antes esto se anunciaba como "coinciden" solo porque la
            # comprobacion miraba unicamente si JAVA_HOME estaba anticuado.
            Write-Check "JAVA_HOME vs java" "distintos: $verHome frente a $verPath" 'warn'
            Write-Detail "Maven, Gradle y los IDE usan Java $mayHome (JAVA_HOME), pero 'java'"
            Write-Detail "en consola responde $verPath, que gana desde el PATH de maquina."
            $kitJdk = Get-KitJavaHome
            if ($kitJdk) {
                $lineaKit = Split-Path -Leaf $kitJdk
                Write-Detail "Para que tambien la consola use el del kit:"
                Write-Detail "  .\bin\env\Use-Env.bat -Runtime Java -Version $($lineaKit -replace '^jdk-','')"
            }
        }
    }
}

function Test-NodeInstall {
    <#
        La Node SUELTA, la que instala Setup-NodeEnv en Node\. La que vive dentro
        de Angular\ se reporta en la seccion de Angular: son independientes y
        conviene verlas por separado para no creer que sobra una.
    #>
    Write-Section "Node (suelto)"

    $nodeRoot = Join-Path $WorkspaceRoot "Node"
    if (-not (Test-Path $nodeRoot)) {
        Write-Check "Instalado" "no ($nodeRoot no existe)" 'info'
        Write-Detail "Instala con:  .\bin\setup\Setup-NodeEnv.bat"
        return
    }

    $dirs = @(Get-ChildItem $nodeRoot -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^node-(\d+)$' })

    if ($dirs.Count -eq 0) {
        Write-Check "Instalado" "ninguna version en $nodeRoot" 'info'
        return
    }

    foreach ($d in $dirs) {
        $null = $d.Name -match '^node-(\d+)$'
        $major = $Matches[1]
        $exe = Join-Path $d.FullName "node.exe"

        if (-not (Test-Path $exe)) {
            Write-Check "Node $($d.Name)" "falta node.exe" 'fail'
            Write-Detail "Instalacion corrupta; reejecuta .\bin\setup\Setup-NodeEnv.bat"
            continue
        }

        $ver = Invoke-VersionProbe -Exe $exe
        if ($ver) { Write-Check "Node v$major" $ver 'ok' }
        else      { Write-Check "Node v$major" "node.exe no arranca" 'fail' }

        $shell = Join-Path $d.FullName "node$major-shell.bat"
        if (-not (Test-Path $shell)) {
            Write-Check "  node$major-shell.bat" "falta" 'warn'
            Add-Fix -Description "regenerar node$major-shell.bat" `
                    -Arguments @{ Path = $d.FullName; Version = $ver } `
                    -Action {
                        param($Path, $Version)
                        Write-NodeShell -NodePath $Path -Version ($Version -replace '^v','') | Out-Null
                    }
        }
    }
}

function Test-GitInstall {
    <#
        Git portable, el que instala Setup-GitEnv en Git\. No se comprueba
        contra el "git" del PATH a secas: si hay uno de maquina instalado por
        IT, el del kit puede estar tapado, y eso lo dice la seccion de
        conflictos de PATH, no esta.
    #>
    Write-Section "Git (portable)"

    if (-not (Test-Path $GitRoot)) {
        Write-Check "Instalado" "no ($GitRoot no existe)" 'info'
        Write-Detail "Instala con:  .\bin\setup\Setup-GitEnv.bat"
        return
    }

    $dirs = @(Get-ChildItem $GitRoot -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^git-(\d+\.\d+)$' })

    if ($dirs.Count -eq 0) {
        Write-Check "Instalado" "ninguna version en $GitRoot" 'info'
        return
    }

    foreach ($d in $dirs) {
        $null = $d.Name -match '^git-(\d+\.\d+)$'
        $linea = $Matches[1]
        $exe = Join-Path $d.FullName "cmd\git.exe"

        if (-not (Test-Path $exe)) {
            Write-Check "Git $($d.Name)" "falta cmd\git.exe" 'fail'
            Write-Detail "Instalacion corrupta; reejecuta .\bin\setup\Setup-GitEnv.bat -Force"
            continue
        }

        $ver = Invoke-VersionProbe -Exe $exe
        if ($ver) { Write-Check "Git $linea" $ver 'ok' }
        else      { Write-Check "Git $linea" "git.exe no arranca" 'fail' }

        # Git Bash es la mitad del valor de PortableGit; si falta, la
        # instalacion sirve pero esta coja.
        if (-not (Test-Path (Join-Path $d.FullName "git-bash.exe"))) {
            Write-Check "  git-bash.exe" "falta" 'warn'
            Write-Detail "Reinstala con:  .\bin\setup\Setup-GitEnv.bat -Force"
        }

        # Si post-install.bat sigue ahi es que no llego a ejecutarse: git
        # funciona, pero el entorno de Git Bash quedo a medias.
        if (Test-Path (Join-Path $d.FullName "post-install.bat")) {
            Write-Check "  post-instalacion" "sin completar" 'warn'
            Write-Detail "Git funciona, pero Git Bash puede ir justo. Reinstala con -Force."
        }

        $shell = Join-Path $d.FullName ("git$($linea -replace '\.','')-shell.bat")
        if (-not (Test-Path $shell)) {
            Write-Check "  $(Split-Path -Leaf $shell)" "falta" 'warn'
            Add-Fix -Description "regenerar $(Split-Path -Leaf $shell)" `
                    -Arguments @{ Path = $d.FullName; Version = $ver } `
                    -Action {
                        param($Path, $Version)
                        $v = ($Version -replace '^git version ', '') -replace '\.windows\.', '.'
                        Write-GitShell -GitPath $Path -Version $v | Out-Null
                    }
        }
    }
}

function Test-BuildToolInstall {
    <#
        Maven y Gradle se comprueban igual: una carpeta por linea, un ejecutable
        en bin\, un shell generado, y la version leida de un jar en vez de
        ejecutando la herramienta -las dos necesitan JAVA_HOME y ninguna arranca
        rapido-. Por eso es una sola funcion con parametros y no dos copias.
    #>
    param(
        [string]$Titulo,
        [string]$Root,
        [string]$Prefijo,        # 'maven'  /  'gradle'
        [string]$ExeRel,         # 'bin\mvn.cmd'
        [string]$ShellPrefijo,   # 'mvn'  /  'gradle'
        [string]$JarGlob,        # 'lib\maven-core-*.jar'
        [string]$JarRegex,
        [string]$SetupBat
    )

    Write-Section $Titulo

    if (-not (Test-Path $Root)) {
        Write-Check "Instalado" "no ($Root no existe)" 'info'
        Write-Detail "Instala con:  $SetupBat"
        return
    }

    $dirs = @(Get-ChildItem $Root -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match "^$Prefijo-(\d+\.\d+)$" })

    if ($dirs.Count -eq 0) {
        Write-Check "Instalado" "ninguna version en $Root" 'info'
        return
    }

    foreach ($d in $dirs) {
        $null = $d.Name -match "^$Prefijo-(\d+\.\d+)$"
        $linea = $Matches[1]

        if (-not (Test-Path (Join-Path $d.FullName $ExeRel))) {
            Write-Check "$Titulo $($d.Name)" "falta $ExeRel" 'fail'
            Write-Detail "Instalacion corrupta; reejecuta $SetupBat -Force"
            continue
        }

        $ver = $linea
        $jar = @(Get-ChildItem -Path (Join-Path $d.FullName $JarGlob) -ErrorAction SilentlyContinue)
        if ($jar.Count -gt 0 -and $jar[0].Name -match $JarRegex) { $ver = $Matches[1] }
        Write-Check "$Titulo $linea" $ver 'ok'

        $shell = Join-Path $d.FullName "$ShellPrefijo$($linea -replace '\.','')-shell.bat"
        if (-not (Test-Path $shell)) {
            Write-Check "  $(Split-Path -Leaf $shell)" "falta" 'warn'
            Write-Detail "Regeneralo con:  $SetupBat -Force"
        }
        elseif (-not ((Get-Content -LiteralPath $shell -Raw) -match 'JAVA_HOME')) {
            # El shell se genero cuando no habia ningun JDK del kit. La
            # herramienta esta bien, pero no arrancara.
            Write-Check "  JAVA_HOME en el shell" "sin definir" 'warn'
            Write-Detail "Se genero sin JDK del kit. Instala uno y reejecuta $SetupBat -Force"
        }
        else {
            # A que JDK ata el shell por defecto. Con varios instalados no es
            # obvio, y es justo lo que decide con que Java compila.
            $jh = Get-ShellJavaHome -ShellBat $shell
            if ($jh -and -not (Test-Path -LiteralPath $jh)) {
                # Apunta a un JDK borrado: la herramienta no arranca, y el error
                # de Java no menciona la desinstalacion que lo provoco.
                Write-Check "  JAVA_HOME del shell" "$(Split-Path -Leaf $jh) (ya no existe)" 'fail'
                Add-Fix -Description "reapuntar $(Split-Path -Leaf $shell) al JDK mas alto que quede" `
                        -Arguments @{ Tool = $Titulo; Path = $d.FullName; Version = $ver } `
                        -Action {
                            param($Tool, $Path, $Version)
                            Write-BuildToolShell -Tool $Tool -ToolPath $Path -Version $Version `
                                                 -JavaHome (Get-KitJavaHome) | Out-Null
                        }
            }
            elseif ($jh) {
                Write-Check "  JAVA_HOME del shell" (Split-Path -Leaf $jh) 'ok'
            }
        }

        # Los shells por JDK: uno por cada Java instalado, para proyectos que
        # piden Javas distintos.
        $jdks = @(Get-KitJdkLines)
        $porJdk = @(Get-ChildItem -LiteralPath $d.FullName -Filter "$ShellPrefijo*-java*-shell.bat" -ErrorAction SilentlyContinue |
                    ForEach-Object { if ($_.Name -match '-java(\d+)-shell\.bat$') { $Matches[1] } } |
                    Sort-Object { [int]$_ })

        if ($jdks.Count -ge 2) {
            $faltan = @($jdks | Where-Object { $porJdk -notcontains $_ })
            if ($faltan.Count -eq 0) {
                Write-Check "  Shells por JDK" ("Java " + ($porJdk -join ', ')) 'ok'
            }
            else {
                Write-Check "  Shells por JDK" ("falta Java " + ($faltan -join ', ')) 'warn'
                # Se repara aqui y no mandando reejecutar el Setup: escribir estos
                # .bat es local, y el Setup consultaria la red para acabar
                # haciendo lo mismo.
                Add-Fix -Description "escribir los shells por JDK que faltan en $($d.Name) (Java $($faltan -join ', '))" `
                        -Arguments @{ Tool = $Titulo; Path = $d.FullName; Version = $ver } `
                        -Action {
                            param($Tool, $Path, $Version)
                            Write-BuildToolShellsPorJdk -Tool $Tool -ToolPath $Path -Version $Version | Out-Null
                        }
            }
        }
        elseif ($porJdk.Count -gt 0) {
            # Sobra: quedo de cuando habia mas de un JDK.
            Write-Check "  Shells por JDK" ("sobran (Java " + ($porJdk -join ', ') + ")") 'warn'
            Add-Fix -Description "retirar $($porJdk.Count) shell(s) por JDK que sobran en $($d.Name)" `
                    -Arguments @{ Tool = $Titulo; Path = $d.FullName; Version = $ver } `
                    -Action {
                        param($Tool, $Path, $Version)
                        Write-BuildToolShellsPorJdk -Tool $Tool -ToolPath $Path -Version $Version | Out-Null
                    }
        }
    }
}

function Get-NetworkProbeResult {
    <#
        Interpreta como le fue a una herramienta al intentar bajar algo: lee su
        codigo de salida y lo que escribio, y lo traduce a un estado con una
        pista en lenguaje claro. Puro: no toca la red, para poder probarlo.

        Estados: ok | certificado (la red re-firma el HTTPS y la herramienta no
        conoce la CA) | proxy (pide usuario y clave) | bloqueado (no se llego) |
        error (otra cosa). El certificado se mira antes que el resto: es el fallo
        tipico de la red del trabajo y el mas accionable.
    #>
    param([int]$Codigo, [AllowEmptyString()][string]$Salida)
    $t = "$Salida"
    if ($Codigo -eq 0) { return [PSCustomObject]@{ Estado = 'ok'; Pista = $null } }
    if ($t -match '(?i)PKIX|unable to get local issuer|certificate verify failed|self.signed certificate|SSL certificate problem|trust anchor|SunCertPathBuilder|unable to find valid certification|SEC_E_UNTRUSTED|schannel') {
        return [PSCustomObject]@{ Estado = 'certificado'; Pista = 'La red abre el HTTPS con el certificado de la empresa y esta herramienta no lo conoce. Ponle la CA de la empresa (opcion 24 / Use-CorpCert, o el Diagnostico y reparar) y reintenta.' }
    }
    if ($t -match '(?i)\b407\b|proxy authentication|proxyauthenticationrequired|authenticationrequired') {
        return [PSCustomObject]@{ Estado = 'proxy'; Pista = 'El proxy pide usuario y clave. Ponlos antes de reintentar:  set HTTPS_PROXY=http://usuario:clave@proxy:puerto' }
    }
    if ($t -match '(?i)could not resolve|couldn.t resolve|getaddrinfo|could not connect|connection timed out|timed out|connection refused|network is unreachable|no such host|actively refused|unknownhost') {
        return [PSCustomObject]@{ Estado = 'bloqueado'; Pista = 'No se llego al servidor: puede que el cortafuegos no deje salir a ese dominio.' }
    }
    return [PSCustomObject]@{ Estado = 'error'; Pista = $null }
}

function Show-NetworkProbe {
    <# Pinta el resultado de una prueba de descarga real (Get-NetworkProbeResult). #>
    param([string]$Nombre, [int]$Codigo, [AllowEmptyString()][string]$Salida)
    $res = Get-NetworkProbeResult -Codigo $Codigo -Salida $Salida
    if ($res.Estado -eq 'ok') { Write-Check $Nombre "baja (descarga real)" 'ok'; return }
    $texto = switch ($res.Estado) {
        'certificado' { 'no se fia del certificado de la red' }
        'proxy'       { 'el proxy pide usuario y clave' }
        'bloqueado'   { 'no se llego al servidor' }
        default       { 'fallo' }
    }
    Write-Check $Nombre $texto 'fail'
    if ($res.Pista) { Write-Detail $res.Pista }
}

function Test-CorpNetEndToEnd {
    <#
        Prueba la red "de verdad": en vez de solo mirar si se llega a los
        dominios (eso ya lo hace Test-Network, por la pila de Windows), baja algo
        pequeno POR LA VIA DE CADA HERRAMIENTA, que es lo que de verdad importa
        porque cada una confia en su propio almacen de certificados:

          git            -> git ls-remote        (la CA de git)
          pip (Python)   -> una peticion de Python (su CA)
          Maven / Gradle -> una peticion con el JDK (su cacerts)

        Es mas lenta, asi que solo corre con Doctor-Env -Red. Lo que no este
        instalado se salta.
    #>
    Write-Section "Red de la empresa (a fondo)"
    $algo = $false

    $git = @(Get-ChildItem (Join-Path $WorkspaceRoot 'Git') -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'cmd\git.exe') } |
        Sort-Object Name -Descending | Select-Object -First 1)
    if ($git.Count) {
        $algo = $true
        $r = Invoke-NativeCommand -FilePath (Join-Path $git[0].FullName 'cmd\git.exe') -Arguments @('ls-remote', 'https://github.com/git/git', 'HEAD') -Quiet
        Show-NetworkProbe -Nombre 'git (github.com)' -Codigo $r.ExitCode -Salida ([string]$r.Output)
    }

    $py = @(Get-ChildItem (Join-Path $WorkspaceRoot 'Python') -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'python.exe') } |
        Sort-Object Name -Descending | Select-Object -First 1)
    if ($py.Count) {
        $algo = $true
        $code = "import urllib.request as u; u.urlopen('https://pypi.org/simple/pip/', timeout=20).read(64); print('OK')"
        $r = Invoke-NativeCommand -FilePath (Join-Path $py[0].FullName 'python.exe') -Arguments @('-c', $code) -Quiet
        Show-NetworkProbe -Nombre 'pip / Python (pypi.org)' -Codigo $r.ExitCode -Salida ([string]$r.Output)
    }

    $jdk = if (Get-Command Get-KitJdkForAndroid -ErrorAction SilentlyContinue) { Get-KitJdkForAndroid } else { $null }
    if ($jdk -and (Test-Path -LiteralPath (Join-Path $jdk 'bin\java.exe'))) {
        $algo = $true
        # Java 11+ ejecuta un .java suelto sin compilar; los JDK del kit para
        # esto son 17/21. El nombre de la clase va fijo (sin guiones).
        $probe = Join-Path ([IO.Path]::GetTempPath()) ("kitnetprobe-" + [Guid]::NewGuid().ToString('N').Substring(0, 8) + ".java")
        $src = @(
            'import java.net.*;',
            'public class KitNetProbe {',
            '  public static void main(String[] a) throws Exception {',
            '    HttpURLConnection c=(HttpURLConnection)new URL(a[0]).openConnection();',
            '    c.setConnectTimeout(20000); c.setReadTimeout(20000);',
            '    c.getInputStream().read();',
            '    System.out.println("OK "+c.getResponseCode());',
            '  }',
            '}'
        ) -join "`r`n"
        [IO.File]::WriteAllText($probe, $src, (New-Object System.Text.UTF8Encoding($false)))
        try {
            foreach ($h in @('https://services.gradle.org/versions/current', 'https://repo.maven.apache.org/maven2/')) {
                $r = Invoke-NativeCommand -FilePath (Join-Path $jdk 'bin\java.exe') -Arguments @($probe, $h) -Quiet
                $etq = if ($h -match 'gradle') { 'Gradle (JDK, services.gradle.org)' } else { 'Maven (JDK, repo.maven.apache.org)' }
                Show-NetworkProbe -Nombre $etq -Codigo $r.ExitCode -Salida ([string]$r.Output)
            }
        }
        finally { Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue }
    }

    if (-not $algo) {
        Write-Check "Herramientas" "ninguna instalada (git, Python o un JDK)" 'info'
        Write-Detail "Instala alguna y repite para probar su descarga de verdad."
    }
}

function Test-DownloadCacheDeep {
    <#
        Repasa la cache de descargas a fondo: recalcula el hash de CADA archivo y
        avisa de los que ya no cuadran (corruptos, o a medias). Es lento -lee cada
        byte-, por eso solo corre con Doctor-Env -Cache. Los corruptos no sirven
        (se recalcularian igual al usarlos) y se pueden quitar con -Fix.
    #>
    Write-Section "Cache de descargas (a fondo)"
    $r = Get-DownloadCacheReport
    if ($r.Archivos -eq 0) { Write-Check "Cache" "vacia" 'ok'; return }

    Write-Check "Cache" ("{0} archivo(s), {1:N0} MB" -f $r.Archivos, ($r.Bytes / 1MB)) 'info'
    Write-Detail "En $($r.Carpeta). Se puede borrar entera sin romper nada: solo se volveria a descargar."

    if ($r.Corruptos.Count -eq 0) {
        Write-Check "Integridad" "todo cuadra con su hash" 'ok'
    }
    else {
        Write-Check "Integridad" "$($r.Corruptos.Count) archivo(s) que ya no cuadran con su hash" 'warn'
        Write-Detail "No sirven (se recalcularian igual al usarlos); se pueden quitar para ganar espacio."
        Add-Fix -Description "quitar $($r.Corruptos.Count) archivo(s) corrupto(s) de la cache de descargas" `
                -Arguments @{ Rutas = $r.Corruptos } `
                -Action { param($Rutas) Remove-CacheEntries -Rutas $Rutas | Out-Null }
    }
}

function Get-CertExpiryStatus {
    <#
        El estado de vigencia de un certificado por su fecha de caducidad
        (-NotAfter): 'caducado' si ya paso, 'pronto' si le quedan -DiasAviso dias
        o menos, 'ok' si no. Devuelve tambien Dias (los que faltan; negativo si
        ya caduco). Puro: la fecha de "ahora" se pasa, para poder probarlo.
    #>
    param(
        [Parameter(Mandatory=$true)][datetime]$NotAfter,
        [datetime]$Ahora = (Get-Date),
        [int]$DiasAviso = 30
    )
    $dias = [int][math]::Floor(($NotAfter - $Ahora).TotalDays)
    $estado = if ($dias -lt 0) { 'caducado' } elseif ($dias -le $DiasAviso) { 'pronto' } else { 'ok' }
    return [PSCustomObject]@{ Estado = $estado; Dias = $dias }
}

function Get-CorpCaExpiry {
    <# La fecha de caducidad (NotAfter) de la CA de la empresa guardada, o $null
       si no se puede leer. #>
    param([string]$Ruta = $CorpCaFile)
    if (-not (Test-Path -LiteralPath $Ruta)) { return $null }
    try {
        $c = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2
        $c.Import([IO.File]::ReadAllBytes($Ruta))
        return $c.NotAfter
    }
    catch { return $null }
}

function Test-CorpNet {
    <#
        Si las herramientas del kit estan preparadas para una red que inspecciona
        el HTTPS.

        Solo se dice algo cuando hay una CA guardada: sin ella no se sabe si esta
        red intercepta nada, y avisar de que "falta" un certificado que quiza no
        haga falta seria ruido en la mayoria de los equipos.
    #>
    if (-not (Test-Path -LiteralPath $CorpCaFile)) { return }

    $filas = @(Get-CorpNetStatus)
    if ($filas.Count -eq 0) { return }

    Write-Section "Red corporativa (CA y proxy)"

    $faltan = @($filas | Where-Object { -not $_.Ok })

    foreach ($f in $filas) {
        if ($f.Ok) {
            Write-Check $f.Nombre "$($f.Que) en $($f.Donde)" 'ok'
        }
        else {
            Write-Check $f.Nombre "sin $($f.Que) ($($f.Donde))" 'warn'
        }
    }

    # Si la CA de la empresa caduca, el HTTPS por el proxy deja de funcionar de
    # golpe y el error no menciona nada de esto: mejor avisar antes.
    $notAfter = Get-CorpCaExpiry -Ruta $CorpCaFile
    if ($notAfter) {
        $vig = Get-CertExpiryStatus -NotAfter $notAfter
        $fecha = $notAfter.ToString('yyyy-MM-dd')
        switch ($vig.Estado) {
            'caducado' {
                Write-Check "Vigencia de la CA" "CADUCADA hace $([math]::Abs($vig.Dias)) dia(s) (el $fecha)" 'fail'
                Write-Detail "El HTTPS por el proxy fallara. Pide a IT la CA nueva y ponla (opcion 24 / Use-CorpCert, o el Diagnostico y reparar)."
            }
            'pronto' {
                Write-Check "Vigencia de la CA" "caduca en $($vig.Dias) dia(s) (el $fecha)" 'warn'
                Write-Detail "Antes de que caduque, pide a IT la CA nueva y ponla, para no quedarte sin HTTPS de repente."
            }
            default {
                Write-Check "Vigencia de la CA" "vale hasta el $fecha" 'ok'
            }
        }
    }

    if ($faltan.Count -gt 0) {
        # Cada herramienta falla distinto y ninguno de esos errores menciona el
        # proxy ni la empresa, que es lo que hace esto dificil de relacionar.
        Write-Detail "Java y Maven: 'PKIX path building failed'. Node: SELF_SIGNED_CERT_IN_CHAIN."
        Write-Detail "pip: SSLCertVerificationError. Git: 'SSL certificate problem'."
        Add-Fix -Description "poner la CA y el proxy en $($faltan.Count) herramienta(s) del kit" `
                -Action {
                    Sync-CorpNet | Out-Null
                    Update-GeneratedShells | Out-Null
                }
    }
}

function Test-VSCodeJavaRuntimes {
    <#
        Si VS Code conoce los JDK del kit.

        Del VS Code instalado en el equipo solo se dice algo si YA tiene JDK del
        kit registrados. Ese editor no lo gestiona el kit -sus ajustes son
        personales- y avisar de que "le falta" algo que nunca se pidio seria
        reganar por no hacer una cosa que nadie ha decidido hacer.
    #>
    $lineas = @(Get-KitJdkLines)
    if ($lineas.Count -eq 0) { return }

    $targets = @(Get-VSCodeSettingsTargets)
    if ($targets.Count -eq 0) { return }

    $dicho = $false

    foreach ($t in $targets) {
        $existe = Test-Path -LiteralPath $t.Ruta

        $cfg = $null
        $ilegible = $false
        if ($existe) {
            try { $cfg = Get-Content -LiteralPath $t.Ruta -Raw | ConvertFrom-Json }
            catch { $ilegible = $true }
        }

        $reg = @()
        if ($cfg -and $cfg.PSObject.Properties['java.configuration.runtimes']) {
            $reg = @($cfg.'java.configuration.runtimes')
        }

        $delKit = @($reg | Where-Object { $_.path -and ([string]$_.path).StartsWith($JavaRoot, [StringComparison]::OrdinalIgnoreCase) } |
                   ForEach-Object { if ((Split-Path -Leaf ([string]$_.path)) -match '^jdk-(\d+)$') { $Matches[1] } })

        # El del equipo, si no se ha optado por gestionarlo, no se menciona.
        if (-not $t.DelKit -and $delKit.Count -eq 0) { continue }

        if (-not $dicho) { Write-Section "VS Code y los JDK"; $dicho = $true }

        # El del equipo necesita -Global: sin el, el comando ni lo mira.
        $cmd = ".\bin\env\Use-VSCodeJava.bat" + $(if ($t.DelKit) { "" } else { " -Global" })

        if (-not $existe) {
            Write-Check $t.Etiqueta "sin ajustes; no conoce ningun JDK del kit" 'info'
            Write-Detail "Registralos con:  $cmd"
            continue
        }
        if ($ilegible) {
            # Con comentarios no se puede leer, y tampoco se reescribiria.
            Write-Check $t.Etiqueta "settings.json con comentarios; no se puede leer" 'info'
            continue
        }

        $faltan = @($lineas | Where-Object { $delKit -notcontains $_ })
        $sobran = @($delKit | Where-Object { $lineas -notcontains $_ })

        # Registrar los JDK no sirve de nada si ese VS Code no tiene la extension
        # que los lee. El portable del kit viene sin ninguna.
        if (@(Get-VSCodeExtensions -SettingsPath $t.Ruta) -notcontains 'redhat.java') {
            Write-Check $t.Etiqueta "sin la extension de Java" 'warn'
            Write-Detail "Lo registrado no lo lee nadie hasta instalarla."
            Write-Detail "Instalala con:  $cmd -InstallExtension"
            continue
        }

        if ($delKit.Count -eq 0) {
            Write-Check $t.Etiqueta "no conoce los JDK del kit" 'info'
            Write-Detail "Cada proyecto usaria el JAVA_HOME global en vez del JDK que pide."
            Write-Detail "Registralos con:  $cmd"
        }
        elseif ($faltan.Count -gt 0 -or $sobran.Count -gt 0) {
            $q = @()
            if ($faltan.Count -gt 0) { $q += "falta Java $($faltan -join ', ')" }
            if ($sobran.Count -gt 0) { $q += "sobra Java $($sobran -join ', ')" }
            Write-Check $t.Etiqueta ($q -join '; ') 'warn'
            # Reescribir ese settings.json es local: no hace falta mandar al
            # usuario a un comando aparte, ni menos a reinstalar nada.
            Add-Fix -Description "poner al dia los JDK de $($t.Etiqueta)" `
                    -Arguments @{ Ruta = $t.Ruta } `
                    -Action {
                        param($Ruta)
                        Update-VSCodeJavaRuntimes -Ruta $Ruta | Out-Null
                    }
        }
        else {
            $porDefecto = @($reg | Where-Object { $_.default }).name -join ','
            $txt = "Java $($delKit -join ', ')"
            if ($porDefecto) { $txt += "   (por defecto $porDefecto)" }
            Write-Check $t.Etiqueta $txt 'ok'
        }
    }
}

function Test-DebugTooling {
    <#
        Depurar en VS Code (Android y PHP): si el VS Code que se usaria -el MISMO
        que eligen Start-AndroidApp -Depurar y Start-PhpDebug (Get-VSCodeObjetivo)-
        tiene las extensiones de depuracion y, si es el portable del kit, si esta
        sin Modo restringido.

        Solo sale si hay algo que depurar (el SDK de Android o algun PHP del kit):
        a quien no usa ninguno no se le habla de extensiones que no necesita.

        Una extension que falta es 'info' y no aviso: se instala sola la primera
        vez que depuras. -Fix NO la instala: necesita red, y Doctor solo repara en
        local (ver Add-Fix). Lo que si repara es el Modo restringido del portable
        del kit, que es reescribir su settings.json. El de tu VS Code no se toca:
        su seguridad es tuya; solo se dice como confiar una carpeta.
    #>
    $sdk = Get-Variable -Name AndroidSdk -ValueOnly -ErrorAction SilentlyContinue
    $hayAndroid = [bool]($sdk -and (Test-Path -LiteralPath (Join-Path $sdk 'platform-tools')))
    $hayPhp = [bool]((Get-Command Get-InstalledPhp -ErrorAction SilentlyContinue) -and @(Get-InstalledPhp).Count -gt 0)
    if (-not $hayAndroid -and -not $hayPhp) { return }

    Write-Section "Depuracion (VS Code)"

    $ed = Get-VSCodeObjetivo
    if (-not $ed) {
        Write-Check "Editor" "no hay VS Code" 'info'
        Write-Detail "Depurar necesita uno: el tuyo, o el portable con  .\bin\setup\Setup-VSCodeEnv.bat"
        return
    }
    Write-Check "Editor" $ed.Etiqueta 'ok'
    if (-not $ed.DelKit) {
        Write-Detail "Si un proyecto abre en Modo restringido: Ctrl+Shift+P > 'Workspaces: Manage Workspace Trust' > Trust."
    }

    $necesarias = @(Get-DebugExtensionsNecesarias -Android:$hayAndroid -Php:$hayPhp)
    $faltan = @(Select-VSCodeExtensionsFaltan -Instaladas @(Get-VSCodeExtensions -SettingsPath $ed.Settings) `
                                              -Necesita @($necesarias | ForEach-Object { $_.Id }))
    foreach ($n in $necesarias) {
        if ($faltan -contains $n.Id) {
            Write-Check $n.Nombre "falta (para depurar $($n.Para))" 'info'
            Write-Detail "Se instala sola la primera vez que depures (opcion $($n.Opcion) del menu)."
        }
        else {
            Write-Check $n.Nombre "instalada" 'ok'
        }
    }

    if (-not $ed.DelKit) { return }

    # El portable del kit: el Modo restringido le quita extensiones y depuracion.
    $s = Read-VSCodeSettings -Ruta $ed.Settings
    if (-not $s.Legible) {
        Write-Check "Modo restringido" "settings.json con comentarios; no se puede leer" 'info'
        return
    }
    $apagado = ($s.Ajustes -and $s.Ajustes.PSObject.Properties['security.workspace.trust.enabled'] -and
                $s.Ajustes.'security.workspace.trust.enabled' -eq $false)
    if ($apagado) {
        Write-Check "Modo restringido" "desactivado" 'ok'
        return
    }
    Write-Check "Modo restringido" "activo: sin extensiones ni depuracion en carpetas nuevas" 'warn'
    Write-Detail "Se quita solo la primera vez que depures, o ya mismo con -Fix."
    Add-Fix -Description "quitar el Modo restringido de $($ed.Etiqueta)" `
            -Arguments @{ Ruta = $ed.Settings } `
            -Action {
                param($Ruta)
                if (-not (Set-VSCodePortableDebugSettings -SettingsPath $Ruta)) {
                    throw "su settings.json lleva comentarios; no se reescribe"
                }
            }
}

function Test-DotnetInstall {
    Write-Section ".NET SDK"

    if (-not (Test-Path $DotnetRoot)) {
        Write-Check "Instalado" "no ($DotnetRoot no existe)" 'info'
        Write-Detail "Instala con:  .\bin\setup\Setup-DotnetEnv.bat"
        return
    }

    $dirs = @(Get-ChildItem $DotnetRoot -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^dotnet-(\d+\.\d+)$' })
    if ($dirs.Count -eq 0) {
        Write-Check "Instalado" "ninguna version en $DotnetRoot" 'info'
        return
    }

    foreach ($d in $dirs) {
        $null = $d.Name -match '^dotnet-(\d+\.\d+)$'
        $canal = $Matches[1]

        if (-not (Test-Path (Join-Path $d.FullName "dotnet.exe"))) {
            Write-Check ".NET $($d.Name)" "falta dotnet.exe" 'fail'
            Write-Detail "Instalacion corrupta; reejecuta .\bin\setup\Setup-DotnetEnv.bat -Force"
            continue
        }

        # De la carpeta sdk\ y no ejecutando dotnet: es mas rapido y no depende
        # de que variables de entorno haya puestas.
        $sdks = @(Get-ChildItem -LiteralPath (Join-Path $d.FullName "sdk") -Directory -ErrorAction SilentlyContinue |
                  Where-Object { $_.Name -match '^\d+\.\d+\.\d+' })
        if ($sdks.Count -gt 0) {
            Write-Check ".NET $canal" (@($sdks | Sort-Object Name -Descending)[0].Name) 'ok'
        }
        else {
            Write-Check ".NET $canal" "hay dotnet.exe pero ningun SDK en sdk\" 'fail'
        }

        $shell = Join-Path $d.FullName "dotnet$($canal -replace '\.','')-shell.bat"
        if (-not (Test-Path $shell)) {
            Write-Check "  $(Split-Path -Leaf $shell)" "falta" 'warn'
            Write-Detail "Regeneralo con:  .\bin\setup\Setup-DotnetEnv.bat -Channel $canal -Force"
        }
    }
}

function Test-PhpInstall {
    <#
        La seccion de PHP del Doctor: version, extensiones que pide Composer, la
        CA de la empresa en el bundle, y Composer. Como Android, usa lib\Php.ps1
        (lo carga Doctor-Env); si no esta cargada, no dice nada.
    #>
    if (-not (Get-Command Get-InstalledPhp -ErrorAction SilentlyContinue)) { return }
    Write-Section "PHP"

    $phps = @(Get-InstalledPhp)
    if (-not $phps.Count) {
        Write-Check "Instalado" "no (ninguna version en $PhpRoot)" 'info'
        Write-Detail "Instalalo:  .\bin\setup\Setup-PhpEnv.bat"
        return
    }

    foreach ($p in $phps) {
        $exe = Join-Path $p.FullName 'php.exe'
        $v = (Invoke-NativeCommand -FilePath $exe -Arguments @('-r', 'echo PHP_VERSION;') -Quiet).Output.Trim()
        if (-not $v) { Write-Check $p.Name "no arranca" 'fail'; continue }
        Write-Check $p.Name "PHP $v" 'ok'

        $activas = Get-PhpInstalledExtensions -Salida ([string](Invoke-NativeCommand -FilePath $exe -Arguments @('-m') -Quiet).Output)
        $faltan = Get-PhpMissingExtensions -Activas $activas -Necesita $PhpExtensiones
        if ($faltan.Count) {
            Write-Check "  extensiones" ("faltan: " + ($faltan -join ', ')) 'warn'
            Write-Detail "Composer las necesita. Rehaz el php.ini reinstalando:  .\bin\setup\Setup-PhpEnv.bat -Force"
        }
        else { Write-Check "  extensiones" ($PhpExtensiones -join ', ') 'ok' }

        # La CA de la empresa en el bundle de PHP, solo si hay una guardada (igual
        # que en la seccion de Android: sin CA no se sabe si la red intercepta).
        if (Test-Path -LiteralPath $CorpCaFile) {
            if (Get-PhpCorpCa -PhpPath $p.FullName) { Write-Check "  CA de la empresa" "en el bundle de PHP" 'ok' }
            else {
                Write-Check "  CA de la empresa" "no esta en el bundle" 'warn'
                Write-Detail "Sin ella, Composer falla con 'SSL certificate problem'. Reejecuta:  .\bin\setup\Setup-PhpEnv.bat"
            }
        }

        $phar = Join-Path $p.FullName 'composer.phar'
        if (Test-Path -LiteralPath $phar) {
            $cv = [string](Invoke-NativeCommand -FilePath $exe -Arguments @($phar, '--version', '--no-ansi') -Quiet).Output
            $m = [regex]::Match($cv, '(?i)Composer(?:\s+version)?\s+([\d][^\s,]*)')
            Write-Check "  Composer" $(if ($m.Success) { $m.Groups[1].Value } else { 'presente' }) 'ok'
        }
        else { Write-Check "  Composer" "no esta (se baja con Setup-PhpEnv)" 'warn' }
    }
}

function Test-AndroidInstall {
    <#
        El SDK de Android del kit y su emulador. Necesita lib\Android.ps1, que
        carga Doctor-Env; sin el no dice nada (las pruebas que no lo cargan).

        La aceleracion la juzga el propio emulador (-accel-check), que es local
        y tarda un segundo. Sin el emulador instalado se dice igual si Windows
        dejaria acelerarlo, como dato: saberlo antes de bajar mas de 1 GB es lo
        que ahorra la descarga, pero no es un aviso para quien no lo quiere.
    #>
    if (-not (Get-Command Get-InstalledAndroidPackages -ErrorAction SilentlyContinue)) { return }
    Write-Section "Android"

    $hv = Get-HypervisorPlatformState
    $hvOk = ($hv.Activada -and $hv.Hipervisor)

    # Si el kit esta reutilizando un SDK externo (Android Studio), lo demas de
    # esta seccion mira ESE SDK ($AndroidSdk ya apunta a el).
    $sdkExterno = if (Get-Command Get-AndroidExternalSdk -ErrorAction SilentlyContinue) { Get-AndroidExternalSdk } else { '' }
    if ($sdkExterno) {
        Write-Check "SDK" "tu SDK ya instalado (Android Studio), no el del kit" 'ok'
        Write-Detail "$sdkExterno"
        Write-Detail "Para volver al del kit:  .\bin\setup\Setup-AndroidEnv.bat -SinSdkExterno"
    }

    if (-not (Test-Path -LiteralPath $AndroidSdk)) {
        Write-Check "Instalado" "no ($AndroidSdk no existe)" 'info'
        Write-Detail "Instala con:  .\bin\setup\Setup-AndroidEnv.bat   (con el emulador: -Emulador)"
        Write-Check "Emulador posible" $(if ($hvOk) { "si: la plataforma del hipervisor esta activada" } else { "no: falta la 'Plataforma del hipervisor de Windows' (pide admin)" }) 'info'
        return
    }

    $inst = @(Get-InstalledAndroidPackages -Sdk $AndroidSdk)
    $de = { param($Patron) @($inst | Where-Object { $_.Path -match $Patron }) }

    $pt = @(& $de '^platform-tools$')
    if ($pt.Count) { Write-Check "platform-tools (adb)" $pt[0].Version 'ok' }
    else {
        Write-Check "platform-tools (adb)" "falta" 'fail'
        Write-Detail "Sin adb no se instala nada en el telefono. Reinstala:  .\bin\setup\Setup-AndroidEnv.bat"
    }

    $bt = @(& $de '^build-tools;')
    if ($bt.Count) { Write-Check "build-tools" (($bt | ForEach-Object { $_.Path -replace '^build-tools;', '' } | Sort-Object) -join ', ') 'ok' }
    else { Write-Check "build-tools" "ninguna (Gradle bajara las suyas)" 'warn' }

    $pl = @(& $de '^platforms;')
    if ($pl.Count) { Write-Check "Plataformas" (($pl | ForEach-Object { $_.Path -replace '^platforms;', '' } | Sort-Object) -join ', ') 'ok' }
    else {
        Write-Check "Plataformas" "ninguna" 'fail'
        Write-Detail "Sin plataforma no se compila. Instala la del compileSdk:  .\bin\setup\Setup-AndroidEnv.bat -Plataforma 34"
    }

    # Sin esto Gradle se niega a compilar con "licences not accepted".
    if (Test-Path -LiteralPath (Join-Path $AndroidSdk 'licenses\android-sdk-license')) { Write-Check "Licencia del SDK" "aceptada" 'ok' }
    else {
        Write-Check "Licencia del SDK" "sin aceptar" 'fail'
        Write-Detail "Gradle no compila sin ella. Reejecuta:  .\bin\setup\Setup-AndroidEnv.bat"
    }

    # Cualquier JDK del kit sirve segun el AGP del proyecto: el 8 para los de
    # antes de 2020, un 17+ para los de ahora. Solo es un fallo no tener
    # ninguno. Antes avisaba si no habia un 17+, y en un equipo con solo el 8
    # -el de un proyecto antiguo- era un susto en falso.
    $jdk = Get-KitJdkForAndroid
    $jdkLineas = @(Get-KitJdkLines)
    if ($jdkLineas.Count -eq 0) {
        Write-Check "JDK para Gradle" "no hay ningun JDK del kit" 'warn'
        Write-Detail "Gradle no compila sin un JDK. La opcion 60 pone el que pida el proyecto, o:  .\bin\setup\Setup-JavaEnv.bat -JavaVersion 21"
    }
    else {
        Write-Check "JDK para Gradle" (($jdkLineas | ForEach-Object { "jdk-$_" }) -join ', ') 'ok'
        if (-not $jdk) { Write-Detail "Para un AGP 8 o mas nuevo hace falta un JDK 17+:  .\bin\setup\Setup-JavaEnv.bat -JavaVersion 21" }
    }

    # La CA de la empresa en el JDK: si la red abre el HTTPS (hay una CA
    # guardada) y un JDK no la tiene, Gradle falla con PKIX. Se dice aqui, en la
    # seccion de Android, ademas de en "Red corporativa"; la pone la opcion 60 al
    # compilar, o el Diagnostico y reparar (31). Sin CA guardada no se dice nada:
    # no se sabe si la red intercepta, y seria ruido en la mayoria de equipos.
    if ((Test-Path -LiteralPath $CorpCaFile) -and $jdkLineas.Count -gt 0) {
        $sinCa = @($jdkLineas | Where-Object { (Get-JdkTrustedAliases -JdkPath (Join-Path (Join-Path $WorkspaceRoot 'Java') "jdk-$_")) -notcontains 'criisdevkit-corp' })
        if ($sinCa.Count -eq 0) { Write-Check "CA de la empresa en el JDK" "puesta" 'ok' }
        else {
            Write-Check "CA de la empresa en el JDK" ("falta en " + (($sinCa | ForEach-Object { "jdk-$_" }) -join ', ')) 'warn'
            Write-Detail "Sin ella, Gradle falla con 'PKIX path building failed'. Se pone al compilar (opcion 60) o con el Diagnostico y reparar (ver 'Red corporativa')."
        }
    }

    # ANDROID_HOME apuntando a OTRO SDK que existe es una eleccion (el de un
    # Android Studio, por ejemplo): se dice, no se repara.
    $ah = Get-AndroidUserHome
    if ($ah -and $ah.TrimEnd('\') -eq $AndroidSdk.TrimEnd('\')) { Write-Check "ANDROID_HOME" $(if ($sdkExterno) { "tu SDK (el que reutiliza el kit)" } else { "el del kit" }) 'ok' }
    elseif ($ah -and (Test-Path -LiteralPath $ah)) {
        Write-Check "ANDROID_HOME" "otro SDK: $ah" 'info'
        Write-Detail "Gradle usara ese. Para el del kit:  .\bin\setup\Setup-AndroidEnv.bat -Force"
    }
    else {
        Write-Check "ANDROID_HOME" $(if ($ah) { "apunta a una carpeta que no existe: $ah" } else { "sin poner" }) 'warn'
        Write-Detail "Gradle no encuentra el SDK fuera de la consola del kit."
        Add-Fix -Description "poner ANDROID_HOME de usuario al SDK del kit" `
                -Arguments @{ Sdk = $AndroidSdk } `
                -Action { param($Sdk) Set-AndroidUserEnv -Sdk $Sdk -Force | Out-Null }
    }

    $shell = Join-Path $AndroidRoot 'android-shell.bat'
    if (Test-Path -LiteralPath $shell) { Write-Check "android-shell.bat" "presente" 'ok' }
    else {
        Write-Check "android-shell.bat" "falta" 'warn'
        Add-Fix -Description "regenerar Android\android-shell.bat" `
                -Arguments @{ Sdk = $AndroidSdk; Jdk = $jdk } `
                -Action { param($Sdk, $Jdk) Write-AndroidShell -Sdk $Sdk -Jdk $Jdk | Out-Null }
    }

    $emu = @(& $de '^emulator$')
    if (-not $emu.Count) {
        Write-Check "Emulador" "no instalado" 'info'
        Write-Detail $(if ($hvOk) { "Este equipo lo puede acelerar:  .\bin\setup\Setup-AndroidEnv.bat -Emulador" } else { "No arrancaria: falta la 'Plataforma del hipervisor de Windows' (pide admin)." })
        return
    }
    Write-Check "Emulador" $emu[0].Version 'ok'

    if (-not $hv.Activada) {
        Write-Check "  hipervisor" "la 'Plataforma del hipervisor de Windows' esta desactivada" 'fail'
        Write-Detail "Sin ella el emulador no arranca. Activarla pide admin: 'Caracteristicas de Windows' y reiniciar."
    }
    elseif (-not $hv.Hipervisor) {
        Write-Check "  hipervisor" "activada, pero el hipervisor no esta en marcha" 'fail'
        Write-Detail "Suele faltar reiniciar, o la virtualizacion esta apagada en la BIOS."
    }
    $acc = Test-AndroidEmulatorAccel -Sdk $AndroidSdk
    Write-Check "  aceleracion" $acc.Texto $(if ($acc.Ok) { 'ok' } else { 'fail' })

    # Con que graficos arrancaria el kit el emulador en este equipo.
    if (Get-Command Get-AndroidGpuForHost -ErrorAction SilentlyContinue) {
        $modo = Get-AndroidGpuForHost
        $comoSoftware = ($modo -eq 'swiftshader_indirect')
        Write-Check "  graficos" $(switch ($modo) {
            'host' { 'la tarjeta (host OpenGL)' }
            'angle_indirect' { 'la tarjeta (ANGLE / Direct3D 11)' }
            'swiftshader_indirect' { 'por software (sin tarjeta usable; mas lento)' }
            default { $modo }
        }) $(if ($comoSoftware) { 'info' } else { 'ok' })
        if ($comoSoftware) { Write-Detail "Para forzar la tarjeta:  .\bin\start\Start-AndroidEmulator.bat -Gpu host" }
    }

    $avds = @(Get-AndroidAvds)
    if (-not $avds.Count) {
        Write-Check "  telefonos virtuales" "ninguno" 'warn'
        Write-Detail "Crea uno:  .\bin\setup\Setup-AndroidEnv.bat -Emulador"
    }
    foreach ($a in $avds) {
        # Un telefono cuya imagen ya no esta no arranca, y el emulador lo dice
        # con un error que no menciona la imagen. El kit escribe "clave=valor",
        # pero el emulador reescribe el archivo al arrancar como "clave = valor".
        $cfg = Join-Path $AndroidAvdHome "$a.avd\config.ini"
        $img = $null
        if (Test-Path -LiteralPath $cfg) {
            $m = [regex]::Match([IO.File]::ReadAllText($cfg), '(?m)^\s*image\.sysdir\.1\s*=\s*(.+?)\s*$')
            if ($m.Success) { $img = $m.Groups[1].Value }
        }
        if ($img -and (Test-Path -LiteralPath (Join-Path $AndroidSdk $img))) { Write-Check "  $a" ($img.TrimEnd('\') -replace '^system-images\\', '') 'ok' }
        else {
            Write-Check "  $a" "falta su imagen ($img)" 'fail'
            Write-Detail "Reinstalala:  .\bin\setup\Setup-AndroidEnv.bat -Emulador -Api $(if ($a -match 'api(\d+)') { $Matches[1] } else { '34' })"
        }
    }
}

function Test-VSCodeInstall {
    Write-Section "VS Code (portable)"

    if (-not (Test-Path $VSCodeRoot)) {
        Write-Check "Instalado" "no ($VSCodeRoot no existe)" 'info'
        Write-Detail "Instala con:  .\bin\setup\Setup-VSCodeEnv.bat"
        return
    }

    $dirs = @(Get-ChildItem $VSCodeRoot -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^vscode-(\d+\.\d+)$' })
    if ($dirs.Count -eq 0) {
        Write-Check "Instalado" "ninguna version en $VSCodeRoot" 'info'
        return
    }

    foreach ($d in $dirs) {
        $null = $d.Name -match '^vscode-(\d+\.\d+)$'
        $linea = $Matches[1]
        $exe = Join-Path $d.FullName "Code.exe"

        if (-not (Test-Path $exe)) {
            Write-Check "VS Code $($d.Name)" "falta Code.exe" 'fail'
            Write-Detail "Instalacion corrupta; reejecuta .\bin\setup\Setup-VSCodeEnv.bat -Force"
            continue
        }

        $v = (Get-Item -LiteralPath $exe).VersionInfo.ProductVersion
        Write-Check "VS Code $linea" $v 'ok'

        # Sin data\ deja de ser portable EN SILENCIO: escribiria los ajustes y
        # las extensiones en el perfil, mezclandose con los de otro VS Code que
        # hubiera instalado. Es el fallo mas facil de no notar aqui.
        $data = Join-Path $d.FullName "data"
        if (-not (Test-Path -LiteralPath $data)) {
            Write-Check "  modo portable" "NO activo: falta data\" 'fail'
            Write-Detail "Escribira en tu perfil en vez de en su carpeta."
            Add-Fix -Description "activar el modo portable (crear data\)" `
                    -Arguments @{ Path = $d.FullName } `
                    -Action {
                        param($Path)
                        New-Item -ItemType Directory -Path (Join-Path $Path "data") -Force | Out-Null
                    }
        }
        else {
            $ext = @(Get-ChildItem -LiteralPath (Join-Path $data "extensions") -Directory -ErrorAction SilentlyContinue)
            Write-Check "  modo portable" "activo ($($ext.Count) extension(es) en data\)" 'ok'
        }

        $shell = Join-Path $d.FullName "code$($linea -replace '\.','')-shell.bat"
        if (-not (Test-Path $shell)) {
            Write-Check "  $(Split-Path -Leaf $shell)" "falta" 'warn'
            Write-Detail "Regeneralo con:  .\bin\setup\Setup-VSCodeEnv.bat -Force -KeepData"
        }
    }
}

function Test-InstalledSignatures {
    <#
        Comprueba la firma de lo que hay INSTALADO, no de lo que se descarga.

        Son dos preguntas distintas y hasta ahora solo se respondia la primera:
        el kit verifica la firma al descargar, pero nada comprobaba que lo que
        esta en disco siga siendo aquello. Un binario reemplazado despues de
        instalar -por malware, o por un "empujon" de IT- pasaba desapercibido.

        No cubre los nueve y no se disimula: Maven y Gradle se lanzan con un
        .cmd y un .bat, y Authenticode no aplica a un script por lotes.
    #>
    Write-Section "Firma de lo instalado"

    $mirados = 0
    foreach ($e in (Get-RuntimeCatalog)) {
        if (-not $e.ExeFirma) { continue }

        foreach ($linea in (Get-InstalledRuntimeLines -Entrada $e)) {
            # Por Get-RuntimeInstallPath: esta copia del switch no tenia el caso
            # de Angular y componia "angular-20" en vez de "angular-v20".
            $exe = Join-Path (Get-RuntimeInstallPath -Entrada $e -Linea $linea) $e.ExeFirma
            if (-not (Test-Path -LiteralPath $exe)) { continue }

            $mirados++
            $f = Get-FileSignerInfo -FilePath $exe
            $etiqueta = "$($e.Nombre) $linea"

            if ($f.Estado -eq 'Valid') {
                # FirmanteEsperado puede ser una lista: un mismo proveedor firma
                # con nombres distintos segun la epoca. Temurin lo hace: el JDK
                # 25 sale como "Eclipse Foundation" y el 21 como "Eclipse.org
                # Foundation, Inc.". Con un solo valor, un JDK legitimo se
                # marcaba como suplantado.
                $esperados = @($e.FirmanteEsperado | Where-Object { $_ })
                $encaja = ($esperados.Count -eq 0) -or
                          @($esperados | Where-Object { $f.Firmante -like "*$_*" }).Count -gt 0

                if (-not $encaja) {
                    # Firmado, valido, pero por OTRO. Es la senal que justifica
                    # toda esta seccion.
                    Write-Check $etiqueta "firmado por $($f.Firmante), NO por $($esperados -join ' ni ')" 'fail'
                    Write-Detail "Reinstala desde la fuente oficial:  .\bin\setup\Setup-$($e.Carpeta)Env.bat -Force"
                }
                else {
                    Write-Check $etiqueta "firmado por $($f.Firmante)" 'ok'
                }
            }
            elseif ($f.Estado -eq 'NotSigned' -and (Get-InstalledRuntimeOrigin -Entrada $e -Linea $linea) -like 'python-build-standalone*') {
                # Esperado, no raro: ese proveedor no firma. Lo respalda el
                # SHA-256 comprobado al instalar.
                Write-Check $etiqueta "sin firma (python-build-standalone no firma sus binarios)" 'info'
                $sha = Get-InstalledRuntimeSha256 -Entrada $e -Linea $linea
                if ($sha) { Write-Detail "Lo respalda el SHA-256 comprobado al instalar: $sha" }
            }
            elseif ($f.Estado -eq 'NotSigned') {
                Write-Check $etiqueta "sin firma" 'warn'
                Write-Detail "El proveedor firma sus binarios; que este no lo este es raro."
            }
            elseif ($f.Firmante) {
                Write-Check $etiqueta "firmado por $($f.Firmante), en quien el equipo no confia" 'fail'
            }
            else {
                Write-Check $etiqueta "sin firma reconocible" 'warn'
            }
        }
    }

    # La Node que Angular instala para si mismo vive en Angular\ con otro nombre
    # de carpeta, asi que no la alcanza el recorrido del catalogo. Es un binario
    # firmable como cualquier otro y dejarla fuera seria un hueco: se comprueba
    # aparte.
    if (Test-Path $AngularRoot) {
        foreach ($d in (Get-ChildItem $AngularRoot -Directory -ErrorAction SilentlyContinue)) {
            if ($d.Name -notmatch '^node-v(.+)-win-(?:x64|arm64)$') { continue }
            $exe = Join-Path $d.FullName "node.exe"
            if (-not (Test-Path -LiteralPath $exe)) { continue }

            $mirados++
            $f = Get-FileSignerInfo -FilePath $exe
            $etiqueta = "Node $($Matches[1]) (de Angular)"

            if ($f.Estado -eq 'Valid' -and $f.Firmante -like '*OpenJS Foundation*') {
                Write-Check $etiqueta "firmado por $($f.Firmante)" 'ok'
            }
            elseif ($f.Estado -eq 'Valid') {
                Write-Check $etiqueta "firmado por $($f.Firmante), NO por OpenJS Foundation" 'fail'
            }
            elseif ($f.Firmante) {
                Write-Check $etiqueta "firmado por $($f.Firmante), en quien el equipo no confia" 'fail'
            }
            else {
                Write-Check $etiqueta "sin firma reconocible" 'warn'
            }
        }
    }

    # Se dice siempre, tambien cuando no aplica: callarlo daria a entender que
    # estan cubiertos.
    $sinFirma = @((Get-RuntimeCatalog | Where-Object { -not $_.ExeFirma -and $_.Clave -ne 'angular' }).Nombre)
    if ($mirados -eq 0) {
        Write-Check "Comprobables" "nada instalado que tenga binario firmable" 'info'
    }
    Write-Detail "No se comprueban: $($sinFirma -join ', ') (se lanzan con .cmd o .bat, sin Authenticode)"
    Write-Detail "De Angular se comprueba su Node; el CLI es un .cmd."
}

function Test-LockDrift {
    <#
        Compara lo instalado contra un devenv.lock.json.

        Hasta ahora el lock solo servia AL RESTAURAR. Con esto sirve tambien
        para lo contrario: saber que tu maquina se salio del carril. Es la
        pregunta que se hace uno cuando algo compila distinto que a un
        companero, y sin esto habia que ir version por version a mano.

        Si no hay lock no se dice nada: la mayoria de la gente no usa uno y no
        tiene sentido llenarle el informe de ruido.
    #>
    $ruta = if ($Lock) { $Lock } else { Join-Path (Get-Location).Path "devenv.lock.json" }
    if (-not (Test-Path -LiteralPath $ruta)) {
        if ($Lock) {
            Write-Section "Lock"
            Write-Check "devenv.lock.json" "no existe: $ruta" 'fail'
        }
        return
    }

    Write-Section "Desvio respecto al lock"
    Write-Check "Lock" $ruta 'info'

    try { $cfg = Get-Content -LiteralPath $ruta -Raw | ConvertFrom-Json }
    catch {
        Write-Check "Lectura" "no es JSON valido" 'fail'
        return
    }

    $plan = Read-DevEnvLock -Config $cfg
    foreach ($e in $plan.Errores) { Write-Check "Lock" $e 'fail' }
    if ($plan.Runtimes.Count -eq 0) { return }

    $ataduras = Get-BuildToolJavaBindings

    foreach ($r in $plan.Runtimes) {
        $lineas = @(Get-InstalledRuntimeLines -Entrada $r.Entrada)
        $linea  = if ($r.Linea) { $r.Linea } else { $r.Version }

        # El lock tambien fija a que JDK va el shell por defecto: reinstalar la
        # herramienta sin -JavaVersion lo devolvia al mas alto en silencio.
        if ($r.Java) {
            $hoy = if ($ataduras.Contains($r.Clave)) { $ataduras[$r.Clave] } else { $null }
            if ($hoy -ne $r.Java) {
                Write-Check "$($r.Nombre) -> JDK" "$(if ($hoy) { $hoy } else { 'ninguno del kit' })  (lock: $($r.Java))" 'warn'
                Write-Detail "Vuelve a atarlo con:  .\$($r.Entrada.Script -replace '\.ps1$', '.bat') -JavaVersion $($r.Java)"
            }
        }

        if ($lineas -notcontains $linea) {
            Write-Check $r.Nombre "el lock pide $($r.Version) y no esta instalado" 'fail'
            Write-Detail "Instalalo con:  .\bin\env\Restore-Env.bat"
            continue
        }

        $instalada = Get-InstalledRuntimeVersion -Entrada $r.Entrada -Linea $linea
        if (-not $instalada) {
            Write-Check $r.Nombre "instalado, pero no se pudo leer su version" 'warn'
            continue
        }

        if (-not $r.Exacta) {
            Write-Check $r.Nombre "$instalada  (el lock no anoto version exacta)" 'info'
        }
        elseif ($instalada -eq $r.Exacta) {
            Write-Check $r.Nombre "$instalada  = lock" 'ok'
        }
        elseif (-not $r.Entrada.Fijable) {
            # El lock lo anoto, pero su Setup no admite fijarlo: el desvio era
            # previsible y no es culpa de nadie.
            Write-Check $r.Nombre "$instalada  (lock: $($r.Exacta))" 'warn'
            Write-Detail "Su Setup no admite fijar la version exacta, solo la linea."
        }
        else {
            Write-Check $r.Nombre "$instalada  DISTINTO del lock ($($r.Exacta))" 'fail'
            Write-Detail "Para volver a lo que dice el lock:  .\bin\env\Restore-Env.bat"
        }
    }
}

function Test-PortableApps {
    Write-Section "Install-NoAdmin"

    # Sin estas dos, el fallback portable de NSIS e Inno no puede funcionar.
    # Find-KitTool mira el PATH y ademas Apps\tools, que es donde deja las suyas
    # Install-NoAdmin. Antes solo se miraba el PATH, asi que aunque el kit ya las
    # hubiera descargado, Doctor seguia avisando de que faltaban.
    $sevenZip = Find-KitTool -FileName '7z.exe'
    if ($sevenZip) {
        Write-Check "7z.exe (NSIS)" $sevenZip 'ok'
    }
    else {
        # Ya no es un aviso: Install-NoAdmin la descarga sola cuando la necesita.
        Write-Check "7z.exe (NSIS)" "no esta; se descargara al hacer falta" 'info'
    }

    # Se acepta cualquiera de los dos. innounp era el historico; innoextract es
    # el equivalente moderno y el que el kit sabe descargar.
    $inno = Find-KitTool -FileName 'innounp.exe'
    $innoTipo = 'innounp.exe'
    if (-not $inno) {
        $inno = Find-KitTool -FileName 'innoextract.exe'
        $innoTipo = 'innoextract.exe'
    }
    if ($inno) {
        Write-Check "$innoTipo (Inno)" $inno 'ok'
    }
    else {
        Write-Check "Extractor Inno Setup" "no esta; se descargara al hacer falta" 'info'
    }

    if (Test-Path $AppsRoot) {
        $apps = @(Get-ChildItem $AppsRoot -Directory -ErrorAction SilentlyContinue)
        Write-Check "Apps portables" "$($apps.Count) en $AppsRoot" 'info'
        foreach ($a in $apps) { Write-Detail $a.Name }
    }
    else {
        Write-Check "Apps portables" "ninguna todavia" 'info'
    }
}

function Test-VCRuntimes {
    Write-Section "Runtimes de Visual C++"

    # Lo que cuenta es si Windows las ENCUENTRA, no si hay una entrada en
    # "Programas instalados": en este mismo equipo de desarrollo estaban las
    # de 2012 en el sistema sin que ningun registro lo dijera, porque las dejo
    # alli otro programa. Y se mira por arquitectura, porque un programa de 32
    # bits busca en SysWOW64 y uno de 64 en System32.
    foreach ($v in (Get-VCRuntimeCatalog)) {
        $dlls = @($v.Basicas)

        foreach ($arch in @('x86', 'x64')) {
            $sistema = Get-SystemDllFolder -Arch $arch
            if (-not $sistema) { continue }

            $etiqueta = "$($v.Nombre) $arch"
            $faltan = @($dlls | Where-Object { -not (Test-Path -LiteralPath (Join-Path $sistema $_)) })
            if ($faltan.Count -eq 0) {
                Write-Check $etiqueta "en el sistema ($sistema)" 'ok'
            }
            elseif ($faltan.Count -lt $dlls.Count) {
                # A medias: el redistribuible las instala todas, asi que esto lo
                # dejo otro programa copiando solo las suyas. En este equipo de
                # desarrollo pasa: msvcr110 y msvcp110 si, mfc110 no. No es un
                # aviso porque solo importa a quien ejecute un programa que pida
                # la que falta, pero se dice cual es y que consecuencia tiene.
                Write-Check $etiqueta "a medias: falta $($faltan -join ', ')" 'info'
                if ($faltan -contains $v.Basicas[-1]) {
                    Write-Detail "Un programa MFC de esta arquitectura no arrancara."
                }
            }
            else {
                Write-Check $etiqueta "no esta en el sistema" 'info'
            }

            $kit = Get-VCRuntimeFolder -Version $v.Version -Arch $arch
            if (Test-Path -LiteralPath (Join-Path $kit $v.Basicas[0])) {
                Write-Detail "El kit tiene una copia en $kit"
            }
        }
    }

    Write-Detail "Para un programa que lo pida, sin admin:  .\bin\kit\Install-VCRuntime.bat -App <ruta al .exe>"
}

function Test-UserPath {
    Write-Section "PATH de usuario"

    $raw = Get-RawUserPath
    $entries = @($raw -split ';' | Where-Object { $_.Trim() -ne '' })

    Write-Check "Entradas" "$($entries.Count)" 'info'

    # Longitud: por encima de ~2000 caracteres, algunas herramientas antiguas
    # y el editor grafico de variables empiezan a truncar.
    $state = if ($raw.Length -gt 2000) { 'warn' } else { 'ok' }
    Write-Check "Longitud" "$($raw.Length) caracteres" $state

    $dups = @($entries | Group-Object { $_.TrimEnd('\').ToLowerInvariant() } |
        Where-Object { $_.Count -gt 1 })
    if ($dups.Count -gt 0) {
        Write-Check "Duplicados" "$($dups.Count)" 'warn'
        foreach ($d in $dups) { Write-Detail "$($d.Name)  (x$($d.Count))" }

        Add-Fix -Description "quitar $($dups.Count) entrada(s) duplicada(s) del PATH" -Action {
            $cur = Get-RawUserPath
            $seen = @{}
            $kept = @()
            foreach ($e in (Split-UserPath -Value $cur)) {
                $k = $e.TrimEnd('\').ToLowerInvariant()
                if (-not $seen.ContainsKey($k)) { $seen[$k] = $true; $kept += $e }
            }
            Save-UserPath -Previous $cur -Updated ($kept -join ';') | Out-Null
        }
    }
    else {
        Write-Check "Duplicados" "ninguno" 'ok'
    }

    # Entradas que apuntan a carpetas borradas: rastro de instalaciones viejas.
    $broken = @($entries | Where-Object {
        $expanded = [Environment]::ExpandEnvironmentVariables($_)
        -not (Test-Path -LiteralPath $expanded)
    })
    if ($broken.Count -gt 0) {
        Write-Check "Rutas inexistentes" "$($broken.Count)" 'warn'

        # Solo se ofrecen para borrar las que cuelgan de las carpetas del kit.
        # Una ruta muerta ajena puede ser una unidad de red o un USB desconectado
        # ahora mismo: borrarla seria destruir algo que el usuario si quiere.
        # OJO al anadir un runtime nuevo: si su carpeta raiz no esta en esta lista,
        # Doctor no reconocera sus rutas muertas como propias y las dejara para
        # siempre marcadas como "ajena". Paso con Node\ al anadirlo.
        $roots = @($AngularRoot, $PythonRoot, $JavaRoot, $NodeRoot, $GitRoot,
                   $MavenRoot, $GradleRoot, $DotnetRoot, $VSCodeRoot | ForEach-Object {
            [Environment]::ExpandEnvironmentVariables($_).TrimEnd('\')
        })

        $delKit = @()
        foreach ($b in $broken) {
            $exp = [Environment]::ExpandEnvironmentVariables($b).TrimEnd('\')
            $esDelKit = [bool](@($roots | Where-Object {
                $exp -ieq $_ -or $exp.StartsWith($_ + '\', [StringComparison]::OrdinalIgnoreCase)
            }).Count)

            if ($esDelKit) { $delKit += $b; Write-Detail "$b   (del kit)" }
            else           { Write-Detail "$b   (ajena: no se toca)" }
        }

        if ($delKit.Count -gt 0) {
            Add-Fix -Description "quitar $($delKit.Count) ruta(s) muerta(s) del kit en el PATH" `
                    -Arguments @{ Targets = $delKit } -Action {
                param($Targets)
                Remove-UserPathEntry -Path $Targets | Out-Null
            }
        }
    }
    else {
        Write-Check "Rutas inexistentes" "ninguna" 'ok'
    }

    # Las copias del PATH, el registro y la cache se ensenan ahora en "Lo que el
    # kit guarda en este equipo" (Test-KitDatosLocales), con lo que ocupan.
}

# Por debajo de esto no se ofrece liberar: volver a bajarlo cuesta mas que lo
# que se gana (la cache de descargas ya se limita sola a 3 GB).
$KitLiberarDesde = 1GB

function Test-KitDatosLocales {
    <#
        Cuanto ocupa el kit en %LOCALAPPDATA%\CriisDevKit y en que (los
        telefonos virtuales pueden ser varios GB), separando lo que se vuelve a
        bajar de lo que es del usuario. Con -Fix, y si pasa de $KitLiberarDesde,
        vacia solo lo regenerable (Clear-KitDatosRegenerables).
    #>
    param([string]$Base = $KitDatosDir)
    Write-Section "Lo que el kit guarda en este equipo"
    $filas = @(Get-KitDatosLocales -Base $Base)
    if (-not $filas.Count) { Write-Check "Carpeta" 'nada todavia en %LOCALAPPDATA%\CriisDevKit' 'ok'; return }

    $total = [long](($filas | ForEach-Object { $_.Bytes }) | Measure-Object -Sum).Sum
    Write-Check "Ocupa" "$(Format-KitTamano $total) en %LOCALAPPDATA%\CriisDevKit" 'info'
    foreach ($f in @($filas | Sort-Object Bytes -Descending)) {
        Write-Detail ("{0,8}  {1}: {2}" -f (Format-KitTamano $f.Bytes), $f.Que, $f.Nota)
    }

    # El registro se menciona aqui y no al arrancar cada comando: Doctor es el
    # punto de entrada documentado cuando algo falla, asi que es donde el usuario
    # va a mirar. Anadir una linea a cada ejecucion seria ruido.
    $logs = @(Get-ChildItem -LiteralPath (Join-Path $Base 'logs') -Filter *.log -ErrorAction SilentlyContinue)
    if ($logs.Count -gt 0) {
        Write-Check "Registro de ejecuciones" "$($logs.Count) en %LOCALAPPDATA%\CriisDevKit\logs" 'info'
        # Puede haber logs de ejecuciones ANTERIORES y no de esta: con
        # CRIISDEVKIT_NOLOG la variable no existe. Sin esta comprobacion,
        # Split-Path recibia $null y Doctor escupia un error de PowerShell.
        if ($env:CRIISDEVKIT_LOGFILE) {
            Write-Detail "El de esta ejecucion: $(Split-Path -Leaf $env:CRIISDEVKIT_LOGFILE)"
        }
        Write-Detail "Adjunta el mas reciente si tienes que abrir un ticket a IT."
    }

    $libre = [long](($filas | Where-Object { $_.Regenerable } | ForEach-Object { $_.Bytes }) | Measure-Object -Sum).Sum
    if ($libre -le 0) { return }
    if ($libre -lt $KitLiberarDesde) {
        Write-Check "Se puede liberar" "$(Format-KitTamano $libre): poco, no merece la pena" 'info'
        return
    }
    Write-Check "Se puede liberar" "$(Format-KitTamano $libre) sin perder nada (lo que se vuelve a bajar)" 'info'
    Write-Detail "Ni los telefonos, ni la clave de firma, ni informes, registro o copias: eso es tuyo."
    Add-Fix -Description "liberar $(Format-KitTamano $libre): vaciar la cache de descargas y lo demas que se vuelve a bajar" `
            -Arguments @{ Base = $Base } `
            -Action { param($Base) $b = Clear-KitDatosRegenerables -Base $Base; Write-Log "Liberados $(Format-KitTamano $b)." "INFO" }
}

function Get-KitProvidedCommand {
    <#
        Busca el ejecutable dentro de lo que instalo el kit, mirando el disco y
        no el PATH. Sirve para distinguir "el kit no lo tiene" de "el kit lo
        tiene pero no lo publica en el PATH global".
    #>
    param([Parameter(Mandatory=$true)][string]$FileName)

    $found = @()

    $places = @()
    if (Test-Path $AngularRoot) {
        foreach ($d in (Get-ChildItem $AngularRoot -Directory -ErrorAction SilentlyContinue)) {
            $places += $d.FullName
            $places += (Join-Path $d.FullName "npm-global")
        }
    }
    if (Test-Path $PythonRoot) {
        foreach ($d in (Get-ChildItem $PythonRoot -Directory -ErrorAction SilentlyContinue)) {
            $places += $d.FullName
            $places += (Join-Path $d.FullName "Scripts")
        }
    }
    if (Test-Path $JavaRoot) {
        foreach ($d in (Get-ChildItem $JavaRoot -Directory -ErrorAction SilentlyContinue)) {
            $places += (Join-Path $d.FullName "bin")
        }
    }

    foreach ($p in $places) {
        if (Test-Path -LiteralPath (Join-Path $p $FileName)) {
            $normalized = $p.TrimEnd('\')
            if ($found -notcontains $normalized) { $found += $normalized }
        }
    }

    return $found
}

function Test-PathConflicts {
    <#
        Responde a "si escribo 'node' en una terminal, cual arranca?".
        Es la pregunta que mas confunde cuando conviven la instalacion del kit,
        otra que el usuario ya tenia, y varias versiones del propio kit.
    #>
    Write-Section "Que version responde"

    $entries = Get-EffectivePathEntries

    $activated = @(Get-ActivationPaths)
    if ($activated.Count -gt 0) {
        Write-Check "Use-Env" "activo ($($activated.Count) rutas antepuestas)" 'ok'
        Write-Detail "Se aplican al abrir cada terminal, por delante del PATH de maquina."
    }
    else {
        Write-Check "Use-Env" "no activado" 'info'
        Write-Detail "Solo hace falta si abajo aparece algun '[X] NO es la del kit'."
    }

    $commands = @(
        @{ File = 'node.exe';   Label = 'node' },
        @{ File = 'npm.cmd';    Label = 'npm' },
        @{ File = 'ng.cmd';     Label = 'ng' },
        @{ File = 'python.exe'; Label = 'python' },
        @{ File = 'java.exe';   Label = 'java' }
    )

    $anyKit = $false

    foreach ($c in $commands) {
        $hits    = @(Find-CommandInPath -FileName $c.File -Entries $entries)
        $kitDirs = @(Get-KitProvidedCommand -FileName $c.File)

        if ($kitDirs.Count -gt 0) { $anyKit = $true }

        if ($hits.Count -eq 0) {
            if ($kitDirs.Count -gt 0) {
                Write-Check $c.Label "solo dentro del shell del kit" 'info'
                foreach ($k in $kitDirs) { Write-Detail $k }
            }
            else {
                Write-Check $c.Label "no esta en el PATH" 'info'
            }
            continue
        }

        $winner    = $hits[0]
        $winnerIsKit = ($kitDirs | Where-Object { $_ -ieq $winner.Path }).Count -gt 0
        $kitOnPath = @($hits | Where-Object { $p = $_.Path; ($kitDirs | Where-Object { $_ -ieq $p }).Count -gt 0 })

        $exeGanador = Join-Path $winner.Path $c.File
        $version = Get-NpmScriptVersion -Exe $exeGanador
        if (-not $version) { $version = Invoke-VersionProbe -Exe $exeGanador }
        $shown = if ($version) { $version } else { "(no responde)" }

        # Caso critico: el kit tiene su copia en el PATH pero gana otra. Pasa
        # siempre que la rival este en el PATH de MAQUINA, porque ese bloque se
        # busca antes que el de usuario y el kit no puede tocarlo sin admin.
        if ($kitOnPath.Count -gt 0 -and -not $winnerIsKit) {
            Write-Check $c.Label "$shown  <- NO es la del kit" 'fail'
            Write-Detail "gana:   $($winner.Path)   [PATH de $($winner.Scope)]"
            foreach ($k in $kitOnPath) {
                Write-Detail "tapada: $($k.Path)   [PATH de $($k.Scope)]"
            }
            if ($winner.Scope -eq 'maquina') {
                Write-Detail "El PATH de maquina se busca ANTES que el de usuario, y el kit"
                Write-Detail "no puede modificarlo sin admin."

                # Esto es EXACTAMENTE lo que resuelve Use-Env: no reordena el
                # PATH -no se puede- sino que antepone las rutas del kit al
                # abrir cada terminal, despues de que Windows lo componga.
                # Hasta ahora Doctor detectaba el caso y se limitaba a
                # contarlo; ofrecerlo cierra el bucle.
                foreach ($k in $kitOnPath) {
                    $rt = Resolve-RuntimeFromPath -Path $k.Path
                    if (-not $rt) { continue }
                    if ($script:UseEnvOfrecido -contains $rt.Runtime) { continue }
                    $script:UseEnvOfrecido += $rt.Runtime

                    Write-Detail "Se puede resolver activandolo:  .\bin\env\Use-Env.bat -Runtime $($rt.Runtime) -Version $($rt.Version)"
                    $script:HayFixUseEnv = $true
                    Add-Fix -Description "activar $($rt.Nombre) $($rt.Version) con Use-Env (toca tu perfil de PowerShell y el AutoRun de cmd)" `
                            -TocaPerfil `
                            -Arguments @{ Runtime = $rt.Runtime; Version = $rt.Version; Script = (Resolve-KitScript -Nombre 'Use-Env.ps1') } `
                            -Action {
                                param($Runtime, $Version, $Script)
                                & $Script -Runtime $Runtime -Version $Version -Force
                            }
                }
            }
            continue
        }

        # El kit lo trae instalado pero deliberadamente no lo publica en el PATH
        # global (es el caso de ng: cada version vive en su npm-global). Sin este
        # aviso, el usuario cree estar usando la del kit y no lo esta.
        if ($kitDirs.Count -gt 0 -and $kitOnPath.Count -eq 0 -and -not $winnerIsKit) {
            Write-Check $c.Label "$shown  <- no es la del kit" 'warn'
            Write-Detail "gana:      $($winner.Path)   [PATH de $($winner.Scope)]"
            foreach ($k in $kitDirs) { Write-Detail "el kit trae: $k  (solo dentro de su shell)" }
            continue
        }

        if ($hits.Count -eq 1) {
            Write-Check $c.Label $shown 'ok'
            Write-Detail "$($winner.Path)   [PATH de $($winner.Scope)]"
            continue
        }

        Write-Check $c.Label "$shown  ($($hits.Count) copias en el PATH)" 'warn'
        Write-Detail "gana:   $($winner.Path)   [PATH de $($winner.Scope)]"
        foreach ($h in ($hits | Select-Object -Skip 1)) {
            Write-Detail "tapada: $($h.Path)   [PATH de $($h.Scope)]"
        }
    }

    if ($anyKit) {
        Write-Host ""
        Write-Detail "Los shells del kit (shell-vN.bat, pyXYZ-shell.bat) fijan su propio"
        Write-Detail "PATH, asi que dentro de ellos siempre manda su version."
    }
}

function Test-KitIntegrity {
    Write-Section "Kit"

    Write-Check "Version del kit" $KitVersion 'info'
    Write-Check "Raiz del kit" $DevKitRoot 'info'
    Write-Check "Workspace" $WorkspaceRoot 'info'

    # Los .bat son la interfaz publica: si falta uno, el kit esta roto para el
    # usuario aunque los .ps1 esten todos.
    $expected = @(
        "lib\Common.ps1",
        "lib\Log.ps1",
        "lib\Proxy.ps1",
        "lib\Download.ps1",
        "lib\Semver.ps1",
        "lib\Shells.ps1",
        "lib\Tools.ps1",
        "lib\Installers.ps1",
        "lib\VCRuntime.ps1",
        "lib\Doctor.ps1",
        "lib\Runtimes.ps1",
        "lib\CorpNet.ps1",
        "lib\VSCode.ps1",
        "lib\Catalog.ps1",
        "lib\UserPath.ps1",
        "scripts\setup\Setup-AngularEnv.ps1",
        "scripts\setup\Setup-PythonEnv.ps1",
        "scripts\start\Start-AngularEnv.ps1",
        "scripts\start\Start-PythonEnv.ps1",
        "scripts\kit\Install-NoAdmin.ps1",
        "scripts\kit\Doctor-Env.ps1",
        "scripts\env\Uninstall-Env.ps1",
        "scripts\env\Use-Env.ps1",
        "scripts\env\Export-Env.ps1",
        "scripts\env\Import-Env.ps1",
        "bin\env\Export-Env.bat",
        "bin\env\Import-Env.bat",
        "scripts\setup\Setup-JavaEnv.ps1",
        "scripts\start\Start-JavaEnv.ps1",
        "bin\setup\Setup-JavaEnv.bat",
        "bin\start\Start-JavaEnv.bat",
        "bin\env\Use-Env.bat",
        "bin\setup\Setup-AngularEnv.bat",
        "bin\setup\Setup-PythonEnv.bat",
        "bin\start\Start-AngularEnv.bat",
        "bin\start\Start-PythonEnv.bat",
        "bin\kit\Install-NoAdmin.bat",
        "scripts\kit\Install-VCRuntime.ps1",
        "bin\kit\Install-VCRuntime.bat",
        "scripts\kit\Doctor-App.ps1",
        "bin\kit\Doctor-App.bat",
        "lib\Project.ps1",
        "scripts\env\Setup-Project.ps1",
        "bin\env\Setup-Project.bat",
        "lib\KitUpdate.ps1",
        "scripts\kit\Update-Kit.ps1",
        "bin\kit\Update-Kit.bat",
        # Los dos cargadores; sus partes (lib\android\, lib\php\) las comprueban
        # ellos al cargarse, y sin una no arrancaria ni el propio Doctor.
        "lib\Android.ps1",
        "lib\Php.ps1",
        "scripts\setup\Setup-AndroidEnv.ps1",
        "bin\setup\Setup-AndroidEnv.bat",
        "scripts\start\Start-AndroidEmulator.ps1",
        "bin\start\Start-AndroidEmulator.bat",
        "scripts\start\Start-AndroidApp.ps1",
        "bin\start\Start-AndroidApp.bat",
        "scripts\start\Start-AndroidLog.ps1",
        "bin\start\Start-AndroidLog.bat",
        "scripts\start\Start-AndroidCapture.ps1",
        "bin\start\Start-AndroidCapture.bat",
        "scripts\start\Start-AndroidApkInfo.ps1",
        "bin\start\Start-AndroidApkInfo.bat",
        "scripts\start\Start-AndroidPhones.ps1",
        "bin\start\Start-AndroidPhones.bat",
        "scripts\start\Clear-AndroidGradle.ps1",
        "bin\start\Clear-AndroidGradle.bat",
        "bin\kit\Doctor-Env.bat",
        "scripts\kit\Find-Lock.ps1",
        "bin\kit\Find-Lock.bat",
        "bin\env\Uninstall-Env.bat",
        "bin\kit\Run-Tests.bat",
        "scripts\kit\Run-Tests.ps1",
        "bin\setup\Setup-NodeEnv.bat",
        "bin\start\Start-NodeEnv.bat",
        "scripts\setup\Setup-NodeEnv.ps1",
        "scripts\start\Start-NodeEnv.ps1",
        "bin\setup\Setup-PhpEnv.bat",
        "bin\start\Start-PhpEnv.bat",
        "scripts\setup\Setup-PhpEnv.ps1",
        "scripts\start\Start-PhpEnv.ps1",
        "bin\env\Update-Env.bat",
        "scripts\env\Update-Env.ps1",
        "bin\setup\Setup-GitEnv.bat",
        "bin\start\Start-GitEnv.bat",
        "scripts\setup\Setup-GitEnv.ps1",
        "scripts\start\Start-GitEnv.ps1",
        "sources.json.ejemplo",
        "Empezar.bat",
        "scripts\kit\Empezar.ps1",
        "bin\env\Use-VSCodeJava.bat",
        "scripts\env\Use-VSCodeJava.ps1",
        "bin\env\Use-CorpCert.bat",
        "scripts\env\Use-CorpCert.ps1",
        "bin\setup\Setup-MavenEnv.bat",
        "bin\start\Start-MavenEnv.bat",
        "scripts\setup\Setup-MavenEnv.ps1",
        "scripts\start\Start-MavenEnv.ps1",
        "bin\setup\Setup-GradleEnv.bat",
        "bin\start\Start-GradleEnv.bat",
        "scripts\setup\Setup-GradleEnv.ps1",
        "scripts\start\Start-GradleEnv.ps1",
        "bin\setup\Setup-DotnetEnv.bat",
        "bin\start\Start-DotnetEnv.bat",
        "scripts\setup\Setup-DotnetEnv.ps1",
        "scripts\start\Start-DotnetEnv.ps1",
        "bin\setup\Setup-VSCodeEnv.bat",
        "bin\start\Start-VSCodeEnv.bat",
        "scripts\setup\Setup-VSCodeEnv.ps1",
        "scripts\start\Start-VSCodeEnv.ps1",
        "bin\env\Restore-Env.bat",
        "scripts\env\Restore-Env.ps1",
        "devenv.json.ejemplo",
        "Menu.bat",
        "scripts\kit\Menu.ps1",
        "tests\Shells.Tests.ps1",
        "tests\UserPath.Tests.ps1",
        "tests\InstallNoAdmin.Tests.ps1"
    )

    $missing = @()
    foreach ($rel in $expected) {
        if (-not (Test-Path -LiteralPath (Join-Path $DevKitRoot $rel))) { $missing += $rel }
    }

    if ($missing.Count -eq 0) {
        Write-Check "Archivos del kit" "completos ($($expected.Count))" 'ok'
    }
    else {
        Write-Check "Archivos del kit" "faltan $($missing.Count)" 'fail'
        foreach ($m in $missing) { Write-Detail $m }
    }
}


# --------------------------------------------------------------------------
# Informe
# --------------------------------------------------------------------------

function Protect-DoctorReport {
    <#
        Oculta los datos personales de un informe para poder adjuntarlo a un
        ticket sin filtrar quien eres ni el nombre de tu equipo: cambia el
        usuario, el nombre del equipo y las rutas que los contienen por
        marcadores.

        -Reemplazos es una lista {De, A}; se aplican de la cadena mas larga a la
        mas corta (asi "C:\Users\ana\proyecto" se cambia antes que "ana" suelto)
        y sin distinguir mayusculas. El reemplazo es literal (se escapa el $, que
        en el operador -replace indica un grupo).
    #>
    param(
        [AllowEmptyString()][string]$Texto,
        [AllowEmptyCollection()][object[]]$Reemplazos = @()
    )
    $t = "$Texto"
    foreach ($r in @($Reemplazos | Where-Object { $_ -and $_.De } | Sort-Object { $_.De.Length } -Descending)) {
        $t = $t -replace [regex]::Escape($r.De), ($r.A -replace '\$', '$$$$')
    }
    return $t
}

function Get-DoctorReportReemplazos {
    <# Los pares para anonimizar el informe (usuario, equipo y sus rutas). #>
    return @(
        [PSCustomObject]@{ De = "$env:USERPROFILE"; A = '%USERPROFILE%' }
        [PSCustomObject]@{ De = "$WorkspaceRoot";   A = '%KIT%' }
        [PSCustomObject]@{ De = "$env:USERNAME";    A = '<usuario>' }
        [PSCustomObject]@{ De = "$env:COMPUTERNAME"; A = '<equipo>' }
    )
}

function Save-DoctorReport {
    <#
        Vuelca el diagnostico a un markdown listo para adjuntar a un ticket.

        Se escribe ANTES de las reparaciones a proposito: el informe debe
        retratar el problema tal como estaba, no como quedo despues de -Fix. Si
        alguien lo manda a IT tras reparar, lo util es lo que fallaba.

        El informe sale ANONIMIZADO (Protect-DoctorReport): ni el usuario, ni el
        nombre del equipo, ni las rutas que los llevan aparecen tal cual. El JSON
        (Save-DoctorJson), que es para una maquina y se queda en el equipo,
        conserva los valores de verdad.

        Sin -Destino va a -Carpeta (la de los informes), donde se quedan los
        $KitInformesGuardar ultimos.
    #>
    param([string]$Destino, [string]$Carpeta = $KitInformesDir)

    $enCarpeta = [string]::IsNullOrWhiteSpace($Destino)
    if ($enCarpeta) {
        if (-not (Test-Path -LiteralPath $Carpeta)) {
            New-Item -ItemType Directory -Path $Carpeta -Force | Out-Null
        }
        $Destino = Join-Path $Carpeta ("doctor-{0}.md" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    }
    else {
        $padre = Split-Path -Parent $Destino
        if ($padre -and -not (Test-Path -LiteralPath $padre)) {
            New-Item -ItemType Directory -Path $padre -Force | Out-Null
        }
    }

    $resumen = if ($script:Problems -eq 0 -and $script:Warnings -eq 0) { "Todo correcto." }
               elseif ($script:Problems -eq 0) { "$($script:Warnings) aviso(s), ningun problema grave." }
               else { "$($script:Problems) problema(s) y $($script:Warnings) aviso(s)." }

    $cabecera = @(
        "# Diagnostico del entorno de desarrollo",
        "",
        "| | |",
        "|---|---|",
        "| Generado | $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') |",
        "| Version del kit | $KitVersion |",
        "| Equipo | $env:COMPUTERNAME |",
        "| Usuario | $env:USERNAME |",
        "| Windows | $([Environment]::OSVersion.Version) |",
        "| PowerShell | $($PSVersionTable.PSVersion) |",
        "| Resultado | **$resumen** |",
        "",
        # El backtick es el escape de PowerShell: para que salga literal en el
        # markdown hay que duplicarlo.
        "> Este informe se puede adjuntar tal cual a un ticket: el usuario, el",
        "> nombre del equipo y las rutas que los contienen salen ocultos",
        "> (``<usuario>``, ``<equipo>``, ``%USERPROFILE%``, ``%KIT%``), y si hay un",
        "> proxy configurado su contrasena aparece enmascarada como ``***``.",
        ""
    )

    $pie = @(
        "",
        "---",
        "",
        "## Resumen",
        "",
        "**$resumen**",
        ""
    )
    if ($script:Fixes.Count -gt 0) {
        $pie += "Reparable automaticamente con ``.\bin\kit\Doctor-Env.bat -Fix``:"
        $pie += ""
        foreach ($f in $script:Fixes) { $pie += "- $($f.Description)" }
        $pie += ""
    }
    if ($env:CRIISDEVKIT_LOGFILE) {
        $pie += "Registro de esta ejecucion: ``$(Split-Path -Leaf $env:CRIISDEVKIT_LOGFILE)``"
        $pie += ""
    }

    # Anonimizar TODO el informe de una vez (cabecera, cuerpo y pie): asi tambien
    # se ocultan el usuario y el equipo de la propia cabecera, no solo de las
    # rutas del cuerpo.
    $contenido = Protect-DoctorReport -Texto (($cabecera + $script:ReportLines + $pie) -join "`r`n") -Reemplazos (Get-DoctorReportReemplazos)

    try {
        Set-Content -LiteralPath $Destino -Value $contenido -Encoding UTF8
        if ($enCarpeta) { [void](Remove-KitArchivosViejos -Carpeta $Carpeta -Patron '^doctor-\d{8}-\d{6}\.md$' -Dejar $KitInformesGuardar) }
        return $Destino
    }
    catch {
        Write-Log "No se pudo escribir el informe: $($_.Exception.Message)" "ERROR"
        return $null
    }
}

function Save-DoctorJson {
    <#
        El mismo diagnostico, para que lo lea una maquina.

        Se escribe SIN BOM, al contrario que el resto de JSON del kit. Los otros
        se los lee el propio kit, y ConvertFrom-Json se traga el BOM sin
        rechistar; este lo va a abrir jq, Python o lo que use el pipeline de
        turno, y ahi tres bytes invisibles al principio son un error de sintaxis
        que no dice de que va.

        Lleva version_formato por lo mismo que el manifiesto de Export-Env: si
        algun dia cambia la forma, quien lo consuma puede enterarse en vez de
        romperse por sorpresa.

        Sin -Destino va a -Carpeta (la de los informes), donde se quedan los
        $KitInformesGuardar ultimos.
    #>
    param([string]$Destino, [string]$Carpeta = $KitInformesDir)

    $enCarpeta = [string]::IsNullOrWhiteSpace($Destino)
    if ($enCarpeta) {
        if (-not (Test-Path -LiteralPath $Carpeta)) {
            New-Item -ItemType Directory -Path $Carpeta -Force | Out-Null
        }
        $Destino = Join-Path $Carpeta ("doctor-{0}.json" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    }
    else {
        $padre = Split-Path -Parent $Destino
        if ($padre -and -not (Test-Path -LiteralPath $padre)) {
            New-Item -ItemType Directory -Path $padre -Force | Out-Null
        }
    }

    $datos = [PSCustomObject]@{
        version_formato = 1
        generado        = (Get-Date -Format 'yyyy-MM-ddTHH:mm:ss')
        kit             = [PSCustomObject]@{
            version   = $KitVersion
            raiz      = $DevKitRoot
            workspace = $WorkspaceRoot
        }
        maquina         = [PSCustomObject]@{
            equipo     = $env:COMPUTERNAME
            usuario    = $env:USERNAME
            windows    = [string][Environment]::OSVersion.Version
            powershell = [string]$PSVersionTable.PSVersion
        }
        resumen         = [PSCustomObject]@{
            problemas = $script:Problems
            avisos    = $script:Warnings
        }
        secciones       = $script:JsonSections
        # Lo mismo que Doctor ofrece reparar con -Fix, para que un pipeline
        # pueda decir no solo que esta mal, sino que tiene arreglo solo.
        reparaciones    = @($script:Fixes | ForEach-Object { $_.Description })
    }

    # Depth 6: raiz > secciones > comprobaciones > detalles son cuatro, y el
    # valor por defecto de ConvertTo-Json es 2, que dejaria las comprobaciones
    # convertidas en la cadena "System.Object[]".
    $texto = $datos | ConvertTo-Json -Depth 6
    [IO.File]::WriteAllText($Destino, $texto, (New-Object System.Text.UTF8Encoding($false)))
    if ($enCarpeta) { [void](Remove-KitArchivosViejos -Carpeta $Carpeta -Patron '^doctor-\d{8}-\d{6}\.json$' -Dejar $KitInformesGuardar) }

    return $Destino
}
