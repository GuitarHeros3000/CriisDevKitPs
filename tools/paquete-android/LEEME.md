# CriisDevKit - Android

Compila una app de Android (Java o Kotlin) y la abre en un telefono virtual, sin
permisos de administrador y sin Android Studio.

## Antes de empezar

1. **Descomprime esta carpeta fuera de OneDrive**, en una ruta corta. Por ejemplo:
   `C:\Users\<tu usuario>\Dev\CriisDevKit-Android`. Lo que instala va junto a esta
   carpeta (son unos 2 GB), y OneDrive intentaria subirlo.
2. **Comprueba que tu equipo puede con el emulador.** En PowerShell:

   ```powershell
   (Get-CimInstance Win32_OptionalFeature -Filter "Name='HypervisorPlatform'").InstallState
   ```

   Tiene que salir `1`. Si sale otra cosa, el telefono virtual no arrancara: hay que
   pedir a IT que active la "Plataforma del hipervisor de Windows". Compilar si se
   puede igual.

## Uso

Doble clic en **`Android.bat`**:

```
    1  Compilar y probar una app
    2  Abrir el telefono
    3  Ver el registro de la app
    4  Depurar la app en VS Code

    5  Quitar Android (y el Java que instalo)
    6  Limpiar la cache de Gradle
    7  Quitar la app del telefono
    8  Captura o video de la pantalla
    9  Ejecutar las pruebas de la app
   10  Inspeccionar una APK (sin instalar)
   11  Gestionar los telefonos virtuales

   12  Ajustes del telefono para probar (tema, letra, sin red...)
   13  Informe de la app para un ticket
   14  Abrir un enlace en la app (deep link)
   15  Traer un archivo del telefono (o shell)
   16  Firmar una APK
   17  Conectar un movil por Wi-Fi (sin cable)
   18  Permisos de la app (dar, quitar)
   19  Medir la app (arranque, memoria)
```

**La primera vez**, opcion **1** y la carpeta del proyecto (la que tiene
`gradlew.bat`). Instala lo que ese proyecto necesite (el JDK, el SDK de Android, el
emulador y un telefono con Android 8), compila la app y la abre en el telefono. Pide
aceptar la licencia de Google: se escribe `SI`. Tarda unos minutos y descarga hasta
1,3 GB, mas lo que Gradle baje para el proyecto.

Si ya tienes **Android Studio** y su SDK trae lo que el proyecto necesita, el paquete
lo usa tal cual y **no descarga nada** (ni lo toca: solo lo lee). En ese caso la
primera vez es tan rapida como las siguientes.

**Las siguientes veces**, opcion **1** e **Intro**: recuerda la carpeta, no instala
nada, compila y abre la version nueva en el telefono, que se queda abierto entre una
y otra. Cambiar el codigo, 1, Intro: menos de un minuto. Si la app compilada sale
**igual** que la que ya tiene el telefono, ni siquiera la reinstala: solo la abre. Y si
la app **se cae nada mas abrir**, te ensena ahi mismo su ultimo error (su crash).

La opcion **2** abre solo el telefono. La **5** quita todo lo que se instalo. La **6**
limpia la cache de Gradle si una compilacion se queda rara (la siguiente tarda un poco
mas porque vuelve a bajar lo del proyecto).

## Ver lo que hace la app, y depurarla

**Opcion 3, el registro:** lo que escribe tu app (sus `Log.d`, `Log.e`... y sus
errores) en directo, en color y sin el resto de Android. La sigue aunque se cierre y
se vuelva a abrir. Ctrl+C para volver al menu.

Desde una consola en esta carpeta se puede acotar y guardar: `-Nivel E` (solo errores),
`-Etiqueta MiActivity` (solo esa etiqueta), `-Archivo C:\temp\log.txt` (lo guarda para
un ticket) y `-Crash` (solo el ultimo crash de la app, con su traza). Por ejemplo:
`bin\start\Start-AndroidLog.bat -Crash`.

**Opcion 8, captura o video:** guarda lo que se ve en el telefono en un archivo, para
un ticket: Intro para una foto (PNG), o `v` para grabar un video (MP4). Queda en tu
carpeta de Imagenes, en `CriisDevKit-Android`. Desde consola: `-Video -Segundos 20`,
o `-Salida C:\temp\bug.png` para elegir el archivo.

**Opcion 9, las pruebas:** ejecuta las pruebas unitarias del proyecto y ensena cuantas
pasan y cuantas fallan (y cuales), con el informe para abrirlo en el navegador. No
abre el telefono.

**Opcion 10, inspeccionar una APK:** dice que es una APK (la que te pasaron) sin
instalarla: el paquete, la version, desde que Android funciona y para cual esta
pensada, el tamano y los permisos que pide.

**Opcion 11, los telefonos:** lista los telefonos virtuales (RAM, pantalla, si arrancan
rapido), y deja borrar uno o rehacerlo con otra RAM o tamano. Borrar uno no toca lo
instalado de Android, solo ese telefono.

## Probar la app en otras condiciones, y lo que hace falta para un ticket

Estas opciones usan el telefono que ya este abierto; no arrancan ni instalan nada.

**Opcion 12, ajustes para probar:** cambia lo que conviene mirar antes de dar una app
por buena: tema oscuro, letra grande, sin red (modo avion), sin animaciones, u otro
idioma solo para tu app (el arabe, que se escribe de derecha a izquierda, destapa
mucho). Antes de cambiar nada apunta como estaba, y la `r` lo deja todo como antes.

**Opcion 13, informe para un ticket:** junta en un `.zip` lo que se pregunta siempre:
el registro de la app, su ultimo crash, el modelo y la version de Android, la version
de la app y una foto de la pantalla. Las claves de las URL y las cabeceras de sesion
van tapadas. Queda en `%LOCALAPPDATA%\CriisDevKit\informes`.

**Opcion 14, abrir un enlace:** prueba que la app abre un enlace (`miapp://producto/42`
o `https://...`) sin tener que mandarte un correo o un QR: dice que pantalla lo abrio
y cuanto tardo, o si ninguna lo abre.

**Opcion 15, traer un archivo:** copia al PC un archivo del telefono (una base de datos,
un log que escribe la app...), o con `s` abre una consola dentro del telefono.

**Opcion 16, firmar una APK:** firma la APK de release para poder instalarla o pasarla,
con una clave de pruebas que el paquete crea la primera vez. No vale para Play Store.

**Opcion 18, permisos de la app:** ver como estan sus permisos (camara, ubicacion,
notificaciones...), quitarle uno (`q camara`), darselo (`d camara`) o dejarlos todos
como recien instalada (`r`, vuelve a preguntarlos), para probar que hace la app cuando
el usuario dice que no. Android cierra la app al quitarle un permiso: abrela otra vez.

**Opcion 19, medir la app:** cuanto tarda en abrir (la abre varias veces y da la media),
cuanta memoria usa y, si quieres, cuantos fotogramas van lentos mientras la usas. Lo
compara con la vez anterior en el mismo telefono: si un cambio la hizo mas pesada, se ve.

**Opcion 4, VS Code:** compila, instala y abre la app **parada**, esperando al
depurador, y abre VS Code con el proyecto preparado para que lo **entienda**:
autocompleta las clases de Android y de tus librerias, y no marca en rojo lo que
compila bien. En VS Code:

1. Espera a que abajo diga **"Java: Ready"** (la primera vez, un poco mas).
2. Abre tus archivos desde la carpeta de tu proyecto; la otra, "clases para VS Code
   (kit)", es del kit.
3. Pon un punto de interrupcion: clic a la izquierda del numero de linea.
4. **F5**, con "Android: depurar la app (kit)".

La app sigue y se para en tu punto: ves las variables y avanzas paso a paso. Hace
falta la extension "Extension Pack for Java" de VS Code.

Lo que abre es un **espacio de trabajo** (`.code-workspace`) que el kit deja en
`Android\vscode`, junto a esta carpeta: **no escribe nada dentro de tu proyecto**. Si
VS Code no se abre solo: File > Open Workspace from File, y ese archivo. Si anades una
libreria al proyecto, vuelve a pasar por la opcion 4 para que VS Code la conozca. Lo
que no da es el disenador de pantallas (layouts): eso sigue siendo de Android Studio.

## El telefono

- Recuerda lo que instalas y sus datos, como uno de verdad. Para cerrarlo, la **X**
  de su ventana: guarda donde se quedo y la siguiente vez arranca en segundos.
- Junto al telefono se abre una **ventana negra** con su registro. Los avisos que
  salen ahi son normales (ver "Los avisos de la ventana negra", abajo). **No la cierres**: cierra
  el telefono de golpe, sin guardar.
- Abajo tiene los botones de Android: inicio, recientes y atras.
- **Si no lo tocas, la pantalla se apaga**, como en un telefono. El boton de encendido
  (el primero de la barra lateral) la vuelve a encender.
- Si al arrancar sale un aviso **"Detected ADB"**, dale a **OK**: el paquete usa su
  propio adb y no le afecta.

**En un telefono de verdad (USB):** si prefieres probar en tu movil, conectalo con el
cable, activa la "Depuracion por USB" (en Opciones de desarrollador) y, en una consola
en esta carpeta: `bin\start\Start-AndroidApp.bat -Usb`. La primera vez el telefono
pregunta "Permitir depuracion por USB": acepta. Depende de que tu equipo deje usar el
USB. Las opciones que usan el telefono ya abierto (3, 7, 8 y de la 12 a la 15), si no
hay ningun telefono virtual abierto, usan el movil conectado sin que se lo digas, y lo
avisan.

**Sin cable (Wi-Fi), opcion 17:** el PC y el movil en la misma red (si la Wi-Fi de la
empresa no deja que se vean, conecta el PC al punto de acceso del movil). Con Android 11
o mas: en el movil, Opciones de desarrollador > *Depuracion inalambrica* > *Vincular
dispositivo con codigo*, y das la IP y el puerto que pone ahi, el codigo, y el puerto
de *Direccion IP y puerto* de esa pantalla. Con cualquier Android: el cable una vez, y
la opcion 17 lo pasa a Wi-Fi (despues se quita, hasta que el movil se reinicie).
Conectado, las opciones lo usan igual que si fuera por cable.

## Los avisos de la ventana negra

Ninguno es un error; el telefono arranca igual.

| Aviso | Que es |
|---|---|
| `unsupported Vulkan API level` | El driver de graficos es antiguo para el Vulkan que pide el emulador. El paquete arranca el emulador usando la tarjeta por Direct3D (ANGLE), que no necesita ese Vulkan; si no hay tarjeta usable, dibuja con el procesador (funciona, algo mas lento). |
| `Failed to load snapshot 'default_boot'` y `does not have the requested snapshot` | Es la primera vez: todavia no hay donde se quedo. Si lo cierras con la X, la siguiente arranca en segundos y no sale. |
| `Failed to process .ini file` | Un archivo de ajustes que aun no existe; se crea solo. |
| `Failed to load opengl32sw` | Busca una pieza de graficos que no trae, y usa la de Windows. |
| `Host EGL config ... was not added` | Lista formatos de imagen de la tarjeta grafica que no usa. |
| `FeatureControl is requesting a non existing feature`, `gRPC`, `IPv6` | Mensajes internos del emulador. |

## Donde queda cada cosa

| | |
|---|---|
| SDK de Android y emulador | `Android\`, junto a esta carpeta |
| El JDK que pide el proyecto | `Java\`, junto a esta carpeta |
| Los telefonos virtuales | `%LOCALAPPDATA%\CriisDevKit\android-avd` |
| La version de Gradle del proyecto | `%USERPROFILE%\.gradle`, o la carpeta de `GRADLE_USER_HOME` si la tienes (la baja el propio proyecto) |

Tus programas de siempre no cambian: si ya tienes Java instalado, `java` sigue
siendo el tuyo.

## Si algo falla

- **"PKIX path building failed" o "certificado de la empresa":** la red abre el HTTPS
  con un certificado propio que el Java del proyecto no conoce. El paquete lo busca, lo
  pone y vuelve a compilar solo. Si no lo encuentra, o sigue fallando, pide a IT el
  certificado **raiz** de la empresa (un `.cer`; el de un sitio no sirve) y, en una
  consola en esta carpeta:

  ```
  bin\start\Start-AndroidApp.bat -Path C:\ruta\del\proyecto -Certificado C:\ruta\empresa.cer
  ```

- **No descarga en la red de la empresa:** si el proxy pide usuario y clave, abre una
  consola (cmd) en esta carpeta y antes de `Android.bat` escribe:

  ```
  set HTTPS_PROXY=http://usuario:clave@proxy.empresa:8080
  ```

- **Windows pregunta por el firewall:** no deberia pasar. Si pasa, dale a Cancelar y
  avisa de que programa era.
- **Cualquier otra cosa:** copia el mensaje en rojo y mandaselo a quien te paso este
  paquete.
