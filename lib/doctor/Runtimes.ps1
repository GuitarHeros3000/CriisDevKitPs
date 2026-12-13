#Requires -Version 5.1
<#
    Doctor: cada runtime del catalogo: Angular, Python, Java (y JAVA_HOME),
    Node, Git, Maven y Gradle, y .NET.

    Parte de lib\Doctor.ps1, que es quien la carga (ver alli el orden).
#>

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

    $nodeRoot = Get-RuntimeRoot node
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
