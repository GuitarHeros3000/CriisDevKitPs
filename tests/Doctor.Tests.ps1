#Requires -Version 5.1
<#
    La salida JSON de Doctor.

    No se ejecuta Doctor entero: su resultado depende de lo que haya instalado
    en la maquina, asi que una prueba asi diria cosas distintas en cada equipo y
    en el runner del CI. Lo que se prueba es la TUBERIA: que las tres funciones
    de salida acumulen lo que reciben y que el volcado tenga la forma prometida.

    Las funciones son las de lib\Doctor.ps1, cargadas tal cual: una copia aqui
    se quedaria vieja y la prueba pasaria verde comprobando codigo que ya no
    existe.
#>

$KitRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $KitRoot "lib\Common.ps1")
. (Join-Path $PSScriptRoot "Helpers.ps1")

# Al ambito del script, para que $script:JsonSections de las funciones y el de
# las pruebas sean el mismo.
. (Join-Path $KitRoot "lib\Doctor.ps1")

# La carpeta de los informes, en una temporal: en ella se borran los viejos, y
# ninguna prueba (ni una mutacion) puede tocar los informes de quien las pasa.
# Se borra al final por su propia variable: nunca la de verdad.
$KitInformesDirReal = $KitInformesDir
$InformesTmp = Join-Path ([IO.Path]::GetTempPath()) ("informes-" + [Guid]::NewGuid().ToString('N'))
$KitInformesDir = $InformesTmp

function Reset-Doctor {
    $script:JsonSections = @()
    $script:ReportLines  = @()
    $script:Problems     = 0
    $script:Warnings     = 0
    $script:Fixes        = @()
}

function New-DiagnosticoDeMuestra {
    Reset-Doctor
    Write-Section "Kit"
    Write-Check -Label "Version del kit" -Value $KitVersion -State 'info'
    Write-Check -Label "Archivos" -Value "completos" -State 'ok'
    Write-Section "Java"
    Write-Check -Label "JAVA_HOME vs java" -Value "descuadrados" -State 'warn'
    Write-Detail "primer detalle"
    Write-Detail "segundo detalle"
    Write-Check -Label "Algo roto" -Value "no arranca" -State 'fail'
}

Describe "Doctor -Json" {

    $tmp = Join-Path ([IO.Path]::GetTempPath()) ("doctor-prueba-{0}.json" -f [guid]::NewGuid())

    It "Doctor declara -Json y -JsonPath" {
        $txt = Get-Content -LiteralPath (Resolve-KitScript -Nombre "Doctor-Env.ps1") -Raw
        $txt | Should Match '\[switch\]\$Json'
        $txt | Should Match '\[string\]\$JsonPath'
    }

    It "cada comprobacion cae en la seccion que le toca" {
        New-DiagnosticoDeMuestra

        $script:JsonSections.Count | Should Be 2
        $script:JsonSections[0].titulo | Should Be "Kit"
        $script:JsonSections[0].comprobaciones.Count | Should Be 2
        $script:JsonSections[1].titulo | Should Be "Java"
        $script:JsonSections[1].comprobaciones.Count | Should Be 2
    }

    # Lo que hace el JSON legible: en el markdown los detalles son lineas
    # sangradas y hay que adivinar de que check cuelgan.
    It "los detalles cuelgan de su comprobacion, no de la seccion" {
        New-DiagnosticoDeMuestra

        $java = $script:JsonSections[1]
        $java.detalles.Count | Should Be 0
        $java.comprobaciones[0].detalles.Count | Should Be 2
        $java.comprobaciones[0].detalles[0] | Should Be "primer detalle"
        $java.comprobaciones[1].detalles.Count | Should Be 0
    }

    It "un detalle sin comprobacion delante no se pierde" {
        Reset-Doctor
        Write-Section "Suelta"
        Write-Detail "sin check delante"

        $script:JsonSections[0].detalles.Count | Should Be 1
        $script:JsonSections[0].comprobaciones.Count | Should Be 0
    }

    It "una comprobacion sin seccion delante tampoco" {
        Reset-Doctor
        Write-Check -Label "Huerfana" -Value "x" -State 'ok'

        $script:JsonSections.Count | Should Be 1
        $script:JsonSections[0].comprobaciones.Count | Should Be 1
    }

    It "los contadores del resumen son los que se vieron" {
        New-DiagnosticoDeMuestra
        $script:Problems | Should Be 1
        $script:Warnings | Should Be 1
    }

    It "el archivo tiene la forma prometida" {
        New-DiagnosticoDeMuestra
        $ruta = Save-DoctorJson -Destino $tmp
        Test-Path -LiteralPath $ruta | Should Be $true

        $o = Get-Content -LiteralPath $ruta -Raw | ConvertFrom-Json
        $o.version_formato | Should Be 1
        $o.kit.version | Should Be $KitVersion
        $o.resumen.problemas | Should Be 1
        $o.resumen.avisos | Should Be 1
        $o.secciones.Count | Should Be 2
        $o.secciones[1].comprobaciones[0].estado | Should Be 'warn'
        $o.secciones[1].comprobaciones[0].detalles.Count | Should Be 2
    }

    # Con la profundidad por defecto de ConvertTo-Json (2), lo que hay mas abajo
    # se aplana a una CADENA -"@{etiqueta=...; valor=...}"- y el archivo queda
    # inutil sin que nada falle al escribirlo.
    #
    # Se comprueba el tipo despues de volver a leerlo, no el texto: la primera
    # version de esta prueba buscaba el literal "System.Object" y no se enteraba,
    # porque PowerShell aplana los PSCustomObject con esa otra forma.
    It "no aplana las comprobaciones a texto por falta de profundidad" {
        New-DiagnosticoDeMuestra
        $ruta = Save-DoctorJson -Destino $tmp

        $o = Get-Content -LiteralPath $ruta -Raw | ConvertFrom-Json
        $comprobacion = $o.secciones[0].comprobaciones[0]

        ($comprobacion -is [string]) | Should Be $false
        $comprobacion.etiqueta | Should Be "Version del kit"
        ($o.secciones[1].comprobaciones[0].detalles[0] -is [string]) | Should Be $true
    }

    # Lo abre jq o Python, no el propio kit: tres bytes invisibles delante son
    # un error de sintaxis que no explica nada.
    It "se escribe sin BOM" {
        New-DiagnosticoDeMuestra
        $ruta = Save-DoctorJson -Destino $tmp

        $bytes = [IO.File]::ReadAllBytes($ruta)
        @($bytes[0], $bytes[1], $bytes[2]) -join ',' | Should Not Be '239,187,191'
    }

    It "sin -JsonPath lo deja junto a los informes" {
        # La de verdad es la de %LOCALAPPDATA%; aqui se usa una temporal (arriba).
        $KitInformesDirReal | Should Match ([regex]::Escape("CriisDevKit\informes") + '$')
        New-DiagnosticoDeMuestra
        $ruta = Save-DoctorJson -Destino ''
        "$(Split-Path -Parent $ruta)|$(Split-Path -Leaf $ruta)" | Should Match ('^' + [regex]::Escape($KitInformesDir) + '\|doctor-\d{8}-\d{6}\.json$')
    }

    It "en la carpeta de los informes se quedan los 20 ultimos de cada tipo; lo demas no se toca" {
        $inf = Join-Path $env:TEMP ("informes-" + [Guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $inf -Force | Out-Null
        try {
            $hace = (Get-Date).AddDays(-60)
            foreach ($i in 1..25) {
                foreach ($ext in 'md', 'json') {
                    $f = Join-Path $inf ("doctor-202610{0:00}-120000.$ext" -f $i)
                    [IO.File]::WriteAllText($f, 'x'); [IO.File]::SetLastWriteTime($f, $hace.AddDays($i))
                }
            }
            foreach ($n in 'mio.md', 'doctor-notas.md', 'android-com.x-20261001-120000.zip') { [IO.File]::WriteAllText((Join-Path $inf $n), 'x') }
            New-DiagnosticoDeMuestra
            [void](Save-DoctorJson -Destino '' -Carpeta $inf)
            [void](Save-DoctorReport -Destino '' -Carpeta $inf)
            $md = @(Get-ChildItem -LiteralPath $inf -Filter 'doctor-2*.md' | Sort-Object Name)
            $js = @(Get-ChildItem -LiteralPath $inf -Filter 'doctor-2*.json' | Sort-Object Name)
            # Los 19 mas recientes de antes y el nuevo: se van los 6 mas viejos.
            "$($md.Count)|$($md[0].Name)|$($js.Count)|$($js[0].Name)" | Should Be '20|doctor-20261007-120000.md|20|doctor-20261007-120000.json'
            @('mio.md', 'doctor-notas.md', 'android-com.x-20261001-120000.zip' | Where-Object { Test-Path -LiteralPath (Join-Path $inf $_) }).Count | Should Be 3
        }
        finally { Remove-Item -LiteralPath $inf -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "con -Destino (lo que pide el usuario) no se borra nada: ni ahi ni en la carpeta de los informes" {
        $inf = Join-Path $env:TEMP ("informes-" + [Guid]::NewGuid().ToString('N'))
        $otra = Join-Path $env:TEMP ("informes-" + [Guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $inf, $otra -Force | Out-Null
        try {
            foreach ($d in $inf, $otra) { foreach ($i in 1..25) { [IO.File]::WriteAllText((Join-Path $d ("doctor-202610{0:00}-120000.json" -f $i)), 'x') } }
            New-DiagnosticoDeMuestra
            [void](Save-DoctorJson -Destino (Join-Path $inf 'doctor-20261209-120000.json') -Carpeta $otra)
            [void](Save-DoctorReport -Destino (Join-Path $inf 'doctor-20261209-120000.md') -Carpeta $otra)
            "$(@(Get-ChildItem -LiteralPath $inf -Filter 'doctor-*.json').Count)|$(@(Get-ChildItem -LiteralPath $otra -Filter 'doctor-*.json').Count)" | Should Be '26|25'
        }
        finally { Remove-Item -LiteralPath $inf, $otra -Recurse -Force -ErrorAction SilentlyContinue }
    }

    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}

Describe "El registro: se quedan los 200 ultimos" {

    It "borra los .log mas viejos de la carpeta del registro, y nada mas" {
        # La del registro, aqui: Remove-OldKitLogs la lee de quien la llama.
        $KitLogDir = Join-Path $env:TEMP ("logs-" + [Guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $KitLogDir -Force | Out-Null
        try {
            $hace = (Get-Date).AddDays(-300)
            foreach ($i in 1..203) { $f = Join-Path $KitLogDir ("kit-{0:000}.log" -f $i); [IO.File]::WriteAllText($f, 'x'); [IO.File]::SetLastWriteTime($f, $hace.AddHours($i)) }
            [IO.File]::WriteAllText((Join-Path $KitLogDir 'notas.txt'), 'x')
            Remove-OldKitLogs
            $q = @(Get-ChildItem -LiteralPath $KitLogDir | Sort-Object Name | ForEach-Object { $_.Name })
            "$(@($q | Where-Object { $_ -like '*.log' }).Count)|$($q[0])|$($q -contains 'notas.txt')" | Should Be '200|kit-004.log|True'
        }
        finally { Remove-Item -LiteralPath $KitLogDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

Describe "Informe anonimizado para tickets" {

    It "cambia usuario, equipo y rutas por marcadores, de la mas larga a la mas corta" {
        $rep = @(
            [PSCustomObject]@{ De = 'C:\Users\ana\proy'; A = '%KIT%' }
            [PSCustomObject]@{ De = 'C:\Users\ana';      A = '%USERPROFILE%' }
            [PSCustomObject]@{ De = 'ana';               A = '<usuario>' }
            [PSCustomObject]@{ De = 'PC01';              A = '<equipo>' }
        )
        $t = "en C:\Users\ana\proy\app y C:\Users\ana\Downloads; equipo PC01; user ana"
        $r = Protect-DoctorReport -Texto $t -Reemplazos $rep
        $r | Should Match ([regex]::Escape('%KIT%\app'))
        $r | Should Match ([regex]::Escape('%USERPROFILE%\Downloads'))
        $r | Should Match '<equipo>'
        $r | Should Match 'user <usuario>'
        $r | Should Not Match ([regex]::Escape('C:\Users\ana'))
        $r | Should Not Match 'PC01'
        # Sin distinguir mayusculas.
        (Protect-DoctorReport -Texto 'C:\USERS\ANA\z' -Reemplazos $rep) | Should Match ([regex]::Escape('%USERPROFILE%\z'))
    }

    It "el informe escrito no contiene el usuario ni su carpeta de perfil" {
        Reset-Doctor
        $script:ReportLines = @("- ruta: $env:USERPROFILE\proyecto (usuario $env:USERNAME)")
        $tmp = Join-Path $env:TEMP ("informe-" + [Guid]::NewGuid().ToString('N') + ".md")
        try {
            $ruta = Save-DoctorReport -Destino $tmp
            $txt = Get-Content -LiteralPath $ruta -Raw
            $txt | Should Match '%USERPROFILE%'
            $txt | Should Match '<usuario>'
            $txt | Should Not Match ([regex]::Escape($env:USERPROFILE))
            $txt | Should Not Match ("(?i)\b" + [regex]::Escape($env:USERNAME) + "\b")
        }
        finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    }
}

Describe "Probar la red: interpretar el resultado de cada herramienta" {

    It "codigo 0 es ok; si no, traduce el fallo (certificado, proxy, bloqueado)" {
        (Get-NetworkProbeResult -Codigo 0 -Salida 'OK 200').Estado | Should Be 'ok'
        # El certificado de la red: lo tipico del trabajo, y lo primero que se mira.
        (Get-NetworkProbeResult -Codigo 1 -Salida 'fatal: unable to get local issuer certificate').Estado | Should Be 'certificado'
        (Get-NetworkProbeResult -Codigo 1 -Salida 'PKIX path building failed: SunCertPathBuilderException').Estado | Should Be 'certificado'
        # El proxy con clave.
        (Get-NetworkProbeResult -Codigo 1 -Salida 'Received HTTP code 407 from proxy after CONNECT').Estado | Should Be 'proxy'
        # Cortafuegos / sin salida.
        (Get-NetworkProbeResult -Codigo 1 -Salida 'Could not resolve host: pypi.org').Estado | Should Be 'bloqueado'
        # Otra cosa.
        (Get-NetworkProbeResult -Codigo 1 -Salida 'algo raro').Estado | Should Be 'error'
        # Un fallo de certificado trae su pista.
        (Get-NetworkProbeResult -Codigo 1 -Salida 'PKIX').Pista | Should Match 'CA de la empresa'
    }
}

Describe "Diagnostico de la red: los dominios del kit" {

    It "cubre los dominios que el kit necesita, cada uno con su grupo y por HTTPS" {
        $t = Get-CorpNetTargets
        $nombres = @($t.Name)
        foreach ($d in @('dl.google.com', 'services.gradle.org', 'registry.npmjs.org', 'pypi.org', 'repo.maven.apache.org', 'windows.php.net')) {
            ($nombres -contains $d) | Should Be $true
        }
        @($t | Where-Object { $_.Url -notlike 'https://*' }).Count | Should Be 0
        @($t | Where-Object { -not $_.Grupo }).Count | Should Be 0
    }
}

Describe "Avisar de la CA caducada" {

    It "clasifica por la fecha de caducidad: ok, pronto (<=30 dias) o caducado" {
        $ahora = [datetime]'2026-12-05T12:00:00'
        (Get-CertExpiryStatus -NotAfter $ahora.AddDays(400) -Ahora $ahora).Estado | Should Be 'ok'
        (Get-CertExpiryStatus -NotAfter $ahora.AddDays(10)  -Ahora $ahora).Estado | Should Be 'pronto'
        $c = Get-CertExpiryStatus -NotAfter $ahora.AddDays(-5) -Ahora $ahora
        $c.Estado | Should Be 'caducado'
        $c.Dias | Should BeLessThan 0
        # El umbral de aviso (30 dias) entra en 'pronto'; un dia mas, ok.
        (Get-CertExpiryStatus -NotAfter $ahora.AddDays(30) -Ahora $ahora).Estado | Should Be 'pronto'
        (Get-CertExpiryStatus -NotAfter $ahora.AddDays(31) -Ahora $ahora).Estado | Should Be 'ok'
    }
}

Describe "Doctor mas rapido" {

    # Se puede probar porque las comprobaciones viven en lib\Doctor.ps1: antes
    # habia que sacarlas del script con el analizador de sintaxis.

    Context "la version de ng y npm, sin ejecutarlos" {

        $d = Join-Path ([IO.Path]::GetTempPath()) ("npmver-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Path (Join-Path $d 'node_modules\@angular\cli'), (Join-Path $d 'node_modules\npm') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $d 'node_modules\@angular\cli\package.json') -Value '{ "name": "@angular/cli", "version": "20.2.0" }'
        Set-Content -LiteralPath (Join-Path $d 'node_modules\npm\package.json') -Value '{ "name": "npm", "version": "11.5.2" }'

        It "lee la de ng de su package.json" {
            Get-NpmScriptVersion -Exe (Join-Path $d 'ng.cmd') | Should Be '20.2.0'
        }

        It "y la de npm" {
            Get-NpmScriptVersion -Exe (Join-Path $d 'npm.cmd') | Should Be '11.5.2'
        }

        It "sin package.json devuelve nulo, y entonces se pregunta como siempre" {
            Get-NpmScriptVersion -Exe (Join-Path $d 'sub\ng.cmd') | Should BeNullOrEmpty
        }

        It "de otros comandos no intenta nada" {
            Get-NpmScriptVersion -Exe (Join-Path $d 'node.exe') | Should BeNullOrEmpty
        }

        Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue
    }

    Context "las comprobaciones de red, a la vez" {

        $datos = [Text.Encoding]::ASCII.GetBytes('ok')

        function New-Peticion {
            param($Servidor, [string]$Nombre)
            [PSCustomObject]@{ Name = $Nombre; Params = @{ Uri = $Servidor.Url; UseBasicParsing = $true; TimeoutSec = 10; Method = 'Head' } }
        }

        # Tres servidores que tardan 1,2 s cada uno: en serie serian 3,6 s.
        It "tardan lo que el mas lento, no la suma" {
            $s = @(1..3 | ForEach-Object { Start-ServidorDePrueba -Contenido $datos -Retraso 1200 })
            try {
                $sw = [Diagnostics.Stopwatch]::StartNew()
                $r = @(Invoke-ParallelProbes -Peticiones @($s | ForEach-Object { New-Peticion $_ "s$($s.IndexOf($_))" }))
                $sw.Stop()
                @($r | Where-Object { $_.Ok }).Count | Should Be 3
                $sw.ElapsedMilliseconds | Should BeLessThan 3000
            }
            finally { foreach ($x in $s) { & $x.Parar } }
        }

        It "los resultados salen en el orden en que se pidieron" {
            $lento = Start-ServidorDePrueba -Contenido $datos -Retraso 900
            $rapido = Start-ServidorDePrueba -Contenido $datos
            try {
                $r = @(Invoke-ParallelProbes -Peticiones @((New-Peticion $lento 'primero'), (New-Peticion $rapido 'segundo')))
                ($r | ForEach-Object { $_.Name }) -join ',' | Should Be 'primero,segundo'
            }
            finally { & $lento.Parar; & $rapido.Parar }
        }

        # El error cruza de hilo y se sigue pudiendo traducir: sin eso, Doctor
        # diria "NO alcanzable" sin decir por que.
        It "un fallo trae su error, y se traduce como antes" {
            $s = Start-ServidorDePrueba -Contenido $datos -Estado 404
            try {
                $r = @(Invoke-ParallelProbes -Peticiones @(New-Peticion $s 'roto'))[0]
                $r.Ok | Should Be $false
                Get-DownloadErrorHint -ErrorRecord $r.Error | Should Match '404'
            }
            finally { & $s.Parar }
        }
    }
}

Describe "Doctor: la seccion de depuracion (VS Code)" {

    $raiz = Join-Path ([IO.Path]::GetTempPath()) ("dbgdoc-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    $sdkConTools = Join-Path $raiz 'sdk'
    New-Item -ItemType Directory -Path (Join-Path $sdkConTools 'platform-tools') -Force | Out-Null
    $sinSdk = Join-Path $raiz 'no-existe'

    # Php.ps1 no lo carga Doctor.Tests; basta con que el comando exista para mockearlo.
    function Get-InstalledPhp { @() }
    function Check { param([string]$Etiqueta) @(@($script:JsonSections | Where-Object { $_.titulo -eq 'Depuracion (VS Code)' })[0].comprobaciones | Where-Object { $_.etiqueta.Trim() -eq $Etiqueta })[0] }
    function Seccion { @($script:JsonSections | Where-Object { $_.titulo -eq 'Depuracion (VS Code)' }) }
    $equipo = [PSCustomObject]@{ Etiqueta = 'VS Code del equipo'; Cli = 'C:\x\code.cmd'; Settings = (Join-Path $raiz 'equipo\settings.json'); DelKit = $false }

    Mock Write-Host { }

    Context "la lista de extensiones, en un solo sitio" {
        It "Android pide el pack de Java (opcion 61) y PHP, PHP Debug (opcion 85)" {
            $a = @(Get-DebugExtensionsNecesarias -Android)
            $a.Count | Should Be 1
            "$($a[0].Id)|$($a[0].Opcion)" | Should Be 'vscjava.vscode-java-pack|61'
            $p = @(Get-DebugExtensionsNecesarias -Php)
            $p.Count | Should Be 1
            "$($p[0].Id)|$($p[0].Opcion)" | Should Be 'xdebug.php-debug|85'
            @(Get-DebugExtensionsNecesarias -Android -Php).Count | Should Be 2
            @(Get-DebugExtensionsNecesarias).Count | Should Be 0
        }

        # Si un script volviera a escribir su id a mano, el Doctor podria
        # comprobar una extension distinta de la que se instala al depurar.
        It "los dos comandos de depurar y el Doctor usan esa lista" {
            (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidApp.ps1') -Raw) | Should Match 'Get-DebugExtensionsNecesarias -Android'
            (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpDebug.ps1') -Raw) | Should Match 'Get-DebugExtensionsNecesarias -Php'
            (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Doctor-Env.ps1') -Raw) | Should Match '(?m)^Test-DebugTooling\s*$'
        }
    }

    Context "sin Android ni PHP no sale" {
        $AndroidSdk = $sinSdk
        Mock Get-InstalledPhp { @() }
        Mock Get-VSCodeObjetivo { $equipo }
        It "ni seccion ni avisos" {
            Reset-Doctor
            Test-DebugTooling
            (Seccion).Count | Should Be 0
            $script:Warnings | Should Be 0
        }
    }

    Context "Android, en tu VS Code, sin el pack de Java" {
        $AndroidSdk = $sdkConTools
        Mock Get-InstalledPhp { @() }
        Mock Get-VSCodeObjetivo { $equipo }
        Mock Get-VSCodeExtensions { @('ms-python.python') }
        It "dice el editor, que falta y que se instala solo; sin aviso ni reparacion" {
            Reset-Doctor
            Test-DebugTooling
            (Check 'Editor').estado | Should Be 'ok'
            (Check 'Editor').valor | Should Be 'VS Code del equipo'
            # En tu VS Code no se toca la confianza: solo se dice como darla.
            ((Check 'Editor').detalles -join ' ') | Should Match 'Manage Workspace Trust'
            (Check 'Extension Pack for Java').estado | Should Be 'info'
            ((Check 'Extension Pack for Java').detalles -join ' ') | Should Match 'opcion 61'
            Check 'PHP Debug' | Should BeNullOrEmpty
            Check 'Modo restringido' | Should BeNullOrEmpty
            $script:Warnings | Should Be 0
            $script:Fixes.Count | Should Be 0
        }
    }

    Context "PHP, en tu VS Code, con PHP Debug ya puesta" {
        $AndroidSdk = $sinSdk
        Mock Get-InstalledPhp { @([PSCustomObject]@{ Name = 'php-8.3'; FullName = 'C:\x\php-8.3' }) }
        Mock Get-VSCodeObjetivo { $equipo }
        Mock Get-VSCodeExtensions { @('xdebug.php-debug') }
        It "la da por buena y no habla de Java" {
            Reset-Doctor
            Test-DebugTooling
            (Check 'PHP Debug').estado | Should Be 'ok'
            Check 'Extension Pack for Java' | Should BeNullOrEmpty
        }
    }

    Context "sin ningun VS Code" {
        $AndroidSdk = $sdkConTools
        Mock Get-InstalledPhp { @() }
        Mock Get-VSCodeObjetivo { $null }
        It "lo dice y como poner el del kit, sin hablar de extensiones" {
            Reset-Doctor
            Test-DebugTooling
            (Check 'Editor').estado | Should Be 'info'
            ((Check 'Editor').detalles -join ' ') | Should Match 'Setup-VSCodeEnv'
            Check 'Extension Pack for Java' | Should BeNullOrEmpty
        }
    }

    Context "el portable del kit, en Modo restringido" {
        $AndroidSdk = $sdkConTools
        $ajustes = Join-Path $raiz 'portable\settings.json'
        New-Item -ItemType Directory -Path (Split-Path -Parent $ajustes) -Force | Out-Null
        [IO.File]::WriteAllText($ajustes, '{ "editor.fontSize": 14 }')
        $kit = [PSCustomObject]@{ Etiqueta = 'VS Code 1.136 del kit'; Cli = 'C:\x\code.cmd'; Settings = $ajustes; DelKit = $true }
        Mock Get-InstalledPhp { @() }
        Mock Get-VSCodeObjetivo { $kit }
        Mock Get-VSCodeExtensions { @('vscjava.vscode-java-pack') }

        It "avisa y ofrece quitarlo con -Fix (es local)" {
            Reset-Doctor
            Test-DebugTooling
            (Check 'Modo restringido').estado | Should Be 'warn'
            $script:Fixes.Count | Should Be 1
            $script:Fixes[0].Description | Should Match 'Modo restringido'
        }

        It "la reparacion lo quita sin perder tus ajustes, y despues sale en verde" {
            Reset-Doctor
            Test-DebugTooling
            $f = $script:Fixes[0]; $a = $f.Arguments
            & $f.Action @a
            $o = Get-Content -LiteralPath $ajustes -Raw | ConvertFrom-Json
            $o.'security.workspace.trust.enabled' | Should Be $false
            $o.'editor.fontSize' | Should Be 14

            Reset-Doctor
            Test-DebugTooling
            (Check 'Modo restringido').estado | Should Be 'ok'
            $script:Fixes.Count | Should Be 0
        }

        It "con comentarios en su settings.json no se toca" {
            [IO.File]::WriteAllText($ajustes, "{`n  // mio`n  `"editor.fontSize`": 14`n}")
            Reset-Doctor
            Test-DebugTooling
            (Check 'Modo restringido').estado | Should Be 'info'
            $script:Fixes.Count | Should Be 0
        }
    }

    Remove-Item -LiteralPath $raiz -Recurse -Force -ErrorAction SilentlyContinue
}

# La carpeta temporal de los informes (arriba), al terminar.
Remove-Item -LiteralPath $InformesTmp -Recurse -Force -ErrorAction SilentlyContinue
