#Requires -Version 5.1
<#
    Doctor: lo instalado: sus firmas, si sigue en las versiones fijadas (lock),
    las apps portables y los runtimes de Visual C++.

    Parte de lib\Doctor.ps1, que es quien la carga (ver alli el orden).
#>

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
