#Requires -Version 5.1
<#
.SYNOPSIS
    Uninstall-Env.ps1 - Retira una version instalada por el kit y limpia el PATH.
.DESCRIPTION
    Cierra el ciclo de vida: hasta ahora el kit sabia instalar pero no desinstalar,
    y borrar la carpeta a mano dejaba entradas muertas en el PATH del usuario.

    Solo toca lo que el propio kit creo: las carpetas bajo Angular\ o Python\ y
    las entradas de PATH que apuntan ahi dentro. Nunca toca el PATH de maquina,
    ni instalaciones que el usuario tuviera por su cuenta.

    Siempre pide confirmacion y siempre deja una copia del PATH previo.
.PARAMETER Runtime
    Cualquiera del catalogo, o VCRuntime (las DLL de Visual C++ que guarda el
    kit) o Apps (lo que Install-NoAdmin dejo en modo portable). O Php, MariaDB
    (los programas; tus bases se quedan) o Android (el SDK y los telefonos
    virtuales): esos se quitan con su propio Setup (-Quitar), que pregunta.
.PARAMETER Version
    Version a retirar (ej: 20 para Angular, 3.12 para Python, 2012 para
    VCRuntime). Con Apps, el nombre de la carpeta de la app.
.PARAMETER Node
    Solo Angular: retira ademas una version concreta de Node (ej: 24.19.0).
.PARAMETER All
    Retira TODO lo que el kit instalo de ese runtime, incluidas todas las Node.
.PARAMETER Everything
    Retira TODO lo que el kit instalo, de TODOS los runtimes, y tambien PHP,
    MariaDB (los programas) y el SDK de Android. Sustituye a tener que ejecutar
    el comando una vez por cada uno. Al final ensena lo que el kit
    guarda en %LOCALAPPDATA%\CriisDevKit y pregunta si se borra (por defecto,
    no): lo demas por un lado y los telefonos virtuales por otro. La clave de
    firma de pruebas y las copias del PATH se quedan siempre.
.PARAMETER WhatIf
    Muestra lo que haria sin tocar nada.
.PARAMETER Force
    No pide confirmacion.
.EXAMPLE
    .\Uninstall-Env.ps1 -Runtime Python -Version 3.12
.EXAMPLE
    .\Uninstall-Env.ps1 -Runtime Angular -Version 20 -WhatIf
.EXAMPLE
    .\Uninstall-Env.ps1 -Everything -WhatIf
#>

param(
    [ValidateSet('Angular', 'Python', 'Java', 'Node', 'Git', 'Maven', 'Gradle', 'Dotnet', 'VSCode', 'VCRuntime', 'Apps', 'Php', 'MariaDB', 'Android')]
    [string]$Runtime,

    [string]$Version,

    [string]$Node,

    [switch]$All,

    [switch]$Everything,

    [switch]$WhatIf,

    [switch]$Force
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
# Donde viven PHP, MariaDB y Android ($PhpRoot, $MariaDbRoot, $AndroidRoot): solo
# las bases de sus librerias, no las librerias enteras.
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\php\Base.ps1")
. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\android\Base.ps1")

# -Runtime deja de ser obligatorio para que quepa -Everything, asi que se
# comprueba a mano: sin uno de los dos no hay nada que hacer.
if (-not $Everything -and [string]::IsNullOrWhiteSpace($Runtime)) {
    Write-Log "Falta -Runtime." "ERROR"
    Write-Log "  Un runtime concreto:  .\bin\env\Uninstall-Env.bat -Runtime Python -All" "WARN"
    Write-Log "  O todos de una vez :  .\bin\env\Uninstall-Env.bat -Everything" "WARN"
    exit 1
}
if ($Everything -and -not [string]::IsNullOrWhiteSpace($Runtime)) {
    Write-Log "-Everything ya cubre todos los runtimes: sobra -Runtime." "ERROR"
    exit 1
}

$RuntimeRoot = if ($Everything) { $WorkspaceRoot } else { Join-Path $WorkspaceRoot $Runtime }

function Get-ItemsDe {
    <#
        Devuelve las carpetas que el kit creo para UN runtime, con su tipo.
        Se identifican por el patron de nombre que usan los scripts de setup:
        cualquier otra carpeta que el usuario haya puesto ahi se ignora.
    #>
    param([string]$Runtime)

    $RuntimeRoot = Join-Path $WorkspaceRoot $Runtime
    if (-not (Test-Path $RuntimeRoot)) { return @() }

    # VCRuntime\ y Apps\ no siguen el patron de los runtimes: sus piezas las
    # dice Get-KitExtraItems, el mismo que usan Export y Verify.
    if ($KitExtraFolders -contains $Runtime) {
        return @(Get-KitExtraItems -Carpeta $Runtime | ForEach-Object {
            [PSCustomObject]@{ Kind = $Runtime; Version = $_.Item; Path = $_.Ruta; Name = $_.Item }
        })
    }

    $items = @()
    foreach ($dir in (Get-ChildItem $RuntimeRoot -Directory -ErrorAction SilentlyContinue)) {
        if ($Runtime -eq 'Angular') {
            if ($dir.Name -match '^angular-v(\d+)$') {
                $items += [PSCustomObject]@{ Kind = 'Angular'; Version = $Matches[1]; Path = $dir.FullName; Name = $dir.Name }
            }
            elseif ($dir.Name -match '^node-v(.+)-win-(?:x64|arm64)$') {
                $items += [PSCustomObject]@{ Kind = 'Node'; Version = $Matches[1]; Path = $dir.FullName; Name = $dir.Name }
            }
            elseif ($dir.Name -eq 'npm-cache') {
                $items += [PSCustomObject]@{ Kind = 'Cache'; Version = ''; Path = $dir.FullName; Name = $dir.Name }
            }
        }
        elseif ($Runtime -eq 'Python') {
            if ($dir.Name -match '^python-(\d+\.\d+)$') {
                $items += [PSCustomObject]@{ Kind = 'Python'; Version = $Matches[1]; Path = $dir.FullName; Name = $dir.Name }
            }
        }
        elseif ($Runtime -eq 'Node') {
            # Solo la Node SUELTA, la de Node\ y con nombre node-<mayor>. La que
            # vive dentro de Angular\ se llama node-vX.Y.Z-win-<arch> y la gestiona
            # -Runtime Angular: son instalaciones independientes.
            if ($dir.Name -match '^node-(\d+)$') {
                $items += [PSCustomObject]@{ Kind = 'Node'; Version = $Matches[1]; Path = $dir.FullName; Name = $dir.Name }
            }
        }
        elseif ($Runtime -in @('Git', 'Maven', 'Gradle', 'Dotnet', 'VSCode')) {
            # Todos siguen el mismo patron: <nombre en minuscula>-<linea>.
            if ($dir.Name -match ('^' + $Runtime.ToLowerInvariant() + '-(\d+\.\d+)$')) {
                $items += [PSCustomObject]@{ Kind = $Runtime; Version = $Matches[1]; Path = $dir.FullName; Name = $dir.Name }
            }
        }
        else {
            if ($dir.Name -match '^jdk-(\d+)$') {
                $items += [PSCustomObject]@{ Kind = 'Java'; Version = $Matches[1]; Path = $dir.FullName; Name = $dir.Name }
            }
        }
    }
    return $items
}

function Get-KitComponentes {
    <#
        Lo que el kit instala fuera del catalogo y sabe quitar con su propio
        Setup (-Quitar): PHP, MariaDB y el SDK de Android. Cada uno sabe lo suyo
        (parar MariaDB, ANDROID_HOME y el adb del emulador, las rutas del PATH),
        y aqui no se repite. Sus datos no: los telefonos virtuales y las bases de
        MariaDB son tuyos, y desinstalar todo los pregunta aparte, al final (por
        eso Android va con -DejarTelefonos). La 38 decia "Vacio = TODO" y estos
        tres se quedaban.

        Instalado: si su carpeta esta. Todo: los argumentos de desinstalar todo,
        en una tabla (@('-Quitar') pasado con @ llegaria como texto, no como
        parametro: comprobado).
    #>
    return @(
        [PSCustomObject]@{ Nombre = 'Php';     Que = 'PHP y Composer'; Carpeta = $PhpRoot;     Script = 'Setup-PhpEnv.ps1';     Todo = @{ Quitar = $true; Force = $true } }
        [PSCustomObject]@{ Nombre = 'MariaDB'; Que = 'MariaDB (los programas; tus bases se preguntan aparte)'; Carpeta = $MariaDbRoot; Script = 'Setup-MariaDB.ps1'; Todo = @{ Quitar = $true; Force = $true } }
        [PSCustomObject]@{ Nombre = 'Android'; Que = 'el SDK de Android (los telefonos se preguntan aparte)';  Carpeta = $AndroidRoot; Script = 'Setup-AndroidEnv.ps1'; Todo = @{ Quitar = $true; Force = $true; DejarTelefonos = $true } }
    ) | ForEach-Object { $_ | Add-Member -NotePropertyName Instalado -NotePropertyValue (Test-Path -LiteralPath $_.Carpeta) -PassThru }
}

function Remove-CarpetasMadreVacias {
    <#
        Retira las carpetas de runtime que hayan quedado sin contenido.

        Se recorren UNA A UNA y nunca $RuntimeRoot a secas: con -Everything esa
        variable es la raiz del workspace, o sea la carpeta que contiene el kit
        y los proyectos del usuario. Borrarla "por estar vacia" seria
        catastrofico, y que hoy nunca lo este es suerte, no diseno.
    #>
    $madres = if ($Everything) {
        @(@((Get-RuntimeCatalog).Carpeta) + $KitExtraFolders | ForEach-Object { Join-Path $WorkspaceRoot $_ })
    } else {
        @($RuntimeRoot)
    }

    # En VCRuntime\ hay un nivel mas (vc-2012\x86): al quitar las dos
    # arquitecturas, vc-2012 se queda vacia y tambien sobra.
    $vc = Join-Path $WorkspaceRoot 'VCRuntime'
    if ($madres -contains $vc -and (Test-Path -LiteralPath $vc)) {
        foreach ($v in (Get-ChildItem -LiteralPath $vc -Directory -Filter 'vc-*' -ErrorAction SilentlyContinue)) {
            if (@(Get-ChildItem -LiteralPath $v.FullName -Force -ErrorAction SilentlyContinue).Count -eq 0) {
                Remove-Item -LiteralPath $v.FullName -Force -ErrorAction SilentlyContinue
            }
        }
    }

    foreach ($m in $madres) {
        if (-not (Test-Path -LiteralPath $m)) { continue }
        if ((Resolve-Path -LiteralPath $m).Path.TrimEnd('\') -ieq $WorkspaceRoot.TrimEnd('\')) { continue }

        $left = @(Get-ChildItem -LiteralPath $m -Force -ErrorAction SilentlyContinue)
        if ($left.Count -eq 0) {
            Remove-Item -LiteralPath $m -Force -Recurse -ErrorAction SilentlyContinue
            Write-Log "Carpeta $(Split-Path -Leaf $m) vacia: tambien retirada" "SUCCESS"
        }
    }
}

function Get-InstalledItems {
    <#
        Lo instalado por el kit: de un runtime, o de todos con -Everything.

        Con -Everything se recorre el catalogo en vez de una lista escrita a
        mano: asi un runtime nuevo queda cubierto por el simple hecho de estar
        en el catalogo, sin tener que acordarse de tocar tambien este archivo.
    #>
    if (-not $Everything) { return @(Get-ItemsDe -Runtime $Runtime) }

    $todos = @()
    foreach ($e in (Get-RuntimeCatalog)) {
        $todos += @(Get-ItemsDe -Runtime $e.Carpeta)
    }
    foreach ($c in $KitExtraFolders) {
        $todos += @(Get-ItemsDe -Runtime $c)
    }
    # Angular guarda ademas su propia Node y la cache de npm dentro de Angular\,
    # que no son entradas del catalogo pero si las creo el kit.
    return $todos
}

function Get-FolderSize {
    param([string]$Path)
    try {
        $bytes = (Get-ChildItem -LiteralPath $Path -Recurse -File -Force -ErrorAction SilentlyContinue |
            Measure-Object -Property Length -Sum).Sum
        if (-not $bytes) { return "0 MB" }
        return "{0:N0} MB" -f ($bytes / 1MB)
    }
    catch { return "?" }
}

function Invoke-DatosLocales {
    <#
        Solo con -Everything, al final: lo que el kit guarda en
        %LOCALAPPDATA%\CriisDevKit, y unas preguntas, todas con NO por defecto:
        borrar lo demas, y luego, una por una, lo que es tuyo (las filas con
        Aparte de $KitDatosLocales: los telefonos virtuales, las bases de datos
        de MariaDB, las copias de antes del estilo). Lo tuyo nunca va en "lo
        demas": las bases de MariaDB se borraban al contestar si a "la cache, el
        registro, los informes y lo demas". Con MariaDB en marcha, de sus bases
        ni se pregunta. Se queda siempre la clave de firma y las copias del PATH
        ($KitDatosSeQuedan), y los archivos de Use-Env mientras cmd los llame.

        Con -SoloMirar (-WhatIf) o -SinPreguntar (-Force) no se borra nada:
        -Force es para no confirmar lo de siempre, y esto no se borra sin
        preguntar. Se dice que queda y como decidirlo.
    #>
    param([string]$Base = $KitDatosDir, [switch]$SoloMirar, [switch]$SinPreguntar)
    $filas = @(Get-KitDatosLocales -Base $Base)
    if (-not $filas.Count) { return }
    $useEnv = Test-KitUseEnvEnCmd -Base $Base
    $quedan = @($KitDatosSeQuedan) + $(if ($useEnv) { $KitDatosUseEnv })
    [long]$bQuedan = (@($quedan | ForEach-Object { Join-Path $Base $_ } | Where-Object { Test-Path -LiteralPath $_ } | ForEach-Object { Get-KitTamano -Ruta $_ }) | Measure-Object -Sum).Sum
    $tuyas = @($filas | Where-Object { $_.Aparte -and $_.Bytes -gt 0 })
    [long]$bTuyas = (@($tuyas | ForEach-Object { $_.Bytes }) | Measure-Object -Sum).Sum
    [long]$total = (@($filas | ForEach-Object { $_.Bytes }) | Measure-Object -Sum).Sum
    [long]$bResto = [math]::Max(0, $total - $bTuyas - $bQuedan)

    Write-Host ""
    Write-Host "Ademas, el kit guarda $(Format-KitTamano $total) en %LOCALAPPDATA%\CriisDevKit:" -ForegroundColor Yellow
    foreach ($f in @($filas | Sort-Object Bytes -Descending)) {
        Write-Host ("  {0,8}  {1}: {2}" -f (Format-KitTamano $f.Bytes), $f.Que, $f.Nota) -ForegroundColor Gray
    }
    Write-Host "  Se queda siempre: la clave de firma de pruebas y las copias del PATH." -ForegroundColor DarkGray
    if ($useEnv) { Write-Host "  Y lo de Use-Env, que cmd sigue llamando al abrirse: desactivalo con  .\bin\env\Use-Env.bat -Off" -ForegroundColor DarkGray }
    Write-Host ""

    if ($SoloMirar) { Write-Host "-WhatIf: se preguntaria si borrar esto (por defecto, no)." -ForegroundColor Cyan; return }
    if ($SinPreguntar) {
        Write-Host "Con -Force no se pregunta, y esto no se borra sin preguntar: se queda." -ForegroundColor Yellow
        Write-Host "  Para decidirlo:  .\bin\env\Uninstall-Env.bat -Everything   (sin -Force)" -ForegroundColor Gray
        return
    }

    $resto = $bResto -gt 0 -and ("$(Read-Host "Borrar la cache, el registro, los informes y lo demas ($(Format-KitTamano $bResto))? [s/N]")".Trim() -match '^(s|si)$')
    # Lo tuyo, una por una y aparte: nunca va en "lo demas".
    $aparte = @()
    foreach ($f in $tuyas) {
        if ($f.Nombre -eq 'mariadb-datos' -and @(Get-KitMariaDbEnMarcha -Datos $f.Ruta).Count) {
            Write-Host "MariaDB esta en marcha: sus bases de datos no se tocan. Parala (opcion 94, 'p') y vuelve a pasar por aqui si quieres borrarlas." -ForegroundColor Yellow
            continue
        }
        if ("$(Read-Host "Borrar tambien $($f.Aparte -f (Format-KitTamano $f.Bytes))? [s/N]")".Trim() -match '^(s|si)$') { $aparte += $f.Nombre }
    }
    if (-not $resto -and -not $aparte.Count) { Write-Host "No se ha borrado nada de %LOCALAPPDATA%\CriisDevKit." -ForegroundColor Gray; return }

    $r = Remove-KitDatosLocales -Base $Base -Resto:$resto -Aparte $aparte -UseEnvEnCmd:$useEnv
    Write-Log "Liberados $(Format-KitTamano $r.Liberados) de %LOCALAPPDATA%\CriisDevKit" "SUCCESS"
    if (@($r.NoSePudo).Count) {
        Write-Log "  No se pudo borrar (en uso): $(@($r.NoSePudo) -join ', ')" "WARN"
        if (@($r.NoSePudo) -contains 'android-avd') { Write-Log "  Cierra el telefono virtual y vuelve a pasar por aqui." "WARN" }
        if (@($r.NoSePudo) -contains 'mariadb-datos') { Write-Log "  Para MariaDB (opcion 94, 'p') y vuelve a pasar por aqui." "WARN" }
    }
    if (Test-Path -LiteralPath (Join-Path $Base 'android-keystore')) {
        Write-Host "  La clave de firma de pruebas sigue en %LOCALAPPDATA%\CriisDevKit\android-keystore: si ya no la quieres, borrala a mano." -ForegroundColor Gray
    }
}

# --------------------------------------------------------------------------

$titulo = if ($Everything) { "TODO lo instalado por el kit" } else { $Runtime }

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Uninstall-Env - $titulo" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

# PHP, MariaDB y Android, uno solo: con su propio Setup (-Quitar), que dice lo
# que quita y pregunta. -WhatIf no se le pasa (su -Quitar no lo mira): se dice aqui.
$componente = @(Get-KitComponentes | Where-Object { $_.Nombre -eq $Runtime })[0]
if ($componente) {
    if ($WhatIf) {
        if ($componente.Instalado) { Write-Host "Se quitaria $($componente.Que): $($componente.Carpeta)  ($(Get-FolderSize -Path $componente.Carpeta))" -ForegroundColor Yellow }
        else { Write-Log "No hay nada que quitar: $($componente.Carpeta) no existe." "WARN" }
        Write-Host "-WhatIf: no se ha tocado nada." -ForegroundColor Cyan
        exit 0
    }
    $global:LASTEXITCODE = 0
    & (Resolve-KitScript -Nombre $componente.Script) -Quitar -Force:$Force
    exit $LASTEXITCODE
}

if (-not (Test-Path $RuntimeRoot)) {
    Write-Log "No hay nada instalado: $RuntimeRoot no existe." "WARN"
    exit 0
}

$installed = @(Get-InstalledItems)
# Con -Everything, tambien PHP, MariaDB y el SDK de Android, si estan.
$componentes = if ($Everything) { @(Get-KitComponentes | Where-Object { $_.Instalado }) } else { @() }
if ($installed.Count -eq 0 -and $componentes.Count -eq 0) {
    Write-Log "No se encontro nada instalado por el kit en $RuntimeRoot" "WARN"
    # Aunque no quede nada que desinstalar, puede haber carpetas de runtime
    # vacias de una limpieza anterior. Se barren igual.
    if (-not $WhatIf) { Remove-CarpetasMadreVacias }
    # Y lo de %LOCALAPPDATA%, que puede seguir ahi de antes.
    if ($Everything) { Invoke-DatosLocales -SoloMirar:$WhatIf -SinPreguntar:$Force }
    exit 0
}

if (-not $Everything -and -not $All -and
    [string]::IsNullOrWhiteSpace($Version) -and [string]::IsNullOrWhiteSpace($Node)) {
    Write-Host "Instalado actualmente:" -ForegroundColor Yellow
    Write-Host ""
    foreach ($i in $installed) {
        Write-Host ("  {0,-10} {1,-12} {2,10}  {3}" -f $i.Kind, $i.Version, (Get-FolderSize -Path $i.Path), $i.Name)
    }
    Write-Host ""
    Write-Host "Indica que retirar:" -ForegroundColor Yellow
    Write-Host "  .\bin\env\Uninstall-Env.bat -Runtime $Runtime -Version <version>"
    if ($Runtime -eq 'Angular') {
        Write-Host "  .\bin\env\Uninstall-Env.bat -Runtime Angular -Node <version>"
    }
    Write-Host "  .\bin\env\Uninstall-Env.bat -Runtime $Runtime -All"
    Write-Host ""
    exit 0
}

# --- Seleccion de lo que se va a retirar ---
$targets = @()

if ($Everything -or $All) {
    $targets = $installed
}
else {
    if (-not [string]::IsNullOrWhiteSpace($Version)) {
        # En VCRuntime, "2012" son sus dos arquitecturas (vc-2012\x86 y x64).
        $match = @($installed | Where-Object {
            $_.Kind -eq $Runtime -and ($_.Version -eq $Version -or
                ($Runtime -eq 'VCRuntime' -and $_.Version -like "vc-$Version\*"))
        })
        if ($match.Count -eq 0) {
            $have = @($installed | Where-Object { $_.Kind -eq $Runtime } | ForEach-Object { $_.Version })
            Write-Log "$Runtime v$Version no esta instalado." "ERROR"
            Write-Log "  Instalado: $(if ($have.Count) { $have -join ', ' } else { '(ninguna version)' })" "WARN"
            exit 1
        }
        $targets += $match
    }

    if (-not [string]::IsNullOrWhiteSpace($Node)) {
        $match = @($installed | Where-Object { $_.Kind -eq 'Node' -and $_.Version -eq $Node.TrimStart('v') })
        if ($match.Count -eq 0) {
            $have = @($installed | Where-Object { $_.Kind -eq 'Node' } | ForEach-Object { $_.Version })
            Write-Log "Node v$Node no esta instalado." "ERROR"
            Write-Log "  Instalado: $(if ($have.Count) { $have -join ', ' } else { '(ninguna version)' })" "WARN"
            exit 1
        }
        $targets += $match
    }
}

# --- Entradas de PATH afectadas ---
$pathEntries = @(Split-UserPath -Value (Get-RawUserPath))
$affected = @()
# Las de PHP, MariaDB y Android salen en el resumen, pero las quita su Setup.
foreach ($t in @(@($targets) + @($componentes | ForEach-Object { [PSCustomObject]@{ Path = $_.Carpeta } }))) {
    $tp = $t.Path.TrimEnd('\')
    foreach ($e in $pathEntries) {
        $expanded = [Environment]::ExpandEnvironmentVariables($e).TrimEnd('\')
        if ($expanded -ieq $tp -or $expanded.StartsWith($tp + '\', [StringComparison]::OrdinalIgnoreCase)) {
            if ($affected -notcontains $e) { $affected += $e }
        }
    }
}

# --- Resumen ---
Write-Host "Se va a retirar:" -ForegroundColor Yellow
Write-Host ""
foreach ($t in $targets) {
    Write-Host ("  [carpeta] {0,-34} {1,10}" -f $t.Name, (Get-FolderSize -Path $t.Path)) -ForegroundColor White
    Write-Host ("            {0}" -f $t.Path) -ForegroundColor DarkGray
}
foreach ($c in $componentes) {
    Write-Host ("  [carpeta] {0,-34} {1,10}" -f (Split-Path -Leaf $c.Carpeta), (Get-FolderSize -Path $c.Carpeta)) -ForegroundColor White
    Write-Host ("            {0}: {1}" -f $c.Que, $c.Carpeta) -ForegroundColor DarkGray
}
if ($affected.Count -gt 0) {
    Write-Host ""
    foreach ($a in $affected) {
        Write-Host "  [PATH]    $a" -ForegroundColor White
    }
}
else {
    Write-Host ""
    Write-Host "  (ninguna entrada de PATH apunta ahi)" -ForegroundColor DarkGray
}
Write-Host ""

# Aviso aparte para lo que NO es del kit: la carpeta data\ de un VS Code
# portable son los ajustes y las extensiones del usuario. Se va con el resto y
# no hay forma de recuperarla, asi que no puede pasar desapercibido entre las
# lineas de "[carpeta]".
foreach ($t in @($targets | Where-Object { $_.Kind -eq 'VSCode' })) {
    $data = Join-Path $t.Path "data"
    if (-not (Test-Path -LiteralPath $data)) { continue }

    $ext = @(Get-ChildItem -LiteralPath (Join-Path $data "extensions") -Directory -ErrorAction SilentlyContinue)
    Write-Host "  ATENCION: se borran tambien TUS AJUSTES Y EXTENSIONES" -ForegroundColor Red
    Write-Host "            $data" -ForegroundColor Red
    if ($ext.Count -gt 0) { Write-Host "            $($ext.Count) extension(es) instalada(s)" -ForegroundColor Red }
    Write-Host "            Copia esa carpeta antes si quieres conservarla." -ForegroundColor Yellow
    Write-Host ""
}

# Lo que esto NO deshace, dicho antes de confirmar.
if (@($targets | Where-Object { $_.Kind -eq 'VCRuntime' }).Count -gt 0) {
    Write-Host "  Las DLL que Install-VCRuntime copio JUNTO A TUS PROGRAMAS no se tocan:" -ForegroundColor Yellow
    Write-Host "  esos programas siguen funcionando. Esto solo quita la copia del kit." -ForegroundColor Yellow
    Write-Host ""
}
if (@($targets | Where-Object { $_.Kind -eq 'Apps' }).Count -gt 0) {
    Write-Host "  Solo se quitan las apps PORTABLES de Apps\. Lo que Install-NoAdmin instalo" -ForegroundColor Yellow
    Write-Host "  por usuario se quita desde Configuracion > Aplicaciones, como cualquier otra." -ForegroundColor Yellow
    Write-Host ""
}

if ($WhatIf) {
    if ($Everything) { Invoke-DatosLocales -SoloMirar }
    Write-Host "-WhatIf: no se ha tocado nada." -ForegroundColor Cyan
    Write-Host ""
    exit 0
}

if (-not $Force) {
    $answer = Read-Host "Confirmas? (escribe SI)"
    if ($answer -ne 'SI') {
        Write-Host "Cancelado. No se ha tocado nada." -ForegroundColor Yellow
        exit 0
    }
    Write-Host ""
}

# --- PATH primero: si algo falla al borrar, es mejor un PATH limpio y una
#     carpeta de sobra que al reves. ---
if ($affected.Count -gt 0) {
    $removed = 0
    foreach ($t in $targets) {
        $removed += Remove-UserPathEntry -UnderFolder $t.Path
    }
    # Las de PHP, MariaDB y Android las quita su Setup, despues.
    if ($removed -gt 0) { Write-Log "Entradas de PATH retiradas: $removed" "SUCCESS" }
}

# --- Carpetas ---
$failed = @()
foreach ($t in $targets) {
    try {
        Remove-Item -LiteralPath $t.Path -Recurse -Force -Confirm:$false -ErrorAction Stop
        Write-Log "Borrado: $($t.Name)" "SUCCESS"
    }
    catch {
        Write-Log "No se pudo borrar $($t.Name): $($_.Exception.Message)" "ERROR"

        # Decir QUE lo retiene, no "cierra las ventanas". Los que mas estorban
        # aqui no tienen ventana ninguna: servidores de compilacion que quedan
        # vivos en segundo plano despues de un build. Paso de verdad con
        # VBCSCompiler, el de Roslyn, tras un 'dotnet run'.
        $culpables = @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
            $_.Path -and $_.Path.StartsWith($t.Path.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)
        })

        if ($culpables.Count -gt 0) {
            Write-Log "  Lo retienen estos procesos:" "WARN"
            foreach ($c in $culpables) {
                Write-Log "    $($c.ProcessName)  (PID $($c.Id))" "WARN"
            }
            Write-Log "  Cierralos y reintenta. Si no tienen ventana, desde el Administrador de tareas." "WARN"
        }
        else {
            Write-Log "  Cierra las ventanas o programas que lo esten usando y reintenta." "WARN"
        }
        $failed += $t.Name
    }
}

# --- JAVA_HOME: si apuntaba a lo que acabamos de borrar, se retira ---
if ($Runtime -eq 'Java') {
    $javaHome = [Environment]::GetEnvironmentVariable('JAVA_HOME', 'User')
    if ($javaHome) {
        $jh = $javaHome.TrimEnd('\')
        $apuntaBorrado = $false
        foreach ($t in $targets) {
            $tp = $t.Path.TrimEnd('\')
            if ($jh -ieq $tp -or $jh.StartsWith($tp + '\', [StringComparison]::OrdinalIgnoreCase)) {
                $apuntaBorrado = $true
            }
        }
        if ($apuntaBorrado) {
            # Dejarlo apuntando a una carpeta inexistente romperia Maven, Gradle
            # y los IDE con un error dificil de relacionar con esta desinstalacion.
            [Environment]::SetEnvironmentVariable('JAVA_HOME', $null, 'User')
            Write-Log "JAVA_HOME de usuario retirado (apuntaba a lo borrado)" "SUCCESS"
            Write-Log "  Si tenias uno de maquina, vuelve a ser el que manda." "WARN"
        }
    }

    # Los shells por JDK de Maven y Gradle apuntarian a la carpeta borrada.
    foreach ($linea in @(Sync-BuildToolShells)) { Write-Log "Shells al dia: $linea" "INFO" }

    # Y el VS Code portable tendria registrado un JDK que ya no existe.
    foreach ($linea in @(Sync-VSCodeJavaRuntimes)) { Write-Log "VS Code al dia: $linea" "INFO" }
}

# --- Si alguna carpeta madre queda vacia, tambien se retira ---
#
# Se recorren las carpetas de runtime UNA A UNA y nunca $RuntimeRoot a secas.
# Con -Everything, $RuntimeRoot es la raiz del workspace: la carpeta que
# contiene el kit y los proyectos del usuario. Borrarla "por estar vacia" seria
# catastrofico, y que hoy no lo este es suerte, no diseno.
Remove-CarpetasMadreVacias

# PHP, MariaDB y el SDK de Android, con su propio Setup (ya se confirmo arriba).
foreach ($c in $componentes) {
    Write-Host ""
    Write-Log "Quitando $($c.Que)..."
    $global:LASTEXITCODE = 0
    $a = $c.Todo
    & (Resolve-KitScript -Nombre $c.Script) @a
    if ($LASTEXITCODE -ne 0) { $failed += (Split-Path -Leaf $c.Carpeta) }
}

# Con -Everything, por ultimo, lo que el kit guarda en %LOCALAPPDATA% (preguntando).
if ($Everything) { Invoke-DatosLocales -SinPreguntar:$Force }

$left = if ($Everything) { @() } else { @(Get-ChildItem -LiteralPath $RuntimeRoot -Force -ErrorAction SilentlyContinue) }
if ($left.Count -gt 0 -and $Runtime -eq 'Angular') {
    # Cada Angular trae su propia Node, pero pueden compartirla. Al quitar solo
    # el Angular, su Node se queda: hay que decirlo, o el usuario se deja
    # gigabytes ocupados sin saberlo.
    $remaining = @(Get-InstalledItems)
    $angulars  = @($remaining | Where-Object { $_.Kind -eq 'Angular' })
    $nodes     = @($remaining | Where-Object { $_.Kind -eq 'Node' })

    if ($nodes.Count -gt 0 -and $angulars.Count -eq 0) {
        Write-Host ""
        Write-Log "Quedan versiones de Node sin ningun Angular que las use:" "WARN"
        foreach ($n in $nodes) {
            Write-Log "  Node $($n.Version)   ($(Get-FolderSize -Path $n.Path))" "WARN"
        }
        Write-Log "  Para retirarlas:  .\bin\env\Uninstall-Env.bat -Runtime Angular -All" "WARN"
    }
    elseif ($nodes.Count -gt $angulars.Count) {
        Write-Host ""
        Write-Log "Hay mas versiones de Node ($($nodes.Count)) que de Angular ($($angulars.Count))." "WARN"
        Write-Log "  Puede que alguna ya no se use:  .\bin\env\Uninstall-Env.bat -Runtime Angular" "WARN"
    }
}

Write-Host ""
if ($failed.Count -eq 0) {
    Write-Host "============================================" -ForegroundColor Cyan
    Write-Host "  DESINSTALACION COMPLETADA" -ForegroundColor Cyan
    Write-Host "============================================" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Las ventanas ya abiertas conservan el PATH viejo." -ForegroundColor Gray
    Write-Host "Comprueba el estado con:  .\bin\kit\Doctor-Env.bat" -ForegroundColor Gray
    Write-Host ""
    exit 0
}
else {
    Write-Host "Quedaron carpetas sin borrar: $($failed -join ', ')" -ForegroundColor Red
    Write-Host "El PATH si se limpio." -ForegroundColor Yellow
    Write-Host ""
    exit 1
}
