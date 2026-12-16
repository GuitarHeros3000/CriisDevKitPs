#Requires -Version 5.1
<#
    Doctor: la red: que se llega a cada fuente, el proxy, la CA de la empresa (y
    cuando caduca), la prueba de punta a punta y la cache de descargas.

    Parte de lib\Doctor.ps1, que es quien la carga (ver alli el orden).
#>

function Get-CorpNetTargets {
    <#
        Los dominios de los que depende el kit, con para que sirve cada uno. Es
        lo que prueba el diagnostico de red de la empresa: si se llega a cada uno
        (y si no, por que). Adoptium y GitHub van aparte porque los binarios de
        Java salen de GitHub, y en un cortafuegos corporativo son permisos
        distintos. Cada URL es un recurso pequeno que de verdad usa el kit.
    #>
    return @(
        [PSCustomObject]@{ Name = 'dl.google.com';         Grupo = 'Android';          Url = 'https://dl.google.com/android/repository/repository2-3.xml' }
        [PSCustomObject]@{ Name = 'services.gradle.org';   Grupo = 'Gradle';           Url = 'https://services.gradle.org/versions/current' }
        [PSCustomObject]@{ Name = 'repo.maven.apache.org'; Grupo = 'Maven';            Url = 'https://repo.maven.apache.org/maven2/' }
        [PSCustomObject]@{ Name = 'nodejs.org';            Grupo = 'Node';             Url = 'https://nodejs.org/dist/index.json' }
        [PSCustomObject]@{ Name = 'registry.npmjs.org';    Grupo = 'npm / Angular';    Url = 'https://registry.npmjs.org/@angular%2fcli' }
        [PSCustomObject]@{ Name = 'pypi.org';              Grupo = 'Python (pip)';     Url = 'https://pypi.org/simple/' }
        [PSCustomObject]@{ Name = 'api.adoptium.net';      Grupo = 'Java';             Url = 'https://api.adoptium.net/v3/info/available_releases' }
        [PSCustomObject]@{ Name = 'github.com';            Grupo = 'JDK, Python, kit'; Url = 'https://github.com/astral-sh/python-build-standalone' }
        [PSCustomObject]@{ Name = 'windows.php.net';       Grupo = 'PHP';              Url = 'https://windows.php.net/downloads/releases/releases.json' }
        [PSCustomObject]@{ Name = 'getcomposer.org';       Grupo = 'PHP (Composer)';   Url = 'https://getcomposer.org/versions' }
        # Las extensiones que no vienen con PHP (95): que versiones hay, y sus builds para Windows.
        [PSCustomObject]@{ Name = 'pecl.php.net';          Grupo = 'PHP (extensiones)'; Url = 'https://pecl.php.net/rest/r/phalcon/allreleases.xml' }
        [PSCustomObject]@{ Name = 'downloads.php.net';     Grupo = 'PHP (extensiones)'; Url = 'https://downloads.php.net/~windows/pecl/releases/phalcon/' }
    )
}

function Test-Network {
    Write-Section "Red"

    # Las reglas de espejo se anuncian SIEMPRE, incluso con -SkipNetwork: no son
    # una prueba de red sino configuracion, y de donde descarga el kit no puede
    # quedar invisible en un informe. Ademas cambian como se lee todo lo demas
    # de esta seccion.
    $reglas = @(Get-SourceRules)
    if ($reglas.Count -gt 0) {
        Write-Check "Fuentes" "$($reglas.Count) regla(s) de espejo activas" 'warn'
        foreach ($r in $reglas) { Write-Detail "$($r.De)  ->  $($r.A)" }
        Write-Detail "Definidas en $SourcesFile"
        Write-Detail "El checksum tambien viene del espejo: se confia en el como en el proxy."
    }
    else {
        Write-Check "Fuentes" "oficiales (sin sources.json)" 'ok'
    }

    if ($SkipNetwork) {
        Write-Check "Pruebas de red" "omitidas (-SkipNetwork)" 'info'
        return
    }

    $proxy = Resolve-DownloadProxy -Uri ([Uri]"https://nodejs.org")
    if ($proxy) {
        Write-Check "Proxy" (Format-ProxyForDisplay $proxy) 'info'
        $fromEnv = $env:HTTPS_PROXY, $env:HTTP_PROXY, $env:ALL_PROXY | Where-Object { $_ }
        Write-Detail $(if ($fromEnv) { "origen: variable de entorno" } else { "origen: configuracion del sistema" })
    }
    else {
        Write-Check "Proxy" "ninguno (salida directa)" 'info'
    }

    Write-Check "TLS negociable" "$([Net.ServicePointManager]::SecurityProtocol)" 'ok'

    # Todos los dominios de los que depende el kit, con para que sirve cada uno
    # (Get-CorpNetTargets): asi el diagnostico de la red de la empresa cubre lo
    # de Android (dl.google.com), Gradle, Maven, PHP... y no solo unos pocos.
    $peticiones = @()
    foreach ($t in (Get-CorpNetTargets)) {
        # Se comprueba la URL por la que el kit saldria de verdad. Con un espejo
        # configurado, decir que nodejs.org es alcanzable no significaria nada:
        # el kit no va a ir ahi.
        $url = Resolve-KitUrl -Uri $t.Url -Quiet

        $params = @{
            Uri             = $url
            UseBasicParsing = $true
            TimeoutSec      = 25
            Method          = 'Head'
        }
        # Add-ProxyToRequest y no las dos lineas de siempre: si el proxy lleva
        # usuario y clave en la URL hay que enviarlos aparte. Poniendo la URL
        # entera en -Proxy se descartan, el proxy responde 407 a todo, y este
        # diagnostico acusaba al cortafuegos de bloquear todos los dominios.
        Add-ProxyToRequest -Params $params -Uri ([Uri]$url)
        $peticiones += [PSCustomObject]@{ Name = "$($t.Name) ($($t.Grupo))"; Params = $params }
    }

    # A la vez; los resultados se cuentan en el orden de siempre.
    foreach ($r in (Invoke-ParallelProbes -Peticiones $peticiones)) {
        if ($r.Ok) {
            Write-Check $r.Name "alcanzable ($($r.Ms) ms)" 'ok'
        }
        else {
            Write-Check $r.Name "NO alcanzable" 'fail'
            $hint = if ($r.Error) { Get-DownloadErrorHint -ErrorRecord $r.Error } else { $null }
            if ($hint) { Write-Detail $hint }
            elseif ($r.Error) { Write-Detail (Get-WebErrorText -ErrorRecord $r.Error) }
        }
    }
}

function Get-NetworkProbeResult {
    <#
        Interpreta como le fue a una herramienta al intentar bajar algo: lee su
        codigo de salida y lo que escribio, y lo traduce a un estado con una
        pista en lenguaje claro. Puro: no toca la red, para poder probarlo.

        Estados: ok | certificado (la red re-firma el HTTPS y la herramienta no
        conoce la CA) | proxy (pide usuario y clave) | bloqueado (no se llego) |
        error (otra cosa). El certificado se mira antes que el resto: es el fallo
        tipico de la red del trabajo y el mas accionable.
    #>
    param([int]$Codigo, [AllowEmptyString()][string]$Salida)
    $t = "$Salida"
    if ($Codigo -eq 0) { return [PSCustomObject]@{ Estado = 'ok'; Pista = $null } }
    if ($t -match '(?i)PKIX|unable to get local issuer|certificate verify failed|self.signed certificate|SSL certificate problem|trust anchor|SunCertPathBuilder|unable to find valid certification|SEC_E_UNTRUSTED|schannel') {
        return [PSCustomObject]@{ Estado = 'certificado'; Pista = 'La red abre el HTTPS con el certificado de la empresa y esta herramienta no lo conoce. Ponle la CA de la empresa (opcion 24 / Use-CorpCert, o el Diagnostico y reparar) y reintenta.' }
    }
    if ($t -match '(?i)\b407\b|proxy authentication|proxyauthenticationrequired|authenticationrequired') {
        return [PSCustomObject]@{ Estado = 'proxy'; Pista = 'El proxy pide usuario y clave. Ponlos antes de reintentar:  set HTTPS_PROXY=http://usuario:clave@proxy:puerto' }
    }
    if ($t -match '(?i)could not resolve|couldn.t resolve|getaddrinfo|could not connect|connection timed out|timed out|connection refused|network is unreachable|no such host|actively refused|unknownhost') {
        return [PSCustomObject]@{ Estado = 'bloqueado'; Pista = 'No se llego al servidor: puede que el cortafuegos no deje salir a ese dominio.' }
    }
    return [PSCustomObject]@{ Estado = 'error'; Pista = $null }
}

function Show-NetworkProbe {
    <# Pinta el resultado de una prueba de descarga real (Get-NetworkProbeResult). #>
    param([string]$Nombre, [int]$Codigo, [AllowEmptyString()][string]$Salida)
    $res = Get-NetworkProbeResult -Codigo $Codigo -Salida $Salida
    if ($res.Estado -eq 'ok') { Write-Check $Nombre "baja (descarga real)" 'ok'; return }
    $texto = switch ($res.Estado) {
        'certificado' { 'no se fia del certificado de la red' }
        'proxy'       { 'el proxy pide usuario y clave' }
        'bloqueado'   { 'no se llego al servidor' }
        default       { 'fallo' }
    }
    Write-Check $Nombre $texto 'fail'
    if ($res.Pista) { Write-Detail $res.Pista }
}

function Test-CorpNetEndToEnd {
    <#
        Prueba la red "de verdad": en vez de solo mirar si se llega a los
        dominios (eso ya lo hace Test-Network, por la pila de Windows), baja algo
        pequeno POR LA VIA DE CADA HERRAMIENTA, que es lo que de verdad importa
        porque cada una confia en su propio almacen de certificados:

          git            -> git ls-remote        (la CA de git)
          pip (Python)   -> una peticion de Python (su CA)
          Maven / Gradle -> una peticion con el JDK (su cacerts)

        Es mas lenta, asi que solo corre con Doctor-Env -Red. Lo que no este
        instalado se salta.
    #>
    Write-Section "Red de la empresa (a fondo)"
    $algo = $false

    $git = @(Get-ChildItem (Get-RuntimeRoot git) -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'cmd\git.exe') } |
        Sort-Object Name -Descending | Select-Object -First 1)
    if ($git.Count) {
        $algo = $true
        $r = Invoke-NativeCommand -FilePath (Join-Path $git[0].FullName 'cmd\git.exe') -Arguments @('ls-remote', 'https://github.com/git/git', 'HEAD') -Quiet
        Show-NetworkProbe -Nombre 'git (github.com)' -Codigo $r.ExitCode -Salida ([string]$r.Output)
    }

    $py = @(Get-ChildItem (Get-RuntimeRoot python) -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'python.exe') } |
        Sort-Object Name -Descending | Select-Object -First 1)
    if ($py.Count) {
        $algo = $true
        $code = "import urllib.request as u; u.urlopen('https://pypi.org/simple/pip/', timeout=20).read(64); print('OK')"
        $r = Invoke-NativeCommand -FilePath (Join-Path $py[0].FullName 'python.exe') -Arguments @('-c', $code) -Quiet
        Show-NetworkProbe -Nombre 'pip / Python (pypi.org)' -Codigo $r.ExitCode -Salida ([string]$r.Output)
    }

    $jdk = if (Get-Command Get-KitJdkForAndroid -ErrorAction SilentlyContinue) { Get-KitJdkForAndroid } else { $null }
    if ($jdk -and (Test-Path -LiteralPath (Join-Path $jdk 'bin\java.exe'))) {
        $algo = $true
        # Java 11+ ejecuta un .java suelto sin compilar; los JDK del kit para
        # esto son 17/21. El nombre de la clase va fijo (sin guiones).
        $probe = Join-Path ([IO.Path]::GetTempPath()) ("kitnetprobe-" + [Guid]::NewGuid().ToString('N').Substring(0, 8) + ".java")
        $src = @(
            'import java.net.*;',
            'public class KitNetProbe {',
            '  public static void main(String[] a) throws Exception {',
            '    HttpURLConnection c=(HttpURLConnection)new URL(a[0]).openConnection();',
            '    c.setConnectTimeout(20000); c.setReadTimeout(20000);',
            '    c.getInputStream().read();',
            '    System.out.println("OK "+c.getResponseCode());',
            '  }',
            '}'
        ) -join "`r`n"
        [IO.File]::WriteAllText($probe, $src, (New-Object System.Text.UTF8Encoding($false)))
        try {
            foreach ($h in @('https://services.gradle.org/versions/current', 'https://repo.maven.apache.org/maven2/')) {
                $r = Invoke-NativeCommand -FilePath (Join-Path $jdk 'bin\java.exe') -Arguments @($probe, $h) -Quiet
                $etq = if ($h -match 'gradle') { 'Gradle (JDK, services.gradle.org)' } else { 'Maven (JDK, repo.maven.apache.org)' }
                Show-NetworkProbe -Nombre $etq -Codigo $r.ExitCode -Salida ([string]$r.Output)
            }
        }
        finally { Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue }
    }

    if (-not $algo) {
        Write-Check "Herramientas" "ninguna instalada (git, Python o un JDK)" 'info'
        Write-Detail "Instala alguna y repite para probar su descarga de verdad."
    }
}

function Test-DownloadCacheDeep {
    <#
        Repasa la cache de descargas a fondo: recalcula el hash de CADA archivo y
        avisa de los que ya no cuadran (corruptos, o a medias). Es lento -lee cada
        byte-, por eso solo corre con Doctor-Env -Cache. Los corruptos no sirven
        (se recalcularian igual al usarlos) y se pueden quitar con -Fix.
    #>
    Write-Section "Cache de descargas (a fondo)"
    $r = Get-DownloadCacheReport
    if ($r.Archivos -eq 0) { Write-Check "Cache" "vacia" 'ok'; return }

    Write-Check "Cache" ("{0} archivo(s), {1:N0} MB" -f $r.Archivos, ($r.Bytes / 1MB)) 'info'
    Write-Detail "En $($r.Carpeta). Se puede borrar entera sin romper nada: solo se volveria a descargar."

    if ($r.Corruptos.Count -eq 0) {
        Write-Check "Integridad" "todo cuadra con su hash" 'ok'
    }
    else {
        Write-Check "Integridad" "$($r.Corruptos.Count) archivo(s) que ya no cuadran con su hash" 'warn'
        Write-Detail "No sirven (se recalcularian igual al usarlos); se pueden quitar para ganar espacio."
        Add-Fix -Description "quitar $($r.Corruptos.Count) archivo(s) corrupto(s) de la cache de descargas" `
                -Arguments @{ Rutas = $r.Corruptos } `
                -Action { param($Rutas) Remove-CacheEntries -Rutas $Rutas | Out-Null }
    }
}

function Get-CertExpiryStatus {
    <#
        El estado de vigencia de un certificado por su fecha de caducidad
        (-NotAfter): 'caducado' si ya paso, 'pronto' si le quedan -DiasAviso dias
        o menos, 'ok' si no. Devuelve tambien Dias (los que faltan; negativo si
        ya caduco). Puro: la fecha de "ahora" se pasa, para poder probarlo.
    #>
    param(
        [Parameter(Mandatory=$true)][datetime]$NotAfter,
        [datetime]$Ahora = (Get-Date),
        [int]$DiasAviso = 30
    )
    $dias = [int][math]::Floor(($NotAfter - $Ahora).TotalDays)
    $estado = if ($dias -lt 0) { 'caducado' } elseif ($dias -le $DiasAviso) { 'pronto' } else { 'ok' }
    return [PSCustomObject]@{ Estado = $estado; Dias = $dias }
}

function Get-CorpCaExpiry {
    <# La fecha de caducidad (NotAfter) de la CA de la empresa guardada, o $null
       si no se puede leer. #>
    param([string]$Ruta = $CorpCaFile)
    if (-not (Test-Path -LiteralPath $Ruta)) { return $null }
    try {
        $c = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2
        $c.Import([IO.File]::ReadAllBytes($Ruta))
        return $c.NotAfter
    }
    catch { return $null }
}

function Test-CorpNet {
    <#
        Si las herramientas del kit estan preparadas para una red que inspecciona
        el HTTPS.

        Solo se dice algo cuando hay una CA guardada: sin ella no se sabe si esta
        red intercepta nada, y avisar de que "falta" un certificado que quiza no
        haga falta seria ruido en la mayoria de los equipos.
    #>
    if (-not (Test-Path -LiteralPath $CorpCaFile)) { return }

    $filas = @(Get-CorpNetStatus)
    if ($filas.Count -eq 0) { return }

    Write-Section "Red corporativa (CA y proxy)"

    $faltan = @($filas | Where-Object { -not $_.Ok })

    foreach ($f in $filas) {
        if ($f.Ok) {
            Write-Check $f.Nombre "$($f.Que) en $($f.Donde)" 'ok'
        }
        else {
            Write-Check $f.Nombre "sin $($f.Que) ($($f.Donde))" 'warn'
        }
    }

    # Si la CA de la empresa caduca, el HTTPS por el proxy deja de funcionar de
    # golpe y el error no menciona nada de esto: mejor avisar antes.
    $notAfter = Get-CorpCaExpiry -Ruta $CorpCaFile
    if ($notAfter) {
        $vig = Get-CertExpiryStatus -NotAfter $notAfter
        $fecha = $notAfter.ToString('yyyy-MM-dd')
        switch ($vig.Estado) {
            'caducado' {
                Write-Check "Vigencia de la CA" "CADUCADA hace $([math]::Abs($vig.Dias)) dia(s) (el $fecha)" 'fail'
                Write-Detail "El HTTPS por el proxy fallara. Pide a IT la CA nueva y ponla (opcion 24 / Use-CorpCert, o el Diagnostico y reparar)."
            }
            'pronto' {
                Write-Check "Vigencia de la CA" "caduca en $($vig.Dias) dia(s) (el $fecha)" 'warn'
                Write-Detail "Antes de que caduque, pide a IT la CA nueva y ponla, para no quedarte sin HTTPS de repente."
            }
            default {
                Write-Check "Vigencia de la CA" "vale hasta el $fecha" 'ok'
            }
        }
    }

    if ($faltan.Count -gt 0) {
        # Cada herramienta falla distinto y ninguno de esos errores menciona el
        # proxy ni la empresa, que es lo que hace esto dificil de relacionar.
        Write-Detail "Java y Maven: 'PKIX path building failed'. Node: SELF_SIGNED_CERT_IN_CHAIN."
        Write-Detail "pip: SSLCertVerificationError. Git: 'SSL certificate problem'."
        Add-Fix -Description "poner la CA y el proxy en $($faltan.Count) herramienta(s) del kit" `
                -Action {
                    Sync-CorpNet | Out-Null
                    Update-GeneratedShells | Out-Null
                }
    }
}
