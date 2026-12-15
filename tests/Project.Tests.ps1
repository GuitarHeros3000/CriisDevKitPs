#Requires -Version 5.1
<#
    Pruebas de lib\Project.ps1: que pide un proyecto, leido de sus archivos.

    Todo sin red y sin instalar nada: se fabrican carpetas de proyecto con sus
    pyproject.toml, .python-version, package.json o pom.xml, y se comprueba lo
    que se deduce de ellas. Los casos salen de los proyectos reales de quien
    usa el kit: requires-python ">=3.10", ">=3.11" y ">=3.12", un .venv por
    proyecto, y alguno con uv.lock.
#>

$KitRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $KitRoot "lib\Common.ps1")
. (Join-Path $KitRoot "lib\Project.ps1")

$RaizTmp = Join-Path ([IO.Path]::GetTempPath()) ("proyecto-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $RaizTmp -Force | Out-Null

function New-Proyecto {
    param([hashtable]$Archivos = @{})
    $d = Join-Path $RaizTmp ([Guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $d -Force | Out-Null
    foreach ($k in $Archivos.Keys) {
        $f = Join-Path $d $k
        New-Item -ItemType Directory -Path (Split-Path -Parent $f) -Force | Out-Null
        [IO.File]::WriteAllText($f, $Archivos[$k])
    }
    return $d
}

Describe "Test-PythonLineSpec" {

    $casos = @(
        @{ L = '3.12'; S = '>=3.11';          E = $true }
        @{ L = '3.10'; S = '>=3.11';          E = $false }
        # Lo que cumple un parche de la linea basta: se instala el ultimo.
        @{ L = '3.11'; S = '>=3.11.4';        E = $true }
        @{ L = '3.12'; S = '>=3.10,<3.12';    E = $false }
        @{ L = '3.11'; S = '>=3.10, <3.12';   E = $true }
        @{ L = '3.12'; S = '<=3.12';          E = $true }
        @{ L = '3.12'; S = '==3.12.*';        E = $true }
        @{ L = '3.13'; S = '==3.12.*';        E = $false }
        @{ L = '3.13'; S = '==3.*';           E = $true }
        @{ L = '3.12'; S = '!=3.12.*';        E = $false }
        @{ L = '3.12'; S = '!=3.12.1';        E = $true }
        @{ L = '3.13'; S = '~=3.11';          E = $true }
        @{ L = '3.12'; S = '~=3.11.2';        E = $false }
        @{ L = '3.11'; S = '~=3.11.2';        E = $true }
    )
    foreach ($c in $casos) {
        It "$($c.L) con '$($c.S)' -> $($c.E)" {
            Test-PythonLineSpec -Linea $c.L -Spec $c.S | Should Be $c.E
        }
    }

    # Mejor decir "no lo entiendo" que adivinar y montar el venv con otra.
    It "lo que no entiende devuelve nulo, no un si o un no" {
        Test-PythonLineSpec -Linea '3.12' -Spec '>=3.11; python_version' | Should BeNullOrEmpty
    }
}

Describe "Select-PythonLine" {

    It "prefiere una ya instalada que lo cumpla: no se descarga nada" {
        Select-PythonLine -Spec '>=3.10' -Instaladas @('3.11', '3.13') | Should Be '3.13'
    }

    It "sin nada instalado, la del kit si lo cumple" {
        Select-PythonLine -Spec '>=3.11' | Should Be '3.12'
    }

    It "si la del kit no lo cumple, la mas baja que si" {
        Select-PythonLine -Spec '>=3.13' | Should Be '3.13'
        Select-PythonLine -Spec '<3.12' | Should Be '3.10'
    }

    It "si nada lo cumple, nulo" {
        Select-PythonLine -Spec '>=4.0' | Should BeNullOrEmpty
    }
}

Describe "Get-PyProjectInfo" {

    $toml = @'
[build-system]
requires = ["setuptools"]

[project]
name = "animusframe"
requires-python = ">=3.12"
dependencies = [
    "requests[security]>=2.31",   # con corchete dentro
    'pillow',
    # comentado = no cuenta
    "customtkinter==5.2.2",
]

[project.optional-dependencies]
dev = ["pytest"]
'@

    It "lee requires-python" {
        (Get-PyProjectInfo -Texto $toml).RequiresPython | Should Be '>=3.12'
    }

    # Una regex que corta en el primer "]" se quedaba en "requests[security".
    It "lee las dependencias enteras, aunque lleven corchetes" {
        ((Get-PyProjectInfo -Texto $toml).Dependencias) -join '|' | Should Be 'requests[security]>=2.31|pillow|customtkinter==5.2.2'
    }

    It "no mezcla las opcionales" {
        (Get-PyProjectInfo -Texto $toml).Dependencias -contains 'pytest' | Should Be $false
    }

    It "reconoce un proyecto de Poetry" {
        (Get-PyProjectInfo -Texto "[tool.poetry]`nname = 'x'").Poetry | Should Be $true
    }
}

Describe "Get-JavaMajorFromBuild" {

    It "Maven: maven.compiler.release" {
        Get-JavaMajorFromBuild -Tipo maven -Texto '<properties><maven.compiler.release>21</maven.compiler.release></properties>' | Should Be 21
    }
    It "Maven: java.version de Spring, tambien con 1.8" {
        Get-JavaMajorFromBuild -Tipo maven -Texto '<java.version>17</java.version>' | Should Be 17
        Get-JavaMajorFromBuild -Tipo maven -Texto '<java.version>1.8</java.version>' | Should Be 8
    }
    It "Gradle: el toolchain" {
        Get-JavaMajorFromBuild -Tipo gradle -Texto 'java { toolchain { languageVersion = JavaLanguageVersion.of(17) } }' | Should Be 17
    }
    It "Gradle: sourceCompatibility" {
        Get-JavaMajorFromBuild -Tipo gradle -Texto 'sourceCompatibility = JavaVersion.VERSION_11' | Should Be 11
    }
    It "sin nada, nulo" {
        Get-JavaMajorFromBuild -Tipo maven -Texto '<project></project>' | Should BeNullOrEmpty
    }
}

Describe "Get-VenvInfo" {

    # El .venv copiado de otra maquina: su pyvenv.cfg apunta a un Python que
    # aqui no esta, y "python" dentro de el falla sin decir eso.
    It "senala un .venv cuyo Python base ya no existe" {
        $p = New-Proyecto @{ '.venv\pyvenv.cfg' = "home = C:\no\existe\python-3.11`r`nversion = 3.11.9`r`n" }
        $v = Get-VenvInfo -Ruta (Join-Path $p '.venv')
        $v.Existe | Should Be $true
        $v.BaseExiste | Should Be $false
        $v.Linea | Should Be '3.11'
    }

    It "lee version_info, que es como lo escribe uv" {
        $p = New-Proyecto @{ '.venv\pyvenv.cfg' = "home = C:\x`r`nversion_info = 3.12.16`r`n" }
        (Get-VenvInfo -Ruta (Join-Path $p '.venv')).Version | Should Be '3.12.16'
    }

    It "sin .venv, Existe es falso" {
        (Get-VenvInfo -Ruta (Join-Path (New-Proyecto) '.venv')).Existe | Should Be $false
    }
}

Describe "Get-ProjectNeeds" {

    It "un proyecto Python con requires-python y requirements.txt" {
        $p = New-Proyecto @{ 'pyproject.toml' = "[project]`nrequires-python = `">=3.11`"`n"; 'requirements.txt' = "requests`n" }
        $n = Get-ProjectNeeds -Ruta $p
        $n.Python.Linea | Should Be '3.12'
        $n.Python.Dependencias | Should Be 'requirements'
        $n.Node | Should BeNullOrEmpty
        $n.Java | Should BeNullOrEmpty
    }

    It ".python-version manda sobre requires-python" {
        $p = New-Proyecto @{ '.python-version' = "3.11.9`n"; 'pyproject.toml' = "[project]`nrequires-python = `">=3.12`"`n" }
        $n = Get-ProjectNeeds -Ruta $p
        $n.Python.Linea | Should Be '3.11'
        $n.Python.Exacta | Should Be '3.11.9'
        $n.Python.Fuente | Should Be '.python-version'
    }

    It "sin requirements.txt, las dependencias de pyproject.toml" {
        $p = New-Proyecto @{ 'pyproject.toml' = "[project]`ndependencies = [`"pillow`", `"numpy>=2`"]`n" }
        $n = Get-ProjectNeeds -Ruta $p
        $n.Python.Dependencias | Should Be 'pyproject'
        ($n.Python.Paquetes -join ',') | Should Be 'pillow,numpy>=2'
    }

    It "avisa de que un uv.lock no se respeta" {
        $p = New-Proyecto @{ 'pyproject.toml' = "[project]`n"; 'uv.lock' = '' }
        ((Get-ProjectNeeds -Ruta $p).Python.Avisos -join ' ') | Should Match 'uv\.lock'
    }

    It "Node: engines de package.json y si hay lock" {
        $p = New-Proyecto @{ 'package.json' = '{ "name": "x", "engines": { "node": ">=20.11" } }'; 'package-lock.json' = '{}' }
        $n = Get-ProjectNeeds -Ruta $p
        $n.Node.Pista.Tipo | Should Be 'rango'
        $n.Node.Pista.Valor | Should Be '>=20.11'
        $n.Node.Lock | Should Be $true
    }

    It "Node: .nvmrc manda sobre engines" {
        $p = New-Proyecto @{ 'package.json' = '{ "engines": { "node": ">=18" } }'; '.nvmrc' = "v22.11.0`n" }
        $h = (Get-ProjectNeeds -Ruta $p).Node.Pista
        $h.Tipo | Should Be 'mayor'
        $h.Valor | Should Be '22'
    }

    It "Java con Maven sin mvnw: hay que poner Maven" {
        $p = New-Proyecto @{ 'pom.xml' = '<project><properties><maven.compiler.release>17</maven.compiler.release></properties></project>' }
        $j = (Get-ProjectNeeds -Ruta $p).Java
        $j.Mayor | Should Be 17
        $j.Maven | Should Be $true
    }

    It "con su propio mvnw no hace falta Maven" {
        $p = New-Proyecto @{ 'pom.xml' = '<project/>'; 'mvnw.cmd' = '' }
        (Get-ProjectNeeds -Ruta $p).Java.Maven | Should Be $false
    }

    It "una carpeta sin nada de esto no pide nada" {
        $n = Get-ProjectNeeds -Ruta (New-Proyecto @{ 'LEEME.md' = 'hola' })
        $n.Python | Should BeNullOrEmpty
        $n.Node | Should BeNullOrEmpty
        $n.Java | Should BeNullOrEmpty
    }

    It "un .nvmrc vacio no da error: se pasa a lo siguiente" {
        $Error.Clear()
        Get-NodeVersionHint -Ruta (New-Proyecto @{ '.nvmrc' = '' }) | Should BeNullOrEmpty
        (Get-NodeVersionHint -Ruta (New-Proyecto @{ '.nvmrc' = ''; 'package.json' = '{ "engines": { "node": ">=20" } }' })).Valor | Should Be '>=20'
        $Error.Count | Should Be 0
    }
}

Describe "Select-KitNode (la Node del kit para un proyecto)" {

    . (Join-Path $PSScriptRoot 'Helpers.ps1')

    $WorkspaceRoot = Join-Path $RaizTmp 'ws-node-vacio'

    It "sin ninguna Node en el kit: nada" {
        Select-KitNode -Proyecto (New-Proyecto @{ '.nvmrc' = '20' }) | Should BeNullOrEmpty
        Select-KitNode | Should BeNullOrEmpty
    }

    $WorkspaceRoot = Join-Path $RaizTmp 'ws-node'
    foreach ($v in '18.20.4', '20.11.1', '22.5.0') { New-NodeDePrueba -Workspace $WorkspaceRoot -Version $v | Out-Null }
    # Lo que no es una Node del kit no cuenta: sin node.exe, o con otro nombre.
    New-Item -ItemType Directory -Path (Join-Path $WorkspaceRoot 'Node\node-24') -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $WorkspaceRoot 'Node\node-v26') -Force | Out-Null
    function Elige { param($P) $n = Select-KitNode -Proyecto $P; "$($n.Mayor)|$($n.Cumple)|$(Split-Path -Leaf $n.Carpeta)" }

    It "sin proyecto, o un proyecto que no pide ninguna: la mas alta" {
        Elige $null | Should Be '22|True|node-22'
        Elige (New-Proyecto @{ 'composer.json' = '{}' }) | Should Be '22|True|node-22'
        (Select-KitNode).Pista | Should BeNullOrEmpty
    }
    It "la mayor del .nvmrc si esta; si no, la mas alta y Cumple en falso (para avisar)" {
        Elige (New-Proyecto @{ '.nvmrc' = "v20.10.0`n" }) | Should Be '20|True|node-20'
        Elige (New-Proyecto @{ '.node-version' = '18' }) | Should Be '18|True|node-18'
        Elige (New-Proyecto @{ '.nvmrc' = '16' }) | Should Be '22|False|node-22'
        (Select-KitNode -Proyecto (New-Proyecto @{ '.nvmrc' = '16' })).Pista.Valor | Should Be '16'
    }
    It "un rango del package.json: la mas alta que lo cumple, con la version exacta del node.exe" {
        Elige (New-Proyecto @{ 'package.json' = '{ "engines": { "node": ">=18 <21" } }' }) | Should Be '20|True|node-20'
        # 20.11.1 no llega a ^20.12 aunque la mayor sea la 20: ninguna encaja.
        Elige (New-Proyecto @{ 'package.json' = '{ "engines": { "node": "^20.12.0" } }' }) | Should Be '22|False|node-22'
        Elige (New-Proyecto @{ 'package.json' = '{ "engines": { "node": "^18.20.0 || ^20.10.0" } }' }) | Should Be '20|True|node-20'
    }
    It "lts/... no dice cual: la mas alta, y vale" {
        Elige (New-Proyecto @{ '.nvmrc' = 'lts/iron' }) | Should Be '22|True|node-22'
    }
}

Describe "Get-AndroidProjectInfo" {

    # La raiz declara el plugin con "apply false"; el modulo es el que lo usa.
    $raizGroovy = "plugins { id 'com.android.application' version '8.5.0' apply false }"

    It "un proyecto de los de antes: Groovy, compileSdkVersion y buildToolsVersion" {
        $p = New-Proyecto @{
            'build.gradle' = $raizGroovy
            'app\build.gradle' = "apply plugin: 'com.android.application'`nandroid {`n    compileSdkVersion 33`n    buildToolsVersion `"33.0.2`"`n    defaultConfig { minSdkVersion 26 }`n}"
        }
        $a = Get-AndroidProjectInfo -Ruta $p
        $a.CompileSdk | Should Be '33'
        $a.MinSdk | Should Be '26'
        $a.BuildTools | Should Be '33.0.2'
        $a.Fuente | Should Be 'app\build.gradle'
        $a.Agp | Should Be '8.5.0'
    }

    # Como un proyecto real de 2019: AGP en el classpath del buildscript, sin
    # bloque plugins. De la version sale el JDK (8) con que corre su Gradle.
    It "uno de 2019: el AGP del classpath del buildscript" {
        $p = New-Proyecto @{
            'build.gradle' = "buildscript {`n    repositories { google() }`n    dependencies {`n        classpath 'com.android.tools.build:gradle:3.4.2'`n    }`n}"
            'app\build.gradle' = "apply plugin: 'com.android.application'`nandroid {`n    compileSdkVersion 28`n    defaultConfig { minSdkVersion 21 }`n}"
        }
        $a = Get-AndroidProjectInfo -Ruta $p
        $a.Agp | Should Be '3.4.2'
        $a.CompileSdk | Should Be '28'
        $a.MinSdk | Should Be '21'
    }

    It "el AGP del bloque plugins de settings.gradle.kts" {
        $p = New-Proyecto @{
            'settings.gradle.kts' = "pluginManagement {`n    plugins { id(`"com.android.application`") version `"8.7.3`" }`n}"
            'app\build.gradle.kts' = "plugins { id(`"com.android.application`") }`nandroid { compileSdk = 35 }"
        }
        (Get-AndroidProjectInfo -Ruta $p).Agp | Should Be '8.7.3'
    }

    # Lo que genera Android Studio hoy: el plugin y los numeros por el catalogo.
    It "uno de ahora: Kotlin, alias del catalogo y los numeros en libs.versions.toml" {
        $p = New-Proyecto @{
            'build.gradle.kts' = 'plugins { alias(libs.plugins.android.application) apply false }'
            'app\build.gradle.kts' = "plugins { alias(libs.plugins.android.application) }`nandroid {`n    namespace = `"com.empresa.app`"`n    compileSdk = libs.versions.compileSdk.get().toInt()`n    defaultConfig { minSdk = 26 }`n}"
            'gradle\libs.versions.toml' = "[versions]`nagp = `"9.5.1`"`ncompileSdk = `"36`"`n[plugins]`nandroid-application = { id = `"com.android.application`", version.ref = `"agp`" }"
        }
        $a = Get-AndroidProjectInfo -Ruta $p
        $a.CompileSdk | Should Be '36'
        $a.MinSdk | Should Be '26'
        $a.BuildTools | Should BeNullOrEmpty
        $a.Fuente | Should Be 'app\build.gradle.kts'
        $a.Agp | Should Be '9.5.1'
    }

    It "AGP 9: compileSdk { version = release(36) }" {
        $p = New-Proyecto @{
            'app\build.gradle.kts' = "plugins { id(`"com.android.library`") }`nandroid {`n    compileSdk {`n        version = release(36)`n    }`n    defaultConfig { minSdk { version = release(26) } }`n}"
        }
        $a = Get-AndroidProjectInfo -Ruta $p
        $a.CompileSdk | Should Be '36'
        $a.MinSdk | Should Be '26'
    }

    It "un proyecto Gradle que no es de Android no lo es" {
        $p = New-Proyecto @{ 'build.gradle' = "plugins { id 'java' }`njava { toolchain { languageVersion = JavaLanguageVersion.of(21) } }" }
        Get-AndroidProjectInfo -Ruta $p | Should BeNullOrEmpty
        (Get-ProjectNeeds -Ruta $p).Android | Should BeNullOrEmpty
    }

    It "Get-ProjectNeeds lo trae junto al Java del proyecto" {
        $p = New-Proyecto @{
            'build.gradle' = $raizGroovy; 'gradlew.bat' = ''
            'app\build.gradle' = "plugins { id 'com.android.application' }`nandroid { compileSdk 34 }"
        }
        $n = Get-ProjectNeeds -Ruta $p
        $n.Android.CompileSdk | Should Be '34'
        $n.Java.Gradle | Should Be $false
    }

    It "trae los sabores de la app (product flavors), o ninguno" {
        $p = New-Proyecto @{
            'app\build.gradle' = "plugins { id 'com.android.application' }`nandroid {`n    flavorDimensions 'entorno'`n    productFlavors {`n        dev { dimension 'entorno' }`n        prod { dimension 'entorno'; isDefault true }`n    }`n}"
        }
        $a = Get-AndroidProjectInfo -Ruta $p
        ($a.Sabores -join ',') | Should Be 'dev,prod'
        $a.SaborPorDefecto | Should Be 'prod'
        $sin = New-Proyecto @{ 'app\build.gradle' = "plugins { id 'com.android.application' }`nandroid { compileSdk 34 }" }
        @((Get-AndroidProjectInfo -Ruta $sin).Sabores).Count | Should Be 0
    }
}

Describe "Get-AndroidSabores (los product flavors de una app)" {

    function Sabores { param([string]$Texto) $s = Get-AndroidSabores -Texto $Texto; "$($s.Nombres -join ',')|$($s.PorDefecto)" }

    It "en Groovy: en el orden en que se declaran, y el primero por defecto" {
        Sabores "android {`n    productFlavors {`n        prod {`n            applicationIdSuffix '.prod'`n        }`n        dev {`n            applicationIdSuffix '.dev'`n        }`n    }`n}" | Should Be 'prod,dev|prod'
    }

    It "en Kotlin, con create, register y el nombre entre comillas en Groovy" {
        Sabores "android {`n    productFlavors {`n        create(`"dev`") {`n            dimension = `"entorno`"`n        }`n        register(`"prod`") { dimension = `"entorno`" }`n        create(`"qa`")`n    }`n}" | Should Be 'dev,prod,qa|dev'
        Sabores "android { productFlavors { 'dev' { } `"prod`" { } } }" | Should Be 'dev,prod|dev'
    }

    It "el marcado con isDefault, de cualquiera de sus formas, va por defecto" {
        Sabores "productFlavors {`n create(`"dev`") { }`n create(`"prod`") { isDefault = true }`n}" | Should Be 'dev,prod|prod'
        Sabores "productFlavors {`n dev { }`n prod { setDefault(true) }`n}" | Should Be 'dev,prod|prod'
        Sabores "productFlavors {`n dev { }`n prod { isDefault.set(true) }`n}" | Should Be 'dev,prod|prod'
        Sabores "productFlavors {`n dev { isDefault = false }`n prod { }`n}" | Should Be 'dev,prod|dev'
    }

    # Paso con las pruebas de este lector: una llave dentro de una cadena o un
    # sabor comentado descuadraban los bloques.
    It "no le confunden los comentarios ni las llaves y las // dentro de cadenas" {
        $t = @"
android {
    productFlavors {
        // viejo { }
        /* otro {
        } */
        dev {
            buildConfigField 'String', 'API', '"https://dev.ejemplo.com/{id}"'
            resValue "string", "nombre", "App `${suffix}"
        }
        prod { buildConfigField "String", "API", "\"https://ejemplo.com\"" }
    }
}
"@
        Sabores $t | Should Be 'dev,prod|dev'
    }

    It "all { } y los bloques que no declaran un sabor no lo son" {
        Sabores "productFlavors {`n all { minSdk 26 }`n dev { }`n configureEach { }`n}" | Should Be 'dev|dev'
        Sabores "android {`n productFlavors.all { }`n}" | Should Be '|'
    }

    It "con varias dimensiones: un sabor de cada una, en el orden de flavorDimensions" {
        $t = "android {`n flavorDimensions += listOf(`"entorno`", `"api`")`n productFlavors {`n  create(`"min24`") { dimension = `"api`" }`n  create(`"dev`") { dimension = `"entorno`" }`n  create(`"prod`") { dimension = `"entorno`"; isDefault = true }`n  create(`"min26`") { dimension = `"api`" }`n }`n}"
        Sabores $t | Should Be 'devMin24,devMin26,prodMin24,prodMin26|prodMin24'
        # flavorDimensions de Groovy, en una linea y sin parentesis.
        Sabores "flavorDimensions 'api', 'entorno'`nproductFlavors {`n dev { dimension 'entorno' }`n min24 { dimension 'api' }`n}" | Should Be 'min24Dev|min24Dev'
    }

    It "con varias dimensiones y un sabor sin la suya no sabe juntarlos: ninguno" {
        Sabores "flavorDimensions 'entorno', 'api'`nproductFlavors {`n dev { dimension 'entorno' }`n min24 { }`n}" | Should Be '|'
        # Aunque cada dimension tenga alguno: qa se quedaria fuera sin decir nada.
        Sabores "flavorDimensions 'entorno', 'api'`nproductFlavors {`n dev { dimension 'entorno' }`n min24 { dimension 'api' }`n qa { }`n}" | Should Be '|'
    }

    It "sin productFlavors, ninguno" {
        Sabores "android {`n    buildTypes { release { minifyEnabled true } }`n}" | Should Be '|'
        Sabores '' | Should Be '|'
    }

    It "ConvertTo-GradleSinComentarios: quita los comentarios y las llaves de las cadenas, y deja lo demas" {
        ConvertTo-GradleSinComentarios -Texto "a { // x {`nb '}' `"{`" /* } */ c }" | Should Be "a { `nb ' ' `" `"   c }"
        ConvertTo-GradleSinComentarios -Texto "x = `"`"`"{ // }`"`"`" }" | Should Be "x = `"`"`"  //  `"`"`" }"
        ConvertTo-GradleSinComentarios -Texto "s = 'a\'{' }" | Should Be "s = 'a\' ' }"
        # La triple sigue en la linea siguiente (la sencilla acaba en el salto).
        ConvertTo-GradleSinComentarios -Texto "x = `"`"`"a`n{`n`"`"`" }" | Should Be "x = `"`"`"a`n `n`"`"`" }"
    }
}

Remove-Item -LiteralPath $RaizTmp -Recurse -Force -ErrorAction SilentlyContinue
