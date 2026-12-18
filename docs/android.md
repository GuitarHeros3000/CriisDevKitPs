# Android

Compilar una app de Android (Java o Kotlin) y abrirla en un telefono virtual ligero,
de una vez, sin permisos de administrador y sin Android Studio. Todo dentro del
equipo: ni servicios externos ni dispositivos conectados.

> Parte de la documentacion de **CriisDevKit**. Vuelta al [README](../README.md).

## Antes de nada: el emulador necesita una casilla de Windows

El emulador solo va rapido si Windows le deja usar la virtualizacion del procesador,
y eso es la **"Plataforma del hipervisor de Windows"**. Activarla pide admin (una
casilla en *Caracteristicas de Windows* y reiniciar), pero comprobar si ya esta
activada no lo pide:

```powershell
(Get-CimInstance Win32_OptionalFeature -Filter "Name='HypervisorPlatform'").InstallState
```

`1` es activada. Si sale otra cosa, el emulador no arranca y eso es lo que hay que
pedir a IT; compilar si se puede igual, porque no necesita nada de esto. El kit lo
comprueba **antes** de bajar el emulador (mas de 1 GB), y `Doctor` lo dice aunque no
este instalado.

Y el kit, **fuera de OneDrive**: instala todo junto a su carpeta, y el SDK con el
emulador son unos 2 GB que OneDrive intentaria subir.

## Como se usa: una sola opcion

```
Menu.bat  ->  60  Compilar y probar una app  ->  la carpeta del proyecto
```

La carpeta del proyecto es la que tiene `gradlew.bat`. Con eso, el kit:

1. **Lee el proyecto**: con que version del plugin de Android (AGP) se compila, y
   de ahi que JDK, plataforma y build-tools pide.
2. **Instala lo que falte**, solo la primera vez: el JDK que toque, el SDK, el
   emulador y un telefono virtual. Pregunta por la licencia de Google (se contesta
   `SI`). Son hasta 1,3 GB y unos minutos.
3. **Compila** (`gradlew :app:assembleDebug`, acotado al modulo de la app: en un
   proyecto con varios modulos no recompila los demas, y Gradle arrastra solo las
   dependencias que la app usa; sale el mismo APK, mas rapido). La primera vez
   Gradle baja tambien su version y las librerias del proyecto. Si compila con
   avisos (deprecaciones de API, de Kotlin o de Gradle), al terminar los resume
   -cuantos y cuales- para que no se pierdan entre la salida.
4. **Abre la app en el telefono**: lo arranca, o usa el que ya este abierto, la
   instala y la abre. Instala siempre la de **depuracion** que compilo Gradle
   (`apk\debug\`, o `apk\<sabor>\debug\`), aunque haya una release mas reciente: tras
   firmar una release (73) y volver a la 60 sin cambios, antes instalaba la firmada.

Las siguientes veces la carpeta ya sale por defecto: **Intro**, y en menos de un
minuto la version nueva esta abierta en el telefono, que se queda abierto entre una
y otra. El ciclo de trabajo es ese: cambiar el codigo, opcion 60, Intro.

Si la app **se cae nada mas abrir**, no hace falta ir a buscar por que: se ensena ahi
mismo su ultimo crash (el `FATAL EXCEPTION` con su traza). El kit vacia el buffer de
crash antes de abrir, asi que lo que sale es de ese arranque, no uno viejo.

Si compilas y la APK sale **identica** a la que ya tiene el telefono (compilaste sin
tocar nada, o solo cambiaste un comentario), se **salta el instalar** y solo la abre:
compara el hash de la APK con el de la ultima vez y, si coincide y la app sigue ahi,
no reinstala. Se guarda por telefono y paquete en
`%LOCALAPPDATA%\CriisDevKit\android-apk-instaladas.txt`.

Con el mismo hash se ahorra tambien leer la APK con `aapt` (su paquete, su minSdk...):
lo que dijo de una APK se guarda en `%LOCALAPPDATA%\CriisDevKit\android-apk-badging`
y, si la APK es identica, se lee de ahi en vez de lanzar `aapt` otra vez. Vale para
abrirla, para ver lo que escribe (63) y para inspeccionarla (72). Se guardan las 100
usadas mas recientemente; borrar esa carpeta no rompe nada.

La opcion **65** abre solo el telefono, sin compilar nada. La **61** y la **63**, mas
abajo: depurar la app en VS Code, y ver lo que escribe. La **74** limpia la cache de
Gradle (`Clear-AndroidGradle.bat`) cuando una compilacion se queda rara: para los
daemon de Gradle (tambien los de Android Studio, y lo dice antes de preguntar) y
borra `caches\` y `daemon\` de la carpeta de Gradle -la de `GRADLE_USER_HOME` si la
tienes, y si no `~/.gradle`- y el `build\` del proyecto; conserva las distribuciones
de Gradle (no las vuelve a bajar) salvo `-ConGradle`. La siguiente compilacion tarda
algo mas porque vuelve a resolver las dependencias.

**Sin red si no cambiaste las dependencias.** Si desde la ultima compilacion con red
que salio bien no cambio ningun `build.gradle`/`.kts` (de ningun modulo), ni el
catalogo de versiones (`libs.versions.toml`), ni `gradle.properties`, ni el wrapper, ni
el codigo de `buildSrc\`, Gradle va con `--offline`: no consulta ningun repositorio,
asi que va mas rapido por el proxy y compila igual sin red o sin VPN. Lo dice al
compilar ("Sin cambios en las dependencias..."). Cambiar tu codigo no cuenta: solo lo
que decide que se baja.

- Si con `--offline` a Gradle le falta algo en su cache, **lo repite con red solo**;
  no tienes que hacer nada. Un error de tu codigo no se repite (saldria igual).
- Cada 24 h vuelve a ir con red una vez, como haria Gradle con las versiones
  dinamicas (`1.+`) y los `-SNAPSHOT`. Para refrescarlos ya:  `-ConRed`.
- Va por proyecto y por tarea (compilar, release y pruebas resuelven cosas
  distintas). La nota se guarda en `%LOCALAPPDATA%\CriisDevKit\android-gradle-offline.txt`
  y la opcion 74 la borra con la cache.

**Lo ya compilado no se vuelve a compilar.** Compilar (60, 61 y las pruebas, 62) va con
la **cache de compilacion** de Gradle (`--build-cache`): lo que ya se compilo una vez
con el mismo codigo se reutiliza aunque limpies el proyecto (`build\`) o cambies de
rama y vuelvas. Y con los **modulos en paralelo** (`--parallel`), sin pasar del tope de
2 procesos y 1,5 GB, asi que no gasta mas memoria. Comprobado con Gradle 5.1 y 9.9 de
verdad: tras limpiar, la compilacion sale de la cache (`FROM-CACHE`) en vez de rehacerse.

- La cache vive en `~/.gradle/caches/build-cache-1` (o en la carpeta de
  `GRADLE_USER_HOME`) y Gradle borra sola lo que lleva 7 dias sin usarse. La opcion 74
  la vacia con lo demas.
- Si el `gradle.properties` del proyecto (o el tuyo, en `~/.gradle` o en
  `GRADLE_USER_HOME`) ya dice algo de `org.gradle.caching` u `org.gradle.parallel`, a
  `true` o a `false`, manda el: el kit no pone la suya. Para apagar la cache en un proyecto que se lleve mal con ella:
  `org.gradle.caching=false` en su `gradle.properties`.

Desde una consola es lo mismo:

```powershell
.\bin\start\Start-AndroidApp.bat -Path C:\ruta\del\proyecto
.\bin\start\Start-AndroidApp.bat                      El de la ultima vez
.\bin\start\Start-AndroidApp.bat -Api 30              En un telefono con Android 11
.\bin\start\Start-AndroidApp.bat -SoloCompilar        Sin el telefono
.\bin\start\Start-AndroidApp.bat -Apk C:\ruta\app.apk Una APK ya hecha, sin compilar
                                                      (en el menu: la 60, con la ruta de la .apk)
.\bin\start\Start-AndroidApp.bat -Release             En modo release (assembleRelease)
.\bin\start\Start-AndroidApp.bat -ConRed              Consultando la red aunque no cambiara nada
.\bin\start\Start-AndroidApp.bat -Variante dev        Solo ese sabor, en una app con varios
```

El telefono es Android 8 (API 26) salvo que la app pida uno mas alto (su `minSdk`):
entonces, ese.

- **`-Apk <ruta>`**: instala y abre una APK que ya tienes (la que te pasaron), sin
  proyecto ni compilar. Elige el telefono segun lo que esa APK pida. No se puede
  depurar asi (no hay codigo fuente); para depurar, compila el proyecto con `-Depurar`.
- **`-Release`**: compila `assembleRelease` en vez de debug. La APK de release sin
  firmar no se puede instalar; con `-SoloCompilar` solo se genera (para firmarla y
  repartirla). Se combina con `-SoloCompilar`.
- **`-Variante <sabor>`**: en una app con varios sabores (*product flavors*: `dev`,
  `prod`...), compila, instala, prueba (62) o depura (61) solo ese: `assembleDevDebug`
  en vez de `assembleDebug`, que compila la depuracion de todos y deja varias APK.
  Sin `-Variante`, el de la ultima vez; la primera, el que el proyecto marca con
  `isDefault` o, si no, el primero que declara. El menu lo pregunta (60, 61 y 62) solo
  si la app tiene mas de uno, con el de la ultima vez por defecto: **Intro, Intro**.
  Con varias dimensiones (`flavorDimensions`) la variante junta un sabor de cada una,
  en su orden: `devMin24`. El sabor se lee del `build.gradle` o `.kts` del modulo
  (`productFlavors { dev { } }`, o `create("dev")` en Kotlin); uno declarado de otra
  forma (en un bucle, en otro archivo) no se ve, y entonces se compilan todos, como
  antes, salvo que lo digas con `-Variante`. El ultimo se guarda en
  `%LOCALAPPDATA%\CriisDevKit\android-variante.txt`.

Si una compilacion falla, ademas de ensenar el error de Gradle el kit anade una
**pista** en lenguaje claro para los fallos mas habituales (SDK no encontrado, una
dependencia que no baja, versiones de Java/Gradle que no cuadran, sin espacio...),
como ya hace con PKIX. `Get-GradleErrorHint` tiene la lista. Y si el fallo es del
compilador (Kotlin, Java o recursos), lista los primeros **archivo:linea** para ir
directo al error sin rebuscar en la salida (`Get-GradleErrorLocations`).

## Ver lo que escribe la app (63)

```powershell
.\bin\start\Start-AndroidLog.bat                         La app del ultimo proyecto
.\bin\start\Start-AndroidLog.bat -Paquete com.empresa.app
```

El registro de Android (logcat) mezcla lo de todas las apps y el sistema, cientos de
lineas por segundo. Esto ensena solo lo de tu app: sus `Log.d`, `Log.e`... y sus
errores, `FATAL EXCEPTION` incluido, en color segun la gravedad. Empieza por lo ultimo
que escribio, por si lo que buscas acaba de pasar, y despues sigue en directo.

La sigue aunque se cierre y se vuelva a abrir, que cambia de proceso: se entera por
los avisos del propio sistema y lo dice (`--- la app se cerro`, `--- la app arranca`).
Con varios telefonos abiertos mira el del kit que tenga la app. Ctrl+C para salir.

Se puede acotar y guardar:

```
.\bin\start\Start-AndroidLog.bat -Nivel E                 solo errores (por gravedad: V D I W E F)
.\bin\start\Start-AndroidLog.bat -Etiqueta MiActivity     solo esa etiqueta (por trozo, sin mayusculas)
.\bin\start\Start-AndroidLog.bat -Buscar timeout          solo lineas con ese texto (etiqueta o mensaje)
.\bin\start\Start-AndroidLog.bat -Lineas 1000             cuanto historial ensenar al empezar (por defecto 300)
.\bin\start\Start-AndroidLog.bat -Archivo C:\temp\log.txt  ademas, lo guarda (para un ticket)
.\bin\start\Start-AndroidLog.bat -Crash                   solo el ultimo crash (FATAL EXCEPTION) y su traza
```

`-Nivel W` deja los avisos y los errores; `-Nivel E`, solo errores. `-Buscar` es como un
"grep" dentro del registro (sin distinguir mayusculas). Se combinan entre si. El filtro
lo decide `Test-LogcatLinea`, cubierto con pruebas y mutacion.

Para un ticket, mejor la opcion 64: junta el registro, el ultimo crash, los datos del
telefono y de la app y una foto en un solo `.zip`.

## Captura o video de la pantalla (66)

Guarda lo que se ve en el telefono en un archivo, para un ticket o para ensenar un
fallo: una foto (PNG) al instante, o una grabacion (MP4).

```powershell
.\bin\start\Start-AndroidCapture.bat                      una foto
.\bin\start\Start-AndroidCapture.bat -Video -Segundos 20  un video de hasta 20 s
.\bin\start\Start-AndroidCapture.bat -Salida C:\temp\bug.png   a un archivo concreto
.\bin\start\Start-AndroidCapture.bat -Usb                 en un telefono de verdad
```

Por defecto lo deja en `Imagenes\CriisDevKit-Android` con un nombre por la fecha
(`android-AAAAMMDD-HHMMSS.png`); con `-Salida` se elige la carpeta o el archivo. El
video no pasa de 180 s (el tope del propio telefono). La foto usa `adb exec-out
screencap` (los bytes tal cual, sin que Windows corrompa el PNG); el video, `adb
screenrecord` dentro del telefono y luego lo trae. La ruta y el recorte los deciden
`Get-AndroidCaptureFile` y `Get-AndroidScreenrecordArgs`, cubiertos con pruebas y mutacion.

## Informe de la app para un ticket (64)

Opcion **64**, o `Start-AndroidReport.bat`. Lo que se pregunta siempre en un ticket de
una app ("que version?", "en que movil?", "que Android?", "tienes el registro?") ya
contestado, en un `.zip` para adjuntar:

```powershell
.\bin\start\Start-AndroidReport.bat                               la app del ultimo proyecto
.\bin\start\Start-AndroidReport.bat -Salida C:\temp\ticket-4821.zip
.\bin\start\Start-AndroidReport.bat -Completo                     con el bugreport de Android
.\bin\start\Start-AndroidReport.bat -Usb                          en un movil de verdad
```

| Archivo | Que lleva |
|---|---|
| `RESUMEN.txt` | el telefono (modelo, Android, pantalla, idioma), la app (version, si estaba abierta), los ajustes de prueba de la opcion 68 y el principio del ultimo crash |
| `registro-app.txt` | solo lo de la app: sus procesos (tambien los de antes de cerrarse) y lo que dice de ella el sistema |
| `registro.txt` | todo el registro del telefono (solo con el emulador, mira abajo) |
| `crash.txt` | el ultimo crash de la app, con toda su traza |
| `app.txt` | lo que Android sabe de la app (`dumpsys package`): version, permisos... |
| `pantalla.png` | lo que se veia al hacer el informe (`-SinPantalla` para no) |
| `bugreport.zip` | con `-Completo`: el informe completo de Android. Tarda de uno a tres minutos y pesa decenas de MB |

Por defecto lo deja junto a los informes del Doctor, en `%LOCALAPPDATA%\CriisDevKit\informes`,
con un nombre por la app y la fecha, y ahi se quedan los 20 ultimos (de cualquier app;
con `-Salida` en otra carpeta no se borra nada). Al terminar dice que se junto y, si hay
un crash, su excepcion.

**Lo que no va, o va enmascarado.** En el registro se enmascaran las claves de las
URL (`http://usuario:***@...`) y las cabeceras `Authorization` y `Cookie`, que el
registro de OkHttp escribe tal cual. Lo demas que escriba tu app en el registro va como
esta: revisalo antes de mandarlo. Con un **movil de verdad** no va el registro entero,
que lleva lo de todas sus apps (las personales tambien): solo lo de la tuya, salvo
`-TodoElRegistro`. El numero de serie del telefono no aparece. El bugreport (`-Completo`)
lleva TODO lo del telefono: mandalo solo si el ticket lo pide.

El ultimo crash sale de su propio registro (`logcat -b crash`) y no del mezclado: ahi se
cuelan lineas del sistema en medio de la traza y la cortaban. El registro y la foto se
guardan byte a byte (`Save-AdbSalida`, el mismo camino que la foto de la opcion 66):
leidos por PowerShell, una tilde del registro llegaba rota.

## Ejecutar las pruebas de la app (62)

```powershell
.\bin\start\Start-AndroidApp.bat -Pruebas
```

Ejecuta las pruebas unitarias del proyecto (`gradlew testDebugUnitTest`) y ensena un
resumen: cuantas pasan, cuantas fallan (y cuales, con su `Clase.metodo`) y donde esta
el informe HTML para abrirlo en el navegador. No compila la app ni la abre, y no hace
falta el telefono. Usa el mismo motor que compilar: el JDK que pida el proyecto, y si
la red de la empresa corta el HTTPS, busca y pone el certificado y reintenta.

El resultado sale de los XML de JUnit que deja Gradle, los de esa tarea
(`build\test-results\testDebugUnitTest`): los de otra variante, o los de la release
que ejecuto Android Studio, no se suman. El conteo y la lista de fallos los calcula
`Get-AndroidTestSummary`, cubierto con pruebas y mutacion. El codigo de salida es 0 si
todas pasan y 1 si alguna falla (para un script). En una app con sabores, las del
elegido (`testDevDebugUnitTest`, ver `-Variante` arriba).

## Inspeccionar una APK, sin instalarla (72)

```powershell
.\bin\start\Start-AndroidApkInfo.bat -Apk C:\descargas\app.apk
```

Sin `-Apk` (y en el menu, con Intro) mira la ultima que compilaste del ultimo proyecto.

Dice que es una APK (la que te pasaron, o la que compilaste) sin tocarla ni meterla en
el telefono: el paquete, la version (nombre y codigo), el nombre que se ve, desde que
Android funciona (`minSdk`) y para cual esta pensada (`targetSdk`), las arquitecturas
de codigo nativo que trae, el tamano y los permisos que pide. La lee con `aapt` de las
build-tools del SDK, asi que hace falta tener Android instalado. Lo que saca de la
salida de `aapt` lo decide `ConvertFrom-AaptBadging`, cubierto con pruebas y mutacion.

Ademas muestra la **firma**: con que certificado esta firmada (el sujeto) y sus huellas
**SHA-256** y **SHA-1** -las que piden Google Play y Firebase-, leyendo
`apksigner verify --print-certs` (`Get-ApkSignerInfo`). Si la APK no esta firmada, lo
dice; y si falta apksigner o un JDK, lo avisa sin cortar el resto de la inspeccion.

## Depurar en VS Code (61)

```powershell
.\bin\start\Start-AndroidApp.bat -Depurar
```

Compila e instala como la 60, pero abre la app **parada**, esperando al depurador,
para poder parar incluso en lo primero que hace. Y prepara VS Code para que
**entienda el proyecto**: autocompleta las clases de Android y de las librerias, no
marca en rojo lo que compila bien, y depura con F5. Lo abre solo:

1. Espera a que abajo diga "Java: Ready". La primera vez tarda algo mas: indexa las
   librerias.
2. Abre tus archivos desde la carpeta del proyecto (la otra, "clases para VS Code
   (kit)", es del kit).
3. Pon un punto de interrupcion: clic a la izquierda del numero de linea.
4. **F5**, con "Android: depurar la app (kit)".

Hace falta la extension "Extension Pack for Java" (trae la de Java y la del
depurador). **El kit la instala solo**, antes de abrir el editor, con el CLI del editor
y el proxy de la empresa. Si ya estaba, no hace nada; si no pudo, lo avisa para que la
pongas a mano (`Install-VSCodeDebugExtensions`).

**Que VS Code se abre:** se elige una sola vez y se usa para todo (instalar la extension
y abrir el proyecto), asi que la extension siempre queda en el mismo editor que se abre.
Se prefiere **tu VS Code del equipo** -el de siempre, con tus permisos y extensiones- y
solo si no hay ninguno se usa el portable del kit; el kit lo dice al empezar ("Editor
para depurar: ...") y al abrir ("Abriendo el proyecto en ..."). El portable va en modo
portable (con su carpeta `data\`), asi que no se mezcla con una ventana tuya abierta
(`Get-VSCodeObjetivo`).

**El Modo restringido** (VS Code abre "con limitantes": sin extensiones ni depuracion)
sale cuando una carpeta del workspace no es de confianza. En **tu VS Code** el kit no
toca su seguridad; te dice **una sola vez** que carpetas confiar -la que contiene tus
proyectos y `Android\vscode` del kit, donde van los workspaces- y, confiadas, ya no
vuelve a pasar con ningun proyecto. La primera vez que VS Code pregunte, **"Si, confio
en los autores"** marcando tambien la carpeta padre; si ya se abrio restringido:
`Ctrl+Shift+P` > *Workspaces: Manage Workspace Trust* > *Trust*. En el **VS Code
portable del kit** (aislado, solo para esto) el kit quita el Modo restringido el mismo
y, si hay proxy de empresa, se lo deja puesto.

**Antes de depurar**, `Doctor` (seccion *Depuracion (VS Code)*) dice que VS Code se
usaria, si ya tiene la extension y, si es el portable del kit, si sigue en Modo
restringido (`-Fix` lo quita; es local). La extension no la instala `-Fix`, porque
necesita red: se instala sola la primera vez que depuras.

### Que prepara, y por que asi

La extension de Java de VS Code importa los proyectos por Gradle, y no entiende el
plugin de Android: sin las clases de Android, sin autocompletar y con rojo en lo que
compila bien. Lo que si sabe leer es un proyecto de Eclipse con su lista de clases, y
eso es lo que deja la 61, todo en `Android\vscode`, **nada dentro del proyecto**:

| | |
|---|---|
| `<proyecto>.code-workspace` | lo que se abre en VS Code: la carpeta del proyecto, la del kit, los ajustes y la configuracion para depurar |
| `<proyecto>-<hash>\` | un proyecto "sombra": `.project` y `.classpath` de Eclipse que enlazan las carpetas de codigo y declaran `android.jar` y las librerias |

La lista se la pregunta al propio Gradle con un script de inicio (`-I`) que anade una
tarea solo para esa ejecucion: las carpetas de codigo, las que genera la compilacion
(R, BuildConfig, las de ButterKnife y demas procesadores de anotaciones) y los jar de
las librerias, ya sacados de sus `.aar`. Con el proyecto de 2019: 4 carpetas y 46 jar,
en unos segundos. Es la lista de la variante que se depura: `debug` o, en una app con
sabores, la del elegido (`devDebug`, ver `-Variante`); antes buscaba siempre `debug`,
que con sabores no existe, y VS Code se quedaba sin las librerias. Si la variante no
esta, lo dice y nombra las que hay.

Esa consulta a Gradle (~6 s) se guarda en cache (`Android\vscode\<proyecto>-<hash>.classpath.json`),
asi que la depuracion de cada dia no la repite: se recalcula sola **solo cuando cambian
los archivos que deciden las librerias** (`build.gradle`, `settings.gradle`,
`gradle.properties`, los catalogos `*.versions.toml`), cuando se depura otro sabor, o
cuando algun jar de la cache ya no esta (por ejemplo tras limpiar la cache de Gradle).

Lo que se probo antes de llegar aqui, para no repetirlo:

- **Darle a VS Code el JDK del proyecto** (`java.import.gradle.java.home`): Gradle
  carga (`CONFIGURE SUCCESSFUL`), pero la extension de Java sigue sin entender el
  plugin de Android.
- **Pasarle la lista con `java.project.referencedLibraries`**: solo vale para
  carpetas sin `build.gradle`; con el, la extension trata cada archivo como suelto
  ("non-project file", solo errores de sintaxis).
- **El proyecto sombra**: comprobado primero hablando con el servidor de la extension
  de Java 1.58 sin VS Code, y despues en VS Code. 0 errores; autocompleta `Toast`,
  `R.id` (los 227 ids de la app) y la libreria de soporte; encuentra
  `AppCompatActivity`.

Lo que no da: el disenador de layouts ni la ayuda en los XML de Android, que siguen
siendo de Android Studio. Si anades un recurso, la 60 lo compila y VS Code lo ve; si
anades una **libreria**, la 61 lo detecta sola (cambia un `build.gradle`) y rehace la
lista. Con Kotlin no ayuda: la extension de Java no lee Kotlin.

### La depuracion

Android habla el mismo protocolo de depuracion que Java (JDWP), y el kit deja un
puente desde `localhost:5005` hasta la app (`adb forward`, que solo escucha en el
propio equipo: sin avisos del firewall).

Comprobado con un proyecto real de 2019 en Android 8, con `jdb` y con el depurador de
VS Code: se para en la linea, ensena la pila de llamadas, avanza paso a paso y lee las
variables. Dos detalles que salieron al probarlo y el kit ya resuelve:

- **La app se queda marcada para esperar al depurador**, y las siguientes veces que se
  abriera, a mano o con la 60, se quedaria en "Waiting For Debugger". El kit borra la
  marca en cuanto la app esta esperando, y otra vez antes de cada apertura normal.
- **Si el ultimo dialogo abierto era de Android** (el de los permisos de la primera
  vez), pedir que se abra la app solo lo traia al frente, sin arrancarla. Se abre con
  la pila limpia.

Android espera al depurador solo un momento despues de que se conecta (segundo y
medio): los puntos de interrupcion tienen que estar puestos antes de pulsar F5. VS Code
los manda todos al conectarse.

### Las trazas del plugin de Android de antes de 2021

Ese plugin no conoce el campo `base-extension` de los `package.xml` del SDK de ahora y
suelta una traza de cien lineas por cada paquete que lo lleva: en la compilacion (el
kit las oculta) y en VS Code. El kit ya no lo escribe cuando vale `true` (lo que se
supone cuando falta) y lo quita de los que escribio antes: con el AGP 3.4.2, de cuatro
trazas y 360 lineas a ninguna. El emulador no lee esos archivos.
## Sin avisos del firewall

Antes, cada compilacion hacia saltar el aviso de Windows para `java.exe`, y el
emulador el de `adb.exe`. Medido, no supuesto:

| | Que abria | Aviso |
|---|---|---|
| Gradle con daemon | un puerto TCP en **todas** las direcciones del equipo | si |
| adb | mDNS, para buscar telefonos por la red: UDP en todas | si |
| Gradle **sin** daemon | ningun puerto | no |
| adb con `ADB_MDNS=0` | solo `127.0.0.1` | no |

El kit va ahora siempre de la segunda forma, tanto `Start-AndroidApp` como
`android-shell.bat`. Comprobado con un `java.exe` y un `adb.exe` que el firewall no
conocia, con Gradle 5 y con Gradle 9: ningun aviso, ni ninguna regla nueva en su
registro.

Sin daemon, cada compilacion arranca Java de nuevo (unos segundos mas), pero a cambio
la memoria se libera al terminar, que en un equipo justo es justo lo que hace falta.

Para quien compila muchas veces seguidas y su firewall se lo permite, hay un **modo
rapido** que enciende el daemon: `Start-AndroidApp.bat -Rapido`. Entre compilaciones no
rearranca la JVM de Gradle, asi que la segunda y las siguientes van bastante mas
rapidas, a cambio de que la primera vez puede saltar el aviso del firewall para
`java.exe` (si sale, Cancelar) y de que un `java.exe` se queda en memoria. Es opcional
y nunca el modo por defecto; antes de fiarte de el, comprueba que en tu equipo no abre
ningun aviso.

## La red de la empresa abre el HTTPS

En muchas empresas el proxy abre las conexiones HTTPS y las vuelve a firmar con un
certificado propio. Windows lo conoce (IT lo instala), y por eso las descargas del kit
funcionan. Pero cada JDK trae su propio almacen de certificados, sin el de la empresa,
y Gradle corre sobre Java: el wrapper no puede ni bajar Gradle.

```
javax.net.ssl.SSLHandshakeException: PKIX path building failed
```

`Start-AndroidApp` lo arregla solo cuando pasa: busca la raiz de la empresa mirando
quien firma los sitios de los que baja Gradle (services.gradle.org, dl.google.com...),
y si Java no la conoce, la guarda y la mete en el JDK del proyecto (con `keytool`, sin
admin), y vuelve a compilar. Los JDK que se instalen despues ya la llevan. En una red
que no abre el HTTPS no hace nada.

Si no la encuentra, el certificado raiz lo da IT (un `.cer`):

```powershell
.\bin\start\Start-AndroidApp.bat -Path C:\ruta\del\proyecto -Certificado C:\ruta\empresa.cer
```

El **Diagnostico** (menu 30, y el 31 lo repara) tambien lo cubre: en la seccion de
Android dice si la CA de la empresa esta en el JDK, y avisa si falta antes de que
Gradle reviente con PKIX. Ahi mismo comprueba el SDK, la licencia, el JDK (cualquiera
del kit sirve segun el AGP, ya no avisa en falso con solo el 8) y los telefonos.

Paso en el primer equipo del trabajo, y de paso salio que con el **JDK 8** nunca habria
funcionado: su almacen esta en `jre\lib\security\cacerts`, no en `lib\security\cacerts`
como en los de ahora, y el kit solo miraba lo segundo. Comprobado aqui sobre un JDK 8
de verdad: detecta la raiz, la guarda y la pone (misma huella). Lo que no se puede
probar aqui es una red que abra el HTTPS: eso esta en los [pendientes](pendientes.md).

La segunda vez en ese equipo puso el certificado **del sitio** (`CN=gradle.org`,
firmado por el proxy) en vez del de la CA, y la segunda compilacion fallo igual: la
cadena se armaba sin los intermedios que manda el servidor. Ya no; y el kit nunca
pone un certificado que no sea de una CA. Uno mal puesto se sustituye solo la
siguiente vez. Si aun asi sigue fallando, lo dice y pide el `.cer` de IT. Los
detalles, en [red corporativa](red-corporativa.md#como-decide-si-tu-red-intercepta).
Comprobado ya alli: puso la raiz del proxy y compilo a la segunda.

## Lo que instala la primera vez

| | Para que | Peso |
|---|---|---|
| `platform-tools` | `adb`, para hablar con el telefono | 8 MB |
| `build-tools` | las que usa el plugin de Android del proyecto | 56-58 MB |
| `platforms;android-N` | la plataforma con la que se compila (el `compileSdk`) | 64-72 MB |
| `emulator` | el emulador | 434 MB |
| una imagen de Android | el sistema del telefono: 452 MB la de Android 8, 687 MB la de 14 | |
| un JDK | el que pida el proyecto (8, 11, 17 o mas) | 100-200 MB |

Cada telefono virtual es una version de Android distinta, y se pueden tener varios:
el segundo solo baja su imagen.

Para saber que bajar, el kit lee el indice de paquetes del repositorio de Google. Ese
indice cambia poco (una release nueva cada pocas semanas), asi que se **guarda en
disco unas horas** (`%LOCALAPPDATA%\CriisDevKit\android-index-cache`) y se reutiliza:
cada compilacion no lo vuelve a bajar, que en la red del trabajo -con el proxy de por
medio- se notaba. Si no hay red pero queda una copia en cache, se usa aunque este algo
vieja, en vez de no poder resolver nada.

### Si ya tienes Android Studio: no se baja nada

Antes de bajar su propio SDK, el kit mira si ya hay uno instalado (el de Android
Studio): `ANDROID_HOME`, `ANDROID_SDK_ROOT` y `%LOCALAPPDATA%\Android\Sdk`. Si ese SDK
**ya trae todo lo que el proyecto necesita** -la plataforma del `compileSdk`, las
build-tools, `platform-tools` y, para el telefono, el emulador y una imagen `default`
x86 de esa Api-, el kit **lo usa tal cual y no descarga nada** (se ahorran hasta ~1,3 GB):
compila contra ese SDK y monta su telefono virtual sobre su imagen.

El kit **nunca escribe dentro de ese SDK**: solo lo lee. Si le falta algo, no se
reutiliza y se baja el del kit entero (no se mezclan). Para no reutilizarlo aunque
este, `Setup-AndroidEnv -SinSdkExterno`; para indicar uno concreto,
`-SdkExterno C:\ruta\del\sdk`. El Doctor dice cual se esta usando.

## Varias versiones a la vez

Todo convive en el mismo SDK, y lo que ya esta no se vuelve a bajar:

| | Donde | Como se elige |
|---|---|---|
| Plataformas | `sdk\platforms\android-28`, `android-34`... | el `compileSdk` de cada proyecto; Gradle coge la suya |
| Build-tools | `sdk\build-tools\28.0.3`, `36.0.0`... | las de su AGP; Gradle coge las suyas |
| Telefonos | `kit-api26`, `kit-api34`..., uno por imagen | `-Api 26` |
| JDK | `Java\jdk-8`, `jdk-21`... | `Start-AndroidApp` lo elige solo |

Lo unico que no elige Gradle solo es el **JDK**, y es lo que mas importa: lo decide
la version de AGP del proyecto, no el `sourceCompatibility` (ese es el del bytecode).

| AGP | JDK | Build-tools que usa |
|---|---|---|
| 3.2 a 4.1 | 8 | 28.0.3 (4.0 y 4.1: 29.0.2) |
| 4.2 | 8 | 30.0.2 |
| 7.x | 11 | 30.0.2 (7.1 en adelante: 30.0.3) |
| 8.0 a 8.7 | 17 | 30.0.3, 33.0.1 o 34.0.0 |
| 8.8 a 8.13 | 17 | 35.0.0 |
| 9.x | 17 | 36.0.0 |

Las build-tools estan sacadas de los propios JAR de AGP, de la ultima version de
cada rama. Con un JDK equivocado no hay nada que hacer: un proyecto de AGP 3.4 con
Gradle 5.1.1 **no arranca** con el JDK 21 (falla Groovy antes de leer el proyecto).

### Proyectos antiguos: errores de XML que no lo son

Un AGP de antes de 2020 se queja al leer los paquetes del SDK de ahora:

```
elemento inesperado (URI:"", local:"base-extension")
```

con una traza de un centenar de lineas detras. El indice actual de Google anade
campos que ese AGP no conocia, en **todas** las plataformas e imagenes, incluso la
28; el `sdkmanager` de hoy los escribe igual. El AGP viejo lo avisa, ignora el campo
y sigue: el proyecto compila. `Start-AndroidApp` oculta ese ruido y lo dice en una
linea; las trazas de un error de verdad se ven enteras.

## El telefono

```powershell
.\bin\start\Start-AndroidEmulator.bat
.\bin\start\Start-AndroidEmulator.bat -Api 26 -Apk app\build\outputs\apk\debug\app-debug.apk
```

Arranca el telefono, espera a que Android termine de arrancar y, con `-Apk`, instala
la app y la abre. Si el emulador ya estaba abierto lo reutiliza.

- **`-EnFrio`**: arranca Android de cero, pero conserva las apps y sus datos.
- **`-Borrar`**: deja el telefono como recien comprado.
- **`-Desinstalar -Paquete com.empresa.app`** (opcion 69): quita solo esa app del
  telefono que ya este abierto o conectado, sin tocar el SDK. Sin emulador abierto, del
  movil por USB (no hace falta ni tener el emulador instalado).
- **`-Limpiar -Paquete com.empresa.app`** (tambien opcion 69): borra los datos de la app
  (`adb shell pm clear`) **sin desinstalarla** -preferencias, bases de datos, cache-, de
  modo que la deja como recien instalada. Util para repetir el primer arranque o el
  onboarding una y otra vez sin reinstalar. En el menu, pon `d` delante del paquete.

Sin `-Paquete`, las dos actuan sobre la app del ultimo proyecto (leida de su APK). En el
menu, Intro la quita y `d` sola borra sus datos.

### Firmar una APK

Opcion **73**, o `Start-AndroidSign.bat`. Alinea la APK (`zipalign`), la firma con
`apksigner` y comprueba la firma:

```powershell
.\bin\start\Start-AndroidSign.bat -Apk app\build\outputs\apk\release\app-release-unsigned.apk
```

Sin `-Apk` (y en el menu, con Intro) firma la release sin firmar mas reciente del ultimo
proyecto, la que deja `Start-AndroidApp -Release`.

Sin mas, usa el **keystore de pruebas del kit** (lo crea con `keytool` la primera vez,
en `%LOCALAPPDATA%\CriisDevKit\android-keystore`): la APK firmada vale para instalarla
en un telefono o pasarsela a alguien, **no para Play Store** -ahi la clave la gestiona
Google y hay que subir una propia-. Para firmar con tu keystore:

```powershell
.\bin\start\Start-AndroidSign.bat -Apk mi.apk -Keystore C:\claves\empresa.jks -Alias release -Clave ********
```

Deja la APK firmada al lado de la original, cambiando `-unsigned` por `-signed` (o con
`-Salida` donde se diga). Usa el JDK y las build-tools que ya instala el kit.

### Traer un archivo del telefono (o shell)

Opcion **70**, o `Start-AndroidPull.bat`. Usa el telefono que ya este abierto (o el
movil por USB, ver mas abajo); no arranca ni instala nada:

```powershell
.\bin\start\Start-AndroidPull.bat -Remoto /sdcard/Download/informe.pdf
.\bin\start\Start-AndroidPull.bat -Remoto /sdcard/Download/datos.db -Local C:\tmp
.\bin\start\Start-AndroidPull.bat -Remoto /data/data/com.empresa.app/databases/app.db
.\bin\start\Start-AndroidPull.bat -Shell      abre un shell de adb en el telefono
```

Trae el archivo (o carpeta) con `adb pull` a la carpeta que digas (por defecto,
`Descargas\CriisDevKit-Android`, como las capturas van a `Imagenes\CriisDevKit-Android`;
para la carpeta actual, `-Local .`), o con `-Shell` abre un shell interactivo en el
telefono. Antes el defecto era la carpeta actual, y desde el menu esa es la del kit. Lo normal -`/sdcard`,
`Download`, archivos que la app deja accesibles- se trae sin mas.

La **carpeta privada de tu app** (`/data/data/<paquete>/...`: su base de datos, sus
preferencias, sus archivos) adb no la lee sin root. De ahi se trae con
`run-as <paquete>`, que entra si la app es **de depuracion** (las que compila el kit con
la 60 lo son; una release no). Llega tal cual, byte a byte. Una base de datos (`.db`)
viene con su `-wal` y su `-shm`, si los tiene: sin ellos, al abrirla faltarian los
ultimos cambios. Si la ruta es una carpeta, dice lo que tiene; y si no se puede, por
que (la app no es de depuracion, no esta en el telefono, o no existe esa ruta).

### Abrir un enlace en la app: deep links e intents (67)

Opcion **67**, o `Start-AndroidLink.bat`. Prueba que tu app abre un enlace sin tener
que mandartelo por correo ni escribirlo en el navegador del telefono:

```powershell
.\bin\start\Start-AndroidLink.bat miapp://producto/42
.\bin\start\Start-AndroidLink.bat "https://www.empresa.com/oferta?id=7&origen=correo"
.\bin\start\Start-AndroidLink.bat https://www.empresa.com/x -SinPaquete    que elija Android
.\bin\start\Start-AndroidLink.bat -Accion com.empresa.app.SINCRONIZAR -Extras modo=total
```

Es el `adb shell am start -W -a android.intent.action.VIEW -d <enlace> <paquete>` de la
documentacion de Android, con el paquete de la app del ultimo proyecto que compilaste
(asi lo abre **tu** app y no el navegador). Y dice que paso:

- **Abierto en `com.empresa.app/.DetalleActivity` (812 ms)**: que pantalla lo abrio y
  cuanto tardo.
- **La app ya estaba delante**: le llego el enlace sin abrir otra pantalla; lo recibe
  su `onNewIntent`, no `onCreate`.
- **No tiene ninguna pantalla que abra ese enlace**: el `<intent-filter>` del
  AndroidManifest no encaja (action `VIEW`, categories `DEFAULT` y `BROWSABLE`, y el
  scheme/host/path), o la app no esta instalada.

`adb shell` le pasa el comando al shell **del telefono**, que cortaba un enlace en el
primer `&` (lo tomaba por "en segundo plano"): el kit entrecomilla cada trozo para ese
shell, asi que `?a=1&b=2` llega entero. Con `-SinPaquete` no se dice que app, como
cuando el usuario pulsa el enlace: sirve para ver si tus App Links (`https://`) estan
verificados (si no lo estan, sale el navegador o el selector).

### Ajustes del telefono para probar, y dejarlos como estaban (68)

Opcion **68**, o `Start-AndroidSettings.bat`. Lo que conviene mirar antes de dar una
app por buena, sin buscar cada cosa en un rincon distinto de los Ajustes de Android:

```powershell
.\bin\start\Start-AndroidSettings.bat                          como esta cada ajuste
.\bin\start\Start-AndroidSettings.bat -Tema oscuro -Letra 1,3  tema oscuro y letra grande
.\bin\start\Start-AndroidSettings.bat -Red no                  modo avion: la app sin red
.\bin\start\Start-AndroidSettings.bat -Idioma ar               la app en arabe (de derecha a izquierda)
.\bin\start\Start-AndroidSettings.bat -Animaciones no          sin animaciones
.\bin\start\Start-AndroidSettings.bat -Bateria 15              bateria al 15%, sin cargador
.\bin\start\Start-AndroidSettings.bat -Ubicacion 19.4326,-99.1332   el GPS del emulador ahi
.\bin\start\Start-AndroidSettings.bat -Restaurar               todo como estaba antes del kit
```

| Ajuste | Valores | Para ver |
|---|---|---|
| `-Tema` | `oscuro`, `claro`, `auto` | colores fijos que no se leen en oscuro |
| `-Letra` | de `0,5` a `2` (`1` = normal, `1,3` = grande) | textos cortados, botones que se salen |
| `-Red` | `no` (modo avion), `si` | que avisa sin red, y que se recupera al volver |
| `-Animaciones` | `no`, `si` | las pruebas de interfaz (Espresso) fallan menos sin ellas |
| `-Idioma` | `es`, `en-US`, `ar`, `pt-BR`... o `sistema` | traducciones que faltan, textos largos, derecha a izquierda |
| `-Bateria` | de `0` a `100` (sin cargador), o `real` | el aviso de bateria baja, lo que se apaga para ahorrar |
| `-Ubicacion` | `latitud,longitud` con punto, o `fabrica` | una app con mapa o que depende de donde estas (solo el emulador) |

En el menu se eligen por numero (`1 6` = tema oscuro y sin red), la `i` pregunta el
idioma, la `g` la ubicacion, y la `r` lo deja todo como estaba.

**La bateria** se fija con `dumpsys battery` y sin cargador (si no, la app la veria
cargando); con `real` (o la `r`) Android vuelve a leer la de verdad. Vale tambien en un
movil por USB. **La ubicacion** se pone con la consola del emulador (`geo fix`); como
Android solo la toma de vuelta si alguna app esta pidiendo la ubicacion, el kit apunta la
que puso, y deshacerla vuelve a la de fabrica del emulador. En un movil de verdad no se
puede: hace falta una app de ubicacion simulada. La app lo nota al momento: si esta abierta, Android rehace la pantalla,
como cuando el usuario cambia el ajuste.

**Dejarlo como estaba.** Antes de cambiar nada, el kit apunta **en el propio telefono**
(`/data/local/tmp/criisdevkit-ajustes.txt`) como estaba cada ajuste, y solo la primera
vez: si cambias el tema dos veces, `-Restaurar` vuelve al de antes del kit, no al de en
medio. Que viva en el telefono y no en el PC hace que un movil por USB se pueda dejar
como estaba desde otro PC, y que dos emuladores que usan el mismo puerto en dias
distintos no se confundan. Si no se puede apuntar, no se cambia nada. Sin nada,
`Start-AndroidSettings` ensena cada ajuste y, en amarillo, los que cambio el kit con
lo que habia antes.

**El idioma es el de la app**, no el de todo el telefono: es lo de Ajustes > Apps >
Idioma de la app. El de todo el telefono no se puede cambiar desde fuera sin ser root.
La app es la del ultimo proyecto compilado, o la de `-Paquete`.

**Que Android hace falta.** El idioma por app llego en Android 13, y quitar la red desde
fuera en Android 9. El telefono que crea `Start-AndroidApp` es Android 8 (API 26) salvo
que la app pida uno mas alto: en ese, tema, letra y animaciones si, pero idioma y red no
(el kit lo dice y no toca nada). Para esos dos, abre la app en uno mas nuevo:

```powershell
.\bin\start\Start-AndroidApp.bat -Api 34          la app en un Android 14
.\bin\start\Start-AndroidSettings.bat -Idioma ar -Red no
```

**Lo que se quedo fuera.** "No mantener actividades" (Opciones de desarrollador) es
otro clasico para probar que la app no pierde lo que tenia en pantalla, pero desde
`adb` solo se guarda el ajuste: Android no lo aplica hasta reiniciar, y en las
versiones nuevas ni asi. Ese, a mano en las Opciones de desarrollador.

### Los permisos de la app (76)

Menu, opcion **76**, o `Start-AndroidPermissions.bat`. Para probar que hace la app
cuando el usuario dice que no a la camara, a la ubicacion o a las notificaciones (o
cuando ya los tiene), sin ir a Ajustes a mano cada vez:

```powershell
.\bin\start\Start-AndroidPermissions.bat                         como estan (la app del ultimo proyecto)
.\bin\start\Start-AndroidPermissions.bat -Quitar camara,ubicacion
.\bin\start\Start-AndroidPermissions.bat -Dar notificaciones
.\bin\start\Start-AndroidPermissions.bat -Reiniciar              como recien instalada: vuelve a preguntar
.\bin\start\Start-AndroidPermissions.bat -Paquete com.empresa.app
```

```
Permisos de com.empresa.app en emulator-5554:
    concedido  ACCESS_COARSE_LOCATION (ubicacion)
    concedido  ACCESS_FINE_LOCATION (ubicacion)
    denegado   CAMERA (camara)  - no vuelve a preguntar
    denegado   POST_NOTIFICATIONS (notificaciones)
```

- **Nombres cortos**: camara, microfono, ubicacion, notificaciones, contactos,
  calendario, fotos, archivos, telefono, sms y bluetooth. Cada uno vale por los de su
  grupo que la app pida (`ubicacion` = la precisa, la aproximada y la de segundo plano).
  Tambien el nombre de Android (`CAMERA`) o el entero (`android.permission.CAMERA`).
- **Solo los que la app declara** en su `AndroidManifest.xml`: Android no deja tocar
  otros. Si pides uno que no declara, lo dice y **no cambia nada**, ni los que si valian.
- **`-Reiniciar`** los deja sin conceder y borra el "no volver a preguntar", para que la
  app vuelva a pedirlos como la primera vez. No toca sus datos (para eso, la 69 con
  `d`). En un Android antiguo que no sabe borrar el "no volver a preguntar", lo dice.
- **Android cierra la app al quitarle un permiso** (si estaba abierta): es lo normal.
  Abrela otra vez para ver como se porta.

**La app, en el menu (69, 76 y 77)**: Intro es la del ultimo proyecto que compilaste;
se puede escribir su paquete (`com.empresa.app`), o `l` para **elegirla de una lista**
de las instaladas en el telefono (las tuyas, no las del sistema: `pm list packages
-3`), por numero. Sirve sin proyecto, o para una que te pasaron como APK. La 69 pregunta
antes que hacer (1 quitarla, Intro; 2 borrar solo sus datos) y despues la app; en una
linea sigue valiendo como antes: `d l` borra los datos de una de la lista.

### Medir la app (77)

Menu, opcion **77**, o `Start-AndroidMeasure.bat`. Para saber si un cambio hizo la app
mas lenta o mas pesada: mide, cambias, compilas (60) y vuelves a medir.

```powershell
.\bin\start\Start-AndroidMeasure.bat                    la app del ultimo proyecto, 5 arranques
.\bin\start\Start-AndroidMeasure.bat -Veces 10 -Fluidez
.\bin\start\Start-AndroidMeasure.bat -Paquete com.empresa.app -Usb
```

```
Resultado:
    Arranque en frio: 767 ms de media (mediana 760, de 740 a 800 ms)   (+133 (+17%) respecto a la anterior)
    Memoria:          34.1 MB
                      Java 4.5 MB, nativa 9.6 MB, graficos 3.4 MB
    La anterior: version 1.4.1, el 2026-12-10 18:30.
```

- **Arranque en frio**: la cierra y la abre (`am start -S -W`) las veces que digas (5
  por defecto) y da la media, la mediana y el rango. Una sola vez engana: el primer
  arranque tras instalar, o un telefono ocupado, tardan mas.
- **Memoria**: la que usa abierta (`dumpsys meminfo`, el PSS: lo que de verdad le toca),
  y cuanto es de Java, nativa y de graficos.
- **Fluidez** (`-Fluidez`): durante 15 segundos (`-Segundos`) usas la app -desplazar
  listas, cambiar de pantalla- y dice que parte de los fotogramas fueron lentos
  (`dumpsys gfxinfo`) y en cuanto se dibujan el 90% y el 99%.
- **Compara con la anterior** de esa app **en ese mismo telefono** (el emulador va mas
  lento que un movil: entre telefonos no se compara). Las medidas se guardan en
  `%LOCALAPPDATA%\CriisDevKit\android-medidas.csv` (las 500 ultimas), que se abre con
  Excel si quieres ver como ha ido cambiando.
### En un telefono de verdad, por USB

Con `-Usb`, en vez del telefono virtual usa uno de verdad conectado por cable, con la
**"Depuracion por USB"** activada (en Opciones de desarrollador). Instalar, abrir y
depurar funcionan igual; no hace falta el emulador.

```powershell
.\bin\start\Start-AndroidApp.bat -Usb                 compila e instala en el movil conectado
.\bin\start\Start-AndroidApp.bat -Usb -Depurar        y lo deja listo para F5 en VS Code
.\bin\start\Start-AndroidLog.bat -Usb                 su registro
```

**Sin `-Usb`, si no hay ningun emulador abierto.** Los comandos que actuan sobre un
telefono ya abierto -el registro (63), quitar o limpiar la app (69), la captura (66),
traer un archivo (70), abrir un enlace (67), los ajustes (68), los permisos (76), medir la
app (77) y el informe (64)- usan el movil conectado sin que se lo digas, y lo avisan en una linea:

```
No hay ningun emulador abierto: uso el movil por USB R58M123ABC (Pixel 7).
```

Con un emulador abierto siguen usando el emulador; `-Usb` es para el movil aunque haya
uno. Los que **abren** el telefono (60, 61, 62, 65) siguen arrancando el emulador si no
se pide `-Usb`: un movil enchufado para cargar no es motivo para no abrirlo.

La primera vez, el telefono pregunta **"Permitir depuracion por USB"**: acepta (marca
la casilla de siempre si quieres). Con varios telefonos conectados, `-Serie` dice cual
(la serie sale en `adb devices`). Si no hay ninguno listo, el kit lo dice y como
arreglarlo (conectar, activar la depuracion, autorizar). Comprobada aqui la deteccion
sobre un telefono real conectado; instalar y depurar van por el mismo camino que el
emulador. Lo que requiere el equipo del trabajo es que ahi se permita usar el USB.

### Por Wi-Fi, sin cable (75)

Menu, opcion **75**, o `Start-AndroidWifi.bat`. Si el USB esta bloqueado en el equipo
del trabajo, o simplemente para no tener el movil atado al cable. El PC y el movil
tienen que estar **en la misma red**; si la Wi-Fi de la empresa no deja que los equipos
se vean entre si (pasa a menudo), conecta el PC al **punto de acceso del movil**.

```powershell
.\bin\start\Start-AndroidWifi.bat -Emparejar 192.168.1.20:37099 -Codigo 123456 -Conectar 41235
.\bin\start\Start-AndroidWifi.bat -Conectar 192.168.1.20:41235      ya emparejado, o la ultima vez
.\bin\start\Start-AndroidWifi.bat -DesdeUsb                         con el cable una vez
.\bin\start\Start-AndroidWifi.bat                                   cuales hay conectados
.\bin\start\Start-AndroidWifi.bat -Desconectar
```

- **Android 11 o mas, sin cable.** En el movil: Opciones de desarrollador > *Depuracion
  inalambrica* > *Vincular dispositivo con codigo*. Ahi salen una IP con su puerto y un
  codigo de 6 cifras: son `-Emparejar` y `-Codigo`. El puerto de **conectar** es otro:
  el de *Direccion IP y puerto*, arriba en la pantalla de Depuracion inalambrica (con
  `-Emparejar`, basta el puerto). Emparejar se hace una vez por PC; despues basta
  `-Conectar`, aunque ese puerto cambia cada vez que se activa la depuracion inalambrica.
- **Cualquier Android, con el cable una vez** (`-DesdeUsb`): lo pone a escuchar por la
  red (`adb tcpip 5555`), lee su IP de la Wi-Fi y se conecta. Despues se puede quitar el
  cable, hasta que el movil se reinicie.
- Recuerda la ultima direccion: el menu la ofrece como `3` para volver a conectar.
- Si no conecta, dice por que en claro: el codigo caducado, el puerto de vincular en vez
  del de conectar, o que no llega a la red del movil.

Conectado, sale en `adb devices` como `192.168.1.20:41235` y **todas las opciones del
telefono lo usan igual que a uno por cable**: solo, si no hay emulador abierto (y lo
avisan: "uso el movil por Wi-Fi..."), o con `-Usb` si lo hay. Solo salen conexiones
del PC hacia el movil: no se abre ningun puerto en el PC y no salta el firewall (adb
sigue sin buscar telefonos por la red, `ADB_MDNS=0`).

### Por que es ligero

El telefono virtual que crea el kit esta pensado para un equipo justo de recursos:
1,5 GB de RAM y 2 nucleos, pantalla de 720x1280 (la grafica es lo que mas carga), sin
audio, sin camaras y sin Play Store, y con la barra de navegacion en pantalla (sin
ella, Android 8 mostraba "System UI has stopped"). Y arranque rapido: la segunda vez
reanuda donde se quedo en vez de arrancar Android entero.

**El modo de graficos lo elige el kit** segun la tarjeta del equipo, en vez de dejarlo
en `auto` (que a veces se cae a software aunque la tarjeta pueda): una tarjeta dedicada
(NVIDIA / AMD / Intel Arc) va por `host` (OpenGL); una Intel o AMD integrada -lo normal
en un portatil de trabajo- por `angle_indirect` (Direct3D 11, que aguanta drivers viejos
mejor que `host`); y sin tarjeta usable (un adaptador basico, o una sesion remota) por
`swiftshader_indirect` (software, mas lento pero seguro). El `Doctor` dice cual saldria.
Para forzarlo: `Start-AndroidEmulator.bat -Gpu host` (o `angle_indirect`,
`swiftshader_indirect`, o `auto` para dejarselo al emulador). El telefono se "calienta"
con el mismo modo con el que luego arranca, para que la sesion guardada le sirva.

Para que esa ventaja valga ya desde la primera vez, al instalar el kit **calienta el
telefono una vez** (`Initialize-AndroidSnapshot`): lo arranca sin ventana, espera a
que cargue y lo cierra en limpio, que es cuando se guarda la sesion. Asi el primer uso
de verdad reanuda en segundos y no arranca entero (~2 min). Se paga en la instalacion,
que ya tarda, y si no cuaja no es grave: la primera vez arrancara entero como antes.

Medido en un portatil de casa:

| | |
|---|---|
| Primer arranque, Android 14 | 72 s |
| Primer arranque, Android 8 | 40 s |
| Arranques siguientes (reanuda) | 6-12 s |
| Memoria del emulador en marcha | 1,8 GB |
| Instalar y abrir la app con el emulador abierto | 3 s |

### Lo que recuerda

Un telefono virtual es como uno de verdad: lo que instalas, los datos de la app y la
sesion iniciada **se quedan** de una vez para otra (comprobado: una app instalada
antes de cerrarlo seguia ahi al abrirlo horas despues). Se guardan en
`%LOCALAPPDATA%\CriisDevKit\android-avd`, fuera de la carpeta de trabajo: escriben
gigas mientras funcionan.

### Gestionarlos (71)

Los telefonos se crean solos al compilar y abrir una app, pero tambien se pueden ver y
mantener (opcion **71**):

```powershell
.\bin\start\Start-AndroidPhones.bat                   lista: RAM, pantalla, imagen y si arranca rapido
.\bin\start\Start-AndroidPhones.bat -Borrar kit-api26 lo quita (sus datos, no la imagen)
.\bin\start\Start-AndroidPhones.bat -Rehacer kit-api34 -Ram 2048   lo recrea con otra RAM o tamano
```

Borrar un telefono no toca el SDK ni la imagen de Android (esa la comparten). Rehacerlo
lo recrea sobre su misma imagen con la RAM/tamano que le des (o los que tenia) y arranca
de cero la primera vez. Si esta abierto, hay que cerrarlo antes.

En el menu se eligen **por su numero**: la 71 los ensena numerados y despues que hacer
(1 verlos, Intro; 2 borrar uno; 3 rehacerlo), y pregunta cual. En una linea sigue
valiendo como antes: `b 2` borra el 2 y `r 1` rehace el 1 (su nombre tambien vale). Un
numero o una letra que no esta se dice ahi mismo, sin ejecutar nada.

## A mano, desde la consola

Lo de arriba es lo recomendado. Para quien prefiera hacer cada paso:

```powershell
.\bin\env\Setup-Project.bat -Path C:\ruta\del\proyecto   Lo que pide el proyecto, sin el telefono
.\bin\setup\Setup-AndroidEnv.bat -Emulador -Api 26       El SDK y un telefono, sin proyecto
```

`Setup-AndroidEnv` tambien acepta `-Plataforma 35`, `-BuildTools 35.0.0`, `-Jdk 8`,
`-Tipo google_apis` (imagen con los servicios de Google, para Maps, Firebase o el
inicio de sesion de Google; pesa bastante mas), `-WhatIf` (que bajaria y cuanto
pesa) y **`-Quitar`** (retira el SDK, los telefonos, `ANDROID_HOME` y sus rutas del
PATH). Antes de borrar cierra lo que se ejecute desde esas carpetas, buscado por la
ruta del `.exe`: adb se queda de servidor aunque se cierre el telefono, y en el equipo
del trabajo el borrado se paraba en `adb.exe` a medias. Un `adb.exe` de Android Studio
no se toca. Si algo no se deja borrar, sigue con lo demas y dice que. Con
`-DejarTelefonos`, los telefonos virtuales se quedan: es como lo llama desinstalar todo
(opcion 38, `Uninstall-Env.bat -Everything`), que pregunta por ellos aparte al final.
La 38 con `android` (o `Uninstall-Env.bat -Runtime Android`) es lo mismo que `-Quitar`.

Para compilar a mano, doble clic en `..\Android\android-shell.bat` (o en
`android-java8-shell.bat`, la que crea `Setup-Project` para un proyecto de los de
antes), y en esa consola:

```
cd /d C:\ruta\del\proyecto
gradlew assembleDebug
```

La consola trae `ANDROID_HOME`, `JAVA_HOME`, `adb` y el emulador, y **Gradle
limitado**: 1,5 GB de memoria y 2 procesos, sin daemon. Compilar Kotlin se come
facilmente mas de 2 GB, y en un equipo justo eso deja todo lo demas parado. El limite
manda aunque el `gradle.properties` del proyecto pida mas, y solo vale ahi: no cambia
la configuracion de Gradle de nadie.

El kit deja tambien `ANDROID_HOME` de usuario, para que Gradle encuentre el SDK desde
cualquier terminal o desde VS Code. Si ya apuntaba a otro SDK (el de un Android
Studio, por ejemplo) no lo cambia; con `-Force` si.

## Repartirlo a tu equipo, sin el resto del kit

```powershell
.\tools\Build-PaqueteAndroid.ps1
```

Deja `dist\CriisDevKit Android <version>.zip` con lo justo para lo de esta pagina:
un menu (`Android.bat`) con sus opciones (compilar y probar una app, el telefono, el
registro, depurar, firmar y medir la app... y quitar todo, Java incluido), un
`LEEME.md` para quien lo recibe, y los comandos de Android.

De la libreria va **solo lo que esos comandos usan**: el generador sigue las llamadas
desde los scripts que van dentro, con el analizador de PowerShell, y copia solo esas
funciones (al acabar dice cuantas, de cuantas, y cuantas lineas). Los demas runtimes,
Doctor, Use-Env, Export e Import, Visual C++, Update-Kit, las pruebas y esta
documentacion no van. Se recalcula cada vez: si el kit cambia, el paquete sigue
llevando justo lo necesario.

Antes de dar el zip por bueno lo comprueba: que se lee, que no le falta ninguna
funcion, que no manda a ningun comando que no lleve, y que arranca. Y la suite lo
vigila (`PaqueteAndroid.Tests.ps1`).

Lo que va es legible: PowerShell no se compila. Una version nueva es un zip nuevo
(el paquete no trae `Update-Kit`), y si algo falla, quien lo usa no tiene `Doctor`:
que mande el mensaje de error.

## La licencia

Instalar el SDK supone aceptar la licencia de Google. El kit la pregunta (o
`-AceptarLicencias`) y deja la aceptacion donde la busca Gradle, igual que lo haria
`sdkmanager`.

Esa aceptacion es un hash que no sale de ninguna cuenta evidente sobre el texto, asi
que el kit lo tiene **fijado**, sacado del `sdkmanager` oficial, junto con la huella
del texto al que corresponde. Si Google cambia el texto, el kit lo nota y **no**
escribe una aceptacion que ya no vale: avisa, y entonces hay que aceptarla desde
Android Studio o actualizar el kit.

## Por que sin sdkmanager

`sdkmanager` es lo que usa Android Studio para bajar el SDK. Son 148 MB de Java que
solo hacen falta para descargar, y **no sabe pasar por un proxy que pide usuario y
clave**, que es justo el de la empresa.

El kit ya descarga con proxy, reanudando y con cache, asi que lee el mismo indice que
lee `sdkmanager`, baja cada paquete contra el SHA-1 que publica Google y deja junto a
el el `package.xml` que dejaria `sdkmanager`, que es por donde Gradle y el emulador
saben que esta instalado. Comprobado contra el `sdkmanager` oficial: lista como
instalado lo que pone el kit, con su version y su nombre.

### Las build-tools, y lo que baja Gradle por su cuenta

El plugin de Android para Gradle (AGP) usa **sus** build-tools, que no son las mas
recientes: AGP 9.5.1 usa las 36.0.0 aunque esten publicadas las 37. El kit instala
las del AGP del proyecto; si no lo sabe, las del AGP estable, y si hicieran falta
otras, Gradle las baja solo, porque la licencia ya esta aceptada. Esa descarga sale
por Gradle, no por el kit, pero con el mismo proxy: `Start-AndroidApp` y
`android-shell.bat` se lo pasan en `GRADLE_OPTS`, y esta comprobado que eso llega al
proceso de Gradle que descarga.

## Doctor

`Doctor` tiene una seccion de Android: que paquetes hay, la licencia, el JDK,
`ANDROID_HOME`, la casilla del hipervisor, lo que dice el propio emulador de su
aceleracion (`emulator -accel-check`) y si cada telefono virtual conserva su imagen.
Con `-Fix` repara lo que es local: `ANDROID_HOME` y el `android-shell.bat`.

## Flutter y React Native

Los dos compilan para Android con este mismo SDK: basta con que `ANDROID_HOME` apunte
a el, y el emulador sirve igual. Lo que el kit **no** trae todavia es lo suyo propio:
el SDK de Flutter, o lo que pida un proyecto de React Native ademas de Node.

## Lo comprobado y lo que falta

Probado de punta a punta en un equipo con Windows 11 Home: una app en Java con
Gradle 9.9 y AGP 9.5.1, abierta en Android 14 y en Android 8; y un proyecto real de
2019 (AGP 3.4.2, Gradle 5.1.1, compileSdk 28, la support library) con el JDK 8, en
el mismo SDK, desde un kit recien copiado con `Start-AndroidApp` y nada mas.

Falta verlo en la red del trabajo; esta en los [pendientes](pendientes.md).
