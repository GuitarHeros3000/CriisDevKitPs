<#
.SYNOPSIS
    Menu.ps1 - Menu de consola del kit.
.DESCRIPTION
    El kit tiene 71 comandos y nadie se los sabe de memoria. Esto los reune por
    grupos, en una pantalla que ademas dice QUE HAY INSTALADO, que es la
    pregunta con la que uno llega. Una letra abre su grupo; un numero va directo
    a su opcion desde cualquier pantalla; la t las ensena todas.

    No reimplementa nada: cada opcion llama al mismo .bat que se usaria a mano,
    asi que hereda su salida, sus confirmaciones y sus codigos de error. Si
    manana cambia un Setup, el menu no se entera y sigue funcionando.

    La lista de runtimes sale del CATALOGO, no de una lista escrita aqui: uno
    nuevo aparece en el menu por el hecho de estar en el catalogo.

    Es de consola a proposito. Una ventana tendria que capturar y repintar la
    salida del kit -que lleva color, progreso y el informe de Doctor- y eso es
    la mayor parte del trabajo, no la ventana.

    Este archivo es solo el bucle: pintar, leer lo que se escribe y hacerlo.
    Lo demas (las opciones, las pantallas, las preguntas, ejecutar) esta en
    lib\menu\, que carga lib\Menu.ps1, y se prueba cargando eso.
.PARAMETER Once
    Ejecuta una opcion y sale, en vez de volver al menu, con el codigo de
    salida de su comando. Util para probarlo.
.EXAMPLE
    .\Menu.ps1
#>
#Requires -Version 5.1

param([switch]$Once)

$ErrorActionPreference = "Stop"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")
. (Join-Path $DevKitRoot "lib\Menu.ps1")

# --------------------------------------------------------------------------
# El bucle: pintar la pantalla, leer lo que se escribe y hacerlo
# --------------------------------------------------------------------------

$opciones = Get-Opciones
$grupos = Get-Grupos

# Donde se esta: '' la pantalla principal, TODAS, BUSCAR:<texto> o el Id de un
# grupo. Despues de una opcion se vuelve a la misma pantalla: el trabajo suele
# ser ir y venir entre opciones del mismo grupo.
$vista = ''
# La ultima opcion que se ejecuto, para la r (la deja Invoke-Opcion).
$script:MenuUltima = $null

while ($true) {
    $estado = Get-EstadoRuntimes
    $ultima = if ($script:MenuUltima) { $script:MenuUltima.Op } else { $null }
    $lineas = if ($vista -eq 'TODAS') { Get-PantallaTodas -Opciones $opciones -Grupos $grupos -Estado $estado -Ultima $ultima }
              elseif ($vista -like 'BUSCAR:*') { Get-PantallaBusqueda -Texto $vista.Substring(7) -Opciones $opciones -Grupos $grupos -Ultima $ultima }
              elseif ($vista) { Get-PantallaGrupo -Grupo @($grupos | Where-Object { $_.Id -eq $vista })[0] -Opciones $opciones -Estado $estado -Ultima $ultima }
              else { Get-PantallaMenu -Opciones $opciones -Grupos $grupos -Estado $estado -Ultima $ultima -Proyectos (Get-UltimosProyectos) }
    Clear-Host
    Write-Host ""
    Write-MenuLineas -Lineas $lineas

    $sel = Read-Host $(if ($vista) { "   Opcion" } else { "   Letra, numero, o lo que buscas (log, apk, proxy...)" })
    $e = Resolve-EleccionMenu -Texto $sel -Vista $vista -Opciones $opciones -Grupos $grupos

    # Con if y no con switch: dentro de un switch, continue y break son del
    # switch, no de este bucle.
    if ($e.Accion -eq 'salir') { Invoke-AvisoMariaDbAlSalir; Write-Host ""; break }
    if ($e.Accion -eq 'volver') { $vista = ''; continue }
    if ($e.Accion -eq 'todas') { $vista = 'TODAS'; continue }
    if ($e.Accion -eq 'grupo') { $vista = $e.Grupo.Id; continue }
    if ($e.Accion -eq 'buscar') { $vista = "BUSCAR:$($e.Busqueda)"; continue }
    if ($e.Accion -eq 'nada') { continue }
    if ($e.Accion -eq 'error') {
        Write-Host ""
        Write-Host "   $($e.Mensaje)" -ForegroundColor Yellow
        Start-Sleep -Seconds 2
        continue
    }
    if ($e.Accion -eq 'ayudamenu') {
        Clear-Host; Write-Host ""
        Write-MenuLineas -Lineas (Get-PantallaAyudaMenu)
        Read-Host "   Pulsa Intro para volver" | Out-Null
        continue
    }
    # La ayuda de una opcion (?77): despues, su numero la ejecuta; lo demas vuelve.
    if ($e.Accion -eq 'ayuda') {
        Clear-Host; Write-Host ""
        Write-MenuLineas -Lineas (Get-PantallaAyuda -Op $e.Opcion -Grupos $grupos)
        if ("$(Read-Host '   Opcion')".Trim() -ne "$($e.Opcion.Num)") { continue }
        $e = [PSCustomObject]@{ Accion = 'opcion'; Opcion = $e.Opcion }
    }

    if ($e.Accion -eq 'repetir') {
        if (-not $script:MenuUltima) {
            Write-Host ""
            Write-Host "   Todavia no has ejecutado ninguna opcion: la r repite la ultima." -ForegroundColor Yellow
            Start-Sleep -Seconds 2
            continue
        }
        Write-Host ""
        Write-Host "   Repitiendo la $($script:MenuUltima.Op.Num) ($($script:MenuUltima.Op.Texto)), con las mismas respuestas." -ForegroundColor Cyan
        Invoke-Opcion -Op $script:MenuUltima.Op -Estado $estado -Repetir $script:MenuUltima.Argumentos
    }
    else { Invoke-Opcion -Op $e.Opcion -Estado $estado }

    if ($Once) { break }

    # La unica pausa: la del .bat no se hace (CRIISDEVKIT_NOPAUSE), y si se
    # cancelo una pregunta sin nada que leer, tampoco esta.
    if ($script:MenuPausa) {
        Write-Host ""
        Read-Host "   Pulsa Intro para volver al menu" | Out-Null
    }
}

Close-MenuBat
# Con -Once, el codigo del comando: para usar el menu desde un script.
if ($Once) { exit $script:MenuCodigo }
