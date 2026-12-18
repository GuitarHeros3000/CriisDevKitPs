#Requires -Version 5.1
<#
    Pruebas del menu (scripts\kit\Menu.ps1): las opciones por grupos, las
    pantallas y lo que hace cada cosa que se escribe en cada una.

    El script no se puede cargar: es el bucle, y se queda preguntando. Sus
    funciones estan en lib\menu\ (las carga lib\Menu.ps1), y se prueban esas,
    cargadas tal cual.
#>

$KitRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $KitRoot "lib\Common.ps1")
. (Join-Path $PSScriptRoot "Helpers.ps1")
# Al ambito del script, para que $script:MenuCodigo y los demas de las
# funciones y los de las pruebas sean los mismos (como en Menu.ps1).
. (Join-Path $KitRoot "lib\Menu.ps1")

$Ops = @(Get-Opciones)
$Grupos = @(Get-Grupos)
function Get-GrupoMenu { param([string]$Id) @($Grupos | Where-Object { $_.Id -eq $Id })[0] }

$RaizTmp = Join-Path ([IO.Path]::GetTempPath()) ("menu-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))

# Era un solo archivo de 1500 lineas y 55 funciones. Ahora Menu.ps1 es solo el
# bucle, y lib\Menu.ps1 carga sus partes de lib\menu\, como lib\Doctor.ps1. Una
# parte nueva que no este en su lista no se cargaria, y una funcion en dos
# partes valdria la que se cargue la ultima.
Describe "Menu: el bucle en Menu.ps1, lo demas en lib\menu\" {

    $cargador = Join-Path $KitRoot 'lib\Menu.ps1'
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($cargador, [ref]$null, [ref]$null)
    $bucle = @($ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.ForEachStatementAst] })[0]
    $lista = @($bucle.Condition.FindAll({ $args[0] -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true) | ForEach-Object Value | Where-Object { $_ -like '*.ps1' })

    It "lib\Menu.ps1 carga todas las partes de lib\menu\, y ninguna que no este" {
        $hay = @(Get-ChildItem -LiteralPath (Join-Path $KitRoot 'lib\menu') -Filter *.ps1 | ForEach-Object { $_.Name } | Sort-Object)
        $hay.Count | Should BeGreaterThan 5
        (@($lista | Sort-Object) -join ' ') | Should Be ($hay -join ' ')
    }

    It "el cargador no define nada suyo ni deja sus variables de paso" {
        @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)).Count | Should Be 0
        "$(Test-Path variable:parteMenu)|$(Test-Path variable:rutaMenu)" | Should Be 'False|False'
    }

    # Una funcion que se quedara en el script solo se podria probar sacandola con
    # el analizador de sintaxis, como antes.
    It "Menu.ps1 no define ninguna funcion, y cada una de lib\menu\ esta en una sola parte" {
        $menu = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-KitScript -Nombre 'Menu.ps1'), [ref]$null, [ref]$null)
        @($menu.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object { $_.Name }) -join ', ' | Should Be ''
        $vistas = @{}
        foreach ($p in Get-ChildItem -LiteralPath (Join-Path $KitRoot 'lib\menu') -Filter *.ps1) {
            $a = [System.Management.Automation.Language.Parser]::ParseFile($p.FullName, [ref]$null, [ref]$null)
            foreach ($f in $a.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
                if ($vistas.ContainsKey($f.Name)) { throw "$($f.Name) esta en $($vistas[$f.Name]) y en $($p.Name)" }
                $vistas[$f.Name] = $p.Name
            }
        }
        $vistas.Count | Should BeGreaterThan 50
    }

    It "sin una parte, el menu no arranca: lo dice" {
        $tmp = Join-Path $RaizTmp 'sin-parte'
        New-Item -ItemType Directory -Path (Join-Path $tmp 'lib\menu') -Force | Out-Null
        try {
            Copy-Item -LiteralPath $cargador -Destination (Join-Path $tmp 'lib')
            Copy-Item -Path (Join-Path $KitRoot 'lib\menu\*.ps1') -Destination (Join-Path $tmp 'lib\menu') -Exclude 'Ayuda.ps1'
            { & { . (Join-Path $tmp 'lib\Menu.ps1') } } | Should Throw 'Falta lib\menu\Ayuda.ps1'
        }
        finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

Describe "Menu: las opciones y los grupos" {

    It "cada opcion tiene su numero, y cada grupo su letra (que no es la t, la q ni la r)" {
        @($Ops | ForEach-Object { $_.Num } | Sort-Object -Unique).Count | Should Be $Ops.Count
        $letras = @($Grupos | ForEach-Object { $_.Letra })
        @($letras | Sort-Object -Unique).Count | Should Be $letras.Count
        @($letras | Where-Object { $_ -in @('t', 'q', 'r') }).Count | Should Be 0
    }

    # Un numero retirado (la 37) cuenta como ocupado: el de despues no se mueve.
    It "dentro de cada grupo los numeros van seguidos (con los retirados), y un grupo no se mete en el siguiente" {
        $retirados = @((Get-OpcionesRetiradas).Keys | ForEach-Object { [int]$_ })
        $antes = 0
        foreach ($g in $Grupos) {
            $n = @($Ops | Where-Object { $_.Grupo -eq $g.Id } | ForEach-Object { [int]$_.Num } | Sort-Object)
            $n = @($n + @($retirados | Where-Object { $_ -gt $n[0] -and $_ -lt $n[-1] }) | Sort-Object)
            "$($g.Id)=$($n.Count -gt 0)|$($n[-1] - $n[0] + 1 -eq $n.Count)|$($n[0] -gt $antes)" | Should Be "$($g.Id)=True|True|True"
            $antes = $n[-1]
        }
    }

    # El menu hace la unica pausa y le pasa CRIISDEVKIT_NOPAUSE al comando: un
    # .bat que pausara siempre volveria a dar dos pausas seguidas.
    It "todo .bat que lanza el menu tiene una sola pausa, la que se salta con CRIISDEVKIT_NOPAUSE" {
        $bats = @($Ops | Where-Object { $_.Bat } | ForEach-Object { $_.Bat }) + @(Get-RuntimeCatalog | ForEach-Object { "Start-$($_.Carpeta)Env.bat" })
        $mal = @()
        foreach ($b in ($bats | Sort-Object -Unique)) {
            $l = @(Get-Content -LiteralPath (Resolve-KitCommand -Nombre $b) | Where-Object { $_ -match '(?i)\bpause\b' -and $_ -notmatch '^\s*rem\b' })
            if ($l.Count -ne 1 -or $l[0] -notmatch '(?i)^\s*if not defined CRIISDEVKIT_NOPAUSE pause\s*$') { $mal += $b }
        }
        $mal -join ', ' | Should Be ''
    }

    It "un numero retirado no lo vuelve a usar ninguna opcion" {
        $usados = @($Ops | ForEach-Object { [string]$_.Num })
        @((Get-OpcionesRetiradas).Keys | Where-Object { $usados -contains $_ }) -join ',' | Should Be ''
        (Get-OpcionesRetiradas).Keys -contains '37' | Should Be $true
    }

    It "toda opcion es de un grupo que se ensena, o la 0" {
        $ids = @($Grupos | ForEach-Object { $_.Id }) + 'PRIMERO'
        @($Ops | Where-Object { $ids -notcontains $_.Grupo } | ForEach-Object { $_.Num }) -join ',' | Should Be ''
    }

    # Antes los numeros de una seccion tenian que ir seguidos (la pantalla iba por
    # numero, y una seccion partida salia dos veces). Ahora una opcion nueva lleva
    # el numero siguiente del grupo, y la pantalla la pone con las de su seccion.
    It "en la pantalla de cada grupo, cada seccion sale una sola vez (aunque sus numeros no vayan seguidos)" {
        foreach ($g in @($Grupos | Where-Object { $_.Id -ne 'INSTALAR' })) {
            $t = Get-MenuTexto (Get-PantallaGrupo -Grupo $g -Opciones $Ops -Estado @{})
            foreach ($s in @($Ops | Where-Object { $_.Grupo -eq $g.Id -and $_.Seccion } | ForEach-Object { $_.Seccion } | Sort-Object -Unique)) {
                "$($g.Id)/$s=$([regex]::Matches($t, "(?m)^   $([regex]::Escape($s))$").Count)" | Should Be "$($g.Id)/$s=1"
            }
        }
    }

    # Uno mal escrito solo se notaria al pulsarlo. Con el MISMO resolutor que usa
    # el menu al ejecutarlos: cuando la prueba miraba "raiz o bin" por su cuenta
    # no vio que el menu solo miraba la raiz.
    It "todos los .bat que invoca existen" {
        $bats = @($Ops | Where-Object { $_.Bat } | ForEach-Object { $_.Bat } | Sort-Object -Unique)
        $bats.Count | Should BeGreaterThan 40
        foreach ($b in $bats) { if (-not (Resolve-KitCommand -Nombre $b)) { throw "el menu invoca $b y no existe" } }
    }
}

Describe "Menu: las pantallas" {

    $estado = @{ python = '3.12'; java = $null }

    It "la principal: lo instalado, el 0 y una linea por grupo con su letra y sus numeros; sin las opciones" {
        $t = Get-MenuTexto (Get-PantallaMenu -Opciones $Ops -Grupos $Grupos -Estado $estado)
        $t | Should Match 'Instalado: python 3\.12'
        $t | Should Match '(?m)^     0  Empezar en un equipo nuevo$'
        $t | Should Match '(?m)^     a  Android +la app.* 60-77$'
        $t | Should Match '(?m)^     p  PHP +el proyecto.* 80-99$'
        $t | Should Match '(?m)^     i  Instalar +Python, Java, Node y 6 mas +1-9$'
        $t | Should Not Match 'Compilar y probar una app'
        # Cabe en una consola: eran 80 lineas.
        @($t -split "`n").Count | Should BeLessThan 26
        @($t -split "`n" | Where-Object { $_.Length -gt 66 }).Count | Should Be 0
    }

    It "sin nada instalado, lo dice" {
        Get-MenuTexto (Get-PantallaMenu -Opciones $Ops -Grupos $Grupos -Estado @{ python = $null }) | Should Match 'Instalado: nada todavia'
    }

    # Con todo instalado eran unas 150 columnas en una linea, y la consola la
    # partia a mitad de palabra.
    It "lo instalado, en lineas de 66 columnas como mucho, alineadas y sin partir ningun nombre" {
        $todo = @{ angular = '20'; dotnet = '8.0'; git = '2.47'; gradle = '8.14'; java = '8, 17, 21, 25'; maven = '3.9'; node = '22'
                   python = '3.12'; vscode = '1.95'; php = '8.3, 8.4'; android = '34, 36'; mariadb = '11.8 (en marcha)' }
        $lineas = @((Get-MenuTexto (Get-MenuLineasInstalado -Estado $todo)) -split "`n")
        $lineas.Count | Should BeGreaterThan 2
        @($lineas | Where-Object { $_.Length -gt 66 }).Count | Should Be 0
        $lineas[0] | Should Match '^   Instalado: \S'
        @($lineas | Select-Object -Skip 1 | Where-Object { $_ -notmatch '^ {14}\S' }).Count | Should Be 0
        # Todo, en orden, y cada uno entero en su linea.
        (@($lineas | ForEach-Object { $_.Substring(14) }) -join '   ') | Should Be ((@($todo.Keys | Sort-Object) | ForEach-Object { "$_ $($todo[$_])" }) -join '   ')
        # Y en la pantalla principal, igual.
        @((Get-MenuTexto (Get-PantallaMenu -Opciones $Ops -Grupos $Grupos -Estado $todo)) -split "`n" | Where-Object { $_.Length -gt 66 }).Count | Should Be 0
    }

    It "con poco instalado, una linea como antes (la del README no cambia)" {
        Get-MenuTexto (Get-MenuLineasInstalado -Estado @{ python = '3.12'; java = $null }) | Should Be '   Instalado: python 3.12'
    }

    It "lo del catalogo y lo demas (PHP, Android, MariaDB) juntos" {
        Mock Get-EstadoOtros { @{ php = '8.4'; mariadb = '11.8 (en marcha)' } }
        $e = Get-EstadoRuntimes
        "$($e.php)|$($e.mariadb)|$($e.ContainsKey('python'))" | Should Be '8.4|11.8 (en marcha)|True'
    }

    It "la de un grupo: solo las suyas, por secciones, y como volver" {
        $t = Get-MenuTexto (Get-PantallaGrupo -Grupo (Get-GrupoMenu 'ANDROID') -Opciones $Ops -Estado $estado)
        $t | Should Match 'CriisDevKit v.*>   Android'
        $t | Should Match '(?s)   La app\n    60  Compilar y probar una app.*\n\n   El telefono\n    65  Abrir el telefono.*\n\n   APK y Gradle\n.*    74  Limpiar la cache de Gradle'
        $t | Should Not Match 'Instalar PHP'
        $t | Should Match 'Intro  volver'
    }

    # Una opcion nueva lleva el numero siguiente del grupo, sin renumerar las de
    # antes; en la pantalla, con las de su seccion y no en una suelta al final
    # (la 75 salia en un segundo "El telefono" detras de APK y Gradle).
    It "las nuevas, con las de su seccion aunque su numero venga despues de otra" {
        $t = Get-MenuTexto (Get-PantallaGrupo -Grupo (Get-GrupoMenu 'ANDROID') -Opciones $Ops -Estado $estado)
        $t | Should Match '(?s)   La app\n(    6[0-4]  [^\n]+\n)+    76  Permisos de la app[^\n]*\n    77  Medir la app[^\n]*\n\n   El telefono\n(    (6[5-9]|7[01])  [^\n]+\n)+    75  Conectar un movil por Wi-Fi\n\n   APK y Gradle\n'
        ([regex]::Matches($t, '(?m)^   El telefono$')).Count | Should Be 1
        # En la de todas, sin secciones, siguen por numero.
        (Get-MenuTexto (Get-PantallaTodas -Opciones $Ops -Grupos $Grupos -Estado $estado)) | Should Match '(?s)    74  Limpiar la cache de Gradle\n    75  Conectar un movil por Wi-Fi\n    76  Permisos'
    }

    It "Instalar, en dos columnas y con lo instalado al lado" {
        Get-MenuTexto (Get-PantallaGrupo -Grupo (Get-GrupoMenu 'INSTALAR') -Opciones $Ops -Estado $estado) |
            Should Match '(?m)^     1  Python     \[3\.12\]\s+6  Maven$'
    }

    # Solo cuando ya se ejecuto alguna: las pantallas del README (sin ninguna)
    # no cambian.
    It "con una opcion ya ejecutada, todas las pantallas ofrecen la r; sin ninguna, no" {
        $o66 = @($Ops | Where-Object { $_.Num -eq 66 })[0]
        # El texto de cada pantalla (una cadena cada una: las lineas sueltas se juntarian).
        $textos = @(
            (Get-MenuTexto (Get-PantallaMenu -Opciones $Ops -Grupos $Grupos -Estado $estado -Ultima $o66))
            (Get-MenuTexto (Get-PantallaGrupo -Grupo (Get-GrupoMenu 'PHP') -Opciones $Ops -Estado $estado -Ultima $o66))
            (Get-MenuTexto (Get-PantallaTodas -Opciones $Ops -Grupos $Grupos -Estado $estado -Ultima $o66))
            (Get-MenuTexto (Get-PantallaBusqueda -Texto 'log' -Opciones $Ops -Grupos $Grupos -Ultima $o66)))
        $textos.Count | Should Be 4
        foreach ($t in $textos) { $t | Should Match '(?m)^     r  Repetir la 66 \(Captura o video de la pantalla\)$' }
        Get-MenuTexto (Get-PantallaMenu -Opciones $Ops -Grupos $Grupos -Estado $estado) | Should Not Match 'Repetir'
        # Un texto largo se corta: la principal cabe en 66 columnas.
        $largo = Get-MenuTexto (Get-PantallaMenu -Opciones $Ops -Grupos $Grupos -Estado $estado -Ultima @($Ops | Where-Object { $_.Num -eq 86 })[0])
        @($largo -split "`n" | Where-Object { $_.Length -gt 66 }).Count | Should Be 0
        $largo | Should Match '(?m)^     r  Repetir la 86 \(Consola del framework.*\)$'
    }

    It "todas: cada opcion una vez, y cada grupo con su letra" {
        $t = Get-MenuTexto (Get-PantallaTodas -Opciones $Ops -Grupos $Grupos -Estado $estado)
        foreach ($o in $Ops) { "$($o.Num)=$(([regex]::Matches($t, "(?m)(^|\s)$($o.Num)  $([regex]::Escape($o.Texto))")).Count)" | Should Be "$($o.Num)=1" }
        $t | Should Match '(?m)^   ANDROID   \(a\)$'
        # Sin los nombres de las secciones: junto al del grupo se confundian.
        $t | Should Not Match '(?m)^   La app$'
    }
}

Describe "Menu: PHP, Android y MariaDB en lo instalado" {

    # Carpetas de mentira, como las deja el kit; sin cargar las librerias.
    $w = Join-Path $RaizTmp ('otros-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
    $php = Join-Path $w 'Php'; $sdk = Join-Path $w 'Android\sdk'; $maria = Join-Path $w 'MariaDB'
    function Archivo { param([string]$Ruta) New-Item -ItemType Directory -Path (Split-Path -Parent $Ruta) -Force | Out-Null; [IO.File]::WriteAllText($Ruta, 'x') }

    It "sin nada, nada" {
        @((Get-EstadoOtros -Php $php -Sdk $sdk -MariaDb $maria).Keys).Count | Should Be 0
    }

    Context "instalados" {
        foreach ($f in 'php-8.4\php.exe', 'php-8.3\php.exe') { Archivo (Join-Path $php $f) }
        New-Item -ItemType Directory -Path (Join-Path $php 'php-7.4') -Force | Out-Null
        foreach ($d in 'platform-tools', 'platforms\android-36', 'platforms\android-34') { New-Item -ItemType Directory -Path (Join-Path $sdk $d) -Force | Out-Null }
        # 10.11 y 10.6: como texto saldrian al reves.
        foreach ($f in 'mariadb-10.11\bin\mariadbd.exe', 'mariadb-10.6\bin\mariadbd.exe') { Archivo (Join-Path $maria $f) }
        Mock Get-Process { @([PSCustomObject]@{ Path = 'C:\xampp\mysql\bin\mariadbd.exe' }) } -ParameterFilter { $Name -eq 'mariadbd' }

        It "las lineas de PHP (las que tienen php.exe), las plataformas de Android y las lineas de MariaDB, de menor a mayor" {
            $r = Get-EstadoOtros -Php $php -Sdk $sdk -MariaDb $maria
            "$($r.php)|$($r.android)|$($r.mariadb)" | Should Be '8.3, 8.4|34, 36|10.6, 10.11'
        }

        It "un SDK sin plataformas todavia: 'sdk'" {
            Remove-Item -LiteralPath (Join-Path $sdk 'platforms') -Recurse -Force
            (Get-EstadoOtros -Php $php -Sdk $sdk -MariaDb $maria).android | Should Be 'sdk'
        }
    }

    Context "MariaDB en marcha" {
        Mock Get-Process { @([PSCustomObject]@{ Path = (Join-Path $maria 'mariadb-10.11\bin\mariadbd.exe') }) } -ParameterFilter { $Name -eq 'mariadbd' }
        It "la del kit en marcha lo dice (otra, como la de XAMPP, no)" {
            (Get-EstadoOtros -Php $php -Sdk $sdk -MariaDb $maria).mariadb | Should Be '10.6, 10.11 (en marcha)'
        }
    }

    Remove-Item -LiteralPath $w -Recurse -Force -ErrorAction SilentlyContinue
}

Describe "Menu: al salir, si MariaDB sigue en marcha" {

    # Arranca en segundo plano y sigue aunque se cierre la ventana: al salir se
    # dice, y se ofrece pararla (con NO por defecto: no se para por sorpresa).
    Mock Write-Host { }

    Context "en marcha, y se contesta que si" {
        Mock Get-EstadoOtros { @{ mariadb = '11.8 (en marcha)' } }
        Mock Read-Host { 's' }
        Mock Invoke-KitBat { }
        It "la para como la 94 con 'p'" {
            Invoke-AvisoMariaDbAlSalir
            Assert-MockCalled Read-Host -Times 1 -Exactly -ParameterFilter { "$Prompt" -match 'La paro\? \[s/N\]$' }
            Assert-MockCalled Invoke-KitBat -Times 1 -Exactly -ParameterFilter { $Nombre -eq 'Start-MariaDB.bat' -and ($Argumentos -join ' ') -eq '-Parar' }
        }
    }

    Context "en marcha, e Intro" {
        Mock Get-EstadoOtros { @{ mariadb = '11.8 (en marcha)' } }
        Mock Read-Host { '' }
        Mock Invoke-KitBat { }
        It "se queda, y dice como pararla despues" {
            Invoke-AvisoMariaDbAlSalir
            Assert-MockCalled Invoke-KitBat -Times 0 -Exactly
            Assert-MockCalled Write-Host -ParameterFilter { "$Object" -match "Se queda en marcha\. Para pararla despues: opcion 94, 'p'" }
        }
    }

    Context "parada, o sin MariaDB" {
        Mock Read-Host { 's' }
        Mock Invoke-KitBat { }
        It "ni se pregunta" {
            Mock Get-EstadoOtros { @{ mariadb = '11.8' } }
            Invoke-AvisoMariaDbAlSalir
            Mock Get-EstadoOtros { @{ php = '8.4' } }
            Invoke-AvisoMariaDbAlSalir
            Assert-MockCalled Read-Host -Times 0 -Exactly
            Assert-MockCalled Invoke-KitBat -Times 0 -Exactly
        }
    }

    It "salir con la q lo mira antes de cerrar" {
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Menu.ps1') -Raw) | Should Match "if \(\`$e\.Accion -eq 'salir'\) \{ Invoke-AvisoMariaDbAlSalir; Write-Host `"`"; break \}"
    }
}

Describe "Menu: la ayuda de una opcion (?77)" {

    It "la saca del comando: su resumen, su descripcion, lo que admite y como se escribe en una consola" {
        $a = Get-AyudaComando -Bat 'Start-AndroidMeasure.bat'
        $a.Resumen[0] | Should Match '^Mide la app en el telefono'
        ($a.Descripcion -join ' ') | Should Match 'Arranque en frio'
        ($a.Parametros -join ' ') | Should Be '-Paquete -Veces -Fluidez -Segundos -Usb -Serie'
        $a.Ruta | Should Be '.\bin\start\Start-AndroidMeasure.bat'
        Get-AyudaComando -Bat 'No-Existe.bat' | Should BeNullOrEmpty
    }

    # Si un comando perdiera su ayuda (como pasaba a TODOS con el #Requires delante
    # del bloque), la opcion se quedaria sin ella sin que nadie lo notara.
    It "toda opcion que lanza un comando tiene su ayuda" {
        @($Ops | Where-Object { $_.Bat -and -not (Get-AyudaComando -Bat $_.Bat) } | ForEach-Object { $_.Num }) -join ',' | Should Be ''
    }

    It "la pantalla: la opcion, la ayuda, por consola (con sus argumentos fijos), lo que admite y como ejecutarla" {
        $t = Get-MenuTexto (Get-PantallaAyuda -Op @($Ops | Where-Object { $_.Num -eq 31 })[0] -Grupos $Grupos)
        $t | Should Match 'CriisDevKit v.*\?   que hace la 31'
        $t | Should Match '(?m)^    31  Diagnostico y reparar   \(Mantener, Ver como esta\)$'
        $t | Should Match '(?m)^   Por consola:  \.\\bin\\kit\\Doctor-Env\.bat -Fix$'
        $t | Should Match '(?m)^   Admite:  -SkipNetwork '
        @($t -split "`n" | Where-Object { $_ -match '^(   Admite:  | {12}-)' -and $_.Length -gt 66 }).Count | Should Be 0
        $t | Should Match '(?m)^     Intro  volver          31  ejecutarla$'
        # La 20 elige su comando al entrar: se dice asi.
        Get-MenuTexto (Get-PantallaAyuda -Op @($Ops | Where-Object { $_.Num -eq 20 })[0] -Grupos $Grupos) | Should Match 'Abre la consola de uno de los runtimes instalados'
    }

    It "la ? sola: todo lo que se puede escribir" {
        $t = Get-MenuTexto (Get-PantallaAyudaMenu)
        foreach ($k in '?60', 'log, apk', ' r ', ' t ', ' q ') { $t | Should Match ([regex]::Escape($k)) }
        # Y la principal la ofrece.
        Get-MenuTexto (Get-PantallaMenu -Opciones $Ops -Grupos $Grupos -Estado @{}) | Should Match '(?m)^     t  Todas las opciones     \?  Ayuda     q  Salir$'
    }

    It "despues de la ayuda, su numero la ejecuta; lo demas vuelve" {
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Menu.ps1') -Raw) |
            Should Match "if \(`"\`$\(Read-Host '   Opcion'\)`"\.Trim\(\) -ne `"\`$\(\`$e\.Opcion\.Num\)`"\) \{ continue \}\r?\n\s*\`$e = \[PSCustomObject\]@\{ Accion = 'opcion'; Opcion = \`$e\.Opcion \}"
    }
}

Describe "Menu: lo que se escribe" {

    function Eleccion { param([string]$T, [string]$V = '') Resolve-EleccionMenu -Texto $T -Vista $V -Opciones $Ops -Grupos $Grupos }

    It "Intro: en la principal se vuelve a pintar; en un grupo o en todas, se vuelve" {
        "$((Eleccion '').Accion)|$((Eleccion '  ').Accion)|$((Eleccion '' 'ANDROID').Accion)|$((Eleccion '' 'TODAS').Accion)" |
            Should Be 'nada|nada|volver|volver'
    }

    It "una letra abre su grupo, desde cualquier pantalla y en mayusculas o no" {
        $r = Eleccion 'a'
        "$($r.Accion)|$($r.Grupo.Id)" | Should Be 'grupo|ANDROID'
        (Eleccion ' P ' 'ANDROID').Grupo.Id | Should Be 'PHP'
    }

    It "un numero va directo a su opcion, desde cualquier pantalla" {
        $r = Eleccion '63'
        "$($r.Accion)|$($r.Opcion.Texto)" | Should Be 'opcion|Ver el registro de la app'
        (Eleccion '88' 'ANDROID').Opcion.Bat | Should Be 'Start-PhpTest.bat'
        (Eleccion '0').Opcion.Bat | Should Be 'Empezar.bat'
        (Eleccion '07').Opcion.Num | Should Be 7
    }

    It "?77 (o ? 77, o 77?) dice que hace una opcion, desde cualquier pantalla; ? sola, como se usa" {
        foreach ($t in '?77', '? 77', '77?', ' ?077 ') {
            $r = Eleccion $t 'PHP'
            "[$t] $($r.Accion)|$($r.Opcion.Num)" | Should Be "[$t] ayuda|77"
        }
        "$((Eleccion '?').Accion)|$((Eleccion 'ayuda' 'ANDROID').Accion)" | Should Be 'ayudamenu|ayudamenu'
        (Eleccion '?79').Mensaje | Should Be 'No hay opcion 79.'
        (Eleccion '?37').Mensaje | Should Match '^La 37 .*ya no esta en el menu'
    }

    It "r repite la ultima, desde cualquier pantalla" {
        "$((Eleccion 'r').Accion)|$((Eleccion ' R ' 'ANDROID').Accion)|$((Eleccion 'repetir' 'BUSCAR:log').Accion)" | Should Be 'repetir|repetir|repetir'
    }

    It "q sale y t las ensena todas" {
        "$((Eleccion 'q').Accion)|$((Eleccion 'Q' 'PHP').Accion)|$((Eleccion 'salir').Accion)|$((Eleccion 't').Accion)" |
            Should Be 'salir|salir|salir|todas'
    }

    It "lo que no existe: error, con el porque" {
        (Eleccion '79').Mensaje | Should Be 'No hay opcion 79.'
        # La 37 se fue del menu: quien se la sabe de memoria se entera de donde esta.
        $r = Eleccion '037'
        "$($r.Accion)|$($r.Mensaje)" | Should Match '^error\|La 37 .*ya no esta en el menu.*Update-Kit\.bat$'
        (Eleccion '999999999999999999999').Accion | Should Be 'error'
        (Eleccion ' x ').Mensaje | Should Be "'x' no es una opcion: una letra abre su grupo, un numero va a su opcion, y una palabra la busca (? = ayuda)."
        (Eleccion ' xyz ').Mensaje | Should Be "Nada con 'xyz'. Prueba con otra palabra (log, apk, proxy...), o con la t para verlas todas."
    }

    It "una palabra que encuentra algo busca, desde cualquier pantalla; y el nombre de un grupo lo abre" {
        $r = Eleccion ' log '
        "$($r.Accion)|$($r.Busqueda)" | Should Be 'buscar|log'
        (Eleccion 'apk' 'PHP').Accion | Should Be 'buscar'
        (Eleccion 'todas').Accion | Should Be 'todas'
        "$((Eleccion 'Android').Grupo.Id)|$((Eleccion 'php').Grupo.Id)" | Should Be 'ANDROID|PHP'
    }

    It "en una busqueda, Intro abre la unica que encontro; con varias, vuelve" {
        $r = Eleccion '' 'BUSCAR:logcat'
        "$($r.Accion)|$($r.Opcion.Num)" | Should Be 'opcion|63'
        (Eleccion '' 'BUSCAR:log').Accion | Should Be 'volver'
        (Eleccion '' 'BUSCAR:apk').Accion | Should Be 'volver'
    }
}

Describe "Menu: buscar una opcion escribiendo" {

    function Buscar { param([string]$T) (@(Find-OpcionesMenu -Texto $T -Opciones $Ops -Grupos $Grupos) | ForEach-Object { $_.Num }) -join ' ' }

    It "por su texto, por sus palabras de busqueda o por su comando" {
        # El de la app de Android y el del proyecto PHP.
        Buscar 'registro' | Should Be '63 92'
        Buscar 'logcat' | Should Be '63'
        Buscar 'apk' | Should Be '60 72 73'
        Buscar 'xdebug' | Should Be '85'
        Buscar 'proxy' | Should Be '24 33'
        Buscar 'java' | Should Be '2 23 24'
    }

    It "sin mayusculas ni tildes, todas las palabras, y por el principio de cada una" {
        Buscar "AN$([char]0xC1)LISIS" | Should Be '90'
        Buscar 'firmar apk' | Should Be '73'
        Buscar 'depur' | Should Be '61 85'
        Buscar 'stan' | Should Be ''
        Buscar 'Start-AndroidLog' | Should Be '63'
        Buscar 'red' | Should Be '33 68'
        Buscar 'php-cs-fixer' | Should Be '91'
        Buscar 'zzz' | Should Be ''
        Buscar '   ' | Should Be ''
    }

    It "el nombre del comando se parte por sus mayusculas (Start-AndroidApkInfo)" {
        @(Get-MenuPalabras 'Start-AndroidApkInfo') -join ' ' | Should Be 'start android apk info'
    }

    It "la pantalla: cada una con su grupo; con una sola, Intro la abre" {
        $t = Get-MenuTexto (Get-PantallaBusqueda -Texto 'apk' -Opciones $Ops -Grupos $Grupos)
        $t | Should Match "CriisDevKit v.*>   buscar 'apk'"
        $t | Should Match '(?m)^    72  Inspeccionar una APK \(sin instalar\) +Android$'
        $t | Should Match 'Intro  volver'
        Get-MenuTexto (Get-PantallaBusqueda -Texto 'logcat' -Opciones $Ops -Grupos $Grupos) | Should Match 'Intro  abrir la 63'
    }

    It "todas las opciones se encuentran por alguna palabra de su texto" {
        foreach ($o in $Ops) {
            $p = @(Get-MenuPalabras $o.Texto | Where-Object { $_.Length -ge 4 })[0]
            if (-not $p) { continue }
            # @() alrededor: en PowerShell 5.1 un [PSCustomObject] suelto no tiene .Count.
            "$($o.Num)=$(@(Find-OpcionesMenu -Texto $p -Opciones $Ops -Grupos $Grupos | Where-Object { $_.Num -eq $o.Num }).Count)" | Should Be "$($o.Num)=1"
        }
    }
}

Describe "Menu: lo que pregunta cada opcion y lo que ejecuta" {

    # Las funciones del menu ya estan cargadas arriba (todas). No volver a
    # cargarlas aqui: al acabar un Mock de una de ellas, Pester se llevaba
    # tambien la de fuera, y los Describe de despues ya no la encontraban.
    . (Join-Path $KitRoot 'lib\Android.ps1')
    . (Join-Path $KitRoot 'lib\Php.ps1')

    # En vez del comando, un .bat que hace lo mismo que los del kit (pasar %*
    # tal cual) a un .exe que apunta en un archivo que se ejecuto y con que
    # argumentos, uno por linea, como los recibe un programa de Windows (y
    # powershell -File). Un .bat que los leyera con %1 y shift partiria
    # "19.4326,-99.1332" por la coma, y los del kit no la parten. En un archivo y
    # no por la salida: asi no depende de como lo lance el menu.
    $dir = Join-Path $RaizTmp 'opciones'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    Add-Type -OutputAssembly (Join-Path $dir 'eco.exe') -OutputType ConsoleApplication -TypeDefinition @'
public static class EcoMenu { public static void Main(string[] a) {
    var f = System.Environment.GetEnvironmentVariable("ECO");
    System.IO.File.AppendAllText(f, "RUN\r\n");
    foreach (var x in a) System.IO.File.AppendAllText(f, "ARG " + x + "\r\n");
} }
'@
    $eco = Join-Path $dir 'eco.bat'
    [IO.File]::WriteAllText($eco, "@echo off`r`n`"%~dp0eco.exe`" %*`r`n")
    $ecoArch = Join-Path $dir 'eco.txt'
    # Lo que el menu y las librerias apuntan, aqui y no en el %LOCALAPPDATA% de
    # quien pasa las pruebas.
    $lad = Join-Path $dir 'lad'
    $PhpUltimoProyecto = Join-Path $dir 'fuera-php.txt'
    $AndroidUltimoProyecto = Join-Path $dir 'fuera-android.txt'

    # Lo que pregunta cada opcion va en su fila. Invoke-Opcion era un switch de
    # 300 lineas por nombre, y una opcion nueva se tocaba en dos sitios.
    It "Invoke-Opcion no sabe de ninguna opcion: sin switch" {
        # La de verdad, la de lib\menu\ (y no una de mentira de alguna prueba).
        $f = Get-Command -Name Invoke-Opcion -CommandType Function
        $f.ScriptBlock.File | Should Match '\\lib\\menu\\[^\\]+\.ps1$'
        @($f.ScriptBlock.Ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.SwitchStatementAst] }, $true)).Count | Should Be 0
    }

    It "cada opcion: sin argumentos, unos fijos o un bloque que los pregunta" {
        $mal = @($Ops | Where-Object {
            $a = $_.Argumentos
            -not ($null -eq $a -or $a -is [scriptblock] -or ($a -is [array] -and @($a | Where-Object { $_ -isnot [string] }).Count -eq 0))
        } | ForEach-Object { $_.Num })
        $mal -join ',' | Should Be ''
    }

    # Las que necesitan un telefono ya abierto lo dicen en su fila, y el menu
    # ofrece abrirlo si no hay ninguno. Una que hable con el telefono sin
    # decirlo fallaria con "abre el emulador", como antes.
    It "las opciones que trabajan con un telefono ya abierto lo dicen en su fila (-Telefono)" {
        @($Ops | Where-Object { $_.Telefono } | ForEach-Object { $_.Num }) -join ',' | Should Be '63,64,66,67,68,69,70,76,77'
        # Las que lo abren ellas no: 60-62 compilan y lo abren, y la 65 es abrirlo.
        $mal = @(foreach ($o in @($Ops | Where-Object { $_.Bat -like 'Start-Android*.bat' -and -not $_.Telefono -and $_.Num -notin @(60, 61, 62, 65) })) {
            if ((Get-Content -LiteralPath (Resolve-KitScript -Nombre ($o.Bat -replace '\.bat$', '.ps1')) -Raw) -match 'Resolve-AndroidDeviceSerie') { $o.Num }
        })
        $mal -join ',' | Should Be ''
    }

    # Con doble clic en Menu.bat (o en el Android.bat del paquete) la carpeta
    # actual es la del kit: la 41 y la 42 escribian alli el devenv.json, la 70
    # dejaba alli lo del telefono, y sin proyecto anterior la 85 y la 94 usaban
    # la carpeta del kit como si fuera el proyecto.
    It "ninguna pregunta ofrece la carpeta actual (desde el menu es la del kit)" {
        # El del kit entero (el bucle y sus partes de lib\menu\) y el del paquete.
        foreach ($t in @((Get-TextoDelMenu), (Get-Content -LiteralPath (Join-Path $KitRoot 'tools\paquete-android\Menu-Android.ps1') -Raw))) {
            $t | Should Not Match '(?i)vacio\s*=\s*(la\s+)?(carpeta\s+)?actual'
        }
    }

    Context "con las respuestas de cada caso" {
        $script:Respuestas = @(); $script:Avisos = @(); $script:BatPedido = $null; $script:Linea = $null
        Mock Read-Host { $r = @($script:Respuestas)[0]; $script:Respuestas = @($script:Respuestas | Select-Object -Skip 1); "$r" }
        # Lo que se dice en amarillo, y la linea "> comando argumentos" que se
        # ensena antes de ejecutar: el .bat de mentira no ve las comillas que
        # quedarian dentro de un argumento (%~1 las quita), esta linea si.
        Mock Write-Host { if ("$ForegroundColor" -eq 'Yellow') { $script:Avisos += "$Object" }; if ("$Object" -like '   > *') { $script:Linea = "$Object" } }
        Mock Resolve-KitCommand { $script:BatPedido = $Nombre; $eco }
        # Como si hubiera telefono: que no dependa de lo que este conectado al
        # equipo de quien pasa las pruebas (lo de sin telefono, mas abajo).
        Mock Test-FaltaTelefono { $false }
        # La lista de apps del telefono ('l' en la 69, 76 y 77): sin telefono de verdad.
        Mock Select-AppDelTelefono { 'com.elegida.app' }

        function Opcion { param([int]$Num, [string[]]$Contesta = @(), [hashtable]$Estado = @{}, [string]$UltimoAndroid, [string]$UltimoWifi, [string[]]$Avds = @(), [string]$UltimaVariante, [AllowEmptyCollection()][string[]]$Php)
            $script:Respuestas = @($Contesta); $script:Avisos = @(); $script:BatPedido = $null; $script:Linea = $null
            # Los PHP instalados (sus lineas), de mentira, en una carpeta de trabajo
            # aparte: los que haya en el equipo de quien pasa las pruebas no cuentan.
            # Las librerias que carga la opcion leen $WorkspaceRoot al cargarse.
            if ($PSBoundParameters.ContainsKey('Php')) {
                $WorkspaceRoot = Join-Path $RaizTmp ('ws-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
                foreach ($l in $Php) {
                    New-Item -ItemType Directory -Path (Join-Path $WorkspaceRoot "Php\php-$l") -Force | Out-Null
                    [IO.File]::WriteAllText((Join-Path $WorkspaceRoot "Php\php-$l\php.exe"), 'x')
                }
            }
            Remove-Item -LiteralPath $ecoArch -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $lad -Recurse -Force -ErrorAction SilentlyContinue
            # Telefonos virtuales de mentira: su .ini, que es lo que lee Get-AndroidAvds.
            foreach ($a in $Avds) {
                New-Item -ItemType Directory -Path (Join-Path $lad 'CriisDevKit\android-avd') -Force | Out-Null
                [IO.File]::WriteAllText((Join-Path $lad "CriisDevKit\android-avd\$a.ini"), "path=x")
            }
            if ($UltimoAndroid) {
                New-Item -ItemType Directory -Path (Join-Path $lad 'CriisDevKit') -Force | Out-Null
                [IO.File]::WriteAllText((Join-Path $lad 'CriisDevKit\android-proyecto.txt'), $UltimoAndroid)
            }
            if ($UltimoWifi) {
                New-Item -ItemType Directory -Path (Join-Path $lad 'CriisDevKit') -Force | Out-Null
                [IO.File]::WriteAllText((Join-Path $lad 'CriisDevKit\android-wifi.txt'), $UltimoWifi)
            }
            if ($UltimaVariante) {
                New-Item -ItemType Directory -Path (Join-Path $lad 'CriisDevKit') -Force | Out-Null
                [IO.File]::WriteAllText((Join-Path $lad 'CriisDevKit\android-variante.txt'), $UltimaVariante)
            }
            $op = @($Ops | Where-Object { $_.Num -eq $Num })[0]
            $antes = $env:LOCALAPPDATA
            try { $env:LOCALAPPDATA = $lad; $env:ECO = $ecoArch; Invoke-Opcion -Op $op -Estado $Estado | Out-Null }
            finally { $env:LOCALAPPDATA = $antes; Remove-Item Env:\ECO -ErrorAction SilentlyContinue }
            $lineas = @(if (Test-Path -LiteralPath $ecoArch) { Get-Content -LiteralPath $ecoArch })
            [PSCustomObject]@{
                Corrio   = ($lineas -contains 'RUN')
                Args     = (@($lineas | Where-Object { $_ -like 'ARG *' } | ForEach-Object { $_.Substring(4) }) -join '|')
                Bat      = $script:BatPedido
                Linea    = $script:Linea
                Avisos   = @($script:Avisos)
                Sobran   = @($script:Respuestas).Count
            }
        }

        # E: los argumentos con los que se ejecuta, o CANCELA (no se ejecuta
        # nada). Aviso: lo que se dice en amarillo al cancelar.
        $casos = @(
            @{ N = 0 }
            @{ N = 1;  R = @('') }
            @{ N = 1;  R = @('3.12');           E = '-PythonVersion|3.12' }
            @{ N = 8;  R = @('8');              E = '-Channel|8' }
            @{ N = 20; R = @('1');              Estado = @{ python = '3.12' }; Bat = 'Start-PythonEnv.bat' }
            @{ N = 20; R = @('');               Estado = @{ python = '3.12' }; E = 'CANCELA' }
            @{ N = 20;                          Estado = @{};                  E = 'CANCELA'; Aviso = 'No hay nada instalado que abrir' }
            @{ N = 21; R = @('1');              Estado = @{ python = '3.12, 3.11' }; E = '-Runtime|Python|-Version|3.12' }
            @{ N = 21; R = @('9');              Estado = @{ python = '3.12' }; E = 'CANCELA' }
            @{ N = 21;                          Estado = @{};                  E = 'CANCELA'; Aviso = 'No hay nada instalado que activar' }
            @{ N = 22; E = '-Off' }
            @{ N = 23 }
            @{ N = 24 }
            @{ N = 30 }
            @{ N = 31; E = '-Fix' }
            @{ N = 32; E = '-Report' }
            @{ N = 33; E = '-Red' }
            @{ N = 34 }
            @{ N = 35 }
            @{ N = 36; E = '-Apply' }
            @{ N = 38; R = @('');               E = '-Everything' }
            @{ N = 38; R = @('node');           E = '-Runtime|Node|-All' }
            # Tambien PHP, MariaDB y Android (con su propio -Quitar), y una errata no se ejecuta.
            @{ N = 38; R = @('PHP');            E = '-Runtime|Php|-All' }
            @{ N = 38; R = @('android');        E = '-Runtime|Android|-All' }
            @{ N = 38; R = @('mysql');          E = 'CANCELA'; Aviso = "'mysql' no es ninguno" }
            # Sin "vacio = la carpeta actual": desde el menu esa es la del kit.
            @{ N = 40; R = @('');               E = 'CANCELA' }
            @{ N = 40; R = @('C:\env');         E = '-Path|C:\env' }
            @{ N = 41; R = @('');               E = 'CANCELA' }
            @{ N = 41; R = @('"C:\mi proy"');   E = '-Save|-Path|C:\mi proy' }
            @{ N = 42; R = @('');               E = 'CANCELA' }
            @{ N = 42; R = @('C:\p');           E = '-Lock|-Path|C:\p' }
            @{ N = 43 }
            @{ N = 44; R = @('');               E = 'CANCELA' }
            @{ N = 44; R = @('C:\b.zip');       E = '-Path|C:\b.zip' }
            @{ N = 45; R = @('');               E = 'CANCELA' }
            @{ N = 45; R = @('"C:\mi proy"');   E = '-Path|C:\mi proy' }
            @{ N = 50; R = @('');               E = 'CANCELA' }
            @{ N = 50; R = @('C:\i.exe');       E = '-Path|C:\i.exe' }
            @{ N = 51; R = @('"C:\p\a.exe"');   E = '-App|C:\p\a.exe' }
            @{ N = 51; R = @('', '');           E = '-Version|2015-2022' }
            @{ N = 51; R = @('', '2013');       E = '-Version|2013' }
            @{ N = 51; R = @('', 'xx');         E = 'CANCELA'; Aviso = 'No conozco esa version' }
            @{ N = 52; R = @('');               E = 'CANCELA' }
            @{ N = 52; R = @('"C:\p\a.exe"');   E = '-Path|C:\p\a.exe' }
            @{ N = 53 }
            @{ N = 54; R = @('');               E = 'CANCELA' }
            @{ N = 54; R = @('5037');           E = '-Puerto|5037' }
            @{ N = 54; R = @('"C:\x y\a.txt"'); E = '-Archivo|C:\x y\a.txt' }
            @{ N = 60; R = @('');               E = 'CANCELA' }
            @{ N = 60; R = @('"C:\mi app"');    E = '-Path|C:\mi app' }
            @{ N = 61; R = @('C:\app');         E = '-Path|C:\app|-Depurar' }
            @{ N = 62; R = @('C:\app');         E = '-Path|C:\app|-Pruebas' }
            @{ N = 63 }
            @{ N = 64; R = @('') }
            @{ N = 64; R = @('s');              E = '-Completo' }
            @{ N = 65 }
            # Las acciones de una opcion: por su numero (Intro = la 1) o por su letra de antes.
            @{ N = 66; R = @('') }
            @{ N = 66; R = @('v', '');          E = '-Video' }
            @{ N = 66; R = @('V', '10');        E = '-Video|-Segundos|10' }
            @{ N = 66; R = @('2', 'diez');      E = '-Video' }
            @{ N = 66; R = @('3');              E = 'CANCELA'; Aviso = "'3' no es ninguna: del 1 al 2" }
            @{ N = 67; R = @('');               E = 'CANCELA' }
            @{ N = 67; R = @('"miapp://producto/42"'); E = '-Url|miapp://producto/42' }
            @{ N = 68; R = @('zz');             E = 'CANCELA'; Aviso = '.' }
            @{ N = 68; R = @('1');              E = (@((ConvertFrom-AndroidAjustesEleccion -Texto '1').Argumentos) -join '|') }
            @{ N = 68; R = @('10');             E = '-Bateria|15' }
            @{ N = 68; R = @('g', '19.4326,-99.1332'); E = '-Ubicacion|19.4326,-99.1332' }
            @{ N = 68; R = @('g', '');          E = 'CANCELA' }
            # La app, escrita (como antes) o despues; 'd' = solo sus datos.
            @{ N = 69; R = @('', '');           E = 'CANCELA' }
            @{ N = 69; R = @('com.a.b');        E = '-Desinstalar|-Paquete|com.a.b' }
            @{ N = 69; R = @('1', 'com.a.b');   E = '-Desinstalar|-Paquete|com.a.b' }
            @{ N = 69; R = @('d com.a.b');      E = '-Limpiar|-Paquete|com.a.b' }
            @{ N = 69; R = @('2', 'com.a.b');   E = '-Limpiar|-Paquete|com.a.b' }
            @{ N = 69; R = @('d', '');          E = 'CANCELA' }
            # 'l': de la lista de las instaladas en el telefono.
            @{ N = 69; R = @('l');              E = '-Desinstalar|-Paquete|com.elegida.app' }
            @{ N = 69; R = @('d l');            E = '-Limpiar|-Paquete|com.elegida.app' }
            @{ N = 69; R = @('2', 'l');         E = '-Limpiar|-Paquete|com.elegida.app' }
            @{ N = 70; R = @('', '');           E = 'CANCELA' }
            @{ N = 70; R = @('s');              E = '-Shell' }
            @{ N = 70; R = @('2');              E = '-Shell' }
            # Intro: a Descargas\CriisDevKit-Android (como las capturas a Imagenes), no a la carpeta del kit.
            @{ N = 70; R = @('/sdcard/x.txt', ''); E = "-Remoto|/sdcard/x.txt|-Local|$(Get-AndroidCarpetaTraidos)" }
            @{ N = 70; R = @('', '/sdcard/x.txt', '"C:\d d"'); E = '-Remoto|/sdcard/x.txt|-Local|C:\d d' }
            # La 71, por su numero en la lista (o por su nombre), detras o despues.
            @{ N = 71; R = @('') }
            @{ N = 71; R = @('b 2');            Avds = @('kit-api26', 'kit-api34'); E = '-Borrar|kit-api34' }
            @{ N = 71; R = @('borrar KIT-API26'); Avds = @('kit-api26', 'kit-api34'); E = '-Borrar|kit-api26' }
            @{ N = 71; R = @('2', '1');         Avds = @('kit-api26', 'kit-api34'); E = '-Borrar|kit-api26' }
            @{ N = 71; R = @('r 1', '2048');    Avds = @('kit-api26', 'kit-api34'); E = '-Rehacer|kit-api26|-Ram|2048' }
            @{ N = 71; R = @('r kit-api34', ''); Avds = @('kit-api26', 'kit-api34'); E = '-Rehacer|kit-api34' }
            @{ N = 71; R = @('3', 'kit-api34', '1024'); Avds = @('kit-api26', 'kit-api34'); E = '-Rehacer|kit-api34|-Ram|1024' }
            @{ N = 71; R = @('b 3');            Avds = @('kit-api26', 'kit-api34'); E = 'CANCELA'; Aviso = "'3' no es ninguno de la lista \(del 1 al 2\)" }
            @{ N = 71; R = @('b', '');          Avds = @('kit-api26');              E = 'CANCELA' }
            @{ N = 71; R = @('x 1');            Avds = @('kit-api26');              E = 'CANCELA'; Aviso = "'x 1' no es ninguna: del 1 al 3" }
            @{ N = 71; R = @('b 1');                                                E = 'CANCELA'; Aviso = 'no hay ningun telefono virtual' }
            @{ N = 72; R = @('');               E = 'CANCELA' }
            @{ N = 72; R = @('"C:\a b.apk"');   E = '-Apk|C:\a b.apk' }
            @{ N = 73; R = @('');               E = 'CANCELA' }
            @{ N = 73; R = @('C:\r.apk');       E = '-Apk|C:\r.apk' }
            @{ N = 74 }
            @{ N = 75; R = @('') }
            @{ N = 75; R = @('1', '192.168.1.20:37099', '123456', '41235'); E = '-Emparejar|192.168.1.20:37099|-Codigo|123456|-Conectar|41235' }
            @{ N = 75; R = @('1', '');          E = 'CANCELA' }
            @{ N = 75; R = @('2');              E = '-DesdeUsb' }
            @{ N = 75; R = @('D');              E = '-Desconectar' }
            @{ N = 75; R = @('3');              E = 'CANCELA'; Aviso = "'3' no es ninguna: 1, 2, d o Intro" }
            @{ N = 75; R = @('x');              E = 'CANCELA'; Aviso = "'x' no es ninguna" }
            @{ N = 76; R = @('');               E = 'CANCELA' }
            @{ N = 76; R = @('com.empresa.app', ''); E = '-Paquete|com.empresa.app' }
            @{ N = 76; R = @('com.empresa.app', 'q camara ubicacion'); E = '-Paquete|com.empresa.app|-Quitar|camara,ubicacion' }
            @{ N = 76; R = @('com.empresa.app', 'r'); E = '-Paquete|com.empresa.app|-Reiniciar' }
            @{ N = 76; R = @('com.empresa.app', 'q'); E = 'CANCELA'; Aviso = 'Di que permiso: q camara' }
            @{ N = 76; R = @('l', '');          E = '-Paquete|com.elegida.app' }
            @{ N = 77; R = @('');               E = 'CANCELA' }
            @{ N = 77; R = @('com.empresa.app', '', ''); E = '-Paquete|com.empresa.app' }
            @{ N = 77; R = @('com.empresa.app', '10', 's'); E = '-Paquete|com.empresa.app|-Veces|10|-Fluidez' }
            @{ N = 77; R = @('com.empresa.app', '50'); E = 'CANCELA'; Aviso = 'Entre 1 y 20 veces' }
            @{ N = 77; R = @('LISTA', '', '');  E = '-Paquete|com.elegida.app' }
            @{ N = 80; R = @('') }
            @{ N = 80; R = @('8.3');            E = '-PhpVersion|8.3' }
            @{ N = 80; R = @('ocho');           E = 'CANCELA'; Aviso = "'ocho' no es una linea de PHP" }
            @{ N = 81 }
            # Las de proyecto PHP, sin uno de la ultima vez: la carpeta hay que darla
            # (Intro no ejecuta nada). Con la de la ultima vez, en Php.Tests.
            @{ N = 82; R = @('', '');           E = 'CANCELA' }
            @{ N = 82; R = @('', 'C:\p');       E = '-Path|C:\p' }
            # Uno nuevo: el framework escrito aqui mismo (como antes) o despues.
            @{ N = 82; R = @('Laravel', '"C:\n n"'); E = '-Nuevo|laravel|-Path|C:\n n' }
            @{ N = 82; R = @('5', 'Symfony', 'C:\n'); E = '-Nuevo|symfony|-Path|C:\n' }
            @{ N = 82; R = @('laravel', '');    E = 'CANCELA' }
            # c = con una copia de paquetes (y la carpeta del proyecto); sin = sin la recordada.
            @{ N = 82; R = @('C', '"C:\otro\vendor"', 'C:\p'); E = '-Copia|C:\otro\vendor|-Path|C:\p' }
            @{ N = 82; R = @('c', '');          E = 'CANCELA' }
            @{ N = 82; R = @('c', 'C:\v', '');  E = 'CANCELA' }
            @{ N = 82; R = @('SIN', 'C:\p');    E = '-SinCopia|-Path|C:\p' }
            @{ N = 82; R = @('3', 'C:\p');      E = '-SinCopia|-Path|C:\p' }
            @{ N = 82; R = @('p', 'C:\p');      E = '-Preguntar|-Path|C:\p' }
            @{ N = 82; R = @('9');              E = 'CANCELA'; Aviso = "'9' no es ninguna: del 1 al 5" }
            # La 83: revisarlo es Intro y la carpeta (las dos preguntas de si o no de
            # antes son acciones). La carpeta escrita aqui mismo tambien vale.
            @{ N = 83; R = @('', '');           E = 'CANCELA' }
            @{ N = 83; R = @('', 'C:\p');       E = '-Path|C:\p|-Audit' }
            @{ N = 83; R = @('"C:\mi p"');      E = '-Path|C:\mi p|-Audit' }
            @{ N = 83; R = @('2', 'C:\p');      E = '-Path|C:\p' }
            # Poner las que falten cambia el PHP: no por defecto.
            @{ N = 83; R = @('3', 'C:\p');      E = '-Path|C:\p|-Audit|-Arreglar' }
            # d = deshacer lo que el kit adapto en su codigo (y despues, la carpeta).
            @{ N = 83; R = @('D', 'C:\p');      E = '-Deshacer|-Path|C:\p' }
            @{ N = 83; R = @('4', 'C:\p');      E = '-Deshacer|-Path|C:\p' }
            @{ N = 83; R = @('d', '');          E = 'CANCELA' }
            @{ N = 84; R = @('');               E = 'CANCELA' }
            @{ N = 84; R = @('C:\p', '');       E = '-Path|C:\p' }
            @{ N = 84; R = @('C:\p', '8080');   E = '-Path|C:\p|-Puerto|8080' }
            @{ N = 84; R = @('C:\p', 'ocho');   E = '-Path|C:\p' }
            @{ N = 85; R = @('');               E = 'CANCELA' }
            @{ N = 85; R = @('C:\p');           E = '-Path|C:\p' }
            @{ N = 86; R = @('');               E = 'CANCELA' }
            @{ N = 86; R = @('C:\p', '');       E = '-Path|C:\p' }
            @{ N = 86; R = @('C:\p', 'migrate --seed'); E = '-Path|C:\p|--|migrate|--seed' }
            @{ N = 87; R = @('');               E = 'CANCELA' }
            @{ N = 87; R = @('C:\p', 'test --filter X'); E = '-Path|C:\p|--|test|--filter|X' }
            @{ N = 88; R = @('');               E = 'CANCELA' }
            @{ N = 88; R = @('C:\p', '');       E = '-Path|C:\p' }
            @{ N = 88; R = @('C:\p', 's');      E = '-Path|C:\p|-Cobertura' }
            @{ N = 89; R = @('');               E = 'CANCELA' }
            @{ N = 89; R = @('C:\p');           E = '-Path|C:\p' }
            @{ N = 90; R = @('');               E = 'CANCELA' }
            @{ N = 90; R = @('C:\p', '5');      E = '-Path|C:\p|-Nivel|5' }
            @{ N = 91; R = @('');               E = 'CANCELA' }
            @{ N = 91; R = @('C:\p', 's');      E = '-Path|C:\p|-Arreglar' }
            @{ N = 91; R = @('C:\p', 'no');     E = '-Path|C:\p' }
            @{ N = 92; R = @('');               E = 'CANCELA' }
            @{ N = 92; R = @('C:\p', 's');      E = '-Path|C:\p|-Nivel|warning' }
            @{ N = 93 }
            @{ N = 94; R = @('') }
            @{ N = 94; R = @('P');              E = '-Parar' }
            @{ N = 94; R = @('6');              E = '-Parar' }
            @{ N = 94; R = @('c');              E = '-Consola' }
            @{ N = 94; R = @('b', '');          E = 'CANCELA' }
            @{ N = 94; R = @('b', 'C:\p', '');  E = '-CrearBase|-Path|C:\p|-EscribirEnv' }
            @{ N = 94; R = @('2', 'C:\p', 'n'); E = '-CrearBase|-Path|C:\p' }
            @{ N = 94; R = @('e', 'C:\p');      E = '-Exportar|-Path|C:\p' }
            @{ N = 94; R = @('I', '"C:\d d\v.sql"', 'C:\p'); E = '-Importar|C:\d d\v.sql|-Path|C:\p' }
            @{ N = 94; R = @('i', '');          E = 'CANCELA' }
            @{ N = 94; R = @('x');              E = 'CANCELA'; Aviso = "'x' no es ninguna: del 1 al 6" }
            # Con un PHP no pregunta en cual; con varios, Intro es el mas reciente. La
            # extension, escrita aqui mismo (como antes) o despues.
            @{ N = 95; R = @('phalcon');        Php = @('8.3');        E = '-Nombre|phalcon' }
            @{ N = 95; R = @('', 'Phalcon');    Php = @('8.3');        E = '-Nombre|phalcon' }
            @{ N = 95; R = @('2', 'Phalcon', '5.9.3', '', ''); Php = @('8.3', '8.4'); E = '-Nombre|phalcon|-Version|5.9.3|-PhpVersion|8.4' }
            @{ N = 95; R = @('2 phalcon', '5.9.3', '"C:\proy\mi api"'); Php = @('8.3', '8.4'); E = '-Nombre|phalcon|-Version|5.9.3|-Path|C:\proy\mi api' }
            @{ N = 95; R = @('pdo_pgsql', '8.3'); Php = @('8.4', '8.3'); E = '-Nombre|pdo_pgsql|-PhpVersion|8.3' }
            @{ N = 95; R = @('q phalcon', '8.3'); Php = @('8.3', '8.4'); E = '-Nombre|phalcon|-Quitar|-PhpVersion|8.3' }
            @{ N = 95; R = @('4', 'phalcon');   Php = @('8.3');        E = '-Nombre|phalcon|-Quitar' }
            @{ N = 95; R = @('l');              Php = @('8.3');        E = '-Lista' }
            @{ N = 95; R = @('', '');           Php = @('8.3');        E = 'CANCELA' }
            @{ N = 95; R = @('php-cs');         Php = @('8.3');        E = 'CANCELA'; Aviso = "'php-cs' no es un nombre de extension" }
            @{ N = 95; R = @('2', 'phalcon', 'cinco'); Php = @('8.3'); E = 'CANCELA'; Aviso = "'cinco' no es una version" }
            @{ N = 95; R = @('2', 'phalcon', ''); Php = @('8.3');      E = 'CANCELA' }
            @{ N = 95; R = @('phalcon');        Php = @();             E = 'CANCELA'; Aviso = 'No hay PHP instalado' }
            @{ N = 95; R = @('phalcon', '7.4'); Php = @('8.3', '8.4'); E = 'CANCELA'; Aviso = 'No hay PHP 7.4 instalado' }
            # Intro = ver con cual trabaja; fijarle una (la linea, escrita aqui mismo o despues); q = quitarla.
            @{ N = 96; R = @('', '');           Php = @('8.3', '8.4'); E = 'CANCELA' }
            @{ N = 96; R = @('', 'C:\p');       Php = @('8.3', '8.4'); E = '-Path|C:\p' }
            @{ N = 96; R = @('8.3', 'C:\p');    Php = @('8.3', '8.4'); E = '-Path|C:\p|-Version|8.3' }
            @{ N = 96; R = @('2', 'C:\p', '8.4'); Php = @('8.3', '8.4'); E = '-Path|C:\p|-Version|8.4' }
            @{ N = 96; R = @('Q', 'C:\p');      Php = @('8.3');        E = '-Path|C:\p|-Quitar' }
            # Mal escrita aqui mismo, no llega a pedir la carpeta.
            @{ N = 96; R = @('ocho');           Php = @('8.3');        E = 'CANCELA'; Aviso = "'ocho' no es una linea de PHP" }
            @{ N = 96; R = @('2', 'C:\p', 'ocho'); Php = @('8.3');     E = 'CANCELA'; Aviso = "'ocho' no es una linea de PHP" }
            # Intro = ver las suyas; un nombre = darle valor (lo pregunta el comando); c = cifrada; q = quitarla.
            @{ N = 97; R = @('', '');           E = 'CANCELA' }
            @{ N = 97; R = @('', 'C:\p');       E = '-Path|C:\p' }
            @{ N = 97; R = @('APP_CONFIG', 'C:\p'); E = '-Path|C:\p|-Nombre|APP_CONFIG' }
            @{ N = 97; R = @('2', 'C:\p', 'APP_CONFIG'); E = '-Path|C:\p|-Nombre|APP_CONFIG' }
            @{ N = 97; R = @('q APP_CONFIG', 'C:\p'); E = '-Path|C:\p|-Nombre|APP_CONFIG|-Quitar' }
            @{ N = 97; R = @('C MI_DATO', 'C:\p'); E = '-Path|C:\p|-Nombre|MI_DATO|-Secreta' }
            # Las de todos los proyectos: sin pedir la carpeta.
            @{ N = 97; R = @('L');              E = '-Lista' }
            # b = sus conexiones a base de datos (su config.json); b d = como estaba.
            @{ N = 97; R = @('B', 'C:\p');      E = '-Path|C:\p|-Conexiones' }
            @{ N = 97; R = @('b d', 'C:\p');    E = '-Path|C:\p|-Conexiones|-Deshacer' }
            @{ N = 97; R = @('7', 'C:\p');      E = '-Path|C:\p|-Conexiones|-Deshacer' }
            # Mal escrita aqui mismo, no llega a pedir la carpeta.
            @{ N = 97; R = @('APP-CONFIG');     E = 'CANCELA'; Aviso = "'APP-CONFIG' no vale como nombre de variable" }
            @{ N = 97; R = @('q PATH');         E = 'CANCELA'; Aviso = "'PATH' no vale como nombre de variable" }
            @{ N = 97; R = @('4', 'C:\p', 'PATH'); E = 'CANCELA'; Aviso = "'PATH' no vale como nombre de variable" }
            # Intro = las del proyecto; un servidor o su URL = darle credenciales; github; q; l; i.
            @{ N = 98; R = @('', '');           E = 'CANCELA' }
            @{ N = 98; R = @('', 'C:\p');       E = '-Path|C:\p' }
            @{ N = 98; R = @('https://Nexus.Ejemplo.com:443/repository/composer/'); E = '-Servidor|Nexus.Ejemplo.com:443' }
            @{ N = 98; R = @('3', 'repo.ejemplo.com'); E = '-Servidor|repo.ejemplo.com' }
            @{ N = 98; R = @('q nexus.ejemplo.com'); E = '-Servidor|nexus.ejemplo.com|-Quitar' }
            @{ N = 98; R = @('github');         E = '-Tipo|github' }
            @{ N = 98; R = @('q github');       E = '-Tipo|github|-Quitar' }
            @{ N = 98; R = @('6', 'github');    E = '-Tipo|github|-Quitar' }
            @{ N = 98; R = @('L');              E = '-Lista' }
            @{ N = 98; R = @('i');              E = '-Importar' }
            # p = probar los del proyecto (la carpeta hace falta).
            @{ N = 98; R = @('P', 'C:\p');      E = '-Probar|-Path|C:\p' }
            @{ N = 98; R = @('probar', '');     E = 'CANCELA' }
            @{ N = 98; R = @('no vale!');       E = 'CANCELA'; Aviso = "'no vale!' no es un servidor" }
            # Intro = levantarlos; a = agregar (carpeta y puerto); q; l; p.
            @{ N = 99; R = @('') }
            @{ N = 99; R = @('L');              E = '-Lista' }
            @{ N = 99; R = @('3');              E = '-Lista' }
            @{ N = 99; R = @('p');              E = '-Parar' }
            @{ N = 99; R = @('q', 'C:\p');      E = '-Quitar|-Path|C:\p' }
            @{ N = 99; R = @('a', 'C:\p', '8081', ''); E = '-Agregar|-Path|C:\p|-Puerto|8081' }
            # La interfaz: la web que llama a las APIs; d = dejarla como estaba.
            @{ N = 99; R = @('4', 'C:\web\dist', '8000', 's'); E = '-Agregar|-Path|C:\web\dist|-Puerto|8000|-Interfaz' }
            @{ N = 99; R = @('D');              E = '-Desapuntar' }
            @{ N = 99; R = @('s');              E = '-CambiarServidor' }
            @{ N = 99; R = @('8');              E = '-CambiarServidor' }
            # e = el estado de cada servicio, todo junto.
            @{ N = 99; R = @('E');              E = '-Estado' }
            @{ N = 99; R = @('2');              E = '-Estado' }
            @{ N = 99; R = @('estado');         E = '-Estado' }
            # r = reiniciar uno (sin nombre, lo pregunta el comando con la lista).
            @{ N = 99; R = @('r');              E = '-Reiniciar' }
            @{ N = 99; R = @('R api-uno');      E = '-Reiniciar|-Path|api-uno' }
            @{ N = 99; R = @('9 8081');         E = '-Reiniciar|-Path|8081' }
            @{ N = 99; R = @('a', 'C:\p', '');  E = 'CANCELA'; Aviso = 'Falta el puerto' }
            @{ N = 99; R = @('a', '');          E = 'CANCELA' }
            @{ N = 99; R = @('x');              E = 'CANCELA'; Aviso = "'x' no es ninguna: del 1 al 9" }
            @{ N = 99; R = @('0');              E = 'CANCELA'; Aviso = "'0' no es ninguna: del 1 al 9" }
        )
        # Cada Setup del catalogo: Intro es la ultima version, sin argumentos.
        $casos += @($Ops | Where-Object { $_.Grupo -eq 'INSTALAR' } | ForEach-Object { @{ N = $_.Num; R = @('') } })

        foreach ($c in $casos) {
            $esperado = if ($c.ContainsKey('E')) { $c.E } else { '' }
            $resp = @(if ($c.ContainsKey('R')) { $c.R })
            It "la $($c.N) con [$($resp -join '][')]: $(if ($esperado -eq 'CANCELA') { 'no ejecuta nada' } else { "'$esperado'" })" {
                $conPhp = @{}; if ($c.ContainsKey('Php')) { $conPhp.Php = @($c.Php) }
                $r = Opcion -Num $c.N -Contesta $resp -Estado $(if ($c.Estado) { $c.Estado } else { @{} }) -Avds @($(if ($c.Avds) { $c.Avds })) @conPhp
                # Que pregunto tantas veces como respuestas hay: ni una mas ni una menos.
                $r.Sobran | Should Be 0
                if ($esperado -eq 'CANCELA') {
                    "$($r.Corrio)|$($r.Bat)" | Should Be 'False|'
                    if ($c.Aviso) { ($r.Avisos -join ' ') | Should Match $c.Aviso }
                }
                else {
                    $op = @($Ops | Where-Object { $_.Num -eq $c.N })[0]
                    "$($r.Corrio)|$($r.Bat)|$($r.Args)" | Should Be "True|$(if ($c.Bat) { $c.Bat } else { $op.Bat })|$esperado"
                    # Las rutas copiadas del Explorador llegan entre comillas: al
                    # comando, sin ellas.
                    $r.Linea | Should Not Match '"'
                }
            }
        }

        # Con un ultimo proyecto de Android que ya compilo (de verdad, en una
        # carpeta temporal): la 72 propone la ultima APK y la 73 la release sin
        # firmar; Intro basta. Sin la release, la 73 vuelve a pedirla.
        It "la 72 y la 73 proponen la APK del ultimo proyecto" {
            $proy = Join-Path $dir 'proyecto android'
            foreach ($d in 'app\build\outputs\apk\debug', 'app\build\outputs\apk\release') { New-Item -ItemType Directory -Path (Join-Path $proy $d) -Force | Out-Null }
            [IO.File]::WriteAllText((Join-Path $proy 'app\build.gradle'), "plugins { id 'com.android.application' }`r`nandroid {`r`n}`r`n")
            $debug = Join-Path $proy 'app\build\outputs\apk\debug\app-debug.apk'
            $release = Join-Path $proy 'app\build\outputs\apk\release\app-release-unsigned.apk'
            [IO.File]::WriteAllBytes($release, [byte[]](1)); (Get-Item -LiteralPath $release).LastWriteTime = (Get-Date).AddMinutes(-10)
            [IO.File]::WriteAllBytes($debug, [byte[]](2))
            "$((Opcion -Num 72 -Contesta @('') -UltimoAndroid $proy).Args)|$($script:Respuestas.Count)" | Should Be "-Apk|$debug|0"
            (Opcion -Num 73 -Contesta @('') -UltimoAndroid $proy).Args | Should Be "-Apk|$release"
            Remove-Item -LiteralPath $release
            (Opcion -Num 73 -Contesta @('') -UltimoAndroid $proy).Corrio | Should Be $false
        }

        # Una app con varios sabores (product flavors): la 60, la 61 y la 62
        # preguntan cual, con el de la ultima vez por defecto. Con uno solo, o
        # sin sabores, no se pregunta (los casos de arriba).
        It "la 60, la 61 y la 62 preguntan el sabor si la app tiene varios" {
            $proy = Join-Path $dir 'app con sabores'
            New-Item -ItemType Directory -Path (Join-Path $proy 'app') -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $proy 'app\build.gradle'), "plugins { id 'com.android.application' }`r`nandroid {`r`n    productFlavors {`r`n        dev { }`r`n        prod { }`r`n    }`r`n}`r`n")
            "$((Opcion -Num 60 -Contesta @($proy, '')).Args)" | Should Be "-Path|$proy|-Variante|dev"
            "$((Opcion -Num 61 -Contesta @($proy, 'PROD')).Args)" | Should Be "-Path|$proy|-Variante|prod|-Depurar"
            "$((Opcion -Num 62 -Contesta @('', '') -UltimoAndroid $proy -UltimaVariante "$proy`tprod").Args)" | Should Be "-Path|$proy|-Variante|prod|-Pruebas"
            $mal = Opcion -Num 60 -Contesta @($proy, 'stage')
            "$($mal.Corrio)|$($mal.Sobran)" | Should Be 'False|0'
            ($mal.Avisos -join ' ') | Should Match "no tiene la variante 'stage': tiene dev, prod"
            # Con un sabor solo no hay nada que elegir.
            [IO.File]::WriteAllText((Join-Path $proy 'app\build.gradle'), "plugins { id 'com.android.application' }`r`nandroid {`r`n    productFlavors { dev { } }`r`n}`r`n")
            "$((Opcion -Num 60 -Contesta @($proy)).Args)" | Should Be "-Path|$proy"
        }

        # Con una conexion de antes, la 75 la ofrece como 3 (y la dice en la lista).
        It "la 75 ofrece volver a conectar a la ultima direccion" {
            (Opcion -Num 75 -Contesta @('3') -UltimoWifi '192.168.1.20:41235').Args | Should Be '-Conectar|192.168.1.20:41235'
            # Una que no es una direccion (el archivo tocado a mano) no se ofrece.
            (Opcion -Num 75 -Contesta @('3') -UltimoWifi 'basura').Corrio | Should Be $false
        }

        # La r: lo de la ultima vez, sin preguntar nada (ni una respuesta mas).
        It "repetir: la misma opcion con los mismos argumentos, sin preguntar" {
            Opcion -Num 66 -Contesta @('v', '10') | Out-Null
            "$($script:MenuUltima.Op.Num)|$($script:MenuUltima.Argumentos -join '|')" | Should Be '66|-Video|-Segundos|10'
            $script:Respuestas = @('no deberia leerse'); Remove-Item -LiteralPath $ecoArch -ErrorAction SilentlyContinue
            $antes = $env:LOCALAPPDATA
            try { $env:LOCALAPPDATA = $lad; $env:ECO = $ecoArch; Invoke-Opcion -Op $script:MenuUltima.Op -Estado @{} -Repetir $script:MenuUltima.Argumentos | Out-Null }
            finally { $env:LOCALAPPDATA = $antes; Remove-Item Env:\ECO -ErrorAction SilentlyContinue }
            @(Get-Content -LiteralPath $ecoArch | Where-Object { $_ -like 'ARG *' } | ForEach-Object { $_.Substring(4) }) -join '|' | Should Be '-Video|-Segundos|10'
            @($script:Respuestas).Count | Should Be 1
        }

        It "repetir la 20 abre el shell del mismo runtime; y una opcion cancelada no cuenta como la ultima" {
            Opcion -Num 20 -Contesta @('1') -Estado @{ python = '3.12' } | Out-Null
            $script:BatPedido = $null
            $antes = $env:LOCALAPPDATA
            try { $env:LOCALAPPDATA = $lad; $env:ECO = $ecoArch; Invoke-Opcion -Op $script:MenuUltima.Op -Estado @{ python = '3.12' } -Repetir $script:MenuUltima.Argumentos | Out-Null }
            finally { $env:LOCALAPPDATA = $antes; Remove-Item Env:\ECO -ErrorAction SilentlyContinue }
            $script:BatPedido | Should Be 'Start-PythonEnv.bat'
            Opcion -Num 44 -Contesta @('') | Out-Null
            $script:MenuUltima.Op.Num | Should Be 20
        }

        # La 20 decide su .bat al preguntar (el shell del runtime elegido). Sobre
        # una copia: si cambiara la fila, la lista del menu se quedaria con el
        # de la ultima vez.
        It "la 20 abre el shell elegido sin cambiar su fila en la lista del menu" {
            (Opcion -Num 20 -Contesta @('1') -Estado @{ python = '3.12' }).Bat | Should Be 'Start-PythonEnv.bat'
            @($Ops | Where-Object { $_.Num -eq 20 })[0].Bat | Should BeNullOrEmpty
        }

        It "todas las opciones salen en algun caso" {
            $probadas = @($casos | ForEach-Object { $_.N } | Sort-Object -Unique)
            @($Ops | Where-Object { $probadas -notcontains $_.Num } | ForEach-Object { $_.Num }) -join ',' | Should Be ''
        }
    }

    # Cada opcion con varias acciones las ensena numeradas; Intro = la 1. Las
    # letras de antes siguen valiendo y salen en gris: los mensajes del kit las
    # nombran ("la 99 y d").
    Context "las acciones de una opcion (Read-Accion)" {
        Mock Write-Host { $script:Pintado += ,@("$Object", "$ForegroundColor", [bool]$NoNewline) }
        Mock Read-Host { $script:Preguntado = "$Prompt"; $script:Contesta }
        $acciones = @(
            New-Accion 'Ver'
            New-Accion 'Una cosa mas larga' -Letras 'u', 'una' -Hacer { param($Resto) "una|$Resto" }
            New-Accion 'Otra' -Letras 'o' -Hacer { param($Resto) "otra|$Resto" }
            New-Accion 'Otra entera' -Letras 'o x' -Hacer { param($Resto) "otra entera|$Resto" }
        )
        function Elige { param($Texto, $Lista = $acciones) $script:Pintado = @(); $script:Contesta = $Texto; @(Read-Accion -Acciones $Lista) -join ',' }

        It "la lista: numeradas, a la misma columna; [Intro] en la primera y la letra de antes en gris; Intro = 1" {
            Elige '' | Should BeExactly ''
            $lineas = @(); $l = ''
            foreach ($p in $script:Pintado) { $l += $(if ($p[1] -eq 'DarkGray') { "{gris}$($p[0])" } else { $p[0] }); if (-not $p[2]) { $lineas += $l; $l = '' } }
            ($lineas -join "`n") | Should BeExactly (@(
                ''
                '    1  Ver               {gris}   [Intro]'
                '    2  Una cosa mas larga{gris}   (u)'
                '    3  Otra              {gris}   (o)'
                '    4  Otra entera       {gris}   (o x)'
            ) -join "`n")
            $script:Preguntado | Should BeExactly '   Que hacer [1]'
        }

        It "por su numero o su letra (sin mirar mayusculas); lo de detras va a la accion; la frase entera antes que su primera palabra" {
            Elige '2' | Should BeExactly 'una|'
            Elige '2 algo mas' | Should BeExactly 'una|algo mas'
            Elige 'U' | Should BeExactly 'una|'
            Elige 'una phalcon' | Should BeExactly 'una|phalcon'
            Elige 'o' | Should BeExactly 'otra|'
            # La frase entera es la letra: no le queda nada detras ('x' no es su resto).
            Elige 'O X' | Should BeExactly 'otra entera|'
            Elige 'o y' | Should BeExactly 'otra|y'
        }

        It "lo que no es ninguna no ejecuta nada y dice cuales hay; con una -Libre, lo demas es para ella" {
            foreach ($t in 'x', '5', '0', '-1', 'x 2') {
                { Elige $t } | Should Throw
                ($script:Pintado | Where-Object { $_[1] -eq 'Yellow' } | ForEach-Object { $_[0] }) -join '' | Should BeExactly "   '$t' no es ninguna: del 1 al 4 (Intro = 1)."
            }
            $libre = @((New-Accion 'Ver'), (New-Accion 'Escrito' -Libre -Hacer { param($Resto) "libre|$Resto" }), (New-Accion 'Quitar' -Letras 'q' -Hacer { param($Resto) "q|$Resto" }))
            Elige 'APP_CONFIG' $libre | Should BeExactly 'libre|APP_CONFIG'
            Elige 'C:\mi carpeta' $libre | Should BeExactly 'libre|C:\mi carpeta'
            Elige 'q APP_CONFIG' $libre | Should BeExactly 'q|APP_CONFIG'
            # Un numero que no esta no es para la libre.
            { Elige '7' $libre } | Should Throw
        }

        # Lo que hace cada accion se ejecuta desde Read-Accion y ve las variables
        # de la opcion por su nombre ($paquete en la 69, $avds en la 71): las de
        # Read-Accion no pueden llamarse como esas.
        It "sus variables empiezan por accion (y no tapan las de la opcion)" {
            $f = (Get-Command Read-Accion).ScriptBlock.Ast
            $asignadas = @($f.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true) | ForEach-Object { $_.Left.VariablePath.UserPath }) + @($f.FindAll({ param($n) $n -is [System.Management.Automation.Language.ForStatementAst] }, $true) | ForEach-Object { $_.Initializer.Left.VariablePath.UserPath })
            @($asignadas | Select-Object -Unique).Count | Should BeGreaterThan 5
            @($asignadas | Where-Object { $_ -cnotmatch '^accion[A-Z]' }) -join ',' | Should Be ''
            $paquete = 'de la opcion'
            Elige '2' @((New-Accion 'Ver'), (New-Accion 'Usar' -Hacer { $paquete })) | Should BeExactly 'de la opcion'
        }
    }
}

Describe "Menu: la principal dice el ultimo proyecto de Android y de PHP" {

    # Lo que usara Intro en la 60 o en las de PHP, a la vista antes de entrar:
    # para no compilar el que no era. En un %LOCALAPPDATA% de prueba.
    $dirU = Join-Path $RaizTmp 'ultimos'
    $android = Join-Path $dirU 'mi app android'
    $php = Join-Path $dirU 'tienda'
    New-Item -ItemType Directory -Path $android, $php -Force | Out-Null
    $ladU = Join-Path $dirU 'lad'
    New-Item -ItemType Directory -Path (Join-Path $ladU 'CriisDevKit') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $ladU 'CriisDevKit\android-proyecto.txt'), " $android `r`n")
    [IO.File]::WriteAllText((Join-Path $ladU 'CriisDevKit\php-proyecto.txt'), $php)
    function Principal { param($Proyectos) Get-MenuTexto (Get-PantallaMenu -Opciones $Ops -Grupos $Grupos -Estado @{} -Proyectos $Proyectos) }

    It "la carpeta apuntada, si sigue existiendo; si no, o sin archivo, nada (Get-KitCarpetaGuardada)" {
        Get-KitCarpetaGuardada -Archivo (Join-Path $ladU 'CriisDevKit\android-proyecto.txt') | Should Be $android
        $x = Join-Path $dirU 'apunta-a-nada.txt'
        [IO.File]::WriteAllText($x, (Join-Path $dirU 'se-fue'))
        Get-KitCarpetaGuardada -Archivo $x | Should BeNullOrEmpty
        Get-KitCarpetaGuardada -Archivo (Join-Path $dirU 'no-hay.txt') | Should BeNullOrEmpty
    }

    It "se leen de donde los apuntan sus librerias (Get-UltimosProyectos)" {
        $antes = $env:LOCALAPPDATA
        try { $env:LOCALAPPDATA = $ladU; $u = Get-UltimosProyectos } finally { $env:LOCALAPPDATA = $antes }
        "$($u.Android)|$($u.Php)" | Should Be "$android|$php"
    }

    It "la principal los ensena por su nombre, debajo de lo instalado; sin ninguno, nada" {
        Principal ([PSCustomObject]@{ Android = $android; Php = $php }) | Should Match '(?m)^   Instalado: nada todavia\n   Ultimo proyecto:  Android mi app android  PHP tienda$'
        Principal ([PSCustomObject]@{ Android = $null; Php = $php }) | Should Match '(?m)^   Ultimo proyecto:  PHP tienda$'
        Principal ([PSCustomObject]@{ Android = $null; Php = $null }) | Should Not Match 'Ultimo proyecto'
        Principal $null | Should Not Match 'Ultimo proyecto'
        # Dos nombres largos se cortan, a partes iguales: la principal cabe en 66.
        $largo = Principal ([PSCustomObject]@{ Android = 'C:\p\un-proyecto-de-nombre-larguisimo'; Php = 'C:\p\otro-proyecto-de-nombre-larguisimo' })
        @($largo -split "`n" | Where-Object { $_.Length -gt 66 }).Count | Should Be 0
        $largo | Should Match 'Android un-proyecto-\.\.\.  PHP otro-proyect\.\.\.'
        # Con uno solo hay sitio para mas: uno de 16 letras sale entero.
        Principal ([PSCustomObject]@{ Android = 'C:\p\miproyecto123456'; Php = $null }) | Should Match '(?m)^   Ultimo proyecto:  Android miproyecto123456$'
        $solo = Principal ([PSCustomObject]@{ Android = 'C:\p\un-proyecto-de-nombre-larguisimo-de-verdad-de-verdad'; Php = $null })
        @($solo -split "`n" | Where-Object { $_.Length -gt 66 }).Count | Should Be 0
    }

    It "de verdad: el menu los ensena al abrirse" {
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = $ladU; $env:CRIISDEVKIT_NOLOG = '1'
            $o = ("q`r`n") | & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Menu.ps1') 2>&1 | Out-String
        }
        finally { $env:LOCALAPPDATA = $antes }
        $o | Should Match 'Ultimo proyecto:  Android mi app android  PHP tienda'
    }
}

Describe "Menu: sin telefono abierto, ofrece abrir el emulador" {

    . (Join-Path $KitRoot 'lib\Android.ps1')

    It "Read-SiNo -SiPorDefecto: Intro es si; solo lo que empieza por n es no" {
        Mock Read-Host { $script:R }
        $r = foreach ($x in '', 's', 'si', 'x', 'n', 'No') { $script:R = $x; "$x=$(Read-SiNo -Prompt 'p' -SiPorDefecto)" }
        $r -join ' ' | Should Be '=True s=True si=True x=True n=False No=False'
    }

    Context "mirar si hay telefono" {
        $adbFalso = Join-Path $RaizTmp 'adb-falso\adb.exe'
        New-Item -ItemType Directory -Path (Split-Path -Parent $adbFalso) -Force | Out-Null
        [IO.File]::WriteAllText($adbFalso, 'no se ejecuta: Resolve-AndroidDeviceSerie va fingido')
        $script:Adb = $adbFalso; $script:Visto = $null
        Mock Get-AndroidAdbPath { $script:Adb }
        Mock Resolve-AndroidDeviceSerie { $script:Visto = "$env:ADB_MDNS|$Callado"; [PSCustomObject]@{ Serie = $null; Ninguno = $true } }

        It "ninguno: falta; con ADB_MDNS=0 mientras (sin aviso del cortafuegos), y callado" {
            $antes = $env:ADB_MDNS
            try {
                Remove-Item -LiteralPath Env:\ADB_MDNS -ErrorAction SilentlyContinue
                $script:Adb = $adbFalso
                Test-FaltaTelefono | Should Be $true
                $script:Visto | Should Be '0|True'
                Test-Path -LiteralPath Env:\ADB_MDNS | Should Be $false
            }
            finally { if ($null -ne $antes) { $env:ADB_MDNS = $antes } }
        }

        It "sin adb (Android sin instalar) no se sabe: no se pregunta, ya lo dira el comando" {
            $script:Adb = Join-Path $RaizTmp 'no-hay\adb.exe'; $script:Visto = $null
            Test-FaltaTelefono | Should Be $false
            $script:Visto | Should BeNullOrEmpty
        }
    }

    Context "una opcion que necesita el telefono" {
        $dirT = Join-Path $RaizTmp 'sin-telefono'
        New-Item -ItemType Directory -Path $dirT -Force | Out-Null
        $bien = Join-Path $dirT 'bien.bat'; [IO.File]::WriteAllText($bien, "@echo off`r`nexit /b 0")
        $mal = Join-Path $dirT 'mal.bat'; [IO.File]::WriteAllText($mal, "@echo off`r`nexit /b 1")
        $script:Falta = $true; $script:Emulador = $bien; $script:Bats = @(); $script:Respuestas = @(); $script:Lineas = @()
        Mock Test-FaltaTelefono { $script:Falta }
        Mock Resolve-KitCommand { $script:Bats += $Nombre; if ($Nombre -eq 'Start-AndroidEmulator.bat') { $script:Emulador } else { $bien } }
        Mock Read-Host { $r = @($script:Respuestas)[0]; $script:Respuestas = @($script:Respuestas | Select-Object -Skip 1); "$r" }
        Mock Write-Host { $script:Lineas += "$Object" }
        function Opcion { param([int]$Num, [string[]]$Contesta = @(), [bool]$Falta = $true, [string]$Emulador = $bien)
            $script:Falta = $Falta; $script:Emulador = $Emulador; $script:Bats = @(); $script:Respuestas = @($Contesta); $script:Lineas = @()
            $antes = $env:LOCALAPPDATA
            try { $env:LOCALAPPDATA = $dirT; Invoke-Opcion -Op @($Ops | Where-Object { $_.Num -eq $Num })[0] -Estado @{} | Out-Null }
            finally { $env:LOCALAPPDATA = $antes }
            "$($script:Bats -join ',')|$(@($script:Respuestas).Count)"
        }

        It "Intro (si): abre el telefono y sigue con la opcion" {
            Opcion -Num 63 -Contesta @('') | Should Be 'Start-AndroidEmulator.bat,Start-AndroidLog.bat|0'
            ($script:Lineas -join ' ') | Should Match 'No hay ningun telefono abierto.*Termino bien'
        }

        It "primero el telefono y despues lo que pregunta la opcion" {
            Opcion -Num 66 -Contesta @('', 'v', '10') | Should Be 'Start-AndroidEmulator.bat,Start-AndroidCapture.bat|0'
        }

        It "n: no abre nada, no ejecuta la opcion, y vuelve sin pausa" {
            Opcion -Num 63 -Contesta @('n') | Should Be '|0'
            $script:MenuPausa | Should Be $false
        }

        It "si el telefono no se abre, la opcion no se ejecuta, y lo dice" {
            Opcion -Num 63 -Contesta @('') -Emulador $mal | Should Be 'Start-AndroidEmulator.bat|0'
            ($script:Lineas -join ' ') | Should Match 'Termino con error \(codigo 1\)'
            $script:MenuPausa | Should Be $true
        }

        It "con telefono, o en una opcion que no lo necesita, ni se pregunta" {
            Opcion -Num 63 -Falta $false | Should Be 'Start-AndroidLog.bat|0'
            Opcion -Num 65 | Should Be 'Start-AndroidEmulator.bat|0'
        }
    }
}

Describe "Menu: la 69 propone la app del ultimo proyecto" {

    # El paquete sale de leer la APK con aapt, que aqui no hay: se finge. Las
    # preguntas de la 69 se ejecutan solas (sin Invoke-Opcion, que cargaria las
    # librerias de nuevo y taparia lo fingido).
    . (Join-Path $KitRoot 'lib\Android.ps1')
    $op = @($Ops | Where-Object { $_.Num -eq 69 })[0]
    $script:Respuestas = @(); $script:Preguntas = @()
    Mock Read-Host { $script:Preguntas += "$Prompt"; $r = @($script:Respuestas)[0]; $script:Respuestas = @($script:Respuestas | Select-Object -Skip 1); "$r" }
    Mock Write-Host { }
    Mock Get-AndroidPaqueteDelProyecto { 'com.ultimo.app' }
    function Pregunta69 { param([string[]]$Contesta) $script:Respuestas = @($Contesta); $script:Preguntas = @(); (@(& $op.Argumentos $op @{}) -join '|') }

    It "Intro e Intro la quita, 'd' e Intro borra sus datos, y otra app sigue valiendo" {
        Pregunta69 '', '' | Should Be '-Desinstalar|-Paquete|com.ultimo.app'
        $script:Preguntas[1] | Should Match '\[com\.ultimo\.app\]$'
        Pregunta69 'd', '' | Should Be '-Limpiar|-Paquete|com.ultimo.app'
        Pregunta69 'd com.otra.app' | Should Be '-Limpiar|-Paquete|com.otra.app'
        Pregunta69 'com.otra.app' | Should Be '-Desinstalar|-Paquete|com.otra.app'
        @($script:Respuestas).Count | Should Be 0
    }
}

Describe "Menu: la app de una lista del telefono (69, 76 y 77)" {

    # Las funciones de adb se fingen: aqui no hay telefono. lib\Android.ps1, para
    # tener que fingir (y Get-AndroidAppsDelUsuario de verdad, mas abajo).
    . (Join-Path $KitRoot 'lib\Android.ps1')
    $adbFalso = Join-Path $RaizTmp ('adb-' + [Guid]::NewGuid().ToString('N').Substring(0, 6) + '\adb.exe')
    New-Item -ItemType Directory -Path (Split-Path -Parent $adbFalso) -Force | Out-Null
    [IO.File]::WriteAllText($adbFalso, 'x')
    $script:Respuestas = @(); $script:Mdns = 'sin mirar'
    Mock Read-Host { $r = @($script:Respuestas)[0]; $script:Respuestas = @($script:Respuestas | Select-Object -Skip 1); "$r" }
    Mock Write-Host { }
    Mock Get-AndroidAdbPath { $adbFalso }
    function Elegir { param([string[]]$Contesta) $script:Respuestas = $Contesta; Select-AppDelTelefono }

    # Las tres preguntan la app igual (Codigo 4): antes, cada una a su manera.
    It "la 69, la 76 y la 77 la preguntan con Read-PaqueteAndroid, y ninguna por su cuenta" {
        $textos = @(
            "$(@($Ops | Where-Object { $_.Num -eq 69 })[0].Argumentos)"
            "$(@($Ops | Where-Object { $_.Num -eq 77 })[0].Argumentos)"
            (Get-Command -Name Read-OpcionPermisosAndroid -CommandType Function).Definition)
        foreach ($t in $textos) { "$($t -match 'Read-PaqueteAndroid')|$($t -match "Read-Texto -Prompt 'App'")" | Should Be 'True|False' }
    }

    Context "con apps en el telefono" {
        Mock Resolve-AndroidDeviceSerie { $script:Mdns = "$env:ADB_MDNS"; [PSCustomObject]@{ Serie = 'emulator-5554'; Motivo = $null } }
        Mock Get-AndroidAppsDelUsuario { @('com.a.uno', 'com.b.dos') }

        It "se elige por su numero, del telefono que usara el comando, y sin el aviso del cortafuegos (ADB_MDNS=0, y como estaba)" {
            $antes = $env:ADB_MDNS; $env:ADB_MDNS = 'mio'
            try {
                Elegir '2' | Should Be 'com.b.dos'
                "$($script:Mdns)|$env:ADB_MDNS" | Should Be '0|mio'
            }
            finally { if ($null -eq $antes) { Remove-Item Env:\ADB_MDNS -ErrorAction SilentlyContinue } else { $env:ADB_MDNS = $antes } }
            Assert-MockCalled Get-AndroidAppsDelUsuario -Scope It -ParameterFilter { $Serie -eq 'emulator-5554' -and $Adb -eq $adbFalso }
            Assert-MockCalled Write-Host -Scope It -ParameterFilter { "$Object" -eq '     2  com.b.dos' }
        }

        It "Intro, o un numero que no esta: no se ejecuta nada" {
            { Elegir '' } | Should Throw
            { Elegir '9' } | Should Throw
            Assert-MockCalled Write-Host -Scope It -ParameterFilter { "$Object" -match "'9' no es ninguna de la lista" }
        }
    }

    Context "sin telefono, o sin apps" {
        It "lo dice, y no se ejecuta nada" {
            Mock Resolve-AndroidDeviceSerie { [PSCustomObject]@{ Serie = $null; Motivo = 'No hay ningun telefono abierto.' } }
            { Elegir '1' } | Should Throw
            Assert-MockCalled Write-Host -Scope It -ParameterFilter { "$Object" -match 'No hay ningun telefono abierto' }
            Mock Resolve-AndroidDeviceSerie { [PSCustomObject]@{ Serie = 'emulator-5554'; Motivo = $null } }
            Mock Get-AndroidAppsDelUsuario { @() }
            { Elegir '1' } | Should Throw
            Assert-MockCalled Write-Host -Scope It -ParameterFilter { "$Object" -match 'no hay ninguna app instalada aparte de las del sistema' }
        }
    }

    It "las apps del usuario: lo que dice pm list packages -3, por orden y sin repetir" {
        (Get-AndroidAppsDelUsuario -Salida "package:com.b.dos`r`npackage:com.a.uno`r`n`r`nWARNING: linker: algo`r`npackage:com.a.uno`r`n") -join ' ' | Should Be 'com.a.uno com.b.dos'
        @(Get-AndroidAppsDelUsuario -Salida '').Count | Should Be 0
    }

    Context "lo que se le pide al telefono" {
        Mock Invoke-NativeCommand { [PSCustomObject]@{ Output = 'package:com.a.uno'; ExitCode = 0 } }
        It "pm list packages -3: solo las que no son del sistema, del telefono elegido" {
            (Get-AndroidAppsDelUsuario -Adb 'C:\sdk\adb.exe' -Serie 'emulator-5554') -join ' ' | Should Be 'com.a.uno'
            Assert-MockCalled Invoke-NativeCommand -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'C:\sdk\adb.exe' -and ($Arguments -join ' ') -eq '-s emulator-5554 shell pm list packages -3' }
        }
    }
}

Describe "Menu: Ctrl+C es para el comando, no para el menu" {

    # Antes, Ctrl+C para cortar el registro o el servidor de PHP paraba tambien
    # el menu, y Menu.bat preguntaba dos veces antes de cerrar la ventana.
    # Comprobado de verdad, en una consola aparte y con Ctrl+C de verdad; aqui,
    # las piezas.
    Initialize-MenuCtrlC

    It "el manejador se queda con Ctrl+C solo mientras corre un comando, y lo apunta" {
        try {
            [CriisDevKitMenuCtrlC]::Activo = $false; [CriisDevKitMenuCtrlC]::Visto = $false
            # Fuera de un comando lo deja pasar: Ctrl+C en el menu sale, como siempre.
            "$([CriisDevKitMenuCtrlC]::Atender(0))|$([CriisDevKitMenuCtrlC]::Visto)" | Should Be 'False|False'
            [CriisDevKitMenuCtrlC]::Activo = $true
            "$([CriisDevKitMenuCtrlC]::Atender(0))|$([CriisDevKitMenuCtrlC]::Atender(1))|$([CriisDevKitMenuCtrlC]::Visto)" | Should Be 'True|True|True'
            # Cerrar la ventana o apagar el equipo siguen su curso.
            [CriisDevKitMenuCtrlC]::Atender(2) | Should Be $false
        }
        finally { [CriisDevKitMenuCtrlC]::Activo = $false; [CriisDevKitMenuCtrlC]::Visto = $false }
    }

    It "el Menu.bat que se cierra es el que lanzo el menu (cmd /c), nunca una terminal" {
        Test-LanzadoPorMenuBat -Linea 'C:\WINDOWS\system32\cmd.exe /c ""C:\kit\Menu.bat" "' | Should Be $true
        Test-LanzadoPorMenuBat -Linea '"C:\Windows\system32\cmd.exe" /c "C:\Marks & Spencer\CriisDevKitPs\Menu.bat" -Once' | Should Be $true
        Test-LanzadoPorMenuBat -Linea '"C:\WINDOWS\system32\cmd.exe"' | Should Be $false
        Test-LanzadoPorMenuBat -Linea 'cmd.exe /k "C:\kit\Menu.bat"' | Should Be $false
        Test-LanzadoPorMenuBat -Linea 'cmd.exe /c ""C:\kit\Empezar.bat" "' | Should Be $false
        Test-LanzadoPorMenuBat -Linea '' | Should Be $false
    }

    Context "al salir del menu" {
        $script:Padre = $null; $script:Parado = $null
        Mock Get-CimInstance { if ("$Filter" -eq "ProcessId=$PID") { [PSCustomObject]@{ ParentProcessId = 4242 } } else { $script:Padre } }
        Mock Stop-Process { $script:Parado = $Id }
        function Salir { param([bool]$Visto, $Padre)
            $script:Padre = $Padre; $script:Parado = $null
            [CriisDevKitMenuCtrlC]::Visto = $Visto
            try { Close-MenuBat } finally { [CriisDevKitMenuCtrlC]::Visto = $false }
            $script:Parado
        }
        $menuBat = [PSCustomObject]@{ Name = 'cmd.exe'; ProcessId = 4242; CommandLine = 'C:\WINDOWS\system32\cmd.exe /c ""C:\kit\Menu.bat" "' }

        It "sin ningun Ctrl+C no toca nada: Menu.bat acaba solo" {
            Salir -Visto $false -Padre $menuBat | Should BeNullOrEmpty
        }

        It "con alguno, cierra el Menu.bat que lo lanzo (si no, preguntaria al salir)" {
            Salir -Visto $true -Padre $menuBat | Should Be 4242
        }

        It "y nada si lo lanzo otra cosa" {
            Salir -Visto $true -Padre ([PSCustomObject]@{ Name = 'powershell.exe'; ProcessId = 4242; CommandLine = 'powershell.exe -File Menu.ps1' }) | Should BeNullOrEmpty
            Salir -Visto $true -Padre ([PSCustomObject]@{ Name = 'cmd.exe'; ProcessId = 4242; CommandLine = '"C:\WINDOWS\system32\cmd.exe"' }) | Should BeNullOrEmpty
        }
    }

    Context "una opcion de verdad" {
        # En vez del .bat, un .ps1: corre en este mismo proceso, y puede mirar
        # el manejador mientras el menu lo ejecuta.
        $dirC = Join-Path $RaizTmp 'ctrlc'
        New-Item -ItemType Directory -Path $dirC -Force | Out-Null
        $espia = Join-Path $dirC 'espia.ps1'
        $falla = Join-Path $dirC 'falla.ps1'
        $visto = Join-Path $dirC 'visto.txt'
        [IO.File]::WriteAllText($espia, "[IO.File]::WriteAllText('$($visto.Replace("'", "''"))', [string][CriisDevKitMenuCtrlC]::Activo)")
        [IO.File]::WriteAllText($falla, "throw 'el comando revento'")
        $script:Comando = $espia
        Mock Resolve-KitCommand { $script:Comando }
        Mock Write-Host { }
        $op = @($Ops | Where-Object { $_.Num -eq 30 })[0]

        It "mientras corre el comando, Ctrl+C es suyo; al acabar, otra vez del menu" {
            $script:Comando = $espia
            Invoke-Opcion -Op $op -Estado @{} | Out-Null
            [IO.File]::ReadAllText($visto) | Should Be 'True'
            [CriisDevKitMenuCtrlC]::Activo | Should Be $false
        }

        It "tambien si el comando revienta" {
            $script:Comando = $falla
            { Invoke-Opcion -Op $op -Estado @{} | Out-Null } | Should Throw 'revento'
            [CriisDevKitMenuCtrlC]::Activo | Should Be $false
        }
    }
}

Describe "Menu: una sola pausa, y como acabo el comando" {

    Initialize-MenuCtrlC

    Context "con un comando de mentira" {
        # Un .ps1 en vez del .bat: corre en este proceso, apunta si le llego
        # CRIISDEVKIT_NOPAUSE y sale con el codigo que se le diga.
        $dirP = Join-Path $RaizTmp 'pausa'
        New-Item -ItemType Directory -Path $dirP -Force | Out-Null
        $vio = Join-Path $dirP 'nopause.txt'
        $espia = Join-Path $dirP 'espia.ps1'
        $cortado = Join-Path $dirP 'cortado.ps1'
        [IO.File]::WriteAllText($espia, "[IO.File]::WriteAllText('$($vio.Replace("'", "''"))', [string]`$env:CRIISDEVKIT_NOPAUSE); `$global:LASTEXITCODE = [int]`$env:ESPIA_CODIGO")
        # Como si se pulsara Ctrl+C con el comando en marcha.
        [IO.File]::WriteAllText($cortado, "[void][CriisDevKitMenuCtrlC]::Atender(0); `$global:LASTEXITCODE = 255")
        $script:Comando = $espia; $script:Lineas = @(); $script:Respuestas = @()
        Mock Resolve-KitCommand { $script:Comando }
        Mock Write-Host { $script:Lineas += "$Object" }
        Mock Read-Host { $r = @($script:Respuestas)[0]; $script:Respuestas = @($script:Respuestas | Select-Object -Skip 1); "$r" }
        function Ejecutar { param([int]$Num = 30, [string]$Comando = $espia, [string[]]$Contesta = @(), [string]$Codigo = '0')
            $script:Comando = $Comando; $script:Lineas = @(); $script:Respuestas = @($Contesta)
            $env:ESPIA_CODIGO = $Codigo
            try { Invoke-Opcion -Op @($Ops | Where-Object { $_.Num -eq $Num })[0] -Estado @{} | Out-Null }
            finally { Remove-Item -LiteralPath Env:\ESPIA_CODIGO -ErrorAction SilentlyContinue }
            ($script:Lineas | Where-Object { $_ -match 'Termino|Cortado' }) -join ' / '
        }

        It "el .bat del comando no pausa (la pausa es del menu), y la variable vuelve a como estaba" {
            $antes = $env:CRIISDEVKIT_NOPAUSE
            try {
                Remove-Item -LiteralPath Env:\CRIISDEVKIT_NOPAUSE -ErrorAction SilentlyContinue
                Ejecutar | Out-Null
                [IO.File]::ReadAllText($vio) | Should Be '1'
                Test-Path -LiteralPath Env:\CRIISDEVKIT_NOPAUSE | Should Be $false
                $env:CRIISDEVKIT_NOPAUSE = 'x'
                Ejecutar | Out-Null
                $env:CRIISDEVKIT_NOPAUSE | Should Be 'x'
            }
            finally { if ($null -eq $antes) { Remove-Item -LiteralPath Env:\CRIISDEVKIT_NOPAUSE -ErrorAction SilentlyContinue } else { $env:CRIISDEVKIT_NOPAUSE = $antes } }
        }

        It "dice como acabo: bien, con error y su codigo, o cortado con Ctrl+C" {
            Ejecutar -Codigo '0' | Should Be '   Termino bien.'
            "$(Ejecutar -Codigo '3')|$script:MenuCodigo" | Should Be '   Termino con error (codigo 3): lo de arriba dice que paso.|3'
            "$(Ejecutar -Comando $cortado)|$script:MenuCodigo" | Should Be '   Cortado con Ctrl+C.|255'
            # Y el siguiente, sin Ctrl+C, ya no sale como cortado.
            Ejecutar -Codigo '0' | Should Be '   Termino bien.'
        }

        It "cancelar una pregunta sin nada que leer vuelve sin pausa; con un porque, la hay" {
            Ejecutar -Num 44 -Contesta @('') | Should Be ''
            $script:MenuPausa | Should Be $false
            Ejecutar -Num 51 -Contesta @('', 'xx') | Should Be ''
            $script:MenuPausa | Should Be $true
            Ejecutar -Num 30 | Out-Null
            $script:MenuPausa | Should Be $true
        }
    }
}

Describe "Menu: de verdad, con lo que se escribe por la entrada" {

    # El bucle esta en el cuerpo del script: se prueba ejecutandolo. Cada pantalla
    # se reconoce por su cabecera, en el orden en que se pinto. Sin
    # -NonInteractive: con el, Read-Host no lee lo que llega por la entrada.
    function Pantallas { param([string[]]$Teclas)
        $env:CRIISDEVKIT_NOLOG = '1'
        $o = (($Teclas -join "`r`n") + "`r`n") | & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Menu.ps1') 2>&1 | Out-String
        $script:Salida = $o
        return (@([regex]::Matches($o, 'CriisDevKit v\S+   ([->])   ([^\r\n]+)') | ForEach-Object { "$($_.Groups[1].Value) $($_.Groups[2].Value.Trim())" }) -join ' | ')
    }

    It "una letra abre su grupo, Intro vuelve a la principal y q sale con 0" {
        Pantallas @('a', '', 'q') | Should Be '- entornos de desarrollo sin admin | > Android | - entornos de desarrollo sin admin'
        $LASTEXITCODE | Should Be 0
    }

    It "un error deja en la misma pantalla, y la t ensena todas" {
        Pantallas @('p', '79', '', 't', 'q') | Should Be '- entornos de desarrollo sin admin | > PHP | > PHP | - entornos de desarrollo sin admin | - todas las opciones'
        $script:Salida | Should Match 'No hay opcion 79\.'
    }

    # Tras cancelar con Intro (la 44 sin ruta) se vuelve al menu sin pausa: la
    # t de despues ya es para el menu. Con un porque (la 51 con una version que
    # no existe) la pausa se queda con la t, y se vuelve a la principal.
    It "cancelar una pregunta con Intro vuelve directo; si hay algo que leer, espera" {
        Pantallas @('44', '', 't', 'q') | Should Be '- entornos de desarrollo sin admin | - entornos de desarrollo sin admin | - todas las opciones'
        Pantallas @('51', '', 'xx', 't', 'q') | Should Be '- entornos de desarrollo sin admin | - entornos de desarrollo sin admin'
        $script:Salida | Should Match 'No conozco esa version'
    }

    # Un comando de verdad que falla enseguida y sin tocar nada: Doctor-App con
    # un .exe que no existe. Sin la pausa del .bat, con la linea de como acabo,
    # y con -Once el menu sale con el codigo del comando.
    It "una opcion de verdad: una sola pausa, dice como acabo, y -Once sale con su codigo" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $o = ("52`r`nC:\no\existe\nada.exe`r`n") | & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Menu.ps1') -Once 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match 'Termino con error \(codigo 1\)'
        $o | Should Not Match 'Presione una tecla|Press any key'
    }

    # La r antes de nada lo dice; despues de una opcion de verdad (la 52 con un
    # .exe que no existe: falla enseguida sin tocar nada), la repite sin
    # volver a preguntar la ruta.
    It "la r: sin nada que repetir lo dice; despues repite la ultima sin preguntar" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $o = ("r`r`n52`r`nC:\no\existe\nada.exe`r`n`r`nr`r`n`r`nq`r`n") | & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Menu.ps1') 2>&1 | Out-String
        $o | Should Match 'Todavia no has ejecutado ninguna opcion'
        $o | Should Match 'Repitiendo la 52 \(Por que no arranca un programa\), con las mismas respuestas'
        ([regex]::Matches($o, 'No existe: C:\\no\\existe\\nada\.exe')).Count | Should Be 2
        $o | Should Match 'r  Repetir la 52'
    }

    It "una palabra busca, Intro vuelve, y lo que no se encuentra lo dice" {
        Pantallas @('apk', '', 'zzz', 'q') | Should Be "- entornos de desarrollo sin admin | > buscar 'apk' | - entornos de desarrollo sin admin | - entornos de desarrollo sin admin"
        $script:Salida | Should Match "Nada con 'zzz'"
    }
}

Remove-Item -LiteralPath $RaizTmp -Recurse -Force -ErrorAction SilentlyContinue
