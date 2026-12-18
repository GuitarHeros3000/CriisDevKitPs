# Pendientes y decisiones

Lo que falta por comprobar y no depende de escribir mas codigo, y las decisiones
que se tomaron a proposito para no volver a discutirlas cada vez.

> Parte de la documentacion de **CriisDevKit**. Vuelta al [README](../README.md).

## Comprobaciones que necesitan otra maquina

La suite cubre lo que se puede comprobar sin salir de un equipo. Estas no:
necesitan hardware o una red que aqui no hay. Estan **sin verificar**, y eso no es
lo mismo que estar mal.

### 1. El bundle entre dos maquinas fisicas

`Export-Env` mete en el zip rutas absolutas de la maquina de origen, e `Import-Env`
tiene que **regenerar los shells y el PATH con las del destino**. Con un solo equipo
eso no se prueba de verdad: hace falta que el nombre de usuario sea distinto para que
las rutas cambien.

```powershell
.\bin\env\Export-Env.bat -Output D:\usb\entorno.zip    en la maquina CON internet
.\bin\env\Import-Env.bat -Path D:\usb\entorno.zip      en la maquina SIN internet
```

Que comprobar: que llegan los nueve runtimes, que se verifica el SHA-256 de cada
archivo antes de extraerlo, y que los `.bat` generados en destino apuntan a rutas de
destino y no a las del origen.

### 2. NTLM integrado con una cuenta de dominio

Ya esta comprobado el caso de escribir las credenciales **en la URL del proxy**
(`ACME\jperez`). Falta el otro: un equipo **unido al dominio**, donde la identidad de
Windows deberia bastar sin escribir nada.

En un equipo fuera del dominio esa identidad va vacia, SSPI corta el dialogo y .NET
responde "no hay credenciales disponibles en el paquete de seguridad". El kit ya
traduce ese error, pero nadie ha visto todavia el camino bueno.

**Lo que ya no depende de esto:** `lib\CorpNet.ps1` estuvo sin una sola prueba
durante mucho tiempo, siendo el codigo que escribe dentro de la configuracion del
usuario. Ahora `CorpNet.Tests.ps1` prueba casi todas sus funciones: el `settings.xml`
de Maven, el `pip.ini`, el PEM de la CA, encontrar la CA en una cadena, el estado de
la red, rehacer los shells con el proxy nuevo, y que las demas se nieguen a actuar
cuando falta `keytool` o `git.exe` en vez de reventar.

Las que **siguen sin probarse de verdad** son justo las que necesitan esta maquina:
`Get-TlsChainRoot` (leer la cadena de una conexion que la red intercepta),
`Sync-JdkCertificates` (meter la CA en un JDK con su `keytool`) y `Sync-CorpNet`, que
junta todo. Las pruebas las sustituyen por versiones de mentira.

### 3. VS Code respetando `java.configuration.runtimes`

`Use-VSCodeJava` escribe ese ajuste. Lo que falta es comprobar que **la extension de
Java le hace caso de verdad**: un proyecto que declara Java 21 y otro que declara 25,
compilando cada uno con el suyo en el mismo editor.

Incluye los dos caminos que aqui no se pueden andar: `-InstallExtension` (son cientos
de MB del marketplace, hace falta la red corporativa) y `-Global`, contra el VS Code
instalado en `%APPDATA%\Code`.

### 4. arm64 en una maquina ARM

El kit ya detecta la arquitectura y pide binarios nativos, y esta comprobado que las
URLs que compone **existen**: Java, Node, Python y VS Code responden en arm64, y el
JDK aarch64 pesa 183.8 MB frente a los 195.6 del x64, o sea que es otro binario.

Lo que NO esta comprobado es que un JDK aarch64 descargado por el kit **arranque**, ni
el resto del flujo en Windows on ARM. Git es el unico sin build nativa: se usa el x64
emulado y `Doctor` lo avisa.

Para probar las descargas de una arquitectura sin tener esa maquina:

```powershell
$env:CRIISDEVKIT_ARCH = 'arm64'
```

### 5. Visual C++ 2012 junto a UTILERIAPUENTEBR.EXE

`Install-VCRuntime` existe por este programa: un "puente" de 32 bits en `C:\SYS\BR`
que lanza cada opcion de un menu y no arranca sin `mfc110.dll`.

Lo comprobado aqui: el redistribuible x86 y el x64 se abren sin ejecutarlos, sus 20
DLL salen con firma valida de Microsoft, y el kit elige y copia las que pide un
`.exe` fabricado para la prueba. Lo que **no** se ha visto es el programa de verdad:

```powershell
.\bin\kit\Install-VCRuntime.bat -App "C:\SYS\BR\UTILERIAPUENTEBR.EXE"
```

Que comprobar: que el kit lo lee como de 32 bits, que DLL dice que necesita (si
`msvcp110.dll` entra o no lo decide el propio `.exe`), que despues de copiarlas
las opciones del menu abren sin el error de `mfc110.dll`, y que en ese equipo la
lectura de los MSI por COM no la bloquea ninguna directiva.

Antes de copiar nada, `Doctor-App` deberia decir lo mismo que Windows, pero entero:

```powershell
.\bin\kit\Doctor-App.bat -Path "C:\SYS\BR\UTILERIAPUENTEBR.EXE"
```

### 6. Lo nuevo de la 2.3.0, en la red del trabajo

Todo esta probado aqui contra servidores de verdad y contra uno local que se porta
mal a proposito (cortes, proxy con clave, archivos que cambian). Lo que solo se ve
detras del proxy de la empresa:

- **Las descargas con el motor nuevo.** Pasaron de `Invoke-WebRequest` a
  `HttpWebRequest` para poder reanudar. El proxy con usuario y clave esta probado;
  el de **autenticacion integrada** (sin escribir la clave) usa el mismo
  `UseDefaultCredentials` que antes, pero no se ha visto pasar por un proxy NTLM.
- **Python de python-build-standalone.** Se descarga de GitHub, y el archivo lo
  sirve `release-assets.githubusercontent.com`, otro dominio: si el cortafuegos solo
  deja `github.com`, la descarga falla. `Doctor` prueba `github.com`, no ese.
- **`Doctor-Env -Red`** (probar la red de verdad), en la red del trabajo y con las
  herramientas instaladas. La parte testeable esta cubierta (interpretar el resultado de
  cada herramienta con mutacion), pero falta ver que git, pip/Python y el JDK de
  Maven/Gradle bajan de verdad alli, y que cuando falla por el certificado de la empresa
  lo dice como tal (no como "cortafuegos"). Aqui no hay esa red para provocarlo.

### 7. Android en el equipo del trabajo

Probado aqui de punta a punta: el SDK y el emulador sin admin, una app en Java
compilada con Gradle y AGP desde `android-shell.bat`, y arrancada en Android 14 y en
Android 8 (ver [Android](android.md)). La casilla del hipervisor ya esta comprobada
alli: da `1` en el equipo del trabajo y en el de un companero.

**Comprobado alli** con el paquete, opcion 1, de una carpeta limpia: instala el JDK 8 y
el SDK (el emulador, 435 MB en 26 s por el proxy), pone solo la raiz del proxy en el
JDK, Gradle baja su version y las librerias del proyecto, compila a la segunda (4 min
44 s la primera vez), arranca el telefono de Android 8 (121 s sin snapshot) y abre la
app. El driver de graficos de ese equipo no llega al Vulkan que pide el emulador y
dibuja por software: funciona. Con la 2.5.0, comprobado tambien alli y aqui: VS Code
con la opcion 4 (entiende el proyecto y depura con F5) y quitar todo con la 5. Lo que
falta:

- **Las build-tools con un proxy con usuario y clave.** Alli el proxy no pide clave,
  asi que sigue sin verse si la descarga de build-tools de AGP sabria usarlo. Si
  falla ahi, `-BuildTools <la que pida>` lo resuelve por el kit.
- **El emulador con los recursos de ese equipo** las siguientes veces: cuanto tarda
  con el snapshot, y si es llevadero mientras compila Gradle. El kit ya crea la sesion
  guardada al instalar (`Initialize-AndroidSnapshot`: arranca el telefono sin ventana,
  espera a que cargue y lo cierra en limpio; aqui, 31 s), para que la primera vez de
  verdad reanude en segundos en vez de arrancar entero (~2 min). Falta medir alli ese
  arranque con snapshot.
- **El modo de graficos elegido (`angle_indirect`) en el equipo del trabajo.** Ese
  equipo tiene una Intel integrada con un driver Vulkan viejo, y con `auto` el emulador
  caia a software. El kit ahora fuerza `-gpu angle_indirect` (la tarjeta por Direct3D 11,
  que no usa Vulkan). La decision esta cubierta por pruebas con mutacion
  (`Get-AndroidEmulatorGpuMode`), pero falta ver alli que con ANGLE el telefono va mas
  fluido que con el software de antes, y que arranca sin pantalla negra. Si diera
  problemas, `-Gpu swiftshader_indirect` vuelve al software, o `-Gpu host` prueba OpenGL.
- **El aviso "Detected ADB" del emulador** ("Could not automatically detect an ADB
  binary"), que salia alli cada vez que arranca. El emulador comprueba adb ejecutando
  `adb version`; si no le contesta a tiempo (medido ~340 ms alli y ~30 ms aqui, como
  cuando el antivirus revisa cada arranque), avisa. Ya **resuelto**: el kit le fija el
  adb del kit en sus ajustes antes de arrancar (`Set-AndroidEmulatorAdbPath`), lo mismo
  que quitar "Use detected ADB location" a mano, y lo revierte al desinstalar. Falta
  solo confirmar alli que, con eso, el aviso ya no sale.
- **Que no salga ningun aviso del firewall.** Aqui ya no sale: el daemon de Gradle y
  el mDNS de adb eran lo que abria puertos hacia fuera, y el kit va ahora sin los
  dos (ver [Android](android.md#sin-avisos-del-firewall)). Alli puede haber otra
  directiva; si sale alguno, anotar de que programa es.
- **Probar en un telefono de verdad por USB** (`Start-AndroidApp -Usb`). Aqui se
  comprobo la deteccion sobre un telefono real conectado (lo reconoce y lo elige, no
  lo confunde con un emulador); instalar, abrir y depurar van por el mismo codigo que
  el emulador. Falta verlo entero con un movil (instalar + F5) y, sobre todo, que el
  equipo del trabajo permita usar el USB para depuracion.
- **Reusar el SDK de Android Studio** (`Setup-AndroidEnv -SdkExterno`, o automatico si
  se detecta). La decision esta cubierta por pruebas con mutacion (`Test-AndroidSdkCubre`,
  `Select-AndroidInstalledImage`, `Find-AndroidExistingSdk`), pero aqui no hay Android
  Studio: falta ver en un equipo que lo tenga que, con un SDK que ya traiga la plataforma,
  las build-tools, el emulador y una imagen `default` x86 de esa Api, el kit **no baja
  nada**, compila contra ese SDK y monta el telefono sobre su imagen. Y que con
  `-SinSdkExterno` vuelve a bajar el suyo. El kit nunca escribe dentro del SDK externo.
- **Abrir el telefono desde el menu.** Con el emulador cerrado y sin movil, la 63 (o la
  66-70) pregunta "Lo abro ahora? [S/n]"; con Intro abre el emulador, espera a que
  arranque y sigue con la opcion. Cubierto por pruebas con mutacion (la comprobacion
  con `ADB_MDNS=0`, el orden, la n y un emulador que no abre), pero aqui no hay SDK:
  falta verlo de verdad, y que no salte el aviso del cortafuegos.
- **Elegir la app de una lista (69, 76 y 77, con `l`).** Cubierto por pruebas con mutacion
  con un telefono fingido (`pm list packages -3`, el numero, sin telefono, sin apps), pero
  no se ha visto con uno de verdad: falta comprobar en el emulador y en un movil que la
  lista trae las apps instaladas y no las del sistema.
- **Traer la base de datos de la app (70).** `/data/data/<paquete>/databases/app.db` con
  `run-as`: probado contra un adb de mentira que se porta como el telefono (byte a byte,
  `-wal` y `-shm`, rutas con espacios), pero no con un telefono de verdad: falta ver en el
  emulador del kit (Android 8 y 14) que la .db llega y se abre con sus ultimos cambios.

```powershell
.\bin\start\Start-AndroidApp.bat -Path C:\ruta\del\proyecto
```

### 8. PHP y Composer en un equipo de verdad

Las partes testeables estan cubiertas con mutacion (elegir la build del indice, el
`php.ini`, anadir la CA de la empresa al bundle), pero aqui no se instala PHP, asi que
falta verlo de punta a punta en un equipo:

```powershell
.\bin\setup\Setup-PhpEnv.bat
.\bin\start\Start-PhpEnv.bat
```

Que comprobar: que baja PHP (NTS x64) y Composer contra su SHA-256, que `php --version`
y `composer --version` responden en el shell, que `composer install` en un proyecto de
prueba funciona, y -en la red del trabajo- que con la CA de la empresa en el bundle
(`extras\ssl\cacert.pem`, `openssl.cafile`/`curl.cainfo` en `php.ini`, `COMPOSER_CAFILE`
en el shell) Composer no da "SSL certificate problem". El indice de windows.php.net
redirige a downloads.php.net; confirmar que el proxy del trabajo deja ambos.

Lo nuevo de PHP (servidor `php -S`, preparar proyecto, pruebas, lint) tambien conviene
pasarlo por un proyecto de verdad, aunque su logica testeable (docroot, frameworks,
resumen de pruebas, exclusiones del lint) va con mutacion.

### 9. Xdebug en VS Code en un equipo de verdad

La logica testeable esta cubierta con mutacion (leer la build del PHP, elegir la DLL de
Xdebug y su SHA-256 de la pagina, el `launch.json`, el bloque del `php.ini`), pero aqui
no hay PHP ni VS Code, asi que falta verlo entero:

```powershell
.\bin\start\Start-PhpDebug.bat -Path C:\ruta\del\proyecto
```

Ya comprobado (12/12/2026, al hacer la cobertura de la 88): baja de xdebug.org la DLL que
encaja (`php_xdebug-3.5.3-8.4-nts-vs17-x86_64.dll` para PHP 8.4.28) y pasa su SHA-256,
y PHP la carga. Para eso hubo que arreglar el TLS del kit: xdebug.org ya solo habla TLS
1.3 y el kit forzaba 1.2. Falta: que con el `php.ini` en modo debug y la extension "PHP
Debug" de VS Code, poner un breakpoint y F5 ("Listen for Xdebug") para en el 9003 al
navegar contra `Start-PhpServer`. Ojo si el formato de nombres o el sitio del SHA-256
en la pagina de xdebug.org cambian (hoy el SHA va en el `title` del enlace).

Y con Xdebug ya activo: que las pruebas (88), el lint (89), el analisis (90) y el estilo
(91) dicen "Xdebug apagado mientras dura", no sale el aviso de "Could not connect to
debugging client" y van mas rapido que antes (el lint de un proyecto grande, sobre todo).
Y que con `set XDEBUG_MODE=debug` en la consola, un breakpoint en una prueba para.
Cubierto por pruebas: el modo que hereda cada `php` (tambien el lint en paralelo), con un
`php.exe` de mentira; falta con Xdebug de verdad.

### 10. Depurar en VS Code sin pelearse con el editor

La logica testeable va con mutacion (que extensiones faltan, que VS Code se elige), pero
aqui no hay VS Code, asi que falta verlo en el equipo:

- Con `Start-AndroidApp -Depurar` (opcion 61), que el "Extension Pack for Java" se
  instala solo en tu VS Code -el del equipo- si no estaba, y que al abrirse el
  workspace no hay que instalar nada a mano.
- Con `Start-PhpDebug` (opcion 85), lo mismo con "PHP Debug".
- En la red del trabajo, que la instalacion pasa por el proxy (si falla, el mensaje
  tiene que decirlo y no quedarse callado).
- Que el proyecto se abre en el MISMO VS Code donde se instalo la extension, y que el
  kit dice cual ("Editor para depurar: VS Code del equipo"). Con VS Code del equipo
  instalado, no tiene que abrirse el portable del kit.
- Modo restringido: que tras confiar UNA vez las carpetas que dice el kit (la de tus
  proyectos y `Android\vscode`), el workspace de depuracion de Android ya no abre
  restringido, tampoco con otro proyecto de la misma carpeta. Comprobar en particular
  que con el workspace de dos carpetas basta con eso (la documentacion de VS Code no
  aclara del todo como trata la confianza en un .code-workspace).
- `Doctor`, seccion *Depuracion (VS Code)*: que nombra el mismo editor que luego usan
  las opciones 61 y 85, y que la extension que falta pasa a "instalada" despues de
  depurar una vez.

### 11. Compilar sin red (--offline) si no cambiaron las dependencias

Probado con un gradlew.bat de mentira (con mutacion); falta con Gradle de verdad:

- Con el proyecto de 2019 (Gradle 5) y con uno actual: la segunda compilacion dice
  "Sin cambios en las dependencias" y tarda menos que la primera, en la red del
  trabajo.
- Que tras anadir una dependencia nueva va con red sola, y que tras la opcion 74
  (limpiar la cache) tambien.
- Que si la cache no tiene algo, el mensaje de Gradle de esa version lo reconoce
  `Test-GradleOfflineMiss` y repite con red (en Gradle 5 y en el actual).
- Con `-Pruebas` la primera vez: las pruebas resuelven librerias que compilar no
  baja, y por eso llevan su propia nota.

Y la cache de compilacion y los modulos en paralelo (`--build-cache --parallel`):
probado con Gradle 5.1.1 (JDK 8) y 9.9.0 (JDK 21) de verdad, en un proyecto Java de dos
modulos: los dos aceptan las opciones y, tras `clean`, la compilacion sale de la cache
(`FROM-CACHE`). Falta con una app Android de verdad (AGP): que tras borrar `build\` la
siguiente compilacion es claramente mas rapida, que la APK que sale se instala y
funciona igual, y que un proyecto con `org.gradle.caching=false` en su
`gradle.properties` compila sin cache.

### 12. Cada proyecto PHP con su linea de PHP

Probado con instalaciones de mentira (con mutacion); falta con dos PHP de verdad (p. ej.
8.4 y 8.2) y un proyecto que pida `"^8.1 <8.4"`:

- Que el servidor (84), las pruebas, el lint (89), revisar (83) y `composer install`
  usan la 8.2 y lo dicen en una linea; y que Xdebug (85) se instala en esa misma 8.2.
- Que con un proyecto que no pide version todo sigue con la 8.4 sin decir nada.
- Que una instalacion de PHP anterior al marcador de origen (sin `.criisdevkit-origen`)
  saca bien su version completa preguntandole a php.

Y **actualizar PHP sin perder el `php.ini`** (`Setup-PhpEnv -Actualizar`, lo que propone
`Update-Env`): cubierto por pruebas con mutacion (que lleva, cambiar las carpetas, y que
con el de antes en uso no cambia nada), y `Update-Env` comprobado contra windows.php.net,
getcomposer.org y mariadb.org de verdad (lee bien las versiones y propone `-Actualizar`).
Falta aplicarlo de verdad cuando salga un parche nuevo de PHP: que el nuevo arranca con
el `php.ini` de antes, Xdebug sigue (la 85 no hace falta) y Composer queda al dia.

### 13. Abrir un enlace en la app (opcion 67)

El paso por Windows se probo con un .exe de verdad y el shell del telefono con un
lector equivalente (con mutacion); falta con un telefono y una app con deep links:

- Que `miapp://producto/42?a=1&b=2` llega ENTERO a la app (mirar el `intent.data` en
  el registro, opcion 63), y que dice que pantalla lo abrio y cuanto tardo.
- Con un scheme que la app no declara: "no tiene ninguna pantalla que abra ese
  enlace", y codigo 1.
- Con la app ya delante y la actividad en `singleTop`: "la app ya estaba delante".
- `-SinPaquete` con un `https://` no verificado: sale el navegador o el selector.

### 14. Ajustes del telefono para probar (opcion 68)

Probado con un telefono de mentira que responde como el de verdad (las salidas,
sacadas del codigo de Android) y el paso por Windows con un .exe de verdad (con
mutacion); falta con telefonos de verdad, uno Android 14 (`-Api 34`) y uno Android 8:

- En el 14: `-Tema oscuro -Letra 1,3 -Red no -Animaciones no -Idioma ar` cambia los
  cinco, la app abierta se rehace al momento, y en arabe se ve de derecha a izquierda.
- `-Restaurar` lo deja todo como estaba, y el archivo de
  `/data/local/tmp/criisdevkit-ajustes.txt` desaparece.
- Cerrar el emulador entre medias (o cambiar de PC con un movil USB) y que `-Restaurar`
  siga sabiendo como estaba.
- En el 8: tema, letra y animaciones si; idioma y red dicen que hace falta uno mas
  nuevo, sin tocar nada.
- Un movil de verdad que no deje escribir en `/data/local/tmp`: no cambia nada y lo dice.
- La bateria (`-Bateria 15`): la app ve el 15% sin cargar, y `-Restaurar` la devuelve a la
  de verdad (`dumpsys battery reset`); en el 8 y en el 14, y en un movil por USB.
- La ubicacion (`-Ubicacion 19.4326,-99.1332`) en el emulador: una app con mapa (o Google
  Maps) se va ahi, y `-Restaurar` la devuelve a la de fabrica. En un movil, que lo dice.

### 15. Informe de la app para un ticket (opcion 64)

Probado con un telefono de mentira y, de punta a punta, con un adb.exe compilado que
saca el registro y la foto byte a byte (con mutacion); falta con uno de verdad:

- Con la app recien caida: `crash.txt` trae la traza entera y `RESUMEN.txt` la version
  de la app, el modelo y el Android correctos.
- Que `registro-app.txt` coge lo de la app aunque se haya cerrado y vuelto a abrir
  (otro proceso), y nada de otras apps.
- Con un movil por USB: sin `registro.txt` (salvo `-TodoElRegistro`) y sin su numero de
  serie en ningun archivo.
- `-Completo`: que el bugreport llega dentro del `.zip` y cuanto tarda.
- Que el `.zip` se abre bien en el Windows del trabajo y se adjunta al gestor de tickets.

### 16. Analisis estatico de PHP (opcion 90)

Probado de verdad en casa con PHP 8.4: baja PHPStan 2.4.0 y 1.12.34 de GitHub contra su
SHA-256, y encuentra los errores de un proyecto de ejemplo. Falta en el equipo del
trabajo:

- Que `api.github.com` y la descarga del phar pasan por el proxy de la empresa (y si
  hay espejo interno, que lo tenga).
- Con un proyecto de verdad con su `phpstan.neon` y `vendor\`: que usa su PHPStan y su
  configuracion, y cuanto tarda.
- Que PHPStan en paralelo (abre conexiones en 127.0.0.1 entre sus procesos) no hace
  saltar el aviso del firewall.
- Un proyecto con Psalm en `vendor\bin`.

### 17. Estilo de codigo PHP (opcion 91)

Probado de verdad en casa con PHP 8.4: el PHP-CS-Fixer del kit (3.95.33, bajado contra
su SHA-256) revisa, ensena el diff y arregla un proyecto con CRLF sin cambiarle los
saltos de linea ni dejarle archivos, y guarda la copia; y un PHPCS 4.0 en `vendor\bin`
revisa y arregla con phpcbf. La cache (en `estilo-cache`), tambien de verdad con PHP
8.4.28 y PHP-CS-Fixer 3.95.33: un archivo mal formateado sigue saliendo en la segunda
revision, tras arreglar no queda nada, uno que se estropea despues se ve, y al proyecto
no le deja nada; con 300 clases de unas 250 lineas, revisar pasa de 4,6 s a 3,0 s.
Falta:

- Un proyecto Laravel de verdad con Pint en `vendor\bin` (su `--format=json` viene del
  codigo de Pint, no de haberlo ejecutado).
- Un proyecto con su propio `.php-cs-fixer.dist.php` y `vendor\`.
- En el equipo del trabajo: que la descarga pasa por el proxy.

### 18. La consola del framework (opcion 86)

Probado en casa con PHP 8.4 y un `artisan` de prueba: los argumentos llegan tal cual
(`-v`, `--env=prod`, con espacios), desde la carpeta del proyecto y con su codigo de
salida. Falta con proyectos de verdad:

- Un Laravel: `migrate`, `make:controller`, y `tinker` y `serve` (interactivos, Ctrl+C).
- Un Symfony: `bin/console cache:clear` y `debug:router`.
- En el trabajo, un comando que salga a internet con `-ConProxy`, y que la app sigue
  llegando a lo de `localhost`.

### 19. Los scripts de Composer (opcion 87)

Probado en casa con PHP 8.4 y Composer 2.11 de verdad: la lista, los argumentos (con
`-v` y espacios), un `php` a secas, varios comandos seguidos y el codigo de un script
que falla. Falta:

- `composer run dev` de un Laravel 11 de verdad (servidor, cola y Vite a la vez) durante
  mas de 5 minutos, y que Ctrl+C lo para todo.
- En el trabajo: un script que descarga algo, por el proxy, y que `composer install`
  (82) sigue funcionando igual con el `NO_PROXY` nuevo.
- La Node del kit en el PATH (81, 86 y 87): probado en casa que, sin Node en el PATH,
  `node`, `npm` y `npx` arrancan con la que pone el kit (una Node de verdad), pero sin
  PHP del kit. Falta, en el portatil del trabajo (sin Node propia): `composer run dev`
  de un Laravel con Vite, y un `npm install` desde el shell de PHP (81) por el proxy,
  que necesita la CA de la empresa.

### 20. Vulnerabilidades de las dependencias (opcion 83, -Audit)

Cubierto por pruebas con mutacion contra el JSON que escribe `composer audit` (con un
aviso de Composer mezclado, listas vacias, avisos como objeto, abandonados), y la llamada
contra un `php.exe` de mentira. Aqui no habia PHP instalado: falta verlo con Composer de
verdad, en un proyecto con un `composer.lock` que tenga alguna dependencia vulnerable
(p. ej. una version vieja de `symfony/http-kernel`), y en el trabajo, por el proxy.

### 21. Un movil por Wi-Fi (opcion 75)

Cubierto por pruebas con mutacion, y el comando entero contra un adb de mentira que
finge el movil (emparejar con codigo, conectar, `tcpip`, su IP, desconectar). Con el
adb 37 de verdad, contra un puerto cerrado de 127.0.0.1: `connect` sale con 0 y su
error llega en espanol (se reconoce por el 10061), y `pair` dice "protocol fault" (el
kit lo explica como puerto o red, no como codigo). Falta, con un movil de verdad:

- Android 11 o mas: emparejar con el codigo y conectar; que despues el registro (63) o
  la 60 con `-Usb` lo usan; y que no salta ningun aviso del firewall.
- Un Android 10 o anterior con `-DesdeUsb`, y quitar el cable despues.
- En el trabajo: si la Wi-Fi de la empresa deja que se vean el PC y el movil, o hace
  falta el punto de acceso del movil (y que asi funciona).

### 22. Los permisos de la app (opcion 76)

Cubierto por pruebas con mutacion contra un telefono de mentira que contesta como
Android 14 (`dumpsys package` con sus permisos por usuario, `pm grant`, `revoke` y
`clear-permission-flags`), y el comando entero contra un adb de mentira. Falta con un
telefono de verdad:

- El emulador del kit (Android 8): que `dumpsys package` lista los permisos que concede
  el usuario como espera el kit, y que `-Reiniciar` dice que ese Android no sabe borrar
  el "no volver a preguntar" (si es asi).
- Uno de Android 13 o mas: quitar la camara y ver que la app la vuelve a pedir;
  `-Reiniciar` con uno marcado "no volver a preguntar", y que vuelve a salir el aviso.

### 23. Medir la app (opcion 77)

Cubierto por pruebas con mutacion contra las salidas de Android 14 y de Android 8
(`resolve-activity`, `am start -W`, `dumpsys meminfo` y `gfxinfo`), y el comando entero
contra un adb de mentira (la primera medida, la comparacion con la anterior, la
fluidez). Falta con un telefono de verdad:

- El emulador del kit (Android 8): que `cmd package resolve-activity --brief` existe y da
  la pantalla de inicio, que `am start -S -W` dice `TotalTime` (no tiene `LaunchState`),
  y que el `TOTAL:` de su `meminfo` es el del resumen.
- Que la media de 5 arranques es estable (de una vez a otra, sin tocar nada, se parece),
  y que con `-Fluidez` se mueven los numeros al desplazar una lista.

### 24. El registro del proyecto PHP en vivo (opcion 92)

Cubierto por pruebas con mutacion (los formatos de Monolog, CodeIgniter 4, CakePHP y
Yii 2; las trazas con vendor\; leer el final de un archivo de mas de un trozo), y el
comando de verdad en otro proceso: sigue lo que se escribe y pasa solo al archivo del
dia siguiente. Con PHP 8.4 de verdad escribiendo 200 entradas con `LOCK_EX` (lo mas
estricto) mientras el kit miraba: PHP no fallo ninguna y el kit las vio todas, en
orden. Falta con un proyecto de verdad:

- Un Laravel con `php artisan serve` (84) o el servidor del kit: provocar un error en una
  pagina y verlo salir en rojo con su traza resumida.
- Un Symfony (`var\log\dev.log`) y, si hay a mano, un CodeIgniter 4.

### 25. La cobertura de las pruebas PHP (opcion 88, -Cobertura)

Probada de punta a punta con PHP 8.4.28, Xdebug 3.5.3 bajado por el kit (cargado solo
para esa ejecucion con `-d zend_extension`) y PHPUnit 11, en un proyecto cuyo
`phpunit.xml` no decia que medir: el kit le paso `--coverage-filter` con su `src`, el
resumen salio bien (25% de las lineas, 1 de 4) y el informe HTML tambien. Falta:

- Con Pest, y con un Laravel de verdad (su `phpunit.xml` trae `<source>`).
- En el trabajo, la descarga de Xdebug por el proxy.

### 26. MariaDB portable (opciones 93 y 94)

Probada de punta a punta en casa con los comandos de verdad (MariaDB 11.8.10 y 12.3.4 de
mariadb.org, PHP 8.4 con PDO): instalar, preparar los datos, arrancar solo en 127.0.0.1,
crear la base de un proyecto, conectar desde PHP, actualizar con `mariadb-upgrade`,
cambiar la clave, negarse a abrir con una version mas vieja, parar y quitar. Falta:

- Un Laravel de verdad con el `.env` que da `-CrearBase`: `php artisan migrate` (86).
- En el portatil del trabajo: la descarga por el proxy, que el antivirus deje arrancar
  `mariadbd.exe` desde la carpeta de trabajo, y que no salte ningun aviso del firewall.

### 27. Una app con sabores (opciones 60, 61 y 62, -Variante)

Probado con build.gradle y .kts escritos a mano (Groovy y Kotlin, una y dos dimensiones,
comentarios y cadenas con llaves) y con un gradlew.bat de mentira, con mutacion. Falta
con una app de verdad con dos sabores (`dev` y `prod`, con `applicationIdSuffix`):

- Que la 60 pregunta cual, compila solo ese (`assembleDevDebug`), instala su APK y abre
  la app con su paquete (`com.empresa.app.dev`); y que Intro, Intro repite el mismo.
- Que la 61 saca la lista para VS Code de `devDebug` (con `src\dev\java`) y depura; y
  que con una variante que no existe, el aviso nombra las que hay (lo escribe el script
  de inicio de Gradle: probarlo con el AGP de 2019 y con uno actual).
- Que la 62 ejecuta `testDevDebugUnitTest` y el resumen y el informe son de esa tarea.

### 28. Llevar PHP y MariaDB a otra maquina (43 y 44)

Probado en casa con PHP 8.4.28 y MariaDB 12.3.4 de verdad, entre dos carpetas de
trabajo (el `php.ini` con las rutas de destino, sus extensiones y el HTTPS; MariaDB
arrancando con datos recien preparados). Falta entre los dos equipos de verdad, con el
USB:

- `Import-Env` del bundle entero en el equipo del trabajo: que PHP queda en el PATH,
  que la 81 (su consola) y la 84 (el servidor) lo usan, y que el antivirus deja
  arrancar el `mariadbd.exe` traido.
- Un PHP con Xdebug: que depurar (85) funciona alli sin volver a bajar la DLL.
- Con la CA de la empresa en el bundle: que Composer sale por la red del trabajo; y con
  `-SkipCert`, que el `cacert.pem` llega sin ella.

### 29. Extensiones de fuera de PHP en el equipo del trabajo (opcion 95)

Probado en casa con PHP 8.3.37 de verdad: Phalcon 5.24.1 (la mas nueva) y 5.9.3 (con
`-Version`) bajadas, comprobadas, activadas y cargando; `pdo_pgsql` activada sin bajar
nada; quitar las dos; Phalcon 4.1.2 rechazada en la 8.3 (solo la hay para 7.3 y 7.4); y
un nombre que no existe. Falta en el equipo del trabajo:

- Que el proxy deja llegar a `pecl.php.net` y `downloads.php.net` (Doctor los prueba en
  su seccion de red) y la 95 baja Phalcon por el.
- Que el antivirus deja a PHP cargar `php_phalcon.dll` (no viene firmada).
- La linea de PHP que necesita de verdad un proyecto con Phalcon: con sus dependencias
  instaladas (`composer install`), lo que pidan en su `composer.lock`.
- Phalcon 4 en PHP 7.4 (para un servicio con el framework de antes): en casa, con PHP
  7.4.33, la 95 pone psr 1.2.0 sola y Phalcon 4.1.2 carga. Falta con el proyecto de
  verdad y su `composer install`.
- Conectar de verdad a un SQL Server de la empresa con `pdo_sqlsrv`. En casa: la 5.13.3
  en PHP 8.3, con los ODBC 17 y 18 instalados, coge el 17 (el error de conectar a un
  servidor que no existe lo dice: `[ODBC Driver 17 for SQL Server]`); sin servidor no se
  ha podido ver el login ni el cifrado.

### 30. El servidor con el `.htaccess` y las variables, con una app de verdad (84 y 97)

Probado en casa con PHP 8.3.37 de verdad (`Start-PhpServer` entero, en un sandbox): una
app con el `.htaccess` de Phalcon recibe `_url=/<ruta>` y la consulta detras, la cabecera
`Authorization`, sus `SetEnv` y `php_value`, y sus variables guardadas con la 97 (una
cifrada) en `getenv()` y `$_SERVER`; y su `config.json`, `.env` y `.git` dan 404 pedidos
de todas las formas (mayusculas, nombre corto `CONFIG~1.JSO`, `::$DATA`, `..`). Falta en
el equipo del trabajo, con un proyecto de verdad y sus dependencias instaladas:

- Que la app arranca con la 84 y responde en sus rutas: con la variable de su
  configuracion (la que lee su framework con `getenv()`; su nombre y su formato estan en
  el codigo del framework, dentro de `vendor`) guardada con la 97. Si es la ruta del
  archivo, `-Valor`; si es el JSON entero, `-DesdeArchivo` (va cifrado si lleva claves).
- Que una variable cifrada (DPAPI) se descifra alli: misma cuenta de Windows, mismo equipo.
- Lo que diga el arranque en "no se imita" con su `.htaccess` real.
- Todos los servicios del sistema a la vez con la 99 (cada uno con su PHP y su puerto de
  produccion), y el frontal llamandolos. En casa, dos a la vez (uno en PHP 8.3 y otro
  fijado en 7.4), cada uno respondiendo con su PHP, y `-Parar` cerrandolos.

### 31. Las credenciales de Composer con los repositorios privados de verdad (98)

Probado en casa con Composer 2.11.4 contra un repositorio Composer de mentira que pide
usuario y clave (un `php -S` que da 401 sin ellas): sin credenciales, la 82 avisa y
Composer da 401; con las de la 98 (cifradas), las recibe por `COMPOSER_AUTH`, baja el
`packages.json` y el zip, instala, y no queda ningun `auth.json` en claro. Falta en el
equipo del trabajo, con un proyecto de verdad:

- El Nexus de la empresa con su usuario y clave: `composer install` (82) entero.
- El GitLab de la empresa (repositorio `vcs`): Composer lo lee con git, con el usuario y
  un token personal (`read_repository`) como clave. Que git esta en el PATH (la 83 lo
  dice) y que el clone pasa por el proxy.
- La 83 con ese proyecto: que lista los dos servidores con "credenciales guardadas".

### 32. Una copia de paquetes y los avisos de seguridad, en el equipo del trabajo (82)

Probado en casa con Composer 2.11.4, PHP 8.4 y una copia real (la carpeta `vendor` de
otro proyecto): de la copia sale solo el framework de la casa (Packagist dice 404), y
forzado en el proyecto que pedia una version mas nueva; lo demas, de Packagist; el
`composer.json` no cambia y el temporal se borra. Las versiones que piden esos
proyectos tienen avisos de seguridad: Composer no las instala, y con "si" (o
`-PermitirVulnerables`) si. Falta en el equipo del trabajo:

- La 82 con `c` y la copia en cada proyecto que la use: que pregunta si usar la version
  que no encaja, que instala, y que la proxima vez Intro ya usa la copia recordada.
- Que Packagist responde desde la red del trabajo (si no, "Packagist no respondio" y
  todo sale de la copia).
- La pregunta de los avisos de seguridad con el Composer que tenga ese equipo, y que el
  proyecto arranca despues con la 84.

### 33. Adaptar el codigo de Phalcon 4 a 5 y de dblib a sqlsrv, en el equipo del trabajo (83)

Probado en casa con un proyecto de Phalcon 4 de verdad (solo su codigo, con un
`config.json` vacio): los cambios que ensena son los esperados, `php -l` limpio, y con
PHP 8.4 y Phalcon 5.9.3 arranca (la raiz lista sus rutas y una ruta llega a conectar).
Con Phalcon 5.24.1 no arranca, pero por el framework de la casa (su `Application`
redeclara `$eventsManager` sin tipo, y las Phalcon 5 recientes lo tipan), no por la
adaptacion. Falta en el equipo del trabajo:

- La 83 sobre ese proyecto: que ensena los cambios, que pregunta, y que despues de "s"
  la revision ya dice Phalcon 5 y sin `dblib:`.
- Que conecta con el SQL Server de verdad por `sqlsrv:` (y si hace falta el puerto).
- La 83 y `d`: que lo deja como estaba.

### 34. Probar los repositorios privados de verdad (98, -Probar)

Probado en casa contra servidores de mentira en 127.0.0.1: uno que contesta (200, 401,
404), un puerto cerrado y uno que corta la conexion segura nada mas empezar (como el
Nexus del trabajo). Falta en el equipo del trabajo:

- La 98 y `p` con cada proyecto: que del Nexus dice "se corta la conexion segura", y del
  GitLab que ya no existe, por que.
- Con un repositorio que si responda (si algun dia hay acceso): que dice si las
  credenciales valen y si tiene lo de la casa.

### 35. La 82 y la 83 prueban antes los repositorios privados (82 y 83)

Probado en casa con la 82 entera (Composer 2.11.4): un proyecto con Packagist apagado y
dos repositorios muertos (un puerto cerrado y un nombre que no existe) dice por que no
responde cada uno, se los salta, enciende Packagist e instala lo publico; su
`composer.json` no cambia. Falta en el equipo del trabajo:

- La 82 en un proyecto con el Nexus y el GitLab que no responden: que lo dice antes de
  Composer, sin el `curl error 35`, y que con la copia recordada la usa sola.
- La 83 en ese proyecto: que los dos salen como problema, con el porque (y, con `vendor\`
  ya instalado, solo como aviso, y termina bien).

### 36. La interfaz del sistema llamando a las APIs de este equipo (99, -Interfaz)

Probado en casa con la interfaz de verdad (su `dist` compilada): el kit encuentra las 3
direcciones de las APIs de este equipo entre unas 50, y su servidor sirve la pagina, su
configuracion y sus librerias. Falta en el equipo del trabajo:

- La 99 con la interfaz y las 3 APIs en sus puertos de produccion: que pregunta el cambio,
  que se abre en el navegador, que se inicia sesion, y que las pantallas de esas APIs
  llaman a 127.0.0.1 (F12, Red) y las demas a su servidor.
- La 99 y `d`: que la interfaz vuelve a llamar a su servidor.
- La primera vez, la pregunta del servidor de las demas APIs: con el que te den, que
  sus pantallas llaman a ese (F12, Red); y la 99 y `s` para cambiarlo.

### 37. Las conexiones a base de datos de cada API (97, b)

Probado en casa con los `config.json` de verdad (solo leidos): encuentra sus secciones,
las vacias y las que lee el codigo y faltan. Escribir y deshacer, con copias de prueba.
Falta en el equipo del trabajo:

- La 97 y `b` con cada API y los datos que te den: que la API conecta (una ruta que vaya
  a la base) y que la proxima vez Intro lo deja igual.
- En una API con el `config.json` vacio: crear sus secciones.
- La 97 y `b d`: que el `config.json` vuelve a estar como estaba.

### 38. Lo demas que lee cada API de su config.json (83, 97 b y 99)

Probado en casa con los `config.json` y el codigo de verdad (solo leidos, y una copia
con valores inventados): en las APIs que estaban bien no avisa de nada; en la que leia
una URL para un SoapClient y tenia en su lugar una conexion (la creaba asi la 97 `b` de
antes del 17/12/2026), lo dice en rojo con su archivo y su linea. Falta en el equipo del
trabajo:

- La 83 y la 99 `e` con esa API antes de arreglarla: que salen en rojo y la 83 con 1.
- Con la URL puesta a mano en su `config.json`: que ya no avisan y que la API contesta
  (la pantalla que la llama).


## Decisiones tomadas

### No hay manifiesto de hashes de lo instalado

`Verify-Env` comprueba la firma Authenticode, que la instalacion este completa y que
la version de dentro sea la que dice la carpeta. Lo que **no** hace es guardar el
SHA-256 de cada archivo al instalar para compararlo despues.

Se estudio y se descarto, y no por lo que costaria mantenerlo: **el kit modifica sus
propias instalaciones a proposito**.

| Que lo modifica | Que carpeta |
|---|---|
| `Use-CorpCert` | el `lib\security\cacerts` **dentro** de cada JDK |
| Abrir VS Code | su `data\`, que es lo que lo hace portable |
| `pip install` | dentro de la carpeta de ese Python |
| `Setup-AngularEnv` | el `npm-global\` de Angular |
| Instalar un JDK nuevo | regenera los shells de Maven y Gradle |

Un manifiesto del arbol completo se pondria rojo **la primera vez que alguien use la
CA de su empresa**, y despues con cada paquete de pip y cada extension. No seria un
fallo suyo: seria contar la verdad sobre carpetas que estan pensadas para cambiar.

Y ese es el dano: un verificador que avisa en falso se acaba ignorando, y se lleva por
delante al que si funciona.

### El hueco de Maven y Gradle, y por que tampoco se tapa (todavia)

Maven y Gradle se lanzan con un `.cmd`, y a un script por lotes no se le aplica
Authenticode: son los dos unicos runtimes donde `Verify-Env` no puede decir nada de
la firma. Se investigo a fondo y **se decidio dejarlo**, pero el trabajo de
averiguarlo esta hecho y vale la pena no repetirlo.

**Lo que ya esta cubierto**, y conviene no olvidarlo antes de preocuparse:

| | |
|---|---|
| Maven | el zip se verifica contra su `.sha512` oficial (`Get-MavenRelease`) |
| Gradle | contra el `checksumUrl` de su API (`Get-GradleRelease`) |

O sea que "de donde vino el zip" esta resuelto. El hueco es solo lo que pase
**despues** de instalar.

**Que se podria tocar sin que nadie se entere**, de peor a menos malo:

- `bin\mvn.cmd` y `bin\gradle.bat`: texto plano, y se ejecuta en cada compilacion.
- Los `.jar` de `lib\`: el codigo real, mas dificil de manipular y de notar.

**Por que aqui SI seria viable un manifiesto**, al reves que en el resto del kit:
los shells que genera el kit van a la RAIZ de la carpeta del runtime
(`Join-Path $ToolPath $nombre`, en `Write-BuildToolShell`), no dentro de `bin\`. De
`bin\` el kit solo lee, para componer el PATH. **`bin\` y `lib\` no cambian nunca
despues de instalar**, asi que hashearlos no puede dar falsas alarmas, que es
justo lo que hunde la idea en Java, Python y VS Code.

Con eso la cadena quedaria entera: zip verificado contra la fuente oficial, hash de
lo extraido, y comparacion en cada `Verify-Env`. Lo suyo seria `bin\` **y** `lib\`:
la diferencia de coste son un par de segundos, y cubrir solo el lanzador deja una
asimetria rara de explicar. El unico riesgo de mantenimiento es que `-Force` tiene
que REGENERAR el manifiesto; si no, reinstalar Maven deja a `Verify-Env` gritando
contra el manifiesto viejo, que es el fallo que se queria evitar.

**Y aun asi no se hace**, por tres razones:

1. **El atacante no existe.** Lo que tenga permiso para editar `mvn.cmd` en tu perfil
   tiene puertas mejores y ya abiertas: el perfil de PowerShell, la clave `AutoRun`
   de cmd -que usa el propio `Use-Env`-, la carpeta de Inicio, las tareas
   programadas. Blindar una mientras siguen abiertas doce no es seguridad: es la
   apariencia de seguridad, que es peor porque tranquiliza.
2. **Lo que si pasa ya esta cubierto.** En estas maquinas lo que falla no es la
   manipulacion, es un zip a medias, un antivirus que se lleva un archivo o un proxy
   que corrompe la descarga. `Verify-Env` ya lo caza, y los checksums lo cazan antes.
3. **Va contra la disciplina del kit.** Casi cada prueba de aqui cubre un fallo que
   existio de verdad. Esta seria la primera escrita contra una hipotesis, teniendo
   sin verificar las comprobaciones de arriba, donde el kit podria estar roto ahora.

**Cuando rehacer esta decision**, sin volver a investigar nada: si alguien pide
demostrar que un entorno no se ha tocado (auditoria, seguridad corporativa), o si
aparece un incidente real de binarios manipulados. Ahi deja de ser hipotesis, el
diseno ya esta arriba y la pieza de partida existe: `Get-InstalledRuntimeSha256`,
que Python ya usa para anotar el suyo.

Lo mismo justificaria el manifiesto general: un binario cambiado que siga estando
firmado es lo unico que Authenticode no ve.
