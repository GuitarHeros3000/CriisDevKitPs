#Requires -Version 5.1
<#
    Menu: ejecutar una opcion (Invoke-Opcion pregunta lo que dice su fila y
    llama a su .bat con Invoke-KitBat) y decir como acabo. Ctrl+C es para el
    comando y no para el menu. Y al salir: MariaDB en marcha, y el Menu.bat que
    preguntaria si terminar el trabajo por lotes.

    Parte de lib\Menu.ps1, que es quien la carga (ver alli el orden).
#>

function Invoke-Opcion {
    <#
        Ejecuta la opcion elegida: pregunta lo que diga la opcion (Get-Opciones)
        y llama a su .bat. No sabe nada de ninguna opcion en concreto.

        NO devuelve nada, y es a proposito: lo que imprime el .bat sale por el
        flujo de salida de esta funcion, asi que cualquier cosa que capture ese
        flujo -un "| Out-Null", o asignar la llamada a una variable- se lleva por
        delante toda la salida del comando. Paso: se veia la linea
        "> Doctor-Env.bat" (que es Write-Host, y por eso sobrevivia) y despues nada.

        Lo que el bucle necesita saber lo deja en el ambito del script:
        $script:MenuPausa (si hay algo que leer antes de volver al menu),
        $script:MenuCodigo (el codigo de salida del comando, para -Once) y
        $script:MenuUltima (la opcion y sus argumentos, para repetirla con la r).

        Con -Repetir (los argumentos de la ultima vez) no pregunta nada: es la r.
        El telefono si se vuelve a mirar, por si se cerro.
    #>
    param($Op, $Estado, [object[]]$Repetir)

    $script:MenuPausa = $true
    $script:MenuCodigo = 0

    # $DevKitRoot y no contar Split-Path: el calculo a mano se rompe en cuanto
    # el archivo cambia de sitio (y este ya cambio: de scripts\kit\ a lib\menu\).
    $raiz = $DevKitRoot

    # Las preguntas de Android y de PHP usan sus librerias: el ultimo proyecto,
    # la tabla de ajustes, partir lo escrito...
    if ($Op.Grupo -eq 'ANDROID') { . (Join-Path $raiz 'lib\Android.ps1'); . (Join-Path $raiz 'lib\Project.ps1') }
    if ($Op.Grupo -eq 'PHP') { . (Join-Path $raiz 'lib\Php.ps1') }

    # Una copia: lo que pregunta una opcion puede cambiar su .bat (la 20 abre el
    # shell del runtime elegido), y la lista de opciones no debe cambiar.
    $Op = $Op.PSObject.Copy()

    # Las que trabajan con un telefono ya abierto (-Telefono en su fila): sin
    # ninguno, en vez de dejar que el comando falle con "abre el emulador
    # (opcion 65)", se ofrece abrirlo ahora y se sigue. Antes de preguntar nada.
    if ($Op.Telefono -and (Test-FaltaTelefono)) {
        Write-Host ""
        Write-Host "   No hay ningun telefono abierto (ni un movil por USB)." -ForegroundColor Yellow
        if (-not (Read-SiNo -Prompt 'Lo abro ahora?' -SiPorDefecto)) { $script:MenuPausa = $false; return }
        Invoke-KitBat -Nombre 'Start-AndroidEmulator.bat'
        if (-not $script:MenuEjecutado) { return }
        if ($script:MenuCodigo -ne 0 -or $script:MenuCortado) {
            Write-ResultadoOpcion -Codigo $script:MenuCodigo -Cortado:$script:MenuCortado
            return
        }
    }

    $argumentos = @()
    if ($PSBoundParameters.ContainsKey('Repetir')) { $argumentos = @($Repetir) }
    elseif ($Op.Argumentos -is [scriptblock]) {
        # Siempre con @(): un argumento solo ('-Everything', '-Completo') llegaba
        # como texto, y al pasarlo con @ se partia en letras (- E v e r y...).
        try { $argumentos = @(& $Op.Argumentos $Op $Estado) }
        catch [System.OperationCanceledException] {
            # Intro en algo que hace falta: de vuelta al menu sin otra pausa.
            # Con un porque (Stop-Pregunta -Mensaje), espera a que se lea.
            $script:MenuPausa = [bool]$_.Exception.Data['ConMensaje']
            return
        }
    }
    elseif ($Op.Argumentos) { $argumentos = @($Op.Argumentos) }

    # La carpeta que se le dio a una opcion de PHP se ofrece la proxima vez
    # (Read-CarpetaPhp). Se apunta antes, porque el servidor (84) se para con
    # Ctrl+C; y otra vez despues, porque un proyecto nuevo (82) aun no existia.
    $i = [array]::IndexOf($argumentos, '-Path')
    $carpetaPhp = if ($Op.Grupo -eq 'PHP' -and $i -ge 0) { $argumentos[$i + 1] } else { $null }
    if ($carpetaPhp) { Set-PhpLastProject -Ruta $carpetaPhp }

    Invoke-KitBat -Nombre $Op.Bat -Argumentos $argumentos

    if ($carpetaPhp) { Set-PhpLastProject -Ruta $carpetaPhp }
    if ($script:MenuEjecutado) {
        # Para la r: la copia (con el .bat que se eligio, en la 20) y lo que se
        # contesto, ya convertido en argumentos.
        $script:MenuUltima = [PSCustomObject]@{ Op = $Op; Argumentos = @($argumentos) }
        Write-ResultadoOpcion -Codigo $script:MenuCodigo -Cortado:$script:MenuCortado
    }
}

function Invoke-KitBat {
    <#
        Ejecuta un comando del kit (su .bat, por el nombre) como lo hace el menu
        y deja como acabo en el ambito del script: $script:MenuEjecutado (si el
        .bat estaba), $script:MenuCodigo y $script:MenuCortado (si se paro con
        Ctrl+C). NO devuelve nada: la salida del comando sale por aqui (ver
        Invoke-Opcion).

        Se llama al .bat y no al .ps1 para que el comando sea EXACTAMENTE el que
        se usaria a mano: misma salida y mismo codigo de salida. Su pausa no: con
        CRIISDEVKIT_NOPAUSE la hace el menu, una sola, despues de decir como acabo
        (antes eran dos seguidas). Mientras, Ctrl+C es para el comando y no para
        el menu (Initialize-MenuCtrlC).
    #>
    param([Parameter(Mandatory=$true)][string]$Nombre, [string[]]$Argumentos = @())
    $script:MenuEjecutado = $false; $script:MenuCodigo = 0; $script:MenuCortado = $false

    # Por el resolutor: la tabla de opciones nombra los .bat a secas, y estan
    # repartidos entre la raiz (Empezar, Menu) y bin\ (todos los demas).
    $bat = Resolve-KitCommand -Nombre $Nombre
    if (-not $bat) { $bat = Join-Path $DevKitRoot $Nombre }
    if (-not (Test-Path -LiteralPath $bat)) {
        Write-Host ""
        Write-Host "   Falta $Nombre en el kit." -ForegroundColor Red
        return
    }

    Write-Host ""
    Write-Host "   > $Nombre $($Argumentos -join ' ')" -ForegroundColor DarkGray
    Write-Host ""

    Initialize-MenuCtrlC
    $nopauseAntes = $env:CRIISDEVKIT_NOPAUSE
    $cortesAntes = [CriisDevKitMenuCtrlC]::Veces
    $env:CRIISDEVKIT_NOPAUSE = '1'
    $script:MenuEjecutado = $true
    [CriisDevKitMenuCtrlC]::Activo = $true
    try {
        & $bat @Argumentos
        $script:MenuCodigo = $LASTEXITCODE
    }
    finally {
        [CriisDevKitMenuCtrlC]::Activo = $false
        $script:MenuCortado = ([CriisDevKitMenuCtrlC]::Veces -ne $cortesAntes)
        if ($null -eq $nopauseAntes) { Remove-Item -LiteralPath Env:\CRIISDEVKIT_NOPAUSE -ErrorAction SilentlyContinue }
        else { $env:CRIISDEVKIT_NOPAUSE = $nopauseAntes }
    }
}

function Write-ResultadoOpcion {
    <#
        Como acabo el comando, en una linea, justo antes de la pausa del menu.
        Antes habia que deducirlo de la salida, y venian dos pausas seguidas:
        la del .bat y la del menu.
    #>
    param([int]$Codigo, [switch]$Cortado)
    Write-Host ""
    if ($Cortado) { Write-Host "   Cortado con Ctrl+C." -ForegroundColor Yellow }
    elseif ($Codigo -eq 0) { Write-Host "   Termino bien." -ForegroundColor Green }
    else { Write-Host "   Termino con error (codigo $Codigo): lo de arriba dice que paso." -ForegroundColor Red }
}

function Initialize-MenuCtrlC {
    <#
        Ctrl+C mientras corre un comando es para el comando (parar el registro,
        el servidor de PHP...), no para el menu. Sin esto, Windows lo manda a
        todos los procesos de la ventana: el comando paraba, pero PowerShell
        paraba tambien el menu, y Menu.bat preguntaba dos veces "Desea terminar
        el trabajo por lotes" antes de cerrar la ventana.

        Un manejador propio, registrado despues del de PowerShell (asi se le
        llama antes): mientras Activo, se queda con el Ctrl+C y apunta que lo
        hubo (Visto, ver Close-MenuBat). Fuera de un comando no lo toca: Ctrl+C
        en el menu sale, como siempre. En C# y no en PowerShell: Windows llama
        al manejador desde otro hilo, sin un PowerShell en el que ejecutarlo.
    #>
    if (-not ('CriisDevKitMenuCtrlC' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class CriisDevKitMenuCtrlC {
    delegate bool Manejador(uint tipo);
    [DllImport("kernel32.dll")] static extern bool SetConsoleCtrlHandler(Manejador h, bool add);
    static readonly Manejador manejador = Atender;
    static bool instalado;
    public static volatile bool Activo;
    public static volatile bool Visto;
    public static volatile int Veces;
    // 0 = Ctrl+C, 1 = Ctrl+Inter. Cerrar la ventana o apagar (2, 5, 6) siguen su curso.
    public static bool Atender(uint tipo) {
        if (tipo > 1 || !Activo) { return false; }
        Visto = true;
        Veces++;
        return true;
    }
    public static void Instalar() {
        if (instalado) { return; }
        instalado = SetConsoleCtrlHandler(manejador, true);
    }
}
'@
    }
    [CriisDevKitMenuCtrlC]::Instalar()
}

function Invoke-AvisoMariaDbAlSalir {
    <#
        Al salir con la q: si la MariaDB del kit sigue en marcha, decirlo y
        ofrecer pararla. Arranca en segundo plano (94) y sigue aunque se cierre
        la ventana, gastando memoria, y no se veia en ningun sitio. Con NO por
        defecto: esta pensada para seguir en marcha, y esto avisa, no la para
        por sorpresa. Pararla es lo mismo que la 94 con 'p'.
    #>
    if ("$((Get-EstadoOtros).mariadb)" -notlike '*(en marcha)') { return }
    Write-Host ""
    Write-Host "   MariaDB sigue en marcha: lo sigue aunque cierres esta ventana." -ForegroundColor Yellow
    if (-not (Read-SiNo -Prompt 'La paro?')) {
        Write-Host "   Se queda en marcha. Para pararla despues: opcion 94, 'p'." -ForegroundColor DarkGray
        return
    }
    Invoke-KitBat -Nombre 'Start-MariaDB.bat' -Argumentos @('-Parar')
}

function Close-MenuBat {
    <#
        Al salir del menu, si alguna vez se paro un comando con Ctrl+C: Windows
        tambien se lo mando a Menu.bat, y al acabar el menu preguntaria "Desea
        terminar el trabajo por lotes (S/N)?". Contestarle no se puede (la letra
        depende del idioma de Windows), asi que se cierra Menu.bat, que ya no
        tiene nada que hacer. Solo si es el que lanzo este menu (cmd /c
        ...\Menu.bat): una terminal abierta a mano no se toca nunca.
    #>
    if (-not ('CriisDevKitMenuCtrlC' -as [type]) -or -not [CriisDevKitMenuCtrlC]::Visto) { return }
    try {
        $yo = Get-CimInstance Win32_Process -Filter "ProcessId=$PID"
        $padre = Get-CimInstance Win32_Process -Filter "ProcessId=$($yo.ParentProcessId)"
        if ($padre -and $padre.Name -eq 'cmd.exe' -and (Test-LanzadoPorMenuBat -Linea $padre.CommandLine)) {
            Stop-Process -Id $padre.ProcessId -Force -ErrorAction SilentlyContinue
        }
    }
    catch { }
}

function Test-LanzadoPorMenuBat {
    <#
        Si la linea de un cmd es la de ejecutar Menu.bat y salir (cmd /c
        ...\Menu.bat): con doble clic, o desde PowerShell. Una terminal de cmd
        abierta a mano ("cmd.exe", sin /c) ejecuta Menu.bat dentro y no es esto.
    #>
    param([AllowEmptyString()][string]$Linea)
    return ("$Linea" -match '(?i)\s/c\s.*\\Menu\.bat\b')
}
