#Requires -Version 5.1
<#
    PHP: lo que pide el composer.json (version de PHP, extensiones), el proxy
    para Composer y lo desactualizado.

    Parte de lib\Php.ps1, que es quien la carga (ver alli el orden).
#>

function Get-ComposerPhpConstraint {
    <#
        La restriccion de version de PHP del composer.json: la clave "php" de
        require (o, si no, de require-dev), o $null si no la declara. Ej:
        ">=8.2", "^8.1", "~8.3.0", "8.*", "^8.1 || ^8.2".
    #>
    param([AllowEmptyString()][string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json)) { return $null }
    $o = ConvertFrom-PhpJson -Texto $Json -ComoObjeto; if ($null -eq $o) { return $null }
    foreach ($sec in @('require', 'require-dev')) {
        $r = $o.$sec
        if ($r -and $r.PSObject.Properties['php']) { return [string]$r.php }
    }
    return $null
}

function ConvertTo-PhpVersionParts {
    <# "8.4.3" / "8.4" / "v8" -> @(maj, min, pat) rellenando con 0; $null si no
       hay numeros que leer. #>
    param([AllowEmptyString()][string]$Version)
    $m = [regex]::Match("$Version", '(\d+)(?:\.(\d+))?(?:\.(\d+))?')
    if (-not $m.Success) { return $null }
    return @([int]$m.Groups[1].Value,
             [int]$(if ($m.Groups[2].Success) { $m.Groups[2].Value } else { 0 }),
             [int]$(if ($m.Groups[3].Success) { $m.Groups[3].Value } else { 0 }))
}

function Compare-PhpVersionParts {
    <# -1/0/1 comparando @(maj,min,pat) elemento a elemento. #>
    param([int[]]$A, [int[]]$B)
    for ($i = 0; $i -lt 3; $i++) {
        if ($A[$i] -lt $B[$i]) { return -1 }
        if ($A[$i] -gt $B[$i]) { return 1 }
    }
    return 0
}

function Test-PhpConstraintTerm {
    <#
        Si la version -V (como @(maj,min,pat)) cumple UN termino de una restriccion
        de Composer: 'si', 'no', o 'nose' si el termino no se reconoce (para no
        avisar en falso). Reconoce ^, ~, comodin (8.* / 8.1.*) y comparadores
        (>= > <= < = ==).
    #>
    param([int[]]$V, [string]$Term)
    $t = "$Term".Trim()
    if (-not $t) { return 'si' }

    function grupoNum { param($g) if ($g.Success) { [int]$g.Value } else { 0 } }
    function enRango { param([int[]]$lo, [int[]]$hi)
        $(if (((Compare-PhpVersionParts -A $V -B $lo) -ge 0) -and ((Compare-PhpVersionParts -A $V -B $hi) -lt 0)) { 'si' } else { 'no' }) }

    $m = [regex]::Match($t, '^\^(\d+)(?:\.(\d+))?(?:\.(\d+))?$')
    if ($m.Success) {
        $maj = [int]$m.Groups[1].Value
        $lo = @($maj, (grupoNum $m.Groups[2]), (grupoNum $m.Groups[3]))
        return (enRango -lo $lo -hi @(($maj + 1), 0, 0))
    }
    $m = [regex]::Match($t, '^~(\d+)\.(\d+)(?:\.(\d+))?$')
    if ($m.Success) {
        $maj = [int]$m.Groups[1].Value; $min = [int]$m.Groups[2].Value
        if ($m.Groups[3].Success) { $lo = @($maj, $min, [int]$m.Groups[3].Value); $hi = @($maj, ($min + 1), 0) }
        else { $lo = @($maj, $min, 0); $hi = @(($maj + 1), 0, 0) }
        return (enRango -lo $lo -hi $hi)
    }
    $m = [regex]::Match($t, '^(\d+)(?:\.(\d+))?\.\*$')
    if ($m.Success) {
        $maj = [int]$m.Groups[1].Value
        if ($m.Groups[2].Success) { $min = [int]$m.Groups[2].Value; $lo = @($maj, $min, 0); $hi = @($maj, ($min + 1), 0) }
        else { $lo = @($maj, 0, 0); $hi = @(($maj + 1), 0, 0) }
        return (enRango -lo $lo -hi $hi)
    }
    $m = [regex]::Match($t, '^(>=|<=|>|<|==|=)\s*(\d+)(?:\.(\d+))?(?:\.(\d+))?$')
    if ($m.Success) {
        $w = @([int]$m.Groups[2].Value, (grupoNum $m.Groups[3]), (grupoNum $m.Groups[4]))
        $c = Compare-PhpVersionParts -A $V -B $w
        $ok = switch ($m.Groups[1].Value) {
            '>=' { $c -ge 0 } '>' { $c -gt 0 } '<=' { $c -le 0 } '<' { $c -lt 0 } default { $c -eq 0 }
        }
        return $(if ($ok) { 'si' } else { 'no' })
    }
    return 'nose'
}

function Test-PhpVersionSatisface {
    <#
        Si -Version cumple la restriccion de Composer -Restriccion. Un espacio o una
        coma es Y (todos), "||" es O (cualquiera). Devuelve $true cuando la cumple O cuando
        no se puede evaluar con seguridad (para no avisar en falso); $false solo
        cuando con seguridad NO la cumple.

        Con -Estricto es al reves, para ELEGIR una version (la de PHPStan que se
        baja) y no para avisar: lo que no se reconoce (dev-main, 1.12.x-dev) no
        vale, y una version suelta (1.12.27) es exactamente esa, como en Composer.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Version,
        [Parameter(Mandatory=$true)][string]$Restriccion,
        [switch]$Estricto
    )
    $v = ConvertTo-PhpVersionParts -Version $Version
    if (-not $v) { return (-not $Estricto) }
    $grupos = @("$Restriccion" -split '\|\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if (-not $grupos.Count) { return (-not $Estricto) }

    $hayNose = $false
    foreach ($grp in $grupos) {
        # Composer acepta como Y tanto el espacio como la coma (">=8.1 <8.4" y
        # ">=8.1,<8.4" son lo mismo).
        $terminos = @($grp -split '[\s,]+' | Where-Object { $_ })
        $grupoNose = $false; $grupoFalla = $false
        foreach ($tm in $terminos) {
            if ($Estricto -and $tm -match '^v?\d+(\.\d+){0,2}$') { $tm = '=' + $tm.TrimStart('v') }
            $r = Test-PhpConstraintTerm -V $v -Term $tm
            if ($Estricto -and $r -eq 'nose') { $r = 'no' }
            if ($r -eq 'no') { $grupoFalla = $true; break }
            if ($r -eq 'nose') { $grupoNose = $true }
        }
        if (-not $grupoFalla -and -not $grupoNose) { return $true }   # un grupo que vale: cumple
        if ($grupoNose -and -not $grupoFalla) { $hayNose = $true }
    }
    if ($hayNose) { return $true }   # algo no se pudo leer: no avisar
    return $false
}

function Get-ComposerRequiredExtensions {
    <#
        Las extensiones de PHP que pide un composer.json: las claves de "require"
        y "require-dev" que empiezan por "ext-" (asi declara Composer que una
        dependencia necesita una extension), devueltas sin ese prefijo y en
        minusculas. Lo demas -el propio "php", los paquetes vendor/paquete, y
        "lib-*"- no son extensiones y se dejan fuera.

        Toma el texto del composer.json (no la ruta) para poder probarse sin
        tocar disco. Si no es JSON valido devuelve @() (quien llama avisa de que
        el composer.json no se pudo leer).
    #>
    param([AllowEmptyString()][string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json)) { return @() }
    $obj = ConvertFrom-PhpJson -Texto $Json -ComoObjeto; if ($null -eq $obj) { return $null }
    if (-not $obj) { return @() }

    $ext = @()
    foreach ($seccion in @('require', 'require-dev')) {
        $req = $obj.$seccion
        if (-not $req) { continue }
        foreach ($prop in $req.PSObject.Properties) {
            $m = [regex]::Match($prop.Name, '^(?i)ext-(.+)$')
            if ($m.Success) { $ext += $m.Groups[1].Value.ToLowerInvariant() }
        }
    }
    return @($ext | Select-Object -Unique)
}

function ConvertFrom-ComposerBloqueados {
    <#
        Los paquetes que Composer (2.9 o mas) no quiso instalar porque las
        versiones que pide el proyecto tienen avisos de seguridad, leidos de su
        salida (-Salida, el texto de un install o un update que fallo): Paquete y
        Versiones (las que dice, como las dice). Vacio si no fallo por eso.
    #>
    param([AllowEmptyString()][string]$Salida)
    # $vistos, como toda tabla de PowerShell, no distingue mayusculas (como Composer los nombres).
    $r = @(); $vistos = @{}
    foreach ($m in [regex]::Matches("$Salida", 'found ([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)\[([^\]]*)\] but these were not loaded, because they are affected by security advisories')) {
        if ($vistos.ContainsKey($m.Groups[1].Value)) { continue }
        $vistos[$m.Groups[1].Value] = $true
        $r += [PSCustomObject]@{ Paquete = $m.Groups[1].Value; Versiones = $m.Groups[2].Value }
    }
    return $r
}

function Get-ComposerBloqueados {
    <#
        Por que fallo un composer install en -Proyecto: lo repite de prueba
        (--dry-run: ni instala ni pregunta) con la salida capturada y devuelve lo
        que bloqueo por avisos de seguridad (ConvertFrom-ComposerBloqueados). El
        install de verdad no se captura: su salida sale como siempre, y si
        Composer pregunta algo (un usuario), se ve.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$PhpExe,
        [Parameter(Mandatory=$true)][string]$Phar,
        [Parameter(Mandatory=$true)][string]$Proyecto
    )
    $o = Invoke-NativeCommand -FilePath $PhpExe -Arguments @($Phar, 'install', '--dry-run', '--no-interaction', '--no-ansi', '--working-dir', $Proyecto) -Quiet
    return @(ConvertFrom-ComposerBloqueados -Salida $o.Output)
}

function Use-ComposerSinBloqueo {
    <#
        Que el Composer que se lance desde este proceso instale aunque las
        versiones tengan avisos de seguridad (o esten abandonadas, o recien
        publicadas): COMPOSER_NO_BLOCKING, la de ahora, y
        COMPOSER_NO_SECURITY_BLOCKING, la de 2.9, que las de despues aun leen. Un
        Composer anterior a 2.9 no bloquea nada y no las mira. Solo cuando lo
        decide quien instala (82: lo pregunta, o -PermitirVulnerables).
    #>
    $env:COMPOSER_NO_BLOCKING = '1'
    $env:COMPOSER_NO_SECURITY_BLOCKING = '1'
}

function Get-ComposerLockRequisitos {
    <#
        Lo que piden las DEPENDENCIAS de un proyecto, leido de su composer.lock
        (-Json, el texto): las extensiones (las claves "ext-*" del "require" de
        cada paquete, con el paquete que la pide) y la version de PHP que acepta
        cada uno. El composer.json solo dice lo del propio proyecto: lo que pide
        un paquete (mpdf: gd; phalcon/devtools: phalcon) se veia al fallar.
        Devuelve Extensiones (Nombre, Paquete y Restriccion: la version de la
        extension que acepta, como "ext-phalcon": "^4.0") y Php (Paquete,
        Restriccion); sin texto, las dos vacias; $null si no es JSON valido.
    #>
    param([AllowEmptyString()][string]$Json)
    $r = [PSCustomObject]@{ Extensiones = @(); Php = @() }
    if ([string]::IsNullOrWhiteSpace($Json)) { return $r }
    $obj = ConvertFrom-PhpJson -Texto $Json -ComoObjeto; if ($null -eq $obj) { return $null }
    if (-not $obj) { return $r }
    foreach ($p in @(@($obj.packages) + @($obj.'packages-dev') | Where-Object { $_ -and $_.require })) {
        foreach ($q in $p.require.PSObject.Properties) {
            $m = [regex]::Match($q.Name, '^(?i)ext-(.+)$')
            if ($m.Success) { $r.Extensiones += [PSCustomObject]@{ Nombre = $m.Groups[1].Value.ToLowerInvariant(); Paquete = "$($p.name)"; Restriccion = "$($q.Value)" } }
            elseif ($q.Name -eq 'php') { $r.Php += [PSCustomObject]@{ Paquete = "$($p.name)"; Restriccion = "$($q.Value)" } }
        }
    }
    return $r
}

function Get-ComposerProxyUrl {
    <#
        La URL de proxy para Composer (http://user:clave@host:puerto) a partir de
        la direccion ya resuelta, o cadena vacia si no hay proxy o no es valida.

        Si el proxy pide usuario y clave (Basic), se incrustan en la URL,
        percent-encoded para que una clave con @ o : no parta la direccion.
    #>
    param([AllowEmptyString()][string]$Proxy)
    if ([string]::IsNullOrWhiteSpace($Proxy)) { return '' }

    $cred = Split-ProxyCredential -Proxy $Proxy
    $dir  = if ($cred) { $cred.Direccion } else { $Proxy }
    try { $u = [Uri]$dir } catch { return '' }
    if (-not $u.Host) { return '' }

    $userinfo = ''
    if ($cred -and $cred.Credencial) {
        $usuario = [Uri]::EscapeDataString($cred.Credencial.UserName)
        $clave   = [Uri]::EscapeDataString($cred.Credencial.GetNetworkCredential().Password)
        $userinfo = "${usuario}:${clave}@"
    }
    return "$($u.Scheme)://$userinfo$($u.Host):$($u.Port)"
}

function Get-PhpProxyVariables {
    <#
        Las variables con las que PHP y Composer (curl, por debajo) salen por el
        proxy de la empresa. Es el UNICO sitio que las monta: las usan el shell de
        PHP (81, en Get-ComposerProxyLines), Composer (82, 83 y 87, en
        Get-ComposerEntorno) y la consola del framework (86).

          HTTP_PROXY y HTTPS_PROXY  la URL de Get-ComposerProxyUrl (las dos:
                                    curl mira las dos, y Composer avisa si falta
                                    la de HTTPS)
          NO_PROXY                  lo de esta maquina (localhost, 127.0.0.1, ::1)
                                    y DESPUES lo que el usuario ya tuviera
                                    (-NoProxyActual): sin lo primero, un servidor
                                    local mandaria al proxy sus llamadas; pisando
                                    lo segundo, lo de la intranet iria al proxy

        Vacio si no hay proxy (-Proxy, ya resuelto).
    #>
    param([AllowEmptyString()][string]$Proxy, [AllowEmptyString()][string]$NoProxyActual = $env:NO_PROXY)
    $v = [ordered]@{}
    $url = Get-ComposerProxyUrl -Proxy $Proxy
    if (-not $url) { return $v }
    $v['HTTP_PROXY'] = $url
    $v['HTTPS_PROXY'] = $url
    $locales = @('localhost', '127.0.0.1', '::1')
    $suyos = @("$NoProxyActual".Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $locales -notcontains $_ })
    $v['NO_PROXY'] = (@($locales) + $suyos) -join ','
    return $v
}

function Get-ComposerProxyLines {
    <#
        Las lineas 'set' que hacen que Composer salga por el proxy de la empresa,
        o nada si no hay proxy: las variables de Get-PhpProxyVariables.

        Composer NO guarda el proxy en su config.json: solo lo lee del entorno,
        de HTTP_PROXY y HTTPS_PROXY (es curl por debajo). Por eso va en el shell
        del kit, igual que la CA de Node en NODE_EXTRA_CA_CERTS: es la unica forma
        de darselo sin tocar el entorno del usuario, y desaparece al cerrar la
        consola. El mismo proxy se le pone al vuelo (en $env:) cuando se llama a
        Composer fuera del shell (Get-ComposerEntorno).

        Toma la direccion ya resuelta (-Proxy); vacia o invalida, no escribe nada.
    #>
    param([AllowEmptyString()][string]$Proxy)
    # Sin el NO_PROXY de ahora: el .bat suma el que haya CUANDO se abre (abajo).
    $v = Get-PhpProxyVariables -Proxy $Proxy -NoProxyActual ''
    if (-not $v.Count) { return @() }

    # La URL lleva las credenciales en %XX (una cuenta de dominio, DOMINIO\usuario,
    # sale como %5C; una clave con @, como %40). Dentro de un .bat, cmd lee %4, %5...
    # como argumentos del script y los borra: DOMINIO%5Cusuario llegaba al proxy como
    # DOMINIOCusuario (y un 407). ConvertTo-CmdLiteral duplica el % y lo deja literal.
    $lit = ConvertTo-CmdLiteral $v['HTTP_PROXY']
    $locales = ConvertTo-CmdLiteral $v['NO_PROXY']

    # NO_PROXY: lo de esta maquina mas lo que ya tenga el usuario al abrir el
    # shell. Dos lineas y no un if con parentesis: un ) en su NO_PROXY lo
    # romperia.
    return @(
        "set `"HTTP_PROXY=$lit`"",
        "set `"HTTPS_PROXY=$lit`"",
        "if defined NO_PROXY set `"NO_PROXY=$locales,%NO_PROXY%`"",
        "if not defined NO_PROXY set `"NO_PROXY=$locales`""
    )
}

function Get-ComposerCreatePackage {
    <#
        El paquete de Composer para empezar un proyecto nuevo de un framework
        conocido (composer create-project <paquete> <carpeta>), o $null si el
        framework no se reconoce.
    #>
    param([Parameter(Mandatory=$true)][string]$Framework)
    switch ("$Framework".Trim().ToLowerInvariant()) {
        'laravel' { return 'laravel/laravel' }
        'symfony' { return 'symfony/skeleton' }
        'slim'    { return 'slim/slim-skeleton' }
        default   { return $null }
    }
}

function ConvertFrom-ComposerJsonSalida {
    <#
        El objeto JSON de la salida de un "composer ... --format=json", o $null.
        La salida llega con la de errores mezclada (Invoke-NativeCommand), y un
        aviso de Composer delante o detras (Xdebug, una version nueva de
        Composer...) rompia el JSON. Se toma desde la primera linea que empieza
        por { hasta la ultima que acaba en }.
    #>
    param([AllowEmptyString()][string]$Texto)
    $l = @("$Texto" -split "`r?`n")
    $ini = -1
    for ($i = 0; $i -lt $l.Count; $i++) { if ($l[$i] -match '^\s*\{') { $ini = $i; break } }
    if ($ini -lt 0) { return $null }
    $fin = -1
    for ($i = $l.Count - 1; $i -ge $ini; $i--) { if ($l[$i] -match '\}\s*$') { $fin = $i; break } }
    if ($fin -lt 0) { return $null }
    return (ConvertFrom-PhpJson -Texto (@($l[$ini..$fin]) -join "`n") -ComoObjeto)
}

function Get-ComposerAudit {
    <#
        De la salida de "composer audit --format=json": Ok (se pudo leer: sin red
        o con el proxy cortando, no), Avisos (Paquete, Titulo, Cve, Afectadas,
        Enlace) y Abandonados (Paquete y su Sustituto, o $null). En el JSON,
        "advisories" es un objeto con una lista por paquete (sin ninguno, una
        lista vacia), y "abandoned", paquete -> sustituto o null.
    #>
    param([AllowEmptyString()][string]$Salida)
    $o = ConvertFrom-ComposerJsonSalida -Texto $Salida
    if (-not $o -or -not $o.PSObject.Properties['advisories']) { return [PSCustomObject]@{ Ok = $false; Avisos = @(); Abandonados = @() } }
    $avisos = @()
    if ($o.advisories -and $o.advisories -isnot [array]) {
        foreach ($p in $o.advisories.PSObject.Properties) {
            # Una lista por paquete (o un objeto con claves "0", "1"... segun la version).
            $lista = if ($p.Value -is [array]) { $p.Value } else { @($p.Value.PSObject.Properties | ForEach-Object { $_.Value }) }
            foreach ($a in $lista) {
                $avisos += [PSCustomObject]@{ Paquete = $p.Name; Titulo = [string]$a.title; Cve = [string]$a.cve; Afectadas = [string]$a.affectedVersions; Enlace = [string]$a.link }
            }
        }
    }
    $abandonados = @()
    if ($o.PSObject.Properties['abandoned'] -and $o.abandoned -and $o.abandoned -isnot [array]) {
        foreach ($p in $o.abandoned.PSObject.Properties) {
            $abandonados += [PSCustomObject]@{ Paquete = $p.Name; Sustituto = $(if ($p.Value) { [string]$p.Value } else { $null }) }
        }
    }
    return [PSCustomObject]@{ Ok = $true; Avisos = $avisos; Abandonados = $abandonados }
}

function Invoke-ComposerAudit {
    <#
        "composer audit" sobre el composer.lock del proyecto (--locked: no hace
        falta vendor\, vale recien clonado) y lo que dice, leido con
        Get-ComposerAudit. Va a la red (los avisos de seguridad de Packagist):
        quien llama pone antes el entorno de Composer (Get-ComposerEntorno).
    #>
    param([Parameter(Mandatory=$true)][string]$Php, [Parameter(Mandatory=$true)][string]$Phar, [Parameter(Mandatory=$true)][string]$Carpeta)
    $o = Invoke-NativeCommand -FilePath $Php -Arguments @($Phar, 'audit', '--locked', '--format=json', '--no-interaction', '--working-dir', $Carpeta) -Quiet
    $r = Get-ComposerAudit -Salida ([string]$o.Output)
    $r | Add-Member -NotePropertyName Salida -NotePropertyValue ([string]$o.Output)
    return $r
}

function Write-ComposerAudit {
    <#
        Lo que encontro composer audit, para la 83. Devuelve cuantos paquetes
        tienen una vulnerabilidad conocida: cuentan como problemas del
        proyecto. Los abandonados se dicen, pero no cuentan. Si no se pudo
        consultar, lo dice y no cuenta: sin red no es un problema del proyecto.
    #>
    param([Parameter(Mandatory=$true)]$Resultado)
    if (-not $Resultado.Ok) {
        $primera = @("$($Resultado.Salida)" -split "`r?`n" | Where-Object { $_.Trim() })[0]
        Write-Host "  No se pudo consultar (sin red, o el proxy no deja): $primera" -ForegroundColor Yellow
        return 0
    }
    $paquetes = @($Resultado.Avisos | ForEach-Object { $_.Paquete } | Sort-Object -Unique)
    if (-not $paquetes.Count) { Write-Host "  Ninguna vulnerabilidad conocida." -ForegroundColor Green }
    else {
        Write-Host ("  {0} paquete(s) con vulnerabilidades conocidas:" -f $paquetes.Count) -ForegroundColor Red
        foreach ($a in $Resultado.Avisos) {
            Write-Host ("    - {0}: {1}{2}" -f $a.Paquete, $a.Titulo, $(if ($a.Cve -and $a.Titulo -notmatch [regex]::Escape($a.Cve)) { " ($($a.Cve))" } else { '' })) -ForegroundColor White
            Write-Host ("      afecta a {0}   {1}" -f $a.Afectadas, $a.Enlace) -ForegroundColor Gray
        }
        Write-Host ("  Actualizalos:  composer update {0}" -f ($paquetes -join ' ')) -ForegroundColor Gray
    }
    foreach ($b in $Resultado.Abandonados) {
        Write-Host ("  Abandonado (ya no se mantiene): {0}{1}" -f $b.Paquete, $(if ($b.Sustituto) { "; el sustituto es $($b.Sustituto)" } else { '' })) -ForegroundColor Yellow
    }
    return $paquetes.Count
}

function Get-ComposerOutdated {
    <#
        De la salida JSON de "composer outdated --format=json", los paquetes con
        una version mas nueva: Nombre, Actual y Ultima. Lista vacia si no hay o si
        el JSON no se puede leer. (composer outdated ya deja fuera los que estan
        al dia; aqui solo se ordena lo que trae.)
    #>
    param([AllowEmptyString()][string]$Json)
    $o = ConvertFrom-ComposerJsonSalida -Texto $Json
    if (-not $o -or -not $o.PSObject.Properties['installed']) { return @() }
    return @($o.installed | Where-Object { $_ -and $_.name } | ForEach-Object {
        [PSCustomObject]@{ Nombre = [string]$_.name; Actual = [string]$_.version; Ultima = [string]$_.latest }
    })
}
