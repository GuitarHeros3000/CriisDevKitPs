#Requires -Version 5.1
<#
    Android: depurar la app en VS Code (opcion 61): su classpath y el workspace.

    Parte de lib\Android.ps1, que es quien la carga (ver alli el orden).
#>

# La tarea que Get-AndroidClasspath le anade a Gradle solo para esa ejecucion
# (con -I, un script de inicio: el proyecto no se toca). En Groovy, que es lo
# que lee cualquier Gradle. Las clases del plugin de Android no se ven por su
# nombre desde un script de inicio: se cogen del cargador del propio plugin.
# __VARIANTE__ se cambia por la que se depura (debug, o devDebug con sabores).
$AndroidClasspathScript = @'
// CriisDevKit: lo que usa el plugin de Android para compilar la variante que se
// depura, para que VS Code entienda el proyecto. Se pasa con -I: no toca el proyecto.
allprojects {
    afterEvaluate { p ->
        def android = p.extensions.findByName('android')
        if (android == null || !android.hasProperty('applicationVariants')) return
        p.tasks.create('criisdevkitClasspath') {
            doLast {
                def v = android.applicationVariants.find { it.name == '__VARIANTE__' }
                if (v == null) { println "KIT-ERROR no hay variante __VARIANTE__ (hay: ${android.applicationVariants.collect { it.name }.sort().join(', ')})"; return }
                def jc = v.hasProperty('javaCompileProvider') ? v.javaCompileProvider.get() : v.javaCompile
                android.bootClasspath.each { println "KIT-JAR ${it}" }
                jc.classpath.files.each { println "KIT-JAR ${it}" }
                def kind = Enum.valueOf(v.class.classLoader.loadClass('com.android.build.gradle.api.SourceKind'), 'JAVA')
                v.getSourceFolders(kind).each { println "KIT-SRC ${it.dir}" }
                try { def apt = jc.options.annotationProcessorGeneratedSourcesDirectory; if (apt != null) println "KIT-SRC ${apt}" } catch (e) { }
                try { println "KIT-JAVA ${android.compileOptions.sourceCompatibility}" } catch (e) { }
            }
        }
    }
}
'@

function ConvertFrom-AndroidClasspath {
    <#
        Las lineas KIT- que escribe la tarea de $AndroidClasspathScript:
        Fuentes, Jars, Java (la version del codigo) y Error. Solo lo que existe:
        una carpeta generada que el proyecto no usa (la de aidl, por ejemplo) no
        se enlaza, y una repetida tampoco.
    #>
    param([AllowEmptyCollection()][string[]]$Lineas = @())

    $fuentes = New-Object System.Collections.Generic.List[string]
    $jars = New-Object System.Collections.Generic.List[string]
    $java = $null; $error_ = $null
    foreach ($l in $Lineas) {
        if ($l -match '^KIT-SRC (.+)$') {
            $x = $Matches[1].Trim()
            if ((Test-Path -LiteralPath $x -PathType Container) -and -not $fuentes.Contains($x)) { $fuentes.Add($x) }
        }
        elseif ($l -match '^KIT-JAR (.+)$') {
            $x = $Matches[1].Trim()
            if ((Test-Path -LiteralPath $x) -and -not $jars.Contains($x)) { $jars.Add($x) }
        }
        elseif ($l -match '^KIT-JAVA (.+)$') { $java = $Matches[1].Trim() }
        elseif ($l -match '^KIT-ERROR (.+)$') { $error_ = $Matches[1].Trim() }
    }
    return [PSCustomObject]@{ Fuentes = $fuentes.ToArray(); Jars = $jars.ToArray(); Java = $java; Error = $error_ }
}

function Get-AndroidClasspath {
    <#
        Lo que usa el plugin de Android para compilar la variante que se depura
        (-Variante: debug, o devDebug con sabores): las carpetas de codigo (las
        del proyecto y las que genera la compilacion: R, BuildConfig, las de los
        procesadores de anotaciones como ButterKnife) y los jar (android.jar y
        las librerias, ya sacadas de sus .aar). Es lo que le falta a VS Code: su
        extension de Java no sabe leer el plugin de Android, pero si un proyecto
        con esa lista.

        Se lo pregunta al propio Gradle con $AndroidClasspathScript. Hace falta
        haber compilado antes, que es cuando existen las carpetas generadas. Con
        el proyecto de 2019 (AGP 3.4.2): 4 carpetas y 46 jar en unos 10 s.

        Devuelve Ok, Fuentes, Jars, Java y Detalle (por que no, si no).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)][string]$Jdk,
        [string]$Modulo = 'app',
        [string]$Sdk = $AndroidSdk,
        # Va dentro del script de Gradle: solo letras, numeros y _.
        [ValidatePattern('^[A-Za-z]\w*$')][string]$Variante = 'debug'
    )

    $init = Join-Path ([IO.Path]::GetTempPath()) ("criisdevkit-clases-{0}.gradle" -f [guid]::NewGuid().ToString('N').Substring(0, 8))
    [IO.File]::WriteAllText($init, $AndroidClasspathScript.Replace('__VARIANTE__', $Variante), (New-Object System.Text.UTF8Encoding($false)))
    $tarea = if ($Modulo) { ':' + (($Modulo.Trim('\', '/')) -replace '[\\/]+', ':') + ':criisdevkitClasspath' } else { ':criisdevkitClasspath' }
    $lineas = New-Object System.Collections.Generic.List[string]
    try {
        $codigo = Invoke-AndroidGradle -Proyecto $Proyecto -Jdk $Jdk -Sdk $Sdk -Argumentos @('-q', '-I', $init, $tarea, '--console=plain') -Linea { param($l) $lineas.Add($l) }
    }
    finally { Remove-Item -LiteralPath $init -Force -ErrorAction SilentlyContinue }

    if ($null -eq $codigo) { return [PSCustomObject]@{ Ok = $false; Fuentes = @(); Jars = @(); Java = $null; Detalle = 'el proyecto no trae gradlew.bat' } }
    $r = ConvertFrom-AndroidClasspath -Lineas $lineas.ToArray()
    if ($codigo -ne 0 -or $r.Jars.Count -eq 0) {
        $motivo = if ($r.Error) { $r.Error } else { @($lineas | Where-Object { $_ -match '\S' -and $_ -notmatch '^Mapping new ns' } | Select-Object -Last 1)[0] }
        return [PSCustomObject]@{ Ok = $false; Fuentes = @(); Jars = @(); Java = $null; Detalle = "Gradle: $motivo" }
    }
    return [PSCustomObject]@{ Ok = $true; Fuentes = $r.Fuentes; Jars = $r.Jars; Java = $r.Java; Detalle = $null }
}

function Get-AndroidWorkspaceHash {
    <# Un hash corto y estable de la ruta del proyecto (sin distinguir
       mayusculas), para nombrar sus archivos en Android\vscode sin que dos
       proyectos con el mismo nombre de carpeta se pisen. #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    $sha = [Security.Cryptography.SHA1]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Proyecto.TrimEnd('\').ToLowerInvariant()))) -replace '-', '').Substring(0, 6).ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Get-AndroidBuildFingerprint {
    <#
        Una huella de los archivos que deciden las librerias del proyecto
        -build.gradle(.kts), settings.gradle(.kts), gradle.properties y los
        catalogos *.versions.toml-: su ruta, su tamano y su fecha. Si cambia,
        las librerias pueden haber cambiado y hay que recalcular la lista para
        VS Code. No mira dentro de build\ ni de .gradle\, que son resultados.
    #>
    param([Parameter(Mandatory=$true)][string]$Proyecto)
    $nombres = @('build.gradle', 'build.gradle.kts', 'settings.gradle', 'settings.gradle.kts', 'gradle.properties')
    $archivos = @(Get-ChildItem -LiteralPath $Proyecto -Recurse -File -ErrorAction SilentlyContinue |
        Where-Object { ($_.Name -in $nombres -or $_.Name -like '*.versions.toml') -and $_.FullName -notmatch '\\(build|\.gradle)\\' })
    return (@($archivos | Sort-Object FullName | ForEach-Object {
        "$($_.FullName.Substring($Proyecto.Length))|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)" }) -join "`n")
}

function Get-AndroidClasspathCached {
    <#
        Como Get-AndroidClasspath, pero guardando el resultado para no volver a
        preguntarle a Gradle (unos 6 s) en cada depuracion. Se recalcula solo
        cuando cambian los archivos que deciden las librerias (su huella) o
        cuando alguno de los jar o carpetas que guardo ya no existe (p. ej. tras
        limpiar la cache de Gradle).

        La cache es un .json junto al espacio de trabajo, en Android\vscode.
        Devuelve lo mismo que Get-AndroidClasspath y, ademas, DeCache ($true si
        no hizo falta recalcular). Lleva la variante: otro sabor tiene otras
        carpetas de codigo (src\dev), y cambiar de sabor la recalcula. Una de
        antes, sin variante, era de la debug.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [Parameter(Mandatory=$true)][string]$Jdk,
        [string]$Modulo = 'app',
        [string]$Sdk = $AndroidSdk,
        [string]$Cache,
        [string]$Variante = 'debug'
    )

    $Proyecto = $Proyecto.TrimEnd('\')
    if (-not $Cache) {
        $Cache = Join-Path (Join-Path $AndroidRoot 'vscode') ("{0}-{1}.classpath.json" -f (Split-Path -Leaf $Proyecto), (Get-AndroidWorkspaceHash -Proyecto $Proyecto))
    }
    $huella = Get-AndroidBuildFingerprint -Proyecto $Proyecto

    if (Test-Path -LiteralPath $Cache) {
        try {
            $g = Get-Content -LiteralPath $Cache -Raw | ConvertFrom-Json
            $existenJars = @(@($g.Jars) | Where-Object { -not (Test-Path -LiteralPath $_) }).Count -eq 0
            $existenFuentes = @(@($g.Fuentes) | Where-Object { -not (Test-Path -LiteralPath $_) }).Count -eq 0
            $suVariante = if ($g.Variante) { $g.Variante } else { 'debug' }
            if ($g.Huella -eq $huella -and $suVariante -ceq $Variante -and $existenJars -and $existenFuentes) {
                return [PSCustomObject]@{ Ok = $true; Fuentes = @($g.Fuentes); Jars = @($g.Jars); Java = $g.Java; Detalle = $null; DeCache = $true }
            }
        }
        catch { }
    }

    $r = Get-AndroidClasspath -Proyecto $Proyecto -Jdk $Jdk -Modulo $Modulo -Sdk $Sdk -Variante $Variante
    if ($r.Ok) {
        New-Item -ItemType Directory -Path (Split-Path -Parent $Cache) -Force | Out-Null
        $guardar = [ordered]@{ Huella = $huella; Variante = $Variante; Fuentes = @($r.Fuentes); Jars = @($r.Jars); Java = $r.Java }
        [IO.File]::WriteAllText($Cache, ($guardar | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    }
    return [PSCustomObject]@{ Ok = $r.Ok; Fuentes = $r.Fuentes; Jars = $r.Jars; Java = $r.Java; Detalle = $r.Detalle; DeCache = $false }
}


$AndroidDepurarNombre = 'Android: depurar la app (kit)'

function Write-AndroidVsCodeWorkspace {
    <#
        Lo que hace falta para abrir el proyecto en VS Code entendido y listo
        para depurar, sin escribir nada dentro del proyecto. En -Destino
        (Android\vscode, que se va con -Quitar):

          <carpeta>-<hash>\          un proyecto "sombra" de Eclipse: .project
                                     y .classpath que enlazan -Fuentes y
                                     declaran -Jars
          <carpeta>.code-workspace   lo que se abre en VS Code: la carpeta del
                                     proyecto, la sombra, los ajustes y la
                                     configuracion para depurar

        Por que asi. La extension de Java de VS Code importa los proyectos por
        Gradle y no entiende el plugin de Android: sin clases de Android, sin
        autocompletar y con rojo en lo que compila bien. Pasarle la lista con
        java.project.referencedLibraries no sirve: con build.gradle en la
        carpeta no crea su proyecto "invisible", y trata cada archivo como
        suelto (probado: "non-project file"). Un proyecto de Eclipse si lo
        importa, aunque este fuera de la carpeta, y reconoce los archivos del
        proyecto por el enlace. Comprobado con la extension de Java 1.58 y el
        proyecto de 2019: 0 errores, autocompleta Toast, R.id (sus 227 ids) y
        la libreria de soporte, y encuentra AppCompatActivity.

        El .code-workspace se rehace cada vez: no editarlo a mano. Si ya hay
        uno con ese nombre de otro proyecto, este lleva el hash en el nombre.

        Devuelve Archivo, Sombra, Fuentes y Jars (cuantos).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Proyecto,
        [string]$Modulo = 'app',
        [Parameter(Mandatory=$true)][string]$Jdk,
        [int]$Puerto = 5005,
        [string[]]$Fuentes = @(),
        [string[]]$Jars = @(),
        [string]$Java,
        [string]$Destino = (Join-Path $AndroidRoot 'vscode')
    )

    $Proyecto = $Proyecto.TrimEnd('\')
    $nombre = Split-Path -Leaf $Proyecto
    $hash = Get-AndroidWorkspaceHash -Proyecto $Proyecto
    $sombra = Join-Path $Destino "$nombre-$hash"
    $archivo = Join-Path $Destino "$nombre.code-workspace"
    if (Test-Path -LiteralPath $archivo) {
        $de = $null
        try { $de = [string]@((Get-Content -LiteralPath $archivo -Raw | ConvertFrom-Json).folders)[0].path } catch { }
        if (-not $de -or ($de -replace '/', '\').TrimEnd('\') -ne $Proyecto) { $archivo = Join-Path $Destino "$nombre-$hash.code-workspace" }
    }
    $proyectoEclipse = "$nombre (kit)"
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $xml = { param($s) [Security.SecurityElement]::Escape(($s -replace '\\', '/')) }

    # Cada carpeta de codigo, enlazada con un nombre que diga cual es.
    $enlaces = @(); $src = @(); $usados = @{}
    foreach ($f in $Fuentes) {
        $rel = if ($f.StartsWith($Proyecto + '\', [StringComparison]::OrdinalIgnoreCase)) { $f.Substring($Proyecto.Length + 1) } else { Split-Path -Leaf $f }
        $n = $rel -replace '[\\/:\s]+', '_'; $base = $n; $i = 2
        while ($usados.ContainsKey($n)) { $n = "${base}_$i"; $i++ }
        $usados[$n] = $true
        $enlaces += "    <link><name>$(& $xml $n)</name><type>2</type><location>$(& $xml $f)</location></link>"
        $src += "  <classpathentry kind=`"src`" path=`"$(& $xml $n)`"/>"
    }
    $libs = @($Jars | ForEach-Object { "  <classpathentry kind=`"lib`" path=`"$(& $xml $_)`"/>" })

    # La version de Java del codigo, como la dice Gradle: 1.8, 11, 17...
    $nivel = '1.8'
    if ($Java -match '^1\.(\d)$') { $nivel = "1.$($Matches[1])" }
    elseif ($Java -match '^(\d+)$') { $nivel = if ([int]$Matches[1] -le 8) { "1.$($Matches[1])" } else { $Matches[1] } }

    New-Item -ItemType Directory -Path (Join-Path $sombra '.settings') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $sombra '.project'), (@(
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<projectDescription>'
        "  <name>$(& $xml $proyectoEclipse)</name>"
        "  <comment>Lo genera CriisDevKit (Start-AndroidApp -Depurar) para que VS Code entienda $(& $xml $Proyecto). Se rehace cada vez.</comment>"
        '  <projects></projects>'
        '  <buildSpec><buildCommand><name>org.eclipse.jdt.core.javabuilder</name><arguments></arguments></buildCommand></buildSpec>'
        '  <natures><nature>org.eclipse.jdt.core.javanature</nature></natures>'
        '  <linkedResources>'
    ) + $enlaces + @('  </linkedResources>', '</projectDescription>', '') -join "`r`n"), $utf8)
    [IO.File]::WriteAllText((Join-Path $sombra '.classpath'), (@(
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<classpath>'
    ) + $src + @('  <classpathentry kind="con" path="org.eclipse.jdt.launching.JRE_CONTAINER"/>') + $libs +
        @('  <classpathentry kind="output" path="bin"/>', '</classpath>', '') -join "`r`n"), $utf8)
    [IO.File]::WriteAllText((Join-Path $sombra '.settings\org.eclipse.jdt.core.prefs'), (@(
        'eclipse.preferences.version=1'
        "org.eclipse.jdt.core.compiler.codegen.targetPlatform=$nivel"
        "org.eclipse.jdt.core.compiler.compliance=$nivel"
        "org.eclipse.jdt.core.compiler.source=$nivel"
        ''
    ) -join "`r`n"), $utf8)

    $fuentesDepurar = if ($Modulo) { "`${workspaceFolder:$nombre}/$($Modulo -replace '\\', '/')/src/main/java" } else { "`${workspaceFolder:$nombre}/src/main/java" }
    $ws = [ordered]@{
        folders  = @(
            [ordered]@{ path = ($Proyecto -replace '\\', '/'); name = $nombre },
            [ordered]@{ path = ($sombra -replace '\\', '/'); name = 'clases para VS Code (kit)' }
        )
        settings = [ordered]@{
            # Sin importar por Gradle: es lo que no entiende el plugin de
            # Android. "Gradle for Java" sigue funcionando para sus tareas.
            'java.import.gradle.enabled'      = $false
            'java.import.maven.enabled'       = $false
            'java.gradle.buildServer.enabled' = 'off'
            'java.import.gradle.java.home'    = ($Jdk -replace '\\', '/')
        }
        launch   = [ordered]@{
            version        = '0.2.0'
            configurations = @([ordered]@{
                type = 'java'; name = $AndroidDepurarNombre; request = 'attach'
                hostName = 'localhost'; port = $Puerto; projectName = $proyectoEclipse
                sourcePaths = @($fuentesDepurar)
            })
        }
    }
    New-Item -ItemType Directory -Path $Destino -Force | Out-Null
    [IO.File]::WriteAllText($archivo, ($ws | ConvertTo-Json -Depth 8), $utf8)
    return [PSCustomObject]@{ Archivo = $archivo; Sombra = $sombra; Fuentes = @($Fuentes).Count; Jars = @($Jars).Count }
}

function Open-AndroidVsCodeWorkspace {
    <#
        Abre el espacio de trabajo en el VS Code elegido para depurar: el MISMO en
        el que se dejaron las extensiones (Get-VSCodeObjetivo, que prefiere el del
        equipo y solo usa el portable del kit si no hay otro). Antes se abria el
        primer code.cmd del PATH, que no tenia por que ser ese.

        Si ya estaba abierto, VS Code solo trae esa ventana al frente. El portable
        del kit va con su carpeta data\ (modo portable), asi que no se mezcla con
        una instancia del VS Code del equipo que este abierta.

        Devuelve la etiqueta del editor ("VS Code del equipo"...) para decirla, o
        $null si no hay ninguno.
    #>
    param([Parameter(Mandatory=$true)][string]$Archivo, $Editor)

    $obj = if ($Editor) { $Editor } else { Get-VSCodeObjetivo }
    if (-not $obj -or -not $obj.Cli) { return $null }
    Start-Process -FilePath $obj.Cli -ArgumentList "`"$Archivo`"" -WindowStyle Hidden | Out-Null
    return $obj.Etiqueta
}
