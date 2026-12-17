#Requires -Version 5.1
<#
    Pruebas de lib\Php.ps1: MariaDB portable (93 y 94). Instalarla, exportar e
    importar la base de un proyecto, la conexion en su .env y su Doctor.

    Las demas de PHP, en los otros tests\Php*.Tests.ps1 (partidas por temas: con
    Run-Tests -Paralelo cada una va en su proceso); lo que comparten, en
    tests\Php.Comun.ps1.
#>

$RaizTmp = Join-Path ([IO.Path]::GetTempPath()) ("php-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $RaizTmp -Force | Out-Null
. (Join-Path $PSScriptRoot "Php.Comun.ps1")

Describe "PHP: MariaDB, exportar e importar la base de un proyecto (94)" {

    $w = Join-Path $RaizTmp ('maria-sql-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
    New-Item -ItemType Directory -Path $w -Force | Out-Null

    It "la copia: con el nombre de la base y la fecha; la de antes de importar, con los datos del kit (no en Descargas)" {
        $t = [datetime]'2026-12-14T17:11:03'
        Get-MariaDbCopiaArchivo -Base 'tienda' -Ahora $t -Carpeta 'C:\x' | Should Be 'C:\x\tienda-20261214-171103.sql'
        Get-MariaDbCopiaArchivo -Base 'tienda' -Que 'antes-de-importar' -Ahora $t -Carpeta 'C:\x' | Should Be 'C:\x\tienda-antes-de-importar-20261214-171103.sql'
        (Split-Path -Parent (Get-MariaDbCopiaArchivo -Base 'tienda')) | Should Be ([IO.Path]::Combine((Get-KitCarpetaDescargas), 'CriisDevKit-MariaDB'))
        $MariaDbCopias.StartsWith($env:LOCALAPPDATA) | Should Be $true
        @($KitDatosLocales | Where-Object { $_.Nombre -eq 'mariadb-copias' -and $_.Aparte -and -not $_.Regenerable }).Count | Should Be 1
    }

    It "dos en el mismo segundo (importar dos veces seguidas): la segunda no pisa la primera" {
        $x = Join-Path $w 'copias-segundo'; New-Item -ItemType Directory -Path $x -Force | Out-Null
        $t = [datetime]'2026-12-14T17:11:03'
        [IO.File]::WriteAllText((Join-Path $x 'tienda-antes-de-importar-20261214-171103.sql'), 'la primera')
        Get-MariaDbCopiaArchivo -Base 'tienda' -Que 'antes-de-importar' -Ahora $t -Carpeta $x | Should Be (Join-Path $x 'tienda-antes-de-importar-20261214-171103-002.sql')
    }

    Context "exportar: mariadb-dump" {
        Mock Invoke-MariaDbPrograma { [PSCustomObject]@{ Codigo = 0; Salida = '' } }
        It "la base entera y coherente, directa al archivo, sin CREATE DATABASE (se carga en la que se quiera)" {
            $f = Join-Path $w 'sub\tienda.sql'
            [void](Export-MariaDbBase -Bin 'C:\m\bin' -Cnf 'C:\d\cliente.cnf' -Base 'tienda' -Archivo $f)
            Test-Path -LiteralPath (Join-Path $w 'sub') | Should Be $true
            Assert-MockCalled Invoke-MariaDbPrograma -Times 1 -Exactly -ParameterFilter {
                $Exe -eq 'C:\m\bin\mariadb-dump.exe' -and $Cnf -eq 'C:\d\cliente.cnf' -and
                ($Argumentos -join ' ') -eq "--single-transaction --routines --events --triggers --default-character-set=utf8mb4 --result-file=$f tienda" }
        }
    }

    It "importar: el .sql entero por la entrada, sin el BOM del Bloc de notas (y sin tocar lo demas)" {
        $exe = Join-Path $w 'bytes.exe'
        Add-Type -OutputAssembly $exe -OutputType ConsoleApplication -TypeDefinition @'
public static class Bytes { public static void Main() {
    var ms = new System.IO.MemoryStream(); System.Console.OpenStandardInput().CopyTo(ms); var b = ms.ToArray();
    System.Console.Write(b.Length + ":" + (b.Length > 0 ? b[0].ToString("X2") : "-"));
} }
'@
        $conBom = Join-Path $w 'con-bom.sql'; [IO.File]::WriteAllText($conBom, "SELECT 'Pena';", (New-Object Text.UTF8Encoding($true)))
        $sinBom = Join-Path $w 'sin-bom.sql'; [IO.File]::WriteAllText($sinBom, "SELECT 'Pena';", (New-Object Text.UTF8Encoding($false)))
        "$((Invoke-MariaDbPrograma -Exe $exe -Cnf 'C:\d\cliente.cnf' -ArchivoEntrada $conBom).Salida)|$((Invoke-MariaDbPrograma -Exe $exe -Cnf 'C:\d\cliente.cnf' -ArchivoEntrada $sinBom).Salida)" | Should Be '14:53|14:53'
        # Y uno grande (mas de lo que cabe en el buffer de la salida) llega entero.
        $grande = Join-Path $w 'grande.sql'; [IO.File]::WriteAllText($grande, ("INSERT INTO t VALUES (1);`n" * 40000))
        (Invoke-MariaDbPrograma -Exe $exe -Cnf 'C:\d\cliente.cnf' -ArchivoEntrada $grande).Salida | Should Be "$((Get-Item $grande).Length):49"
    }

    It "del error, lo que importa: sus lineas ERROR, no el marco de guiones con la sentencia" {
        Get-MariaDbError -Salida "--------------`r`nINSERT INTO no_existe VALUES (1)`r`n--------------`r`n`r`nERROR 1146 (42S02) at line 1: Table 'tienda.no_existe' doesn't exist" |
            Should Be "ERROR 1146 (42S02) at line 1: Table 'tienda.no_existe' doesn't exist"
        Get-MariaDbError -Salida "  algo raro  " | Should Be 'algo raro'
    }

    It "Start-MariaDB: crear, exportar e importar sacan la base igual; importar copia antes (si hay tablas) y dice como volver" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-MariaDB.ps1') -Raw
        ([regex]::Matches($t, '\$base = Resolve-Base; if \(-not \$base\) \{ exit 1 \}')).Count | Should Be 2
        $t | Should Match '(?s)if \(\$tablas\) \{\s*\$copia = Get-MariaDbCopiaArchivo -Base \$base -Que ''antes-de-importar'' -Carpeta \$MariaDbCopias.*Export-MariaDbBase.*exit 1 \}.*Remove-KitArchivosViejos -Carpeta \$MariaDbCopias.*-ArchivoEntrada \$origen'
        $t | Should Match 'Para dejarla como estaba:  \.\\bin\\start\\Start-MariaDB\.bat -Importar `"\$copia`" -Nombre \$base'
        $t | Should Match 'No hay ninguna base \$base\. Creala primero'
    }

    Remove-Item -LiteralPath $w -Recurse -Force -ErrorAction SilentlyContinue
}

Describe "PHP: MariaDB, la conexion en el .env del proyecto (94, -EscribirEnv)" {

    $w = Join-Path $RaizTmp ('maria-env-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
    $conexion = Get-MariaDbEnv -Nombre 'tienda' -Clave 'K123abc' -Puerto 3306 -Version '11.8.10'
    $copias = Join-Path $w 'lad\env-copias'
    function Proyecto { param([string]$Nombre, [string]$Consola, [hashtable]$Archivos = @{})
        $p = Join-Path $w $Nombre
        New-Item -ItemType Directory -Path (Split-Path -Parent (Join-Path $p $Consola)) -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $p $Consola), '<?php')
        foreach ($k in $Archivos.Keys) { [IO.File]::WriteAllText((Join-Path $p $k), $Archivos[$k]) }
        return $p
    }
    # El .env.example de Laravel 11: SQLite por defecto y las de MySQL comentadas.
    $laravel11 = "APP_NAME=Laravel`nAPP_KEY=`n`nDB_CONNECTION=sqlite`n# DB_HOST=127.0.0.1`n# DB_PORT=3306`n# DB_DATABASE=laravel`n# DB_USERNAME=root`n# DB_PASSWORD=`n`nSESSION_DRIVER=database`n"

    It "las lineas: la activa se cambia, la comentada (Laravel 11) se descomenta, la que falta se anade; lo demas igual" {
        $v = [ordered]@{ DB_CONNECTION = 'mysql'; DB_HOST = '127.0.0.1'; DB_DATABASE = 'tienda'; DB_PASSWORD = 'K123abc'; NUEVA = 'x' }
        Set-EnvValores -Texto $laravel11 -Valores $v |
            Should Be "APP_NAME=Laravel`nAPP_KEY=`n`nDB_CONNECTION=mysql`nDB_HOST=127.0.0.1`n# DB_PORT=3306`nDB_DATABASE=tienda`n# DB_USERNAME=root`nDB_PASSWORD=K123abc`n`nSESSION_DRIVER=database`nNUEVA=x`n"
        # Con CRLF, CRLF; sin salto al final, se le pone antes de anadir.
        Set-EnvValores -Texto "A=1`r`nB=2" -Valores ([ordered]@{ B = '3'; C = '4' }) | Should Be "A=1`r`nB=3`r`nC=4`r`n"
        Set-EnvValores -Texto '' -Valores ([ordered]@{ A = '1' }) | Should Be "A=1`n"
    }

    It "donde: Laravel, su .env; Symfony, su .env.local (el .env se sube al repositorio); otro, ninguno" {
        (Get-MariaDbEnvDestino -Proyecto (Proyecto 'd-laravel' 'artisan')).Archivo | Should Be (Join-Path $w 'd-laravel\.env')
        (Get-MariaDbEnvDestino -Proyecto (Proyecto 'd-symfony' 'bin\console')).Archivo | Should Be (Join-Path $w 'd-symfony\.env.local')
        Get-MariaDbEnvDestino -Proyecto (Proyecto 'd-otro' 'index.php') | Should BeNullOrEmpty
    }

    It "un Laravel con su .env: la conexion entera con su clave, y la copia del de antes FUERA del proyecto" {
        $p = Proyecto 'laravel' 'artisan' @{ '.env' = $laravel11 }
        $r = Write-MariaDbEnvProyecto -Proyecto $p -Conexion $conexion -Copias $copias -Ahora ([datetime]'2026-12-14T18:00:00')
        $t = [IO.File]::ReadAllText((Join-Path $p '.env'))
        foreach ($l in 'DB_CONNECTION=mysql', 'DB_HOST=127.0.0.1', 'DB_PORT=3306', 'DB_DATABASE=tienda', 'DB_USERNAME=tienda', 'DB_PASSWORD=K123abc', 'SESSION_DRIVER=database') { $t | Should Match "(?m)^$([regex]::Escape($l))$" }
        $r.Copia | Should Be (Join-Path $copias 'laravel-env-20261214-180000')
        [IO.File]::ReadAllText($r.Copia) | Should Be $laravel11
        $r.Copia.StartsWith($p) | Should Be $false
        @(Get-ChildItem -LiteralPath $p -Force | ForEach-Object { $_.Name } | Sort-Object) -join ' ' | Should Be '.env artisan'
    }

    It "dos veces en el mismo segundo: dos copias, y la primera sigue siendo el .env de antes" {
        $p = Proyecto 'laravel-segundo' 'artisan' @{ '.env' = $laravel11 }
        $t = [datetime]'2026-12-17T10:00:00'
        $r1 = Write-MariaDbEnvProyecto -Proyecto $p -Conexion $conexion -Copias $copias -Ahora $t
        $r2 = Write-MariaDbEnvProyecto -Proyecto $p -Conexion $conexion -Copias $copias -Ahora $t
        "$(Split-Path -Leaf $r1.Copia) $(Split-Path -Leaf $r2.Copia)" | Should Be 'laravel-segundo-env-20261217-100000 laravel-segundo-env-20261217-100000-002'
        [IO.File]::ReadAllText($r1.Copia) | Should Be $laravel11
    }

    It "un Laravel sin .env: lo hace desde .env.example (que no se toca) y avisa de su clave" {
        $p = Proyecto 'laravel-nuevo' 'artisan' @{ '.env.example' = $laravel11 }
        $r = Write-MariaDbEnvProyecto -Proyecto $p -Conexion $conexion -Copias $copias
        "$($r.DesdePlantilla)|$($null -eq $r.Copia)" | Should Be 'True|True'
        [IO.File]::ReadAllText((Join-Path $p '.env')) | Should Match '(?m)^DB_PASSWORD=K123abc$'
        [IO.File]::ReadAllText((Join-Path $p '.env.example')) | Should Be $laravel11
    }

    It "un Symfony: DATABASE_URL en su .env.local; un framework que no se sabe: nada" {
        $p = Proyecto 'symfony' 'bin\console' @{ '.env' = "DATABASE_URL=`"postgresql://app:!ChangeMe!@127.0.0.1:5432/app`"`n" }
        $r = Write-MariaDbEnvProyecto -Proyecto $p -Conexion $conexion -Copias $copias
        $r.Archivo | Should Be (Join-Path $p '.env.local')
        [IO.File]::ReadAllText((Join-Path $p '.env.local')) | Should Be "DATABASE_URL=`"mysql://tienda:K123abc@127.0.0.1:3306/tienda?serverVersion=11.8.10-MariaDB&charset=utf8mb4`"`n"
        [IO.File]::ReadAllText((Join-Path $p '.env')) | Should Match 'postgresql'
        $otro = Proyecto 'otro' 'index.php'
        Write-MariaDbEnvProyecto -Proyecto $otro -Conexion $conexion -Copias $copias | Should BeNullOrEmpty
        @(Get-ChildItem -LiteralPath $otro -Force).Count | Should Be 1
    }

    It "Start-MariaDB -CrearBase -EscribirEnv: en el proyecto de -Path, solo con una clave nueva; y que las copias son tuyas" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-MariaDB.ps1') -Raw
        $t | Should Match '(?s)if \(\$clave -and \$EscribirEnv\) \{.*Resolve-PhpProyecto -Path \$Path.*Write-MariaDbEnvProyecto -Proyecto \$carpeta -Conexion \$paraEnv'
        @($KitDatosLocales | Where-Object { $_.Nombre -eq 'env-copias' -and $_.Aparte }).Count | Should Be 1
        $EnvCopias.StartsWith($env:LOCALAPPDATA) | Should Be $true
    }

    Remove-Item -LiteralPath $w -Recurse -Force -ErrorAction SilentlyContinue
}

Describe "PHP: el Doctor de MariaDB" {

    . (Join-Path $KitRoot "lib\Doctor.ps1")
    function Reset-Doctor { $script:JsonSections = @(); $script:ReportLines = @(); $script:Problems = 0; $script:Warnings = 0; $script:Fixes = @() }
    function Seccion { @($script:JsonSections | Where-Object { $_.titulo -eq 'MariaDB' })[0] }
    function Check { param([string]$Etiqueta) @(@(Seccion).comprobaciones | Where-Object { $_.etiqueta.Trim() -eq $Etiqueta })[0] }
    Mock Write-Host { }

    $w = Join-Path $RaizTmp ('doctor-maria-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
    $MariaDbRoot = Join-Path $w 'MariaDB'; $MariaDbDatos = Join-Path $w 'lad\CriisDevKit\mariadb-datos'
    function Programas { param([string]$Version)
        $c = Join-Path $MariaDbRoot "mariadb-$((Get-MariaDbLinea $Version))"
        New-Item -ItemType Directory -Path (Join-Path $c 'bin') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $c 'bin\mariadbd.exe'), 'x')
        [IO.File]::WriteAllText((Join-Path $c '.criisdevkit-origen'), "downloads.mariadb.org mariadb-$Version-winx64.zip")
    }
    function Datos { param([string]$Version)
        New-Item -ItemType Directory -Path (Join-Path $MariaDbDatos 'mysql') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $MariaDbDatos 'criisdevkit-version.txt'), $Version)
    }
    function Limpiar { Remove-Item -LiteralPath $w -Recurse -Force -ErrorAction SilentlyContinue }

    Context "parada, con el puerto libre" {
        Mock Get-KitMariaDbEnMarcha { @() }
        Mock Test-PuertoOcupado { $false }

        It "sin MariaDB (ni programas ni datos), ni sale" {
            Limpiar; Reset-Doctor; Test-MariaDbInstall
            Seccion | Should BeNullOrEmpty
        }

        It "instalada y con sus datos de la misma version: en verde, y como arrancarla" {
            Limpiar; Programas '11.8.10'; Datos '11.8.10'; Reset-Doctor; Test-MariaDbInstall
            "$((Check 'mariadb-11.8').estado)|$((Check 'mariadb-11.8').valor)" | Should Be 'ok|MariaDB 11.8.10'
            (Check 'Datos').valor | Should Be "de la 11.8.10, en $MariaDbDatos"
            Check 'version' | Should BeNullOrEmpty
            "$((Check 'En marcha').estado)|$((Check 'En marcha').valor)" | Should Be 'info|no (se arranca con la 94)'
            $script:Problems + $script:Warnings | Should Be 0
        }

        It "datos de una mas nueva: no arrancaria (y que instalar); de una mas vieja: se ponen al dia" {
            Limpiar; Programas '11.8.10'; Datos '12.3.4'; Reset-Doctor; Test-MariaDbInstall
            (Check 'version').estado | Should Be 'fail'
            ((Check 'version').detalles -join ' ') | Should Match ([regex]::Escape('Setup-MariaDB.bat -Version 12.3'))
            Limpiar; Programas '12.3.4'; Datos '11.8.10'; Reset-Doctor; Test-MariaDbInstall
            (Check 'version').estado | Should Be 'info'
            (Check 'version').valor | Should Match 'mariadb-upgrade'
        }

        It "sin programas pero con datos, o al reves: lo dice" {
            Limpiar; Datos '11.8.10'; Reset-Doctor; Test-MariaDbInstall
            (Check 'Programas').estado | Should Be 'warn'
            Limpiar; Programas '11.8.10'; Reset-Doctor; Test-MariaDbInstall
            "$((Check 'Datos').estado)|$((Check 'Datos').valor)" | Should Be 'warn|sin preparar'
        }
    }

    Context "en marcha" {
        Mock Get-KitMariaDbEnMarcha { @(4321) }
        It "lo dice, con su puerto, y como pararla" {
            Limpiar; Programas '11.8.10'; Datos '11.8.10'; Reset-Doctor; Test-MariaDbInstall
            "$((Check 'En marcha').estado)|$((Check 'En marcha').valor)" | Should Be 'ok|si, en 127.0.0.1:3306'
            ((Check 'En marcha').detalles -join ' ') | Should Match 'Start-MariaDB\.bat -Parar'
        }
    }

    Context "parada, y otro programa en su puerto" {
        Mock Get-KitMariaDbEnMarcha { @() }
        Mock Test-PuertoOcupado { $true }
        It "no podria arrancar: lo dice, y como ver quien es" {
            Limpiar; Programas '11.8.10'; Datos '11.8.10'; Reset-Doctor; Test-MariaDbInstall
            (Check 'En marcha').estado | Should Be 'warn'
            ((Check 'En marcha').detalles -join ' ') | Should Match 'Find-Lock\.bat -Puerto 3306'
        }
    }

    Limpiar

    It "Doctor-Env la pasa, despues de PHP" {
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Doctor-Env.ps1') -Raw) | Should Match '(?m)^Test-PhpInstall\r?\nTest-MariaDbInstall\r?$'
    }
}

Describe "PHP: MariaDB portable (93 y 94)" {

    # Como contesta la API de mariadb.org (recortado).
    $lineas = @(
        [PSCustomObject]@{ release_id = '13.2'; release_status = 'RC';     release_support_type = 'Rolling' }
        [PSCustomObject]@{ release_id = '13.1'; release_status = 'Stable'; release_support_type = 'Rolling' }
        [PSCustomObject]@{ release_id = '12.3'; release_status = 'Stable'; release_support_type = 'Long Term Support' }
        [PSCustomObject]@{ release_id = '11.8'; release_status = 'Stable'; release_support_type = 'Long Term Support' }
        [PSCustomObject]@{ release_id = '10.11'; release_status = 'Stable'; release_support_type = 'Long Term Support' }
    )
    $ultima = '{"releases":{"12.3.4":{"release_id":"12.3.4","files":[' +
        '{"file_name":"mariadb-12.3.4-winx64-debugsymbols.zip","checksum":{"sha256sum":"aaa"}},' +
        '{"file_name":"mariadb-12.3.4-winx64.msi","checksum":{"sha256sum":"bbb"}},' +
        '{"file_name":"mariadb-12.3.4-winx64.zip","checksum":{"sha256sum":"178020ae"}},' +
        '{"file_name":"mariadb-12.3.4.tar.gz","checksum":{"sha256sum":"ccc"}}]}}}'

    It "la linea: la LTS estable mas alta (ni Rolling ni RC; 12.3 y no 10.11 por orden de texto), o la pedida" {
        Select-MariaDbLinea -Lineas $lineas | Should Be '12.3'
        Select-MariaDbLinea -Lineas $lineas -Version ' 11.8 ' | Should Be '11.8'
        Select-MariaDbLinea -Lineas $lineas -Version '9.9' | Should BeNullOrEmpty
        Select-MariaDbLinea -Lineas @($lineas[0], $lineas[1]) | Should BeNullOrEmpty
        # Como texto, '10.6' va antes que '10.11': por version, no.
        Select-MariaDbLinea -Lineas @([PSCustomObject]@{ release_id = '10.6'; release_status = 'Stable'; release_support_type = 'Long Term Support' }, $lineas[4]) | Should Be '10.11'
    }
    It "el zip de Windows (no el de simbolos ni el msi), por https y con su SHA-256" {
        $z = Get-MariaDbZip -Respuesta ($ultima | ConvertFrom-Json)
        "$($z.Version)|$($z.FileName)|$($z.Url)|$($z.Sha256)" | Should Be '12.3.4|mariadb-12.3.4-winx64.zip|https://downloads.mariadb.org/rest-api/mariadb/12.3.4/mariadb-12.3.4-winx64.zip|178020ae'
        Get-MariaDbZip -Respuesta ($ultima.Replace('"sha256sum":"178020ae"', '"md5sum":"x"') | ConvertFrom-Json) | Should BeNullOrEmpty
    }

    It "las instaladas, de la mas nueva a la mas vieja (solo las que tienen su mariadbd), y su version" {
        $raiz = Join-Path $RaizTmp 'maria-raiz'
        foreach ($v in '11.8', '12.3', '10.11') {
            $b = Join-Path $raiz "mariadb-$v\bin"; New-Item -ItemType Directory -Path $b -Force | Out-Null
            if ($v -ne '10.11') { [IO.File]::WriteAllText((Join-Path $b 'mariadbd.exe'), 'x') }
        }
        $i = @(Get-MariaDbInstaladas -Raiz $raiz)
        ($i | ForEach-Object { $_.Name }) -join ',' | Should Be 'mariadb-12.3,mariadb-11.8'
        [IO.File]::WriteAllText((Join-Path $i[0].FullName '.criisdevkit-origen'), "downloads.mariadb.org mariadb-12.3.4-winx64.zip`r`n")
        Get-MariaDbVersionDe -Carpeta $i[0] | Should Be '12.3.4'
        Get-MariaDbVersionDe -Carpeta $i[1] | Should Be '11.8'
    }

    It "la version de los datos: la que apunta el kit, si no la de MariaDB; y su linea" {
        $d = Join-Path $RaizTmp 'maria-datos-v'; New-Item -ItemType Directory -Path $d -Force | Out-Null
        Get-MariaDbVersionDatos -Datos $d | Should BeNullOrEmpty
        [IO.File]::WriteAllText((Join-Path $d 'mariadb_upgrade_info'), '11.8.10-MariaDB')
        Get-MariaDbVersionDatos -Datos $d | Should Be '11.8.10'
        Set-MariaDbVersionDatos -Version '12.3.4' -Datos $d
        Get-MariaDbVersionDatos -Datos $d | Should Be '12.3.4'
        Get-MariaDbLinea '12.3.4' | Should Be '12.3'
    }

    It "la clave: 24 letras y numeros sin los que se confunden, y cada vez otra" {
        $a = New-MariaDbClave; $b = New-MariaDbClave
        "$($a.Length)|$($a -cmatch '^[A-HJ-NP-Za-km-z2-9]+$')|$($a -ne $b)" | Should Be '24|True|True'
    }

    It "el my.ini: solo 127.0.0.1, el puerto, utf8mb4, los datos con / y el registro con nombre fijo" {
        $t = Get-MariaDbIni -Datos 'C:\Users\x\AppData\Local\CriisDevKit\mariadb-datos' -Puerto 3307
        foreach ($l in 'bind-address=127.0.0.1', 'port=3307', 'character-set-server=utf8mb4', 'datadir=C:/Users/x/AppData/Local/CriisDevKit/mariadb-datos', 'log-error=C:/Users/x/AppData/Local/CriisDevKit/mariadb-datos/mariadb.err') {
            ($t -split "`r`n") -contains $l | Should Be $true
        }
        $t | Should Not Match '\\'
        $d = Join-Path $RaizTmp 'maria-ini'; New-Item -ItemType Directory -Path $d -Force | Out-Null
        Get-MariaDbPuerto -Datos $d | Should Be 3306
        [IO.File]::WriteAllText((Join-Path $d 'my.ini'), $t)
        Get-MariaDbPuerto -Datos $d | Should Be 3307
        (Get-MariaDbClienteCnf -Clave 'abc' -Puerto 3307) | Should Be "[client]`r`nuser=root`r`npassword=abc`r`nhost=127.0.0.1`r`nport=3307`r`ndefault-character-set=utf8mb4`r`n"
    }

    It "el nombre de la base, de la carpeta del proyecto; y solo nombres que no rompen el SQL" {
        ConvertTo-MariaDbNombre 'Mi Tienda-2026' | Should Be 'mi_tienda_2026'
        ConvertTo-MariaDbNombre '2026app' | Should Be 'db_2026app'
        ConvertTo-MariaDbNombre '---' | Should BeNullOrEmpty
        (ConvertTo-MariaDbNombre ('a' * 40)).Length | Should Be 32
        foreach ($n in 'tienda', 'mi_tienda_2026', '_x') { "$n=$(Test-MariaDbNombre $n)" | Should Be "$n=True" }
        foreach ($n in "a';drop", 'Mayus', '1abc', ('a' * 33), '') { "$n=$(Test-MariaDbNombre $n)" | Should Be "$n=False" }
    }

    It "el SQL de la base: utf8mb4, el usuario desde 127.0.0.1 y localhost, permisos solo sobre ella; sin clave, el usuario no se toca" {
        $s = Get-MariaDbSqlCrearBase -Nombre 'tienda' -Clave 'K123'
        $s | Should Match ([regex]::Escape('CREATE DATABASE IF NOT EXISTS `tienda` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;'))
        foreach ($h in '127.0.0.1', 'localhost') {
            $s | Should Match ([regex]::Escape("CREATE USER IF NOT EXISTS 'tienda'@'$h' IDENTIFIED BY 'K123';"))
            $s | Should Match ([regex]::Escape("ALTER USER 'tienda'@'$h' IDENTIFIED BY 'K123';"))
            $s | Should Match ([regex]::Escape("GRANT ALL PRIVILEGES ON ``tienda``.* TO 'tienda'@'$h';"))
        }
        $s | Should Not Match 'ON \*\.\*'
        $sin = Get-MariaDbSqlCrearBase -Nombre 'tienda'
        "$($sin -match 'CREATE USER')|$($sin -match 'ALTER USER')|$($sin -match 'GRANT ALL')" | Should Be 'False|False|True'
        { Get-MariaDbSqlCrearBase -Nombre "x';drop" } | Should Throw
    }

    It "lo del .env: el de Laravel y el DATABASE_URL de Symfony" {
        $e = Get-MariaDbEnv -Nombre 'tienda' -Clave 'K123' -Puerto 3307 -Version '12.3.4'
        ($e.Laravel -join '|') | Should Be 'DB_CONNECTION=mysql|DB_HOST=127.0.0.1|DB_PORT=3307|DB_DATABASE=tienda|DB_USERNAME=tienda|DB_PASSWORD=K123'
        $e.Symfony | Should Be 'DATABASE_URL="mysql://tienda:K123@127.0.0.1:3307/tienda?serverVersion=12.3.4-MariaDB&charset=utf8mb4"'
    }

    It "los programas de MariaDB: el archivo de cliente el PRIMERO, y el SQL por la entrada (no en la linea de comandos)" {
        $d = Join-Path $RaizTmp 'maria-eco'; New-Item -ItemType Directory -Path $d -Force | Out-Null
        $exe = Join-Path $d 'eco.exe'
        Add-Type -OutputAssembly $exe -OutputType ConsoleApplication -TypeDefinition @'
public static class EcoMaria { public static int Main(string[] a) {
    System.Console.WriteLine("ARGS " + string.Join("|", a));
    System.Console.WriteLine("ENTRADA " + System.Console.In.ReadToEnd());
    return 3;
} }
'@
        $r = Invoke-MariaDbPrograma -Exe $exe -Cnf 'C:\d\cliente.cnf' -Argumentos @('--batch') -Entrada "SELECT 'clave';"
        $r.Codigo | Should Be 3
        $r.Salida | Should Match ([regex]::Escape("ARGS --defaults-extra-file=C:\d\cliente.cnf|--batch"))
        $r.Salida | Should Match ([regex]::Escape("ENTRADA SELECT 'clave';"))
    }

    It "pdo_mysql y mysqli en el php.ini de cada PHP del kit que no las tenga, una vez" {
        $PhpRoot = Join-Path $RaizTmp 'maria-php'
        $p = Join-Path $PhpRoot 'php-8.4'; New-Item -ItemType Directory -Path (Join-Path $p 'ext') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $p 'php.exe'), 'x')
        [IO.File]::WriteAllText((Join-Path $p 'php.ini'), "extension=openssl`r`n;extension=pdo_mysql`r`n")
        foreach ($d in 'pdo_mysql', 'mysqli', 'pdo_sqlite') { [IO.File]::WriteAllText((Join-Path $p "ext\php_$d.dll"), 'x') }
        @(Enable-PhpPdoMysql) -join ',' | Should Be 'php-8.4'
        $ini = [IO.File]::ReadAllText((Join-Path $p 'php.ini'))
        "$($ini -match '(?m)^extension=pdo_mysql')|$($ini -match '(?m)^extension=mysqli')|$($ini -match 'sqlite')" | Should Be 'True|True|False'
        @(Enable-PhpPdoMysql).Count | Should Be 0
    }

    It "los datos, fuera de la carpeta de trabajo (puede estar en OneDrive), y el Doctor no los vacia nunca" {
        $MariaDbDatos.StartsWith($env:LOCALAPPDATA) | Should Be $true
        $MariaDbDatos.StartsWith($WorkspaceRoot) | Should Be $false
        @($KitDatosLocales | Where-Object { $_.Nombre -eq 'mariadb-datos' -and -not $_.Regenerable }).Count | Should Be 1
    }
}

# Como en las demas pruebas: la carpeta temporal se va al terminar. Sin esto se
# quedaba en %TEMP% una por ejecucion (250 en ocho meses, con las mutaciones).
Remove-Item -LiteralPath $RaizTmp -Recurse -Force -ErrorAction SilentlyContinue
