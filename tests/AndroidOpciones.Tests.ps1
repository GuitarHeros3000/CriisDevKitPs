#Requires -Version 5.1
<#
    Pruebas de lib\Android.ps1: las opciones del telefono que tocan la app. Sus
    ajustes para probar (68), el informe para un ticket (64), traer un archivo (70) y
    sus permisos (76), con un telefono de mentira que contesta como el de verdad.

    Las demas de Android, en los otros tests\Android*.Tests.ps1 (partidas por
    temas: con Run-Tests -Paralelo cada una va en su proceso); lo que comparten, en
    tests\Android.Comun.ps1.
#>

$RaizTmp = Join-Path ([IO.Path]::GetTempPath()) ("android-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $RaizTmp -Force | Out-Null
. (Join-Path $PSScriptRoot "Android.Comun.ps1")

# El telefono de mentira de los ajustes (68) y del informe (64).
# Lo que haria el sh del telefono con lo que le llega de adb: partir por
# espacios, '...' literal y \x como x fuera de las comillas. Un > & ; | <
# sin comillas es un operador, no texto: sale como <>> <&>...
function Split-ShTelefono {
    param([string]$Linea)
    $toks = New-Object System.Collections.Generic.List[string]
    $sb = New-Object System.Text.StringBuilder; $en = $false; $hay = $false
    for ($i = 0; $i -lt $Linea.Length; $i++) {
        $c = $Linea[$i]
        if ($en) { if ($c -eq "'") { $en = $false } else { [void]$sb.Append($c) }; continue }
        if ($c -eq "'") { $en = $true; $hay = $true; continue }
        if ($c -eq '\' -and $i + 1 -lt $Linea.Length) { $i++; [void]$sb.Append($Linea[$i]); $hay = $true; continue }
        if ('>&;|<'.IndexOf($c) -ge 0 -or $c -eq ' ') {
            if ($hay) { $toks.Add($sb.ToString()); [void]$sb.Clear(); $hay = $false }
            if ($c -ne ' ') { $toks.Add("<$c>") }
            continue
        }
        [void]$sb.Append($c); $hay = $true
    }
    if ($hay) { $toks.Add($sb.ToString()) }
    return $toks.ToArray()
}

# Un telefono de mentira: los ajustes en $script:Tel, y lo que entiende cada
# orden como la de verdad (sus mismas salidas, sacadas del codigo de Android).
# Con SinLocale es un Android 12 (sin idioma por app), con SinAvion uno de
# antes del 9, con TemaBloqueado no deja cambiar el tema, y con SinEscribir
# no se puede escribir en /data/local/tmp. Para el informe sabe tambien de
# getprop, wm, dumpsys package y pidof (com.empresa.app abierta, proceso 4321).
function Nuevo-Telefono {
    # Con SinFlags, un pm de antes de clear-permission-flags.
    param([switch]$SinLocale, [switch]$SinAvion, [switch]$TemaBloqueado, [switch]$SinEscribir, [switch]$SinFlags)
    $script:Tel = @{
        # Los permisos de com.empresa.app: los que declara (INTERNET es de los que
        # no pregunta) y como estan los que si; la camara, denegada con "no
        # volver a preguntar".
        Pedidos = @('android.permission.INTERNET', 'android.permission.CAMERA', 'android.permission.ACCESS_FINE_LOCATION',
                    'android.permission.ACCESS_COARSE_LOCATION', 'android.permission.POST_NOTIFICATIONS')
        Permisos = [ordered]@{
            'android.permission.POST_NOTIFICATIONS'     = @{ Concedido = $false; Flags = @('USER_SENSITIVE_WHEN_GRANTED', 'USER_SENSITIVE_WHEN_DENIED') }
            'android.permission.ACCESS_FINE_LOCATION'   = @{ Concedido = $true;  Flags = @('USER_SET', 'USER_SENSITIVE_WHEN_GRANTED') }
            'android.permission.CAMERA'                 = @{ Concedido = $false; Flags = @('USER_SET', 'USER_FIXED') }
            'android.permission.ACCESS_COARSE_LOCATION' = @{ Concedido = $true;  Flags = @('USER_SET') }
        }
        SinFlags = [bool]$SinFlags
        Ajustes = @{ 'global/window_animation_scale' = '1.0' }
        Noche = 'no'; Avion = 'disabled'
        Apps = @{ 'com.empresa.app' = ''; 'com.otra.app' = '' }
        Archivos = @{}
        Llamadas = New-Object System.Collections.Generic.List[string]
        SinLocale = [bool]$SinLocale; SinAvion = [bool]$SinAvion; TemaBloqueado = [bool]$TemaBloqueado; SinEscribir = [bool]$SinEscribir
        Props = [ordered]@{
            'ro.product.manufacturer' = 'Google'; 'ro.product.model' = 'sdk_gphone64_x86_64'
            'ro.build.version.release' = '14'; 'ro.build.version.sdk' = '34'; 'ro.product.cpu.abi' = 'x86_64'
            'ro.build.fingerprint' = 'google/sdk_gphone64_x86_64/emu64xa:14/UE1A.230829.036/10940237:userdebug/dev-keys'
            'ro.product.locale' = 'es-ES'; 'ro.kernel.qemu' = '1'; 'ro.serialno' = 'SERIE-PRIVADA-123'
        }
        Pids = @{ 'com.empresa.app' = '4321' }
        # La bateria de verdad (85%, cargando) y lo que se le haya forzado.
        Bateria = @{ Real = 85; Nivel = 85; Parada = $false; Cargador = $true }
    }
}
function Invoke-TelefonoFalso {
    param([string[]]$Argumentos)
    # La capa de Windows (\" -> ") y adb juntando con espacios, como en el de verdad.
    $linea = (@($Argumentos) | ForEach-Object { $_ -replace '\\"', '"' }) -join ' '
    $script:Tel.Llamadas.Add($linea)
    $t = @(Split-ShTelefono $linea)
    $tel = $script:Tel
    switch ($t[0]) {
        'settings' {
            $k = "$($t[2])/$($t[3])"
            if ($t[1] -eq 'get') { if ($tel.Ajustes.ContainsKey($k)) { return $tel.Ajustes[$k] }; return 'null' }
            if ($t[1] -eq 'put') { $tel.Ajustes[$k] = $t[4]; return '' }
            if ($t[1] -eq 'delete') { $tel.Ajustes.Remove($k); return 'Deleted 1 rows' }
        }
        'cmd' {
            if ($t[1] -eq 'uimode' -and $t[2] -eq 'night') {
                if ($t.Count -gt 3 -and -not $tel.TemaBloqueado -and @('yes', 'no', 'auto') -contains $t[3]) { $tel.Noche = $t[3] }
                return "Night mode: $($tel.Noche)"
            }
            if ($t[1] -eq 'connectivity' -and $t[2] -eq 'airplane-mode') {
                if ($tel.SinAvion) { return "Unknown command: airplane-mode" }
                if ($t.Count -gt 3) { $tel.Avion = $(if ($t[3] -eq 'enable') { 'enabled' } else { 'disabled' }); return '' }
                return $tel.Avion
            }
            if ($t[1] -eq 'locale') {
                if ($tel.SinLocale) { return "cmd: Can't find service: locale" }
                $app = $t[3]
                if (-not $tel.Apps.ContainsKey($app)) { return "Unknown package $app for userId 0" }
                if ($t[2] -eq 'get-app-locales') { return "Locales for $app for user 0 are [$($tel.Apps[$app])]" }
                if ($t[2] -eq 'set-app-locales') { $tel.Apps[$app] = $(if ($t.Count -gt 5 -and $t[4] -eq '--locales') { $t[5] } else { '' }); return '' }
            }
        }
        'cat' { if ($tel.Archivos.ContainsKey($t[1])) { return $tel.Archivos[$t[1]] }; return "cat: $($t[1]): No such file or directory" }
        'rm' { $tel.Archivos.Remove($t[2]); return '' }
        'printf' {
            $i = [array]::IndexOf($t, '<>>')
            if ($tel.SinEscribir) { return "/system/bin/sh: can't create $($t[$i + 1]): Permission denied" }
            $tel.Archivos[$t[$i + 1]] = (($t[2..($i - 1)] | ForEach-Object { "$_`n" }) -join '')
            return ''
        }
        'getprop' { return (($tel.Props.Keys | ForEach-Object { "[$_]: [$($tel.Props[$_])]" }) -join "`n") }
        'wm' { if ($t[1] -eq 'size') { return 'Physical size: 1080x2400' }; return "Physical density: 420`nOverride density: 480" }
        'pidof' { if ($tel.Pids.ContainsKey($t[1])) { return $tel.Pids[$t[1]] }; return '' }
        'dumpsys' {
            if ($t[1] -eq 'battery') {
                # Como BatteryService: set/unplug paran las lecturas de verdad hasta reset.
                $b = $tel.Bateria
                if ($t[2] -eq 'set' -and $t[3] -eq 'level') { $b.Nivel = [int]$t[4]; $b.Parada = $true; return '' }
                if ($t[2] -eq 'unplug') { $b.Cargador = $false; $b.Parada = $true; return '' }
                if ($t[2] -eq 'reset') { $b.Nivel = $b.Real; $b.Cargador = $true; $b.Parada = $false; return '' }
                return "Current Battery Service state:`n$(if ($b.Parada) { "  (UPDATES STOPPED -- use 'reset' to restart)`n" })  AC powered: $(if ($b.Cargador) { 'true' } else { 'false' })`n  USB powered: false`n  level: $($b.Nivel)`n  scale: 100`n"
            }
            $app = $t[2]
            if (-not $tel.Apps.ContainsKey($app)) { return "Activity Resolver Table:`n  Non-Data Actions:`n" }
            # Como el de Android 14: lo que declara, los de instalacion, y por
            # usuario los que concede el usuario (el perfil de trabajo, otro).
            $runtime = ($tel.Permisos.Keys | ForEach-Object { "        ${_}: granted=$(([string]$tel.Permisos[$_].Concedido).ToLower()), flags=[ $($tel.Permisos[$_].Flags -join '|')]`n" }) -join ''
            return "Packages:`n  Package [$app] (5c1a2b):`n    userId=10123`n    versionCode=42 minSdk=26 targetSdk=34`n    versionName=1.4.2`n" +
                   "    firstInstallTime=2026-12-09 09:58:11`n    lastUpdateTime=2026-12-09 10:01:00`n" +
                   "    requested permissions:`n$(($tel.Pedidos | ForEach-Object { "      $_`n" }) -join '')" +
                   "    install permissions:`n      android.permission.INTERNET: granted=true`n" +
                   "    User 0: ceDataInode=8812 installed=true hidden=false suspended=false stopped=false`n      gids=[3003]`n      runtime permissions:`n$runtime" +
                   "    User 10: ceDataInode=9900 installed=true`n      runtime permissions:`n        android.permission.CAMERA: granted=true, flags=[ USER_SET ]`n" +
                   "Hidden system packages:`n  Package [$app] (77aa):`n    versionCode=1 minSdk=21 targetSdk=21`n    versionName=0.1`n"
        }
        'pm' {
            # Lo que dice PackageManagerShellCommand: nada si sale bien.
            $app = $t[2]; $p = $t[3]
            if (-not $tel.Apps.ContainsKey($app)) { return "Exception occurred while executing '$($t[1])':`njava.lang.IllegalArgumentException: Unknown package: $app" }
            if ($t[1] -eq 'clear-permission-flags' -and $tel.SinFlags) { return "Unknown command: clear-permission-flags" }
            if ($tel.Pedidos -notcontains $p) { return "Exception occurred while executing '$($t[1])':`njava.lang.SecurityException: Package $app has not requested permission $p" }
            if (-not $tel.Permisos.Contains($p)) { return "Exception occurred while executing '$($t[1])':`njava.lang.SecurityException: Permission $p requested by $app is not a changeable permission type" }
            if ($t[1] -eq 'grant') { $tel.Permisos[$p].Concedido = $true; return '' }
            if ($t[1] -eq 'revoke') { $tel.Permisos[$p].Concedido = $false; return '' }
            if ($t[1] -eq 'clear-permission-flags') {
                $quitar = @($t[4..($t.Count - 1)] | ForEach-Object { $_.ToUpper() -replace '-', '_' })
                $tel.Permisos[$p].Flags = @($tel.Permisos[$p].Flags | Where-Object { $quitar -notcontains $_ })
                return ''
            }
        }
    }
    return "/system/bin/sh: $($t[0]): inaccessible or not found"
}
Describe "Ajustes del telefono para probar (opcion 68)" {

    $arch = '/data/local/tmp/criisdevkit-ajustes.txt'
    function Pedido { param([hashtable]$P) $q = @{} + $P; $paq = $q['Paquete']; $q.Remove('Paquete'); (Get-AndroidAjustesPedidos -Pedido $q -Paquete $paq).Cambios }

    Context "lo que se pide, antes de tocar el telefono" {
        It "cada ajuste, en lo que entiende Android" {
            $c = Pedido @{ Tema = 'oscuro'; Letra = '1,3'; Red = 'no'; Animaciones = 'no'; Idioma = 'es_ES, en'; Paquete = 'com.empresa.app' }
            (@($c.Keys | ForEach-Object { "$_=$($c[$_])" }) -join ' ') |
                Should Be 'tema=yes letra=1.3 red=enabled anim.window_animation_scale=0 anim.transition_animation_scale=0 anim.animator_duration_scale=0 idioma:com.empresa.app=es-ES,en'
        }
        It "y los de volver: claro, auto, letra normal, con red, con animaciones, el idioma del telefono" {
            (Pedido @{ Tema = 'Claro' })['tema'] | Should Be 'no'
            (Pedido @{ Tema = 'auto' })['tema'] | Should Be 'auto'
            (Pedido @{ Letra = 'normal' })['letra'] | Should Be '1.0'
            (Pedido @{ Letra = '0.85' })['letra'] | Should Be '0.85'
            (Pedido @{ Red = 'si' })['red'] | Should Be 'disabled'
            (Pedido @{ Animaciones = 'si' })['anim.animator_duration_scale'] | Should Be '1'
            $c = Pedido @{ Idioma = 'sistema'; Paquete = 'com.empresa.app' }
            $c.Contains('idioma:com.empresa.app') | Should Be $true
            $c['idioma:com.empresa.app'] | Should Be ''
        }
        It "lo que no se entiende es un error y no se cambia nada" {
            $p = Get-AndroidAjustesPedidos -Pedido @{ Tema = 'negro'; Letra = '3'; Red = 'quizas'; Animaciones = 'pocas'; Idioma = 'espanol!' } -Paquete 'com.empresa.app'
            $p.Cambios.Count | Should Be 0
            ($p.Errores -join '|') | Should Match "^Tema: .*'negro'.*\|Letra: .*'3'.*\|Red: .*'quizas'.*\|Animaciones: .*'pocas'.*\|Idioma: .*'espanol!'"
            (Get-AndroidAjustesPedidos -Pedido @{ Letra = '0,4' }).Errores.Count | Should Be 1
            (Get-AndroidAjustesPedidos -Pedido @{ Letra = 'grande' }).Errores.Count | Should Be 1
        }
        It "el idioma sin saber de que app es un error" {
            (Get-AndroidAjustesPedidos -Pedido @{ Idioma = 'es' }).Errores[0] | Should Match 'no se sabe de que app'
        }
    }

    Context "lo que se elige en el menu (68)" {
        It "numeros, comas, 'i' y 'r'" {
            ((ConvertFrom-AndroidAjustesEleccion -Texto '1 6').Argumentos -join ' ') | Should Be '-Tema oscuro -Red no'
            ((ConvertFrom-AndroidAjustesEleccion -Texto '3,8').Argumentos -join ' ') | Should Be '-Letra 1.3 -Animaciones no'
            ((ConvertFrom-AndroidAjustesEleccion -Texto 'R').Argumentos -join ' ') | Should Be '-Restaurar'
            $e = ConvertFrom-AndroidAjustesEleccion -Texto '2 i'
            ($e.Argumentos -join ' ') | Should Be '-Tema claro'
            $e.PideIdioma | Should Be $true
            $v = ConvertFrom-AndroidAjustesEleccion -Texto ''
            "$($v.Argumentos.Count)|$($v.PideIdioma)|$($v.Error)" | Should Be '0|False|'
            ((ConvertFrom-AndroidAjustesEleccion -Texto '1 1').Argumentos -join ' ') | Should Be '-Tema oscuro'
        }
        It "dos que se contradicen, la 'r' con otras o algo que no existe: error" {
            (ConvertFrom-AndroidAjustesEleccion -Texto '1 2').Error | Should Match 'se contradicen'
            (ConvertFrom-AndroidAjustesEleccion -Texto '3 5').Error | Should Match 'se contradicen'
            (ConvertFrom-AndroidAjustesEleccion -Texto 'r 1').Error | Should Match 'va sola'
            (ConvertFrom-AndroidAjustesEleccion -Texto '1 x').Error | Should Be "No hay opcion 'x': elige numeros del 1 al 11, 'i', 'g' o 'r'."
        }
        It "cada numero del menu es un ajuste que el comando entiende" {
            foreach ($n in @((Get-AndroidAjustesMenuMapa).Keys)) {
                $a = @((ConvertFrom-AndroidAjustesEleccion -Texto "$n").Argumentos)
                $p = @{}; for ($i = 0; $i -lt $a.Count; $i += 2) { $p[$a[$i].TrimStart('-')] = $a[$i + 1] }
                $r = Get-AndroidAjustesPedidos -Pedido $p
                "$n|$($r.Errores.Count)|$($r.Cambios.Count -gt 0)" | Should Be "$n|0|True"
            }
        }
    }

    Context "con un telefono (de mentira)" {
        Mock Invoke-AndroidShell { Invoke-TelefonoFalso -Argumentos $Argumentos }

        It "cambia, apunta como estaba, y -Restaurar lo deja exactamente igual que al principio" {
            Nuevo-Telefono
            $inicio = ($script:Tel.Ajustes.Keys | Sort-Object | ForEach-Object { "$_=$($script:Tel.Ajustes[$_])" }) -join ';'
            $c = Pedido @{ Tema = 'oscuro'; Letra = '1.3'; Red = 'no'; Animaciones = 'no'; Idioma = 'ar'; Paquete = 'com.empresa.app' }
            $f = @(Set-AndroidAjustesPrueba -Adb 'adb' -Serie 'emulator-5554' -Cambios $c)
            $f.Count | Should Be 7
            @($f | Where-Object { -not $_.Ok }).Count | Should Be 0
            "$($script:Tel.Noche)|$($script:Tel.Ajustes['system/font_scale'])|$($script:Tel.Avion)|$($script:Tel.Ajustes['global/transition_animation_scale'])|$($script:Tel.Apps['com.empresa.app'])" |
                Should Be 'yes|1.3|enabled|0|ar'
            # Lo de antes, tal cual: 'null' es "nunca se toco" (y asi se devuelve).
            $script:Tel.Archivos[$arch] | Should Be "tema=no`nletra=null`nred=disabled`nanim.window_animation_scale=1.0`nanim.transition_animation_scale=null`nanim.animator_duration_scale=null`nidioma:com.empresa.app=`n"

            $r = @(Restore-AndroidAjustesPrueba -Adb 'adb' -Serie 'emulator-5554')
            $r.Count | Should Be 7
            @($r | Where-Object { -not $_.Ok }).Count | Should Be 0
            "$($script:Tel.Noche)|$($script:Tel.Avion)|$($script:Tel.Apps['com.empresa.app'])" | Should Be 'no|disabled|'
            # Lo que nunca se toco vuelve a no estar (borrado, no puesto a 1).
            (($script:Tel.Ajustes.Keys | Sort-Object | ForEach-Object { "$_=$($script:Tel.Ajustes[$_])" }) -join ';') | Should Be $inicio
            $script:Tel.Archivos.ContainsKey($arch) | Should Be $false
        }

        It "apunta ANTES de cambiar nada" {
            Nuevo-Telefono
            [void](Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'oscuro' }))
            $l = @($script:Tel.Llamadas)
            $apunta = [array]::IndexOf($l, @($l | Where-Object { $_ -like 'printf *' })[0])
            $cambia = [array]::IndexOf($l, "cmd uimode night 'yes'")
            $apunta | Should BeGreaterThan -1
            $cambia | Should BeGreaterThan $apunta
        }

        It "cambiar dos veces no pierde el de antes del kit" {
            Nuevo-Telefono
            [void](Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'oscuro' }))
            [void](Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'auto' }))
            $script:Tel.Archivos[$arch] | Should Be "tema=no`n"
            [void](Restore-AndroidAjustesPrueba -Adb 'adb' -Serie 's')
            $script:Tel.Noche | Should Be 'no'
        }

        It "lo que vuelve a quedar como estaba deja de estar apuntado" {
            Nuevo-Telefono
            [void](Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'oscuro'; Letra = '2' }))
            [void](Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'claro' }))
            $script:Tel.Archivos[$arch] | Should Be "letra=null`n"
            # La letra: 1 es lo mismo que "nunca se toco".
            [void](Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Letra = 'normal' }))
            $script:Tel.Archivos.ContainsKey($arch) | Should Be $false
        }

        It "si no se puede apuntar como estaba, no cambia nada" {
            Nuevo-Telefono -SinEscribir
            $f = @(Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'oscuro'; Red = 'no' }))
            @($f | Where-Object { $_.Ok }).Count | Should Be 0
            $f[0].Error | Should Match 'no se pudo apuntar'
            "$($script:Tel.Noche)|$($script:Tel.Avion)" | Should Be 'no|disabled'
            @($script:Tel.Llamadas | Where-Object { $_ -match "night 'yes'|airplane-mode enable" }).Count | Should Be 0
        }

        It "si el telefono no deja cambiarlo, se dice, y no queda apuntado como un cambio" {
            Nuevo-Telefono -TemaBloqueado
            $f = @(Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'oscuro' }))
            "$($f[0].Ok)|$($f[0].Error)" | Should Be 'False|el telefono no lo cambio'
            $script:Tel.Archivos.ContainsKey($arch) | Should Be $false
        }

        It "un Android viejo: el idioma y la red se explican, y lo demas se cambia igual" {
            Nuevo-Telefono -SinLocale -SinAvion
            $f = @(Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'oscuro'; Red = 'no'; Idioma = 'ar'; Paquete = 'com.empresa.app' }))
            ($f | ForEach-Object { "$($_.Clave)=$($_.Ok)" }) -join ' ' | Should Be 'tema=True red=False idioma:com.empresa.app=False'
            $f[1].Error | Should Match 'el 9 o mas nuevo'
            $f[2].Error | Should Match 'llego en el 13'
            # Es "este Android no lo tiene": el comando lo dice una vez, con la salida.
            ($f | ForEach-Object { [bool]$_.Viejo }) -join ' ' | Should Be 'False True True'
            $script:Tel.Archivos[$arch] | Should Be "tema=no`n"
        }

        It "-Restaurar: lo que no vuelve sigue apuntado; el idioma de una app que ya no esta cuenta como hecho" {
            Nuevo-Telefono
            [void](Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'oscuro'; Idioma = 'ar'; Paquete = 'com.otra.app' }))
            $script:Tel.TemaBloqueado = $true
            $script:Tel.Apps.Remove('com.otra.app')
            $r = @(Restore-AndroidAjustesPrueba -Adb 'adb' -Serie 's')
            ($r | ForEach-Object { "$($_.Clave)=$($_.Ok)" }) -join ' ' | Should Be 'tema=False idioma:com.otra.app=True'
            $script:Tel.Archivos[$arch] | Should Be "tema=no`n"
        }

        It "sin nada apuntado, -Restaurar no toca ningun ajuste" {
            Nuevo-Telefono
            @(Restore-AndroidAjustesPrueba -Adb 'adb' -Serie 's').Count | Should Be 0
            @($script:Tel.Llamadas | Where-Object { $_ -notmatch '^cat ' }).Count | Should Be 0
        }

        It "como esta: lo que cambio el kit sale con el de antes, las animaciones juntas, y el idioma de otras apps tambien" {
            Nuevo-Telefono
            [void](Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Tema = 'oscuro'; Animaciones = 'no'; Idioma = 'fr'; Paquete = 'com.otra.app' }))
            $e = @(Get-AndroidAjustesEstado -Adb 'adb' -Serie 's' -Paquete 'com.empresa.app')
            ($e | ForEach-Object { "$($_.Nombre)=$($_.Valor)<$($_.Antes)>" }) -join ' | ' |
                Should Be 'Tema=oscuro<claro> | Letra=normal<> | Red=si<> | Animaciones=no<si> | Bateria=la de verdad<> | Ubicacion=<> | Idioma de la app=el del telefono<> | Idioma de com.otra.app=fr<el del telefono>'
            # La app de -Paquete, aunque tambien este apuntada, sale una vez.
            [void](Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios (Pedido @{ Idioma = 'ar'; Paquete = 'com.empresa.app' }))
            (@(Get-AndroidAjustesEstado -Adb 'adb' -Serie 's' -Paquete 'com.empresa.app' | Where-Object { $_.Nombre -like 'Idioma*' } | ForEach-Object { "$($_.Nombre)=$($_.Valor)" }) -join ' | ') |
                Should Be 'Idioma de la app=ar | Idioma de com.otra.app=fr'
        }

        It "como esta, en un Android viejo: lo que no se puede leer sale con su porque" {
            Nuevo-Telefono -SinLocale
            $e = @(Get-AndroidAjustesEstado -Adb 'adb' -Serie 's' -Paquete 'com.empresa.app')
            $i = @($e | Where-Object { $_.Nombre -eq 'Idioma de la app' })[0]
            "$($i.Valor)|$($i.Error)|$($i.Viejo)" | Should Match '^\|.*llego en el 13.*\|True$'
            @($e | Where-Object { $_.Viejo }).Count | Should Be 1
        }
    }

    It "de lo apuntado solo cuentan los ajustes conocidos (un error de cat, o basura, no)" {
        # Una clave desconocida llegaria a Write-AndroidAjuste, que se niega:
        # -Restaurar se cortaria a medias.
        # Un idioma sin app tampoco es un ajuste; y si una clave sale dos veces,
        # vale la primera.
        $g = ConvertFrom-AndroidAjustesGuardados -Texto "cat: /data/local/tmp/x: No such file or directory`nPATH=/system/bin`ntema=no`nidioma:=ar`nidioma:com.empresa.app=`ntema=yes`n"
        (@($g.Keys | ForEach-Object { "$_=$($g[$_])" }) -join ' ') | Should Be 'tema=no idioma:com.empresa.app='
    }

    It "el menu (68) usa la misma eleccion que se prueba aqui" {
        $menu = Get-TextoDelMenu
        $menu | Should Match "Nueva 68 [^\r\n]*\{ Read-OpcionAjustesAndroid \}"
        $menu | Should Match "function Read-OpcionAjustesAndroid \{[\s\S]*?Get-AndroidAjustesMenu[\s\S]*?\`$el = ConvertFrom-AndroidAjustesEleccion -Texto"
    }

    Context "la tabla de ajustes" {
        Mock Invoke-AndroidShell { Invoke-TelefonoFalso -Argumentos $Argumentos }

        It "las claves que se apuntan en el telefono no cambian (lo ya apuntado se puede deshacer)" {
            (@($AndroidAjustes | ForEach-Object { Get-AndroidAjusteClaves -Fila $_ -Paquete 'com.x' }) -join ' ') |
                Should Be 'tema letra red anim.window_animation_scale anim.transition_animation_scale anim.animator_duration_scale bateria ubicacion idioma:com.x'
        }

        It "cada ajuste tiene su parametro en Start-AndroidSettings, y no sobra ninguno" {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-KitScript -Nombre 'Start-AndroidSettings.ps1'), [ref]$null, [ref]$null)
            $params = @($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
            $deAjuste = @($params | Where-Object { @('Restaurar', 'Paquete', 'Path', 'Usb', 'Serie') -notcontains $_ })
            (@($deAjuste | Sort-Object) -join ' ') | Should Be (@($AndroidAjustes | ForEach-Object { $_.Param } | Sort-Object) -join ' ')
        }

        It "con -Idioma y sin -Paquete, la app sale del proyecto ANTES de comprobar lo pedido" {
            # Si no, "-Idioma ar" a secas diria que no se sabe de que app.
            (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidSettings.ps1') -Raw) |
                Should Match "\`$_\.Clase -eq 'locale' -and \`$pide\.ContainsKey\(\`$_\.Param\)[^\r\n]*IsNullOrWhiteSpace\(\`$Paquete\)[\s\S]*?\`$Paquete = Get-AndroidPaqueteDelProyecto -Path \`$Path[\s\S]*?\`$pedido = Get-AndroidAjustesPedidos -Pedido \`$pide -Paquete \`$Paquete"
        }

        It "anadir un ajuste es anadir una fila: se entiende, se cambia, se ensena, se deshace y sale en el menu" {
            $antes = $script:AndroidAjustes
            try {
                # Un ajuste que no existe (mostrar los toques en pantalla), solo en la tabla.
                $script:AndroidAjustes = @($antes) + [PSCustomObject]@{
                    Id = 'toques'; Nombre = 'Toques'; Param = 'Toques'; Clase = 'setting'; Ns = 'system'; Settings = @('show_touches')
                    Valores = [ordered]@{ no = '0'; si = '1' }; PorDefecto = '0'; Mixto = 'a medias'; Ayuda = 'no o si'
                    Menu = [ordered]@{ '12' = @('si', 'ver los toques') }
                }
                Nuevo-Telefono
                $p = Get-AndroidAjustesPedidos -Pedido @{ Toques = 'SI' }
                (@($p.Cambios.Keys | ForEach-Object { "$_=$($p.Cambios[$_])" }) -join ' ') | Should Be 'toques=1'
                $f = @(Set-AndroidAjustesPrueba -Adb 'adb' -Serie 's' -Cambios $p.Cambios)
                "$($f[0].Ok)|$($script:Tel.Ajustes['system/show_touches'])|$($script:Tel.Archivos[$arch])" | Should Be "True|1|toques=null`n"
                $e = @(Get-AndroidAjustesEstado -Adb 'adb' -Serie 's' | Where-Object { $_.Nombre -eq 'Toques' })[0]
                "$($e.Valor)|$($e.Antes)" | Should Be 'si|no'
                (ConvertFrom-AndroidAjustesEleccion -Texto '12').Argumentos -join ' ' | Should Be '-Toques si'
                (ConvertFrom-AndroidAjustesEleccion -Texto '13').Error | Should Match 'del 1 al 12,'
                @(Get-AndroidAjustesMenu) -join "`n" | Should Match '12 ver los toques'
                @(Restore-AndroidAjustesPrueba -Adb 'adb' -Serie 's')[0].Ok | Should Be $true
                $script:Tel.Ajustes.ContainsKey('system/show_touches') | Should Be $false
                (Get-AndroidAjustesPedidos -Pedido @{ Toques = 'a ratos' }).Errores[0] | Should Be "Toques: no o si; no 'a ratos'."
            }
            finally { $script:AndroidAjustes = $antes }
        }

        It "el menu ensena lo de la tabla" {
            $l = @(Get-AndroidAjustesMenu)
            $l[0] | Should Be '     1 tema oscuro      2 tema claro'
            $l[1] | Should Match '^     3 letra grande\s+4 letra la mas grande\s+5 letra normal$'
            ($l -contains '     10 bateria baja (15%)  11 bateria de verdad') | Should Be $true
            $l[-2] | Should Match '^     i idioma de la app\s+g ubicacion GPS \(emulador\)$'
            $l[-1] | Should Match '^     r dejarlo todo como estaba\s+Intro: solo ver como esta$'
        }
    }

    Context "la bateria y la ubicacion" {
        Mock Invoke-AndroidShell { Invoke-TelefonoFalso -Argumentos $Argumentos }
        # La consola del emulador: apunta lo que se le pide (geo fix).
        Mock Invoke-AndroidEmu { $script:Tel.Llamadas.Add('emu ' + ($Argumentos -join ' ')); 'OK' }

        It "lo que se pide: un nivel (con o sin %) o 'real'; latitud,longitud o 'fabrica'; lo demas, error" {
            (Pedido @{ Bateria = '15%' })['bateria'] | Should Be '15'
            (Pedido @{ Bateria = 'REAL' })['bateria'] | Should Be 'real'
            (Pedido @{ Ubicacion = ' 19.4326 , -99.1332 ' })['ubicacion'] | Should Be '19.4326,-99.1332'
            (Pedido @{ Ubicacion = 'fabrica' })['ubicacion'] | Should Be $AndroidUbicacionFabrica
            foreach ($mal in @(@{ Bateria = '101' }, @{ Bateria = 'baja' }, @{ Ubicacion = '19,43,-99,13' }, @{ Ubicacion = '95,10' }, @{ Ubicacion = 'Madrid' })) {
                @((Get-AndroidAjustesPedidos -Pedido $mal).Errores).Count | Should Be 1
            }
        }

        It "en el menu: 10 y 11 la bateria; g pregunta la ubicacion" {
            ((ConvertFrom-AndroidAjustesEleccion -Texto '10').Argumentos -join ' ') | Should Be '-Bateria 15'
            $e = ConvertFrom-AndroidAjustesEleccion -Texto '11 g'
            "$($e.Argumentos -join ' ')|$($e.PideUbicacion)|$($e.PideIdioma)" | Should Be '-Bateria real|True|False'
        }

        It "la bateria: un nivel sin cargador; se ve; -Restaurar la deja leyendo la de verdad" {
            Nuevo-Telefono
            $f = @(Set-AndroidAjustesPrueba -Adb 'adb' -Serie 'emulator-5554' -Cambios (Pedido @{ Bateria = '15' }))
            "$($f[0].Ok)|$($script:Tel.Bateria.Nivel)|$($script:Tel.Bateria.Cargador)|$($script:Tel.Archivos[$arch])" | Should Be "True|15|False|bateria=real`n"
            $e = @(Get-AndroidAjustesEstado -Adb 'adb' -Serie 'emulator-5554' | Where-Object { $_.Nombre -eq 'Bateria' })[0]
            "$($e.Valor)|$($e.Antes)" | Should Be '15%, sin cargador|la de verdad'
            @(Restore-AndroidAjustesPrueba -Adb 'adb' -Serie 'emulator-5554')[0].Ok | Should Be $true
            "$($script:Tel.Bateria.Parada)|$($script:Tel.Bateria.Nivel)|$($script:Tel.Archivos.ContainsKey($arch))" | Should Be 'False|85|False'
        }

        It "la ubicacion: geo fix con la LONGITUD primero, se apunta, y -Restaurar vuelve a la de fabrica" {
            Nuevo-Telefono
            $f = @(Set-AndroidAjustesPrueba -Adb 'adb' -Serie 'emulator-5554' -Cambios (Pedido @{ Ubicacion = '19.4326,-99.1332' }))
            $f[0].Ok | Should Be $true
            ($script:Tel.Llamadas -contains 'emu geo fix -99.1332 19.4326') | Should Be $true
            "$($script:Tel.Archivos[$AndroidUbicacionArchivo])|$($script:Tel.Archivos[$arch])" | Should Be "19.4326,-99.1332`n|ubicacion=fabrica`n"
            $e = @(Get-AndroidAjustesEstado -Adb 'adb' -Serie 'emulator-5554' | Where-Object { $_.Nombre -eq 'Ubicacion' })[0]
            "$($e.Valor)|$($e.Antes)" | Should Be '19.4326,-99.1332|la de fabrica del emulador'
            @(Restore-AndroidAjustesPrueba -Adb 'adb' -Serie 'emulator-5554')[0].Ok | Should Be $true
            ($script:Tel.Llamadas -contains 'emu geo fix -122.084 37.4219983') | Should Be $true
            "$($script:Tel.Archivos.ContainsKey($AndroidUbicacionArchivo))|$($script:Tel.Archivos.ContainsKey($arch))" | Should Be 'False|False'
        }

        It "en un movil de verdad la ubicacion no se puede: lo dice, no la apunta y no toca el emulador" {
            Nuevo-Telefono
            $f = @(Set-AndroidAjustesPrueba -Adb 'adb' -Serie 'ABC123' -Cambios (Pedido @{ Ubicacion = '19.4326,-99.1332' }))
            "$($f[0].Ok)|$($f[0].Error)" | Should Match '^False\|solo en el emulador'
            $script:Tel.Archivos.ContainsKey($arch) | Should Be $false
            @($script:Tel.Llamadas | Where-Object { $_ -like 'emu *' }).Count | Should Be 0
        }

        It "como se ensenan" {
            Format-AndroidAjuste -Tipo bateria -Valores @{ bateria = 'real' } | Should Be 'la de verdad'
            Format-AndroidAjuste -Tipo bateria -Valores @{ bateria = '5' } | Should Be '5%, sin cargador'
            Format-AndroidAjuste -Tipo ubicacion -Valores @{ ubicacion = 'fabrica' } | Should Be 'la de fabrica del emulador'
            Format-AndroidAjuste -Tipo ubicacion -Valores @{ ubicacion = '40.4168,-3.7038' } | Should Be '40.4168,-3.7038'
        }
    }

    Context "como se ensena cada valor" {
        It "letra, tema y animaciones a medias" {
            Format-AndroidAjuste -Tipo letra -Valores @{ letra = 'null' } | Should Be 'normal'
            Format-AndroidAjuste -Tipo letra -Valores @{ letra = '1.30' } | Should Be 'x1.3'
            Format-AndroidAjuste -Tipo letra -Valores @{ letra = '0.85' } | Should Be 'x0.85'
            Format-AndroidAjuste -Tipo tema -Valores @{ tema = 'custom_bedtime' } | Should Be 'programado'
            Format-AndroidAjuste -Tipo red -Valores @{ red = 'enabled' } | Should Be 'no (modo avion)'
            Format-AndroidAjuste -Tipo animaciones -Valores @{ a = '0.5'; b = '0'; c = '0' } | Should Be 'a otra velocidad'
            Format-AndroidAjuste -Tipo animaciones -Valores @{ a = 'null'; b = '1'; c = '1.0' } | Should Be 'si'
        }
    }

    Context "lo que llega al telefono, pasando de verdad por Windows" {
        $exe = Join-Path $RaizTmp 'adb-falso\adb.exe'
        New-Item -ItemType Directory -Path (Split-Path -Parent $exe) -Force | Out-Null
        if (-not (Test-Path -LiteralPath $exe)) {
            Add-Type -OutputAssembly $exe -OutputType ConsoleApplication -TypeDefinition @'
public static class AdbFalso { public static void Main(string[] a) { foreach (var x in a) System.Console.WriteLine("ARG<" + x + ">"); } }
'@
        }
        $script:Enviado = $null
        Mock Invoke-AndroidShell { if ($Argumentos[0] -eq 'printf') { $script:Enviado = $Argumentos }; return '' }
        function Recibido { param([string[]]$Args_)
            $o = (Invoke-NativeCommand -FilePath $exe -Arguments (@('-s', 'emulator-5554', 'shell') + $Args_) -Quiet).Output
            $a = @([regex]::Matches($o, 'ARG<(.*?)>\r?\n') | ForEach-Object { $_.Groups[1].Value })
            Split-ShTelefono (($a | Select-Object -Skip 3) -join ' ')
        }

        It "lo apuntado llega como un printf con su > (y no como texto)" {
            $g = [ordered]@{ 'tema' = 'no'; 'idioma:com.empresa.app' = '' }
            [void](Save-AndroidAjustesGuardados -Adb 'adb' -Serie 's' -Guardados $g)
            ((Recibido $script:Enviado) -join '|') | Should Be 'printf|%s\n|tema=no|idioma:com.empresa.app=|<>>|/data/local/tmp/criisdevkit-ajustes.txt'
        }
    }

    It "lo que no se entiende se dice y sale con 1, sin llegar a adb; y -Letra 1,3 llega entera" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-AndroidSettings.ps1') -Tema negro -Letra '1,3' 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match 'Tema: oscuro, claro o auto'
        $o | Should Not Match 'Letra:'
        $o | Should Not Match 'No esta adb'
    }

    It "-Restaurar va solo" {
        $env:CRIISDEVKIT_NOLOG = '1'
        $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-AndroidSettings.ps1') -Restaurar -Tema oscuro 2>&1 | Out-String
        $LASTEXITCODE | Should Be 1
        $o | Should Match '-Restaurar va solo'
    }
}

Describe "Informe de la app para un ticket (opcion 64)" {

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $utf8 = New-Object System.Text.UTF8Encoding($false)

    # Un registro como el de "logcat -d -v threadtime -b main,system,crash": la
    # app en un proceso viejo (3999, que el sistema dice que arranco y murio),
    # un crash en otro (4100) con una linea del sistema EN MEDIO de su traza
    # (pasa al mezclar buffers), la app abierta ahora (4321), otra app que se
    # llama casi igual, y secretos que no deben salir.
    $logTodo = @(
        '--------- beginning of main'
        '12-09 10:00:00.000   500   520 I ActivityManager: Start proc 3999:com.empresa.app/u0a80 for activity {com.empresa.app/com.empresa.app.MainActivity}'
        '12-09 10:00:01.000  3999  3999 D MainActivity: arranque viejo'
        '12-09 10:00:02.000   777   777 I OtraApp: soy com.empresa.app2, no la tuya'
        '12-09 10:00:03.000  3999  4010 D OkHttp: Authorization: Bearer eyJhbGciOi.secreto'
        '12-09 10:00:04.000   500   520 I ActivityManager: Process com.empresa.app (pid 3999) has died: fg TOP'
        '12-09 10:01:00.000  4100  4100 E AndroidRuntime: FATAL EXCEPTION: main'
        '12-09 10:01:00.000   500   530 W ActivityTaskManager:   Force finishing activity com.empresa.app/.MainActivity'
        '12-09 10:01:00.000  4100  4100 E AndroidRuntime: Process: com.empresa.app, PID: 4100'
        "12-09 10:01:00.000  4100  4100 E AndroidRuntime: java.lang.IllegalStateException: Configuraci$([char]0xF3)n rota"
        '12-09 10:01:00.000  4100  4100 E AndroidRuntime: 	at com.empresa.app.MainActivity.onCreate(MainActivity.kt:42)'
        '12-09 10:01:00.000  4100  4100 E AndroidRuntime: Caused by: java.io.IOException: http://usuario:clave@api.empresa/datos'
        '12-09 10:02:00.000  4321  4321 I MainActivity: ahora si'
        '12-09 10:02:01.000   888   888 I Otra: http://usuario:clave@proxy.empresa:8080 y Cookie: sesion=abc123'
        '12-09 10:02:02.000   500   520 I ActivityTaskManager: Displayed com.empresa.app/.MainActivity: +350ms'
    ) -join "`n"
    # El buffer de crash solo: ahi la traza va seguida.
    $logCrash = (@('--------- beginning of crash') + @($logTodo -split "`n" | Where-Object { $_ -match ' 4100 E AndroidRuntime: ' })) -join "`n"
    $png = [byte[]](0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0xFF)

    function Leer-Zip {
        param([string]$Zip)
        $z = [IO.Compression.ZipFile]::OpenRead($Zip)
        try {
            $d = [ordered]@{}
            # Por orden de bytes: Sort-Object ordena segun el idioma y se salta el guion.
            $nombres = [string[]]@($z.Entries | ForEach-Object { $_.FullName }); [Array]::Sort($nombres, [StringComparer]::Ordinal)
            foreach ($e in @($nombres | ForEach-Object { $z.GetEntry($_) })) {
                $r = New-Object IO.StreamReader($e.Open(), [Text.Encoding]::UTF8)
                try { $d[$e.FullName] = $r.ReadToEnd() } finally { $r.Dispose() }
            }
            return $d
        }
        finally { $z.Dispose() }
    }

    Context "lo que se lee del telefono" {
        It "getprop, con valores con espacios o vacios" {
            $p = ConvertFrom-Getprop -Texto "[ro.product.model]: [Pixel 7 Pro]`r`n[persist.sys.locale]: []`n[ro.build.version.sdk]: [34]`nbasura"
            "$($p['ro.product.model'])|$($p['persist.sys.locale'])|$($p['ro.build.version.sdk'])|$($p.Count)" | Should Be 'Pixel 7 Pro||34|3'
        }
        It "dumpsys package: el primer bloque de la app, no el de la version de sistema que hay debajo" {
            Nuevo-Telefono
            $a = ConvertFrom-DumpsysPackage -Texto (Invoke-TelefonoFalso -Argumentos @('dumpsys', 'package', 'com.empresa.app')) -Paquete 'com.empresa.app'
            "$($a.Version)|$($a.Codigo)|$($a.MinSdk)|$($a.TargetSdk)|$($a.Instalada)|$($a.Actualizada)" | Should Be '1.4.2|42|26|34|2026-12-09 09:58:11|2026-12-09 10:01:00'
            ConvertFrom-DumpsysPackage -Texto "Activity Resolver Table:`n" -Paquete 'com.empresa.app' | Should BeNullOrEmpty
        }
        It "dumpsys package: un dato que falta en el bloque de la app no se coge del de debajo" {
            $t = "Packages:`n  Package [com.x] (1):`n    versionCode=5`n  Package [com.x] (2):`n    versionCode=1`n    versionName=0.1`n"
            $a = ConvertFrom-DumpsysPackage -Texto $t -Paquete 'com.x'
            "$($a.Codigo)|$($a.Version)" | Should Be '5|'
        }
        It "un emulador se reconoce por su serie o por sus propiedades (conectado como localhost:5555)" {
            Mock Invoke-AndroidShell { Invoke-TelefonoFalso -Argumentos $Argumentos }
            Nuevo-Telefono; $script:Tel.Props.Remove('ro.kernel.qemu')
            (Get-AndroidInformeDatos -Adb 'adb' -Serie 'emulator-5554').Emulador | Should Be $true
            (Get-AndroidInformeDatos -Adb 'adb' -Serie 'R58M123ABC').Emulador | Should Be $false
            $script:Tel.Props['ro.boot.qemu'] = '1'
            (Get-AndroidInformeDatos -Adb 'adb' -Serie 'localhost:5555').Emulador | Should Be $true
            $script:Tel.Props.Remove('ro.boot.qemu'); $script:Tel.Props['ro.kernel.qemu'] = '1'
            (Get-AndroidInformeDatos -Adb 'adb' -Serie 'localhost:5555').Emulador | Should Be $true
        }
        It "wm size / density: la de fabrica, y la cambiada si la hay" {
            ConvertFrom-WmSalida -Texto 'Physical size: 1080x2400' | Should Be '1080x2400'
            ConvertFrom-WmSalida -Texto "Physical density: 420`r`nOverride density: 480" -Unidad ' dpi' | Should Be '480 dpi (de fabrica 420 dpi)'
            ConvertFrom-WmSalida -Texto "Physical density: 420`nOverride density: 420" -Unidad ' dpi' | Should Be '420 dpi'
            ConvertFrom-WmSalida -Texto 'error' | Should BeNullOrEmpty
        }
    }

    Context "lo de la app dentro del registro entero" {
        It "sus procesos (los de ahora, los que arrancaron y el del crash) y lo que la nombra; ni otras apps ni la que se llama casi igual" {
            $l = @(Select-LogcatApp -Texto $logTodo -Paquete 'com.empresa.app' -Pids @(4321))
            # El proceso de cada linea y el principio de su mensaje.
            ($l | ForEach-Object { $msg = ($_ -split ': ', 2)[1].Trim(); ($_ -split '\s+')[2] + ':' + $msg.Substring(0, [Math]::Min(10, $msg.Length)) }) -join ' | ' |
                Should Be '500:Start proc | 3999:arranque v | 3999:Authorizat | 500:Process co | 4100:FATAL EXCE | 500:Force fini | 4100:Process: c | 4100:java.lang. | 4100:at com.emp | 4100:Caused by: | 4321:ahora si | 500:Displayed '
        }
        It "sin -Pids, la abierta ahora no se reconoce (no hay otra forma de saberlo)" {
            @(Select-LogcatApp -Texto $logTodo -Paquete 'com.empresa.app' | Where-Object { $_ -match 'ahora si' }).Count | Should Be 0
        }
    }

    It "se enmascaran las claves de URL y las cabeceras Authorization y Cookie; lo demas no" {
        $t = Protect-AndroidInformeTexto -Texto "a`nD OkHttp: Authorization: Bearer eyJ.abc`nD OkHttp: authorization: basic dXNlcjpwYXNz`nI x: http://usuario:clave@proxy:8080/ruta`nD OkHttp: Set-Cookie: sesion=abc; Path=/`nI normal: nada que ver"
        $t | Should Be "a`nD OkHttp: Authorization: Bearer ***`nD OkHttp: authorization: basic ***`nI x: http://usuario:***@proxy:8080/ruta`nD OkHttp: Set-Cookie: ***`nI normal: nada que ver"
    }

    It "donde se guarda: junto a los informes, por la app y la fecha; o donde se diga" {
        $h = [datetime]'2026-12-09 10:15:02'
        Get-AndroidInformeFile -Paquete 'com.empresa.app' -BaseDir 'C:\inf' -Ahora $h | Should Be 'C:\inf\android-com.empresa.app-20261209-101502.zip'
        Get-AndroidInformeFile -BaseDir 'C:\inf' -Ahora $h | Should Be 'C:\inf\android-20261209-101502.zip'
        Get-AndroidInformeFile -Salida '"D:\tickets"' -Paquete 'com.x' -Ahora $h | Should Be 'D:\tickets\android-com.x-20261209-101502.zip'
        Get-AndroidInformeFile -Salida 'D:\tickets\4821.zip' -Paquete 'com.x' | Should Be 'D:\tickets\4821.zip'
        # Sin -BaseDir, la carpeta de los informes ($KitInformesDir: aqui, una temporal).
        (Get-AndroidInformeFile -Ahora $h) | Should Be ([IO.Path]::Combine($KitInformesDir, 'android-20261209-101502.zip'))
    }

    It "en la carpeta de los informes se quedan los 20 ultimos (de cualquier app); lo demas, y lo abierto, no se toca" {
        $inf = Join-Path $RaizTmp 'informes'
        New-Item -ItemType Directory -Path $inf -Force | Out-Null
        $hace = (Get-Date).AddDays(-60)
        foreach ($i in 1..23) {
            $f = Join-Path $inf $(if ($i % 3) { "android-com.app$($i % 2)-202610{0:00}-120000.zip" -f $i } else { "android-202610{0:00}-120000.zip" -f $i })
            [IO.File]::WriteAllText($f, 'x'); [IO.File]::SetLastWriteTime($f, $hace.AddDays($i))
        }
        foreach ($n in 'android-notas.zip', 'doctor-20261001-120000.json', 'mio.zip') { $f = Join-Path $inf $n; [IO.File]::WriteAllText($f, 'x'); [IO.File]::SetLastWriteTime($f, $hace) }
        # El mas viejo, abierto (en otra ventana): se queda para la proxima.
        $abierto = [IO.File]::Open((Join-Path $inf 'android-com.app1-20261001-120000.zip'), 'Open', 'Read', 'Read')
        try { Remove-AndroidInformesViejos -Dir $inf | Should Be 2 }
        finally { $abierto.Dispose() }
        $quedan = @(Get-ChildItem -LiteralPath $inf | ForEach-Object { $_.Name })
        "$(@($quedan | Where-Object { $_ -match '^android-.*2026\d{4}-\d{6}\.zip$' }).Count)|$($quedan -contains 'android-com.app1-20261001-120000.zip')|$($quedan -contains 'android-com.app0-20261002-120000.zip')|$($quedan -contains 'android-20261003-120000.zip')" |
            Should Be '21|True|False|False'
        @('android-notas.zip', 'doctor-20261001-120000.json', 'mio.zip' | Where-Object { $quedan -contains $_ }).Count | Should Be 3
    }

    It "el informe (64) solo limpia la carpeta de los informes, no la que diga -Salida" {
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidReport.ps1') -Raw) |
            Should Match 'if \(\[string\]::IsNullOrWhiteSpace\(\$Salida\)\) \{ \[void\]\(Remove-AndroidInformesViejos\) \}'
    }

    Context "la salida de adb, byte a byte (con un .exe de verdad)" {
        # Escribe bytes que se romperian al pasar por texto (\r\n, 0xFF, una tilde
        # en UTF-8), y mucho por la salida de errores: si no se leyera a la vez,
        # se quedaria colgado. Con 'falla', solo un error y codigo 3. Con 'args',
        # dice que argumentos recibio.
        $exe = Join-Path $RaizTmp 'adb-bytes\adb.exe'
        New-Item -ItemType Directory -Path (Split-Path -Parent $exe) -Force | Out-Null
        if (-not (Test-Path -LiteralPath $exe)) {
            Add-Type -OutputAssembly $exe -OutputType ConsoleApplication -TypeDefinition @'
public static class AdbBytes {
    public static int Main(string[] a) {
        if (a.Length > 0 && a[0] == "falla") { System.Console.Error.Write("error: device offline"); return 3; }
        var o = System.Console.OpenStandardOutput();
        if (a.Length > 0 && a[0] == "args") { foreach (var x in a) { var b = System.Text.Encoding.UTF8.GetBytes("<" + x + ">"); o.Write(b, 0, b.Length); } o.Flush(); return 0; }
        System.Console.Error.Write(new string('e', 200000));
        var d = new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0xFF, 0xC3, 0xB3, 0x0A };
        for (int i = 0; i < 20000; i++) o.Write(d, 0, d.Length);
        o.Flush(); return 0;
    }
}
'@
        }
        It "los bytes llegan tal cual, aunque adb llene la salida de errores" {
            $f = Join-Path $RaizTmp 'adb-bytes\salida.bin'
            $r = Save-AdbSalida -Adb $exe -Argumentos @('-s', 'x', 'exec-out', 'screencap', '-p') -Destino $f
            "$($r.Ok)|$($r.Codigo)|$($r.Error.Length)" | Should Be 'True|0|200000'
            $b = [IO.File]::ReadAllBytes($f)
            $b.Length | Should Be (13 * 20000)
            (($b[0..12] | ForEach-Object { $_.ToString('X2') }) -join ' ') | Should Be '89 50 4E 47 0D 0A 1A 0A 00 FF C3 B3 0A'
        }
        It "si falla, dice el error y no deja un archivo a medias" {
            $f = Join-Path $RaizTmp 'adb-bytes\falla.bin'
            $r = Save-AdbSalida -Adb $exe -Argumentos @('falla') -Destino $f
            "$($r.Ok)|$($r.Codigo)|$($r.Error)" | Should Be 'False|3|error: device offline'
            Test-Path -LiteralPath $f | Should Be $false
        }
        It "un argumento con espacios llega entero" {
            $f = Join-Path $RaizTmp 'adb-bytes\args.bin'
            [void](Save-AdbSalida -Adb $exe -Argumentos @('args', 'C:\Mis informes\x.zip', 'b') -Destino $f)
            [IO.File]::ReadAllText($f) | Should Be '<args><C:\Mis informes\x.zip><b>'
        }
    }

    Context "el .zip, con un telefono (de mentira)" {
        Mock Invoke-AndroidShell { Invoke-TelefonoFalso -Argumentos $Argumentos }
        # Lo que adb sacaria byte a byte: el registro, el de crash o la foto.
        Mock Save-AdbSalida {
            $script:Pedidos += , ($Argumentos -join ' ')
            if ($Argumentos -contains 'screencap') { [IO.File]::WriteAllBytes($Destino, $png) }
            elseif ($Argumentos -contains 'crash' -and $Argumentos -notcontains 'main,system,crash') { [IO.File]::WriteAllText($Destino, $logCrash, $utf8) }
            else { [IO.File]::WriteAllText($Destino, $logTodo, $utf8) }
            [PSCustomObject]@{ Ok = $true; Codigo = 0; Error = '' }
        }
        Mock Save-AndroidBugreport { [IO.File]::WriteAllText($Destino, 'PK falso'); $true }
        $dir = Join-Path $RaizTmp 'informes'

        It "con el emulador: todo, y lo que importa en el RESUMEN; sin secretos ni el numero de serie" {
            Nuevo-Telefono; $script:Pedidos = @()
            $antes = @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Filter 'criisdevkit-informe-*' -Directory).Count
            $r = New-AndroidInforme -Adb 'adb' -Serie 'emulator-5554' -Paquete 'com.empresa.app' -Destino (Join-Path $dir 'emu.zip') -Ahora ([datetime]'2026-12-09 10:15:02')
            $z = Leer-Zip $r.Archivo
            ($z.Keys -join ' ') | Should Be 'RESUMEN.txt app.txt crash.txt pantalla.png registro-app.txt registro.txt'
            $res = $z['RESUMEN.txt']
            $res | Should Match 'Modelo     Google sdk_gphone64_x86_64 \(emulador\)'
            $res | Should Match 'Android    14 \(API 34\), x86_64'
            $res | Should Match 'Pantalla   1080x2400, 480 dpi \(de fabrica 420 dpi\)'
            $res | Should Match 'Version    1\.4\.2 \(codigo 42\), minSdk 26, targetSdk 34'
            $res | Should Match 'Abierta    si \(proceso 4321\)'
            $res | Should Match "IllegalStateException: Configuraci$([char]0xF3)n rota"
            $res | Should Match 'Tema\s+claro'
            $res | Should Not Match 'SERIE-PRIVADA'
            $z['registro.txt'] | Should Match 'Bearer \*\*\*'
            $z['registro.txt'] | Should Not Match 'eyJhbGciOi|clave@|abc123'
            $z['registro-app.txt'] | Should Not Match 'com\.empresa\.app2|888'
            $z['app.txt'] | Should Match 'android\.permission\.INTERNET'
            # De su propio buffer: la traza entera, aunque en el registro mezclado
            # haya una linea del sistema en medio.
            $z['crash.txt'] | Should Match '(?s)FATAL EXCEPTION.*Process: com\.empresa\.app.*MainActivity\.kt:42'
            # Tambien en la traza del crash (y en el RESUMEN, que la copia).
            $z['crash.txt'] | Should Match 'usuario:\*\*\*@api'
            $res | Should Not Match 'clave@'
            $r.Crash | Should Match 'MainActivity\.kt:42'
            @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Filter 'criisdevkit-informe-*' -Directory).Count | Should Be $antes
        }

        It "con un movil de verdad no va el registro entero (salvo -TodoElRegistro)" {
            Nuevo-Telefono; $script:Tel.Props.Remove('ro.kernel.qemu')
            $r = New-AndroidInforme -Adb 'adb' -Serie 'R58M123ABC' -Paquete 'com.empresa.app' -Destino (Join-Path $dir 'usb.zip')
            $z = Leer-Zip $r.Archivo
            $z.Contains('registro.txt') | Should Be $false
            $z.Contains('registro-app.txt') | Should Be $true
            $z['RESUMEN.txt'] | Should Match '\(de verdad, por USB\)'
            $z['RESUMEN.txt'] | Should Match 'El registro entero no va'
            $r2 = New-AndroidInforme -Adb 'adb' -Serie 'R58M123ABC' -Paquete 'com.empresa.app' -Destino (Join-Path $dir 'usb.zip') -TodoElRegistro
            (Leer-Zip $r2.Archivo).Contains('registro.txt') | Should Be $true
        }

        It "-Completo anade el bugreport; -SinPantalla no hace la foto" {
            Nuevo-Telefono; $script:Pedidos = @()
            $r = New-AndroidInforme -Adb 'adb' -Serie 'emulator-5554' -Paquete 'com.empresa.app' -Destino (Join-Path $dir 'completo.zip') -Completo -SinPantalla
            $z = Leer-Zip $r.Archivo
            $z.Contains('bugreport.zip') | Should Be $true
            $z.Contains('pantalla.png') | Should Be $false
            @($script:Pedidos | Where-Object { $_ -match 'screencap' }).Count | Should Be 0
        }

        It "sin saber la app: el telefono, el registro y cualquier crash, y lo dice" {
            Nuevo-Telefono
            $r = New-AndroidInforme -Adb 'adb' -Serie 'emulator-5554' -Destino (Join-Path $dir 'sinapp.zip')
            $z = Leer-Zip $r.Archivo
            ($z.Keys -join ' ') | Should Be 'RESUMEN.txt crash.txt pantalla.png registro.txt'
            $z['RESUMEN.txt'] | Should Match 'No se sabe cual'
            $z['RESUMEN.txt'] | Should Match 'ULTIMO CRASH\r\n'
        }

        It "una app que no esta instalada: sin app.txt, y lo dice" {
            Nuevo-Telefono
            $r = New-AndroidInforme -Adb 'adb' -Serie 'emulator-5554' -Paquete 'com.no.esta' -Destino (Join-Path $dir 'noesta.zip')
            $z = Leer-Zip $r.Archivo
            $z.Contains('app.txt') | Should Be $false
            $z['RESUMEN.txt'] | Should Match 'com\.no\.esta no esta instalada'
            @($r.Pasos | Where-Object { $_.Que -eq 'App' })[0].Ok | Should Be $false
        }
    }

    It "el resumen corta un crash largo y dice donde esta entero" {
        $d = [PSCustomObject]@{ Modelo = 'X'; Emulador = $true; Android = '14'; Api = '34'; Abi = $null; Build = $null; Idioma = $null; Pantalla = $null; App = $null; Pids = @() }
        $crash = (1..20 | ForEach-Object { "linea $_" }) -join "`n"
        $t = Format-AndroidInformeResumen -Datos $d -Crash $crash -Version 'x'
        $t | Should Match 'linea 12\r\n  \.\.\. \(8 lineas mas: entero en crash\.txt\)'
        $t | Should Not Match 'linea 13'
    }

    It "la foto de la opcion 66 sale por el mismo camino (byte a byte)" {
        (Get-Content -LiteralPath (Resolve-KitScript -Nombre 'Start-AndroidCapture.ps1') -Raw) | Should Match "Save-AdbSalida -Adb \`$adb -Argumentos @\('-s', \`$serie, 'exec-out', 'screencap', '-p'\)"
    }
}

Describe "Traer un archivo del telefono, tambien de la carpeta de la app (70)" {

    It "la carpeta privada de una app: de que app es; lo demas no" {
        $r = Get-AndroidRutaPrivada -Remoto ' /data/data/com.empresa.app/databases/app.db '
        "$($r.Paquete)|$($r.Ruta)" | Should Be 'com.empresa.app|/data/data/com.empresa.app/databases/app.db'
        (Get-AndroidRutaPrivada -Remoto '/data/user/0/com.empresa.app/shared_prefs').Paquete | Should Be 'com.empresa.app'
        (Get-AndroidRutaPrivada -Remoto '/data/data/com.empresa.app').Paquete | Should Be 'com.empresa.app'
        Get-AndroidRutaPrivada -Remoto '/sdcard/Download/x.txt' | Should BeNullOrEmpty
        Get-AndroidRutaPrivada -Remoto '/data/local/tmp/x' | Should BeNullOrEmpty
        Get-AndroidRutaPrivada -Remoto '/data/data/sinpunto/x' | Should BeNullOrEmpty
    }

    It "lo que dice run-as, en las dos formas de cada version de Android" {
        $casos = [ordered]@{
            '-rw-rw---- 1 u0_a99 u0_a99 20480 2026-12-10 01:00 /data/data/com.x/databases/app.db' = 'archivo'
            'drwxrwx--x 2 u0_a99 u0_a99 4096 2026-12-10 01:00 /data/data/com.x/shared_prefs'      = 'carpeta'
            'run-as: package not debuggable: com.x'                                                = 'no-depurable'
            "run-as: Package 'com.x' is not debuggable"                                            = 'no-depurable'
            'run-as: unknown package: com.x'                                                       = 'no-instalada'
            "run-as: Package 'com.x' is unknown"                                                   = 'no-instalada'
            'ls: /data/data/com.x/nada: No such file or directory'                                 = 'no-existe'
            'algo raro'                                                                            = 'error'
        }
        foreach ($k in $casos.Keys) { "$k => $(Get-AndroidRunAsEstado -Salida $k)" | Should Be "$k => $($casos[$k])" }
    }

    It "para Save-AdbSalida, solo las comillas de sh (las dobles ya las escapa Join-ArgumentosWindows)" {
        ConvertTo-AdbShellArg "nota de O'Brien `"1`".txt" -SoloSh | Should Be "'nota de O'\''Brien `"1`".txt'"
        ConvertTo-AdbShellArg "a`"b" | Should Be "'a\`"b'"
    }

    Context "el comando de verdad, con un telefono de mentira" {
        # Un adb de mentira que se porta como el telefono: parte la orden como el
        # sh de Android (comillas simples incluidas) y contesta run-as ls y cat
        # desde una carpeta del PC que hace de "/". El kit lo usa como SDK externo
        # (lo apunta un %LOCALAPPDATA% de prueba), asi que se ejecuta el comando
        # entero, en otro proceso, sin tocar nada de quien pasa las pruebas.
        $base = Join-Path $RaizTmp ('pull-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
        $sdk = Join-Path $base 'sdk'
        foreach ($d in 'platform-tools', 'platforms') { New-Item -ItemType Directory -Path (Join-Path $sdk $d) -Force | Out-Null }
        Add-Type -OutputAssembly (Join-Path $sdk 'platform-tools\adb.exe') -OutputType ConsoleApplication -TypeDefinition @'
using System; using System.IO; using System.Text; using System.Collections.Generic;
public static class AdbTelefono {
    static List<string> Sh(string linea) {
        var toks = new List<string>(); var sb = new StringBuilder(); bool hay = false, q = false;
        for (int i = 0; i < linea.Length; i++) {
            char c = linea[i];
            if (q) { if (c == '\'') q = false; else sb.Append(c); continue; }
            if (c == '\'') { q = true; hay = true; continue; }
            if (c == '\\' && i + 1 < linea.Length) { i++; sb.Append(linea[i]); hay = true; continue; }
            if (c == ' ') { if (hay) { toks.Add(sb.ToString()); sb.Clear(); hay = false; } continue; }
            sb.Append(c); hay = true;
        }
        if (hay) toks.Add(sb.ToString());
        return toks;
    }
    public static int Main(string[] a) {
        string raiz = Environment.GetEnvironmentVariable("ADB_FALSO_RAIZ");
        var l = new List<string>(a);
        if (l.Contains("devices")) { Console.WriteLine("List of devices attached"); Console.WriteLine("emulator-5554\tdevice"); return 0; }
        if (l.Contains("emu")) { Console.WriteLine(raiz + "\\avd\\kit-api34.avd"); Console.WriteLine("OK"); return 0; }
        if (l.Contains("pull")) { Console.Error.WriteLine("adb: error: remote object does not exist"); return 1; }
        int k = l.IndexOf("shell"); if (k < 0) k = l.IndexOf("exec-out");
        if (k < 0) return 1;
        var t = Sh(string.Join(" ", l.GetRange(k + 1, l.Count - k - 1)));
        if (t.Count < 4 || t[0] != "run-as") { Console.Error.WriteLine("no se finge: " + string.Join("|", t)); return 1; }
        string app = t[1];
        if (app == "com.release.app") { Console.Error.WriteLine("run-as: package not debuggable: " + app); return 1; }
        if (app == "com.no.esta") { Console.Error.WriteLine("run-as: unknown package: " + app); return 1; }
        string ruta = t[t.Count - 1];
        string local = Path.Combine(raiz, ruta.TrimStart('/').Replace('/', '\\'));
        if (t[2] == "ls") {
            if (Directory.Exists(local)) {
                if (t[3] == "-ld") Console.WriteLine("drwxrwx--x 2 u0_a99 u0_a99 4096 2026-12-10 01:00 " + ruta);
                else foreach (var f in Directory.GetFileSystemEntries(local)) Console.WriteLine(Path.GetFileName(f));
                return 0;
            }
            if (File.Exists(local)) { Console.WriteLine("-rw-rw---- 1 u0_a99 u0_a99 " + new FileInfo(local).Length + " 2026-12-10 01:00 " + ruta); return 0; }
            Console.Error.WriteLine("ls: " + ruta + ": No such file or directory"); return 1;
        }
        if (t[2] == "cat") {
            if (!File.Exists(local)) { Console.Error.WriteLine("cat: " + ruta + ": No such file or directory"); return 1; }
            byte[] b = File.ReadAllBytes(local);
            using (var o = Console.OpenStandardOutput()) { o.Write(b, 0, b.Length); }
            return 0;
        }
        return 1;
    }
}
'@
        # El "telefono": la carpeta de la app con una base de datos (con su -wal y
        # su -shm), un archivo con espacios y comilla, y una carpeta.
        $tel = Join-Path $base 'telefono'
        $app = Join-Path $tel 'data\data\com.empresa.app'
        foreach ($d in 'databases', 'files', 'shared_prefs') { New-Item -ItemType Directory -Path (Join-Path $app $d) -Force | Out-Null }
        $bytes = [byte[]](0..255) + [byte[]](13, 10, 10, 13, 0, 26)
        [IO.File]::WriteAllBytes((Join-Path $app 'databases\app.db'), $bytes)
        [IO.File]::WriteAllBytes((Join-Path $app 'databases\app.db-wal'), [byte[]](1, 2, 3))
        [IO.File]::WriteAllBytes((Join-Path $app 'databases\app.db-shm'), [byte[]](4, 5))
        [IO.File]::WriteAllText((Join-Path $app "files\nota de O'Brien.txt"), 'hola')
        [IO.File]::WriteAllText((Join-Path $app 'shared_prefs\ajustes.xml'), '<map/>')
        $lad = Join-Path $base 'lad'
        New-Item -ItemType Directory -Path (Join-Path $lad 'CriisDevKit') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $lad 'CriisDevKit\android-sdk-externo.txt'), $sdk)

        function Traer { param([string]$Remoto)
            $dest = Join-Path $base ('pc-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
            $antes = @{ L = $env:LOCALAPPDATA; R = $env:ADB_FALSO_RAIZ }
            try {
                $env:LOCALAPPDATA = $lad; $env:ADB_FALSO_RAIZ = $tel; $env:CRIISDEVKIT_NOLOG = '1'
                $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-AndroidPull.ps1') -Remoto $Remoto -Local $dest 2>&1 | Out-String
                $codigo = $LASTEXITCODE
            }
            finally { $env:LOCALAPPDATA = $antes.L; if ($null -eq $antes.R) { Remove-Item Env:\ADB_FALSO_RAIZ -ErrorAction SilentlyContinue } else { $env:ADB_FALSO_RAIZ = $antes.R } }
            [PSCustomObject]@{ Codigo = $codigo; Salida = $o; Destino = $dest }
        }

        It "una base de datos: tal cual, byte a byte, y con su -wal y su -shm" {
            $r = Traer '/data/data/com.empresa.app/databases/app.db'
            $r.Codigo | Should Be 0
            [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $r.Destino 'app.db'))) | Should Be ([Convert]::ToBase64String($bytes))
            (@(Get-ChildItem -LiteralPath $r.Destino | ForEach-Object { $_.Name } | Sort-Object) -join ',') | Should Be 'app.db,app.db-shm,app.db-wal'
            $r.Salida | Should Match 'run-as'
        }

        It "una ruta con espacios y comilla llega entera al telefono" {
            $r = Traer "/data/data/com.empresa.app/files/nota de O'Brien.txt"
            $r.Codigo | Should Be 0
            [IO.File]::ReadAllText((Join-Path $r.Destino "nota de O'Brien.txt")) | Should Be 'hola'
        }

        It "una carpeta: dice lo que tiene y como traer uno" {
            $r = Traer '/data/data/com.empresa.app/shared_prefs'
            "$($r.Codigo)" | Should Be '1'
            $r.Salida | Should Match 'Es una carpeta'
            $r.Salida | Should Match 'ajustes\.xml'
        }

        It "lo que no se puede, con el porque: app no de depuracion, no instalada, o no existe" {
            $r = Traer '/data/data/com.release.app/databases/x.db'
            "$($r.Codigo)" | Should Be '1'; $r.Salida | Should Match 'no es de depuracion'
            (Traer '/data/data/com.no.esta/files/x').Salida | Should Match 'no esta en ese telefono'
            (Traer '/data/data/com.empresa.app/files/no-hay.txt').Salida | Should Match 'No existe en la app'
        }

        It "lo que no es de una app va por adb pull, como siempre" {
            $r = Traer '/sdcard/Download/x.txt'
            "$($r.Codigo)" | Should Be '1'
            $r.Salida | Should Match 'No se pudo traer'
            $r.Salida | Should Not Match 'run-as'
        }
    }
}

Describe "Los permisos de la app (76)" {

    $app = 'com.empresa.app'
    function Dumpsys { Invoke-TelefonoFalso -Argumentos @('dumpsys', 'package', $app) }

    It "lee lo que declara y como estan los que concede el usuario (los del primer usuario)" {
        Nuevo-Telefono
        $e = ConvertFrom-DumpsysPermisos -Texto (Dumpsys) -Paquete $app
        ($e.Pedidos -join ',') | Should Be (($script:Tel.Pedidos) -join ',')
        @($e.Runtime).Count | Should Be 4
        $c = @($e.Runtime | Where-Object { $_.Nombre -eq 'android.permission.CAMERA' })[0]
        # El perfil de trabajo (User 10) la tiene concedida: no cuenta.
        "$($c.Concedido)|$($c.Flags -join '|')" | Should Be 'False|USER_SET|USER_FIXED'
        ConvertFrom-DumpsysPermisos -Texto (Invoke-TelefonoFalso -Argumentos @('dumpsys', 'package', 'com.no.esta')) -Paquete 'com.no.esta' | Should BeNullOrEmpty
    }
    It "un Android antiguo, sin flags ni otros usuarios" {
        $t = "  Package [$app] (1a):`n    requested permissions:`n      android.permission.CAMERA`n      android.permission.READ_SMS: restricted=true`n" +
             "    User 0: installed=true`n      runtime permissions:`n        android.permission.CAMERA: granted=true`n"
        $e = ConvertFrom-DumpsysPermisos -Texto $t -Paquete $app
        ($e.Pedidos -join ',') | Should Be 'android.permission.CAMERA,android.permission.READ_SMS'
        "$($e.Runtime[0].Concedido)|$(@($e.Runtime[0].Flags).Count)" | Should Be 'True|0'
        # Uno que no lista todos los que concede el usuario: al reiniciar van
        # tambien los que declara de los que conoce el kit (el SMS); no INTERNET.
        $e.Pedidos += 'android.permission.INTERNET'
        (Get-AndroidPermisosRuntime -Estado $e) -join ',' | Should Be 'android.permission.CAMERA,android.permission.READ_SMS'
    }
    It "el informe (64) sigue leyendo la version del mismo bloque" {
        Nuevo-Telefono
        (ConvertFrom-DumpsysPackage -Texto (Dumpsys) -Paquete $app).Version | Should Be '1.4.2'
    }

    It "lo pedido, en los nombres de Android: cortos del kit, el corto de Android o el entero; solo los que declara" {
        Nuevo-Telefono
        $d = $script:Tel.Pedidos
        $r = Resolve-AndroidPermisos -Pedido @('camara,ubicacion', 'CAMERA') -Declarados $d
        # La de segundo plano no la declara: de ubicacion, solo las otras dos.
        ($r.Nombres -join ',') | Should Be 'android.permission.CAMERA,android.permission.ACCESS_FINE_LOCATION,android.permission.ACCESS_COARSE_LOCATION'
        "$(@($r.Errores).Count)" | Should Be '0'
        (Resolve-AndroidPermisos -Pedido @('post_notifications', 'android.permission.CAMERA') -Declarados $d).Nombres -join ',' | Should Be 'android.permission.POST_NOTIFICATIONS,android.permission.CAMERA'
        $r = Resolve-AndroidPermisos -Pedido @('contactos', 'READ_SMS', 'a$b') -Declarados $d
        "$(@($r.Nombres).Count)" | Should Be '0'
        ($r.Errores -join ' | ') | Should Match "ningun permiso de contactos.*\| La app no pide READ_SMS: solo .*AndroidManifest\.xml.*\| 'a\`$b' no es un permiso"
    }

    It "como estan, en una linea cada uno: concedido o no, el nombre corto y el no volver a preguntar" {
        Nuevo-Telefono
        $l = @(Format-AndroidPermisosEstado -Estado (ConvertFrom-DumpsysPermisos -Texto (Dumpsys) -Paquete $app))
        ($l -join "`n") | Should Be (@(
            '    concedido  ACCESS_COARSE_LOCATION (ubicacion)'
            '    concedido  ACCESS_FINE_LOCATION (ubicacion)'
            '    denegado   CAMERA (camara)  - no vuelve a preguntar'
            '    denegado   POST_NOTIFICATIONS (notificaciones)') -join "`n")
    }

    Context "con un telefono (de mentira)" {
        Mock Invoke-AndroidShell { Invoke-TelefonoFalso -Argumentos $Argumentos }
        $loc = 'android.permission.ACCESS_FINE_LOCATION', 'android.permission.ACCESS_COARSE_LOCATION'

        It "da y quita, y pm no dice nada cuando sale bien" {
            Nuevo-Telefono
            $f = @(Set-AndroidPermisos -Adb 'adb' -Serie 'emulator-5554' -Paquete $app -Dar @('android.permission.CAMERA') -Quitar $loc)
            ($f | ForEach-Object { "$($_.Accion) $($_.Ok)" }) -join ',' | Should Be 'dar True,quitar True,quitar True'
            ($script:Tel.Permisos.Keys | ForEach-Object { "$_=$($script:Tel.Permisos[$_].Concedido)" }) -join ',' | Should Match 'FINE_LOCATION=False.*CAMERA=True.*COARSE_LOCATION=False'
            ($script:Tel.Llamadas -contains "pm grant $app android.permission.CAMERA") | Should Be $true
        }
        It "como recien instalada: todos sin conceder y sin el 'no volver a preguntar'" {
            Nuevo-Telefono
            $todos = @(Get-AndroidPermisosRuntime -Estado (ConvertFrom-DumpsysPermisos -Texto (Dumpsys) -Paquete $app))
            $todos.Count | Should Be 4
            $f = @(Set-AndroidPermisos -Adb 'adb' -Serie 'emulator-5554' -Paquete $app -Reiniciar $todos)
            @($f | Where-Object { -not $_.Ok }).Count | Should Be 0
            @($script:Tel.Permisos.Values | Where-Object { $_.Concedido }).Count | Should Be 0
            @($script:Tel.Permisos.Values | Where-Object { $_.Flags -contains 'USER_FIXED' -or $_.Flags -contains 'USER_SET' }).Count | Should Be 0
            # Lo demas de los flags (los de Android) no se toca.
            $script:Tel.Permisos['android.permission.POST_NOTIFICATIONS'].Flags -join '|' | Should Be 'USER_SENSITIVE_WHEN_GRANTED|USER_SENSITIVE_WHEN_DENIED'
        }
        It "un Android sin clear-permission-flags: los quita igual y lo dice (sin-flags)" {
            Nuevo-Telefono -SinFlags
            $f = @(Set-AndroidPermisos -Adb 'adb' -Serie 'emulator-5554' -Paquete $app -Reiniciar @('android.permission.CAMERA'))
            "$($f[0].Ok)|$($f[0].Detalle)" | Should Be 'True|sin-flags'
        }
        It "si pm no deja, Ok en falso y lo que dijo" {
            Nuevo-Telefono
            $f = @(Set-AndroidPermisos -Adb 'adb' -Serie 'emulator-5554' -Paquete $app -Dar @('android.permission.INTERNET'))
            "$($f[0].Ok)" | Should Be 'False'
            $f[0].Detalle | Should Match 'not a changeable permission type'
        }
    }

    It "lo que se escribe en el menu (el del kit y el del paquete leen lo mismo)" {
        $el = { param($t) $r = ConvertFrom-AndroidPermisosEleccion -Texto $t; "$($r.Argumentos -join ' ')|$($r.Error)" }
        & $el '' | Should Be '|'
        & $el ' R ' | Should Be '-Reiniciar|'
        & $el 'q camara ubicacion' | Should Be '-Quitar camara,ubicacion|'
        & $el 'dar notificaciones, CAMERA' | Should Be '-Dar notificaciones,CAMERA|'
        & $el 'q' | Should Be '|Di que permiso: q camara'
        & $el 'x camara' | Should Be "|'x camara' no es ninguna: Intro, q <permisos>, d <permisos> o r."
        ((Get-AndroidPermisosMenu) -join "`n") | Should Match 'camara, microfono, ubicacion, notificaciones'
    }

    Context "el comando de verdad, con un telefono de mentira" {
        # Un adb de mentira con un emulador abierto y la app instalada: contesta
        # dumpsys package como Android 14 y apunta lo que se le pide a pm. El kit
        # lo usa como SDK externo (un %LOCALAPPDATA% de prueba), en otro proceso.
        $base = Join-Path $RaizTmp ('perm-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
        $sdk = Join-Path $base 'sdk'
        foreach ($d in 'platform-tools', 'platforms') { New-Item -ItemType Directory -Path (Join-Path $sdk $d) -Force | Out-Null }
        Add-Type -OutputAssembly (Join-Path $sdk 'platform-tools\adb.exe') -OutputType ConsoleApplication -TypeDefinition @'
using System; using System.IO;
public static class AdbPermisos {
    public static int Main(string[] a) {
        string todo = string.Join(" ", a);
        File.AppendAllText(Environment.GetEnvironmentVariable("ADB_FALSO_LOG"), todo + "\r\n");
        if (todo == "devices") { Console.WriteLine("List of devices attached"); Console.WriteLine("emulator-5554\tdevice"); return 0; }
        if (todo.Contains(" emu avd path")) { Console.WriteLine("C:\\avd\\x.avd"); Console.WriteLine("OK"); return 0; }
        if (todo.Contains("shell pidof")) return 1;
        if (todo.Contains("shell dumpsys package com.empresa.app")) {
            Console.WriteLine("  Package [com.empresa.app] (5c1a2b):");
            Console.WriteLine("    requested permissions:");
            Console.WriteLine("      android.permission.INTERNET");
            Console.WriteLine("      android.permission.CAMERA");
            Console.WriteLine("    install permissions:");
            Console.WriteLine("      android.permission.INTERNET: granted=true");
            Console.WriteLine("    User 0: installed=true");
            Console.WriteLine("      runtime permissions:");
            Console.WriteLine("        android.permission.CAMERA: granted=true, flags=[ USER_SET ]");
            return 0;
        }
        if (todo.Contains("shell dumpsys package")) { Console.WriteLine("Activity Resolver Table:"); return 0; }
        if (todo.Contains("shell pm ")) return 0;
        return 1;
    }
}
'@
        $lad = Join-Path $base 'lad'
        New-Item -ItemType Directory -Path (Join-Path $lad 'CriisDevKit') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $lad 'CriisDevKit\android-sdk-externo.txt'), $sdk)
        $log = Join-Path $base 'llamadas.txt'

        function Permisos { param([string[]]$A = @())
            Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
            $antes = @{ L = $env:LOCALAPPDATA; G = $env:ADB_FALSO_LOG }
            try {
                $env:LOCALAPPDATA = $lad; $env:ADB_FALSO_LOG = $log; $env:CRIISDEVKIT_NOLOG = '1'
                $o = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Resolve-KitScript -Nombre 'Start-AndroidPermissions.ps1') @A 2>&1 | Out-String
                $codigo = $LASTEXITCODE
            }
            finally { $env:LOCALAPPDATA = $antes.L; if ($null -eq $antes.G) { Remove-Item Env:\ADB_FALSO_LOG -ErrorAction SilentlyContinue } else { $env:ADB_FALSO_LOG = $antes.G } }
            [PSCustomObject]@{ Codigo = $codigo; Salida = $o; Pm = @(if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log | Where-Object { $_ -match ' shell pm ' } | ForEach-Object { $_ -replace '^.* shell ', '' } }) }
        }

        It "sin nada: como estan, y no toca nada" {
            $r = Permisos -A @('-Paquete', 'com.empresa.app')
            $r.Codigo | Should Be 0
            $r.Salida | Should Match 'concedido\s+CAMERA \(camara\)'
            $r.Pm.Count | Should Be 0
        }
        It "quitar con el nombre corto: pm revoke con el entero, y avisa de que Android cierra la app" {
            $r = Permisos -A @('-Paquete', 'com.empresa.app', '-Quitar', 'camara')
            $r.Codigo | Should Be 0
            ($r.Pm -join ';') | Should Be 'pm revoke com.empresa.app android.permission.CAMERA'
            $r.Salida | Should Match 'Quitado: CAMERA'
            $r.Salida | Should Match 'Android cierra la app'
        }
        It "como recien instalada: revoke y clear-permission-flags de cada uno" {
            $r = Permisos -A @('-Paquete', 'com.empresa.app', '-Reiniciar')
            ($r.Pm -join ';') | Should Be 'pm revoke com.empresa.app android.permission.CAMERA;pm clear-permission-flags com.empresa.app android.permission.CAMERA user-set user-fixed'
        }
        It "uno que la app no pide: lo dice y no toca nada (ni los que si valian)" {
            $r = Permisos -A @('-Paquete', 'com.empresa.app', '-Dar', 'camara,ubicacion')
            $r.Codigo | Should Be 1
            $r.Salida | Should Match 'ningun permiso de ubicacion'
            $r.Salida | Should Match 'No se ha cambiado nada'
            $r.Pm.Count | Should Be 0
        }
        It "una app que no esta, o un nombre que no es de app: lo dice" {
            $r = Permisos -A @('-Paquete', 'com.no.esta')
            "$($r.Codigo)" | Should Be '1'
            $r.Salida | Should Match 'no esta instalada en emulator-5554'
            $r = Permisos -A @('-Paquete', 'com.x;reboot')
            "$($r.Codigo)" | Should Be '1'
            $r.Salida | Should Match "no es el nombre de una app"
        }
    }
}

Remove-Item -LiteralPath $RaizTmp -Recurse -Force -ErrorAction SilentlyContinue
