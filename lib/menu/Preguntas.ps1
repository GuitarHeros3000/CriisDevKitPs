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
        nombre). -Escrita, si ya se dio (la 83: la carpeta en vez de que hacer):
        no se pregunta.
    #>
    param([string]$Escrita)
    if ($Escrita) { return @('-Path', $Escrita.Trim().Trim('"').Trim()) }
    return @('-Path', (Read-Ruta -Prompt 'Carpeta del proyecto' -PorDefecto (Get-PhpLastProject) -Obligatoria))
}

function New-Accion {
    <#
        Una de las acciones de una opcion (Read-Accion): su Texto en la lista, las
        Letras con que se elegia antes (siguen valiendo) y Hacer, lo que pregunta
        y devuelve los argumentos. Hacer recibe lo escrito detras del numero o de
        la letra ('q phalcon' -> 'phalcon'), para no preguntarlo. Con -Libre recibe
        tambien lo que no es un numero ni una letra, como se escribia antes: el
        nombre de una variable en la 97, un servidor en la 98.
    #>
    param([Parameter(Mandatory=$true, Position=0)][string]$Texto, [string[]]$Letras = @(), [scriptblock]$Hacer = {}, [switch]$Libre)
    return [PSCustomObject]@{ Texto = $Texto; Letras = @($Letras); Hacer = $Hacer; Libre = [bool]$Libre }
}

function Read-Accion {
    <#
        Que hacer en una opcion que hace varias cosas: sus -Acciones (New-Accion)
        en una lista numerada; Intro = la primera, la de siempre. Despues la
        elegida pregunta lo que le falte, de una en una.

        Antes cada opcion tenia sus letras, cada una a su manera (la 99 a q l p d
        s; la 95 'q phalcon'; la 83 'd' en vez de la carpeta). Siguen valiendo, y
        salen en gris al lado de su accion: los mensajes del kit las nombran ("la
        99 y d"). Lo que no es ninguna deja la opcion sin ejecutar, diciendo
        cuales hay.
    #>
    param([Parameter(Mandatory=$true)][object[]]$Acciones)
    # Nombres "accion...": Hacer se ejecuta desde aqui y ve las variables de la
    # opcion por su nombre (el $paquete de la 69, los $avds de la 71); si se
    # llamaran igual que estas, veria estas.
    $accionAncho = (@($Acciones | ForEach-Object { $_.Texto.Length }) | Measure-Object -Maximum).Maximum
    Write-Host ""
    for ($accionI = 0; $accionI -lt $Acciones.Count; $accionI++) {
        $accionDe = $Acciones[$accionI]
        $accionMarca = if ($accionI -eq 0) { '[Intro]' } elseif (@($accionDe.Letras).Count) { "($(@($accionDe.Letras)[0]))" } else { '' }
        Write-Host ("    {0}  {1}" -f ($accionI + 1), $accionDe.Texto.PadRight($accionAncho)) -NoNewline
        Write-Host "   $accionMarca" -ForegroundColor DarkGray
    }
    $accionTexto = Read-Texto -Prompt 'Que hacer' -PorDefecto '1'
    $accionPartes = @($accionTexto -split '\s+', 2)
    $accionResto = if ($accionPartes.Count -gt 1) { $accionPartes[1] } else { '' }
    $accionN = 0
    $accionElegida = $null
    if ([int]::TryParse($accionPartes[0], [ref]$accionN)) {
        if ($accionN -ge 1 -and $accionN -le $Acciones.Count) { $accionElegida = $Acciones[$accionN - 1] }
    }
    else {
        # Entera primero ('b d' en la 97 es otra que 'b'); si no, su primera palabra.
        $accionElegida = @($Acciones | Where-Object { @($_.Letras) -contains $accionTexto })[0]
        if ($accionElegida) { $accionResto = '' }
        else { $accionElegida = @($Acciones | Where-Object { @($_.Letras) -contains $accionPartes[0] })[0] }
        if (-not $accionElegida) {
            $accionElegida = @($Acciones | Where-Object { $_.Libre })[0]
            $accionResto = $accionTexto
        }
    }
    if (-not $accionElegida) { Stop-Pregunta "'$accionTexto' no es ninguna: del 1 al $($Acciones.Count) (Intro = 1)." }
    return (& $accionElegida.Hacer $accionResto)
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
