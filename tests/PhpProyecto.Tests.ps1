#Requires -Version 5.1
<#
    Pruebas de lib\Php.ps1: lo que necesita un proyecto y adaptar su codigo (83:
    Phalcon, dblib, -Adaptar), y sus variables de entorno y sus conexiones a base de
    datos (97).

    Las demas de PHP, en los otros tests\Php*.Tests.ps1 (partidas por temas: con
    Run-Tests -Paralelo cada una va en su proceso); lo que comparten, en
    tests\Php.Comun.ps1.
#>

$RaizTmp = Join-Path ([IO.Path]::GetTempPath()) ("php-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $RaizTmp -Force | Out-Null
. (Join-Path $PSScriptRoot "Php.Comun.ps1")

Describe "PHP: lo que necesita un proyecto aunque no lo declare (83)" {

    # El composer.json solo dice lo del proyecto. Un proyecto con Phalcon y
    # PostgreSQL no lo declaraba en ningun sitio: se veia al fallar.
    $p = Join-Path $RaizTmp ('necesita-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
    foreach ($d in 'controllers', 'models', 'vendor\algo\src', 'node_modules\x', 'storage\logs', 'tests') { New-Item -ItemType Directory -Path (Join-Path $p $d) -Force | Out-Null }
    [IO.File]::WriteAllText((Join-Path $p 'composer.json'), '{ "require": { "ext-intl": "*", "mpdf/mpdf": "*" } }')
    [IO.File]::WriteAllText((Join-Path $p 'composer.lock'), '{ "packages": [ { "name": "mpdf/mpdf", "require": { "php": "^7.4 || ^8.0", "ext-gd": "*", "ext-mbstring": "*" } }, { "name": "otro/sin-require" } ], "packages-dev": [ { "name": "phalcon/devtools", "require": { "php": ">=7.3", "ext-phalcon": ">4.0", "ext-PDO": "*" } } ] }')
    [IO.File]::WriteAllText((Join-Path $p 'Module.php'), "<?php`r`nnamespace App;`r`n`r`nuse phalcon\Di\Di;`r`n`r`nclass Module {`r`n  function a() { return new \PDO(`"pgsql:host=`$h;dbname=`$d`"); }`r`n  function b() { return new \PDO(`"sqlsrv:server=`$h`"); }`r`n}`r`n")
    [IO.File]::WriteAllText((Join-Path $p 'models\Img.php'), "<?php`r`n`$i = imagecreatetruecolor(10, 10);`r`n")
    # En vendor\, node_modules\ y storage\ no se mira: eso lo dice el composer.lock.
    [IO.File]::WriteAllText((Join-Path $p 'vendor\algo\src\A.php'), "<?php new SoapClient('x');")
    [IO.File]::WriteAllText((Join-Path $p 'node_modules\x\b.php'), "<?php ldap_connect('x');")
    [IO.File]::WriteAllText((Join-Path $p 'storage\logs\c.php'), "<?php new ZipArchive();")
    [IO.File]::WriteAllText((Join-Path $p '.env'), "APP_ENV=local`r`nDB_CONNECTION=mysql`r`n")
    [IO.File]::WriteAllText((Join-Path $p '.env.example'), "DATABASE_URL=`"postgresql://u:p@127.0.0.1/db`"`r`n")

    It "el composer.lock: las extensiones que piden las dependencias, y el PHP que acepta cada una" {
        $r = Get-ComposerLockRequisitos -Json ([IO.File]::ReadAllText((Join-Path $p 'composer.lock')))
        (@($r.Extensiones | ForEach-Object { "$($_.Nombre)<$($_.Paquete)" }) -join ',') | Should Be 'gd<mpdf/mpdf,mbstring<mpdf/mpdf,phalcon<phalcon/devtools,pdo<phalcon/devtools'
        (@($r.Php | ForEach-Object { "$($_.Paquete)=$($_.Restriccion)" }) -join ',') | Should Be 'mpdf/mpdf=^7.4 || ^8.0,phalcon/devtools=>=7.3'
        Get-ComposerLockRequisitos -Json '{ roto' | Should Be $null
        @((Get-ComposerLockRequisitos -Json '').Extensiones).Count | Should Be 0
    }

    It "los .php del proyecto, sin vendor\, node_modules\ ni storage\; y como mucho -Max" {
        (@(Get-PhpArchivosDelProyecto -Carpeta $p | ForEach-Object { $_.Substring($p.Length + 1) } | Sort-Object) -join ',') | Should Be 'models\Img.php,Module.php'
        @(Get-PhpArchivosDelProyecto -Carpeta $p -Max 1).Count | Should Be 1
    }

    # El de la 83 (los .php) y el de la 99 (los .js y .json de una interfaz) eran
    # dos copias del mismo recorrido.
    It "el recorrido (Get-PhpArchivosDeCarpeta): esas extensiones (en mayusculas o no) y no otras, sin bajar a las de -Fuera, por niveles y -Max como mucho" {
        $d = Join-Path $RaizTmp 'recorrido'
        foreach ($r in 'a.php', 'B.PHP', 'c.php5', 'd.js', 'sub\e.php', 'Vendor\f.php', 'sub\vendor\g.php', 'sub\h\i.php') { $x = Join-Path $d $r; New-Item -ItemType Directory -Path (Split-Path -Parent $x) -Force | Out-Null; [IO.File]::WriteAllText($x, '<?php') }
        (@(Get-PhpArchivosDeCarpeta -Carpeta $d -Extensiones '.php' -Fuera 'vendor' | ForEach-Object { $_.Substring($d.Length + 1) }) -join ',') | Should Be 'a.php,B.PHP,sub\e.php,sub\h\i.php'
        @(Get-PhpArchivosDeCarpeta -Carpeta $d -Extensiones '.php' -Max 1).Count | Should Be 1
    }

    It "el codigo y los .env: cada extension con donde se vio la primera vez (archivo y linea)" {
        $v = @(Get-PhpExtensionesDelCodigo -Carpeta $p)
        (@($v | ForEach-Object { "$($_.Nombre)=$($_.Archivo):$($_.Linea)" } | Sort-Object) -join ',') | Should Be 'gd=models\Img.php:2,pdo_mysql=.env:2,pdo_pgsql=Module.php:7,pdo_sqlsrv=Module.php:8,phalcon=Module.php:4'
    }

    It "todo junto, con su porque; y la version de PHP de cada dependencia" {
        $n = Get-PhpProyectoNecesita -Carpeta $p
        $n.Error | Should BeNullOrEmpty
        $por = @{}; foreach ($e in $n.Extensiones) { $por[$e.Nombre] = ($e.Motivos -join ' + ') }
        (@($por.Keys | Sort-Object) -join ',') | Should Be 'gd,intl,mbstring,pdo,pdo_mysql,pdo_pgsql,pdo_sqlsrv,phalcon'
        $por['intl'] | Should Be 'composer.json'
        $por['gd'] | Should Be 'mpdf/mpdf (composer.lock) + models\Img.php:2'
        $por['phalcon'] | Should Be 'phalcon/devtools (composer.lock) + Module.php:4'
        $por['pdo_pgsql'] | Should Be 'Module.php:7'
        @($n.PhpDependencias).Count | Should Be 2
    }

    # Un composer.json sin ext-* (lo normal): la 83 decia "no se pudo leer" y paraba,
    # porque una lista vacia que sale de una funcion llega como $null.
    It "sin composer.lock ni codigo que diga nada, y su composer.json sin ext-*: nada, sin error; un composer.lock roto, el error" {
        $q = Join-Path $RaizTmp ('necesita-vacio-' + [Guid]::NewGuid().ToString('N').Substring(0, 6)); New-Item -ItemType Directory -Path $q -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $q 'composer.json'), '{ "require": { "php": ">=8.1" } }')
        $n = Get-PhpProyectoNecesita -Carpeta $q
        "$(@($n.Extensiones).Count)|$(@($n.PhpDependencias).Count)|$($n.Error)" | Should Be '0|0|'
        [IO.File]::WriteAllText((Join-Path $q 'composer.lock'), '{ roto')
        (Get-PhpProyectoNecesita -Carpeta $q).Error | Should Match 'composer\.lock no se pudo leer'
    }
}
Describe "PHP: las variables de entorno de un proyecto (97)" {

    # Lo que la app lee con getenv() (la ruta de su config, sus claves), guardado
    # fuera del proyecto. (Aqui, el archivo es el de la temporal: ver la cabecera.)
    AfterEach { Remove-Item -LiteralPath $PhpVariablesProyectos -Force -ErrorAction SilentlyContinue }

    It "el nombre: letras, numeros y _; ni PATH ni las del kit" {
        foreach ($n in 'APP_CONFIG', '_X', 'db_host2') { "$n=$(Test-PhpVariableNombre -Nombre $n)" | Should Be "$n=True" }
        foreach ($n in '', '2X', 'APP-CONFIG', 'A B', 'PATH', 'Path', 'CRIISDEVKIT_SERVIDOR', 'criisdevkit_x') { "$n=$(Test-PhpVariableNombre -Nombre $n)" | Should Be "$n=False" }
    }

    It "una clave se reconoce por un trozo de su nombre, o por ser una URL con usuario y clave" {
        foreach ($n in 'DB_PASSWORD', 'APP_KEY', 'API_TOKEN', 'MAIL_PASS', 'jwt_secret', 'CLAVE') { "$n=$(Test-PhpVariableSecreta -Nombre $n)" | Should Be "$n=True" }
        foreach ($n in 'APP_CONFIG', 'KEYBOARD', 'PASSPORT_URL', 'DB_HOST') { "$n=$(Test-PhpVariableSecreta -Nombre $n)" | Should Be "$n=False" }
        Test-PhpVariableSecreta -Nombre 'DATABASE_URL' -Valor 'pgsql://app:s3cr3t@db:5432/x' | Should Be $true
        Test-PhpVariableSecreta -Nombre 'DATABASE_URL' -Valor 'pgsql://db:5432/x' | Should Be $false
        Test-PhpVariableSecreta -Nombre 'APP_CONFIG' -Valor 'C:\config\app.json' | Should Be $false
    }

    It "se guarda por carpeta (sin la barra del final, sin distinguir mayusculas), se sustituye y se quita" {
        Set-PhpVariableDelProyecto -Proyecto 'C:\proy\uno\' -Nombre 'APP_CONFIG' -Valor 'C:\c\uno.json' | Should Be $false
        [void](Set-PhpVariableDelProyecto -Proyecto 'C:\proy\dos' -Nombre 'APP_CONFIG' -Valor 'C:\c\dos.json')
        [void](Set-PhpVariableDelProyecto -Proyecto 'C:\PROY\UNO' -Nombre 'app_config' -Valor 'C:\c\nuevo.json')
        [void](Set-PhpVariableDelProyecto -Proyecto 'C:\proy\uno' -Nombre 'APP_ENTORNO' -Valor 'desarrollo')
        (@(Get-PhpVariablesDelProyecto -Proyecto 'c:\proy\uno\') | ForEach-Object { "$($_.Nombre)=$($_.Guardado)" }) -join '|' | Should Be 'app_config=C:\c\nuevo.json|APP_ENTORNO=desarrollo'
        @(Get-PhpVariablesDelProyecto -Proyecto 'C:\proy\dos').Count | Should Be 1
        [void](Set-PhpVariableDelProyecto -Proyecto 'C:\proy\uno' -Nombre 'APP_CONFIG' -Quitar)
        (@(Get-PhpVariablesDelProyecto -Proyecto 'C:\proy\uno') | ForEach-Object { $_.Nombre }) -join '|' | Should Be 'APP_ENTORNO'
        # Sin -Nombre, todas las del proyecto; las de otro se quedan.
        [void](Set-PhpVariableDelProyecto -Proyecto 'C:\proy\uno' -Quitar)
        @(Get-PhpVariablesDelProyecto -Proyecto 'C:\proy\uno').Count | Should Be 0
        @(Get-PhpVariablesDelProyecto -Proyecto 'C:\proy\dos').Count | Should Be 1
        # Sin ninguna, el archivo se va.
        [void](Set-PhpVariableDelProyecto -Proyecto 'C:\proy\dos' -Quitar)
        Test-Path -LiteralPath $PhpVariablesProyectos | Should Be $false
    }

    It "una clave va cifrada (DPAPI): en el archivo no esta, y se descifra igual" {
        Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'DB_PASSWORD' -Valor 'S3cr3t+%x' | Should Be $true
        Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'MI_DATO' -Valor 'otro-secreto' -Secreta | Should Be $true
        Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'DATABASE_URL' -Valor 'pgsql://u:clave1@h/db' | Should Be $true
        Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'OTRA' -ValorSeguro (ConvertTo-SecureString 'tecleada' -AsPlainText -Force) | Should Be $true
        [IO.File]::ReadAllText($PhpVariablesProyectos) | Should Not Match 'S3cr3t|otro-secreto|clave1|tecleada'
        $v = @(Get-PhpVariablesDelProyecto -Proyecto 'C:\p')
        ($v | ForEach-Object { "$($_.Secreta)" }) -join '|' | Should Be 'True|True|True|True'
        ($v | ForEach-Object { Get-PhpVariableValor -Guardado $_.Guardado }) -join '|' | Should Be 'S3cr3t+%x|otro-secreto|pgsql://u:clave1@h/db|tecleada'
    }

    # Se cifraba a mano en tres sitios: las variables (97), las conexiones (97 b) y
    # las credenciales de Composer (98).
    It "una clave se cifra en un solo sitio (Protect-PhpClave), de texto o sin ensenarla, y se descifra con Get-PhpVariableValor" {
        $c = Protect-PhpClave -Texto 'nadie-la-ve'
        "$($c.StartsWith('dpapi:')) $($c -match 'nadie-la-ve')" | Should Be 'True False'
        Get-PhpVariableValor -Guardado $c | Should BeExactly 'nadie-la-ve'
        Get-PhpVariableValor -Guardado (Protect-PhpClave -Seguro (ConvertTo-SecureString 'tecleada' -AsPlainText -Force)) | Should BeExactly 'tecleada'
        $usos = foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $KitRoot 'lib'), (Join-Path $KitRoot 'scripts') -Recurse -Filter *.ps1 -File)) {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$null)
            foreach ($cmd in $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.CommandAst] -and $args[0].GetCommandName() -eq 'ConvertFrom-SecureString' }, $true)) {
                $p = $cmd.Parent; $fn = $null
                while ($p -and -not $fn) { if ($p -is [System.Management.Automation.Language.FunctionDefinitionAst]) { $fn = $p.Name }; $p = $p.Parent }
                if ($fn -ne 'Protect-PhpClave') { "$($f.Name):$($cmd.Extent.StartLineNumber)" }
            }
        }
        (@($usos) -join ', ') | Should Be ''
    }

    # La variable de config de un framework puede ser el JSON entero, con la clave
    # de la base dentro: por su nombre no lo parece, por su valor si.
    It "un valor que LLEVA una clave dentro tambien es una clave: un JSON con password, una cadena de conexion" {
        $json = '{"db":{"host":"10.0.0.1","username":"app","password":"x"},"auth":"http://a/b"}'
        foreach ($v in $json, '{"bodega":{"dbPassword": "x"}}', 'Server=x;Database=y;User Id=u;Password=p;', "{'pass': 1}", 'pwd=1', '{"api_key":"k"}', 'TOKEN: t') {
            "$v=$(Test-PhpVariableSecreta -Nombre 'APP_CONFIG' -Valor $v)" | Should Be "$v=True"
        }
        foreach ($v in '{"db":{"host":"10.0.0.1","dbname":"x"}}', 'C:\config\app.json', 'bypass=1', 'tokens: 3', 'compass=norte') {
            "$v=$(Test-PhpVariableSecreta -Nombre 'APP_CONFIG' -Valor $v)" | Should Be "$v=False"
        }
        Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'APP_CONFIG' -Valor $json | Should Be $true
        [IO.File]::ReadAllText($PhpVariablesProyectos) | Should Not Match '10\.0\.0\.1'
    }

    It "un JSON, en una linea sin cambiar nada de dentro de las cadenas; lo que no es JSON, null" {
        $varias = "{`r`n  `"db`": {`r`n    `"host`": `"a b`",`r`n    `"clave`": `"x\`"<y>' z`"`r`n  },`r`n  `"lista`": [ 1, 2 ],`r`n  `"nombre`": `"a$([char]0xF1)o`"`r`n}"
        ConvertTo-PhpJsonEnUnaLinea -Texto $varias | Should BeExactly "{`"db`":{`"host`":`"a b`",`"clave`":`"x\`"<y>' z`"},`"lista`":[1,2],`"nombre`":`"a$([char]0xF1)o`"}"
        ConvertTo-PhpJsonEnUnaLinea -Texto " [ 1 ,`r`n 2 ] " | Should Be '[1,2]'
        foreach ($t in '', 'texto', '[seccion]', '{ roto', '42') { "$t=$(ConvertTo-PhpJsonEnUnaLinea -Texto $t)" | Should Be "$t=" }
    }

    It "de un archivo: un JSON en una linea (con o sin BOM); otra cosa, si es de una linea; si no, error" {
        $d = Join-Path $RaizTmp 'var-archivos'
        New-Item -ItemType Directory -Path $d -Force | Out-Null
        $f = Join-Path $d 'config.json'
        [IO.File]::WriteAllText($f, "{`r`n  `"a`": `"b c`"`r`n}`r`n", (New-Object System.Text.UTF8Encoding($true)))
        Get-PhpVariableDeArchivo -Ruta "`"$f`"" | Should BeExactly '{"a":"b c"}'
        [IO.File]::WriteAllText((Join-Path $d 'token.txt'), "  un-token  `r`n")
        Get-PhpVariableDeArchivo -Ruta (Join-Path $d 'token.txt') | Should BeExactly 'un-token'
        [IO.File]::WriteAllText((Join-Path $d 'varias.ini'), "[x]`r`na=1`r`n")
        { Get-PhpVariableDeArchivo -Ruta (Join-Path $d 'varias.ini') } | Should Throw 'no es JSON y tiene varias lineas'
        [IO.File]::WriteAllText((Join-Path $d 'vacio.txt'), "  `r`n")
        { Get-PhpVariableDeArchivo -Ruta (Join-Path $d 'vacio.txt') } | Should Throw 'vacio'
        { Get-PhpVariableDeArchivo -Ruta (Join-Path $d 'no-esta.json') } | Should Throw 'No existe'
        [IO.File]::WriteAllText((Join-Path $d 'grande.txt'), ('x' * 32001))
        { Get-PhpVariableDeArchivo -Ruta (Join-Path $d 'grande.txt') } | Should Throw 'demasiado largo'
    }

    It "lo que no se puede descifrar (de otro usuario u otro equipo) es null; lo normal, tal cual" {
        $null -eq (Get-PhpVariableValor -Guardado 'dpapi:0102abcd') | Should Be $true
        Get-PhpVariableValor -Guardado 'C:\x y\z.json' | Should Be 'C:\x y\z.json'
    }

    It "no guarda un nombre que no vale, un valor vacio ni uno de varias lineas" {
        { Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'PATH' -Valor 'x' } | Should Throw 'no vale como nombre'
        { Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'A' -Valor '' } | Should Throw 'vacio'
        { Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'A' -Valor "uno`r`ndos" } | Should Throw 'en una linea'
        { Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'A' -Valor "uno`tdos" } | Should Throw 'en una linea'
        { Set-PhpVariableDelProyecto -Proyecto 'C:\p' -Nombre 'A' -ValorSeguro (New-Object Security.SecureString) } | Should Throw 'vacio'
        Test-Path -LiteralPath $PhpVariablesProyectos | Should Be $false
    }

    It "un valor con = y tildes sobrevive al archivo; lo que no tiene su forma se ignora" {
        [void](Set-PhpVariableDelProyecto -Proyecto "C:\a$([char]0xF1)o" -Nombre 'CADENA' -Valor "host=x;user=y;nota=a$([char]0xF1)o")
        Add-Content -LiteralPath $PhpVariablesProyectos -Value "basura`r`nC:\x`tMAL-NOMBRE`tv`r`nC:\x`tSIN_VALOR`t" -Encoding UTF8
        $g = @(Get-PhpVariablesGuardadas)
        $g.Count | Should Be 1
        "$($g[0].Proyecto)|$($g[0].Guardado)" | Should Be "C:\a$([char]0xF1)o|host=x;user=y;nota=a$([char]0xF1)o"
    }

    It "la ponen el servidor (84), la consola (86), los scripts de Composer (87) y las pruebas (88): sabido el proyecto, antes de lanzar php" {
        foreach ($n in 'Start-PhpServer', 'Start-PhpConsole', 'Start-PhpScript', 'Start-PhpTest') {
            $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre "$n.ps1") -Raw
            $pone = $t.IndexOf('Use-PhpVariablesDelProyecto -Proyecto $carpeta')
            $proy = $t.IndexOf('$carpeta = Resolve-PhpProyecto')
            $lanza = [regex]::Match($t, '& \$phpExe|-FilePath \$phpExe').Index
            "$n=$($proy -gt 0 -and $pone -gt $proy -and $lanza -gt $pone)" | Should Be "$n=True"
        }
    }

    Context "puestas en el proceso, y con eso en el php que se lance" {
        Mock Write-Host { }
        $proy = Join-Path $RaizTmp 'vars-proy'

        It "las pone (descifradas), dice sus nombres y nunca sus valores" {
            try {
                [void](Set-PhpVariableDelProyecto -Proyecto $proy -Nombre 'KITPRUEBA_CFG' -Valor 'C:\cfg.json')
                [void](Set-PhpVariableDelProyecto -Proyecto $proy -Nombre 'KITPRUEBA_PASSWORD' -Valor 'muy-secreta')
                (@(Use-PhpVariablesDelProyecto -Proyecto $proy) -join '|') | Should Be 'KITPRUEBA_CFG|KITPRUEBA_PASSWORD'
                "$env:KITPRUEBA_CFG|$env:KITPRUEBA_PASSWORD" | Should Be 'C:\cfg.json|muy-secreta'
                Assert-MockCalled Write-Host -Scope It -Times 1 -Exactly -ParameterFilter { "$Object" -eq 'Variables del proyecto (97): KITPRUEBA_CFG, KITPRUEBA_PASSWORD' }
                Assert-MockCalled Write-Host -Scope It -Times 0 -Exactly -ParameterFilter { "$Object" -match 'muy-secreta|cfg\.json' }
            }
            finally { Remove-Item Env:\KITPRUEBA_CFG, Env:\KITPRUEBA_PASSWORD -ErrorAction SilentlyContinue }
        }

        It "la que no se puede descifrar no se pone, y lo dice" {
            try {
                [IO.File]::WriteAllText($PhpVariablesProyectos, "$proy`tKITPRUEBA_TOKEN`tdpapi:0102abcd`r`n$proy`tKITPRUEBA_CFG`tok`r`n")
                (@(Use-PhpVariablesDelProyecto -Proyecto $proy) -join '|') | Should Be 'KITPRUEBA_CFG'
                Test-Path Env:\KITPRUEBA_TOKEN | Should Be $false
                Assert-MockCalled Write-Host -Scope It -ParameterFilter { "$Object" -match '^No pude descifrar KITPRUEBA_TOKEN: .*Vuelve a darlas con la 97' }
            }
            finally { Remove-Item Env:\KITPRUEBA_CFG, Env:\KITPRUEBA_TOKEN -ErrorAction SilentlyContinue }
        }

        It "sin ninguna, ni pone ni dice nada" {
            @(Use-PhpVariablesDelProyecto -Proyecto (Join-Path $RaizTmp 'otro')).Count | Should Be 0
            Assert-MockCalled Write-Host -Scope It -Times 0 -Exactly
        }
    }

    It "el comando: guarda, ensena (la clave, sin su valor), lista y quita; en el %LOCALAPPDATA% que le toca" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Set-PhpVariables.ps1'
        $p = Join-Path $RaizTmp 'vars-cmd'
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        $lad = Join-Path $RaizTmp 'vars-lad'
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = $lad
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Nombre APP_CONFIG -Valor 'C:\no\existe.json' 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $o | Should Match 'APP_CONFIG guardada\.'
            $o | Should Match 'Esa ruta no existe'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Nombre DB_PASSWORD -Valor 'nadie-la-ve' 2>&1 | Out-String
            $o | Should Match 'DB_PASSWORD guardada, cifrada'
            $o | Should Match 'APP_CONFIG  = C:\\no\\existe\.json'
            $o | Should Match 'DB_PASSWORD = \(cifrada; no se ensena\)'
            $o | Should Not Match 'nadie-la-ve'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Lista 2>&1 | Out-String
            $o | Should Match ([regex]::Escape("$($p): APP_CONFIG, DB_PASSWORD (cifrada)"))
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Nombre 'MAL-NOMBRE' -Valor x 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match "'MAL-NOMBRE' no vale como nombre"
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Quitar 2>&1 | Out-String
            $o | Should Match 'Quitadas: APP_CONFIG, DB_PASSWORD\.'
            Test-Path -LiteralPath (Join-Path $lad 'CriisDevKit\php-variables.txt') | Should Be $false
            # Desde un archivo: el JSON de la config, con su clave dentro, cifrado.
            $cfg = Join-Path $RaizTmp 'vars-cfg.json'
            [IO.File]::WriteAllText($cfg, "{`r`n  `"db`": { `"host`": `"servidor`", `"password`": `"nadie-la-ve`" }`r`n}`r`n")
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Nombre APP_CONFIG -DesdeArchivo $cfg 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $n = '{"db":{"host":"servidor","password":"nadie-la-ve"}}'.Length
            $o | Should Match ([regex]::Escape("APP_CONFIG guardada desde $cfg ($n caracteres, en una linea), cifrada"))
            $o | Should Not Match 'nadie-la-ve'
            # Uno largo sin claves, recortado al ensenarlo.
            $largo = Join-Path $RaizTmp 'vars-largo.json'
            $lista = '{"lista":[' + ((1..40) -join ',') + ']}'
            [IO.File]::WriteAllText($largo, $lista)
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Nombre APP_LISTA -DesdeArchivo $largo 2>&1 | Out-String
            $o | Should Match ('APP_LISTA\s+= ' + [regex]::Escape($lista.Substring(0, 60)) + '\.\.\. \(' + $lista.Length + ' caracteres\)')
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -DesdeArchivo $largo 2>&1 | Out-String
            $LASTEXITCODE | Should Be 1
            $o | Should Match 'Di que variable'
        }
        finally { $env:LOCALAPPDATA = $antes }
    }
}

Describe "PHP: que Phalcon pide el codigo (83)" {

    # La 4 solo existe para PHP 7.x y la 5 para 8.0 en adelante, y un codigo de una
    # no arranca con la otra: en la 5, Phalcon\Di paso a Phalcon\Di\Di y
    # registerNamespaces a setNamespaces.
    $dir = Join-Path $RaizTmp 'phalcon-mayor'
    function Proyecto { param([string]$Nombre, [hashtable]$Archivos)
        $p = Join-Path $dir $Nombre
        foreach ($k in $Archivos.Keys) {
            $f = Join-Path $p $k
            New-Item -ItemType Directory -Path (Split-Path -Parent $f) -Force | Out-Null
            [IO.File]::WriteAllText($f, $Archivos[$k])
        }
        return $p
    }
    $cuatro = "<?php`r`nnamespace App;`r`nuse Phalcon\Mvc\Micro\Collection;`r`nclass Module {`r`n  public function registerLoader(`$loader) {`r`n    `$loader->registerNamespaces(['App' => __DIR__], true);`r`n  }`r`n  public function registerServices() {`r`n    `$di = \Phalcon\DI::getDefault();`r`n  }`r`n}`r`n"
    $cinco = "<?php`r`nnamespace App;`r`nuse Phalcon\DI\DI;`r`nclass Module {`r`n  public function registerLoader(`$loader) {`r`n    `$loader->setNamespaces(['App' => __DIR__], true);`r`n  }`r`n}`r`n"

    It "un codigo de Phalcon 4 (\Phalcon\DI::getDefault, registerNamespaces) y uno de Phalcon 5 (Phalcon\Di\Di, setNamespaces)" {
        $r = Get-PhpPhalconQuePide -Carpeta (Proyecto 'cuatro' @{ 'Module.php' = $cuatro })
        "$($r.Mayor)|$(@($r.Pistas) -join ';')|$($r.Conflicto)" | Should Be '4|Module.php:6 ->registerNamespaces|'
        $r = Get-PhpPhalconQuePide -Carpeta (Proyecto 'cinco' @{ 'Module.php' = $cinco })
        "$($r.Mayor)|$(@($r.Pistas) -join ';')|$($r.Conflicto)" | Should Be '5|Module.php:3 Phalcon\DI\DI|'
        # Cada pista sola tambien vale.
        foreach ($c in @(
            @{ T = 'use Phalcon\Di;'; M = 4 }, @{ T = '$v = \Phalcon\Version::get();'; M = 4 }, @{ T = 'new \Phalcon\Escaper();'; M = 4 }
            @{ T = 'new \Phalcon\Autoload\Loader();'; M = 5 }, @{ T = 'use Phalcon\Support\Version;'; M = 5 }, @{ T = 'new \Phalcon\Html\Escaper();'; M = 5 }
            @{ T = 'use Phalcon\Di\FactoryDefault;'; M = '' })) {
            $p = Proyecto ('una-' + [Guid]::NewGuid().ToString('N').Substring(0, 6)) @{ 'a.php' = "<?php`r`n$($c.T)`r`n" }
            "$($c.T)=$((Get-PhpPhalconQuePide -Carpeta $p).Mayor)" | Should Be "$($c.T)=$($c.M)"
        }
    }

    It "lo comentado no cuenta; si el codigo mezcla las dos, no se decide y se dice" {
        $comentado = $cinco + "// `$di = \Phalcon\DI::getDefault();`r`n/*`r`n * Antes: `$loader->registerNamespaces(`$x);`r`n */`r`n# \Phalcon\Version::get();`r`n"
        $r = Get-PhpPhalconQuePide -Carpeta (Proyecto 'comentado' @{ 'Module.php' = $comentado })
        "$($r.Mayor)|$($r.Conflicto)" | Should Be '5|'
        $r = Get-PhpPhalconQuePide -Carpeta (Proyecto 'mezcla' @{ 'Module.php' = $cinco; 'viejo\Otro.php' = $cuatro })
        $r.Mayor | Should BeNullOrEmpty
        $r.Conflicto | Should Match '^su codigo tiene cosas de Phalcon 4 \(viejo\\Otro\.php:6 ->registerNamespaces\) y de Phalcon 5 \(Module\.php:3 Phalcon\\DI\\DI\)$'
    }

    It "sin pistas en el codigo, lo que acepten su composer.json y su composer.lock (ext-phalcon), si es solo una" {
        $r = Get-PhpPhalconQuePide -Carpeta (Proyecto 'json4' @{ 'composer.json' = '{"require":{"ext-phalcon":"^4.0"}}' })
        "$($r.Mayor)|$(@($r.Pistas) -join ';')" | Should Be "4|composer.json pide ext-phalcon '^4.0'"
        $lock = '{"packages":[{"name":"vendor/marco","require":{"ext-phalcon":"~5.0","php":">=8.0"}}]}'
        (Get-PhpPhalconQuePide -Carpeta (Proyecto 'lock5' @{ 'composer.lock' = $lock })).Mayor | Should Be 5
        # ">4.0" (el de phalcon/devtools) vale para las dos: no decide.
        (Get-PhpPhalconQuePide -Carpeta (Proyecto 'mayor' @{ 'composer.json' = '{"require-dev":{"ext-phalcon":">4.0"}}' })).Mayor | Should BeNullOrEmpty
        (Get-PhpPhalconQuePide -Carpeta (Proyecto 'nada' @{ 'composer.json' = '{}' })).Mayor | Should BeNullOrEmpty
    }

    It "si una dependencia no acepta la del codigo, lo dice" {
        $lock = '{"packages":[{"name":"vendor/marco","require":{"ext-phalcon":"^5.0"}},{"name":"phalcon/devtools","require":{"ext-phalcon":">4.0"}}]}'
        $r = Get-PhpPhalconQuePide -Carpeta (Proyecto 'choca' @{ 'Module.php' = $cuatro; 'composer.lock' = $lock })
        "$($r.Mayor)|$($r.Conflicto)" | Should Be "4|su codigo es de Phalcon 4, y vendor/marco pide ext-phalcon '^5.0'"
        @($r.Restricciones).Count | Should Be 2
    }

    It "la 83 lo recibe solo si el proyecto necesita Phalcon; el composer.lock da la restriccion de cada extension" {
        # (No "con": en Windows es un nombre reservado, la consola.)
        (Get-PhpProyectoNecesita -Carpeta (Proyecto 'con-phalcon' @{ 'Module.php' = $cuatro })).Phalcon.Mayor | Should Be 4
        $null -eq (Get-PhpProyectoNecesita -Carpeta (Proyecto 'sin' @{ 'a.php' = "<?php`r`n`$x = new PDO('pgsql:host=x');`r`n" })).Phalcon | Should Be $true
        (@((Get-ComposerLockRequisitos -Json '{"packages":[{"name":"a/b","require":{"ext-gd":"*","ext-phalcon":"^4.0"}}]}').Extensiones) | ForEach-Object { "$($_.Nombre)=$($_.Restriccion)" }) -join ',' | Should Be 'gd=*,phalcon=^4.0'
    }

    It "la 83: lo dice, es un problema si el PHP no vale para esa Phalcon (o tiene la otra), y -Arreglar baja la suya" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpCheck.ps1') -Raw
        $t | Should Match '\$encaja = if \(\$phalcon\.Mayor -eq 4\) \{ \$lineaPhp -lt \[version\]''8\.0'' \} else \{ \$lineaPhp -ge \[version\]''8\.0'' \}'
        $t | Should Match '(?s)if \(-not \$encaja\) \{\s+\$problemas\+\+'
        $t | Should Match '(?s)-notmatch "\^\$\(\$phalcon\.Mayor\)\\\."\) \{\s+\$problemas\+\+'
        $t | Should Match "\`$acotar\.Maxima = \[version\]'4\.9999'"
        $t | Should Match "\`$acotar\.Minima = \[version\]'5\.0'"
        $t | Should Match 'Install-PhpExtension -PhpPath \$elegido\.FullName -Nombre \$n @acotar'
    }
}

Describe "PHP: lo comentado no cuenta, y 'dblib:' (83)" {

    $dir = Join-Path $RaizTmp 'comentado-dblib'
    function Proyecto { param([string]$Nombre, [hashtable]$Archivos)
        $p = Join-Path $dir $Nombre
        foreach ($k in $Archivos.Keys) {
            $f = Join-Path $p $k
            New-Item -ItemType Directory -Path (Split-Path -Parent $f) -Force | Out-Null
            [IO.File]::WriteAllText($f, $Archivos[$k])
        }
        return $p
    }

    It "una linea comentada: //, #, * (dentro de un /** */) y /*; lo que va detras de codigo, no" {
        $t = "<?php`r`n// a`r`n  # b`r`n * c`r`n/* d`r`n`$x = 1; // e`r`nf"
        foreach ($c in @(@{ S = 'a'; C = $true }, @{ S = 'b'; C = $true }, @{ S = 'c'; C = $true }, @{ S = 'd'; C = $true }, @{ S = '$x'; C = $false }, @{ S = 'e'; C = $false }, @{ S = 'f'; C = $false }, @{ S = '<?php'; C = $false })) {
            "$($c.S)=$(Test-PhpLineaComentada -Texto $t -Indice $t.IndexOf($c.S))" | Should Be "$($c.S)=$($c.C)"
        }
    }

    It "lo comentado no es lo que usa el proyecto: se busca la siguiente que no lo este" {
        $codigo = "<?php`r`n// `$a = new PDO('pgsql:host=x');`r`n/*`r`n * new PDO('mysql:host=x');`r`n */`r`n`$b = new PDO('sqlite:x.db');`r`n# new SoapClient('x');`r`n`$c = new SoapClient('y');`r`n"
        (@(Get-PhpExtensionesDelCodigo -Carpeta (Proyecto 'coment' @{ 'a.php' = $codigo })) | ForEach-Object { "$($_.Nombre):$($_.Linea)" }) -join ' ' | Should Be 'pdo_sqlite:6 soap:8'
    }

    # Como un proyecto de verdad: la de Linux, con la de Windows comentada al lado.
    $modulo = "<?php`r`nclass Module {`r`n  function s() {`r`n    return new \PDO(`"dblib:host=`$host;dbname=`$dbname`",`r`n    //return new \PDO(`"sqlsrv:server=`$host;Database=`$dbname`",`r`n      `$u, `$p);`r`n  }`r`n}`r`n"
    $modelo = "<?php`r`n`$dbc = new \PDO(`r`n    //`"sqlsrv:server={`$config->host};Database={`$config->dbname};`",`r`n    `"dblib:host={`$host}:`$config->port;dbname={`$config->dbname}`",`r`n    `$u, `$p);`r`n// `$x = new PDO(`"dblib:host=viejo`");`r`n`$y = new PDO(`"dblib:host=solo;dbname=x`");`r`n"

    It "dblib: donde esta, si lleva puerto, y la de sqlsrv comentada que tenga cerca; la comentada no cuenta" {
        $d = @(Get-PhpDblibDelCodigo -Carpeta (Proyecto 'dblib' @{ 'Module.php' = $modulo; 'models\Api.php' = $modelo }))
        ($d | ForEach-Object { "$($_.Archivo):$($_.Linea)|$($_.ConPuerto)|$($_.Comentada)" }) -join ' ; ' |
            Should Be 'Module.php:4|False|Module.php:5 ; models\Api.php:4|True|models\Api.php:3 ; models\Api.php:7|False|'
        # Una de sqlsrv de verdad al lado (otra conexion) no es "la comentada que usar".
        $dos = "<?php`r`n`$a = new PDO(`"sqlsrv:server=otra`");`r`n`$b = new PDO(`"dblib:host=x;dbname=y`");`r`n"
        (@(Get-PhpDblibDelCodigo -Carpeta (Proyecto 'dos' @{ 'a.php' = $dos }))[0]).Comentada | Should BeNullOrEmpty
    }

    It "la 83: dblib cuenta como pdo_sqlsrv (no la sqlsrv comentada), y se lo dice" {
        $n = Get-PhpProyectoNecesita -Carpeta (Proyecto 'necesita' @{ 'Module.php' = $modulo })
        (@($n.Extensiones | Where-Object { $_.Nombre -eq 'pdo_sqlsrv' })[0].Motivos) -join ';' | Should Be 'Module.php:4 (dblib:)'
        @($n.Dblib).Count | Should Be 1
        @((Get-PhpProyectoNecesita -Carpeta (Proyecto 'sin-dblib' @{ 'a.php' = "<?php`r`n`$a = new PDO('sqlsrv:server=x');`r`n" })).Dblib).Count | Should Be 0
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpCheck.ps1') -Raw
        $t | Should Match '(?s)if \(@\(\$nec\.Dblib\)\.Count\) \{\s+\$problemas\+\+'
        $t | Should Match 'ya tiene la de ''sqlsrv:'' comentada en \$\(\$d\.Comentada\)'
        $t | Should Match 'if \(\$d\.ConPuerto\) \{ Write-Host "    Lleva el puerto \(host:puerto\): en ''sqlsrv:'' va con coma, server=host,puerto\."'
    }
}

Describe "PHP: adaptar el codigo a este equipo (83, -Adaptar y -Deshacer)" {

    $latin = [Text.Encoding]::GetEncoding(28591)
    # Un proyecto de Phalcon 4 con 'dblib:'. Module.php en UTF-8 con BOM, CRLF y una
    # tilde; con comentarios de todas las formas (que no se tocan).
    $modulo = @(
        '<?php'                                                                       # 1
        '// configuraci' + [char]0xF3 + 'n del m' + [char]0xF3 + 'dulo'               # 2
        'use Phalcon\Di;'                                                             # 3
        'use Phalcon\Di\FactoryDefault;'                                              # 4
        'class Module {'                                                              # 5
        '    public function registerLoader($loader) {'                               # 6
        '        // $loader->registerNamespaces(['                                    # 7
        '        $loader->registerNamespaces(['                                       # 8
        '        $di = \Phalcon\DI::getDefault(); // \Phalcon\DI::getDefault() de antes'  # 9
        '        /* \Phalcon\DI::getDefault()'                                        # 10
        '           $loader->registerDirs([]); */ $loader->registerDirs([]);'         # 11
        '        $u = "http://x"; $l2 = new \Phalcon\Loader();'                       # 12
        '    }'                                                                       # 13
        '    function f(\Phalcon\Di $di) { return ''Phalcon\Loader''; }'             # 14
        '    #[Atributo] function g() { return new \Phalcon\Escaper(); }'             # 15
        '    function h() { # \Phalcon\Escaper, en un comentario'                     # 16
        '    }'                                                                       # 17
        '    function conexion($h, $p) { return new PDO('                             # 18
        '        //"sqlsrv:server={$h};Database=x",'                                  # 19
        '        "dblib:host={$h}:{$p};dbname=x",'                                    # 20
        '    ''u'', ''c''); }'                                                        # 21
        '    function otra() { return new PDO("dblib:host=y;dbname=z"); }'            # 22
        '}'                                                                           # 23
    )
    function Proyecto {
        param([string]$Nombre)
        $p = Join-Path $RaizTmp $Nombre
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force }
        New-Item -ItemType Directory -Path (Join-Path $p 'vendor\x') -Force | Out-Null
        $utf8 = [Text.Encoding]::UTF8.GetBytes(($modulo -join "`r`n") + "`r`n")
        [IO.File]::WriteAllBytes((Join-Path $p 'Module.php'), [byte[]](@(0xEF, 0xBB, 0xBF) + $utf8))
        # Dos en una linea; una 'dblib:' comentada (no se toca); y una 'dblib:' en una
        # linea que ademas cambia por Phalcon: no se comenta entera, se deja a mano.
        [IO.File]::WriteAllText((Join-Path $p 'otro.php'), (@(
            '<?php'
            '$di = \Phalcon\DI::getDefault();'
            '$a = \Phalcon\DI::getDefault(); $b = \Phalcon\DI::getDefault();'
            '// $c = new PDO("dblib:host=a;dbname=b");'
            '//$p = new PDO("sqlsrv:server=a;Database=b");'
            '$p = new PDO("dblib:host=a;dbname=b"); $d = \Phalcon\DI::getDefault();'
        ) -join "`n") + "`n")
        [IO.File]::WriteAllText((Join-Path $p 'vendor\x\y.php'), "<?php`n`$di = \Phalcon\DI::getDefault();`n")
        [IO.File]::WriteAllText((Join-Path $p 'composer.json'), '{"name":"yo/app"}')
        return $p
    }

    It "los comentarios: detras de // y de # (no #[, que es un atributo), y /* */ aunque ocupe varias lineas; un // dentro de una cadena, no" {
        $t = Get-PhpComentarios -Lineas @('a; // b', '$u = "http://x"; # c', '#[Attr] x', '/* a', 'b', 'c */ d', 'echo "a', '// sigue en la cadena', '";', 'x = "a\" // b";', 'y = "a\\"; // c')
        ($t | ForEach-Object { ($_ | ForEach-Object { "$($_[0])-$($_[1])" }) -join ',' }) -join '|' | Should Be '3-7|17-20||0-4|0-1|0-4|||||11-15'
        Test-PhpEnComentario -Tramos $t[0] -Indice 3 | Should Be $true
        Test-PhpEnComentario -Tramos $t[0] -Indice 2 | Should Be $false
    }

    It "que cambia: solo codigo (ni lineas comentadas, ni lo de detras de //, ni /* */), sin vendor; la 'sqlsrv:' comentada por la 'dblib:'" {
        $p = Proyecto 'adaptar-ver'
        $ad = Get-PhpAdaptacion -Carpeta $p -Phalcon -Dblib
        ($ad.Cambios | ForEach-Object { "$($_.Archivo):$($_.Linea) $($_.Despues.Trim())" }) -join "`n" | Should BeExactly (@(
            'Module.php:3 use Phalcon\Di\Di;'
            'Module.php:8 $loader->setNamespaces(['
            'Module.php:9 $di = \Phalcon\Di\Di::getDefault(); // \Phalcon\DI::getDefault() de antes'
            'Module.php:11 $loader->registerDirs([]); */ $loader->setDirectories([]);'
            'Module.php:12 $u = "http://x"; $l2 = new \Phalcon\Autoload\Loader();'
            'Module.php:14 function f(\Phalcon\Di\Di $di) { return ''Phalcon\Autoload\Loader''; }'
            'Module.php:19 "sqlsrv:server={$h};Database=x",'
            'Module.php:20 //"dblib:host={$h}:{$p};dbname=x",'
            'otro.php:2 $di = \Phalcon\Di\Di::getDefault();'
            'otro.php:3 $a = \Phalcon\Di\Di::getDefault(); $b = \Phalcon\Di\Di::getDefault();'
            'otro.php:6 $p = new PDO("dblib:host=a;dbname=b"); $d = \Phalcon\Di\Di::getDefault();') -join "`n")
        # Con su sangria, y el Antes tal cual.
        (@($ad.Cambios | Where-Object { $_.Archivo -eq 'Module.php' -and $_.Linea -in 19, 20 }) | ForEach-Object { "[$($_.Antes)] [$($_.Despues)]" }) -join "`n" |
            Should BeExactly ('[        //"sqlsrv:server={$h};Database=x",] [        "sqlsrv:server={$h};Database=x",]' + "`n" + '[        "dblib:host={$h}:{$p};dbname=x",] [        //"dblib:host={$h}:{$p};dbname=x",]')
        ($ad.AMano | ForEach-Object { "$($_.Archivo):$($_.Linea)" }) -join ',' | Should Be 'Module.php:15,Module.php:22,otro.php:6'
        ($ad.Avisos | ForEach-Object { "$($_.Archivo):$($_.Linea)" }) -join ',' | Should Be 'Module.php:19'
        # Solo lo que se pide (sin Phalcon, la 'dblib:' de otro.php si se cambia).
        (@((Get-PhpAdaptacion -Carpeta $p -Dblib).Cambios | ForEach-Object { "$($_.Archivo):$($_.Linea)" }) -join ',') | Should Be 'Module.php:19,Module.php:20,otro.php:5,otro.php:6'
        @((Get-PhpAdaptacion -Carpeta $p -Phalcon).Cambios | Where-Object { $_.Linea -in 19, 20 }).Count | Should Be 0
        @((Get-PhpAdaptacion -Carpeta $p).Cambios).Count | Should Be 0
        # Para ensenarla, con sus tildes.
        ConvertTo-PhpTextoLegible -Linea ($latin.GetString([IO.File]::ReadAllBytes((Join-Path $p 'Module.php'))).Split("`n")[1].TrimEnd("`r")) | Should BeExactly ('// configuraci' + [char]0xF3 + 'n del m' + [char]0xF3 + 'dulo')
    }

    It "aplicarlo: copia antes (fuera del proyecto), byte a byte (BOM, CRLF, tildes), y no toca un archivo que cambio mientras tanto" {
        $p = Proyecto 'adaptar-aplicar'
        $base = Join-Path $RaizTmp 'adaptar-copias-aplicar'
        $antes = [IO.File]::ReadAllBytes((Join-Path $p 'Module.php'))
        $ad = Get-PhpAdaptacion -Carpeta $p -Phalcon -Dblib
        [IO.File]::WriteAllText((Join-Path $p 'otro.php'), "<?php`n`$di = \Phalcon\DI::getDefault(); // cambiado a mano`n")
        $r = Invoke-PhpAdaptacion -Carpeta $p -Cambios $ad.Cambios -Base $base -Ahora ([datetime]'2026-12-16 10:00:00')
        "$($r.Archivos -join ',') | $($r.NoTocados -join ',')" | Should Be 'Module.php | otro.php'
        $r.Copia | Should Be (Join-Path $base 'adaptar-aplicar-20261216-100000')
        [IO.File]::ReadAllText((Join-Path $p 'otro.php')) | Should Match 'cambiado a mano'
        # La copia es el archivo de antes, tal cual; el manifiesto dice de que proyecto es.
        [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $r.Copia 'Module.php'))) | Should Be ([Convert]::ToBase64String($antes))
        ([IO.File]::ReadAllLines((Join-Path $r.Copia 'adaptacion.txt')))[0] | Should Be "proyecto`t$p"
        $despues = [IO.File]::ReadAllBytes((Join-Path $p 'Module.php'))
        "$($despues[0]) $($despues[1]) $($despues[2])" | Should Be '239 187 191'
        $t = $latin.GetString($despues)
        "$(([regex]::Matches($t, "`r`n")).Count) $(([regex]::Matches($t, "(?<!`r)`n")).Count)" | Should Be '23 0'
        $l = $t.Split("`n")
        $l[1].TrimEnd("`r") | Should BeExactly $latin.GetString([Text.Encoding]::UTF8.GetBytes('// configuraci' + [char]0xF3 + 'n del m' + [char]0xF3 + 'dulo'))
        "$($l[7].Trim()) | $($l[6].Trim())" | Should BeExactly '$loader->setNamespaces([ | // $loader->registerNamespaces(['
    }

    It "deshacerlo: vuelve lo que sigue como lo dejo el kit; lo cambiado despues no se pisa; y no se deshace dos veces" {
        $p = Proyecto 'adaptar-deshacer'
        $base = Join-Path $RaizTmp 'adaptar-copias-deshacer'
        $antes = [IO.File]::ReadAllBytes((Join-Path $p 'Module.php'))
        Get-PhpAdaptacionPendiente -Carpeta $p -Base $base | Should BeNullOrEmpty
        $r = Invoke-PhpAdaptacion -Carpeta $p -Cambios (Get-PhpAdaptacion -Carpeta $p -Phalcon -Dblib).Cambios -Base $base
        (@((Get-PhpAdaptacionPendiente -Carpeta "$p\" -Base $base).Archivos | ForEach-Object { $_.Archivo }) -join ',') | Should Be 'Module.php,otro.php'
        Add-Content -LiteralPath (Join-Path $p 'otro.php') -Value '// y despues, a mano'
        $d = Restore-PhpAdaptacion -Carpeta $p -Base $base
        "$($d.Restaurados -join ',') | $($d.CambiadosDespues -join ',')" | Should Be 'Module.php | otro.php'
        [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $p 'Module.php'))) | Should Be ([Convert]::ToBase64String($antes))
        [IO.File]::ReadAllText((Join-Path $p 'otro.php')) | Should Match 'a mano'
        Test-Path -LiteralPath (Join-Path $r.Copia 'adaptacion-deshecha.txt') | Should Be $true
        Restore-PhpAdaptacion -Carpeta $p -Base $base | Should BeNullOrEmpty
        Get-PhpAdaptacionPendiente -Carpeta $p -Base $base | Should BeNullOrEmpty
    }

    It "se guardan las ultimas copias, no todas" {
        $p = Proyecto 'adaptar-podar'
        $base = Join-Path $RaizTmp 'adaptar-copias-podar'
        $c = @([PSCustomObject]@{ Archivo = 'otro.php'; Linea = 2; Antes = '$di = \Phalcon\DI::getDefault();'; Despues = '$di = 1;' })
        [void](Invoke-PhpAdaptacion -Carpeta $p -Cambios $c -Base $base -MaxCopias 1 -Ahora ([datetime]'2026-12-16 10:00:00'))
        Start-Sleep -Milliseconds 50
        [IO.File]::WriteAllText((Join-Path $p 'otro.php'), "<?php`n`$di = \Phalcon\DI::getDefault();`n")
        [void](Invoke-PhpAdaptacion -Carpeta $p -Cambios $c -Base $base -MaxCopias 1 -Ahora ([datetime]'2026-12-16 11:00:00'))
        (@(Get-ChildItem -LiteralPath $base -Name) -join ',') | Should Be 'adaptar-podar-20261216-110000'
    }

    # Dos interfaces "dist" (de dos sistemas) o dos cambios seguidos, en el mismo
    # segundo, compartian copia: la de despues pisaba la de antes, y esa ya no se
    # podia deshacer.
    It "en el mismo segundo, dos carpetas que se llaman igual y dos cambios seguidos: cada uno con su copia, y todos se deshacen" {
        $base = Join-Path $RaizTmp 'adaptar-copias-segundo'
        $t = [datetime]'2026-12-17 10:00:00'
        $uno = @([PSCustomObject]@{ Archivo = 'otro.php'; Linea = 2; Antes = '$di = \Phalcon\DI::getDefault();'; Despues = '$di = 1;' })
        $dos = @([PSCustomObject]@{ Archivo = 'otro.php'; Linea = 3; Antes = '$x = 0;'; Despues = '$x = 2;' })
        $a = Join-Path $RaizTmp 'adaptar-segundo\sis-a\dist'; $b = Join-Path $RaizTmp 'adaptar-segundo\sis-b\dist'
        foreach ($p in $a, $b) { New-Item -ItemType Directory -Path $p -Force | Out-Null; [IO.File]::WriteAllText((Join-Path $p 'otro.php'), "<?php`n`$di = \Phalcon\DI::getDefault();`n`$x = 0;`n// $(Split-Path -Leaf (Split-Path -Parent $p))`n") }
        $antes = @{ $a = [IO.File]::ReadAllText((Join-Path $a 'otro.php')); $b = [IO.File]::ReadAllText((Join-Path $b 'otro.php')) }
        $copias = @((Invoke-PhpAdaptacion -Carpeta $a -Cambios $uno -Base $base -Ahora $t).Copia, (Invoke-PhpAdaptacion -Carpeta $b -Cambios $uno -Base $base -Ahora $t).Copia, (Invoke-PhpAdaptacion -Carpeta $a -Cambios $dos -Base $base -Ahora $t).Copia)
        (@($copias | ForEach-Object { Split-Path -Leaf $_ }) -join ' ') | Should Be 'dist-20261217-100000 dist-20261217-100000-002 dist-20261217-100000-003'
        foreach ($p in $a, $a, $b) { (Restore-PhpAdaptacion -Carpeta $p -Base $base).Restaurados -join ',' | Should Be 'otro.php' }
        foreach ($p in $a, $b) { [IO.File]::ReadAllText((Join-Path $p 'otro.php')) | Should BeExactly $antes[$p] }
    }

    # El mismo bucle estaba en la 97 (las conexiones) y en la 99 (la interfaz).
    It "deshacer todas las veces (Restore-PhpAdaptacionTodas): de la ultima a la primera, -Max como mucho; sin nada, ninguna" {
        $base = Join-Path $RaizTmp 'adaptar-copias-todas'
        $p = Join-Path $RaizTmp 'adaptar-todas\dist'; New-Item -ItemType Directory -Path $p -Force | Out-Null
        $f = Join-Path $p 'a.js'; [IO.File]::WriteAllText($f, "uno`ndos`ntres`n")
        @(Restore-PhpAdaptacionTodas -Carpeta $p -Base $base).Count | Should Be 0
        foreach ($n in 1..3) { [void](Invoke-PhpAdaptacion -Carpeta $p -Base $base -Cambios @([PSCustomObject]@{ Archivo = 'a.js'; Linea = $n; Antes = @('uno', 'dos', 'tres')[$n - 1]; Despues = "cambio$n" })) }
        [IO.File]::ReadAllText($f) | Should Be "cambio1`ncambio2`ncambio3`n"
        $r = @(Restore-PhpAdaptacionTodas -Carpeta $p -Base $base -Max 2)
        "$($r.Count) $([IO.File]::ReadAllText($f))" | Should Be "2 cambio1`ndos`ntres`n"
        @(Restore-PhpAdaptacionTodas -Carpeta $p -Base $base).Count | Should Be 1
        [IO.File]::ReadAllText($f) | Should Be "uno`ndos`ntres`n"
    }

    # La 83 ensenaba la linea entera y la 99 solo el trozo donde cambia: ahora las
    # dos lo mismo (Write-PhpCambios).
    Context "ensenar los cambios" {
        Mock Write-Host { $script:Pintado += "$Object" }

        It "donde, y el antes y el despues; una linea corta, entera; de una enorme (un .js minificado), solo el trozo donde cambia" {
            $script:Pintado = @()
            $largo = ('x' * 3000) + 'http://srv:9100/api' + ('y' * 3000)
            Write-PhpCambios -Cambios @(
                [PSCustomObject]@{ Archivo = 'Module.php'; Linea = 7; Que = 'Phalcon 5'; Antes = '    $di = \Phalcon\DI::getDefault();'; Despues = '    $di = \Phalcon\Di\Di::getDefault();' }
                [PSCustomObject]@{ Archivo = 'app.min.js'; Linea = 1; Que = 'a este equipo'; Antes = $largo; Despues = $largo.Replace('http://srv:9100', 'http://127.0.0.1:9100') })
            ($script:Pintado[0..2] -join '|') | Should BeExactly '  Module.php:7  (Phalcon 5)|    - $di = \Phalcon\DI::getDefault();|    + $di = \Phalcon\Di\Di::getDefault();'
            $script:Pintado[3] | Should Be '  app.min.js:1  (a este equipo)'
            $script:Pintado[4] | Should Match '^    - \.\.\.x+http://srv:9100/apiy+\.\.\.$'
            $script:Pintado[5] | Should Match '^    \+ \.\.\.x+http://127\.0\.0\.1:9100/apiy+\.\.\.$'
            $script:Pintado[4].Length | Should BeLessThan 130
        }
    }

    It "la 83: deshacer sin PHP; adaptar antes de revisar (y revisar lo adaptado), preguntando salvo -Adaptar, y php -l despues" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpCheck.ps1') -Raw
        $t.IndexOf('Restore-PhpAdaptacion -Carpeta $carpeta') | Should BeLessThan $t.IndexOf('Select-KitPhp -Version')
        $i = $t.IndexOf('$ad = Get-PhpAdaptacion -Carpeta $carpeta')
        "$($i -gt $t.IndexOf('$problemas = 0')) $($i -lt $t.IndexOf('# La version de PHP que pide el proyecto'))" | Should Be 'True True'
        $t | Should Match '\(\$Adaptar -or \(Read-KitSiNo "  Aplicar los \$n cambios\?'
        $t | Should Match '(?s)Invoke-PhpAdaptacion -Carpeta \$carpeta -Cambios \$ad\.Cambios.*?Invoke-PhpLint -Php \$exe.*?\$nec = Get-PhpProyectoNecesita -Carpeta \$carpeta'
        # Phalcon solo si su codigo es de la 4 y este PHP es 8.x; dblib siempre.
        $t | Should Match "\(\`$nec\.Phalcon\.Mayor -eq 4 -or \`$nec\.Phalcon\.Conflicto\) -and \`$lineaPhp -ge \[version\]'8\.0'"
    }

    It "el comando: -Deshacer sin nada que deshacer lo dice (en el %LOCALAPPDATA% que le toca)" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $p = Proyecto 'adaptar-comando'
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = Join-Path $RaizTmp 'adaptar-lad'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-PhpCheck.ps1') -Path $p -Deshacer 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $o | Should Match 'No hay nada que deshacer'
        }
        finally { $env:LOCALAPPDATA = $antes }
    }
}

Describe "PHP: las conexiones a base de datos de un proyecto, en su config.json (97, b)" {

    $config = (@(
        '{'
        '    "db": {'
        '        "host": "",'
        '        "port": 5432,'
        '        "dbname": "base",'
        '        "username": "u}x",'
        '        "password": "la-de-antes"'
        '    },'
        '    "bodega": { "dbname": "", "username": "", "password": "" },'
        '    "auth": "con } y { dentro",'
        '    "otra": { "url": "y" }'
        '}') -join "`r`n") + "`r`n"
    # $Texto sin [string]: asi $null es "sin config.json" (con [string] seria '').
    function Proyecto { param([string]$Nombre, $Texto)
        $p = Join-Path $RaizTmp $Nombre
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force }
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        if ($null -ne $Texto) { [IO.File]::WriteAllText((Join-Path $p 'config.json'), $Texto) }
        [IO.File]::WriteAllText((Join-Path $p 'Module.php'), "<?php`n`$a = `$config->db->dbname; `$b = `$di->get('config')->nuevo->username; `$c = `$config->host; `$d = `$di->get('config')->auth;`n")
        return $p
    }

    It "cuales son: las secciones con dbname, username o password (sus campos, en su orden, y los vacios); y las que lee su codigo y no estan" {
        $p = Proyecto 'conexiones-ver' $config
        $c = Get-PhpConexionesDelProyecto -Proyecto $p
        ($c.Secciones | ForEach-Object { "$($_.Nombre)[$($_.Campos -join ',')] vacios[$($_.Vacios -join ',')]" }) -join ' | ' | Should Be 'db[host,port,dbname,username,password] vacios[host] | bodega[dbname,username,password] vacios[dbname,username,password]'
        $c.Secciones[0].Valores['port'] | Should Be '5432'
        ($c.Faltan -join ',') | Should Be 'nuevo'
        (Get-PhpConexionesDelProyecto -Proyecto (Proyecto 'conexiones-sin' $null)).Error | Should Be 'no tiene config.json'
        (Get-PhpConexionesDelProyecto -Proyecto (Proyecto 'conexiones-rota' '{ roto')).Error | Should Be 'su config.json no es JSON valido'
        $v = Get-PhpConexionesDelProyecto -Proyecto (Proyecto 'conexiones-vacio' '')
        "$($v.Error)|$(@($v.Secciones).Count)|$($v.Faltan -join ',')" | Should Be '|0|db,nuevo'
    }

    # Contaba cualquier $config->X que no estuviera, y la 97 ofrecia crear con
    # usuario y clave una URL ($config->apiUrl) o una seccion de otra cosa.
    It "falta solo lo que el codigo usa como conexion: lee sus campos, o la pasa entera a un adaptador; una URL o una seccion de otra cosa, no" {
        $p = Proyecto 'conexiones-solo-bd' '{}'
        [IO.File]::WriteAllText((Join-Path $p 'Module.php'), (@(
            '<?php'
            '$url = $config->apiUrl; $base = $config->application->baseUri; $x = $config->otraCosa;'
            '$h = $config->ventas->host; $u = $di->get("config")->ventas->username; $y = $config->ventas;'
            'use Phalcon\Db\Adapter\Pdo\Mysql as DbAdapter;'
            '$db = new DbAdapter($config->bodega2->toArray());'
            '$m = new Mysql((array) $config->reportes); $n = new Mysql($config->historico);'
            '$p = new Mysql(["host" => $config->servidorBd, "dbname" => $config->nombreBd]);'
            '$q = new PDO($config->dsn, $config->username, $config->password);') -join "`n"))
        ((Get-PhpConexionesDelProyecto -Proyecto $p).Faltan -join ',') | Should Be 'ventas,bodega2,reportes,historico'
    }

    # Lo demas que lee del config.json. Un SoapClient con una URL de su config
    # ($uri = ...->get('config')->urlServicio) recibio una conexion (la 97 b antigua la
    # creaba asi): "must be of type ?string, stdClass given", al entrar.
    $codigoConfig = (@(
        '<?php'
        '$di->set("db", function () use ($di) {'
        '    $config = $di->get("config");'
        '    $cfg = $config->ventas;'
        '    return new PDO("pgsql:host={$cfg->host}", $cfg->username, $cfg->password);'
        '});'
        '$url = DI::getDefault()->get("config")->urlServicio;'
        '$ws = new \SoapClient($url, []);'
        '// $x = $config->comentado;'
        '$t = isset($config->tiempo) ? $config->tiempo : 30;'
        'foreach ($config->rutas as $r) { }'
        '$app = $config->app->nombre;'
        '$central = $di->get("config")->central;'
        '$pdo = new PDO("sqlsrv:Server={$central->host}", $central->username, $central->password);'
        '$config = $di->get("config")->bodega;'
        '$h = $config->host;'
        '$lista = $di->get("config")->lista;'
        'foreach ($lista as $x) { }'
        '$cx = $di->get("config")->cx;'
        '$db2 = new DbAdapter($cx);'
        '$cfg = new Algo();'
        '$n2 = $cfg->nombre;') -join "`n")

    It "lo que lee su codigo de su config: conexion, seccion o valor; tambien por una variable (`$v = `$config->X); sin lo comentado; con isset, opcional" {
        $p = Proyecto 'config-usos' '{}'
        New-Item -ItemType Directory -Path (Join-Path $p 'src') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $p 'src\Module.php'), $codigoConfig)
        Remove-Item -LiteralPath (Join-Path $p 'Module.php') -Force
        $u = @(Get-PhpConfigUsos -Proyecto $p | ForEach-Object { "$($_.Nombre)=$($_.Uso)$(if ($_.Opcional) { '?' })@$($_.Archivo):$($_.Linea)" } | Select-Object -Unique)
        ($u -join ' ') | Should BeExactly 'ventas=conexion@src\Module.php:5 tiempo=valor?@src\Module.php:10 rutas=seccion@src\Module.php:11 app=seccion@src\Module.php:12 central=conexion@src\Module.php:14 bodega=conexion@src\Module.php:16 lista=seccion@src\Module.php:18 cx=conexion@src\Module.php:20 urlServicio=valor@src\Module.php:7'
    }

    It "contra su config.json: lo que falta (no lo opcional), una conexion que su codigo usa como valor (no se pregunta), y un texto donde lee campos" {
        $p = Proyecto 'config-contra' (@(
            '{'
            '    "urlServicio": { "host": "", "port": "", "dbname": "", "username": "", "password": "" },'
            '    "ventas": { "host": "h", "dbname": "v", "username": "u", "password": "p" },'
            '    "central": "Server=x",'
            '    "app": { "nombre": "a" }'
            '}') -join "`r`n")
        [IO.File]::WriteAllText((Join-Path $p 'Module.php'), $codigoConfig)
        $c = Get-PhpConexionesDelProyecto -Proyecto $p
        (@($c.Secciones | ForEach-Object { $_.Nombre }) -join ',') | Should BeExactly 'ventas'
        ($c.Faltan -join ',') | Should BeExactly 'bodega,cx'
        (@($c.FaltanValores | ForEach-Object { "$($_.Nombre)@$($_.Archivo):$($_.Linea)" }) -join ',') | Should BeExactly 'rutas@Module.php:11,lista@Module.php:18'
        (@($c.ComoValor | ForEach-Object { "$($_.Nombre)[$(@($_.Campos) -join ',')]@$($_.Archivo):$($_.Linea)" }) -join ',') | Should BeExactly 'urlServicio[host,port,dbname,username,password]@Module.php:7'
        (@($c.NoEsSeccion | ForEach-Object { "$($_.Nombre)=$($_.Es)@$($_.Archivo):$($_.Linea)" }) -join ',') | Should BeExactly 'central=un texto@Module.php:14'
        (@(Get-PhpConfigAvisos -Conexiones $c) | ForEach-Object { "$($_.Grave)|$($_.Texto)" }) -join "`n" | Should BeExactly (@(
            "True|En su config.json, 'urlServicio' es una conexion (host, port, dbname, username, password), y su codigo lo usa como un valor (Module.php:7): pon ahi su valor (una URL, un texto) en vez de la conexion. La 97 b antigua creaba asi lo que no era una conexion."
            "True|En su config.json, 'central' es un texto, y su codigo lee sus campos (Module.php:14): ahi va un objeto, { ... }."
            'False|Su codigo lee de su config.json lo que no tiene: rutas (Module.php:11), lista (Module.php:18).') -join "`n")
        # Sin config.json no se compara (puede leer otra config); los nombres distinguen mayusculas, como en PHP.
        $sin = Get-PhpConexionesDelProyecto -Proyecto (Proyecto 'config-sin' $null)
        "$(@($sin.FaltanValores).Count)|$(@($sin.ComoValor).Count)|$(@($sin.NoEsSeccion).Count)" | Should Be '0|0|0'
        $q = Proyecto 'config-mayusculas' '{ "Rutas": {} }'
        [IO.File]::WriteAllText((Join-Path $q 'Module.php'), "<?php`n`$r = `$config->rutas->a;`n")
        (@((Get-PhpConexionesDelProyecto -Proyecto $q).FaltanValores | ForEach-Object { $_.Nombre }) -join ',') | Should BeExactly 'rutas'
        @(Get-PhpConfigAvisos -Conexiones ([PSCustomObject]@{ Secciones = @(); Faltan = @(); Error = 'no tiene config.json' })).Count | Should Be 0
    }

    It "el comando (97 b) dice lo que no es una conexion y no lo pregunta; la 99 y la 83 lo dicen tambien" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $p = Proyecto 'config-cmd' '{ "urlServicio": { "host": "", "dbname": "", "username": "", "password": "" }, "ventas": { "host": "h", "dbname": "", "username": "u", "password": "p" } }'
        [IO.File]::WriteAllText((Join-Path $p 'Module.php'), $codigoConfig)
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = Join-Path $RaizTmp 'config-lad'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Set-PhpVariables.ps1') -Path $p -Conexiones 2>&1 | Out-String
            $o | Should Match "'urlServicio' es una conexion \(host, dbname, username, password\), y su codigo lo usa como un valor \(Module\.php:7\)"
            $o | Should Match 'lee de su config\.json lo que no tiene: rutas \(Module\.php:11\)'
            $o | Should Match "Conexion 'ventas'"
            $o | Should Not Match "Conexion 'urlServicio'"
        }
        finally { $env:LOCALAPPDATA = $antes }
        $a = @(Get-PhpServiciosAvisosConexiones -Plan @([PSCustomObject]@{ Proyecto = $p; Interfaz = $false; Estado = 'listo' }))
        (@($a | ForEach-Object { "$($_.Grave)" }) -join ',') | Should Be 'False,False,True,False'
        $a[1].Texto | Should BeExactly 'config-cmd: conexiones sin datos en su config.json: ventas (dbname). La 97 y b.'
        $a[2].Texto | Should Match "^config-cmd: En su config\.json, 'urlServicio' es una conexion"
        $a[3].Texto | Should Match '^config-cmd: Su codigo lee de su config\.json lo que no tiene: rutas \(Module\.php:11\), app \(Module\.php:12\), lista \(Module\.php:18\)\.$'
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpServicios.ps1') -Raw
        $t | Should Match ([regex]::Escape("Write-Host `"  `$(`$aviso.Texto)`" -ForegroundColor `$(if (`$aviso.Grave) { 'Red' } else { 'Yellow' })"))
        # La 83: un aviso grave es un problema (sale con 1); lo que falta, no.
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpCheck.ps1') -Raw
        $t | Should Match '(?s)\$conf = Get-PhpConexionesDelProyecto -Proyecto \$carpeta.*?\$avisos = @\(Get-PhpConfigAvisos -Conexiones \$conf\).*?foreach \(\$a in \$avisos\) \{\s*if \(\$a\.Grave\) \{ \$problemas\+\+ \}'
        $t.IndexOf('$conf = Get-PhpConexionesDelProyecto') | Should BeLessThan $t.IndexOf('exit $(if ($problemas -gt 0)')
    }

    It "lo contestado se recuerda por proyecto; la clave, cifrada (no esta en el archivo)" {
        $a = Join-Path $RaizTmp 'conexiones-guardadas.txt'
        Remove-Item -LiteralPath $a -Force -ErrorAction SilentlyContinue
        Set-PhpConexionGuardada -Proyecto 'C:\p\' -Seccion 'db' -Campo 'host' -Valor '10.1.1.1' -Archivo $a
        Set-PhpConexionGuardada -Proyecto 'C:\p' -Seccion 'db' -Campo 'password' -Valor 'nadie-la-ve' -Archivo $a
        Set-PhpConexionGuardada -Proyecto 'C:\p' -Seccion 'db' -Campo 'host' -Valor '10.2.2.2' -Archivo $a
        Set-PhpConexionGuardada -Proyecto 'C:\otro' -Seccion 'db' -Campo 'host' -Valor 'x' -Archivo $a
        $g = Get-PhpConexionesGuardadas -Proyecto 'C:\p' -Archivo $a
        "$($g['db|host']) $($g['db|password']) $($g.Count)" | Should Be '10.2.2.2 nadie-la-ve 2'
        [IO.File]::ReadAllText($a) | Should Not Match 'nadie-la-ve'
        { Set-PhpConexionGuardada -Proyecto 'C:\p' -Seccion 'db' -Campo 'host' -Valor "a`tb" -Archivo $a } | Should Throw
    }

    It "escribirlas: en su sitio si todo esta (lo demas igual; un numero sigue siendo numero; la clave con comillas, escapada); si falta una seccion, se reescribe ordenado" {
        $r = Get-PhpConfigConConexiones -Texto $config -Valores @{ db = [ordered]@{ host = '10.1.1.1'; port = '5433'; password = 'a"b\c' }; bodega = [ordered]@{ dbname = 'bod' } }
        $r.Reescrito | Should Be $false
        $antes = $config -split "`r`n"; $despues = $r.Texto -split "`r`n"
        (@(0..($antes.Count - 1) | Where-Object { $antes[$_] -cne $despues[$_] }) -join ',') | Should Be '2,3,6,8'
        "$($despues[2].Trim()) $($despues[3].Trim()) $($despues[6].Trim())" | Should BeExactly '"host": "10.1.1.1", "port": 5433, "password": "a\"b\\c"'
        $o = ConvertFrom-PhpJson -Texto $r.Texto
        "$($o['db']['password'])|$($o['bodega']['dbname'])|$($o['auth'])" | Should BeExactly 'a"b\c|bod|con } y { dentro'
        $r = Get-PhpConfigConConexiones -Texto $config -Valores @{ nuevo = [ordered]@{ host = 'h'; dbname = 'n' } }
        $r.Reescrito | Should Be $true
        $o = ConvertFrom-PhpJson -Texto $r.Texto
        "$($o['nuevo']['host'])|$($o['nuevo']['dbname'])|$($o['db']['dbname'])|$($o['otra']['url'])" | Should Be 'h|n|base|y'
        (Get-PhpConfigConConexiones -Texto '' -Valores @{ db = [ordered]@{ host = 'h' } }).Texto | Should Match '(?s)^\{\r\n    "db": \{\r\n        "host": "h"\r\n    \}\r\n\}'
    }

    It "con copia (y su BOM, si lo tenia); se deshace como lo de la 83" {
        $p = Proyecto 'conexiones-copia' $config
        [IO.File]::WriteAllBytes((Join-Path $p 'config.json'), [byte[]](@(0xEF, 0xBB, 0xBF) + [Text.Encoding]::UTF8.GetBytes($config)))
        $antes = [IO.File]::ReadAllBytes((Join-Path $p 'config.json'))
        $base = Join-Path $RaizTmp 'conexiones-copias-prueba'
        [void](Invoke-PhpArchivoConCopia -Carpeta $p -Archivo 'config.json' -Texto ($config.Replace('"host": ""', '"host": "h"')) -Base $base -ConBom)
        $b = [IO.File]::ReadAllBytes((Join-Path $p 'config.json'))
        "$($b[0]) $($b[1]) $($b[2])" | Should Be '239 187 191'
        [Text.Encoding]::UTF8.GetString($b) | Should Match '"host": "h"'
        (Restore-PhpAdaptacion -Carpeta $p -Base $base).Restaurados -join ',' | Should Be 'config.json'
        [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $p 'config.json'))) | Should Be ([Convert]::ToBase64String($antes))
    }

    It "dos veces en el mismo segundo: dos copias, y deshacer dos veces lo deja como estaba" {
        $p = Proyecto 'conexiones-segundo' $config
        $base = Join-Path $RaizTmp 'conexiones-copias-segundo'
        $t = [datetime]'2026-12-17 10:00:00'
        $c1 = Invoke-PhpArchivoConCopia -Carpeta $p -Archivo 'config.json' -Texto ($config.Replace('"host": ""', '"host": "uno"')) -Base $base -Ahora $t
        $c2 = Invoke-PhpArchivoConCopia -Carpeta $p -Archivo 'config.json' -Texto ($config.Replace('"host": ""', '"host": "dos"')) -Base $base -Ahora $t
        "$(Split-Path -Leaf $c1) $(Split-Path -Leaf $c2)" | Should Be 'conexiones-segundo-20261217-100000 conexiones-segundo-20261217-100000-002'
        foreach ($k in 1, 2) { (Restore-PhpAdaptacion -Carpeta $p -Base $base).Restaurados -join ',' | Should Be 'config.json' }
        [IO.File]::ReadAllText((Join-Path $p 'config.json')) | Should BeExactly $config
    }

    # Con una copia vacia del que no existia, deshacer dejaba un config.json vacio.
    It "si no tenia config.json, deshacer quita el que hizo el kit (sin copia vacia); si lo cambiaste despues, no se toca" {
        $base = Join-Path $RaizTmp 'conexiones-copias-nuevo'
        $p = Proyecto 'conexiones-nuevo' $null
        $c = Invoke-PhpArchivoConCopia -Carpeta $p -Archivo 'config.json' -Texto $config -Base $base
        Test-Path -LiteralPath (Join-Path $c 'config.json') | Should Be $false
        $d = Restore-PhpAdaptacion -Carpeta $p -Base $base
        "$($d.Restaurados -join ',')|$($d.Borrados -join ',')|$(Test-Path -LiteralPath (Join-Path $p 'config.json'))" | Should Be 'config.json|config.json|False'
        $q = Proyecto 'conexiones-nuevo-tocado' $null
        [void](Invoke-PhpArchivoConCopia -Carpeta $q -Archivo 'config.json' -Texto $config -Base $base)
        Add-Content -LiteralPath (Join-Path $q 'config.json') -Value '// a mano'
        $d = Restore-PhpAdaptacion -Carpeta $q -Base $base
        "$($d.Borrados -join ',')|$($d.CambiadosDespues -join ',')|$(Test-Path -LiteralPath (Join-Path $q 'config.json'))" | Should Be '|config.json|True'
    }

    It "el comando, al deshacer un config.json que hizo el kit: lo quita y lo dice" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Set-PhpVariables.ps1'
        $p = Proyecto 'conexiones-cmd-nuevo' $null
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = Join-Path $RaizTmp 'conexiones-lad-nuevo'
            [void](Invoke-PhpArchivoConCopia -Carpeta $p -Archivo 'config.json' -Texto $config -Base (Join-Path $env:LOCALAPPDATA 'CriisDevKit\conexiones-copias'))
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Conexiones -Deshacer 2>&1 | Out-String
            $o | Should Match 'No tenia config\.json: se quita'
            Test-Path -LiteralPath (Join-Path $p 'config.json') | Should Be $false
        }
        finally { $env:LOCALAPPDATA = $antes }
    }

    It "el comando: sin nadie delante no escribe nada (ni ensena la clave); deshacer sin copias, nada; la 99 avisa de lo que falta" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $s = Resolve-KitScript -Nombre 'Set-PhpVariables.ps1'
        $p = Proyecto 'conexiones-cmd' $config
        $antes = $env:LOCALAPPDATA
        try {
            $env:LOCALAPPDATA = Join-Path $RaizTmp 'conexiones-lad'
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Conexiones 2>&1 | Out-String
            $LASTEXITCODE | Should Be 0
            $o | Should Match "Conexion 'db'"
            $o | Should Match 'nada que escribir'
            $o | Should Not Match 'la-de-antes'
            [IO.File]::ReadAllText((Join-Path $p 'config.json')) | Should BeExactly $config
            $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $s -Path $p -Conexiones -Deshacer 2>&1 | Out-String
            $o | Should Match 'nada que deshacer'
        }
        finally { $env:LOCALAPPDATA = $antes }
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-PhpServicios.ps1') -Raw
        $t | Should Match 'foreach \(\$aviso in @\(Get-PhpServiciosAvisosConexiones -Plan \$plan\)\)'
    }

    # Antes de escribir, si el servidor de cada una contesta. Solo eso: para probar
    # el usuario y la clave habria que saber el tipo de cada base y su DSN entero.
    It "a que servidor y puertos probar: el puerto de la seccion, o el que lleve el host (srv,1433 / srv:5432), o los de los tipos de base de su codigo, o todos" {
        foreach ($caso in @(
            @{ S = 'srv.ejemplo.com'; P = ''; M = @('pgsql'); E = 'srv.ejemplo.com|5432|' }
            @{ S = 'srv,1450'; P = ''; M = @(); E = 'srv|1450|' }
            @{ S = 'srv:5433'; P = '9999'; M = @(); E = 'srv|9999|' }
            @{ S = 'SRV\SQLEXPRESS'; P = ''; M = @('sqlsrv', 'dblib'); E = 'SRV|1433|SQLEXPRESS' }
            @{ S = 'srv'; P = ''; M = @(); E = 'srv|5432,1433,3306|' }
            @{ S = 'srv'; P = 'abc'; M = @('mysql', 'pgsql'); E = 'srv|3306,5432|' })) {
            $d = Get-PhpConexionDestino -Servidor $caso.S -Puerto $caso.P -Motores $caso.M
            "$($caso.S)=$($d.Servidor)|$($d.Puertos -join ',')|$($d.Instancia)" | Should BeExactly "$($caso.S)=$($caso.E)"
        }
    }

    It "si contesta: un puerto que escucha, si; uno cerrado, no; se prueban en orden hasta que uno conteste" {
        $l = New-Object System.Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0); $l.Start()
        $puerto = $l.LocalEndpoint.Port
        try { Test-PhpPuertoAbierto -Servidor '127.0.0.1' -Puerto $puerto | Should Be $true }
        finally { $l.Stop() }
        # Cerrado: Windows reintenta unos 2 s en 127.0.0.1 antes de rechazarlo.
        Test-PhpPuertoAbierto -Servidor '127.0.0.1' -Puerto $puerto -TimeoutMs 5000 | Should Be $false
        $probados = New-Object System.Collections.ArrayList
        $probar = { param($s, $p) [void]$probados.Add("${s}:$p"); $p -eq 1433 }.GetNewClosure()
        $a = Test-PhpConexionAlcanzable -Servidor 'srv' -Motores @('pgsql', 'sqlsrv', 'mysql') -Probar $probar
        "$($a.EnPuerto)|$($probados -join ',')" | Should Be '1433|srv:5432,srv:1433'
        $n = Test-PhpConexionAlcanzable -Servidor 'srv' -Puerto '5432' -Probar { $false }
        "[$($n.EnPuerto)]" | Should Be '[]'
    }

    It "antes de escribir: las que se van a escribir y tienen servidor, con su host y su puerto como quedaran; los tipos de base, de su codigo (sin lo comentado)" {
        $p = Proyecto 'conexiones-alcance' $config
        [IO.File]::WriteAllText((Join-Path $p 'Db.php'), "<?php`n`$a = new PDO(`"pgsql:host={`$h}`");`n// `$b = new PDO('sqlsrv:server=x');`n")
        (@(Get-PhpMotoresDelCodigo -Proyecto $p) -join ',') | Should Be 'pgsql'
        $c = Get-PhpConexionesDelProyecto -Proyecto $p
        $secciones = @($c.Secciones) + @([PSCustomObject]@{ Nombre = 'nuevo'; Campos = $PhpConexionCampos; Valores = [ordered]@{} }) + @([PSCustomObject]@{ Nombre = 'otra'; Campos = $PhpConexionCampos; Valores = [ordered]@{ host = 'viejo.ejemplo.com'; port = '1433' } })
        $valores = @{ db = [ordered]@{ host = '10.1.1.1' }; bodega = [ordered]@{ dbname = 'b' }; nuevo = [ordered]@{ host = 'h,1450' }; otra = [ordered]@{ host = 'nuevo.ejemplo.com' } }
        $probados = New-Object System.Collections.ArrayList
        $r = @(Test-PhpConexionesAEscribir -Secciones $secciones -Valores $valores -Motores @('pgsql') -Probar ({ param($s, $pp) [void]$probados.Add("${s}:$pp"); $s -eq 'h' }.GetNewClosure()))
        (@($r | ForEach-Object { "$($_.Seccion) $($_.Servidor) [$($_.EnPuerto)]" }) -join ' | ') | Should Be 'db 10.1.1.1 [] | nuevo h [1450] | otra nuevo.ejemplo.com []'
        ($probados -join ',') | Should Be '10.1.1.1:5432,h:1450,nuevo.ejemplo.com:1433'
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Set-PhpVariables.ps1') -Raw
        $t.IndexOf('foreach ($alcance in @(Test-PhpConexionesAEscribir -Secciones $secciones -Valores $valores') | Should BeLessThan $t.IndexOf("Read-KitSiNo '  Escribirlo?")
        $t.IndexOf('foreach ($alcance in @(Test-PhpConexionesAEscribir') | Should BeGreaterThan $t.IndexOf('$resumen | ForEach-Object')
    }

    It "la 99 avisa, antes de levantarlas, de las conexiones que faltan o estan sin datos; ni de la interfaz ni de las que ya no existen" {
        $p = Proyecto 'conexiones-avisos' $config
        $plan = @(
            [PSCustomObject]@{ Proyecto = $p; Interfaz = $false; Estado = 'listo' }
            [PSCustomObject]@{ Proyecto = $p; Interfaz = $true; Estado = 'listo' }
            [PSCustomObject]@{ Proyecto = $p; Interfaz = $false; Estado = 'no-existe' })
        (@(Get-PhpServiciosAvisosConexiones -Plan $plan | ForEach-Object { $_.Texto }) -join ' | ') | Should Be 'conexiones-avisos: su codigo usa conexiones que su config.json no tiene: nuevo. La 97 y b. | conexiones-avisos: conexiones sin datos en su config.json: db (host); bodega (dbname, username, password). La 97 y b.'
    }
}

# Como en las demas pruebas: la carpeta temporal se va al terminar. Sin esto se
# quedaba en %TEMP% una por ejecucion (250 en ocho meses, con las mutaciones).
Remove-Item -LiteralPath $RaizTmp -Recurse -Force -ErrorAction SilentlyContinue
