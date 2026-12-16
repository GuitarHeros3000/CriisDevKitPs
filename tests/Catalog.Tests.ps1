#Requires -Version 5.1
<#
    Pruebas de lib\Catalog.ps1.

    Casi todas cubren un fallo que existio de verdad. Se anotan con el sintoma
    que producian, porque un test sin contexto se acaba borrando cuando estorba.
#>

. (Join-Path (Split-Path -Parent $PSScriptRoot) "lib\Common.ps1")

Describe "devenv.json (Read-DevEnvManifest)" {

    function Manifiesto($json) { return (ConvertFrom-Json $json) }

    It "devuelve los runtimes pedidos con su version" {
        $p = Read-DevEnvManifest -Config (Manifiesto '{ "version": 1, "runtimes": { "python": "3.12", "java": "21" } }')
        $p.Errores.Count  | Should Be 0
        $p.Runtimes.Count | Should Be 2
        ($p.Runtimes | Where-Object { $_.Clave -eq 'python' }).Version | Should Be '3.12'
    }

    # El orden lo fija el catalogo, no el archivo: Maven y Gradle necesitan un
    # JDK, asi que Java tiene que instalarse antes aunque en el JSON vaya despues.
    It "instala Java antes que Maven aunque el manifiesto los ponga al reves" {
        $p = Read-DevEnvManifest -Config (Manifiesto '{ "runtimes": { "maven": "3.9", "java": "21" } }')
        $p.Runtimes[0].Clave | Should Be 'java'
        $p.Runtimes[1].Clave | Should Be 'maven'
    }

    # Una errata no puede pasar en silencio: dejaria el entorno a medias sin
    # decir por que, que es lo contrario de para lo que sirve el comando.
    It "senala un runtime desconocido en vez de ignorarlo" {
        $p = Read-DevEnvManifest -Config (Manifiesto '{ "runtimes": { "phyton": "3.12" } }')
        $p.Errores.Count | Should BeGreaterThan 0
        ($p.Errores -join ' ') | Should Match 'phyton'
    }

    It "el error de runtime desconocido dice cuales si valen" {
        $p = Read-DevEnvManifest -Config (Manifiesto '{ "runtimes": { "rust": "1.0" } }')
        ($p.Errores -join ' ') | Should Match 'python'
        ($p.Errores -join ' ') | Should Match 'dotnet'
    }

    It "acepta las claves en mayusculas" {
        $p = Read-DevEnvManifest -Config (Manifiesto '{ "runtimes": { "PYTHON": "3.12" } }')
        $p.Errores.Count  | Should Be 0
        $p.Runtimes.Count | Should Be 1
    }

    It "recoge los paquetes de pip para Python" {
        $p = Read-DevEnvManifest -Config (Manifiesto '{ "runtimes": { "python": "3.12" }, "paquetes": { "python": ["django", "flask"] } }')
        ($p.Runtimes | Where-Object { $_.Clave -eq 'python' }).Paquetes | Should Be 'django,flask'
    }

    Context "varias versiones del mismo runtime" {

        # Con un solo valor por runtime, una maquina con dos JDK -trabajar en
        # proyectos con Javas distintos- no se podia reproducir desde su propio
        # manifiesto. Es el motivo de admitir listas.
        It "una lista instala las dos versiones" {
            $p = Read-DevEnvManifest -Config (Manifiesto '{ "runtimes": { "java": ["25", "21"] } }')
            $p.Errores.Count  | Should Be 0
            $p.Runtimes.Count | Should Be 2
            ($p.Runtimes.Version -join ',') | Should Be '21,25'
        }

        It "un valor suelto sigue funcionando igual" {
            $p = Read-DevEnvManifest -Config (Manifiesto '{ "runtimes": { "java": "21" } }')
            $p.Runtimes.Count   | Should Be 1
            $p.Runtimes[0].Java | Should BeNullOrEmpty
        }

        It "sigue instalando Java antes que Maven con varias lineas" {
            $p = Read-DevEnvManifest -Config (Manifiesto '{ "runtimes": { "maven": "3.9", "java": ["25", "21"] } }')
            ($p.Runtimes.Clave -join ',') | Should Be 'java,java,maven'
        }

        It "una lista vacia es un error, no un runtime sin version" {
            $p = Read-DevEnvManifest -Config (Manifiesto '{ "runtimes": { "java": [] } }')
            $p.Errores.Count | Should BeGreaterThan 0
        }

        # Instalarla dos veces no rompe nada, pero es una errata: mas vale
        # decirlo que ejecutar el mismo Setup dos veces sin explicacion.
        It "una version repetida se senala" {
            $p = Read-DevEnvManifest -Config (Manifiesto '{ "runtimes": { "java": ["21", "21"] } }')
            ($p.Errores -join ' ') | Should Match '21'
        }
    }

    Context "seccion java: a que JDK va el shell de Maven y Gradle" {

        It "ata Maven al JDK que se le diga" {
            $p = Read-DevEnvManifest -Config (Manifiesto '{ "runtimes": { "java": ["21", "25"], "maven": "3.9" }, "java": { "maven": "21" } }')
            $p.Errores.Count | Should Be 0
            ($p.Runtimes | Where-Object { $_.Clave -eq 'maven' }).Java | Should Be '21'
        }

        # Este es el error que justifica la validacion: sin ella, Restore-Env
        # instalaba Java y Maven y solo al final fallaba el -JavaVersion, con el
        # entorno ya a medias.
        It "rechaza atar Maven a un JDK que el manifiesto no instala" {
            $p = Read-DevEnvManifest -Config (Manifiesto '{ "runtimes": { "java": "25", "maven": "3.9" }, "java": { "maven": "21" } }')
            $p.Errores.Count | Should BeGreaterThan 0
            ($p.Errores -join ' ') | Should Match '21'
            ($p.Errores -join ' ') | Should Match 'instala: 25'
        }

        It "rechaza atar un runtime que no elige JDK" {
            $p = Read-DevEnvManifest -Config (Manifiesto '{ "runtimes": { "python": "3.12" }, "java": { "python": "21" } }')
            ($p.Errores -join ' ') | Should Match 'python'
        }

        It "rechaza un runtime desconocido en la seccion java" {
            $p = Read-DevEnvManifest -Config (Manifiesto '{ "runtimes": { "maven": "3.9" }, "java": { "grade": "21" } }')
            ($p.Errores -join ' ') | Should Match 'grade'
        }

        It "rechaza algo que no es una linea de JDK" {
            $p = Read-DevEnvManifest -Config (Manifiesto '{ "runtimes": { "java": "21", "maven": "3.9" }, "java": { "maven": "jdk-21" } }')
            ($p.Errores -join ' ') | Should Match 'jdk-21'
        }

        # Sin Java en el manifiesto la atadura puede ser legitima -un JDK ya
        # instalado a mano- asi que avisa en vez de parar.
        It "avisa, sin parar, si el manifiesto no instala Java" {
            $p = Read-DevEnvManifest -Config (Manifiesto '{ "runtimes": { "maven": "3.9" }, "java": { "maven": "21" } }')
            $p.Errores.Count | Should Be 0
            $p.Avisos.Count  | Should BeGreaterThan 0
            ($p.Runtimes | Where-Object { $_.Clave -eq 'maven' }).Java | Should Be '21'
        }

        It "avisa si se ata una herramienta que el manifiesto no instala" {
            $p = Read-DevEnvManifest -Config (Manifiesto '{ "runtimes": { "java": "21" }, "java": { "gradle": "21" } }')
            $p.Errores.Count | Should Be 0
            $p.Avisos.Count  | Should BeGreaterThan 0
        }
    }

    It "sin paquetes, deja el campo vacio" {
        $p = Read-DevEnvManifest -Config (Manifiesto '{ "runtimes": { "python": "3.12" } }')
        $p.Runtimes[0].Paquetes | Should BeNullOrEmpty
    }

    # Mejor negarse que instalar mal algo escrito para una version futura.
    It "rechaza un manifiesto de una version mas nueva que el kit" {
        $p = Read-DevEnvManifest -Config (Manifiesto '{ "version": 99, "runtimes": { "python": "3.12" } }')
        ($p.Errores -join ' ') | Should Match 'version 99'
    }

    It "avisa si no hay seccion runtimes" {
        $p = Read-DevEnvManifest -Config (Manifiesto '{ "version": 1 }')
        ($p.Errores -join ' ') | Should Match 'runtimes'
    }

    It "tolera un manifiesto nulo" {
        $p = Read-DevEnvManifest -Config $null
        $p.Errores.Count  | Should BeGreaterThan 0
        $p.Runtimes.Count | Should Be 0
    }

    It "todos los runtimes del catalogo se pueden pedir" {
        $claves = (Get-RuntimeCatalog).Clave
        $json = '{ "runtimes": { ' + (($claves | ForEach-Object { "`"$_`": `"latest`"" }) -join ', ') + ' } }'
        $p = Read-DevEnvManifest -Config (Manifiesto $json)
        $p.Errores.Count  | Should Be 0
        $p.Runtimes.Count | Should Be $claves.Count
    }
}

Describe "devenv.lock.json (Read-DevEnvLock)" {

    function Lock($json) { return (ConvertFrom-Json $json) }

    # El lock es al devenv.json lo que un package-lock.json al package.json: el
    # manifiesto dice "3.12", el lock dice "3.12.10".
    It "usa la version exacta cuando el Setup la admite" {
        $p = Read-DevEnvLock -Config (Lock '{ "runtimes": { "python": { "linea": "3.12", "exacta": "3.12.10", "fijable": true } } }')
        $p.Errores.Count      | Should Be 0
        $p.Runtimes[0].Version | Should Be '3.12.10'
        $p.Runtimes[0].Fijado  | Should Be $true
    }

    # Java tambien se fija desde que -JavaVersion acepta el release exacto.
    # Antes era el ejemplo del caso contrario: su parametro era un entero y no
    # habia forma de pedir 25.0.4.1+1.
    It "Java tambien usa la exacta" {
        $p = Read-DevEnvLock -Config (Lock '{ "runtimes": { "java": { "linea": "25", "exacta": "jdk-25.0.4.1+1" } } }')
        $p.Runtimes[0].Version | Should Be 'jdk-25.0.4.1+1'
        $p.Runtimes[0].Fijado  | Should Be $true
    }

    # La caida a la linea sigue en el codigo aunque hoy ningun runtime la
    # necesite: es la red de seguridad para el siguiente que se anada sin
    # soporte de version exacta. Se prueba con una entrada marcada a mano.
    It "sin exacta en el lock, se usa la linea" {
        $p = Read-DevEnvLock -Config (Lock '{ "runtimes": { "java": { "linea": "25" } } }')
        $p.Runtimes[0].Version | Should Be '25'
        $p.Runtimes[0].Fijado  | Should Be $false
    }

    It "conserva el checksum cuando el lock lo trae" {
        $p = Read-DevEnvLock -Config (Lock '{ "runtimes": { "python": { "linea": "3.12", "exacta": "3.12.10", "sha256": "abc123" } } }')
        $p.Runtimes[0].Sha256 | Should Be 'abc123'
    }

    It "respeta el orden del catalogo, no el del archivo" {
        $p = Read-DevEnvLock -Config (Lock '{ "runtimes": { "maven": { "linea": "3.9" }, "java": { "linea": "25" } } }')
        $p.Runtimes[0].Clave | Should Be 'java'
        $p.Runtimes[1].Clave | Should Be 'maven'
    }

    It "senala un runtime desconocido" {
        $p = Read-DevEnvLock -Config (Lock '{ "runtimes": { "rust": { "linea": "1.0" } } }')
        ($p.Errores -join ' ') | Should Match 'rust'
    }

    It "senala una entrada sin linea ni exacta" {
        $p = Read-DevEnvLock -Config (Lock '{ "runtimes": { "python": { "fijable": true } } }')
        ($p.Errores -join ' ') | Should Match 'ni linea ni exacta'
    }

    It "con solo exacta y sin linea, la usa igualmente" {
        $p = Read-DevEnvLock -Config (Lock '{ "runtimes": { "git": { "exacta": "2.55.0.5" } } }')
        $p.Errores.Count       | Should Be 0
        $p.Runtimes[0].Version | Should Be '2.55.0.5'
    }

    It "rechaza un lock de una version mas nueva que el kit" {
        $p = Read-DevEnvLock -Config (Lock '{ "version": 99, "runtimes": { "python": { "linea": "3.12" } } }')
        ($p.Errores -join ' ') | Should Match 'version 99'
    }

    It "tolera un lock nulo o sin runtimes" {
        (Read-DevEnvLock -Config $null).Errores.Count | Should BeGreaterThan 0
        (Read-DevEnvLock -Config (Lock '{ "version": 1 }')).Errores.Count | Should BeGreaterThan 0
    }

    # Un lock que solo sabe anotar un Java no reproduce la maquina que tiene el
    # 21 y el 25, que es justo lo que se queria fijar.
    It "fija varias lineas del mismo runtime" {
        $p = Read-DevEnvLock -Config (Lock '{ "runtimes": { "java": [ { "linea": "21", "exacta": "jdk-21.0.12.1+1", "fijable": true }, { "linea": "25", "exacta": "jdk-25.0.4.1+1", "fijable": true } ] } }')
        $p.Errores.Count  | Should Be 0
        $p.Runtimes.Count | Should Be 2
        ($p.Runtimes.Exacta -join ',') | Should Be 'jdk-21.0.12.1+1,jdk-25.0.4.1+1'
    }

    It "una entrada suelta sigue funcionando igual" {
        $p = Read-DevEnvLock -Config (Lock '{ "runtimes": { "java": { "linea": "25", "exacta": "jdk-25.0.4.1+1" } } }')
        $p.Runtimes.Count | Should Be 1
    }

    It "recoge a que JDK va el shell por defecto de Maven" {
        $p = Read-DevEnvLock -Config (Lock '{ "runtimes": { "maven": { "linea": "3.9", "java": "21" } } }')
        $p.Runtimes[0].Java | Should Be '21'
    }

    # Si esto se desalinea, el lock pediria versiones que el Setup rechaza.
    # Los nueve son fijables desde que Java, Angular, .NET y VS Code aceptan la
    # version exacta en su propio parametro; antes solo lo eran cinco.
    It "los nueve runtimes se pueden fijar" {
        foreach ($e in (Get-RuntimeCatalog)) {
            $e.Fijable | Should Be $true
        }
    }

    # Fijable sin parametro con que pedirlo seria mentira: Restore-Env no
    # tendria como pasar la version.
    It "todo runtime fijable tiene parametro de version" {
        foreach ($e in (Get-RuntimeCatalog | Where-Object { $_.Fijable })) {
            [string]::IsNullOrWhiteSpace($e.ParamVersion) | Should Be $false
        }
    }
}

Describe "Split-RuntimeVersionSpec" {

    # Los Setup aceptan la linea y la version exacta en el MISMO parametro, para
    # que un lock pueda fijarla sin necesitar otro distinto por runtime. Esto es
    # lo que distingue una forma de la otra, y no es igual para todos: la de
    # Java lleva prefijo y un '+', la de Angular es un semver.

    It "Java: reconoce el release exacto y saca su linea" {
        $r = Split-RuntimeVersionSpec -Clave java -Spec 'jdk-21.0.9+10'
        $r.Linea  | Should Be '21'
        $r.Exacta | Should Be 'jdk-21.0.9+10'
    }

    It "Java: la linea sola no fija nada" {
        $r = Split-RuntimeVersionSpec -Clave java -Spec '21'
        $r.Linea  | Should Be '21'
        $r.Exacta | Should BeNullOrEmpty
    }

    It "Java: acepta el release sin el prefijo jdk- y lo normaliza" {
        $r = Split-RuntimeVersionSpec -Clave java -Spec '21.0.9+10'
        $r.Linea  | Should Be '21'
        $r.Exacta | Should Be 'jdk-21.0.9+10'
    }

    It "Angular: 20.3.35 es exacta de la linea 20" {
        $r = Split-RuntimeVersionSpec -Clave angular -Spec '20.3.35'
        $r.Linea  | Should Be '20'
        $r.Exacta | Should Be '20.3.35'
    }

    It "Angular: 20 es solo la linea" {
        (Split-RuntimeVersionSpec -Clave angular -Spec '20').Exacta | Should BeNullOrEmpty
    }

    # .NET y VS Code tienen linea de DOS componentes, no uno: 10.0 y 1.135.
    It ".NET: 10.0.400 es exacta del canal 10.0" {
        $r = Split-RuntimeVersionSpec -Clave dotnet -Spec '10.0.400'
        $r.Linea  | Should Be '10.0'
        $r.Exacta | Should Be '10.0.400'
    }

    It ".NET: 10.0 es solo el canal" {
        $r = Split-RuntimeVersionSpec -Clave dotnet -Spec '10.0'
        $r.Linea  | Should Be '10.0'
        $r.Exacta | Should BeNullOrEmpty
    }

    It "VS Code: 1.135.0 es exacta de la linea 1.135" {
        $r = Split-RuntimeVersionSpec -Clave vscode -Spec '1.135.0'
        $r.Linea  | Should Be '1.135'
        $r.Exacta | Should Be '1.135.0'
    }

    It "vacio no pide nada" {
        $r = Split-RuntimeVersionSpec -Clave java -Spec ''
        $r.Linea  | Should BeNullOrEmpty
        $r.Exacta | Should BeNullOrEmpty
    }

    # La linea que devuelve tiene que servir para componer el nombre de carpeta
    # del catalogo; si no, se instalaria en un sitio y se buscaria en otro.
    It "la linea encaja con el patron de carpeta del catalogo" {
        $casos = @{ java = 'jdk-21.0.9+10'; angular = '20.3.35'; dotnet = '10.0.400'; vscode = '1.135.0' }
        foreach ($clave in $casos.Keys) {
            $e = @(Get-RuntimeCatalog | Where-Object { $_.Clave -eq $clave })[0]
            $linea = (Split-RuntimeVersionSpec -Clave $clave -Spec $casos[$clave]).Linea
            $carpeta = switch ($clave) {
                'java'    { "jdk-$linea" }
                'angular' { "angular-v$linea" }
                default   { "$clave-$linea" }
            }
            $carpeta | Should Match $e.Patron
        }
    }
}

Describe "Expand-BundledRuntime" {

    # Los archivos de los runtimes no vienen todos igual, y equivocarse deja la
    # instalacion un nivel mas abajo o mas arriba de donde toca:
    #   con envoltorio  el zip trae dentro una carpeta (node-vX, apache-maven-X)
    #   plano           el zip vuelca su contenido directo (dotnet, vscode)
    # El tercer modo, el autoextraible de PortableGit, no se puede probar con un
    # zip sintetico porque necesita el .exe real.

    function NuevoTemp {
        $d = Join-Path ([System.IO.Path]::GetTempPath()) ("exp-" + [Guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $d -Force | Out-Null
        return $d
    }

    function ZipDe($origen, $destino) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [System.IO.Compression.ZipFile]::CreateFromDirectory($origen, $destino)
    }

    It "con envoltorio, sube el contenido un nivel" {
        $t = NuevoTemp
        try {
            # Un zip que dentro trae "apache-maven-3.9.16\bin\mvn.cmd"
            $src = Join-Path $t "src"
            New-Item -ItemType Directory -Path (Join-Path $src "apache-maven-3.9.16\bin") -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $src "apache-maven-3.9.16\bin\mvn.cmd") -Value 'x'
            $zip = Join-Path $t "a.zip"
            ZipDe $src $zip

            $destino = Join-Path $t "maven-3.9"
            $e = [PSCustomObject]@{ Envoltorio = $true; Sfx = $false }
            Expand-BundledRuntime -Archivo $zip -Destino $destino -Entrada $e | Should Be $true

            # El bin queda directamente bajo maven-3.9, no bajo otra carpeta.
            Test-Path (Join-Path $destino "bin\mvn.cmd") | Should Be $true
        }
        finally { Remove-Item $t -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "plano, deja el contenido tal cual" {
        $t = NuevoTemp
        try {
            $src = Join-Path $t "src"
            New-Item -ItemType Directory -Path $src -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $src "dotnet.exe") -Value 'x'
            $zip = Join-Path $t "b.zip"
            ZipDe $src $zip

            $destino = Join-Path $t "dotnet-10.0"
            $e = [PSCustomObject]@{ Envoltorio = $false; Sfx = $false }
            Expand-BundledRuntime -Archivo $zip -Destino $destino -Entrada $e | Should Be $true

            Test-Path (Join-Path $destino "dotnet.exe") | Should Be $true
        }
        finally { Remove-Item $t -Recurse -Force -ErrorAction SilentlyContinue }
    }

    # Si el zip con envoltorio trae MAS de una carpeta arriba no hay envoltorio
    # que quitar, y hay que volcarlo todo en vez de perder contenido.
    It "con envoltorio pero varias carpetas arriba, no pierde nada" {
        $t = NuevoTemp
        try {
            $src = Join-Path $t "src"
            New-Item -ItemType Directory -Path (Join-Path $src "uno") -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $src "dos") -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $src "uno\a.txt") -Value 'a'
            Set-Content -LiteralPath (Join-Path $src "dos\b.txt") -Value 'b'
            $zip = Join-Path $t "c.zip"
            ZipDe $src $zip

            $destino = Join-Path $t "x"
            $e = [PSCustomObject]@{ Envoltorio = $true; Sfx = $false }
            Expand-BundledRuntime -Archivo $zip -Destino $destino -Entrada $e | Should Be $true

            Test-Path (Join-Path $destino "uno\a.txt") | Should Be $true
            Test-Path (Join-Path $destino "dos\b.txt") | Should Be $true
        }
        finally { Remove-Item $t -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

Describe "Cobertura del catalogo" {

    # ESTA es la prueba que faltaba. El catalogo existe desde hace tiempo, pero
    # nada obligaba a que los comandos lo siguieran: se anadieron seis runtimes
    # y Export-Env e Import-Env se quedaron en tres, asi que el bundle
    # "portable" ignoraba en silencio Git, Maven, Gradle, .NET y VS Code.
    # Nadie se entero hasta que se comprobo a mano meses despues.
    #
    # A partir de aqui, anadir un runtime al catalogo y olvidarse de un comando
    # pone la suite en rojo el mismo dia.

    $scripts  = Join-Path (Split-Path -Parent $PSScriptRoot) "scripts"
    $catalogo = Get-RuntimeCatalog

    # El mismo descuido, en otro archivo: .gitignore listaba las carpetas de los
    # cuatro runtimes originales y se quedo ahi. Quien clona el kit dentro del
    # workspace veia aparecer Node\, Git\, Maven\, Gradle\, Dotnet\ y VSCode\
    # como sin seguimiento, y basta un "git add ." distraido para acabar
    # subiendo un JDK entero al repositorio.
    It "el .gitignore cubre la carpeta de los $($catalogo.Count) runtimes" {
        $gitignore = Get-Content -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) ".gitignore")

        foreach ($e in $catalogo) {
            $reglas = @($gitignore | Where-Object { $_.Trim() -eq "/$($e.Carpeta)/" })
            if ($reglas.Count -eq 0) {
                throw "Falta /$($e.Carpeta)/ en .gitignore (runtime $($e.Nombre))"
            }
        }
    }

    # Y las que no son del catalogo, sacadas de donde las define el kit: con
    # MariaDB\ (2.11.0) volvio a pasar, porque la prueba de arriba solo miraba
    # el catalogo.
    It "y tambien las demas carpetas que crea el kit: Apps, VCRuntime, Android, Php y MariaDB" {
        $raiz = Split-Path -Parent $PSScriptRoot
        . (Join-Path $raiz 'lib\php\Base.ps1')
        . (Join-Path $raiz 'lib\android\Base.ps1')
        $gitignore = @(Get-Content -LiteralPath (Join-Path $raiz ".gitignore") | ForEach-Object { $_.Trim() })
        $carpetas = @($KitExtraFolders) + @($PhpRoot, $MariaDbRoot, $AndroidRoot | ForEach-Object { Split-Path -Leaf $_ })
        ($carpetas -join ' ') | Should Be 'VCRuntime Apps Php MariaDB Android'
        @($carpetas | Where-Object { $gitignore -notcontains "/$_/" }) -join ' ' | Should Be ''
    }

    # Get-RuntimeFolderName y Patron son las dos mitades de lo mismo: uno compone
    # el nombre de la carpeta y el otro lo reconoce. Si dejan de encajar, el kit
    # instala en un sitio y busca en otro.
    #
    # La linea de prueba se saca del propio Patron en vez de escribirla aqui, para
    # que un runtime nuevo entre en la prueba por existir en el catalogo.
    #
    # Esta es la comprobacion que le faltaba a la copia del switch que habia en
    # Doctor: componia "angular-20" cuando la carpeta es "angular-v20".
    It "el nombre de carpeta que se compone es el que el catalogo reconoce" {
        foreach ($e in $catalogo) {
            $linea = if ($e.Patron -match '\\d\+\\\.\\d\+') { '9.9' } else { '9' }

            $carpeta = Get-RuntimeFolderName -Entrada $e -Linea $linea
            if ($carpeta -notmatch $e.Patron) {
                throw "$($e.Nombre): compone '$carpeta' y su patron es '$($e.Patron)'"
            }
            $Matches[1] | Should Be $linea
        }
    }

    It "la ruta de instalacion cuelga de la carpeta del runtime" {
        foreach ($e in $catalogo) {
            $linea = if ($e.Patron -match '\\d\+\\\.\\d\+') { '9.9' } else { '9' }
            $ruta = Get-RuntimeInstallPath -Entrada $e -Linea $linea

            $ruta | Should Be (Join-Path (Join-Path $WorkspaceRoot $e.Carpeta) (Get-RuntimeFolderName -Entrada $e -Linea $linea))
        }
    }

    # Los comandos que deben admitir -Runtime con TODOS los del catalogo.
    $conValidateSet = @('Doctor-Env', 'Update-Env', 'Uninstall-Env', 'Use-Env', 'Export-Env', 'Import-Env', 'Verify-Env')

    foreach ($nombre in $conValidateSet) {
        It "$nombre admite los $($catalogo.Count) runtimes del catalogo" {
            $txt = Get-Content (Resolve-KitScript -Nombre "$nombre.ps1") -Raw

            # Doctor no tiene -Runtime; se comprueba que nombre cada carpeta. Sus
            # comprobaciones viven en lib\Doctor.ps1 y sus partes (lib\doctor\).
            if ($nombre -eq 'Doctor-Env') {
                $txt += Get-Content (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib\Doctor.ps1') -Raw
                foreach ($p in Get-ChildItem (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib\doctor') -Filter *.ps1) { $txt += Get-Content -LiteralPath $p.FullName -Raw }
                foreach ($e in $catalogo) {
                    $txt | Should Match ([regex]::Escape($e.Carpeta))
                }
                return
            }

            $m = [regex]::Match($txt, "ValidateSet\(([^)]*)\)")
            $m.Success | Should Be $true
            foreach ($e in $catalogo) {
                $m.Groups[1].Value | Should Match ([regex]::Escape("'$($e.Carpeta)'"))
            }
        }
    }

    # VCRuntime\ y Apps\ los deja el kit igual que un runtime. Se quedaron fuera
    # de exportar, verificar y desinstalar justo por no estar en el catalogo.
    foreach ($nombre in @('Export-Env', 'Import-Env', 'Uninstall-Env', 'Verify-Env')) {
        It "$nombre admite tambien VCRuntime y Apps" {
            $txt = Get-Content (Resolve-KitScript -Nombre "$nombre.ps1") -Raw
            $m = [regex]::Match($txt, "ValidateSet\(([^)]*)\)")
            $m.Success | Should Be $true
            $KitExtraFolders.Count | Should Not Be 0
            foreach ($c in $KitExtraFolders) { $m.Groups[1].Value | Should Match ([regex]::Escape("'$c'")) }
        }
    }

    It "todo runtime empaquetable sabe decir su archivo de descarga" {
        foreach ($e in ($catalogo | Where-Object { $_.Bundle })) {
            # No se llama a la red: solo se comprueba que Get-BundleArchiveInfo
            # contempla la clave, que es lo que se olvida al anadir un runtime.
            $cuerpo = (Get-Command Get-BundleArchiveInfo).Definition
            $cuerpo | Should Match ([regex]::Escape("'$($e.Clave)'"))
        }
    }

    It "todo runtime empaquetable sabe regenerar su shell" {
        foreach ($e in ($catalogo | Where-Object { $_.Bundle })) {
            (Get-Command Write-RuntimeShell).Definition | Should Match ([regex]::Escape("'$($e.Clave)'"))
        }
    }

    # Sin estos metadatos, Expand-BundledRuntime no sabe si el zip trae carpeta
    # dentro y dejaria el runtime un nivel mas abajo de donde toca.
    It "todo runtime empaquetable declara como viene empaquetado" {
        foreach ($e in ($catalogo | Where-Object { $_.Bundle })) {
            ($null -ne $e.Envoltorio) | Should Be $true
            ($null -ne $e.Sfx)        | Should Be $true
        }
    }

    It "los que NO se empaquetan tienen su tratamiento propio en Export-Env" {
        $txt = Get-Content (Resolve-KitScript -Nombre "Export-Env.ps1") -Raw
        foreach ($e in ($catalogo | Where-Object { -not $_.Bundle })) {
            $txt | Should Match "Get-$($e.Carpeta)Entries"
        }
    }

    It "Restore-Env no nombra runtimes: los saca del catalogo" {
        $txt = Get-Content (Resolve-KitScript -Nombre "Restore-Env.ps1") -Raw
        $txt | Should Match 'Get-RuntimeCatalog'
    }

    # El menu construye sus opciones de instalacion recorriendo el catalogo. Si
    # alguien las escribiera a mano, un runtime nuevo no apareceria y nadie se
    # enteraria hasta echarlo en falta. Con sus opciones de verdad (las de
    # lib\Menu.ps1), y no buscando un nombre en su texto: Get-RuntimeCatalog
    # sale en el menu en mas sitios que ese.
    It "el menu ofrece instalar cada runtime del catalogo, y en su orden" {
        $kit = Split-Path -Parent $PSScriptRoot
        $instalar = & { . (Join-Path $kit 'lib\Menu.ps1'); @(Get-Opciones | Where-Object { $_.Grupo -eq 'INSTALAR' } | ForEach-Object { "$($_.Clave)=$($_.Bat)" }) }
        ($instalar -join ' ') | Should Be (@(Get-RuntimeCatalog | ForEach-Object { "$($_.Clave)=Setup-$($_.Carpeta)Env.bat" }) -join ' ')
    }

    # Que todos los .bat que invoca el menu existan se prueba en Menu.Tests.ps1,
    # con sus opciones de verdad (Get-Opciones) y no leyendo su texto.

    # Los Setup y los Start se componen a partir del catalogo, asi que se
    # comprueban aparte de los literales.
    It "existen el Setup y el Start de cada runtime del catalogo" {
        $raiz = Split-Path -Parent $PSScriptRoot
        foreach ($e in $catalogo) {
            # Por el resolutor, igual que el menu: bin\ tiene subcarpetas y
            # componer la ruta aqui a mano volveria a desalinear prueba y codigo.
            if (-not (Resolve-KitCommand -Nombre "Setup-$($e.Carpeta)Env.bat")) { throw "falta el Setup de $($e.Nombre)" }
            if (-not (Resolve-KitCommand -Nombre "Start-$($e.Carpeta)Env.bat")) { throw "falta el Start de $($e.Nombre)" }
        }
    }
}

Describe "Resolve-RuntimeFromPath" {

    # Traduce "esta carpeta esta tapada en el PATH" a "esto se arregla con
    # Use-Env -Runtime Java -Version 25", que es lo que permite a Doctor
    # ofrecer la reparacion en vez de limitarse a contar el problema.

    It "reconoce el bin de un JDK del kit" {
        $r = Resolve-RuntimeFromPath -Path (Join-Path $WorkspaceRoot 'Java\jdk-25\bin')
        $r.Runtime | Should Be 'Java'
        $r.Version | Should Be '25'
    }

    It "reconoce la carpeta de un Python del kit" {
        $r = Resolve-RuntimeFromPath -Path (Join-Path $WorkspaceRoot 'Python\python-3.12')
        $r.Runtime | Should Be 'Python'
        $r.Version | Should Be '3.12'
    }

    It "reconoce una subcarpeta profunda" {
        $r = Resolve-RuntimeFromPath -Path (Join-Path $WorkspaceRoot 'Python\python-3.12\Scripts')
        $r.Version | Should Be '3.12'
    }

    It "el nombre que devuelve sirve tal cual para Use-Env" {
        $valida = @('Angular','Python','Java','Node','Git','Maven','Gradle','Dotnet','VSCode')
        foreach ($e in (Get-RuntimeCatalog)) {
            $valida -contains $e.Carpeta | Should Be $true
        }
    }

    It "devuelve nulo para algo ajeno al kit" {
        Resolve-RuntimeFromPath -Path 'C:\Program Files\Java\jdk1.8.0_202\bin' | Should BeNullOrEmpty
        Resolve-RuntimeFromPath -Path 'C:\Program Files\nodejs' | Should BeNullOrEmpty
    }

    # Una carpeta con nombre libre dentro de la raiz de un runtime no es del
    # kit: solo cuentan las que siguen su patron.
    It "devuelve nulo para una carpeta que no sigue el patron" {
        Resolve-RuntimeFromPath -Path (Join-Path $WorkspaceRoot 'Java\mi-jdk-a-mano\bin') | Should BeNullOrEmpty
    }

    It "tolera vacio" {
        Resolve-RuntimeFromPath -Path '' | Should BeNullOrEmpty
    }
}

Describe "Get-RuntimeCatalog" {

    # El catalogo es el unico sitio que sabe como se instala cada runtime. Si
    # una entrada esta mal, Restore-Env falla en tiempo de ejecucion y no al
    # leerse, asi que conviene comprobar la forma aqui.
    $catalogo = Get-RuntimeCatalog

    It "no repite claves" {
        ($catalogo.Clave | Sort-Object -Unique).Count | Should Be $catalogo.Count
    }

    It "cada entrada apunta a un script que existe" {
        $scripts = Join-Path (Split-Path -Parent $PSScriptRoot) "scripts"
        foreach ($e in $catalogo) {
            # Por el resolutor: el catalogo no dice en que subcarpeta viven.
            [string]::IsNullOrEmpty((Resolve-KitScript -Nombre $e.Script)) | Should Be $false
        }
    }

    It "cada patron de carpeta captura un grupo" {
        foreach ($e in $catalogo) {
            $e.Patron | Should Match '\('
        }
    }

    It "las claves van en minuscula, que es como se escriben en el JSON" {
        foreach ($e in $catalogo) {
            $e.Clave | Should Be $e.Clave.ToLowerInvariant()
        }
    }

    # Uninstall-Env -Everything compone las carpetas a barrer con
    # Join-Path $WorkspaceRoot $e.Carpeta. Una Carpeta vacia daria la RAIZ DEL
    # WORKSPACE, o sea la carpeta que contiene el kit y todos los proyectos del
    # usuario, y esa se borraria por "estar vacia". Es la propiedad mas critica
    # del catalogo entero.
    It "ninguna Carpeta esta vacia: compondrian la raiz del workspace" {
        foreach ($e in $catalogo) {
            [string]::IsNullOrWhiteSpace($e.Carpeta) | Should Be $false
        }
    }

    It "ninguna Carpeta escapa hacia arriba" {
        foreach ($e in $catalogo) {
            $e.Carpeta | Should Not Match '\.\.'
            $e.Carpeta | Should Not Match '^[A-Za-z]:'
            $e.Carpeta | Should Not Match '^[\\/]'
        }
    }

    It "no hay dos runtimes compartiendo carpeta" {
        ($catalogo.Carpeta | Sort-Object -Unique).Count | Should Be $catalogo.Count
    }

    # Sin firmante esperado, Doctor solo puede DECIR quien firma; con el, puede
    # detectar una suplantacion. Declarar uno sin el otro deja la comprobacion a
    # medias sin que se note.
    It "ExeFirma y FirmanteEsperado van juntos o no van" {
        foreach ($e in $catalogo) {
            if ($e.ExeFirma) {
                [string]::IsNullOrWhiteSpace($e.FirmanteEsperado) | Should Be $false
            }
            else {
                [string]::IsNullOrWhiteSpace($e.FirmanteEsperado) | Should Be $true
            }
        }
    }

    It "el ejecutable a firmar es una ruta relativa" {
        foreach ($e in ($catalogo | Where-Object { $_.ExeFirma })) {
            $e.ExeFirma | Should Not Match '^[A-Za-z]:'
            $e.ExeFirma | Should Not Match '\.\.'
        }
    }
}

Describe "La carpeta de cada runtime sale del catalogo (Get-RuntimeRoot)" {

    It "es la Carpeta de su entrada dentro de la de trabajo, y sigue a la de trabajo" {
        foreach ($e in (Get-RuntimeCatalog)) { Get-RuntimeRoot -Clave $e.Clave | Should Be (Join-Path $WorkspaceRoot $e.Carpeta) }
        $antes = $WorkspaceRoot
        try {
            $WorkspaceRoot = 'C:\otra\carpeta'
            Get-RuntimeRoot java | Should Be 'C:\otra\carpeta\Java'
        }
        finally { $WorkspaceRoot = $antes }
    }

    It "una clave que no esta en el catalogo es un error, no una ruta inventada" {
        { Get-RuntimeRoot -Clave 'cobol' } | Should Throw 'cobol'
    }

    # Estaba escrita a mano ("Join-Path $WorkspaceRoot 'Java'") en 84 sitios de
    # 31 archivos. Con el nombre de una Carpeta del catalogo entre comillas, o
    # de una de las demas carpetas del kit (Get-KitCarpeta), sola o con algo
    # detras ("Python\python-3.12", "Apps\tools": se escapaban).
    It "nadie la escribe a mano, ni las demas carpetas del kit" {
        $nombres = @(Get-RuntimeCatalog | ForEach-Object { $_.Carpeta }) + @((Get-Command Get-KitCarpeta).Parameters['Nombre'].Attributes | Where-Object { $_.ValidValues } | ForEach-Object { $_.ValidValues })
        $carpetas = @($nombres | ForEach-Object { [regex]::Escape($_) }) -join '|'
        $rx = "Join-Path \`$WorkspaceRoot\s+['""]($carpetas)(['""]|\\)|\`$WorkspaceRoot\\($carpetas)\b"
        $mal = @()
        $kit = Split-Path -Parent $PSScriptRoot
        foreach ($f in Get-ChildItem -LiteralPath (Join-Path $kit 'lib'), (Join-Path $kit 'scripts'), (Join-Path $kit 'tools') -Filter '*.ps1' -Recurse) {
            $n = 0
            foreach ($l in [IO.File]::ReadAllLines($f.FullName)) { $n++; if ($l -match $rx) { $mal += "$($f.Name):$n" } }
        }
        $mal -join ', ' | Should Be ''
    }

    It "Get-RuntimeEntrada da la entrada de una clave, y una que no esta es un error" {
        (Get-RuntimeEntrada java).Carpeta | Should Be 'Java'
        { Get-RuntimeEntrada -Clave 'cobol' } | Should Throw 'cobol'
    }

    It "Set-RuntimeRootVariables deja una variable por runtime del catalogo en quien la llama" {
        & {
            Set-RuntimeRootVariables
            foreach ($e in (Get-RuntimeCatalog)) { (Get-Variable -Name "$($e.Carpeta)Root" -Scope 0 -ValueOnly) | Should Be (Get-RuntimeRoot -Clave $e.Clave) }
        }
    }

    It "Doctor y Update-Env la usan, y no las escriben una a una" {
        $kit = Split-Path -Parent $PSScriptRoot
        foreach ($f in (Join-Path $kit 'lib\doctor\Base.ps1'), (Resolve-KitScript -Nombre 'Update-Env.ps1')) {
            $t = Get-Content -LiteralPath $f -Raw
            $t | Should Match '(?m)^Set-RuntimeRootVariables\r?$'
            $t | Should Not Match '(?m)^\$\w+Root\s*=\s*Get-RuntimeRoot'
        }
    }
}

Describe "Las demas carpetas del kit (Get-KitCarpeta)" {

    It "Apps, VCRuntime, Php, MariaDB y Android, en la de trabajo del MOMENTO: las pruebas la cambian" {
        $antes = $WorkspaceRoot
        try {
            $WorkspaceRoot = 'C:\otra\carpeta'
            (@('Apps', 'VCRuntime', 'Php', 'MariaDB', 'Android') | ForEach-Object { Get-KitCarpeta $_ }) -join '|' |
                Should Be 'C:\otra\carpeta\Apps|C:\otra\carpeta\VCRuntime|C:\otra\carpeta\Php|C:\otra\carpeta\MariaDB|C:\otra\carpeta\Android'
        }
        finally { $WorkspaceRoot = $antes }
        { Get-KitCarpeta -Nombre 'Windows' } | Should Throw
    }

    It "incluye las de VCRuntime y Apps que se llevan y se quitan ($KitExtraFolders)" {
        $validas = @((Get-Command Get-KitCarpeta).Parameters['Nombre'].Attributes | Where-Object { $_.ValidValues } | ForEach-Object { $_.ValidValues })
        @($KitExtraFolders | Where-Object { $validas -notcontains $_ }).Count | Should Be 0
    }

    # Rehacer los shells (Update-GeneratedShells) escribe: con una ruta fijada
    # al cargar, una prueba que cambia la carpeta de trabajo reescribiria los de
    # verdad. Paso al preparar este cambio, antes de ejecutar nada.
    It "lo que escribe en ellas las pide al momento, no las fija al cargar" {
        $kit = Split-Path -Parent $PSScriptRoot
        $corp = Get-Content -LiteralPath (Join-Path $kit 'lib\CorpNet.ps1') -Raw
        @([regex]::Matches($corp, "Join-Path \(Get-KitCarpeta Android\) 'android-shell\.bat'")).Count | Should Be 2
        @([regex]::Matches($corp, 'Get-ChildItem \(Get-KitCarpeta Php\) -Directory')).Count | Should Be 2
        (Get-Content -LiteralPath (Join-Path $kit 'lib\Common.ps1') -Raw) | Should Not Match '(?m)^\$(Apps|VCRuntime|Php|MariaDb|Android)Root\s*='
        (Get-Command Get-VCRuntimeFolder).Definition | Should Match 'Join-Path \(Get-KitCarpeta VCRuntime\)'
    }
}

Describe "El shell de cada runtime: el nombre del catalogo es el que escribe su Write-*Shell" {

    # Use-Env lo compone con Get-RuntimeShellPath; si un Write-*Shell cambiara
    # el nombre, activar ese runtime dejaria de encontrar su shell.
    $d = Join-Path ([IO.Path]::GetTempPath()) ("shells-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    $escribe = @{
        python  = { param($r) Write-PythonShell -PythonPath $r -Version '3.12' }
        java    = { param($r) Write-JavaShell -JdkPath $r -Major '21' -Release 'jdk-21.0.5+11' }
        node    = { param($r) Write-NodeShell -NodePath $r -Version '22.5.0' }
        angular = { param($r) Write-AngularShell -AngularPath $r -NodePath $r -Version '22' -NodeVersion '22.5.0' }
        git     = { param($r) Write-GitShell -GitPath $r -Version '2.55.1' }
        maven   = { param($r) Write-BuildToolShell -Tool Maven -ToolPath $r -Version '3.9.9' }
        gradle  = { param($r) Write-BuildToolShell -Tool Gradle -ToolPath $r -Version '9.7.1' }
        dotnet  = { param($r) Write-DotnetShell -DotnetPath $r -Version '10.0.100' -Channel '10.0' }
        vscode  = { param($r) Write-VSCodeShell -VSCodePath $r -Version '1.135.0' }
    }
    $lineas = @{ python = '3.12'; java = '21'; node = '22'; angular = '22'; git = '2.55'; maven = '3.9'; gradle = '9.7'; dotnet = '10.0'; vscode = '1.135' }

    It "estan todos los del catalogo" {
        (@(Get-RuntimeCatalog | Where-Object { -not $escribe.ContainsKey($_.Clave) }) | ForEach-Object { $_.Clave }) -join ',' | Should Be ''
    }

    foreach ($e in (Get-RuntimeCatalog)) {
        It "$($e.Nombre): $($e.Shell)" {
            $r = Join-Path $d $e.Clave
            New-Item -ItemType Directory -Path $r -Force | Out-Null
            $hecho = @(& $escribe[$e.Clave] $r | Where-Object { $_ -is [string] -and $_ -like '*.bat' })[0]
            Split-Path -Leaf $hecho | Should Be (Split-Path -Leaf (Get-RuntimeShellPath -Entrada $e -Linea $lineas[$e.Clave]))
            Split-Path -Parent (Get-RuntimeShellPath -Entrada $e -Linea $lineas[$e.Clave]) | Should Be (Get-RuntimeInstallPath -Entrada $e -Linea $lineas[$e.Clave])
        }
    }

    It "Use-Env compone el shell asi, sin escribirlos a mano" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Use-Env.ps1') -Raw
        $t | Should Match 'return \(Get-RuntimeShellPath -Entrada \$e -Linea \$Ver\)'
        $t | Should Not Match '-shell\.bat"\)'
    }

    Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue
}

Describe "VCRuntime\ y Apps\ (Get-KitExtraItems y el manifiesto de archivos)" {

    $raiz = Join-Path ([IO.Path]::GetTempPath()) ("extras-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    foreach ($d in @('VCRuntime\vc-2012\x86', 'VCRuntime\vc-2012\x64', 'VCRuntime\vc-2013\x86', 'VCRuntime\vc-2013\arm64', 'VCRuntime\suelta', 'Apps\tools', 'Apps\MiApp\bin')) {
        New-Item -ItemType Directory -Path (Join-Path $raiz $d) -Force | Out-Null
    }
    Set-Content -LiteralPath (Join-Path $raiz 'Apps\MiApp\bin\app.exe') -Value 'exe' -NoNewline
    Set-Content -LiteralPath (Join-Path $raiz 'Apps\MiApp\leeme.txt') -Value 'hola' -NoNewline

    # La pieza de VCRuntime es cada arquitectura de cada version: es lo que se
    # descarga junto y lo que tiene sentido llevar o quitar.
    It "en VCRuntime, una pieza por version y arquitectura" {
        (@(Get-KitExtraItems -Carpeta VCRuntime -Raiz $raiz) | ForEach-Object { $_.Item } | Sort-Object) -join ',' |
            Should Be 'vc-2012\x64,vc-2012\x86,vc-2013\x86'
    }

    It "no cuenta lo que no es de una arquitectura conocida, ni carpetas sueltas" {
        @(Get-KitExtraItems -Carpeta VCRuntime -Raiz $raiz | ForEach-Object { $_.Item }) -contains 'vc-2013\arm64' | Should Be $false
    }

    It "en Apps, una pieza por app" {
        (@(Get-KitExtraItems -Carpeta Apps -Raiz $raiz) | ForEach-Object { $_.Item } | Sort-Object) -join ',' | Should Be 'MiApp,tools'
    }

    It "sin la carpeta, nada" {
        @(Get-KitExtraItems -Carpeta Apps -Raiz (Join-Path $raiz 'no-existe')).Count | Should Be 0
    }

    It "el manifiesto lleva cada archivo con su SHA-256 y ruta relativa" {
        $m = @(Get-FolderManifest -Ruta (Join-Path $raiz 'Apps\MiApp'))
        ($m.ruta | Sort-Object) -join ',' | Should Be 'bin\app.exe,leeme.txt'
        @($m | Where-Object { $_.ruta -eq 'leeme.txt' })[0].sha256 | Should Match '^[0-9a-f]{64}$'
    }

    It "Test-FolderManifest no ve nada raro en la misma carpeta" {
        $app = Join-Path $raiz 'Apps\MiApp'
        @(Test-FolderManifest -Ruta $app -Archivos @(Get-FolderManifest -Ruta $app)).Count | Should Be 0
    }

    # Lo que justifica llevar los hashes: un USB que corrompe un archivo.
    It "Test-FolderManifest senala el archivo cambiado y el que falta" {
        $app = Join-Path $raiz 'Apps\MiApp'
        $m = @(Get-FolderManifest -Ruta $app)
        Set-Content -LiteralPath (Join-Path $app 'leeme.txt') -Value 'otra cosa' -NoNewline
        Remove-Item -LiteralPath (Join-Path $app 'bin\app.exe')
        $malos = @(Test-FolderManifest -Ruta $app -Archivos $m)
        ($malos | Sort-Object) -join ' | ' | Should Be 'bin\app.exe: falta | leeme.txt: no coincide'
    }

    # Un bundle retocado colaba archivos de mas: se copiaban sin comprobar.
    It "Test-FolderManifest senala tambien el archivo que sobra (sin mirar mayusculas en los que no)" {
        $app = Join-Path $raiz 'Apps\Otra'
        New-Item -ItemType Directory -Path (Join-Path $app 'bin') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $app 'bin\Otra.exe') -Value 'exe' -NoNewline
        $m = @(Get-FolderManifest -Ruta $app | ForEach-Object { [ordered]@{ ruta = $_.ruta.ToUpperInvariant(); sha256 = $_.sha256 } })
        @(Test-FolderManifest -Ruta $app -Archivos $m).Count | Should Be 0
        Set-Content -LiteralPath (Join-Path $app 'bin\colado.dll') -Value 'x' -NoNewline
        (@(Test-FolderManifest -Ruta $app -Archivos $m) -join ' | ') | Should Be 'bin\colado.dll: sobra'
    }

    It "Copy-CarpetaParaLlevar copia todo salvo lo de primer nivel que se le diga" {
        $o = Join-Path $raiz 'llevar-origen'; $d = Join-Path $raiz 'llevar-destino'
        foreach ($f in 'php.exe', 'php84-shell.bat', 'ext\php_zip.dll', 'data\ibdata1', 'sub\data\queda.txt') {
            New-Item -ItemType Directory -Path (Split-Path (Join-Path $o $f)) -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $o $f) -Value 'x' -NoNewline
        }
        Copy-CarpetaParaLlevar -Origen $o -Destino $d -Sin @('php*-shell.bat', 'data')
        (@(Get-FolderManifest -Ruta $d | ForEach-Object { $_.ruta }) | Sort-Object) -join ',' | Should Be 'ext\php_zip.dll,php.exe,sub\data\queda.txt'
    }

    Remove-Item -LiteralPath $raiz -Recurse -Force -ErrorAction SilentlyContinue
}

Describe "Restore-Env: la carpeta del proyecto vale como -Path" {

    # El menu (40-42) pregunta la carpeta del proyecto, no la ruta del devenv.json:
    # desde el menu "la carpeta actual" es la del kit, y la 41 y la 42 escribian
    # alli el devenv.json. Por consola, la ruta del archivo sigue valiendo.
    $raiz = Join-Path ([IO.Path]::GetTempPath()) ("restore-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    $proy = Join-Path $raiz 'mi proyecto'
    New-Item -ItemType Directory -Path $proy -Force | Out-Null
    function Restore { param([string[]]$Argumentos)
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = Join-Path $raiz 'lad'; $env:CRIISDEVKIT_NOLOG = '1'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Restore-Env.ps1') @Argumentos 2>&1 | Out-String
            [PSCustomObject]@{ Codigo = $LASTEXITCODE; Salida = $o }
        }
        finally { $env:LOCALAPPDATA = $antes }
    }

    It "una carpeta: su devenv.json" {
        $r = Restore -Argumentos @('-Path', $proy)
        "$($r.Codigo)" | Should Be '1'
        $r.Salida | Should Match ([regex]::Escape("No existe el manifiesto: $proy\devenv.json"))
    }

    It "la ruta de un .json, tal cual" {
        $r = Restore -Argumentos @('-Path', (Join-Path $proy 'otro.json'))
        $r.Salida | Should Match ([regex]::Escape("No existe el manifiesto: $proy\otro.json"))
    }

    It "para escribir (-Save, -Lock), una carpeta que no existe se dice, sin dejar un archivo con su nombre" {
        foreach ($a in '-Save', '-Lock') {
            $r = Restore -Argumentos @($a, '-Path', (Join-Path $raiz 'no-existe'))
            "$($r.Codigo)" | Should Be '1'
            $r.Salida | Should Match ([regex]::Escape("No existe la carpeta: $(Join-Path $raiz 'no-existe')"))
        }
        Test-Path -LiteralPath (Join-Path $raiz 'no-existe') | Should Be $false
    }

    Remove-Item -LiteralPath $raiz -Recurse -Force -ErrorAction SilentlyContinue
}

Describe "El catalogo: la libreria, por partes" {

    # Como lib\Php.ps1 y lib\Android.ps1: lib\Catalog.ps1 solo carga las partes de
    # lib\catalog\ (era un solo archivo de 1400 lineas). La carpeta se llama como
    # el cargador en minusculas: es donde la busca tools\Build-PaqueteAndroid.ps1.
    It "carga todas las partes de lib\catalog, y solo esas" {
        $kit = Split-Path -Parent $PSScriptRoot
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $kit 'lib\Catalog.ps1'), [ref]$null, [ref]$null)
        $bucle = @($ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.ForEachStatementAst] })[0]
        $lista = @($bucle.Condition.FindAll({ $args[0] -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true) | ForEach-Object Value | Where-Object { $_ -like '*.ps1' })
        $hay = @(Get-ChildItem -LiteralPath (Join-Path $kit 'lib\catalog') -Filter *.ps1 | ForEach-Object { $_.Name })
        $lista.Count | Should BeGreaterThan 5
        $lista[0] | Should Be 'Base.ps1'
        (@($lista | Sort-Object) -join ' ') | Should Be (@($hay | Sort-Object) -join ' ')
        @($ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] }).Count | Should Be 0
    }

    It "y no deja sus variables de paso en quien lo carga" {
        Test-Path variable:parteCatalogo | Should Be $false
        Test-Path variable:rutaCatalogo | Should Be $false
    }

    It "sin una parte, no arranca: lo dice" {
        $kit = Split-Path -Parent $PSScriptRoot
        $tmp = Join-Path ([IO.Path]::GetTempPath()) ("catalogo-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Path (Join-Path $tmp 'lib\catalog') -Force | Out-Null
        try {
            Copy-Item -LiteralPath (Join-Path $kit 'lib\Catalog.ps1') -Destination (Join-Path $tmp 'lib')
            Copy-Item -Path (Join-Path $kit 'lib\catalog\*.ps1') -Destination (Join-Path $tmp 'lib\catalog') -Exclude 'Red.ps1'
            { & { . (Join-Path $tmp 'lib\Catalog.ps1') } } | Should Throw 'Falta lib\catalog\Red.ps1'
        }
        finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    }
}
