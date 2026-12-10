#Requires -Version 5.1
<#
    Pruebas de lib\KitUpdate.ps1: poner una version nueva del kit encima de la
    que hay, y poder volver atras.

    Nada de red ni del kit de verdad: se fabrican dos copias pequenas del kit
    (la "instalada" y la "nueva") en carpetas temporales.
#>

$KitRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $KitRoot "lib\Common.ps1")
. (Join-Path $KitRoot "lib\KitUpdate.ps1")

$RaizTmp = Join-Path ([IO.Path]::GetTempPath()) ("kitupdate-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $RaizTmp -Force | Out-Null

function New-Copia {
    param([hashtable]$Archivos)
    $d = Join-Path $RaizTmp ([Guid]::NewGuid().ToString('N').Substring(0, 8))
    foreach ($k in $Archivos.Keys) {
        $f = Join-Path $d $k
        New-Item -ItemType Directory -Path (Split-Path -Parent $f) -Force | Out-Null
        [IO.File]::WriteAllText($f, $Archivos[$k])
    }
    return $d
}

function New-Escenario {
    $instalado = New-Copia @{
        'README.md'                 = 'v1'
        'sources.json'              = 'MIO, del usuario'
        'entorno-20261101.zip'      = 'un bundle mio'
        'bin\kit\Doctor-Env.bat'    = 'bat v1'
        'scripts\kit\Doctor-Env.ps1' = 'doctor v1'
        'scripts\kit\Viejo.ps1'     = 'ya no existe en la nueva'
        'lib\Common.ps1'            = '$KitVersion = "1.0.0"'
    }
    $nuevo = New-Copia @{
        'README.md'                 = 'v2'
        'bin\kit\Doctor-Env.bat'    = 'bat v2'
        'scripts\kit\Doctor-Env.ps1' = 'doctor v2'
        'scripts\env\Nuevo.ps1'     = 'nuevo en la v2'
        'lib\Common.ps1'            = '$KitVersion = "2.0.0"'
    }
    return [PSCustomObject]@{ Instalado = $instalado; Nuevo = $nuevo; Respaldo = (Join-Path $RaizTmp ([Guid]::NewGuid().ToString('N').Substring(0, 8))) }
}

function Leer { param($Raiz, $Rel) $f = Join-Path $Raiz $Rel; if (Test-Path -LiteralPath $f) { [IO.File]::ReadAllText($f) } else { $null } }

Describe "Update-KitFiles" {

    It "pone lo nuevo y lo cambiado" {
        $e = New-Escenario
        Update-KitFiles -Nuevo $e.Nuevo -Destino $e.Instalado -Respaldo $e.Respaldo -VersionAnterior '1.0.0' | Out-Null
        Leer $e.Instalado 'scripts\kit\Doctor-Env.ps1' | Should Be 'doctor v2'
        Leer $e.Instalado 'scripts\env\Nuevo.ps1' | Should Be 'nuevo en la v2'
        Leer $e.Instalado 'README.md' | Should Be 'v2'
    }

    # Un script que cambio de carpeta dejaba una copia vieja que Resolve-KitScript
    # podia encontrar antes que la buena.
    It "en las carpetas del kit, borra lo que la version nueva ya no trae" {
        $e = New-Escenario
        $r = Update-KitFiles -Nuevo $e.Nuevo -Destino $e.Instalado -Respaldo $e.Respaldo
        Test-Path -LiteralPath (Join-Path $e.Instalado 'scripts\kit\Viejo.ps1') | Should Be $false
        $r.Borrados | Should Be 1
    }

    # Lo del usuario vive en la raiz: su sources.json y sus bundles.
    It "en la raiz no borra nada que no sea del kit" {
        $e = New-Escenario
        Update-KitFiles -Nuevo $e.Nuevo -Destino $e.Instalado -Respaldo $e.Respaldo | Out-Null
        Leer $e.Instalado 'sources.json' | Should Be 'MIO, del usuario'
        Leer $e.Instalado 'entorno-20261101.zip' | Should Be 'un bundle mio'
    }

    # cmd lee un .bat a trozos mientras lo ejecuta: el que esta en marcha no se
    # puede sobrescribir.
    It "un .bat que cambia no se escribe: queda pendiente" {
        $e = New-Escenario
        $r = Update-KitFiles -Nuevo $e.Nuevo -Destino $e.Instalado -Respaldo $e.Respaldo
        Leer $e.Instalado 'bin\kit\Doctor-Env.bat' | Should Be 'bat v1'
        @($r.BatsPendientes).Count | Should Be 1
        $r.BatsPendientes[0].Destino | Should Be (Join-Path $e.Instalado 'bin\kit\Doctor-Env.bat')
    }

    It "guarda lo que cambia y lo que borra, y la version de antes, ANTES de tocar" {
        $e = New-Escenario
        Update-KitFiles -Nuevo $e.Nuevo -Destino $e.Instalado -Respaldo $e.Respaldo -VersionAnterior '1.0.0' | Out-Null
        Leer $e.Respaldo 'scripts\kit\Doctor-Env.ps1' | Should Be 'doctor v1'
        Leer $e.Respaldo 'scripts\kit\Viejo.ps1' | Should Be 'ya no existe en la nueva'
        (Leer $e.Respaldo '.criisdevkit-version').Trim() | Should Be '1.0.0'
        (Leer $e.Respaldo '.criisdevkit-anadidos.txt').Trim() | Should Be 'scripts\env\Nuevo.ps1'
    }
}

Describe "Restore-KitBackup" {

    It "deja el kit como estaba antes de actualizar" {
        $e = New-Escenario
        $antes = @(Get-ChildItem -LiteralPath $e.Instalado -Recurse -File | ForEach-Object { $_.FullName.Substring($e.Instalado.Length + 1) + '=' + [IO.File]::ReadAllText($_.FullName) } | Sort-Object) -join ';'

        Update-KitFiles -Nuevo $e.Nuevo -Destino $e.Instalado -Respaldo $e.Respaldo | Out-Null
        $r = Restore-KitBackup -Respaldo $e.Respaldo -Destino $e.Instalado

        $despues = @(Get-ChildItem -LiteralPath $e.Instalado -Recurse -File | ForEach-Object { $_.FullName.Substring($e.Instalado.Length + 1) + '=' + [IO.File]::ReadAllText($_.FullName) } | Sort-Object) -join ';'
        $despues | Should Be $antes
        $r.Borrados | Should Be 1
    }

    It "no borra nada fuera del kit aunque la lista lo pida" {
        $e = New-Escenario
        Update-KitFiles -Nuevo $e.Nuevo -Destino $e.Instalado -Respaldo $e.Respaldo | Out-Null
        $fuera = Join-Path $RaizTmp 'fuera.txt'
        [IO.File]::WriteAllText($fuera, 'no tocar')
        Add-Content -LiteralPath (Join-Path $e.Respaldo '.criisdevkit-anadidos.txt') -Value '..\fuera.txt'
        Restore-KitBackup -Respaldo $e.Respaldo -Destino $e.Instalado | Out-Null
        Test-Path -LiteralPath $fuera | Should Be $true
    }
}

Describe "Lo que se espera de una release" {

    It "lee la version de una copia del kit" {
        $d = New-Copia @{ 'lib\Common.ps1' = "# x`r`n`$KitVersion = `"9.8.7`"`r`n" }
        Get-KitVersionFromFolder -Raiz $d | Should Be '9.8.7'
    }

    It "una carpeta sin las piezas clave no pasa por el kit" {
        $d = New-Copia @{ 'lib\Common.ps1' = 'x'; 'Menu.bat' = 'x' }
        Test-KitFolderLooksComplete -Raiz $d | Should Be $false
    }

    It "el propio repositorio si pasa" {
        Test-KitFolderLooksComplete -Raiz $KitRoot | Should Be $true
    }

    # El contrato entre los dos lados: si publicar.yml cambia el nombre del zip
    # y Update-Kit no, ninguna actualizacion encontraria nada.
    It "el flujo que publica pone el zip y su .sha256 con el nombre que busca Update-Kit" {
        $f = Get-KitReleaseFiles -Tag 'v2.3.0'
        $f.FileName | Should Be 'CriisDevKitPs-2.3.0.zip'
        $f.Zip | Should Match '/releases/download/v2\.3\.0/CriisDevKitPs-2\.3\.0\.zip$'
        $f.Sha256 | Should Be "$($f.Zip).sha256"

        $yml = Get-Content -LiteralPath (Join-Path $KitRoot '.github\workflows\publicar.yml') -Raw
        $yml | Should Match ([regex]::Escape('$zip = "CriisDevKitPs-$v.zip"'))
        $yml | Should Match ([regex]::Escape('"$env:ZIP.sha256"'))
        $yml | Should Match ([regex]::Escape('--prefix=CriisDevKitPs/'))
    }

    # Las notas de la release son lo que ensena Update-Kit antes de preguntar.
    # Sin las del repositorio, GitHub ponia solo un enlace a los cambios: en la
    # 2.10.0 nadie se habria enterado de que el menu cambiaba de numeros.
    It "la version del kit tiene sus notas, caben en lo que ensena Update-Kit, y el flujo las publica" {
        $notas = Join-Path $KitRoot "docs\novedades\$KitVersion.md"
        Test-Path -LiteralPath $notas | Should Be $true
        $lineas = @(Format-ReleaseNotes -Texto ([IO.File]::ReadAllText($notas)))
        $lineas.Count | Should BeGreaterThan 3
        $lineas[-1] | Should Not Match 'linea\(s\) mas'
        $yml = Get-Content -LiteralPath (Join-Path $KitRoot '.github\workflows\publicar.yml') -Raw
        $yml | Should Match ([regex]::Escape('$notas = "docs\novedades\$v.md"'))
        $yml | Should Match '--notes-file \$notas'
    }

    # Las copias del kit ya repartidas buscan la ultima en releases/latest, que
    # no ve los borradores. Una release que el flujo publicase les llegaria por
    # la opcion 37 sin que nadie lo decidiera: darla a todos es a mano.
    It "el flujo crea las releases como borrador, en todos los casos, y no las publica" {
        $yml = @(Get-Content -LiteralPath (Join-Path $KitRoot '.github\workflows\publicar.yml'))
        $crea = @($yml | Where-Object { $_ -match 'gh release create' })
        $crea.Count | Should BeGreaterThan 0
        foreach ($l in $crea) { $l | Should Match '\s--draft(\s|$)' }
        @($yml | Where-Object { $_ -match 'gh release edit|--draft=false|draft=false' }).Count | Should Be 0
    }
}

Describe "Start-DeferredCopy" {

    It "copia cuando ya ha pasado el rato, desde un proceso aparte" {
        $o = Join-Path $RaizTmp 'nuevo.bat'; $d = Join-Path $RaizTmp 'viejo.bat'
        [IO.File]::WriteAllText($o, 'nuevo'); [IO.File]::WriteAllText($d, 'viejo')
        Start-DeferredCopy -Pares @([PSCustomObject]@{ Origen = $o; Destino = $d }) -Segundos 1
        [IO.File]::ReadAllText($d) | Should Be 'viejo'
        $limite = (Get-Date).AddSeconds(15)
        while ((Get-Date) -lt $limite -and [IO.File]::ReadAllText($d) -ne 'nuevo') { Start-Sleep -Milliseconds 300 }
        [IO.File]::ReadAllText($d) | Should Be 'nuevo'
    }
}

Describe "Get-KitUpdatePlan (ver que cambia sin tocar nada)" {

    It "lista lo que cambia o es nuevo, y lo que sobra de las carpetas del kit, sin aplicar" {
        $e = New-Escenario
        $p = Get-KitUpdatePlan -Nuevo $e.Nuevo -Destino $e.Instalado
        @($p.Cambian).Count | Should Be 5
        @($p.Sobran).Count | Should Be 1
        ($p.Sobran -contains 'scripts\kit\Viejo.ps1') | Should Be $true
        ($p.Cambian -contains 'scripts\env\Nuevo.ps1') | Should Be $true
        # No toca nada: lo de antes sigue igual.
        Leer $e.Instalado 'scripts\kit\Doctor-Env.ps1' | Should Be 'doctor v1'
    }
}

Describe "Un repositorio privado: el token" {

    # El de verdad del usuario no se toca: todo en la carpeta temporal.
    $KitTokenFile = Join-Path $RaizTmp 'token\github-token.txt'

    It "se guarda cifrado (no se lee en el archivo) y se recupera; la variable de entorno manda, salvo -SoloGuardado" {
        $antes = $env:CRIISDEVKIT_GITHUB_TOKEN
        try {
            Remove-Item Env:\CRIISDEVKIT_GITHUB_TOKEN -ErrorAction SilentlyContinue
            Get-KitGitHubToken | Should Be ''
            Save-KitGitHubToken -Token (ConvertTo-SecureString 'github_pat_secreto123' -AsPlainText -Force)
            [IO.File]::ReadAllText($KitTokenFile) | Should Not Match 'secreto'
            Get-KitGitHubToken | Should Be 'github_pat_secreto123'
            $env:CRIISDEVKIT_GITHUB_TOKEN = ' de_la_variable '
            "$(Get-KitGitHubToken)|$(Get-KitGitHubToken -SoloGuardado)" | Should Be 'de_la_variable|github_pat_secreto123'
        }
        finally { if ($antes) { $env:CRIISDEVKIT_GITHUB_TOKEN = $antes } else { Remove-Item Env:\CRIISDEVKIT_GITHUB_TOKEN -ErrorAction SilentlyContinue } }
    }

    It "uno que no se puede descifrar (de otro equipo, o roto) es como no tener ninguno" {
        [IO.File]::WriteAllText($KitTokenFile, 'esto no es un token cifrado')
        Get-KitGitHubToken -SoloGuardado | Should Be ''
    }

    It "con token, las peticiones a la API van identificadas; sin el, no" {
        $c = Get-KitApiHeaders -Token 'abc'
        "$($c['Authorization'])|$($c['Accept'])" | Should Be 'Bearer abc|application/vnd.github+json'
        (Get-KitApiHeaders -Token '').ContainsKey('Authorization') | Should Be $false
        (Get-KitApiHeaders -Token 'abc' -Accept 'application/octet-stream')['Accept'] | Should Be 'application/octet-stream'
    }

    Context "la release por la API" {
        $script:Pedido = $null
        Mock Invoke-JsonApi {
            $script:Pedido = [PSCustomObject]@{ Uri = $Uri; Auth = $Headers['Authorization'] }
            if ($Uri -match 'no-existe') { return $null }
            [PSCustomObject]@{ tag_name = 'v2.10.1'; body = 'notas'; assets = @(
                [PSCustomObject]@{ name = 'CriisDevKitPs-2.10.1.zip'; url = 'https://api.github.com/repos/x/y/releases/assets/1' }
                [PSCustomObject]@{ name = 'CriisDevKitPs-2.10.1.zip.sha256'; url = 'https://api.github.com/repos/x/y/releases/assets/2' }) }
        }

        It "la ultima, o la de una etiqueta, con su version y sus archivos" {
            $r = Get-KitReleaseApi -Token 'tk'
            "$($r.Tag)|$($r.Version)|$($r.Assets['CriisDevKitPs-2.10.1.zip.sha256'])" | Should Be 'v2.10.1|2.10.1|https://api.github.com/repos/x/y/releases/assets/2'
            "$($script:Pedido.Uri)|$($script:Pedido.Auth)" | Should Be "https://api.github.com/repos/$KitRepo/releases/latest|Bearer tk"
            [void](Get-KitReleaseApi -Tag 'v2.9.0' -Token 'tk')
            $script:Pedido.Uri | Should Be "https://api.github.com/repos/$KitRepo/releases/tags/v2.9.0"
            (Get-KitReleaseNotes -Tag 'v2.9.0' -Token 'tk') | Should Be 'notas'
            $script:Pedido.Auth | Should Be 'Bearer tk'
        }
    }

    Context "el enlace para bajar un archivo" {
        $script:Pedido = $null
        Mock Invoke-WebRequest {
            $script:Pedido = [PSCustomObject]@{ Uri = $Uri; Max = $MaximumRedirection; Accept = $Headers['Accept']; Auth = $Headers['Authorization'] }
            if ($Uri -match '/404$') { return $null }
            # Una respuesta que no es una redireccion no da enlace, traiga lo que traiga.
            if ($Uri -match '/200$') { return [PSCustomObject]@{ StatusCode = 200; Headers = @{ Location = 'https://otro-sitio' } } }
            [PSCustomObject]@{ StatusCode = 302; Headers = @{ Location = 'https://release-assets.githubusercontent.com/firmado?x=1' } }
        }

        It "pide el archivo sin seguir la redireccion (el token no va a otro sitio) y da el enlace firmado" {
            Resolve-KitAssetDownload -Api 'https://api.github.com/repos/x/y/releases/assets/1' -Token 'tk' | Should Be 'https://release-assets.githubusercontent.com/firmado?x=1'
            "$($script:Pedido.Max)|$($script:Pedido.Accept)|$($script:Pedido.Auth)" | Should Be '0|application/octet-stream|Bearer tk'
            Resolve-KitAssetDownload -Api 'https://api.github.com/repos/x/y/releases/assets/404' -Token 'tk' | Should BeNullOrEmpty
            Resolve-KitAssetDownload -Api 'https://api.github.com/repos/x/y/releases/assets/200' -Token 'tk' | Should BeNullOrEmpty
        }
    }

    It "Update-Kit usa el token si lo hay: la release, las notas, el .sha256 y el zip, por la API" {
        $t = Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Update-Kit.ps1') -Raw
        $t | Should Match '\$tk = Get-KitGitHubToken'
        $t | Should Match '\$rel = if \(\$tk\) \{ Get-KitReleaseApi -Token \$tk \} else \{ Get-KitLatestRelease \}'
        $t | Should Match 'Resolve-KitAssetDownload -Api \$apiSha -Token \$tk'
        $t | Should Match 'Resolve-KitAssetDownload -Api \$apiZip -Token \$tk'
        ([regex]::Matches($t, 'Show-ReleaseNotes -Tag \$rel\.Tag -Version \$rel\.Version -Token \$tk')).Count | Should Be 2
        # -Token: lo guarda y lo comprueba; si no vale, no se queda guardado.
        $t | Should Match '(?s)Save-KitGitHubToken -Token \$seguro.*Test-KitGitHubToken -Token \(Get-KitGitHubToken -SoloGuardado\).*Remove-Item -LiteralPath \$KitTokenFile'
    }
}

Describe "Format-ReleaseNotes" {

    It "limpia y colapsa los blancos repetidos" {
        $t = "## v2`r`n`r`n`r`n- uno`r`n- dos`r`n`r`n"
        (Format-ReleaseNotes -Texto $t -Max 40) -join '|' | Should Be '## v2||- uno|- dos'
    }

    It "recorta a -Max y avisa de cuantas quedan" {
        $muchas = (1..50 | ForEach-Object { "linea $_" }) -join "`n"
        $r = Format-ReleaseNotes -Texto $muchas -Max 10
        $r.Count | Should Be 11
        $r[0] | Should Be 'linea 1'
        $r[10] | Should Match '40 linea'
    }

    It "sin notas, lista vacia" {
        @(Format-ReleaseNotes -Texto '').Count | Should Be 0
        @(Format-ReleaseNotes -Texto "   `r`n  ").Count | Should Be 0
    }
}

Remove-Item -LiteralPath $RaizTmp -Recurse -Force -ErrorAction SilentlyContinue
