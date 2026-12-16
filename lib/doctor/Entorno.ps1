#Requires -Version 5.1
<#
    Doctor: el equipo (PowerShell, Windows, permisos, espacio), el PATH de
    usuario y sus choques, lo que el kit guarda en %LOCALAPPDATA%, y el propio
    kit (le falta algun archivo?).

    Parte de lib\Doctor.ps1, que es quien la carga (ver alli el orden).
#>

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
        # El menu por dentro. Sus partes (lib\menu\) las mira lib\Menu.ps1 al
        # cargarse: sin una, el menu no arranca y dice cual falta.
        "lib\Menu.ps1",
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
