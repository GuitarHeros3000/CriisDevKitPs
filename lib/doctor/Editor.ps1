#Requires -Version 5.1
<#
    Doctor: VS Code: el instalado, sus JDK y lo que hace falta para depurar (61
    y 85).

    Parte de lib\Doctor.ps1, que es quien la carga (ver alli el orden).
#>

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
