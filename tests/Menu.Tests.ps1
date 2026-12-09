#Requires -Version 5.1
<#
    Pruebas del menu (scripts\kit\Menu.ps1): las opciones por grupos, las
    pantallas y lo que hace cada cosa que se escribe en cada una.

    El menu entero no se puede cargar: al final se queda preguntando. Se sacan
    sus funciones de verdad con Get-TextoDeFunciones y se prueban esas.
#>

$KitRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $KitRoot "lib\Common.ps1")
. (Join-Path $PSScriptRoot "Helpers.ps1")
. ([scriptblock]::Create((Get-TextoDeFunciones -Script 'Menu.ps1' -Nombres @(
    'Get-Grupos', 'Get-Opciones', 'New-MenuLinea', 'Get-MenuTexto', 'Get-MenuCabecera', 'Format-Opcion',
    'Get-MenuLineasGrupo', 'Get-PantallaMenu', 'Get-PantallaGrupo', 'Get-PantallaTodas', 'Resolve-EleccionMenu',
    'ConvertTo-MenuBusqueda', 'Get-MenuPalabras', 'Find-OpcionesMenu', 'Get-PantallaBusqueda'))))

$Ops = @(Get-Opciones)
$Grupos = @(Get-Grupos)
function Get-GrupoMenu { param([string]$Id) @($Grupos | Where-Object { $_.Id -eq $Id })[0] }

Describe "Menu: las opciones y los grupos" {

    It "cada opcion tiene su numero, y cada grupo su letra (que no es la t ni la q)" {
        @($Ops | ForEach-Object { $_.Num } | Sort-Object -Unique).Count | Should Be $Ops.Count
        $letras = @($Grupos | ForEach-Object { $_.Letra })
        @($letras | Sort-Object -Unique).Count | Should Be $letras.Count
        @($letras | Where-Object { $_ -in @('t', 'q') }).Count | Should Be 0
    }

    It "dentro de cada grupo los numeros van seguidos, y un grupo no se mete en el siguiente" {
        $antes = 0
        foreach ($g in $Grupos) {
            $n = @($Ops | Where-Object { $_.Grupo -eq $g.Id } | ForEach-Object { [int]$_.Num } | Sort-Object)
            "$($g.Id)=$($n.Count -gt 0)|$($n[-1] - $n[0] + 1 -eq $n.Count)|$($n[0] -gt $antes)" | Should Be "$($g.Id)=True|True|True"
            $antes = $n[-1]
        }
    }

    It "toda opcion es de un grupo que se ensena, o la 0" {
        $ids = @($Grupos | ForEach-Object { $_.Id }) + 'PRIMERO'
        @($Ops | Where-Object { $ids -notcontains $_.Grupo } | ForEach-Object { $_.Num }) -join ',' | Should Be ''
    }

    It "las opciones de una seccion van juntas: ninguna seccion vuelve a empezar mas abajo" {
        foreach ($g in $Grupos) {
            $s = @($Ops | Where-Object { $_.Grupo -eq $g.Id } | Sort-Object Num | ForEach-Object { "$($_.Seccion)" })
            $inicios = @($s[0]) + @(for ($i = 1; $i -lt $s.Count; $i++) { if ($s[$i] -ne $s[$i - 1]) { $s[$i] } })
            "$($g.Id)=$(@($inicios | Sort-Object -Unique).Count)" | Should Be "$($g.Id)=$($inicios.Count)"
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
        $t | Should Match '(?m)^     a  Android +la app.* 60-74$'
        $t | Should Match '(?m)^     p  PHP +el proyecto.* 80-91$'
        $t | Should Match '(?m)^     i  Instalar +Python, Java, Node y 6 mas +1-9$'
        $t | Should Not Match 'Compilar y probar una app'
        # Cabe en una consola: eran 80 lineas.
        @($t -split "`n").Count | Should BeLessThan 26
        @($t -split "`n" | Where-Object { $_.Length -gt 66 }).Count | Should Be 0
    }

    It "sin nada instalado, lo dice" {
        Get-MenuTexto (Get-PantallaMenu -Opciones $Ops -Grupos $Grupos -Estado @{ python = $null }) | Should Match 'Instalado: nada todavia'
    }

    It "la de un grupo: solo las suyas, por secciones, y como volver" {
        $t = Get-MenuTexto (Get-PantallaGrupo -Grupo (Get-GrupoMenu 'ANDROID') -Opciones $Ops -Estado $estado)
        $t | Should Match 'CriisDevKit v.*>   Android'
        $t | Should Match '(?s)   La app\n    60  Compilar y probar una app.*\n\n   El telefono\n    65  Abrir el telefono.*\n\n   APK y Gradle\n.*    74  Limpiar la cache de Gradle'
        $t | Should Not Match 'Instalar PHP'
        $t | Should Match 'Intro  volver'
    }

    It "Instalar, en dos columnas y con lo instalado al lado" {
        Get-MenuTexto (Get-PantallaGrupo -Grupo (Get-GrupoMenu 'INSTALAR') -Opciones $Ops -Estado $estado) |
            Should Match '(?m)^     1  Python     \[3\.12\]\s+6  Maven$'
    }

    It "todas: cada opcion una vez, y cada grupo con su letra" {
        $t = Get-MenuTexto (Get-PantallaTodas -Opciones $Ops -Grupos $Grupos -Estado $estado)
        foreach ($o in $Ops) { "$($o.Num)=$(([regex]::Matches($t, "(?m)(^|\s)$($o.Num)  $([regex]::Escape($o.Texto))")).Count)" | Should Be "$($o.Num)=1" }
        $t | Should Match '(?m)^   ANDROID   \(a\)$'
        # Sin los nombres de las secciones: junto al del grupo se confundian.
        $t | Should Not Match '(?m)^   La app$'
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

    It "q sale y t las ensena todas" {
        "$((Eleccion 'q').Accion)|$((Eleccion 'Q' 'PHP').Accion)|$((Eleccion 'salir').Accion)|$((Eleccion 't').Accion)" |
            Should Be 'salir|salir|salir|todas'
    }

    It "lo que no existe: error, con el porque" {
        (Eleccion '99').Mensaje | Should Be 'No hay opcion 99.'
        (Eleccion '999999999999999999999').Accion | Should Be 'error'
        (Eleccion ' x ').Mensaje | Should Be "'x' no es una opcion: una letra abre su grupo, un numero va a su opcion, y una palabra la busca."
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
        $r = Eleccion '' 'BUSCAR:log'
        "$($r.Accion)|$($r.Opcion.Num)" | Should Be 'opcion|63'
        (Eleccion '' 'BUSCAR:apk').Accion | Should Be 'volver'
    }
}

Describe "Menu: buscar una opcion escribiendo" {

    function Buscar { param([string]$T) (@(Find-OpcionesMenu -Texto $T -Opciones $Ops -Grupos $Grupos) | ForEach-Object { $_.Num }) -join ' ' }

    It "por su texto, por sus palabras de busqueda o por su comando" {
        Buscar 'registro' | Should Be '63'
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
        Get-MenuTexto (Get-PantallaBusqueda -Texto 'log' -Opciones $Ops -Grupos $Grupos) | Should Match 'Intro  abrir la 63'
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
        Pantallas @('p', '99', '', 't', 'q') | Should Be '- entornos de desarrollo sin admin | > PHP | > PHP | - entornos de desarrollo sin admin | - todas las opciones'
        $script:Salida | Should Match 'No hay opcion 99\.'
    }

    It "una palabra busca, Intro vuelve, y lo que no se encuentra lo dice" {
        Pantallas @('apk', '', 'zzz', 'q') | Should Be "- entornos de desarrollo sin admin | > buscar 'apk' | - entornos de desarrollo sin admin | - entornos de desarrollo sin admin"
        $script:Salida | Should Match "Nada con 'zzz'"
    }
}
