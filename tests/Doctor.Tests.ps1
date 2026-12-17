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
# Lo mismo con la carpeta del kit en %LOCALAPPDATA%: de ella se libera la cache.
$KitDatosDir = Join-Path $InformesTmp 'datos-por-defecto'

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

# Era un solo archivo de 2650 lineas; ahora lib\Doctor.ps1 carga sus partes de
# lib\doctor\, como lib\Php.ps1 y lib\Android.ps1. Una parte nueva que no este en
# su lista no se cargaria, y una funcion en dos partes valdria la ultima.
Describe "lib\Doctor.ps1 y sus partes" {

    $cargador = Join-Path $KitRoot 'lib\Doctor.ps1'
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($cargador, [ref]$null, [ref]$null)
    $lista = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $n.Value -like '*.ps1' }, $true) | ForEach-Object { $_.Value })

    It "carga todas las partes de lib\doctor\, y ninguna que no este" {
        $hay = @(Get-ChildItem -LiteralPath (Join-Path $KitRoot 'lib\doctor') -Filter *.ps1 | ForEach-Object { $_.Name } | Sort-Object)
        $hay.Count | Should BeGreaterThan 5
        (@($lista | Sort-Object) -join ',') | Should Be ($hay -join ',')
        # Base la primera: tiene el estado y las carpetas que leen las demas al cargarse.
        $lista[0] | Should Be 'Base.ps1'
    }
    It "el cargador no define nada suyo ni deja variables sueltas" {
        @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)).Count | Should Be 0
        "$(Test-Path variable:parteDoctor)|$(Test-Path variable:rutaDoctor)" | Should Be 'False|False'
    }
    It "cada funcion, en una sola parte" {
        $vistas = @{}
        foreach ($p in Get-ChildItem -LiteralPath (Join-Path $KitRoot 'lib\doctor') -Filter *.ps1) {
            $a = [System.Management.Automation.Language.Parser]::ParseFile($p.FullName, [ref]$null, [ref]$null)
            foreach ($f in $a.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
                if ($vistas.ContainsKey($f.Name)) { throw "$($f.Name) esta en $($vistas[$f.Name]) y en $($p.Name)" }
                $vistas[$f.Name] = $p.Name
            }
        }
        $vistas.Count | Should BeGreaterThan 40
        # Las de las comprobaciones que llama Doctor-Env, todas cargadas.
        foreach ($f in 'Add-Fix', 'Test-Host', 'Test-Network', 'Test-JavaInstall', 'Test-AndroidInstall', 'Test-VSCodeInstall', 'Test-LockDrift', 'Test-KitIntegrity', 'Save-DoctorReport') {
            "$f=$([bool](Get-Command $f -CommandType Function -ErrorAction SilentlyContinue))" | Should Be "$f=True"
        }
    }
}

# "services.gradle.org (Gradle)alcanzable": con "{0,-26}" a secas, una etiqueta
# mas larga que la columna se pegaba a su valor. En Doctor y en Verify-Env.
Describe "Una etiqueta larga no se pega a su valor (Doctor y Verify-Env)" {

    It "Format-KitColumna: rellena hasta el ancho; si no cabe, entera y con un espacio" {
        "[$(Format-KitColumna -Texto 'PATH' -Ancho 8)]" | Should BeExactly '[PATH    ]'
        "[$(Format-KitColumna -Texto '12345678' -Ancho 8)]" | Should BeExactly '[12345678 ]'
        "[$(Format-KitColumna -Texto 'mas largo que eso' -Ancho 8)]" | Should BeExactly '[mas largo que eso ]'
        "[$(Format-KitColumna -Texto '' -Ancho 3)]" | Should BeExactly '[   ]'
    }

    Context "la linea que escriben" {
        $script:Linea = ''
        Mock Write-Host { $script:Linea += "$Object" }

        It "Doctor (Write-Check): alineada si cabe, y con un espacio si no" {
            Reset-Doctor
            $script:Linea = ''; Write-Check -Label 'Espacio libre' -Value '48 GB' -State 'ok'
            $script:Linea | Should BeExactly ('[ok]  ' + 'Espacio libre'.PadRight(26) + '48 GB')
            $script:Linea = ''; Write-Check -Label 'registry.npmjs.org (npm / Angular)' -Value 'alcanzable (91 ms)' -State 'ok'
            $script:Linea | Should BeExactly '[ok]  registry.npmjs.org (npm / Angular) alcanzable (91 ms)'
            Reset-Doctor
        }

        It "Verify-Env (Write-Verify), igual con su columna de 24: tambien con una de 24 justas" {
            . ([scriptblock]::Create((Get-TextoDeFunciones -Script 'Verify-Env.ps1' -Nombres @('Write-Verify'))))
            $script:Problemas = 0; $script:Avisos = 0
            $script:Linea = ''; Write-Verify 'una-carpeta-de-24-letras' 'la carpeta no existe' 'fail'
            $script:Linea | Should BeExactly '[X]   una-carpeta-de-24-letras la carpeta no existe'
            $script:Linea = ''; Write-Verify 'firma' 'sin firma' 'warn'
            $script:Linea | Should BeExactly ('[!]   ' + 'firma'.PadRight(24) + 'sin firma')
        }
    }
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

Describe "Lo que el kit guarda en este equipo (%LOCALAPPDATA%)" {

    # Una carpeta del kit de mentira, con un poco de todo.
    function Nueva-Base {
        $b = Join-Path $InformesTmp ("datos-" + [Guid]::NewGuid().ToString('N').Substring(0, 6))
        $archivos = [ordered]@{
            'descargas\aaa-node.zip' = 3000; 'descargas\bbb-jdk.zip' = 2000; 'android-index-cache\repo.xml' = 500
            'android-avd\kit-api34.avd\userdata.img' = 9000; 'android-keystore\kit-test.jks' = 100
            'logs\a.log' = 10; 'informes\doctor-20261201-120000.md' = 10; 'activate.cmd' = 40; 'corp-ca.pem' = 60
        }
        foreach ($k in $archivos.Keys) {
            $f = Join-Path $b $k
            New-Item -ItemType Directory -Path (Split-Path -Parent $f) -Force | Out-Null
            [IO.File]::WriteAllBytes($f, (New-Object byte[] $archivos[$k]))
        }
        return $b
    }

    It "que es cada cosa, cuanto ocupa y si se vuelve a bajar; lo que no esta en la lista va como 'lo demas'" {
        $b = Nueva-Base
        $f = @(Get-KitDatosLocales -Base $b)
        (@($f | ForEach-Object { "$($_.Que)=$($_.Bytes)/$($_.Regenerable)" }) -join ' | ') |
            Should Be 'Cache de descargas=5000/True | Indice del SDK de Android=500/True | Telefonos virtuales=9000/False | Clave de firma de pruebas=100/False | Registro de ejecuciones=10/False | Informes para tickets=10/False | Lo demas=100/False'
        @(Get-KitDatosLocales -Base (Join-Path $b 'no-existe')).Count | Should Be 0
    }

    It "liberar vacia solo lo que se vuelve a bajar: ni telefonos, ni la clave de firma, ni lo demas" {
        $b = Nueva-Base
        Clear-KitDatosRegenerables -Base $b | Should Be 5500
        $quedan = @(Get-ChildItem -LiteralPath $b -Recurse -File -Force | ForEach-Object { $_.FullName.Substring($b.Length + 1) } | Sort-Object)
        $quedan -join ' ' | Should Be 'activate.cmd android-avd\kit-api34.avd\userdata.img android-keystore\kit-test.jks corp-ca.pem informes\doctor-20261201-120000.md logs\a.log'
        # Las carpetas se quedan (vacias): las vuelve a llenar quien las usa.
        Test-Path -LiteralPath (Join-Path $b 'descargas') | Should Be $true
    }

    It "un enlace dentro de la cache no se sigue: lo de fuera no se borra" {
        $b = Nueva-Base
        $fuera = Join-Path $InformesTmp ("fuera-" + [Guid]::NewGuid().ToString('N').Substring(0, 6))
        New-Item -ItemType Directory -Path $fuera -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $fuera 'importante.txt'), 'x')
        cmd /c mklink /J "$(Join-Path $b 'descargas\enlace')" "$fuera" | Out-Null
        Test-Path -LiteralPath (Join-Path $b 'descargas\enlace\importante.txt') | Should Be $true
        [void](Clear-KitDatosRegenerables -Base $b)
        Test-Path -LiteralPath (Join-Path $fuera 'importante.txt') | Should Be $true
        cmd /c rmdir "$(Join-Path $b 'descargas\enlace')" | Out-Null
    }

    Context "en el Doctor" {
        Mock Write-Host { }

        It "dice cuanto ocupa y en que; con mas de $([math]::Round($KitLiberarDesde / 1GB)) GB que se vuelven a bajar, -Fix ofrece liberarlos" {
            Reset-Doctor
            $b = Nueva-Base
            # El umbral, aqui en bytes: la prueba no escribe gigas.
            $KitLiberarDesde = 4000
            Test-KitDatosLocales -Base $b
            $s = $script:JsonSections[-1]
            "$($s.titulo)|$($s.comprobaciones[0].etiqueta)" | Should Be 'Lo que el kit guarda en este equipo|Ocupa'
            # Lo que mas ocupa, primero.
            $s.comprobaciones[0].detalles[0] | Should Match 'Telefonos virtuales: tuyos'
            @($script:Fixes | Where-Object { $_.Description -like 'liberar *' }).Count | Should Be 1
            # Y la reparacion, de verdad.
            $f = @($script:Fixes)[-1]; $a = $f.Arguments
            Mock Write-Log { }
            & $f.Action @a
            @(Get-ChildItem -LiteralPath (Join-Path $b 'descargas') -Force).Count | Should Be 0
            Test-Path -LiteralPath (Join-Path $b 'android-keystore\kit-test.jks') | Should Be $true
        }

        It "por debajo del umbral lo dice, pero no lo ofrece" {
            Reset-Doctor
            $b = Nueva-Base
            $KitLiberarDesde = 1GB
            Test-KitDatosLocales -Base $b
            $script:Fixes.Count | Should Be 0
            (@($script:JsonSections[-1].comprobaciones | Where-Object { $_.etiqueta -eq 'Se puede liberar' })[0]).valor | Should Match 'no merece la pena'
        }

        It "el Doctor lo comprueba (despues del PATH), y la seccion del PATH ya no lo repite" {
            (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Doctor-Env.ps1') -Raw) | Should Match 'Test-PathConflicts\r?\nTest-KitDatosLocales'
            $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $KitRoot 'lib\doctor\Entorno.ps1'), [ref]$null, [ref]$null)
            $fn = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Test-UserPath' }, $true)
            $fn.Extent.Text | Should Not Match 'KitLogDir|DownloadCache|path-backups'
        }
    }

    # Una carpeta nueva del kit que no este en la lista saldria como "lo demas":
    # ni se diria que es, ni se sabria si se puede liberar.
    It "toda carpeta que el kit crea en %LOCALAPPDATA%\CriisDevKit esta en la lista" {
        $nombres = @($KitDatosLocales | ForEach-Object { $_.Nombre })
        $vistos = @{}
        foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $KitRoot 'lib'), (Join-Path $KitRoot 'scripts') -Filter *.ps1 -Recurse -File)) {
            # El nombre, con su extension si la tiene (no el punto de una frase).
            foreach ($m in [regex]::Matches([IO.File]::ReadAllText($f.FullName), "LOCALAPPDATA[^\r\n]*?CriisDevKit\\([\w-]+(?:\.[A-Za-z]+)?)")) { $vistos[$m.Groups[1].Value] = $f.Name }
        }
        $vistos.Count | Should BeGreaterThan 10
        # Los archivos sueltos (con extension) son ajustes: van en "lo demas".
        $carpetas = @($vistos.Keys | Where-Object { $_ -notmatch '\.\w+$' } | Sort-Object)
        @($carpetas | Where-Object { $nombres -notcontains $_ }) -join ', ' | Should Be ''
        # Y al reves: nada en la lista que el kit ya no use.
        @($nombres | Where-Object { $carpetas -notcontains $_ }) -join ', ' | Should Be ''
    }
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

Describe "Las copias de antes de cambiar algo no se pisan (Get-KitCopiaLibre)" {

    # Se nombraban por el segundo: dos en el mismo segundo compartian copia, la de
    # despues pisaba la de antes y esa ya no se podia deshacer.
    It "el nombre, si esta libre; si no, -002, -003... con tres cifras (asi ordenan como se hicieron); carpetas y archivos" {
        $d = Join-Path $TestDrive 'copias'; New-Item -ItemType Directory -Path $d -Force | Out-Null
        Get-KitCopiaLibre -Carpeta $d -Nombre 'p-20261217-100000' | Should Be (Join-Path $d 'p-20261217-100000')
        New-Item -ItemType Directory -Path (Join-Path $d 'p-20261217-100000') | Out-Null
        Split-Path -Leaf (Get-KitCopiaLibre -Carpeta $d -Nombre 'p-20261217-100000') | Should Be 'p-20261217-100000-002'
        foreach ($n in 2..9) { New-Item -ItemType Directory -Path (Join-Path $d ('p-20261217-100000-{0:000}' -f $n)) | Out-Null }
        Split-Path -Leaf (Get-KitCopiaLibre -Carpeta $d -Nombre 'p-20261217-100000') | Should Be 'p-20261217-100000-010'
        [IO.File]::WriteAllText((Join-Path $d 'b-20261217-100000.sql'), 'x')
        Split-Path -Leaf (Get-KitCopiaLibre -Carpeta $d -Nombre 'b-20261217-100000' -Extension '.sql') | Should Be 'b-20261217-100000-002.sql'
    }

    Context "la del PATH" {
        Mock Get-Date { '20261217-100000' }

        It "tres cambios del PATH en el mismo segundo: la original y dos copias, cada una con lo suyo" {
            $antes = $env:LOCALAPPDATA
            $env:LOCALAPPDATA = Join-Path $TestDrive 'lad'
            try {
                $f = @('C:\uno', 'C:\dos', 'C:\tres' | ForEach-Object { Backup-UserPath -Value $_ })
                (@($f | ForEach-Object { Split-Path -Leaf $_ }) -join ' ') | Should Be 'path-ORIGINAL-20261217-100000.txt path-20261217-100000.txt path-20261217-100000-002.txt'
                (@($f | ForEach-Object { (Get-Content -LiteralPath $_ -Raw).Trim() }) -join ' ') | Should Be 'C:\uno C:\dos C:\tres'
                $f[0].StartsWith((Join-Path $TestDrive 'lad')) | Should Be $true
            }
            finally { $env:LOCALAPPDATA = $antes }
        }
    }
}

Describe "Preguntar en los comandos (Read-KitTexto, Read-KitSiNo)" {

    Context "con alguien delante" {
        Mock Read-Host { if ($AsSecureString) { ConvertTo-SecureString 'la-clave' -AsPlainText -Force } else { $script:Respuesta } }

        It "el texto, sin huecos alrededor; con -Secreto, sin que se vea (un SecureString)" {
            $script:Respuesta = '  abc  '
            Read-KitTexto -Pregunta 'x' | Should BeExactly 'abc'
            $ss = Read-KitTexto -Pregunta 'clave' -Secreto
            $ss -is [System.Security.SecureString] | Should Be $true
            (New-Object System.Net.NetworkCredential('', $ss)).Password | Should Be 'la-clave'
        }

        It "si es s, si, y o yes (en mayusculas o no, con espacios); lo demas, no" {
            foreach ($r in 's', 'Si', ' SI ', 'y', 'YES') { $script:Respuesta = $r; "[$r]=$(Read-KitSiNo -Pregunta 'x')" | Should Be "[$r]=True" }
            foreach ($r in '', 'n', 'no', 'sii', 'si no', 'x') { $script:Respuesta = $r; "[$r]=$(Read-KitSiNo -Pregunta 'x')" | Should Be "[$r]=False" }
        }
    }

    It "sin nadie delante (-NonInteractive): vacio, no y `$null, sin fallar" {
        $common = Join-Path $KitRoot 'lib\Common.ps1'
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "`$env:CRIISDEVKIT_NOLOG = '1'; . '$common'; `$t = Read-KitTexto -Pregunta 'x'; `$s = Read-KitSiNo -Pregunta 'x'; `$c = Read-KitTexto -Pregunta 'x' -Secreto; '[' + `$t + ']|' + `$s + '|' + (`$null -eq `$c)" 2>&1 | Out-String
        $o.Trim() | Should Be '[]|False|True'
    }

    # Habia cinco copias de "preguntar si o no" en los comandos (cada una aceptaba
    # otras respuestas) y try { Read-Host } sueltos. Read-Host a pelo queda para
    # estas dos, la del menu y lo que pide "escribe SI" o falla a proposito sin
    # nadie delante (el valor de una variable de la 97).
    It "nadie mas hace su propia pregunta: ninguna otra funcion llama a Read-Host, ni lo envuelve en un try de una linea" {
        $mal = foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $KitRoot 'scripts'), (Join-Path $KitRoot 'lib') -Recurse -Filter *.ps1 -File)) {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$null)
            foreach ($c in $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.CommandAst] -and $args[0].GetCommandName() -eq 'Read-Host' }, $true)) {
                $fn = $null; $try = $null; $p = $c.Parent
                while ($p) {
                    if (-not $fn -and $p -is [System.Management.Automation.Language.FunctionDefinitionAst]) { $fn = $p.Name }
                    if (-not $try -and $p -is [System.Management.Automation.Language.TryStatementAst]) { $try = $p }
                    $p = $p.Parent
                }
                if ($fn -in 'Read-KitTexto', 'Read-Texto') { continue }
                if ($fn -or ($try -and $try.Body.Extent.StartLineNumber -eq $try.Body.Extent.EndLineNumber)) { "$($f.Name):$($c.Extent.StartLineNumber)" }
            }
        }
        (@($mal) -join ', ') | Should Be ''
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
        foreach ($d in @('dl.google.com', 'services.gradle.org', 'registry.npmjs.org', 'pypi.org', 'repo.maven.apache.org', 'windows.php.net', 'pecl.php.net', 'downloads.php.net')) {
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
