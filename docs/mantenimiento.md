# Mantener el entorno

Diagnosticar, verificar, actualizar, desinstalar y saber que version responde.

> Parte de la documentacion de **CriisDevKit**. Vuelta al [README](../README.md).

## Que tiene ocupado un archivo o un puerto

Cuando algo "no se puede borrar / esta en uso", o un puerto esta ocupado y no sabes por
quien, `Find-Lock` lo dice -el proceso, con su nombre y su PID- sin pedir admin. En el
menu, opcion **54**.

```powershell
.\bin\kit\Find-Lock.bat -Archivo C:\...\Android\sdk\platform-tools\adb.exe
.\bin\kit\Find-Lock.bat -Puerto 5037
```

Para el archivo usa **Restart Manager** (la misma API que mira un instalador antes de
reemplazar algo); para el puerto, `Get-NetTCPConnection`/`Get-NetUDPEndpoint` (y, en un
Windows muy viejo, `netstat -ano`). De un proceso ajeno, sin admin, puede salir solo el
nombre; de uno tuyo, tambien la ruta. Fue justo lo que hacia falta con el "Acceso
denegado a adb.exe" al quitar Android: ver quien lo tenia abierto y cerrarlo.

## Registro de ejecuciones

Cada ejecucion deja un archivo en `%LOCALAPPDATA%\CriisDevKit\logs`, con el
nombre del comando y la hora:

```
Setup-PythonEnv-20260807-153529.log
Doctor-Env-20260807-154551.log
```

Se conservan los **20 ultimos**. `Doctor` te dice cuantos hay y cual es el de esa
ejecucion, para que puedas adjuntarlo a un ticket sin buscarlo.

### Para que sirve

El kit falla en la maquina de **otra persona**, no en la tuya: es un portatil
corporativo con otro proxy, otras politicas y otra red. Sin registro, lo unico que
podias pedirle era una captura de pantalla, y solo de lo que aun se viera.

| Sin registro | Con registro |
|---|---|
| "me sale un error" + captura recortada | el archivo entero, con horas |
| la ventana se cerro y no hay nada | queda en disco |
| no se sabe que version de Windows ni de PowerShell | van en la cabecera |
| hay que reproducirlo para verlo | ya esta reproducido |

Tambien captura lo que se te fue de la pantalla al hacer scroll, y el orden exacto
en que pasaron las cosas.

### Como esta hecho

Se usa `Start-Transcript`, no un `append` dentro de `Write-Log`. El motivo es
concreto: `Doctor` imprime casi todo con `Write-Host` (39 llamadas frente a 3 de
`Write-Log`), asi que enganchar solo `Write-Log` habria dejado el registro **vacio
justo en el caso que mas importa**. El transcript captura toda la salida de consola
sin tocar ninguna de las ~300 llamadas del kit.

Reglas que cumple:

- **Nunca rompe nada.** Disco lleno, permisos, un transcript ya abierto: se ignora
  y la herramienta sigue.
- **Silencioso.** El "Transcript started" iria a parar a la salida que leen otros
  procesos.
- **La clave del proxy no acaba ahi**, ni siquiera dentro de un mensaje de .NET.
- Se desactiva con `CRIISDEVKIT_NOLOG`.

## Que hay para actualizar

```powershell
.\bin\env\Update-Env.bat                 Todo lo instalado
.\bin\env\Update-Env.bat -Runtime Java   Solo uno
```

```
  Runtime               Instalado       Disponible
  Python 3.12           3.12.10         3.12.10         al dia
  Java 21               jdk-21.0.12+8   jdk-21.0.12+8   al dia
  Node 22 (suelto)      22.14.0         22.23.2         actualizable
  Angular CLI 20        20.3.33         20.3.33         al dia
  Node 22 (de Angular)  22.23.2         22.23.2         al dia

Para actualizar:
  Node 22 (suelto)   .\bin\setup\Setup-NodeEnv.bat -NodeVersion 22.23.2 -Force
```

**Sin `-Apply` no instala nada**, igual que `Doctor` sin `-Fix`: solo lee y te da el
comando exacto. Sale con codigo **1 si hay algo que actualizar**, para poder
encadenarlo.

Distingue la Node suelta de la que Angular instala para si mismo, porque son
instalaciones independientes: la de Angular la elige su CLI y no se toca a mano.

Mira tambien **PHP** (cada linea contra el ultimo parche de la suya), su **Composer** y
**MariaDB** (`-Runtime Php`, `-Runtime MariaDB`):

```
  PHP 8.4             8.4.27          8.4.28          actualizable
  Composer (PHP 8.4)  2.11.4          2.11.4          al dia
  MariaDB 11.8        11.8.9          11.8.10         actualizable

Para actualizar:
  PHP 8.4                  .\bin\setup\Setup-PhpEnv.bat -PhpVersion 8.4 -Actualizar
  MariaDB 11.8             .\bin\setup\Setup-MariaDB.bat -Version 11.8 -Force
```

PHP no se reinstala con `-Force`, que borraba la carpeta con tu `php.ini` (Xdebug, las
extensiones, tus cambios): `-Actualizar` prepara el nuevo aparte, le pasa tu `php.ini`,
la DLL de Xdebug, Composer y la CA, y solo al final lo cambia por el de antes; si algo
usa el de antes (el servidor en marcha), no cambia nada y lo dice. Pone tambien Composer
al dia. MariaDB `-Force` la para si esta en marcha y cambia los programas: tus bases no
se tocan.

### -Apply: aplicarlas

```powershell
.\bin\env\Update-Env.bat -Apply                 Pide confirmacion
.\bin\env\Update-Env.bat -Runtime Node -Apply   Solo uno
.\bin\env\Update-Env.bat -Apply -Force          Sin preguntar
```

Ejecuta **exactamente los mismos comandos** que imprime sin el parametro, uno detras
de otro. No hay una segunda implementacion de "actualizar" que pueda desviarse de lo
que se anuncia: la cadena que se imprime y la que se ejecuta son la misma, y hay una
prueba que lo comprueba.

Tres decisiones que se notan cuando algo va mal:

- **El aviso de pip sale antes de confirmar, y nombra las versiones afectadas.**
  Actualizar implica `-Force`, que reinstala desde cero, y en Python eso borra sus
  paquetes. Enterrado al final de la lista no lo leia nadie, y eso no tiene vuelta
  atras. Antes: `pip freeze > requirements.txt`. Solo sale si hay algun Python.
- **Una orden que ya se ejecuto no se repite**: PHP y su Composer se ponen al dia con
  la misma (`-Actualizar`), y va una vez.
- **Si un comando no se resuelve, no se aplica nada.** Ni siquiera los que si. Dejar
  una tanda a medias deja el entorno en un estado que nadie pidio y que no se ve.
- **Pero si uno FALLA al ejecutarse, se sigue con el resto.** Que no se pueda bajar
  el JDK no es razon para no actualizar Maven. Se apuntan y se listan al final.

Termina diciendo como comprobar que quedo bien: `.\bin\env\Verify-Env.bat`.

## Actualizar el propio kit

```powershell
.\bin\kit\Update-Kit.bat -Check       Dice si hay una version nueva (con sus novedades)
.\bin\kit\Update-Kit.bat              Ensena que trae y que cambia, y pregunta antes de ponerla
.\bin\kit\Update-Kit.bat -Si          La pone sin preguntar
.\bin\kit\Update-Kit.bat -Revertir    Vuelve a la de antes
```

Antes, para tener la version nueva en el equipo del trabajo habia que llevarla a mano.
Ahora sale de las **releases de GitHub**, por consola. Hasta la 2.10.1 estaba tambien en
el menu (la opcion 37); desde que las versiones no se publican ya no esta, y escribir
37 en el menu dice donde quedo.

> **Desde el 09/12/2026 las releases se quedan en borrador** (ver
> [Desarrollo](desarrollo.md#publicar-una-version)): `Update-Kit` dice "No hay ninguna
> version publicada todavia" hasta que se publique una a mano en GitHub. Ninguna copia
> del kit se actualiza sola.

- Mira la ultima siguiendo la redireccion de `releases/latest`, sin gastar consultas
  de la API (sin autenticar deja 60 por hora y por IP, y en una oficina sale todo el
  mundo por la misma).
- Baja el zip y lo comprueba contra el **SHA-256** que se publica a su lado. Sin el
  no actualiza: un kit a medias no arranca. Despues comprueba que dentro esta el kit
  entero y que dice ser la version que se pidio.
- **Antes de aplicar ensena las novedades** (las notas de la release) y **que archivos
  van a cambiar o a quitarse**, y pide confirmacion: no actualiza a ciegas. Con `-Si`
  (o `-Force`) no pregunta. Si no se llega a la API de GitHub, se salta las notas y
  deja el enlace a la pagina de la release.
- Antes de tocar nada guarda lo que va a cambiar en
  `%LOCALAPPDATA%\CriisDevKit\kit-anterior`, y `-Revertir` lo deja como estaba.
- `bin`, `scripts`, `lib`, `tests` y `docs` quedan **exactamente** como en la version
  nueva: lo que ya no trae, se borra (un script que cambio de carpeta dejaba una
  copia vieja que podia encontrarse antes que la buena). En la raiz solo se escribe
  lo que trae la version nueva: **tu `sources.json` y tus bundles se respetan**. Los
  runtimes instalados viven fuera de la carpeta del kit y no se tocan.
- Los `.bat` que cambian se ponen unos segundos **despues** de terminar: cmd lee un
  `.bat` a trozos mientras lo ejecuta, y sobrescribir el que esta en marcha le hace
  ejecutar lineas que no son.
- En un **clon de git** no hace nada: ahi se actualiza con `git pull`, y sobrescribir
  los archivos dejaria el repositorio lleno de cambios.

Se puede apuntar a otra copia del repositorio (un fork, o el espejo interno) con
`$env:CRIISDEVKIT_REPO = "usuario/repositorio"`, o a un espejo con `sources.json`.

> La 2.3.0 es la primera que trae `Update-Kit`. A un equipo con una anterior hay que
> llevarla a mano una ultima vez; a partir de ahi, ya no.

## Diagnostico

```powershell
.\bin\kit\Doctor-Env.bat              Diagnostico completo (solo lee, no toca nada)
.\bin\kit\Doctor-Env.bat -SkipNetwork Sin pruebas de conectividad
.\bin\kit\Doctor-Env.bat -Red         Ademas, prueba la red "de verdad" (ver abajo)
.\bin\kit\Doctor-Env.bat -Fix         Repara lo que se pueda arreglar en local
.\bin\kit\Doctor-Env.bat -Report      Ademas, guarda un informe para adjuntar a un ticket
```

### -Red (probar la red de verdad)

El diagnostico normal mira si se **llega** a los dominios (por la pila de Windows). Con
`-Red` ademas baja algo pequeno **por la via de cada herramienta instalada**, que es la
que de verdad importa porque cada una confia en su propio almacen de certificados: `git`
con `ls-remote`, `pip`/Python con una peticion HTTPS, y Maven/Gradle con el JDK (su
`cacerts`). Si una falla, dice si es el **certificado** de la empresa (ponle la CA), el
**proxy** (pide usuario y clave) o el **cortafuegos** (no se llego). Es mas lento; por eso
no va por defecto. Tambien en el menu, opcion **33**.

```powershell
.\bin\kit\Doctor-Env.bat -Red
```

### -Cache (podar y verificar la cache de descargas)

La cache (`%LOCALAPPDATA%\CriisDevKit\descargas`) guarda los zips ya verificados por su
hash, para no volver a bajarlos; se recorta sola para no pasar de 3 GB. Con `-Cache` el
Diagnostico la repasa **a fondo**: recalcula el hash de **cada** archivo y avisa de los
que ya no cuadran (corruptos, o a medias). No sirven -se recalcularian igual al usarlos-
y con `-Fix` se quitan para ganar espacio. Es mas lento (lee cada byte), por eso no va
por defecto. Para vaciarla entera basta con borrar la carpeta.

```powershell
.\bin\kit\Doctor-Env.bat -Cache          lista lo que hay y lo que no cuadra
.\bin\kit\Doctor-Env.bat -Cache -Fix     ademas quita los corruptos
```

### Lo que el kit guarda en este equipo

El Diagnostico termina diciendo cuanto ocupa el kit en `%LOCALAPPDATA%\CriisDevKit` y en
que, de lo que mas a lo que menos: los telefonos virtuales (que pueden ser varios GB), la
cache de descargas, la version anterior del kit, el registro, los informes...

```
-- Lo que el kit guarda en este equipo -----------------------
      Ocupa                     8,9 GB en %LOCALAPPDATA%\CriisDevKit
          7,7 GB  Telefonos virtuales: tuyos, con sus apps y datos (se borran desde la 71)
          1,2 GB  Cache de descargas: se vuelve a bajar si hace falta
          551 KB  Version anterior del kit: para volver atras
          ...
      Se puede liberar          1,2 GB sin perder nada (lo que se vuelve a bajar)
```

**Se puede liberar** es solo lo que se vuelve a bajar o a calcular cuando haga falta: la
cache de descargas, el indice del SDK de Android, lo leido de cada APK y los certificados
raiz de PHP. Si pasa de 1 GB, `-Fix` ofrece vaciarlo (por debajo no merece la pena:
volver a bajarlo cuesta mas que lo que se gana). Nunca toca lo que es tuyo: los telefonos
virtuales, la clave con la que el kit firma, los informes, el registro, las copias del
PATH y del estilo, ni la version anterior del kit.

### -Report

Guarda el diagnostico en un markdown listo para mandar a IT, con el equipo, el
usuario, la build de Windows, la version de PowerShell y la del kit:

```powershell
.\bin\kit\Doctor-Env.bat -Report                              a %LOCALAPPDATA%\CriisDevKit\informes
.\bin\kit\Doctor-Env.bat -Report -ReportPath D:\ticket.md     a donde tu digas
```

**Sale anonimizado**, asi que el archivo se puede adjuntar tal cual sin filtrar quien
eres: tu usuario, el nombre del equipo y las rutas que los contienen salen como
`<usuario>`, `<equipo>`, `%USERPROFILE%` y `%KIT%`, y la clave del proxy va enmascarada
(`usuario:***@servidor`). El `-Json`, que es para una maquina y se queda en tu equipo,
si conserva los valores de verdad. Se escribe **antes** de las reparaciones a proposito:
si lo generas junto con `-Fix`, lo util para el ticket es lo que fallaba, no como quedo
despues.

En `%LOCALAPPDATA%\CriisDevKit\informes` se quedan **los 20 ultimos de cada tipo** (los
`.md` del `-Report`, los `.json` del `-Json` y los `.zip` del informe de Android, la
opcion 64): al guardar uno nuevo se borran los mas viejos. Solo los que el kit nombra
asi (`doctor-<fecha>.md`...): lo que dejes tu en esa carpeta no se toca, y lo que
mandes a otra con `-ReportPath` o `-JsonPath` tampoco.

### -Json

Lo mismo, pero para que lo lea una maquina: comprobar el entorno en un pipeline, o
juntar los informes de varios equipos y ver que tienen en comun. `-Report` es para
que lo lea una persona; esto, para que no.

```powershell
.\bin\kit\Doctor-Env.bat -Json                            a %LOCALAPPDATA%\CriisDevKit\informes
.\bin\kit\Doctor-Env.bat -Json -JsonPath D:\equipo.json   a donde tu digas
```

```json
{
  "version_formato": 1,
  "kit":      { "version": "2.3.0", "raiz": "...", "workspace": "..." },
  "maquina":  { "equipo": "PC-1234", "usuario": "jperez", "windows": "10.0.26200.0" },
  "resumen":  { "problemas": 0, "avisos": 3 },
  "secciones": [
    { "titulo": "Java",
      "comprobaciones": [
        { "etiqueta": "JAVA_HOME vs java", "valor": "descuadrados: 1.8.0_202 frente a 24.0.2",
          "estado": "warn",
          "detalles": ["'java' en consola responde 24.0.2, pero Maven, Gradle y los IDE",
                       "leen JAVA_HOME: compilarian con Java 8."] } ] } ],
  "reparaciones": []
}
```

Cada detalle **cuelga de su comprobacion**, que es la diferencia con el markdown:
alli son lineas sangradas y hay que adivinar a cual se referian.

El codigo de salida sigue siendo **1 si hay algo grave**, asi que en un pipeline se
puede fallar por el codigo y mirar el JSON solo cuando falla, sin parsear nada en el
caso normal. `reparaciones` dice, ademas, cuales de esos problemas tienen arreglo
automatico con `-Fix`.

Se escribe **sin BOM**, al reves que el resto de los JSON del kit. Los otros se los
lee el propio kit y `ConvertFrom-Json` se traga el BOM; este lo va a abrir `jq` o
Python, donde tres bytes invisibles al principio son un error de sintaxis que no
explica de que va.

### -Fix

Sin `-Fix`, `Doctor` **no modifica nada**. Con `-Fix` repara solo lo que se puede
arreglar sin descargar, y pide confirmacion antes:

| Se repara | |
|---|---|
| Shells que faltan | `shell-vN.bat`, `pyXYZ-shell.bat`, `javaN-shell.bat` |
| `._pth` sin parchear | Python embeddable de los de antes, donde pip no importaria |
| `JAVA_HOME` roto | Apuntando a una carpeta que ya no existe |
| PATH duplicado | Entradas repetidas |
| PATH con rutas muertas | **Solo las que cuelgan de las carpetas del kit** |
| Modo restringido | En el **VS Code portable del kit**, si es el que se usaria para depurar. El de tu VS Code no se toca |

Lo que necesita reinstalar (un `node.exe` corrupto, un `ng.cmd` que falta) no se
toca: se te dice que reejecutes el setup correspondiente. Tampoco se instalan las
extensiones de depuracion de VS Code que falten (necesitan red): la seccion
*Depuracion (VS Code)* las lista y se instalan solas la primera vez que depuras.

**Las rutas muertas ajenas nunca se borran.** Una ruta que hoy no existe puede ser
una unidad de red o un USB desconectado en este momento; borrarla seria destruir
algo que si quieres. `Doctor` las lista marcadas como *(ajena: no se toca)*.

Es lo primero que conviene ejecutar cuando algo falla, o al llegar a un equipo nuevo.
No modifica nada: solo lee. Comprueba integridad del kit, sistema y espacio libre,
proxy y conectividad a **todos** los dominios de los que depende el kit, agrupados por
para que sirven (Android/`dl.google.com`, Gradle/`services.gradle.org`, Maven, Node,
npm, Python/`pypi.org`, Java, GitHub y PHP), versiones de
Angular/Node/Python instaladas (incluido si el `._pth` esta parcheado y si pip responde),
herramientas de `Install-NoAdmin`, si Windows encuentra los runtimes de Visual C++ para
programas de 32 y de 64 bits, y salud del PATH (duplicados, rutas muertas, longitud).

Sale con codigo 1 si encuentra algun problema grave, para poder encadenarlo en scripts.

Todos los `.bat` propagan el codigo de salida de su `.ps1`. Como ademas terminan en
un `pause` (para que la ventana no se cierre al hacer doble clic), define
`CRIISDEVKIT_NOPAUSE` cuando los invoques desde otro script y no esperaran tecla:

```powershell
$env:CRIISDEVKIT_NOPAUSE = "1"
.\bin\kit\Doctor-Env.bat -SkipNetwork
if ($LASTEXITCODE -ne 0) { "revisa el entorno antes de seguir" }
```

## Verificar lo instalado

`Doctor` mira la maquina entera y por encima. `Verify-Env` mira **un runtime y mas
hondo**: si su firma sigue siendo la de siempre, si la instalacion esta completa, si
lo que hay dentro es de la version que dice la carpeta, y si el shell y el PATH
siguen en su sitio.

```powershell
.\bin\env\Verify-Env.bat                          todo lo instalado
.\bin\env\Verify-Env.bat -Runtime Java            solo Java
.\bin\env\Verify-Env.bat -Runtime Java -Version 21 solo esa linea
```

```
  Java 21
  ...\Java\jdk-21
[ok]  version                 21.0.12.1+1
[ok]  firma                   Eclipse Foundation
      sha-256 al instalar     no consta
        Se verifico al descargar, pero no se guardo: no hay contra que comparar.
[ok]  shell                   java21-shell.bat
[ok]  PATH de usuario         1 entrada(s)
```

Es de solo lectura: no descarga, no repara y no toca nada. Cuando encuentra algo,
dice con que comando se arregla. Sale con **1 si hay algo grave**, para encadenarlo.

### Lo que NO puede comprobar

**El SHA-256 de los archivos instalados.** Los `Setup-*` verifican el checksum al
descargar y despues **borran el archivo**, asi que no queda contra que comparar. La
unica excepcion es Python, que si anota el suyo.

Por eso se dice `no consta` en vez de callarlo: dar a entender una garantia que no
existe es peor que no darla.

Lo que si detecta un binario **cambiado despues de instalar** es la firma
Authenticode, y esa si se comprueba. Es la diferencia entre "este archivo es el que
descargue" (que ya no se puede saber) y "este archivo lo sigue firmando quien tiene
que firmarlo" (que si).

Python es la excepcion al reves: el de python-build-standalone **no va firmado**, asi
que su firma sale como "no aplica" y lo que lo respalda es el SHA-256 anotado.

### VCRuntime y Apps

Tambien se verifican, sin `-Version` porque no tienen lineas:

| | Que se mira |
|---|---|
| `VCRuntime` | que todas las DLL sigan firmadas por Microsoft, y que sean de la arquitectura de su carpeta: una de 64 bits en `x86\` daria `0xc000007b` |
| `Apps` | que ningun `.exe` tenga la firma **rota** (firmado, pero cambiado despues). Sin firma no es fallo: hay mucho software legitimo sin firmar |

## JAVA_HOME: el descuadre que no se ve

`java` en consola lo decide el **PATH**. Pero Maven, Gradle y los IDE leen
**`JAVA_HOME`**, que es otra variable. Cuando las dos apuntan a JDK distintos,
compilas con uno creyendo que usas el otro, y nada te lo dice.

`Doctor` compara las dos y avisa. Caso real de un equipo de pruebas: `java`
respondia **24.0.2** y `JAVA_HOME` apuntaba a un **`jdk1.8.0_202` de 2019**, asi
que todo se compilaba contra Java 8.

Alinearlo **no necesita admin**: el `JAVA_HOME` de usuario le gana al de maquina
(comprobado). Lo hace `.\bin\setup\Setup-JavaEnv.bat -SetJavaHome`.

> Cambia con que JDK compilan **todos** tus proyectos. Si algo corporativo
> depende de un Java antiguo, se entera.

## Desinstalacion

```powershell
.\bin\env\Uninstall-Env.bat -Runtime Python                            Lista lo instalado
.\bin\env\Uninstall-Env.bat -Runtime Python -Version 3.12 -WhatIf      Muestra el plan
.\bin\env\Uninstall-Env.bat -Runtime Python -Version 3.12              Retira esa version
.\bin\env\Uninstall-Env.bat -Runtime Angular -Version 20 -Node 22.23.2 Angular y su Node
.\bin\env\Uninstall-Env.bat -Runtime Angular -All                      Todo el runtime
.\bin\env\Uninstall-Env.bat -Runtime VCRuntime -Version 2012          Visual C++ 2012 (x86 y x64)
.\bin\env\Uninstall-Env.bat -Runtime Apps -Version MiApp               Una app portable
.\bin\env\Uninstall-Env.bat -Runtime Php                               PHP y Composer
.\bin\env\Uninstall-Env.bat -Runtime MariaDB                           MariaDB (tus bases se quedan)
.\bin\env\Uninstall-Env.bat -Runtime Android                           El SDK y los telefonos
.\bin\env\Uninstall-Env.bat -Everything                                TODO, de todos
```

`-Everything` recorre el catalogo de runtimes, asi que uno nuevo queda cubierto por
estar en el catalogo y no por acordarse de tocar este comando. Sustituye a ejecutarlo
nueve veces para dejar limpia una maquina. Incluye `VCRuntime\` y `Apps\`, y tambien
**PHP, MariaDB (los programas) y el SDK de Android**, que no son del catalogo: cada uno
se quita con su propio `Setup` (`-Quitar`), que sabe lo suyo (parar MariaDB, retirar
`ANDROID_HOME` y el adb del emulador). Hasta ahora se quedaban, aunque la 38 decia
"Vacio = TODO". Con `-Runtime Php`, `MariaDB` o `Android` se quita uno solo, con su
propia confirmacion.

En el menu, la **38** dice que se puede quitar (los mismos nombres que admite
`-Runtime`, tambien `php`, `mariadb` y `android`) y una errata se dice ahi mismo, sin
ejecutar nada.

Al final ensena lo que el kit guarda en `%LOCALAPPDATA%\CriisDevKit` (lo mismo que el
Diagnostico) y pregunta, **siempre con "no" por defecto**:

1. Borrar la cache, el registro, los informes y lo demas.
2. Y despues, **una por una**, lo que es tuyo: los telefonos virtuales (lo que mas ocupa,
   con tus apps y sus datos), las copias de tus archivos de antes de arreglar el estilo
   (91), tus bases de datos de MariaDB (93 y 94), las copias que se guardaron de ellas
   antes de importar un `.sql` y las de tus `.env` de antes de escribirles la conexion.
   Lo tuyo **nunca** va en "lo demas".

Con MariaDB en marcha, de sus bases ni se pregunta: un servidor en marcha deja borrar
unos archivos y otros no, y las bases quedarian a medias. Se dice como pararla (94, `p`).

Se quedan **siempre** la clave con la que el kit firma las APK de prueba (una app
firmada con ella no se puede actualizar con otra; si no la quieres, se borra a mano),
las copias del PATH (por si hay que deshacer la propia desinstalacion) y el AutoRun de
cmd que habia antes de Use-Env. Si Use-Env sigue activado, sus archivos tambien se
quedan: cmd los llama al abrirse y sin ellos cada consola empezaria con un error
(`Use-Env.bat -Off` primero). Lo que esta en uso, como el registro de esa misma
ejecucion o un telefono abierto, se queda y lo dice. Con `-WhatIf` solo ensena que
habria; con `-Force` no se pregunta y por eso no se borra nada de ahi.

Lo que **no** deshace, y lo dice antes de confirmar: las DLL que `Install-VCRuntime`
copio junto a tus programas (esos programas siguen funcionando) y lo que
`Install-NoAdmin` instalo por usuario, que se quita desde *Configuracion >
Aplicaciones* como cualquier otra.

> Nunca toca la carpeta madre del workspace, la que contiene el kit y tus proyectos.
> Con `-Everything` esa era la ruta que quedaba en la variable de "retirar la carpeta
> si queda vacia", asi que hay una guarda explicita y una prueba de que ninguna
> entrada del catalogo puede componerla.

Retira la carpeta **y** limpia las entradas del PATH que apuntaban ahi. Sin esto,
borrar la carpeta a mano dejaba rutas muertas en el PATH del usuario para siempre.

- Pide confirmacion salvo con `-Force`, y `-WhatIf` no toca nada.
- Solo reconoce lo que el propio kit creo (`angular-vN`, `node-vX-win-x64`,
  `python-X.Y`, `npm-cache`). Cualquier otra carpeta que hubiera ahi se ignora.
- Nunca toca el PATH de maquina ni instalaciones ajenas al kit.
- Limpia el PATH **antes** de borrar carpetas: si algo falla, es preferible un PATH
  correcto con una carpeta de sobra que al reves.
- Guarda copia del PATH previo en `%LOCALAPPDATA%\CriisDevKit\path-backups\`.

## Que version responde cuando hay varias

**Usa siempre los shells generados.** Es la unica forma fiable, y aqui esta el porque.

### Limitacion: el kit no puede ganarle al PATH de maquina

Windows construye el PATH de un proceso nuevo asi:

```
PATH del proceso  =  PATH de MAQUINA  +  PATH de USUARIO
                     (HKLM, necesita admin)  (HKCU, es donde escribe el kit)
```

El bloque de maquina va **antes**. Si ya tienes algo instalado ahi (por ejemplo
`C:\Program Files\nodejs`), ese gana siempre, por mucho que el kit ponga su version
la primera dentro del bloque de usuario. Y el kit **no puede** tocar el PATH de
maquina: haria falta admin, que es justo lo que este proyecto evita.

Ejemplo real con Node 24 instalado por el kit y Node 22 en Program Files:

| | `node` | `ng` |
|---|---|---|
| Dentro de `shell-v22.bat` | **24.19.0** | **22.1.2** |
| Terminal normal | 22.18.0 | 20.2.0 |

Los shells generados hacen `set PATH=<kit>;%PATH%`, que antepone al PATH **ya
compuesto**, y por eso si ganan. `.\bin\kit\Doctor-Env.bat` diagnostica esto en su seccion
*Que version responde* y dice cual arranca de verdad.

Y no se limita a contarlo: cuando detecta un `[X] NO es la del kit`, **ofrece
activarlo con `Use-Env`** y `-Fix` lo aplica, con el runtime y la version ya
resueltos. Comprobado en un equipo con un Oracle Java 24 de maquina tapando el JDK
25 del kit: antes de `-Fix` respondia 24.0.2 y despues 25.0.4.1, en cmd y en
PowerShell.

> Esa reparacion es distinta de las demas: toca tu perfil de PowerShell y el
> AutoRun de cmd. `-Fix` te lo dice aparte antes de pedir confirmacion, y se
> revierte con `.\bin\env\Use-Env.bat -Off`.

### Use-Env: ganar tambien en terminales normales

```powershell
.\bin\env\Use-Env.bat                                  Ver estado
.\bin\env\Use-Env.bat -Runtime Angular -Version 22     Activar
.\bin\env\Use-Env.bat -Runtime Git -Version 2.55       Vale para los nueve runtimes
.\bin\env\Use-Env.bat -Off -Runtime Angular            Desactivar una
.\bin\env\Use-Env.bat -Off                             Desactivar todo
```

Admite los nueve: `Angular`, `Python`, `Java`, `Node`, `Git`, `Maven`, `Gradle`,
`Dotnet` y `VSCode`.

No se puede reordenar el PATH de maquina, pero **si se puede ejecutar codigo al abrir
cada terminal**, y eso ocurre despues de que Windows lo componga. Ahi la version del
kit si gana. Los dos enganches son de usuario y no necesitan admin:

| Shell | Donde |
|---|---|
| PowerShell | bloque marcado en `$PROFILE.CurrentUserAllHosts` |
| cmd.exe | `HKCU\Software\Microsoft\Command Processor` valor `AutoRun` |

#### Que hace falta para poder usarlo

Nada especial salvo una cosa: la **ExecutionPolicy** de PowerShell. Si esta en
`Restricted` o `AllSigned`, el perfil no se ejecuta y el enganche de PowerShell no
funciona (el de `cmd.exe` si, porque no es PowerShell).

`Use-Env` lo mira antes de pedir confirmacion. Con la politica bloqueando, **no
engancha PowerShell**: solo cmd, y te dice como arreglarlo. Enganchar igual dejaba
un perfil que no se puede cargar, y cada terminal nueva abria con un error rojo sin
activar nada. Cuando cambies la politica, vuelve a activar y entonces engancha los
dos.

`.\bin\kit\Doctor-Env.bat` tambien lo comprueba y lo reporta en la seccion *Sistema*:

- Si viene de `CurrentUser`, se arregla sin admin:
  `Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned`
- Si viene de `MachinePolicy` o `UserPolicy`, es politica de grupo y hay que pedirlo a IT.

No confundir con el `-ExecutionPolicy Bypass` que usan los `.bat` del kit: eso solo
afecta a ese proceso concreto, no a las terminales que abras tu.

#### Donde vive el perfil

En tu carpeta de usuario, pero Windows redirige `Documentos` si tienes OneDrive:

```
sin redireccion :  C:\Users\<usuario>\Documents\WindowsPowerShell\profile.ps1
con OneDrive    :  C:\Users\<usuario>\OneDrive\Documents\WindowsPowerShell\profile.ps1
```

El kit usa `$PROFILE.CurrentUserAllHosts`, o sea lo que diga Windows en cada maquina.

**Si esta en OneDrive, el perfil se sincroniza a tus otros equipos.** No rompe nada:
el bloque va envuelto en `Test-Path` y los archivos generados viven en
`%LOCALAPPDATA%`, que no se sincroniza, asi que en la otra maquina el bloque
simplemente no hace nada. Pero tendras ahi un `profile.ps1` que no pediste.

Resultado medido, con Node 22 de sistema instalado con admin:

| | antes | con Use-Env |
|---|---|---|
| `node` en cmd/PowerShell nuevos | 22.18.0 | **24.19.0** |
| `ng` | 20.2.0 | **22.1.2** |

Detalles de seguridad, porque `AutoRun` corre en **cada** `cmd`, incluidos los
`cmd /c` que lanzan npm y otras herramientas:

- El script generado es **completamente silencioso**: cualquier salida corromperia
  lo que esos procesos leen. Verificado: `cmd /c echo HOLA` devuelve una sola linea.
- Una **guarda heredada** (`CRIISDEVKIT_ACTIVE`) evita que el PATH crezca en
  shells anidados. Verificado: 25 entradas con 1 nivel y 25 con 4 niveles.
- El bloque del perfil va envuelto en `Test-Path`, asi que si se borran los archivos
  generados el perfil sigue funcionando.
- Si ya tenias un `AutoRun` de otra herramienta, se conserva y se respalda.
- `-Off` deja perfil y registro exactamente como estaban.
- Las rutas se **escapan** al generar los scripts: comilla simple duplicada en el
  `.ps1`, porcentaje duplicado en el `.cmd`. Sin eso, una carpeta de usuario como
  `C:\Users\O'Brien` producia un `activate.ps1` roto, y como lo carga el perfil, el
  sintoma era que **todas** las terminales nuevas fallaban al abrirse sin que nada
  lo relacionara con haber ejecutado `Use-Env`. La ruta del perfil va ademas en
  comillas simples: con dobles, un `$` en la ruta (`C:\Users\dev$user`) se expandia
  y la activacion apuntaba a un sitio inexistente, fallando **en silencio**.

Los enganches solo afectan a **terminales nuevas**.

### Entre versiones del propio kit

Dentro del bloque de usuario, las rutas se anaden **al principio**, asi que responde
la ultima instalada. Antes se anadian al final y ganaba la primera instalada:
poner Python 3.12 despues del 3.11 no cambiaba a que apuntaba `python`.

Al instalar sobre otras versiones ya presentes, el script las lista y avisa.

### Angular CLI nunca se publica en el PATH global

Cada version vive en su propio `npm-global`, y ponerlas todas en el PATH haria que
`ng` fuera impredecible. Solo esta disponible dentro de su shell. `Doctor` lo indica
como *"el kit trae: ... (solo dentro de su shell)"*.
