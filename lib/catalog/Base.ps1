#Requires -Version 5.1
<#
    Catalogo: los runtimes (Get-RuntimeCatalog), las rutas de cada uno (su carpeta, la de una linea, su shell) y lo que hay instalado (version, linea, origen y SHA).

    Parte de lib\Catalog.ps1, que es quien la carga (ver alli el orden).
#>

# --------------------------------------------------------------------------
# Catalogo de runtimes
#
# Un solo sitio que sepa, para cada runtime: como se llama en un devenv.json,
# que script lo instala, con que parametro se le pasa la version, donde
# aterriza y como se llama su carpeta. Antes cada comando llevaba su propia
# lista y cada runtime nuevo obligaba a tocarlas todas.
# --------------------------------------------------------------------------


function Get-RuntimeCatalog {
    <#
        Fijable indica si el Setup de ese runtime acepta una version EXACTA o
        solo su linea. Es lo que decide hasta donde puede fijar un lockfile, y
        no es una eleccion nuestra sino una limitacion de cada script:

          python, node, git, maven, gradle   admiten X.Y.Z  -> exacto
          java, angular                      -Version es un entero: solo la mayor
          dotnet                             -Channel: solo el canal
          vscode                             no tiene parametro: siempre la ultima
    #>
    return @(
        [PSCustomObject]@{
            Clave = 'python'; Nombre = 'Python'; Script = 'Setup-PythonEnv.ps1'
            ParamVersion = 'PythonVersion'; ParamPaquetes = 'InstallPackages'
            Carpeta = 'Python'; Patron = '^python-(\d+\.\d+)$'; AdmiteForce = $true; Shell = 'py{0}-shell.bat'
            ExeFirma = 'python.exe';   FirmanteEsperado = 'Python Software Foundation'
            Bundle = $false
            Fijable = $true
        }
        [PSCustomObject]@{
            Clave = 'java'; Nombre = 'Java'; Script = 'Setup-JavaEnv.ps1'
            ParamVersion = 'JavaVersion'; ParamPaquetes = $null
            Carpeta = 'Java'; Patron = '^jdk-(\d+)$'; AdmiteForce = $true; Shell = 'java{0}-shell.bat'
            # Temurin ha firmado con dos nombres distintos segun la epoca: el
            # JDK 25 sale como "Eclipse Foundation" y el 21 como "Eclipse.org
            # Foundation, Inc.". Por eso el firmante esperado admite varias
            # formas: con una sola, un JDK legitimo se marcaba como suplantado.
            ExeFirma = 'bin\java.exe'; FirmanteEsperado = @('Eclipse Foundation', 'Eclipse.org Foundation')
            Bundle = $false
            Fijable = $true
        }
        [PSCustomObject]@{
            Clave = 'node'; Nombre = 'Node'; Script = 'Setup-NodeEnv.ps1'
            ParamVersion = 'NodeVersion'; ParamPaquetes = $null
            Carpeta = 'Node'; Patron = '^node-(\d+)$'; AdmiteForce = $true; Shell = 'node{0}-shell.bat'
            ExeFirma = 'node.exe';     FirmanteEsperado = 'OpenJS Foundation'
            Bundle = $true; Envoltorio = $true;  Sfx = $false
            Fijable = $true
        }
        [PSCustomObject]@{
            Clave = 'angular'; Nombre = 'Angular'; Script = 'Setup-AngularEnv.ps1'
            ParamVersion = 'AngularVersion'; ParamPaquetes = $null
            Carpeta = 'Angular'; Patron = '^angular-v(\d+)$'; AdmiteForce = $false; Shell = 'shell-v{0}.bat'
            ExeFirma = $null;           FirmanteEsperado = $null
            Bundle = $false
            Fijable = $true
        }
        [PSCustomObject]@{
            Clave = 'git'; Nombre = 'Git'; Script = 'Setup-GitEnv.ps1'
            ParamVersion = 'GitVersion'; ParamPaquetes = $null
            Carpeta = 'Git'; Patron = '^git-(\d+\.\d+)$'; AdmiteForce = $true; Shell = 'git{0}-shell.bat'
            ExeFirma = 'cmd\git.exe';  FirmanteEsperado = 'Johannes Schindelin'
            Bundle = $true; Envoltorio = $false; Sfx = $true
            Fijable = $true
        }
        [PSCustomObject]@{
            Clave = 'maven'; Nombre = 'Maven'; Script = 'Setup-MavenEnv.ps1'
            ParamVersion = 'MavenVersion'; ParamPaquetes = $null; ParamJava = 'JavaVersion'
            Carpeta = 'Maven'; Patron = '^maven-(\d+\.\d+)$'; AdmiteForce = $true; Shell = 'mvn{0}-shell.bat'
            ExeFirma = $null;           FirmanteEsperado = $null
            Bundle = $true; Envoltorio = $true;  Sfx = $false
            Fijable = $true
        }
        [PSCustomObject]@{
            Clave = 'gradle'; Nombre = 'Gradle'; Script = 'Setup-GradleEnv.ps1'
            ParamVersion = 'GradleVersion'; ParamPaquetes = $null; ParamJava = 'JavaVersion'
            Carpeta = 'Gradle'; Patron = '^gradle-(\d+\.\d+)$'; AdmiteForce = $true; Shell = 'gradle{0}-shell.bat'
            ExeFirma = $null;           FirmanteEsperado = $null
            Bundle = $true; Envoltorio = $true;  Sfx = $false
            Fijable = $true
        }
        [PSCustomObject]@{
            Clave = 'dotnet'; Nombre = '.NET SDK'; Script = 'Setup-DotnetEnv.ps1'
            ParamVersion = 'Channel'; ParamPaquetes = $null
            Carpeta = 'Dotnet'; Patron = '^dotnet-(\d+\.\d+)$'; AdmiteForce = $true; Shell = 'dotnet{0}-shell.bat'
            ExeFirma = 'dotnet.exe';   FirmanteEsperado = '.NET'
            Bundle = $true; Envoltorio = $false; Sfx = $false
            Fijable = $true
        }
        [PSCustomObject]@{
            Clave = 'vscode'; Nombre = 'VS Code'; Script = 'Setup-VSCodeEnv.ps1'
            ParamVersion = 'VSCodeVersion'; ParamPaquetes = $null
            Carpeta = 'VSCode'; Patron = '^vscode-(\d+\.\d+)$'; AdmiteForce = $true; Shell = 'code{0}-shell.bat'
            ExeFirma = 'Code.exe';     FirmanteEsperado = 'Microsoft Corporation'
            Bundle = $true; Envoltorio = $false; Sfx = $false
            Fijable = $true
        }
    )
}


function Get-RuntimeFolderName {
    <#
        Como se llama la carpeta de una linea: 21 -> jdk-21, 3.12 -> python-3.12.

        Este switch estaba copiado en tres sitios (aqui, en Doctor y en la
        cabeza de cada comando que compone rutas), y las copias no coincidian:
        la de Doctor no tenia el caso de Angular, asi que componia "angular-20"
        en vez de "angular-v20". No llego a fallar porque Angular no tiene
        binario firmable y esa rama nunca se ejecutaba, pero estaba puesta la
        trampa para el siguiente que la usara.
    #>
    param(
        [Parameter(Mandatory=$true)][PSCustomObject]$Entrada,
        [Parameter(Mandatory=$true)][string]$Linea
    )

    switch ($Entrada.Clave) {
        'angular' { return "angular-v$Linea" }
        'java'    { return "jdk-$Linea" }
        'node'    { return "node-$Linea" }
        default   { return "$($Entrada.Clave)-$Linea" }
    }
}

function Get-RuntimeInstallPath {
    <#
        Donde vive una linea instalada. No comprueba que exista: eso lo decide
        quien llama, que muchas veces pregunta justo para saberlo.
    #>
    param(
        [Parameter(Mandatory=$true)][PSCustomObject]$Entrada,
        [Parameter(Mandatory=$true)][string]$Linea
    )

    return (Join-Path (Join-Path $WorkspaceRoot $Entrada.Carpeta) (Get-RuntimeFolderName -Entrada $Entrada -Linea $Linea))
}

function Get-RuntimeRoot {
    <#
        La carpeta de un runtime del catalogo dentro de la de trabajo
        (Get-RuntimeRoot java -> ...\Java), sacada de su Carpeta. Estaba escrita
        a mano (Join-Path con el nombre entre comillas) en 84 sitios de 31
        archivos. Los que no son del catalogo (Php, Android, Apps, VCRuntime)
        tienen la suya en su libreria o en su comando.

        Se calcula al llamarla, con el $WorkspaceRoot de ese momento: las
        pruebas lo cambian por una carpeta temporal.
    #>
    param([Parameter(Mandatory=$true)][string]$Clave)
    return (Join-Path $WorkspaceRoot (Get-RuntimeEntrada -Clave $Clave).Carpeta)
}

function Get-RuntimeEntrada {
    <# La entrada del catalogo de una clave (java, python...). Una que no esta es un error, no un $null que siga adelante. #>
    param([Parameter(Mandatory=$true)][string]$Clave)
    $e = @(Get-RuntimeCatalog | Where-Object { $_.Clave -eq $Clave })[0]
    if (-not $e) { throw "No hay ningun runtime '$Clave' en el catalogo." }
    return $e
}

function Get-RuntimeShellPath {
    <#
        El shell de una linea instalada: su carpeta (Get-RuntimeInstallPath) y el
        nombre que le da su Write-*Shell, del Shell del catalogo con la linea sin
        puntos (3.12 -> py312-shell.bat, 22 -> shell-v22.bat). Use-Env los
        escribia a mano, los nueve, y una prueba comprueba que cada Write-*Shell
        escribe justo ese nombre.
    #>
    param(
        [Parameter(Mandatory=$true)][PSCustomObject]$Entrada,
        [Parameter(Mandatory=$true)][string]$Linea
    )
    return (Join-Path (Get-RuntimeInstallPath -Entrada $Entrada -Linea $Linea) ($Entrada.Shell -f ($Linea -replace '\.', '')))
}

function Set-RuntimeRootVariables {
    <#
        Deja en quien la llama una variable por runtime del catalogo con su
        carpeta: $JavaRoot, $PythonRoot... (su Carpeta + Root). Doctor y
        Update-Env las escribian a mano, las nueve una a una, y un runtime nuevo
        se quedaba sin la suya hasta que alguien lo echaba en falta.
    #>
    foreach ($e in Get-RuntimeCatalog) {
        Set-Variable -Name "$($e.Carpeta)Root" -Value (Get-RuntimeRoot -Clave $e.Clave) -Scope 1
    }
}

function Get-InstalledRuntimeVersion {
    <#
    .SYNOPSIS
        La version EXACTA instalada de un runtime, no la linea de su carpeta.
    .DESCRIPTION
        Cada runtime la guarda en un sitio distinto, y hasta ahora esa logica
        estaba repartida entre Doctor, Update-Env y los Start-*. Este es el sitio
        designado para averiguarlo; lo demas deberia acabar leyendo de aqui.

        Se prefiere leer un archivo a ejecutar el binario siempre que se pueda:
        es mas rapido y no depende de que haya variables de entorno puestas.
    #>
    param(
        [Parameter(Mandatory=$true)][PSCustomObject]$Entrada,
        [Parameter(Mandatory=$true)][string]$Linea
    )

    $dir = Get-RuntimeInstallPath -Entrada $Entrada -Linea $Linea
    if (-not (Test-Path -LiteralPath $dir)) { return $null }

    switch ($Entrada.Clave) {
        'python' {
            $exe = Join-Path $dir "python.exe"
            if (-not (Test-Path $exe)) { return $null }
            $run = Invoke-NativeCommand -FilePath $exe -Arguments @('-V') -Quiet
            if ($run.Output -match 'Python (\d+\.\d+\.\d+)') { return $Matches[1] }
            return $null
        }
        'java' {
            # El release exacto (jdk-25.0.4.1+1) lo deja Setup-JavaEnv en un
            # marcador, porque el numero de build no sale de java -version.
            $mk = Join-Path $dir ".criisdevkit-release"
            if (Test-Path $mk) { return (Get-Content $mk -Raw).Trim() }
            return (Get-JdkVersionAt -JavaHome $dir)
        }
        'node' {
            $exe = Join-Path $dir "node.exe"
            if (-not (Test-Path $exe)) { return $null }
            $run = Invoke-NativeCommand -FilePath $exe -Arguments @('--version') -Quiet
            if ($run.Output -match 'v?(\d+\.\d+\.\d+)') { return $Matches[1] }
            return $null
        }
        'angular' {
            $pkg = Join-Path $dir "npm-global\node_modules\@angular\cli\package.json"
            if (-not (Test-Path $pkg)) { return $null }
            try { return (Get-Content $pkg -Raw | ConvertFrom-Json).version } catch { return $null }
        }
        'git' {
            $exe = Join-Path $dir "cmd\git.exe"
            if (-not (Test-Path $exe)) { return $null }
            $run = Invoke-NativeCommand -FilePath $exe -Arguments @('--version') -Quiet
            return (ConvertFrom-GitVersionOutput -Output $run.Output)
        }
        'maven' {
            $jar = @(Get-ChildItem -Path (Join-Path $dir "lib\maven-core-*.jar") -ErrorAction SilentlyContinue)
            if ($jar.Count -gt 0 -and $jar[0].Name -match 'maven-core-([\d.]+)\.jar') { return $Matches[1] }
            return $null
        }
        'gradle' {
            $jar = @(Get-ChildItem -Path (Join-Path $dir "lib\gradle-launcher-*.jar") -ErrorAction SilentlyContinue)
            if ($jar.Count -gt 0 -and $jar[0].Name -match 'gradle-launcher-([\d.]+)\.jar') { return $Matches[1] }
            return $null
        }
        'dotnet' {
            $sdks = @(Get-ChildItem -LiteralPath (Join-Path $dir "sdk") -Directory -ErrorAction SilentlyContinue |
                      Where-Object { $_.Name -match '^\d+\.\d+\.\d+' })
            if ($sdks.Count -gt 0) { return @($sdks | Sort-Object Name -Descending)[0].Name }
            return $null
        }
        'vscode' {
            $exe = Join-Path $dir "Code.exe"
            if (-not (Test-Path $exe)) { return $null }
            $v = (Get-Item -LiteralPath $exe).VersionInfo.ProductVersion
            if ($v -match '(\d+\.\d+\.\d+)') { return $Matches[1] }
            return $v
        }
    }
    return $null
}

function Get-InstalledRuntimeSha256 {
    <#
        El SHA-256 del archivo con que se instalo, si el kit lo anoto. Hoy solo
        lo deja Setup-PythonEnv; los demas verifican el checksum al descargar
        pero no lo guardan. Devuelve $null cuando no consta, y quien llama debe
        decirlo en vez de dar a entender que hay una garantia que no hay.
    #>
    param(
        [Parameter(Mandatory=$true)][PSCustomObject]$Entrada,
        [Parameter(Mandatory=$true)][string]$Linea
    )

    if ($Entrada.Clave -ne 'python') { return $null }

    $mk = Join-Path (Get-RuntimeInstallPath -Entrada $Entrada -Linea $Linea) ".criisdevkit-sha256"
    if (Test-Path -LiteralPath $mk) { return (Get-Content $mk -Raw).Trim() }
    return $null
}

function Resolve-RuntimeFromPath {
    <#
    .SYNOPSIS
        De una ruta dentro del workspace deduce a que runtime pertenece y de que
        version. Devuelve $null si la ruta no es de ninguno.
    .DESCRIPTION
        Sirve para pasar de "esta carpeta esta tapada en el PATH" a "esto se
        arregla con Use-Env -Runtime Java -Version 25".

        El nombre de carpeta del catalogo coincide con el que espera Use-Env en
        -Runtime, asi que se devuelve tal cual.
    #>
    param([Parameter(Mandatory=$true)][AllowEmptyString()][string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
    $p = $Path.TrimEnd('\')

    foreach ($e in (Get-RuntimeCatalog)) {
        $raiz = (Join-Path $WorkspaceRoot $e.Carpeta).TrimEnd('\')
        if (-not $p.StartsWith($raiz + '\', [StringComparison]::OrdinalIgnoreCase)) { continue }

        # La primera carpeta por debajo de la raiz es la de la version.
        $carpeta = (($p.Substring($raiz.Length).TrimStart('\')) -split '\\')[0]
        if ($carpeta -match $e.Patron) {
            return [PSCustomObject]@{
                Runtime = $e.Carpeta      # es lo que espera Use-Env en -Runtime
                Nombre  = $e.Nombre
                Version = $Matches[1]
            }
        }
    }
    return $null
}

function Get-InstalledRuntimeLines {
    <#
        Devuelve que lineas hay instaladas de un runtime del catalogo, leyendo
        los nombres de carpeta. Es la base de Restore-Env -Save.
    #>
    param([Parameter(Mandatory=$true)][PSCustomObject]$Entrada)

    $raiz = Join-Path $WorkspaceRoot $Entrada.Carpeta
    if (-not (Test-Path -LiteralPath $raiz)) { return @() }

    return @(Get-ChildItem -LiteralPath $raiz -Directory -ErrorAction SilentlyContinue |
        ForEach-Object {
            if ($_.Name -match $Entrada.Patron) { $Matches[1] }
        })
}


function Get-InstalledRuntimeOrigin {
    <#
        De donde salio una instalacion, si el kit lo anoto: hoy solo Python, que
        puede ser el embeddable de python.org (instalaciones viejas) o el de
        python-build-standalone. Importa para la firma: el segundo no firma sus
        binarios, y decir "sin firma, raro" de el seria una falsa alarma.
    #>
    param(
        [Parameter(Mandatory=$true)][PSCustomObject]$Entrada,
        [Parameter(Mandatory=$true)][string]$Linea
    )
    $mk = Join-Path (Get-RuntimeInstallPath -Entrada $Entrada -Linea $Linea) ".criisdevkit-origen"
    if (Test-Path -LiteralPath $mk) { return (Get-Content -LiteralPath $mk -Raw).Trim() }
    return $null
}
