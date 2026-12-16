#Requires -Version 5.1
<#
    Menu: la ayuda de una opcion (?77), sacada del propio comando, y la de como
    se usa el menu (la ? sola).

    Parte de lib\Menu.ps1, que es quien la carga (ver alli el orden).
#>

function Get-AyudaComando {
    <#
        La ayuda de un comando del kit, de su propio .ps1: Resumen (la .SYNOPSIS
        sin el "Nombre.ps1 - " del principio), Descripcion, Parametros y Ruta (su
        .bat, como se escribe en una consola desde la carpeta del kit). Para la
        ayuda de una opcion (?77). $null si no la tiene.

        Con el analizador de PowerShell y no con Get-Help: tarda la decima parte
        (unos 45 ms) y no intenta ir a internet. Lee lo mismo que Get-Help.
    #>
    param([Parameter(Mandatory=$true)][string]$Bat)
    $ps1 = Resolve-KitScript -Nombre ($Bat -replace '\.bat$', '.ps1')
    if (-not $ps1) { return $null }
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($ps1, [ref]$null, [ref]$null)
    $h = $ast.GetHelpContent()
    if (-not $h -or -not "$($h.Synopsis)".Trim()) { return $null }
    $cmd = Resolve-KitCommand -Nombre $Bat
    return [PSCustomObject]@{
        Resumen     = @((("$($h.Synopsis)".Trim()) -replace '^\S+\.ps1\s+-\s+', '') -split "`r?`n" | ForEach-Object { $_.TrimEnd() })
        Descripcion = @("$($h.Description)".TrimEnd() -split "`r?`n" | ForEach-Object { $_.TrimEnd() })
        Parametros  = @($ast.ParamBlock.Parameters | ForEach-Object { '-' + $_.Name.VariablePath.UserPath })
        Ruta        = $(if ($cmd) { '.\' + $cmd.Substring($DevKitRoot.TrimEnd('\').Length).TrimStart('\') } else { $Bat })
    }
}

function Get-PantallaAyuda {
    <#
        Que hace una opcion, sin ejecutarla (?77): su ayuda, la del comando que
        lanza (la misma que da Get-Help), y como se escribe en una consola. Son
        decenas de comandos y el texto de una linea no siempre basta para saber si es la
        que se busca. Despues, escribir su numero la ejecuta.
    #>
    param($Op, $Grupos)
    $g = @($Grupos | Where-Object { $_.Id -eq $Op.Grupo })[0]
    $donde = @(@($(if ($g) { $g.Nombre }), $Op.Seccion) | Where-Object { $_ }) -join ', '
    $l = @(Get-MenuCabecera -Titulo "?   que hace la $($Op.Num)")
    $l += New-MenuLinea ''
    $l += New-MenuLinea ("    {0,2}  {1}" -f $Op.Num, $Op.Texto) 'Cyan' $(if ($donde) { "   ($donde)" }) 'DarkGray'
    $l += New-MenuLinea ''
    if (-not $Op.Bat) {
        # La 20: el comando sale de lo que se elige al entrar.
        $l += New-MenuLinea '   Abre la consola de uno de los runtimes instalados (lo eliges al entrar),' ''
        $l += New-MenuLinea '   con su PATH y sus variables: su Start-<Runtime>Env.bat.' ''
    }
    else {
        $a = Get-AyudaComando -Bat $Op.Bat
        if ($a) {
            foreach ($t in $a.Resumen) { $l += New-MenuLinea "   $t" 'White' }
            if (@($a.Descripcion | Where-Object { $_ }).Count) {
                $l += New-MenuLinea ''
                foreach ($t in $a.Descripcion) { $l += New-MenuLinea "   $t" '' }
            }
            $l += New-MenuLinea ''
        }
        $fijos = if ($Op.Argumentos -is [array]) { ' ' + ($Op.Argumentos -join ' ') } else { '' }
        $l += New-MenuLinea '   Por consola:  ' 'DarkGray' "$(if ($a) { $a.Ruta } else { $Op.Bat })$fijos" ''
        # Los parametros, en lineas de 66 columnas como mucho (Doctor tiene once).
        $pre = '   Admite:  '
        $trozos = @(Split-MenuElementos -Elementos @($(if ($a) { $a.Parametros })) -Prefijo $pre.Length -Separador ' ')
        for ($i = 0; $i -lt $trozos.Count; $i++) { $l += New-MenuLinea $(if ($i) { ' ' * $pre.Length } else { $pre }) 'DarkGray' $trozos[$i] '' }
    }
    $l += New-MenuLinea ''
    $l += New-MenuLinea "     Intro  volver          $($Op.Num)  ejecutarla" 'DarkGray'
    $l += New-MenuLinea ''
    return $l
}

function Get-PantallaAyudaMenu {
    <# Como se usa el menu (la ?): lo que se puede escribir en cada pantalla. #>
    $l = @(Get-MenuCabecera -Titulo '?   como se usa')
    $l += New-MenuLinea ''
    $teclas = [ordered]@{
        'a, i, p...' = 'la letra de un grupo: lo abre'
        '60'         = 'un numero: va a esa opcion, desde cualquier pantalla'
        'log, apk'   = 'una palabra: busca entre las opciones'
        '?60'        = 'que hace la 60, sin ejecutarla'
        'r'          = 'repite la ultima, con las mismas respuestas'
        't'          = 'todas las opciones'
        'Intro'      = 'vuelve atras'
        'q'          = 'sale'
    }
    foreach ($k in $teclas.Keys) { $l += New-MenuLinea ('     {0,-12}' -f $k) 'Cyan' $teclas[$k] '' }
    $l += New-MenuLinea ''
    $l += New-MenuLinea '     Intro  volver' 'DarkGray'
    $l += New-MenuLinea ''
    return $l
}
