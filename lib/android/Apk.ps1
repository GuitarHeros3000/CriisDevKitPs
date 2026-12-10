#Requires -Version 5.1
<#
    Android: leer una APK (aapt) y firmarla.

    Parte de lib\Android.ps1, que es quien la carga (ver alli el orden).
#>

function ConvertFrom-AaptBadging {
    <#
        Del "aapt2 dump badging" de un APK: su paquete, la actividad con la que
        arranca, el minSdk (la version minima de Android que lo admite, para
        elegir un telefono que lo pueda instalar) y, para inspeccionarla sin
        instalarla, su version, el targetSdk, el nombre visible, los permisos y
        las arquitecturas de codigo nativo que trae.
    #>
    param([AllowEmptyString()][string]$Texto)
    $p  = [regex]::Match($Texto, "(?m)^package: name='([^']+)'")
    $a  = [regex]::Match($Texto, "(?m)^launchable-activity: name='([^']+)'")
    $s  = [regex]::Match($Texto, "(?m)^sdkVersion:'(\d+)'")
    $ts = [regex]::Match($Texto, "(?m)^targetSdkVersion:'(\d+)'")
    $vc = [regex]::Match($Texto, "(?m)^package:[^\r\n]*\bversionCode='(\d+)'")
    $vn = [regex]::Match($Texto, "(?m)^package:[^\r\n]*\bversionName='([^']*)'")
    $lb = [regex]::Match($Texto, "(?m)^application-label:'([^']*)'")
    $perms = @([regex]::Matches($Texto, "(?m)^uses-permission: name='([^']+)'") | ForEach-Object { $_.Groups[1].Value })
    $nc = [regex]::Match($Texto, "(?m)^native-code: (.+)$")
    $abis = if ($nc.Success) { @([regex]::Matches($nc.Groups[1].Value, "'([^']+)'") | ForEach-Object { $_.Groups[1].Value }) } else { @() }
    return [PSCustomObject]@{
        Paquete     = if ($p.Success) { $p.Groups[1].Value } else { $null }
        Actividad   = if ($a.Success) { $a.Groups[1].Value } else { $null }
        MinSdk      = if ($s.Success) { [int]$s.Groups[1].Value } else { $null }
        TargetSdk   = if ($ts.Success) { [int]$ts.Groups[1].Value } else { $null }
        VersionCode = if ($vc.Success) { $vc.Groups[1].Value } else { $null }
        VersionName = if ($vn.Success) { $vn.Groups[1].Value } else { $null }
        Etiqueta    = if ($lb.Success) { $lb.Groups[1].Value } else { $null }
        Permisos    = @($perms)
        Abis        = @($abis)
    }
}

function Get-AndroidApkInfo {
    <#
        El paquete de un APK, con las build-tools instaladas, o $null. Se prueba
        aapt2 y despues aapt: el aapt2 de las 28.0.3 (las de AGP 3.x) no tiene
        "dump badging", y con solo esas instaladas la app se instalaba pero no
        se abria.

        Lo que dice aapt se guarda por el SHA-256 de la APK en -Cache: una APK
        identica se lee de ahi sin lanzar aapt (uno o dos procesos, que en un
        equipo con antivirus de empresa se notan; el hash de 30 MB son ~60 ms).
        Se guarda el texto de aapt tal cual, no lo ya leido: si
        ConvertFrom-AaptBadging aprende algo nuevo, vale tambien para lo guardado.
        -Hash evita calcularlo otra vez a quien ya lo tiene (Start-AndroidEmulator).
        Solo se guarda lo que se pudo leer: un fallo (sin build-tools...) se
        reintenta la proxima vez.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Apk,
        [Parameter(Mandatory=$true)][string]$Sdk,
        [string]$Hash,
        [string]$Cache = $AndroidApkBadgingCache,
        [int]$Max = $AndroidApkBadgingMax
    )
    # Solo un SHA-256 de verdad se usa como nombre de archivo.
    if ($Hash -notmatch '^[0-9A-Fa-f]{64}$') {
        $Hash = ''
        try { $Hash = (Get-FileHash -LiteralPath $Apk -Algorithm SHA256).Hash } catch { }
    }
    $guardado = if ($Hash -and $Cache) { Join-Path $Cache ($Hash.ToLowerInvariant() + '.txt') } else { $null }
    if ($guardado -and (Test-Path -LiteralPath $guardado)) {
        try {
            $info = ConvertFrom-AaptBadging -Texto ([IO.File]::ReadAllText($guardado))
            if ($info.Paquete) {
                # Usada ahora: es de las que se conservan al recortar.
                (Get-Item -LiteralPath $guardado).LastWriteTimeUtc = [datetime]::UtcNow
                return $info
            }
        }
        catch { }
    }

    $herramientas = @(Get-ChildItem -LiteralPath (Join-Path $Sdk 'build-tools') -Directory -ErrorAction SilentlyContinue |
        Sort-Object { try { [version]$_.Name } catch { [version]'0.0' } } -Descending |
        ForEach-Object { Join-Path $_.FullName 'aapt2.exe'; Join-Path $_.FullName 'aapt.exe' } | Where-Object { Test-Path -LiteralPath $_ })
    foreach ($h in $herramientas) {
        $r = Invoke-NativeCommand -FilePath $h -Arguments @('dump', 'badging', $Apk) -Quiet
        if ($r.ExitCode -ne 0) { continue }
        $info = ConvertFrom-AaptBadging -Texto $r.Output
        if ($info.Paquete) {
            if ($guardado) { Save-AndroidApkBadging -Archivo $guardado -Texto $r.Output -Max $Max }
            return $info
        }
    }
    return $null
}

function Save-AndroidApkBadging {
    <#
        Guarda lo que dijo aapt de una APK (ver Get-AndroidApkInfo) y deja solo las
        -Max usadas mas recientemente. Primero a un temporal y luego se renombra:
        otro comando del kit leyendo a la vez nunca ve un archivo a medias. Todo
        es por ir mas rapido: si algo falla, se calla y la proxima vez se lanza aapt.
    #>
    param([Parameter(Mandatory=$true)][string]$Archivo, [Parameter(Mandatory=$true)][string]$Texto, [int]$Max = $AndroidApkBadgingMax)
    try {
        $dir = Split-Path -Parent $Archivo
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $tmp = "$Archivo.$PID.tmp"
        [IO.File]::WriteAllText($tmp, $Texto, (New-Object System.Text.UTF8Encoding($false)))
        # Si ya estaba (uno roto que no se pudo leer), se sustituye: si no, esa APK
        # lanzaria aapt para siempre.
        # [NullString]: un $null a secas PowerShell lo pasa como '' y Replace falla.
        if (Test-Path -LiteralPath $Archivo) { [IO.File]::Replace($tmp, $Archivo, [NullString]::Value) }
        else { [IO.File]::Move($tmp, $Archivo) }
        $todas = @(Get-ChildItem -LiteralPath $dir -Filter '*.txt' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending)
        if ($Max -gt 0 -and $todas.Count -gt $Max) {
            $todas | Select-Object -Skip $Max | Remove-Item -Force -ErrorAction SilentlyContinue
        }
    }
    catch { Remove-Item -LiteralPath "$Archivo.$PID.tmp" -Force -ErrorAction SilentlyContinue }
}

function Get-ApkSignerInfo {
    <#
        Los firmantes de una APK a partir de la salida de
        "apksigner verify --print-certs": por cada "Signer #N", su DN (el sujeto
        del certificado) y las huellas SHA-256 y SHA-1 (las que piden Google Play
        y Firebase). apksigner las imprime en hex sin separadores. Lista vacia si
        la APK no esta firmada (no hay lineas "Signer #N certificate ...").
    #>
    param([AllowEmptyString()][string]$Salida)
    $porNum = [ordered]@{}
    foreach ($l in @("$Salida" -split "`r?`n")) {
        $m = [regex]::Match($l, '(?i)^Signer #(\d+) certificate (DN|SHA-256 digest|SHA-1 digest):\s*(.+?)\s*$')
        if (-not $m.Success) { continue }
        $n = $m.Groups[1].Value
        if (-not $porNum.Contains($n)) { $porNum[$n] = [ordered]@{ Numero = [int]$n; Dn = $null; Sha256 = $null; Sha1 = $null } }
        switch ($m.Groups[2].Value.ToUpperInvariant()) {
            'DN'             { $porNum[$n].Dn = $m.Groups[3].Value }
            'SHA-256 DIGEST' { $porNum[$n].Sha256 = $m.Groups[3].Value.ToLowerInvariant() }
            'SHA-1 DIGEST'   { $porNum[$n].Sha1 = $m.Groups[3].Value.ToLowerInvariant() }
        }
    }
    return @($porNum.Values | ForEach-Object { [PSCustomObject]$_ })
}

function Get-AndroidBuildToolExe {
    <#
        La ruta de una herramienta de las build-tools (apksigner.bat, zipalign.exe,
        lib\apksigner.jar...) de la version instalada MAS RECIENTE que la tenga, o
        $null. -Nombre puede llevar subcarpeta (lib\apksigner.jar).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$Sdk,
        [Parameter(Mandatory=$true)][string]$Nombre
    )
    return @(Get-ChildItem -LiteralPath (Join-Path $Sdk 'build-tools') -Directory -ErrorAction SilentlyContinue |
        Sort-Object { try { [version]$_.Name } catch { [version]'0.0' } } -Descending |
        ForEach-Object { Join-Path $_.FullName $Nombre } | Where-Object { Test-Path -LiteralPath $_ })[0]
}

function Get-AndroidSignedApkPath {
    <#
        La ruta de la APK firmada a partir de la sin firmar, en la misma carpeta:
        cambia el sufijo -unsigned por -signed (app-release-unsigned.apk ->
        app-release-signed.apk), y si no lo lleva, anade -signed antes de .apk.
    #>
    param([Parameter(Mandatory=$true)][string]$Apk)
    $dir  = Split-Path -Parent $Apk
    $base = [IO.Path]::GetFileNameWithoutExtension($Apk)
    $ext  = [IO.Path]::GetExtension($Apk)
    if ($base -match '(?i)-unsigned$') { $base = $base -replace '(?i)-unsigned$', '-signed' }
    else { $base = "$base-signed" }
    $nombre = $base + $ext
    if ($dir) { return (Join-Path $dir $nombre) }
    return $nombre
}
