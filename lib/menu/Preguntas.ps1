#Requires -Version 5.1
<#
    Menu: lo que se usa para preguntar, igual en todas las opciones: un texto,
    una ruta (sin comillas), un si o no, un numero, uno de los runtimes
    instalados, la carpeta de un proyecto de PHP... Lo que pregunta cada opcion
    esta en su fila (Get-Opciones); Stop-Pregunta la deja sin ejecutar.

    Parte de lib\Menu.ps1, que es quien la carga (ver alli el orden).
#>

function Read-Texto {
    <#
        Lo que se escribe, sin huecos alrededor; vacio es -PorDefecto (si lo
        hay, sale entre corchetes). Con -Obligatoria, vacio deja la opcion sin
        ejecutar (Stop-Pregunta): es lo que se hace para echarse atras.
    #>
    param([string]$Prompt, [string]$PorDefecto, [switch]$Obligatoria)

    $t = if ($PorDefecto) { Read-Host "   $Prompt [$PorDefecto]" } else { Read-Host "   $Prompt" }
    $t = if ([string]::IsNullOrWhiteSpace($t)) { $PorDefecto } else { $t.Trim() }
    if (-not $t -and $Obligatoria) { Stop-Pregunta }
    return $t
}

function Read-Ruta {
    <#
        Una ruta (o un enlace): como Read-Texto, y sin las comillas con que llega
        al copiarla del Explorador ("Copiar como ruta de acceso").
    #>
    param([string]$Prompt, [string]$PorDefecto, [switch]$Obligatoria)

    $r = Read-Texto -Prompt $Prompt -PorDefecto $PorDefecto
    if ($r) { $r = $r.Trim('"').Trim() }
    if (-not $r -and $Obligatoria) { Stop-Pregunta }
    return $r
}

function Read-SiNo {
    <#
        Si o no, con NO por defecto: solo lo que empieza por s es un si. Con
        -SiPorDefecto, al reves: Intro es si, y solo lo que empieza por n es un no.
    #>
    param([string]$Prompt, [switch]$SiPorDefecto)
    if ($SiPorDefecto) {
        $r = Read-Texto -Prompt "$Prompt [S/n]"
        return (-not ($r -and $r.ToLower().StartsWith('n')))
    }
    $r = Read-Texto -Prompt "$Prompt [s/N]"
    return [bool]($r -and $r.ToLower().StartsWith('s'))
}

function Read-Numero {
    <# Un numero; vacio o lo que no lo es devuelve $null, y el comando usa el suyo por defecto. #>
    param([string]$Prompt)
    $r = Read-Texto -Prompt $Prompt
    if ($r -match '^\d+$') { return $r }
    return $null
}

function Write-Ayuda {
    <#
        Lo que se explica antes de preguntar: una linea en blanco y, en gris, cada
        linea. Las vacias no salen: asi una linea que solo vale a veces (Intro =
        la del ultimo proyecto, si lo hay) se pasa con un if, sin mas.
    #>
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Lineas)
    Write-Host ""
    foreach ($l in @($Lineas | Where-Object { $_ })) { Write-Host "   $l" -ForegroundColor DarkGray }
}

function Stop-Pregunta {
    <#
        Deja la opcion sin ejecutar: quien contesta se echo atras (Intro en algo
        que hace falta) o lo que dijo no vale. Con -Mensaje, antes dice por que.
        Es una excepcion para que baste con llamarla, en cualquier punto de las
        preguntas, sin un "if (-not $r) { return }" detras de cada una;
        Invoke-Opcion la recoge.
    #>
    param([string]$Mensaje)
    if ($Mensaje) {
        Write-Host ""
        Write-Host "   $Mensaje" -ForegroundColor Yellow
    }
    # Con mensaje, el menu espera a que se lea; sin el, vuelve directo.
    $e = New-Object System.OperationCanceledException
    $e.Data['ConMensaje'] = [bool]$Mensaje
    throw $e
}

function Select-RuntimeInstalado {
    <#
        Uno de los runtimes instalados, de una lista numerada. Sin ninguno, o
        con Intro o un numero que no esta, la opcion no se ejecuta. -Para es lo
        que se iba a hacer con el (abrir, activar), para decir que no hay nada.
    #>
    param($Estado, [string]$Para)
    $puestos = @(Get-RuntimeCatalog | Where-Object { $Estado[$_.Clave] })
    if ($puestos.Count -eq 0) { Stop-Pregunta "No hay nada instalado que $Para." }
    Write-Host ""
    for ($i = 0; $i -lt $puestos.Count; $i++) {
        Write-Host ("    {0}  {1} {2}" -f ($i + 1), $puestos[$i].Nombre, $Estado[$puestos[$i].Clave])
    }
    $s = Read-Texto -Prompt 'Cual'
    $idx = 0
    if (-not [int]::TryParse("$s", [ref]$idx) -or $idx -lt 1 -or $idx -gt $puestos.Count) { Stop-Pregunta }
    return $puestos[$idx - 1]
}

function Get-NombresDesinstalables {
    <#
        Lo que se puede quitar con la 38: los valores que admite -Runtime de
        Uninstall-Env (su ValidateSet), leidos del propio comando. Asi no hay dos
        listas que mantener.
    #>
    $p = (Get-Command -Name (Resolve-KitScript -Nombre 'Uninstall-Env.ps1')).Parameters['Runtime']
    return @(@($p.Attributes | Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] })[0].ValidValues)
}

function Read-VersionRuntime {
    <# La version de un Setup del catalogo, con el parametro de ese Setup (-PythonVersion, -Channel...). #>
    param([string]$Clave)
    $e = @(Get-RuntimeCatalog | Where-Object { $_.Clave -eq $Clave })[0]
    Write-Ayuda 'Version: vacio = la ultima. Admite la linea o la exacta.'
    $v = Read-Texto -Prompt $e.Nombre
    if ($v) { "-$($e.ParamVersion)", $v }
}

function Read-CarpetaPhp {
    <#
        La carpeta del proyecto de una opcion de PHP, como argumentos (-Path ...).
        Por defecto, la de la ultima vez (Get-PhpLastProject, de lib\Php.ps1): el
        ciclo de trabajo es volver a la opcion y darle a Intro. Sin ella, hay que
        darla: vacio era "la carpeta actual", y desde el menu esa es la del kit
        (la 85 dejaba alli un .vscode\launch.json, la 94 creaba una base con su
        nombre). -Prompt, si la opcion dice algo mas (la 83: "o d para deshacer").
    #>
    param([string]$Prompt = 'Carpeta del proyecto')
    return @('-Path', (Read-Ruta -Prompt $Prompt -PorDefecto (Get-PhpLastProject) -Obligatoria))
}

function Read-LineaPhpInstalada {
    <#
        En que PHP del kit, si hay mas de uno: su linea, como -PhpVersion (Intro
        = el mas reciente, el que usan los comandos si no se les dice otro). Con
        uno solo no pregunta nada. Sin ninguno, la opcion no se ejecuta.
    #>
    $lineas = @(Get-InstalledPhp | ForEach-Object { $_.Name -replace '^php-', '' } | Sort-Object { [version]$_ } -Descending)
    if (-not $lineas.Count) { Stop-Pregunta 'No hay PHP instalado: instalalo con la 80.' }
    if ($lineas.Count -eq 1) { return }
    $l = Read-Texto -Prompt "En que PHP ($($lineas -join ', '))" -PorDefecto $lineas[0]
    if ($lineas -notcontains $l) { Stop-Pregunta "No hay PHP $l instalado: hay $($lineas -join ', ')." }
    return @('-PhpVersion', $l)
}

function Read-OpcionVcRuntime {
    <#
        La 51. Vaciar la ruta descargaba todo en verde y parecia que el programa
        ya estaba servido: por eso se dice antes, y se pregunta la version.
    #>
    Write-Ayuda 'Dale el .exe que falla: el kit ve que version pide y deja las DLL' 'en su carpeta. Vacio = solo descargarlas, SIN copiar nada.'
    $r = Read-Ruta -Prompt 'Ruta del .exe'
    if ($r) { return @('-App', $r) }
    $versiones = @(Get-VCRuntimeCatalog | ForEach-Object { $_.Version })
    $vc = Get-VCRuntimeEntry -Version (Read-Texto -Prompt "Version que descargar ($($versiones -join ', '))" -PorDefecto $versiones[-1])
    if (-not $vc) { Stop-Pregunta 'No conozco esa version.' }
    return @('-Version', $vc.Version)
}
