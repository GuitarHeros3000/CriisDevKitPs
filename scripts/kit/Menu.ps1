#Requires -Version 5.1
<#
.SYNOPSIS
    Menu.ps1 - Menu de consola del kit.
.DESCRIPTION
    El kit tiene 60 comandos y nadie se los sabe de memoria. Esto los reune en
    una pantalla que ademas dice QUE HAY INSTALADO, que es la pregunta con la
    que uno llega.

    No reimplementa nada: cada opcion llama al mismo .bat que se usaria a mano,
    asi que hereda su salida, sus confirmaciones y sus codigos de error. Si
    manana cambia un Setup, el menu no se entera y sigue funcionando.

    La lista de runtimes sale del CATALOGO, no de una lista escrita aqui: uno
    nuevo aparece en el menu por el hecho de estar en el catalogo.

    Es de consola a proposito. Una ventana tendria que capturar y repintar la
    salida del kit -que lleva color, progreso y el informe de Doctor- y eso es
    la mayor parte del trabajo, no la ventana.
.PARAMETER Once
    Ejecuta una opcion y sale, en vez de volver al menu. Util para probarlo.
.EXAMPLE
    .\Menu.ps1
#>

param([switch]$Once)

$ErrorActionPreference = "Stop"

. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")

# --------------------------------------------------------------------------
# Estado: que hay instalado ahora mismo
# --------------------------------------------------------------------------

function Get-EstadoRuntimes {
    <#
        Devuelve una tabla clave -> version instalada (o $null). Se lee del
        disco en cada vuelta al menu, para que despues de instalar algo se vea
        reflejado sin tener que salir y volver a entrar.
    #>
    $estado = @{}
    foreach ($e in (Get-RuntimeCatalog)) {
        $lineas = @(Get-InstalledRuntimeLines -Entrada $e)
        if ($lineas.Count -eq 0) { $estado[$e.Clave] = $null; continue }
        $estado[$e.Clave] = ($lineas | Sort-Object) -join ', '
    }
    return $estado
}

# --------------------------------------------------------------------------
# Opciones
# --------------------------------------------------------------------------

function Get-Opciones {
    <#
        Cada opcion es: numero, texto, el .bat al que llama y si necesita que le
        pidamos argumentos. Los Setup salen del catalogo; el resto van a mano
        porque no son uno por runtime.
    #>
    $ops = @()
    $n = 1
    foreach ($e in (Get-RuntimeCatalog)) {
        $ops += [PSCustomObject]@{
            Num = $n; Grupo = 'INSTALAR'; Texto = $e.Nombre
            Bat = "Setup-$($e.Carpeta)Env.bat"; Clave = $e.Clave; Pide = 'version'
        }
        $n++
    }

    $ops += [PSCustomObject]@{ Num = 20; Grupo = 'ABRIR';     Texto = 'Abrir un shell';            Bat = $null;                 Clave = $null; Pide = 'runtime' }
    $ops += [PSCustomObject]@{ Num = 21; Grupo = 'ABRIR';     Texto = 'Activar en toda terminal';  Bat = 'Use-Env.bat';         Clave = $null; Pide = 'useenv' }
    $ops += [PSCustomObject]@{ Num = 22; Grupo = 'ABRIR';     Texto = 'Desactivar todo (Use-Env)'; Bat = 'Use-Env.bat';         Clave = $null; Pide = 'off' }
    $ops += [PSCustomObject]@{ Num = 23; Grupo = 'ABRIR';     Texto = 'Dar los JDK a VS Code';     Bat = 'Use-VSCodeJava.bat';  Clave = $null; Pide = $null }
    $ops += [PSCustomObject]@{ Num = 24; Grupo = 'ABRIR';     Texto = 'CA de la empresa en Java';  Bat = 'Use-CorpCert.bat';    Clave = $null; Pide = $null }

    $ops += [PSCustomObject]@{ Num = 30; Grupo = 'MANTENER';  Texto = 'Diagnostico';               Bat = 'Doctor-Env.bat';      Clave = $null; Pide = $null }
    $ops += [PSCustomObject]@{ Num = 31; Grupo = 'MANTENER';  Texto = 'Diagnostico y reparar';     Bat = 'Doctor-Env.bat';      Clave = $null; Pide = 'fix' }
    $ops += [PSCustomObject]@{ Num = 32; Grupo = 'MANTENER';  Texto = 'Informe para un ticket';    Bat = 'Doctor-Env.bat';      Clave = $null; Pide = 'report' }
    $ops += [PSCustomObject]@{ Num = 33; Grupo = 'MANTENER';  Texto = 'Ver actualizaciones';       Bat = 'Update-Env.bat';      Clave = $null; Pide = $null }
    $ops += [PSCustomObject]@{ Num = 34; Grupo = 'MANTENER';  Texto = 'Desinstalar';               Bat = 'Uninstall-Env.bat';   Clave = $null; Pide = 'desinstalar' }
    $ops += [PSCustomObject]@{ Num = 35; Grupo = 'MANTENER';  Texto = 'Verificar lo instalado';    Bat = 'Verify-Env.bat';      Clave = $null; Pide = $null }
    $ops += [PSCustomObject]@{ Num = 36; Grupo = 'MANTENER';  Texto = 'Aplicar actualizaciones';   Bat = 'Update-Env.bat';      Clave = $null; Pide = 'apply' }
    $ops += [PSCustomObject]@{ Num = 37; Grupo = 'MANTENER';  Texto = 'Actualizar el propio kit';  Bat = 'Update-Kit.bat';      Clave = $null; Pide = $null }
    $ops += [PSCustomObject]@{ Num = 38; Grupo = 'MANTENER';  Texto = 'Probar la red de la empresa'; Bat = 'Doctor-Env.bat';   Clave = $null; Pide = 'red' }

    # Empezar va aparte y con el 0: es lo primero que hace falta en un equipo
    # nuevo, y enterrado en ENTORNO no lo encontraba nadie. Ademas, meterlo con
    # el 39 delante del 40 dejaba esa decena empezando en un numero raro.
    $ops += [PSCustomObject]@{ Num = 0;  Grupo = 'PRIMERO';   Texto = 'Empezar en un equipo nuevo'; Bat = 'Empezar.bat';        Clave = $null; Pide = $null }

    $ops += [PSCustomObject]@{ Num = 40; Grupo = 'ENTORNO';   Texto = 'Reproducir un devenv.json'; Bat = 'Restore-Env.bat';     Clave = $null; Pide = 'ruta' }
    $ops += [PSCustomObject]@{ Num = 41; Grupo = 'ENTORNO';   Texto = 'Guardar devenv.json';       Bat = 'Restore-Env.bat';     Clave = $null; Pide = 'save' }
    $ops += [PSCustomObject]@{ Num = 42; Grupo = 'ENTORNO';   Texto = 'Fijar versiones (lock)';    Bat = 'Restore-Env.bat';     Clave = $null; Pide = 'lock' }
    $ops += [PSCustomObject]@{ Num = 43; Grupo = 'ENTORNO';   Texto = 'Llevar a otra maquina';     Bat = 'Export-Env.bat';      Clave = $null; Pide = $null }
    $ops += [PSCustomObject]@{ Num = 44; Grupo = 'ENTORNO';   Texto = 'Traer de otra maquina';     Bat = 'Import-Env.bat';      Clave = $null; Pide = 'ruta-zip' }
    $ops += [PSCustomObject]@{ Num = 45; Grupo = 'ENTORNO';   Texto = 'Dejar listo un proyecto';   Bat = 'Setup-Project.bat';   Clave = $null; Pide = 'proyecto' }

    $ops += [PSCustomObject]@{ Num = 50; Grupo = 'OTROS';     Texto = 'Instalar software sin admin'; Bat = 'Install-NoAdmin.bat'; Clave = $null; Pide = 'instalador' }
    $ops += [PSCustomObject]@{ Num = 51; Grupo = 'OTROS';     Texto = 'Runtime de Visual C++';     Bat = 'Install-VCRuntime.bat'; Clave = $null; Pide = 'vcruntime' }
    $ops += [PSCustomObject]@{ Num = 52; Grupo = 'OTROS';     Texto = 'Por que no arranca un programa'; Bat = 'Doctor-App.bat'; Clave = $null; Pide = 'app' }
    $ops += [PSCustomObject]@{ Num = 53; Grupo = 'OTROS';     Texto = 'Pruebas del kit';           Bat = 'Run-Tests.bat';       Clave = $null; Pide = $null }
    $ops += [PSCustomObject]@{ Num = 54; Grupo = 'OTROS';     Texto = 'Que bloquea un archivo o un puerto'; Bat = 'Find-Lock.bat'; Clave = $null; Pide = 'bloqueo' }

    # Grupo propio y no INSTALAR: aquel sale del catalogo de runtimes, y el SDK
    # de Android no es un runtime con versiones que elegir. Ni OTROS, que es
    # donde nadie lo buscaria.
    #
    # Dos opciones y no tres: habia una para instalar, otra para el proyecto y
    # otra para el telefono, y no se sabia por cual empezar. Ahora la 60 hace
    # todo (instala lo que falte la primera vez, compila y abre la app), y la
    # 61 es solo el telefono. Setup-AndroidEnv sigue para quien lo quiera a mano.
    $ops += [PSCustomObject]@{ Num = 60; Grupo = 'ANDROID';   Texto = 'Compilar y probar una app'; Bat = 'Start-AndroidApp.bat'; Clave = $null; Pide = 'android-app' }
    $ops += [PSCustomObject]@{ Num = 61; Grupo = 'ANDROID';   Texto = 'Abrir el telefono';         Bat = 'Start-AndroidEmulator.bat'; Clave = $null; Pide = $null }
    $ops += [PSCustomObject]@{ Num = 62; Grupo = 'ANDROID';   Texto = 'Ver el registro de la app'; Bat = 'Start-AndroidLog.bat'; Clave = $null; Pide = $null }
    $ops += [PSCustomObject]@{ Num = 63; Grupo = 'ANDROID';   Texto = 'Depurar la app en VS Code'; Bat = 'Start-AndroidApp.bat'; Clave = $null; Pide = 'android-depurar' }
    $ops += [PSCustomObject]@{ Num = 64; Grupo = 'ANDROID';   Texto = 'Limpiar la cache de Gradle'; Bat = 'Clear-AndroidGradle.bat'; Clave = $null; Pide = $null }
    $ops += [PSCustomObject]@{ Num = 65; Grupo = 'ANDROID';   Texto = 'Quitar la app o borrar sus datos'; Bat = 'Start-AndroidEmulator.bat'; Clave = $null; Pide = 'android-app-datos' }
    $ops += [PSCustomObject]@{ Num = 66; Grupo = 'ANDROID';   Texto = 'Captura o video de la pantalla'; Bat = 'Start-AndroidCapture.bat'; Clave = $null; Pide = 'android-captura' }
    $ops += [PSCustomObject]@{ Num = 67; Grupo = 'ANDROID';   Texto = 'Ejecutar las pruebas de la app'; Bat = 'Start-AndroidApp.bat'; Clave = $null; Pide = 'android-pruebas' }
    $ops += [PSCustomObject]@{ Num = 68; Grupo = 'ANDROID';   Texto = 'Inspeccionar una APK (sin instalar)'; Bat = 'Start-AndroidApkInfo.bat'; Clave = $null; Pide = 'android-apk-info' }
    $ops += [PSCustomObject]@{ Num = 69; Grupo = 'ANDROID';   Texto = 'Gestionar los telefonos virtuales'; Bat = 'Start-AndroidPhones.bat'; Clave = $null; Pide = 'android-telefonos' }
    $ops += [PSCustomObject]@{ Num = 73; Grupo = 'ANDROID';   Texto = 'Firmar una APK'; Bat = 'Start-AndroidSign.bat'; Clave = $null; Pide = 'android-firmar' }
    $ops += [PSCustomObject]@{ Num = 74; Grupo = 'ANDROID';   Texto = 'Traer un archivo del telefono (o shell)'; Bat = 'Start-AndroidPull.bat'; Clave = $null; Pide = 'android-pull' }
    $ops += [PSCustomObject]@{ Num = 80; Grupo = 'ANDROID';   Texto = 'Abrir un enlace en la app (deep link)'; Bat = 'Start-AndroidLink.bat'; Clave = $null; Pide = 'android-enlace' }
    $ops += [PSCustomObject]@{ Num = 81; Grupo = 'ANDROID';   Texto = 'Ajustes del telefono para probar'; Bat = 'Start-AndroidSettings.bat'; Clave = $null; Pide = 'android-ajustes' }
    $ops += [PSCustomObject]@{ Num = 82; Grupo = 'ANDROID';   Texto = 'Informe de la app para un ticket'; Bat = 'Start-AndroidReport.bat'; Clave = $null; Pide = 'android-informe' }

    # Grupo propio y no INSTALAR, como Android: PHP no sale del catalogo de
    # runtimes (lleva su propio Composer y su CA en php.ini).
    $ops += [PSCustomObject]@{ Num = 70; Grupo = 'PHP';       Texto = 'Instalar PHP y Composer'; Bat = 'Setup-PhpEnv.bat'; Clave = $null; Pide = $null }
    $ops += [PSCustomObject]@{ Num = 71; Grupo = 'PHP';       Texto = 'Abrir PHP (shell)'; Bat = 'Start-PhpEnv.bat'; Clave = $null; Pide = $null }
    $ops += [PSCustomObject]@{ Num = 72; Grupo = 'PHP';       Texto = 'Revisar extensiones de un proyecto'; Bat = 'Start-PhpCheck.bat'; Clave = $null; Pide = 'php-proyecto' }
    $ops += [PSCustomObject]@{ Num = 75; Grupo = 'PHP';       Texto = 'Servidor web de desarrollo (php -S)'; Bat = 'Start-PhpServer.bat'; Clave = $null; Pide = 'php-servidor' }
    $ops += [PSCustomObject]@{ Num = 76; Grupo = 'PHP';       Texto = 'Preparar un proyecto (composer)'; Bat = 'Start-PhpProject.bat'; Clave = $null; Pide = 'php-preparar' }
    $ops += [PSCustomObject]@{ Num = 77; Grupo = 'PHP';       Texto = 'Ejecutar las pruebas (PHPUnit/Pest)'; Bat = 'Start-PhpTest.bat'; Clave = $null; Pide = 'php-pruebas' }
    $ops += [PSCustomObject]@{ Num = 78; Grupo = 'PHP';       Texto = 'Revisar sin ejecutar (lint + validate)'; Bat = 'Start-PhpLint.bat'; Clave = $null; Pide = 'php-lint' }
    $ops += [PSCustomObject]@{ Num = 79; Grupo = 'PHP';       Texto = 'Depurar con Xdebug en VS Code'; Bat = 'Start-PhpDebug.bat'; Clave = $null; Pide = 'php-xdebug' }
    $ops += [PSCustomObject]@{ Num = 83; Grupo = 'PHP';       Texto = 'Analisis estatico (PHPStan)'; Bat = 'Start-PhpAnalyze.bat'; Clave = $null; Pide = 'php-analisis' }
    $ops += [PSCustomObject]@{ Num = 84; Grupo = 'PHP';       Texto = 'Estilo de codigo (revisar o arreglar)'; Bat = 'Start-PhpStyle.bat'; Clave = $null; Pide = 'php-estilo' }
    $ops += [PSCustomObject]@{ Num = 85; Grupo = 'PHP';       Texto = 'Consola del framework (artisan, bin/console)'; Bat = 'Start-PhpConsole.bat'; Clave = $null; Pide = 'php-consola' }
    $ops += [PSCustomObject]@{ Num = 86; Grupo = 'PHP';       Texto = 'Scripts de Composer (composer run)'; Bat = 'Start-PhpScript.bat'; Clave = $null; Pide = 'php-scripts' }

    return $ops
}

# --------------------------------------------------------------------------
# Pintado
# --------------------------------------------------------------------------

function Show-Menu {
    param($Opciones, $Estado)

    Clear-Host
    Write-Host ""
    Write-Host "  ============================================================" -ForegroundColor Cyan
    Write-Host "   CriisDevKit v$KitVersion" -NoNewline -ForegroundColor Cyan
    Write-Host "   -   entornos de desarrollo sin admin" -ForegroundColor DarkGray
    Write-Host "  ============================================================" -ForegroundColor Cyan

    # Lo instalado, arriba del todo: es la pregunta con la que uno llega.
    $puestos = @($Estado.Keys | Where-Object { $Estado[$_] } | Sort-Object)
    Write-Host ""
    if ($puestos.Count -eq 0) {
        Write-Host "   Instalado: nada todavia" -ForegroundColor DarkGray
    }
    else {
        Write-Host "   Instalado: " -NoNewline -ForegroundColor DarkGray
        Write-Host (($puestos | ForEach-Object { "$_ $($Estado[$_])" }) -join "   ") -ForegroundColor Green
    }

    # El arranque guiado, antes que nada: en un equipo nuevo es lo unico que
    # hace falta saber, y el resto del menu se puede ignorar.
    foreach ($o in ($Opciones | Where-Object { $_.Grupo -eq 'PRIMERO' })) {
        Write-Host ""
        Write-Host ("    {0,2}  {1}" -f $o.Num, $o.Texto) -ForegroundColor Cyan
    }

    $setup = @($Opciones | Where-Object { $_.Grupo -eq 'INSTALAR' })
    Write-Host ""
    Write-Host "   INSTALAR" -ForegroundColor Yellow

    # Dos columnas: nueve runtimes en una sola lista dejan media pantalla vacia.
    $mitad = [math]::Ceiling($setup.Count / 2)
    for ($i = 0; $i -lt $mitad; $i++) {
        $linea = "    " + (Format-Opcion -Op $setup[$i] -Estado $Estado)
        if ($i + $mitad -lt $setup.Count) {
            $linea = $linea.PadRight(34) + (Format-Opcion -Op $setup[$i + $mitad] -Estado $Estado)
        }
        Write-Host $linea
    }

    foreach ($g in @('ABRIR', 'MANTENER', 'ENTORNO', 'OTROS', 'ANDROID', 'PHP')) {
        Write-Host ""
        Write-Host "   $g" -ForegroundColor Yellow
        foreach ($o in ($Opciones | Where-Object { $_.Grupo -eq $g })) {
            Write-Host ("    {0,2}  {1}" -f $o.Num, $o.Texto)
        }
    }

    Write-Host ""
    Write-Host "    q  Salir" -ForegroundColor DarkGray
    Write-Host ""
}

function Format-Opcion {
    param($Op, $Estado)

    $marca = if ($Op.Clave -and $Estado[$Op.Clave]) { "[$($Estado[$Op.Clave])]" } else { '' }
    return ("{0,2}  {1} {2}" -f $Op.Num, $Op.Texto.PadRight(10), $marca)
}

# --------------------------------------------------------------------------
# Ejecucion
# --------------------------------------------------------------------------

function Read-Texto {
    param([string]$Prompt, [string]$PorDefecto)

    $t = if ($PorDefecto) { Read-Host "$Prompt [$PorDefecto]" } else { Read-Host $Prompt }
    if ([string]::IsNullOrWhiteSpace($t)) { return $PorDefecto }
    return $t.Trim()
}

function Invoke-Opcion {
    <#
        Ejecuta la opcion elegida. NO devuelve nada, y es a proposito: lo que
        imprime el .bat sale por el flujo de salida de esta funcion, asi que
        cualquier cosa que capture ese flujo -un "| Out-Null", o asignar la
        llamada a una variable- se lleva por delante toda la salida del comando.
        Paso: se veia la linea "> Doctor-Env.bat" (que es Write-Host, y por eso
        sobrevivia) y despues nada.
    #>
    param($Op, $Estado)

    # $DevKitRoot y no contar Split-Path: este archivo vive en scripts\kit\ y el
    # calculo a mano se rompe en cuanto cambia de sitio.
    $raiz = $DevKitRoot
    $argumentos = @()

    switch ($Op.Pide) {
        'version' {
            $e = @(Get-RuntimeCatalog | Where-Object { $_.Clave -eq $Op.Clave })[0]
            Write-Host ""
            Write-Host "   Version: vacio = la ultima. Admite la linea o la exacta." -ForegroundColor DarkGray
            $v = Read-Texto -Prompt "   $($e.Nombre)"
            if ($v) { $argumentos = @("-$($e.ParamVersion)", $v) }
        }
        'runtime' {
            $conShell = @(Get-RuntimeCatalog | Where-Object { $Estado[$_.Clave] })
            if ($conShell.Count -eq 0) {
                Write-Host ""
                Write-Host "   No hay nada instalado que abrir." -ForegroundColor Yellow
                return
            }
            Write-Host ""
            for ($i = 0; $i -lt $conShell.Count; $i++) {
                Write-Host ("    {0}  {1} {2}" -f ($i + 1), $conShell[$i].Nombre, $Estado[$conShell[$i].Clave])
            }
            $s = Read-Texto -Prompt "   Cual"
            $idx = 0
            if (-not [int]::TryParse($s, [ref]$idx) -or $idx -lt 1 -or $idx -gt $conShell.Count) { return }
            $Op = [PSCustomObject]@{ Bat = "Start-$($conShell[$idx - 1].Carpeta)Env.bat" }
        }
        'useenv' {
            $puestos = @(Get-RuntimeCatalog | Where-Object { $Estado[$_.Clave] })
            if ($puestos.Count -eq 0) {
                Write-Host ""
                Write-Host "   No hay nada instalado que activar." -ForegroundColor Yellow
                return
            }
            Write-Host ""
            for ($i = 0; $i -lt $puestos.Count; $i++) {
                Write-Host ("    {0}  {1} {2}" -f ($i + 1), $puestos[$i].Nombre, $Estado[$puestos[$i].Clave])
            }
            $s = Read-Texto -Prompt "   Cual"
            $idx = 0
            if (-not [int]::TryParse($s, [ref]$idx) -or $idx -lt 1 -or $idx -gt $puestos.Count) { return }
            $e = $puestos[$idx - 1]
            # Si hay varias lineas instaladas se toma la primera; el usuario
            # siempre puede llamar a Use-Env a mano para elegir otra.
            $ver = ($Estado[$e.Clave] -split ',')[0].Trim()
            $argumentos = @('-Runtime', $e.Carpeta, '-Version', $ver)
        }
        'apply'        { $argumentos = @('-Apply') }
        'off'          { $argumentos = @('-Off') }
        'fix'          { $argumentos = @('-Fix') }
        'report'       { $argumentos = @('-Report') }
        'red'          { $argumentos = @('-Red') }
        'bloqueo'      {
            Write-Host ""
            Write-Host "   Un puerto (un numero, p. ej. 5037) o un archivo (su ruta)." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Archivo o puerto"
            if (-not $r) { return }
            $r = $r.Trim().Trim('"')
            $argumentos = if ($r -match '^\d+$') { @('-Puerto', $r) } else { @('-Archivo', $r) }
        }
        'save'         { $argumentos = @('-Save') }
        'lock'         { $argumentos = @('-Lock') }
        'ruta'         { $r = Read-Texto -Prompt "   Ruta del devenv.json (vacio = carpeta actual)"; if ($r) { $argumentos = @('-Path', $r) } }
        'ruta-zip'     { $r = Read-Texto -Prompt "   Ruta del .zip"; if (-not $r) { return }; $argumentos = @('-Path', $r) }
        'instalador'   { $r = Read-Texto -Prompt "   Ruta del instalador"; if (-not $r) { return }; $argumentos = @('-Path', $r) }
        'app'          { $r = Read-Texto -Prompt "   Ruta del .exe (o de su carpeta)"; if (-not $r) { return }; $argumentos = @('-Path', $r.Trim('"')) }
        'proyecto'     { $r = Read-Texto -Prompt "   Carpeta del proyecto (vacio = la actual)"; if ($r) { $argumentos = @('-Path', $r.Trim('"')) } }
        'php-proyecto' {
            Write-Host ""
            Write-Host "   La carpeta del proyecto PHP (la que tiene composer.json)." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Carpeta del proyecto (vacio = la actual)"
            if ($r) { $argumentos = @('-Path', $r.Trim('"')) }
        }
        'php-servidor' {
            Write-Host ""
            Write-Host "   La carpeta del proyecto PHP. Si tiene 'public', sirve esa (Laravel/Symfony)." -ForegroundColor DarkGray
            Write-Host "   Se abre en http://localhost:PUERTO; para el servidor con Ctrl+C." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Carpeta del proyecto (vacio = la actual)"
            if ($r) { $argumentos = @('-Path', $r.Trim('"')) }
            $p = Read-Texto -Prompt "   Puerto [8000]"
            if ($p -and ($p.Trim() -match '^\d+$')) { $argumentos += @('-Puerto', $p.Trim()) }
        }
        'php-preparar' {
            Write-Host ""
            Write-Host "   Intro = 'composer install' en un proyecto que ya tiene composer.json." -ForegroundColor DarkGray
            Write-Host "   O escribe un framework para empezar uno nuevo: laravel, symfony o slim." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Framework para uno nuevo, o Intro para instalar dependencias"
            if ($r) {
                $d = Read-Texto -Prompt "   Carpeta NUEVA del proyecto"
                if (-not $d) { return }
                $argumentos = @('-Nuevo', $r.Trim().ToLower(), '-Path', $d.Trim().Trim('"'))
            }
            else {
                $d = Read-Texto -Prompt "   Carpeta del proyecto (vacio = la actual)"
                if ($d) { $argumentos = @('-Path', $d.Trim().Trim('"')) }
            }
        }
        'php-pruebas' {
            Write-Host ""
            Write-Host "   La carpeta del proyecto PHP (con PHPUnit o Pest en vendor\bin)." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Carpeta del proyecto (vacio = la actual)"
            if ($r) { $argumentos = @('-Path', $r.Trim().Trim('"')) }
        }
        'php-lint' {
            Write-Host ""
            Write-Host "   La carpeta del proyecto PHP. Revisa la sintaxis (.php) y el composer.json, sin ejecutar nada." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Carpeta del proyecto (vacio = la actual)"
            if ($r) { $argumentos = @('-Path', $r.Trim().Trim('"')) }
        }
        'php-analisis' {
            Write-Host ""
            Write-Host "   Busca errores sin ejecutar nada (metodos que no existen, tipos que no encajan...)." -ForegroundColor DarkGray
            Write-Host "   Usa el PHPStan del proyecto si lo trae; si no, uno comprobado del kit." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Carpeta del proyecto (vacio = la actual)"
            if ($r) { $argumentos = @('-Path', $r.Trim().Trim('"')) }
            $n = Read-Texto -Prompt "   Nivel, de 0 (lo basico) a 10 (vacio = el del proyecto, o 2)"
            if ($n) { $argumentos += @('-Nivel', $n.Trim()) }
        }
        'php-estilo' {
            Write-Host ""
            Write-Host "   Revisa el formato (espacios, llaves, lineas en blanco...) con el formateador del proyecto," -ForegroundColor DarkGray
            Write-Host "   o con PSR-12 si no trae ninguno. Revisar no cambia nada." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Carpeta del proyecto (vacio = la actual)"
            if ($r) { $argumentos = @('-Path', $r.Trim().Trim('"')) }
            $a = Read-Texto -Prompt "   Arreglarlo ademas de revisarlo? Antes guarda una copia de lo que cambie [s/N]"
            if ($a -and $a.Trim().ToLower().StartsWith('s')) { $argumentos += @('-Arreglar') }
        }
        'php-consola' {
            Write-Host ""
            Write-Host "   php artisan (Laravel), php bin/console (Symfony)... con el PHP que pide el proyecto." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Carpeta del proyecto (vacio = la actual)"
            if ($r) { $argumentos = @('-Path', $r.Trim().Trim('"')) }
            $c = Read-Texto -Prompt "   Comando (p. ej. migrate, make:controller Factura; vacio = la lista)"
            if ($c) {
                # Como se parte lo escrito vive en lib\Php.ps1, con sus pruebas.
                . (Join-Path $raiz 'lib\Php.ps1')
                $argumentos += @('--') + @(ConvertFrom-PhpConsolaTexto -Texto $c)
            }
        }
        'php-scripts' {
            Write-Host ""
            Write-Host "   Los scripts del composer.json (test, lint, dev...). Vacio = ver cuales hay." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Carpeta del proyecto (vacio = la actual)"
            if ($r) { $argumentos = @('-Path', $r.Trim().Trim('"')) }
            $c = Read-Texto -Prompt "   Script, y lo que quieras pasarle (vacio = la lista)"
            if ($c) {
                # Como se parte lo escrito vive en lib\Php.ps1, con sus pruebas.
                . (Join-Path $raiz 'lib\Php.ps1')
                $argumentos += @('--') + @(ConvertFrom-PhpConsolaTexto -Texto $c)
            }
        }
        'php-xdebug' {
            Write-Host ""
            Write-Host "   Baja Xdebug, lo activa en el php.ini y escribe el .vscode\launch.json del proyecto." -ForegroundColor DarkGray
            Write-Host "   Da la carpeta del proyecto donde dejar el launch.json." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Carpeta del proyecto (vacio = la actual)"
            if ($r) { $argumentos = @('-Path', $r.Trim().Trim('"')) }
        }
        'vcruntime'    {
            # Vaciar la ruta descargaba todo en verde y parecia que el programa ya
            # estaba servido: por eso ahora se dice antes, y se pregunta la version.
            Write-Host ""
            Write-Host "   Dale el .exe que falla: el kit ve que version pide y deja las DLL" -ForegroundColor DarkGray
            Write-Host "   en su carpeta. Vacio = solo descargarlas, SIN copiar nada." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Ruta del .exe"
            if ($r) { $argumentos = @('-App', $r.Trim('"')) }
            else {
                $versiones = @(Get-VCRuntimeCatalog | ForEach-Object { $_.Version })
                $v = Read-Texto -Prompt "   Version que descargar ($($versiones -join ', '))" -PorDefecto $versiones[-1]
                $vc = Get-VCRuntimeEntry -Version $v
                if (-not $vc) {
                    Write-Host "   No conozco esa version." -ForegroundColor Yellow
                    return
                }
                $argumentos = @('-Version', $vc.Version)
            }
        }
        { $_ -in 'android-app', 'android-depurar', 'android-pruebas' } {
            # La del proyecto de la ultima vez, por defecto: el ciclo de trabajo
            # es volver a esta opcion y darle a Intro.
            . (Join-Path $DevKitRoot 'lib\Android.ps1')
            Write-Host ""
            Write-Host "   La carpeta del proyecto: la que tiene gradlew.bat." -ForegroundColor DarkGray
            if ($Op.Pide -eq 'android-pruebas') { Write-Host "   Ejecuta las pruebas unitarias y ensena cuantas pasan y cuantas fallan." -ForegroundColor DarkGray }
            else { Write-Host "   La primera vez instala lo que falte (puede ser 1 GB); despues, solo compila y abre." -ForegroundColor DarkGray }
            if ($Op.Pide -eq 'android-app') { Write-Host "   O la ruta de una .apk ya hecha (la que te pasaron): la instala y la abre sin compilar." -ForegroundColor DarkGray }
            $r = Read-Texto -Prompt "   Carpeta del proyecto" -PorDefecto (Get-AndroidLastProject)
            if (-not $r) { return }
            $argumentos = @('-Path', $r.Trim('"'))
            if ($Op.Pide -eq 'android-depurar') { $argumentos += '-Depurar' }
            if ($Op.Pide -eq 'android-pruebas') { $argumentos += '-Pruebas' }
        }
        'android-app-datos' {
            Write-Host ""
            Write-Host "   El telefono tiene que estar abierto. El nombre de la app es su paquete (com.empresa.app)." -ForegroundColor DarkGray
            Write-Host "   Intro = quitarla entera; pon 'd' delante para solo borrar sus datos (la deja como recien instalada, sin quitarla)." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   App (o 'd com.empresa.app' para solo borrar datos)"
            if (-not $r) { return }
            $t = @($r.Trim() -split '\s+', 2)
            if ($t[0] -in @('d', 'datos', 'limpiar') -and $t.Count -ge 2) {
                $argumentos = @('-Limpiar', '-Paquete', $t[1].Trim())
            }
            else {
                $argumentos = @('-Desinstalar', '-Paquete', $r.Trim())
            }
        }
        'android-telefonos' {
            Write-Host ""
            Write-Host "   Intro = ver la lista. Para borrar uno: b <nombre>. Para rehacerlo con otra RAM: r <nombre>." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Opcion"
            if ($r) {
                $t = @($r.Trim() -split '\s+', 2)
                if ($t[0] -in @('b', 'borrar') -and $t.Count -ge 2) { $argumentos = @('-Borrar', $t[1].Trim()) }
                elseif ($t[0] -in @('r', 'rehacer') -and $t.Count -ge 2) {
                    $argumentos = @('-Rehacer', $t[1].Trim())
                    $ram = Read-Texto -Prompt "   RAM en MB [la que tenga]"
                    if ($ram -and ($ram.Trim() -match '^\d+$')) { $argumentos += @('-Ram', $ram.Trim()) }
                }
            }
        }
        'android-apk-info' {
            Write-Host ""
            Write-Host "   La APK a mirar (un .apk; no se instala, solo se lee)." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Ruta de la APK"
            if (-not $r) { return }
            $argumentos = @('-Apk', $r.Trim().Trim('"'))
        }
        'android-firmar' {
            Write-Host ""
            Write-Host "   La APK a firmar: normalmente la de release sin firmar" -ForegroundColor DarkGray
            Write-Host "   (app\build\outputs\apk\release\app-release-unsigned.apk)." -ForegroundColor DarkGray
            Write-Host "   Se firma con el keystore de PRUEBAS del kit: vale para instalar o compartir, no para Play Store." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Ruta de la APK"
            if (-not $r) { return }
            $argumentos = @('-Apk', $r.Trim().Trim('"'))
        }
        'android-pull' {
            Write-Host ""
            Write-Host "   El telefono tiene que estar abierto. Da la ruta del archivo EN EL TELEFONO (p. ej. /sdcard/Download/x.txt)." -ForegroundColor DarkGray
            Write-Host "   Escribe 's' para abrir en su lugar un shell de adb en el telefono." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Ruta en el telefono (o 's' para shell)"
            if (-not $r) { return }
            if ($r.Trim() -in @('s', 'shell')) {
                $argumentos = @('-Shell')
            }
            else {
                $argumentos = @('-Remoto', $r.Trim())
                $d = Read-Texto -Prompt "   Carpeta del PC donde dejarlo (vacio = la actual)"
                if ($d) { $argumentos += @('-Local', $d.Trim().Trim('"')) }
            }
        }
        'android-enlace' {
            Write-Host ""
            Write-Host "   El telefono tiene que estar abierto. Se abre con la app del ultimo proyecto compilado." -ForegroundColor DarkGray
            Write-Host "   Te dice que pantalla lo abrio y cuanto tardo, o si nadie lo abre (el intent-filter no encaja)." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Enlace (p. ej. miapp://producto/42)"
            if (-not $r) { return }
            $argumentos = @('-Url', $r.Trim().Trim('"'))
        }
        'android-ajustes' {
            Write-Host ""
            Write-Host "   El telefono tiene que estar abierto. Todo se puede deshacer con la 'r'." -ForegroundColor DarkGray
            Write-Host "     1 tema oscuro      2 tema claro" -ForegroundColor DarkGray
            Write-Host "     3 letra grande     4 letra la mas grande    5 letra normal" -ForegroundColor DarkGray
            Write-Host "     6 sin red          7 con red" -ForegroundColor DarkGray
            Write-Host "     8 sin animaciones  9 con animaciones" -ForegroundColor DarkGray
            Write-Host "     i idioma de la app      r dejarlo todo como estaba      Intro: solo ver como esta" -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Que cambiar (uno o varios, p. ej. 1 6)"
            # Lo que significa cada numero vive en lib\Android.ps1, con sus pruebas.
            . (Join-Path $raiz 'lib\Android.ps1')
            $el = ConvertFrom-AndroidAjustesEleccion -Texto $r
            if ($el.Error) { Write-Host "   $($el.Error)" -ForegroundColor Yellow; return }
            $argumentos = @($el.Argumentos)
            if ($el.PideIdioma) {
                $i = Read-Texto -Prompt "   Idioma (p. ej. ar, en-US, fr; 'sistema' = el del telefono)"
                if (-not $i) { return }
                $argumentos += @('-Idioma', $i)
            }
        }
        'android-informe' {
            Write-Host ""
            Write-Host "   El telefono tiene que estar abierto. Junta en un .zip el registro, el ultimo crash," -ForegroundColor DarkGray
            Write-Host "   los datos del telefono y de la app, y una foto de la pantalla." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Anadir el informe completo de Android (bugreport: 1-3 min, decenas de MB)? [s/N]"
            $argumentos = if ($r -and $r.Trim().ToLower().StartsWith('s')) { @('-Completo') } else { @() }
        }
        'android-captura' {
            Write-Host ""
            Write-Host "   El telefono tiene que estar abierto. Intro = una foto; 'v' = grabar un video." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Foto [Intro] o video (v)"
            if ($r -and $r.Trim().ToLower().StartsWith('v')) {
                $argumentos = @('-Video')
                $s = Read-Texto -Prompt "   Segundos de video [30]"
                if ($s -and ($s.Trim() -match '^\d+$')) { $argumentos += @('-Segundos', $s.Trim()) }
            }
            else { $argumentos = @() }
        }
        'desinstalar'  {
            Write-Host ""
            Write-Host "   Vacio = TODO lo que instalo el kit." -ForegroundColor DarkGray
            $r = Read-Texto -Prompt "   Runtime"
            $argumentos = if ($r) { @('-Runtime', $r, '-All') } else { @('-Everything') }
        }
    }

    # Por el resolutor: la tabla de opciones nombra los .bat a secas, y estan
    # repartidos entre la raiz (Empezar, Menu) y bin\ (todos los demas).
    $bat = Resolve-KitCommand -Nombre $Op.Bat
    if (-not $bat) { $bat = Join-Path $raiz $Op.Bat }
    if (-not (Test-Path -LiteralPath $bat)) {
        Write-Host ""
        Write-Host "   Falta $($Op.Bat) en el kit." -ForegroundColor Red
        return
    }

    Write-Host ""
    Write-Host "   > $($Op.Bat) $($argumentos -join ' ')" -ForegroundColor DarkGray
    Write-Host ""

    # Se llama al .bat y no al .ps1 para que el comando sea EXACTAMENTE el que
    # se usaria a mano: mismo pause, mismo codigo de salida, misma salida.
    # CRIISDEVKIT_NOPAUSE no se define: aqui el pause es util, deja leer.
    & $bat @argumentos
}

# --------------------------------------------------------------------------

$opciones = Get-Opciones

while ($true) {
    $estado = Get-EstadoRuntimes
    Show-Menu -Opciones $opciones -Estado $estado

    $sel = Read-Host "   Opcion"
    if ([string]::IsNullOrWhiteSpace($sel)) { continue }
    $sel = $sel.Trim()

    if ($sel -in @('q', 'Q', 'salir', 'exit')) {
        Write-Host ""
        break
    }

    $num = 0
    if (-not [int]::TryParse($sel, [ref]$num)) {
        Write-Host ""
        Write-Host "   '$sel' no es una opcion." -ForegroundColor Yellow
        Start-Sleep -Seconds 1
        continue
    }

    $op = @($opciones | Where-Object { $_.Num -eq $num })
    if ($op.Count -eq 0) {
        Write-Host ""
        Write-Host "   No hay opcion $num." -ForegroundColor Yellow
        Start-Sleep -Seconds 1
        continue
    }

    Invoke-Opcion -Op $op[0] -Estado $estado

    if ($Once) { break }

    Write-Host ""
    Read-Host "   Pulsa Intro para volver al menu" | Out-Null
}
