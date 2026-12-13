#Requires -Version 5.1
<#
    Doctor: el informe para un ticket (sin datos personales) y el JSON.

    Parte de lib\Doctor.ps1, que es quien la carga (ver alli el orden).
#>

# --------------------------------------------------------------------------
# Informe
# --------------------------------------------------------------------------

function Protect-DoctorReport {
    <#
        Oculta los datos personales de un informe para poder adjuntarlo a un
        ticket sin filtrar quien eres ni el nombre de tu equipo: cambia el
        usuario, el nombre del equipo y las rutas que los contienen por
        marcadores.

        -Reemplazos es una lista {De, A}; se aplican de la cadena mas larga a la
        mas corta (asi "C:\Users\ana\proyecto" se cambia antes que "ana" suelto)
        y sin distinguir mayusculas. El reemplazo es literal (se escapa el $, que
        en el operador -replace indica un grupo).
    #>
    param(
        [AllowEmptyString()][string]$Texto,
        [AllowEmptyCollection()][object[]]$Reemplazos = @()
    )
    $t = "$Texto"
    foreach ($r in @($Reemplazos | Where-Object { $_ -and $_.De } | Sort-Object { $_.De.Length } -Descending)) {
        $t = $t -replace [regex]::Escape($r.De), ($r.A -replace '\$', '$$$$')
    }
    return $t
}

function Get-DoctorReportReemplazos {
    <# Los pares para anonimizar el informe (usuario, equipo y sus rutas). #>
    return @(
        [PSCustomObject]@{ De = "$env:USERPROFILE"; A = '%USERPROFILE%' }
        [PSCustomObject]@{ De = "$WorkspaceRoot";   A = '%KIT%' }
        [PSCustomObject]@{ De = "$env:USERNAME";    A = '<usuario>' }
        [PSCustomObject]@{ De = "$env:COMPUTERNAME"; A = '<equipo>' }
    )
}

function Save-DoctorReport {
    <#
        Vuelca el diagnostico a un markdown listo para adjuntar a un ticket.

        Se escribe ANTES de las reparaciones a proposito: el informe debe
        retratar el problema tal como estaba, no como quedo despues de -Fix. Si
        alguien lo manda a IT tras reparar, lo util es lo que fallaba.

        El informe sale ANONIMIZADO (Protect-DoctorReport): ni el usuario, ni el
        nombre del equipo, ni las rutas que los llevan aparecen tal cual. El JSON
        (Save-DoctorJson), que es para una maquina y se queda en el equipo,
        conserva los valores de verdad.

        Sin -Destino va a -Carpeta (la de los informes), donde se quedan los
        $KitInformesGuardar ultimos.
    #>
    param([string]$Destino, [string]$Carpeta = $KitInformesDir)

    $enCarpeta = [string]::IsNullOrWhiteSpace($Destino)
    if ($enCarpeta) {
        if (-not (Test-Path -LiteralPath $Carpeta)) {
            New-Item -ItemType Directory -Path $Carpeta -Force | Out-Null
        }
        $Destino = Join-Path $Carpeta ("doctor-{0}.md" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    }
    else {
        $padre = Split-Path -Parent $Destino
        if ($padre -and -not (Test-Path -LiteralPath $padre)) {
            New-Item -ItemType Directory -Path $padre -Force | Out-Null
        }
    }

    $resumen = if ($script:Problems -eq 0 -and $script:Warnings -eq 0) { "Todo correcto." }
               elseif ($script:Problems -eq 0) { "$($script:Warnings) aviso(s), ningun problema grave." }
               else { "$($script:Problems) problema(s) y $($script:Warnings) aviso(s)." }

    $cabecera = @(
        "# Diagnostico del entorno de desarrollo",
        "",
        "| | |",
        "|---|---|",
        "| Generado | $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') |",
        "| Version del kit | $KitVersion |",
        "| Equipo | $env:COMPUTERNAME |",
        "| Usuario | $env:USERNAME |",
        "| Windows | $([Environment]::OSVersion.Version) |",
        "| PowerShell | $($PSVersionTable.PSVersion) |",
        "| Resultado | **$resumen** |",
        "",
        # El backtick es el escape de PowerShell: para que salga literal en el
        # markdown hay que duplicarlo.
        "> Este informe se puede adjuntar tal cual a un ticket: el usuario, el",
        "> nombre del equipo y las rutas que los contienen salen ocultos",
        "> (``<usuario>``, ``<equipo>``, ``%USERPROFILE%``, ``%KIT%``), y si hay un",
        "> proxy configurado su contrasena aparece enmascarada como ``***``.",
        ""
    )

    $pie = @(
        "",
        "---",
        "",
        "## Resumen",
        "",
        "**$resumen**",
        ""
    )
    if ($script:Fixes.Count -gt 0) {
        $pie += "Reparable automaticamente con ``.\bin\kit\Doctor-Env.bat -Fix``:"
        $pie += ""
        foreach ($f in $script:Fixes) { $pie += "- $($f.Description)" }
        $pie += ""
    }
    if ($env:CRIISDEVKIT_LOGFILE) {
        $pie += "Registro de esta ejecucion: ``$(Split-Path -Leaf $env:CRIISDEVKIT_LOGFILE)``"
        $pie += ""
    }

    # Anonimizar TODO el informe de una vez (cabecera, cuerpo y pie): asi tambien
    # se ocultan el usuario y el equipo de la propia cabecera, no solo de las
    # rutas del cuerpo.
    $contenido = Protect-DoctorReport -Texto (($cabecera + $script:ReportLines + $pie) -join "`r`n") -Reemplazos (Get-DoctorReportReemplazos)

    try {
        Set-Content -LiteralPath $Destino -Value $contenido -Encoding UTF8
        if ($enCarpeta) { [void](Remove-KitArchivosViejos -Carpeta $Carpeta -Patron '^doctor-\d{8}-\d{6}\.md$' -Dejar $KitInformesGuardar) }
        return $Destino
    }
    catch {
        Write-Log "No se pudo escribir el informe: $($_.Exception.Message)" "ERROR"
        return $null
    }
}

function Save-DoctorJson {
    <#
        El mismo diagnostico, para que lo lea una maquina.

        Se escribe SIN BOM, al contrario que el resto de JSON del kit. Los otros
        se los lee el propio kit, y ConvertFrom-Json se traga el BOM sin
        rechistar; este lo va a abrir jq, Python o lo que use el pipeline de
        turno, y ahi tres bytes invisibles al principio son un error de sintaxis
        que no dice de que va.

        Lleva version_formato por lo mismo que el manifiesto de Export-Env: si
        algun dia cambia la forma, quien lo consuma puede enterarse en vez de
        romperse por sorpresa.

        Sin -Destino va a -Carpeta (la de los informes), donde se quedan los
        $KitInformesGuardar ultimos.
    #>
    param([string]$Destino, [string]$Carpeta = $KitInformesDir)

    $enCarpeta = [string]::IsNullOrWhiteSpace($Destino)
    if ($enCarpeta) {
        if (-not (Test-Path -LiteralPath $Carpeta)) {
            New-Item -ItemType Directory -Path $Carpeta -Force | Out-Null
        }
        $Destino = Join-Path $Carpeta ("doctor-{0}.json" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    }
    else {
        $padre = Split-Path -Parent $Destino
        if ($padre -and -not (Test-Path -LiteralPath $padre)) {
            New-Item -ItemType Directory -Path $padre -Force | Out-Null
        }
    }

    $datos = [PSCustomObject]@{
        version_formato = 1
        generado        = (Get-Date -Format 'yyyy-MM-ddTHH:mm:ss')
        kit             = [PSCustomObject]@{
            version   = $KitVersion
            raiz      = $DevKitRoot
            workspace = $WorkspaceRoot
        }
        maquina         = [PSCustomObject]@{
            equipo     = $env:COMPUTERNAME
            usuario    = $env:USERNAME
            windows    = [string][Environment]::OSVersion.Version
            powershell = [string]$PSVersionTable.PSVersion
        }
        resumen         = [PSCustomObject]@{
            problemas = $script:Problems
            avisos    = $script:Warnings
        }
        secciones       = $script:JsonSections
        # Lo mismo que Doctor ofrece reparar con -Fix, para que un pipeline
        # pueda decir no solo que esta mal, sino que tiene arreglo solo.
        reparaciones    = @($script:Fixes | ForEach-Object { $_.Description })
    }

    # Depth 6: raiz > secciones > comprobaciones > detalles son cuatro, y el
    # valor por defecto de ConvertTo-Json es 2, que dejaria las comprobaciones
    # convertidas en la cadena "System.Object[]".
    $texto = $datos | ConvertTo-Json -Depth 6
    [IO.File]::WriteAllText($Destino, $texto, (New-Object System.Text.UTF8Encoding($false)))
    if ($enCarpeta) { [void](Remove-KitArchivosViejos -Carpeta $Carpeta -Patron '^doctor-\d{8}-\d{6}\.json$' -Dejar $KitInformesGuardar) }

    return $Destino
}
