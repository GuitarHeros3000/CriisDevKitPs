#Requires -Version 5.1
<#
    Que la documentacion no contradiga al codigo.

    Existe por dos desfases que estuvieron a la vista durante semanas y se
    encontraron leyendo, de casualidad:

      - La maqueta del menu en el README anunciaba v2.0.0 cuando el kit iba por
        la 2.1.0, y le faltaban tres opciones (Empezar, los JDK a VS Code y la
        CA de la empresa). Alguien la dibujo a mano y el menu siguio creciendo.
      - "El kit tiene 21 comandos", cuando hay 29. El propio README decia 29
        catorce lineas mas abajo.

    Es el mismo problema que el catalogo resuelve para los runtimes: un solo
    sitio que sabe, y una prueba que se pone roja si alguien lo contradice. La
    diferencia es que aqui el "otro sitio" es prosa, que no falla al ejecutarse.

    NO comprueba que el README este bien escrito: solo que los datos que repite
    del codigo sigan siendo ciertos.
#>

$KitRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $KitRoot "lib\Common.ps1")
. (Join-Path $PSScriptRoot "Helpers.ps1")

function Get-DocumentosDelKit {
    # Todos los .md, no solo README.md: si algun dia la documentacion se parte
    # en docs\, estas pruebas siguen encontrandola sin que nadie las toque. Sin
    # las carpetas locales que git no sube (softwares_locked, dist, data): el
    # README de un paquete dejado en data\ (con sus enlaces) no es del kit.
    return @(Get-ChildItem -LiteralPath $KitRoot -Filter *.md -File -Recurse |
        Where-Object { $_.FullName.Substring($KitRoot.Length) -notmatch '^\\(softwares_locked|dist|data)\\' })
}

function Get-PantallasDelMenu {
    <#
        Lo que pinta el menu DE VERDAD, como texto: la pantalla principal y la de
        todas las opciones (la "t"), con Python 3.12 instalado, que es lo que
        dibuja el README. Y las opciones, para las demas pruebas.

        No se carga el script (es el bucle que pinta y pide una tecla, y la
        prueba se quedaria colgada) sino sus funciones, las de lib\menu\, y se
        ejecutan: los Setup no estan escritos en ningun sitio, los numera un
        bucle sobre el catalogo.
    #>
    . (Join-Path $KitRoot 'lib\Menu.ps1')
    $o = @(Get-Opciones); $g = @(Get-Grupos); $e = @{ python = '3.12' }
    return [PSCustomObject]@{
        Principal = Get-MenuTexto (Get-PantallaMenu -Opciones $o -Grupos $g -Estado $e)
        Todas     = Get-MenuTexto (Get-PantallaTodas -Opciones $o -Grupos $g -Estado $e)
        Buscar    = Get-MenuTexto (Get-PantallaBusqueda -Texto 'log' -Opciones $o -Grupos $g)
        Opciones  = $o
    }
}

function Get-BloquesDeCodigo {
    <# Los bloques ``` de un texto, sin espacios al final de cada linea ni lineas en blanco alrededor. #>
    param([string]$Texto)
    return @([regex]::Matches(($Texto -replace "`r`n", "`n"), '(?s)```[^\n]*\n(.*?)```') | ForEach-Object {
        ((($_.Groups[1].Value -split "`n") | ForEach-Object { $_.TrimEnd() }) -join "`n").Trim("`n")
    })
}

Describe "La documentacion no contradice al codigo" {

    # La maqueta del README la dibujaba alguien a mano y se desfasaba (version,
    # opciones que faltaban). Ahora tiene que ser, letra a letra, lo que pinta
    # el menu: si cambia el menu, la prueba dice que poner.
    $pantallas = Get-PantallasDelMenu
    $bloques = Get-BloquesDeCodigo -Texto (Get-Content -LiteralPath (Join-Path $KitRoot 'README.md') -Raw)

    It "el README dibuja la pantalla principal tal cual la pinta el menu" {
        $esperada = $pantallas.Principal.Trim("`n")
        $esperada | Should Match "CriisDevKit v$([regex]::Escape($KitVersion))"
        if ($bloques -notcontains $esperada) { throw "El README no tiene la pantalla principal del menu. La de verdad es:`n$esperada" }
    }

    It "y la de todas las opciones (la 't'), con cada una de ellas" {
        $esperada = $pantallas.Todas.Trim("`n")
        foreach ($o in $pantallas.Opciones) { $esperada | Should Match ([regex]::Escape($o.Texto)) }
        if ($bloques -notcontains $esperada) { throw "El README no tiene la pantalla con todas las opciones. La de verdad es:`n$esperada" }
    }

    It "y la del ejemplo de buscar ('log')" {
        $esperada = $pantallas.Buscar.Trim("`n")
        if ($bloques -notcontains $esperada) { throw "El README no tiene la busqueda de 'log' como la pinta el menu. La de verdad es:`n$esperada" }
    }

    # Los numeros del menu cambiaron en la 2.10 (Android y PHP estaban
    # intercalados). Una "opcion N" junto a su comando dice cual es: si no es
    # ese comando, la documentacion manda al usuario a otra cosa.
    It "cada 'opcion N' que se nombra junto a su comando es la de ese comando" {
        $porNum = @{}; foreach ($o in $pantallas.Opciones) { $porNum[[int]$o.Num] = $o }
        $fuentes = @(Get-DocumentosDelKit) + @(Get-ChildItem -LiteralPath (Join-Path $KitRoot 'scripts'), (Join-Path $KitRoot 'lib') -Filter *.ps1 -File -Recurse)
        $vistos = 0; $mal = @()
        foreach ($f in $fuentes) {
            $texto = Get-Content -LiteralPath $f.FullName -Raw
            foreach ($m in [regex]::Matches("$texto", '(?i)opcion \**(\d+)\**,? (?:o `|\()((?:Start|Setup|Clear|Doctor|Use|Restore|Export|Import|Install|Uninstall|Update|Verify|Find|Run)-[\w-]+)')) {
                $vistos++
                $o = $porNum[[int]$m.Groups[1].Value]
                $bat = $m.Groups[2].Value -replace '\.bat$', ''
                if (-not $o -or ($o.Bat -replace '\.bat$', '') -ne $bat) { $mal += "$($f.Name): 'opcion $($m.Groups[1].Value)' junto a $bat, y la $($m.Groups[1].Value) es $(if ($o) { $o.Bat } else { 'ninguna' })" }
            }
        }
        $vistos | Should BeGreaterThan 10
        if ($mal.Count) { throw ("Opciones que no son la de su comando:`n  " + ($mal -join "`n  ")) }
    }

    # Un parametro que se quita del comando y sigue en la documentacion manda al
    # usuario a escribir algo que falla (paso al quitar Update-Kit -Token: la
    # seccion que lo explicaba se habria quedado). En cada linea, el .bat y los
    # -Parametros que lo siguen; los comandos sin param() (Start-PhpConsole,
    # Start-PhpScript leen los suyos a mano) se saltan. Las notas de cada
    # version (docs\novedades) cuentan lo que llevaba ESA version: no cuentan.
    It "todo -Parametro que se cita detras de un .bat existe en ese comando" {
        $params = @{}
        $vistos = 0; $mal = @()
        foreach ($d in @(Get-DocumentosDelKit | Where-Object { $_.FullName -notlike '*\docs\novedades\*' })) {
            $n = 0
            foreach ($l in [IO.File]::ReadAllLines($d.FullName)) {
                $n++
                foreach ($m in [regex]::Matches($l, '([A-Za-z][\w-]*)\.bat((?:\s+(?:-[A-Za-z]\w*|[^\s`|-][^\s`|]*|"[^"]*"))*)')) {
                    $cmd = $m.Groups[1].Value
                    if (-not $params.ContainsKey($cmd)) {
                        $ps = Resolve-KitScript -Nombre "$cmd.ps1"
                        $ast = if ($ps) { [System.Management.Automation.Language.Parser]::ParseFile($ps, [ref]$null, [ref]$null) } else { $null }
                        $params[$cmd] = if ($ast -and $ast.ParamBlock) { @($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath }) } else { $null }
                    }
                    if ($null -eq $params[$cmd]) { continue }
                    foreach ($p in [regex]::Matches($m.Groups[2].Value, '(?<=^|\s)-([A-Za-z]\w*)')) {
                        $vistos++
                        if (-not @($params[$cmd] | Where-Object { $_ -ieq $p.Groups[1].Value }).Count) { $mal += "$($d.Name):$n  $cmd.bat -$($p.Groups[1].Value)" }
                    }
                }
            }
        }
        $vistos | Should BeGreaterThan 150
        if ($mal.Count) { throw ("Parametros que el comando no tiene:`n  " + ($mal -join "`n  ")) }
    }

    It "las extensiones de depurar dicen la opcion que depura (Doctor lo ensena)" {
        $porNum = @{}; foreach ($o in $pantallas.Opciones) { $porNum[[int]$o.Num] = $o }
        foreach ($x in @(Get-DebugExtensionsNecesarias -Android -Php)) {
            $o = $porNum[[int]$x.Opcion]
            "$($x.Para)=$($o.Bat)|$("$($o.Argumentos)" -match "'-Depurar'")" | Should Be $(if ($x.Para -eq 'Android') { 'Android=Start-AndroidApp.bat|True' } else { 'PHP=Start-PhpDebug.bat|False' })
        }
    }

    # Al partir la documentacion en docs\, las referencias de "ver mas abajo"
    # pasaron a ser enlaces entre archivos. Un enlace roto en un README no
    # rompe nada al ejecutar, asi que no se entera nadie hasta que alguien lo
    # pulsa; y mover una pagina de sitio los rompe todos de golpe.
    It "todo enlace entre documentos apunta a un archivo que existe" {
        $rotos = @()

        foreach ($d in (Get-DocumentosDelKit)) {
            $texto = Get-Content -LiteralPath $d.FullName -Raw
            if (-not $texto) { continue }

            foreach ($m in ([regex]::Matches($texto, '\]\(([^)#:]+\.md)(#[^)]*)?\)'))) {
                $rel = $m.Groups[1].Value
                $ruta = Join-Path $d.DirectoryName $rel

                if (-not (Test-Path -LiteralPath $ruta)) {
                    $rotos += "$($d.Name) -> $rel"
                }
            }
        }

        if ($rotos.Count -gt 0) { throw ("Enlaces rotos:`n  " + ($rotos -join "`n  ")) }
        $rotos.Count | Should Be 0
    }

    # El indice es la unica forma de llegar a docs\ desde la portada. Una pagina
    # que no aparezca ahi queda escrita y perdida.
    It "el README enlaza todas las paginas de docs" {
        $docs = @(Get-ChildItem -LiteralPath (Join-Path $KitRoot 'docs') -Filter *.md -File -ErrorAction SilentlyContinue)
        if ($docs.Count -eq 0) { return }

        $readme = Get-Content -LiteralPath (Join-Path $KitRoot 'README.md') -Raw
        $sinEnlace = @($docs | Where-Object { $readme -notmatch [regex]::Escape("docs/$($_.Name)") })

        if ($sinEnlace.Count -gt 0) {
            throw ("El README no enlaza:`n  " + (($sinEnlace | ForEach-Object { $_.Name }) -join "`n  "))
        }
        $sinEnlace.Count | Should Be 0
    }

    # La tabla de "Que se cubre" se desfaso DOS veces: primero nombraba un
    # Common.Tests.ps1 partido hacia meses, y despues se quedo sin los cinco
    # archivos que llegaron detras. Una tabla de cobertura incompleta es peor
    # que no tenerla: dice que algo no se prueba cuando si, o al reves.
    It "la documentacion nombra todos los archivos de prueba" {
        $archivos = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter *.Tests.ps1 -File)
        $archivos.Count | Should BeGreaterThan 0

        $docs = (Get-DocumentosDelKit | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw }) -join "`n"
        $faltan = @($archivos | Where-Object { $docs -notmatch [regex]::Escape($_.Name) })

        if ($faltan.Count -gt 0) {
            throw ("La documentacion no nombra:`n  " + (($faltan | ForEach-Object { $_.Name }) -join "`n  "))
        }
        $faltan.Count | Should Be 0
    }

    # "El kit tiene N comandos" aparece en el README y en la cabecera de
    # Menu.ps1, y las dos se quedaron en 21 mientras bin\ crecia hasta 29.
    It "el numero de comandos que se anuncia es el que hay" {
        $reales = @(Get-ChildItem -LiteralPath (Join-Path $KitRoot 'bin') -Filter *.bat -File -Recurse).Count
        $reales | Should BeGreaterThan 0

        $fuentes = @(Get-DocumentosDelKit) + @(Get-Item -LiteralPath (Resolve-KitScript -Nombre "Menu.ps1"))
        $mal = @()

        foreach ($f in $fuentes) {
            $texto = Get-Content -LiteralPath $f.FullName -Raw
            if (-not $texto) { continue }

            foreach ($m in ([regex]::Matches($texto, 'kit tiene (\d+) comandos'))) {
                if ([int]$m.Groups[1].Value -ne $reales) {
                    $mal += "$($f.Name) dice $($m.Groups[1].Value) y hay $reales"
                }
            }
        }

        if ($mal.Count -gt 0) { throw ("Cuenta de comandos desfasada:`n  " + ($mal -join "`n  ")) }
        $mal.Count | Should Be 0
    }

    # portabilidad.md siguio diciendo que el formato del bundle iba por el 2 cuando
    # ya llevaba el 4 (con PHP y MariaDB), y lo contradecia unas lineas mas arriba.
    It "portabilidad.md dice hasta que formato de bundle lee Import-Env" {
        $m = Select-String -LiteralPath (Resolve-KitScript -Nombre 'Import-Env.ps1') -Pattern '^\s*\$SupportedManifest\s*=\s*(\d+)' | Select-Object -First 1
        $m | Should Not BeNullOrEmpty
        $doc = Get-Content -LiteralPath (Join-Path $KitRoot 'docs\portabilidad.md') -Raw
        $parrafo = [regex]::Match($doc, '(?s)`manifestVersion` es el formato.*?(\r?\n){2}').Value
        $parrafo | Should Not BeNullOrEmpty
        $citados = @([regex]::Matches($parrafo, '\*\*(\d+)\*\*') | ForEach-Object { [int]$_.Groups[1].Value })
        ($citados | Measure-Object -Maximum).Maximum | Should Be ([int]$m.Matches[0].Groups[1].Value)
    }

    # Cada comando lleva su ayuda (.SYNOPSIS, .DESCRIPTION...), y Get-Help no veia
    # NINGUNA: con "#Requires" en la primera linea, delante del bloque, PowerShell
    # no lo toma por ayuda. Tampoco si una linea del bloque empieza por punto y
    # letra (".php", "._pth"): la lee como una palabra clave que no existe y
    # descarta el bloque entero. La ayuda del menu (?77) es esta misma.
    # Y que se lee sin errores: un "$linea:" en un texto (PowerShell lo toma por un
    # ambito) rompio Setup-PhpEnv entero, y solo lo noto una prueba que lo usaba.
    It "todo comando se lee sin errores y tiene una ayuda que Get-Help sabe leer" {
        $mal = @()
        foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $KitRoot 'scripts'), (Join-Path $KitRoot 'tools') -Filter *.ps1 -File -Recurse)) {
            $tok = $null; $err = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tok, [ref]$err)
            if (@($err).Count) { $mal += "$($f.Name) (linea $($err[0].Extent.StartLineNumber): $($err[0].Message))"; continue }
            $h = $ast.GetHelpContent()
            if (-not $h -or -not "$($h.Synopsis)".Trim()) { $mal += $f.Name }
            elseif ("$($ast.ScriptRequirements.RequiredPSVersion)" -ne '5.1') { $mal += "$($f.Name) (sin su #Requires -Version 5.1)" }
        }
        $mal -join ', ' | Should Be ''
    }
}

Describe "La cabecera de los comandos (Write-KitTitulo)" {

    # Estaba copiada a mano 95 veces en 63 scripts (raya, titulo, raya), con dos
    # anchos y dos formas segun el script. Lo que sale tiene que ser lo de antes.
    Context "lo que escribe" {
        $script:Salida = @()
        Mock Write-Host { $script:Salida += "$ForegroundColor|$Object" }
        Mock Write-Log { $script:Salida += "LOG $Level|$Message" }

        It "en pantalla: raya de 44, el titulo con dos espacios y raya, en cian" {
            $script:Salida = @()
            Write-KitTitulo "PHP LISTO"
            ($script:Salida -join ' / ') | Should Be ('Cyan|' + ('=' * 44) + ' / Cyan|  PHP LISTO / Cyan|' + ('=' * 44))
        }

        It "otro color, otro color solo para el titulo, otro ancho y varias lineas" {
            $script:Salida = @()
            Write-KitTitulo "3 PRUEBA(S) FALLIDA(S)" -Color Red
            Write-KitTitulo "Todo correcto." -ColorTitulo Green -Ancho 48
            Write-KitTitulo "Uno", "Dos" -ColorTitulo Yellow
            ($script:Salida -join ' / ') | Should Be ('Red|' + ('=' * 44) + ' / Red|  3 PRUEBA(S) FALLIDA(S) / Red|' + ('=' * 44) +
                ' / Cyan|' + ('=' * 48) + ' / Green|  Todo correcto. / Cyan|' + ('=' * 48) +
                ' / Cyan|' + ('=' * 44) + ' / Yellow|  Uno / Yellow|  Dos / Cyan|' + ('=' * 44))
        }

        It "con -Registro, por Write-Log (con la hora, al registro) y de 40" {
            $script:Salida = @()
            Write-KitTitulo "MariaDB, sin admin" -Registro
            ($script:Salida -join ' / ') | Should Be ('LOG INFO|' + ('=' * 40) + ' / LOG INFO|  MariaDB, sin admin / LOG INFO|' + ('=' * 40))
            $script:Salida = @()
            Write-KitTitulo "Install-NoAdmin", "Instalacion sin permisos de admin" -Registro
            ($script:Salida -join ' / ') | Should Be ('LOG INFO|' + ('=' * 40) + ' / LOG INFO|  Install-NoAdmin / LOG INFO|  Instalacion sin permisos de admin / LOG INFO|' + ('=' * 40))
        }
    }

    It "ningun comando la escribe a mano" {
        $mal = @(Get-ChildItem -LiteralPath (Join-Path $KitRoot 'scripts'), (Join-Path $KitRoot 'tools') -Filter *.ps1 -File -Recurse |
            Select-String -Pattern '"={20,}"' | ForEach-Object { "$($_.Filename):$($_.LineNumber)" })
        $mal -join ', ' | Should Be ''
    }

    # 14 .bat escribian su propia cabecera (echo ====) antes de la del script: salia
    # dos veces, con dos textos distintos ("Que es una APK, sin instalarla" y "Que
    # es una APK (sin instalarla)"). Todos con el mismo codigo: lanzar su .ps1 y
    # guardar su codigo de salida antes de la pausa. Los comentarios pueden decir
    # que significa ese codigo en cada uno, pero no los de otro comando.
    It "ni ningun .bat de bin\: todos con el mismo codigo, y ninguno con el comentario de otro" {
        $plantilla = @('@echo off', 'powershell -ExecutionPolicy Bypass -File "%~dp0..\..\scripts\{0}\{1}.ps1" %*',
            'set "RC=%ERRORLEVEL%"', 'if not defined CRIISDEVKIT_NOPAUSE pause', 'exit /b %RC%') -join '|'
        $bats = @(Get-ChildItem -LiteralPath (Join-Path $KitRoot 'bin') -Filter *.bat -File -Recurse)
        $bats.Count | Should BeGreaterThan 60
        $mal = @(foreach ($b in $bats) {
            $codigo = @(Get-Content -LiteralPath $b.FullName | Where-Object { $_.Trim() -and $_ -notmatch '^\s*rem\b' }) -join '|'
            if ($codigo -cne ($plantilla -f $b.Directory.Name, $b.BaseName)) { "$($b.Name) (codigo)" }
            foreach ($m in [regex]::Matches((Get-Content -LiteralPath $b.FullName -Raw), '(?m)^rem .*?\b([A-Z][a-z]+-[A-Z][A-Za-z]+) sale con')) {
                if ($m.Groups[1].Value -ne $b.BaseName) { "$($b.Name) (habla de $($m.Groups[1].Value))" }
            }
        })
        $mal -join ', ' | Should Be ''
    }

    # Sin la del .bat, la del script es la unica: Start-AndroidLog no tenia otra.
    # Salvo los tres de PHP que pasan tal cual la salida de otro programa (artisan,
    # composer run, el log en vivo), que nunca la han llevado.
    It "todo comando de bin\ escribe la suya (salvo los tres que pasan la salida de otro programa)" {
        $sin = @(foreach ($b in Get-ChildItem -LiteralPath (Join-Path $KitRoot 'bin') -Filter *.bat -File -Recurse) {
            $ps1 = Join-Path $KitRoot "scripts\$($b.Directory.Name)\$($b.BaseName).ps1"
            if (-not (Select-String -LiteralPath $ps1 -Pattern '\bWrite-KitTitulo\b' -Quiet)) { $b.BaseName }
        })
        (@($sin | Sort-Object) -join ', ') | Should Be 'Start-PhpConsole, Start-PhpLog, Start-PhpScript'
    }

    # Los Setup y los Start de los runtimes de siempre tenian el titulo en ingles
    # ("Java (JDK) Environment Setup", "Gradle Environment"); los de despues, en
    # espanol. "Setup-Project" es un nombre: ese si.
    It "y ningun titulo en ingles" {
        $mal = @(Get-ChildItem -LiteralPath (Join-Path $KitRoot 'scripts'), (Join-Path $KitRoot 'tools') -Filter *.ps1 -File -Recurse |
            Select-String -Pattern 'Write-KitTitulo\b.*(?<!-)\b(Environment|Setup|Development)\b(?!-)' -CaseSensitive | ForEach-Object { "$($_.Filename):$($_.LineNumber)" })
        $mal -join ', ' | Should Be ''
    }
}
