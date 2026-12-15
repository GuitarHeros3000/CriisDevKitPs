#Requires -Version 5.1
<#
    Catalogo: lo que va en el bundle para llevar el entorno a otra maquina (Export-Env e Import-Env): el archivo de cada runtime, como se pone y su shell, y VCRuntime\ y Apps\ tal cual, archivo a archivo.

    Parte de lib\Catalog.ps1, que es quien la carga (ver alli el orden).
#>

function Get-BundleArchiveInfo {
    <#
    .SYNOPSIS
        El archivo original de un runtime: URL, nombre y checksum si lo hay.
    .DESCRIPTION
        Lo usa Export-Env para meter en el bundle lo mismo que descargaria el
        Setup, de modo que en destino se instale sin red. Los setups borran el
        archivo tras extraerlo, asi que hay que volver a pedirlo.

        Angular, Python y Java NO pasan por aqui: tienen en Export-Env un
        tratamiento propio porque llevan ademas el arbol de npm-global y las
        ruedas de pip.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Clave,
        [Parameter(Mandatory=$true)][string]$Version
    )

    switch ($Clave) {
        'node' {
            $a = Get-NodeArchiveInfo -Version $Version
            return [PSCustomObject]@{
                Url = $a.Url; FileName = $a.FileName
                Sha256 = (Get-Sha256FromShasums -Uri $a.ShasumsUrl -FileName $a.FileName)
            }
        }
        'git' {
            $r = Get-GitPortableRelease -Version $Version
            if (-not $r) { return $null }
            return [PSCustomObject]@{ Url = $r.Url; FileName = $r.FileName; Sha256 = $r.Sha256 }
        }
        'maven' {
            $r = Get-MavenRelease -Version $Version
            if (-not $r) { return $null }
            return [PSCustomObject]@{ Url = $r.Url; FileName = $r.FileName; Sha512 = $r.Sha512 }
        }
        'gradle' {
            $r = Get-GradleRelease -Version $Version
            if (-not $r) { return $null }
            return [PSCustomObject]@{ Url = $r.Url; FileName = $r.FileName; Sha256 = $r.Sha256 }
        }
        'dotnet' {
            # El SDK tiene URL predecible. Se comprobo con dotnet-install
            # -DryRun, que imprime exactamente esta.
            return [PSCustomObject]@{
                Url      = "https://builds.dotnet.microsoft.com/dotnet/Sdk/$Version/dotnet-sdk-$Version-win-$(Get-ArchToken -Fuente dotnet).zip"
                FileName = "dotnet-sdk-$Version-win-$(Get-ArchToken -Fuente dotnet).zip"
                Sha256   = $null
            }
        }
        'vscode' {
            # La API de actualizacion solo da la ULTIMA, pero esta otra ruta
            # sirve cualquier version concreta y redirige al zip.
            return [PSCustomObject]@{
                Url      = "https://update.code.visualstudio.com/$Version/win32-$(Get-ArchToken -Fuente vscode)-archive/stable"
                FileName = "VSCode-win32-$(Get-ArchToken -Fuente vscode)-$Version.zip"
                Sha256   = $null
            }
        }
    }
    return $null
}

function Invoke-GitPostInstall {
    <#
        PortableGit trae un post-install.bat que remata la instalacion: crea
        /dev, /etc/mtab y el resto del entorno MSYS que necesita Git Bash. Se
        borra solo al terminar, y esa es la senal de que hizo su trabajo: el
        codigo de salida es 1 aunque vaya bien, porque lo ultimo que ejecuta es
        el DEL de si mismo.

        Se lanza con cmd y el directorio de trabajo puesto. Con el
        "git-bash.exe --command=post-install.bat" que sugiere su cabecera sale
        del paso sin hacer nada.

        Vive aqui y no en Setup-GitEnv porque Import-Env tambien lo necesita:
        un Git sacado del bundle quedaba con Git Bash a medias, y lo detecto
        Doctor avisando de "post-instalacion sin completar".
    #>
    param([Parameter(Mandatory=$true)][string]$GitPath)

    $script = Join-Path $GitPath "post-install.bat"
    if (-not (Test-Path -LiteralPath $script)) { return $true }

    Write-Log "  rematando la instalacion (entorno de Git Bash)..."
    try {
        Start-Process -FilePath "cmd.exe" -ArgumentList @('/c', "`"$script`"") `
                      -WorkingDirectory $GitPath -Wait -WindowStyle Hidden | Out-Null
    }
    catch {
        Write-Log "  no se pudo ejecutar post-install.bat: $($_.Exception.Message)" "WARN"
        return $false
    }

    if (Test-Path -LiteralPath $script) {
        # Git funciona igual; lo que puede quedar a medias es el entorno Unix.
        Write-Log "  post-install.bat no llego a terminar; git funciona, Git Bash puede ir justo" "WARN"
        return $false
    }
    return $true
}

function Expand-BundledRuntime {
    <#
        Coloca el archivo de un runtime en su carpeta definitiva, teniendo en
        cuenta como viene empaquetado cada uno:

          Envoltorio  el zip trae dentro una carpeta (node-vX, apache-maven-X)
                      que hay que renombrar a la del kit
          Plano       el zip vuelca su contenido directamente (dotnet, vscode)
          Sfx         no es un zip sino un autoextraible (PortableGit)
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Archivo,
        [Parameter(Mandatory=$true)][string]$Destino,
        [Parameter(Mandatory=$true)][PSCustomObject]$Entrada
    )

    if ($Entrada.Sfx) {
        $proc = Start-Process -FilePath $Archivo -ArgumentList @("-o`"$Destino`"", '-y') -Wait -PassThru
        return ($proc.ExitCode -eq 0)
    }

    Expand-ZipArchive -Path $Archivo -Destino $Destino -QuitarEnvoltorio:([bool]$Entrada.Envoltorio)
    return $true
}

function Write-RuntimeShell {
    <#
        Regenera el shell de un runtime con las rutas de ESTA maquina. Import-Env
        lo necesita para los seis runtimes que empaqueta: dentro del bundle van
        rutas absolutas del equipo de origen, que aqui no valen.

        Es un despachador y no una funcion nueva: cada Write-*Shell sigue donde
        estaba, aqui solo se elige cual.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Clave,
        [Parameter(Mandatory=$true)][string]$Ruta,
        [Parameter(Mandatory=$true)][string]$Version,
        [string]$Linea
    )

    switch ($Clave) {
        'node'   { return (Write-NodeShell   -NodePath $Ruta -Version $Version) }
        'git'    { return (Write-GitShell    -GitPath  $Ruta -Version $Version) }
        'maven'  { return (Write-BuildToolShell -Tool Maven  -ToolPath $Ruta -Version $Version -JavaHome (Get-KitJavaHome)) }
        'gradle' { return (Write-BuildToolShell -Tool Gradle -ToolPath $Ruta -Version $Version -JavaHome (Get-KitJavaHome)) }
        'dotnet' { return (Write-DotnetShell -DotnetPath $Ruta -Version $Version -Channel $Linea) }
        'vscode' { return (Write-VSCodeShell -VSCodePath $Ruta -Version $Version) }
    }
    return $null
}


# --------------------------------------------------------------------------
# Lo que el kit instala fuera del catalogo: VCRuntime\ y Apps\
# --------------------------------------------------------------------------
#
# Install-VCRuntime y Install-NoAdmin dejan carpetas junto al kit igual que los
# Setup, pero no son runtimes: no tienen shell, ni PATH, ni version que
# actualizar. Exportar, verificar y desinstalar las ignoraban, asi que no
# llegaban a un equipo sin internet. Un solo sitio dice que hay en ellas, para
# que los cuatro comandos no acaben contando cosas distintas.

$KitExtraFolders = @('VCRuntime', 'Apps')

function Get-KitExtraItems {
    <#
        Las piezas de una de esas carpetas, cada una con Carpeta (VCRuntime o
        Apps), Item (su ruta relativa: vc-2012\x86, o el nombre de la app) y
        Ruta. En VCRuntime la pieza es cada arquitectura de cada version: es lo
        que se descarga junto, y lo que tiene sentido llevar o quitar.

        -Raiz sustituye a la carpeta de trabajo, para las pruebas.
    #>
    param(
        [Parameter(Mandatory=$true)][ValidateSet('VCRuntime', 'Apps')][string]$Carpeta,
        [string]$Raiz = $WorkspaceRoot
    )

    $base = Join-Path $Raiz $Carpeta
    if (-not (Test-Path -LiteralPath $base)) { return @() }

    $items = @()
    if ($Carpeta -eq 'VCRuntime') {
        foreach ($v in (Get-ChildItem -LiteralPath $base -Directory -Filter 'vc-*' -ErrorAction SilentlyContinue)) {
            foreach ($a in (Get-ChildItem -LiteralPath $v.FullName -Directory -ErrorAction SilentlyContinue)) {
                if ($a.Name -notin @('x86', 'x64')) { continue }
                $items += [PSCustomObject]@{ Carpeta = $Carpeta; Item = "$($v.Name)\$($a.Name)"; Ruta = $a.FullName }
            }
        }
    }
    else {
        foreach ($d in (Get-ChildItem -LiteralPath $base -Directory -ErrorAction SilentlyContinue)) {
            $items += [PSCustomObject]@{ Carpeta = $Carpeta; Item = $d.Name; Ruta = $d.FullName }
        }
    }
    return $items
}

function Get-FolderManifest {
    <#
        Cada archivo de una carpeta con su SHA-256, en rutas relativas. Es lo que
        viaja en el bundle para comprobar en destino que llego entero.
    #>
    param([Parameter(Mandatory=$true)][string]$Ruta)

    $base = (Resolve-Path -LiteralPath $Ruta).ProviderPath.TrimEnd('\')
    return @(Get-ChildItem -LiteralPath $base -Recurse -File -Force -ErrorAction SilentlyContinue | ForEach-Object {
        [ordered]@{ ruta = $_.FullName.Substring($base.Length + 1); sha256 = (Get-FileSha256 -FilePath $_.FullName) }
    })
}

function Test-FolderManifest {
    <#
        Si una carpeta tiene exactamente esos archivos con esos hashes. Devuelve
        la lista de lo que no cuadra (vacia si todo bien): el que falta, el que
        no coincide y el que sobra. Antes no miraba lo que sobraba: un bundle
        retocado podia colar archivos de mas, que se copiaban sin comprobar.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Ruta,
        [AllowEmptyCollection()][object[]]$Archivos = @()
    )

    $malos = @()
    # Un @{} no distingue mayusculas, como Windows con sus rutas.
    $esperados = @{}
    foreach ($a in $Archivos) {
        $esperados[[string]$a.ruta] = $true
        $f = Join-Path $Ruta $a.ruta
        if (-not (Test-Path -LiteralPath $f)) { $malos += "$($a.ruta): falta"; continue }
        if ((Get-FileSha256 -FilePath $f) -ne $a.sha256) { $malos += "$($a.ruta): no coincide" }
    }
    if (Test-Path -LiteralPath $Ruta) {
        $base = (Resolve-Path -LiteralPath $Ruta).ProviderPath.TrimEnd('\')
        foreach ($f in @(Get-ChildItem -LiteralPath $base -Recurse -File -Force -ErrorAction SilentlyContinue)) {
            $rel = $f.FullName.Substring($base.Length + 1)
            if (-not $esperados.ContainsKey($rel)) { $malos += "$($rel): sobra" }
        }
    }
    return $malos
}

function Copy-CarpetaParaLlevar {
    <#
        Copia -Origen a -Destino (que no debe existir) para meterlo en un bundle,
        sin lo de primer nivel que encaje con -Sin (nombres o comodines: el shell
        de PHP, que puede llevar la clave del proxy; la carpeta data\ de MariaDB).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Origen,
        [Parameter(Mandatory=$true)][string]$Destino,
        [string[]]$Sin = @()
    )
    New-Item -ItemType Directory -Path $Destino -Force | Out-Null
    foreach ($h in @(Get-ChildItem -LiteralPath $Origen -Force -ErrorAction SilentlyContinue)) {
        if (@($Sin | Where-Object { $h.Name -like $_ }).Count) { continue }
        Copy-Item -LiteralPath $h.FullName -Destination (Join-Path $Destino $h.Name) -Recurse -Force
    }
}
