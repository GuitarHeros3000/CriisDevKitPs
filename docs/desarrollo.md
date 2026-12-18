# Trabajar en el kit

Las pruebas, el CI y como anadir un runtime nuevo.

> Parte de la documentacion de **CriisDevKit**. Vuelta al [README](../README.md).

## Pruebas

```powershell
.\bin\kit\Run-Tests.bat                    Todas
.\bin\kit\Run-Tests.bat -Name UserPath     Solo un archivo
.\bin\kit\Run-Tests.bat -Quiet             Solo el resumen
.\bin\kit\Run-Tests.bat -Paralelo          En varios procesos (mas rapido en tu equipo)
```

Sale con codigo 1 si falla alguna, asi que se puede encadenar.

Con **`-Paralelo`** corre los archivos en varios procesos a la vez (hasta unos pocos),
y ensena el resultado por archivo segun terminan: en un equipo con varios nucleos la
suite baja a la mitad. Arrancan primero los archivos mas grandes
(`Get-PruebasEnOrden`): por orden alfabetico, uno largo que caia tarde en la cola
arrancaba cuando los demas ya acababan, y la suite entera lo esperaba. En PROCESOS y
no en hilos a proposito: varias pruebas tocan
variables de entorno del proceso, y en el mismo proceso se pisarian; cada proceso tiene
el suyo. Si un archivo no da un resultado valido en paralelo (un proceso que tropieza
en un equipo saturado), se **reintenta en serie** antes de contarlo, y si un archivo
revienta al cargarse eso si es un fallo de verdad (`Merge-PesterResults`, con prueba y
mutacion). **No va por defecto**: en el runner del CI (2 nucleos, muy justo) resulto
poco fiable, y en el kit la fiabilidad de la suite manda sobre su velocidad; por eso el
CI y el modo normal corren en serie, que es lo probado, y el paralelo es para el dia a
dia en tu equipo.

### Por que Pester 3.4

Es la version que **viene de fabrica con Windows**. Pedir Pester 5 obligaria a un
`Install-Module` contra PSGallery, que es justo lo que bloquea el proxy corporativo
para el que existe este kit: unas pruebas que no se pueden ejecutar en la maquina de
destino no sirven de nada. El runner fuerza la 3.x aunque haya una 5 instalada,
porque la sintaxis de asercion cambio (`Should Be` paso a `Should -Be`).

### Que se cubre

| Archivo | Que prueba |
|---|---|
| `Android.Tests.ps1` | El SDK sin `sdkmanager` (el indice de Google, que instalar, el `package.xml`, la licencia) y su cache, la consola de Android, la red de la empresa, la seccion de Android de `Doctor` y quitar lo que corre desde sus carpetas |
| `AndroidApp.Tests.ps1` | La app: compilarla (lo que pide cada AGP, `--offline`, la cache de compilacion, el daemon, los errores de Gradle, limpiar su cache), arrancarla, depurarla en VS Code, su registro y su ultimo crash, abrir un enlace en ella (67) y medirla (77) |
| `AndroidOpciones.Tests.ps1` | Las opciones del telefono que tocan la app, con un telefono de mentira: sus ajustes para probar (68), el informe para un ticket (64), traer un archivo (70) y sus permisos (76) |
| `AndroidTelefono.Tests.ps1` | El telefono: el virtual (y que arranque rapido), por USB y por Wi-Fi (75), `adb`, y elegir sobre cual actuar |
| `Arch.Tests.ps1` | x64 y arm64: como llama cada fuente a cada arquitectura, y que ningun patron se quede en x64 |
| `Catalog.Tests.ps1` | El catalogo y las rutas que salen de el (la carpeta y el shell de cada runtime, `Get-KitCarpeta`), `devenv.json` y el lockfile, `VCRuntime\` y `Apps\` en el bundle, y que ningun comando se quede sin un runtime |
| `CorpNet.Tests.ps1` | Lo que se escribe en la configuracion del usuario (el `settings.xml` de Maven, el `pip.ini`, el PEM de la CA, el proxy de Composer), encontrar la CA de la empresa en una cadena o un PEM, la cache de los certificados de cada JDK, y que se nieguen a actuar si falta `keytool` o `git.exe` |
| `Doctor.Tests.ps1` | La tuberia de `-Json`, que la red se compruebe a la vez (y en orden) y como se lee cada error, la CA caducada, el informe anonimizado para tickets, lo que el kit guarda en `%LOCALAPPDATA%`, leer la version de `ng` y `npm` sin ejecutarlos, y que una etiqueta larga no se pegue a su valor |
| `Documentacion.Tests.ps1` | Que la documentacion no contradiga al codigo: el menu del README letra a letra, que cada "opcion N" sea la de su comando, los parametros que cita, cuenta de comandos, el formato del bundle y enlaces; que cada comando tenga una ayuda que `Get-Help` lea; y una sola cabecera por comando, en espanol, con todos los `.bat` iguales |
| `Download.Tests.ps1` | El diagnostico de un 407, los cuatro estados de la firma Authenticode, y descargas de verdad contra un servidor local que se corta, ignora `Range`, cambia el archivo o hace de proxy con clave; y la cache |
| `InstallNoAdmin.Tests.ps1` | El ambito de una instalacion y si de verdad se evito el admin |
| `Installers.Tests.ps1` | Leer un `.exe` (32, 64 bits y arm64), abrir un bundle Burn con la firma original en medio, sacar los archivos de un MSI sin msiexec, y sacar un zip sin salirse de la carpeta ni dejarla a medias |
| `Locks.Tests.ps1` | Parsear netstat (el respaldo) y filtrar por puerto, para decir que tiene ocupado un archivo o un puerto |
| `Menu.Tests.ps1` | El menu por grupos: que hace cada cosa que se escribe en cada pantalla (buscar, la ayuda `?77`, repetir con la `r`), numeros unicos y seguidos por grupo, lo que pregunta y ejecuta cada opcion (con un `.bat` de mentira), lo instalado, MariaDB al salir, Ctrl+C, y el menu de verdad con lo que se escribe por la entrada |
| `KitUpdate.Tests.ps1` | Poner una version nueva del kit sin tocar lo del usuario, dejar pendientes los `.bat` en marcha, volver atras, y que el zip que publica el CI sea el que busca `Update-Kit` y salga como borrador |
| `Project.Tests.ps1` | Que pide un proyecto: la linea de Python de un `requires-python`, las dependencias de `pyproject.toml` (con corchetes dentro), el JDK de un `pom.xml`, un `.venv` roto, la Node del kit, y de una app de Android su AGP y sus sabores (product flavors) |
| `PaqueteAndroid.Tests.ps1` | Que el zip de Android para repartir (`tools\Build-PaqueteAndroid.ps1`) se genere, arranque y lleve solo lo de Android: ni Doctor, ni Update-Kit, ni las demas librerias enteras, ni el menu del kit |
| `Php.Tests.ps1` | Elegir la build de PHP y el Composer del indice, el `php.ini` (extensiones, la CA), actualizar sin perder lo tuyo, Xdebug, las extensiones que no vienen con PHP (95), el Doctor, que PHP pide cada proyecto, llevar PHP y MariaDB a otra maquina y lo que el menu recuerda |
| `PhpComposer.Tests.ps1` | Composer: lo que pide un `composer.json` (con un solo lector de JSON), su proxy y su cache, `outdated` y `audit`, las credenciales de los repositorios privados (cifradas, y a Composer en memoria) y probarlos (98), e instalar con una copia de paquetes (82) |
| `PhpConsola.Tests.ps1` | La consola del framework (86), los scripts de Composer (87), la Node del kit (81, 86 y 87), el registro en vivo (92) y el paquete para empezar un proyecto |
| `PhpMariaDb.Tests.ps1` | MariaDB portable (93 y 94): instalarla, exportar e importar la base de un proyecto, la conexion en su `.env` y su Doctor |
| `PhpProyecto.Tests.ps1` | Lo que necesita un proyecto y adaptar su codigo (83: Phalcon, `dblib`, `-Adaptar`), sus variables de entorno y sus conexiones a base de datos (97) |
| `PhpRevisar.Tests.ps1` | Revisar un proyecto (88-91): el lint, las pruebas y su cobertura, el analisis y el estilo, con Xdebug apagado |
| `PhpServidor.Tests.ps1` | El servidor con el `.htaccess` (84; su router, con un `php -S` de verdad: ver *Pruebas que se saltan*) y varios servicios a la vez, un sistema con su interfaz (99) |
| `Proxy.Tests.ps1` | Enmascarado de la clave, reglas de espejo y la URL del proxy |
| `Referencias.Tests.ps1` | Que ningun archivo mencione un comando que no esta donde dice, ni un documento o un comentario una funcion que ya no existe, y que ninguna variable se llame como un parametro escrito con otras mayusculas |
| `RunTests.Tests.ps1` | Sumar los resultados por archivo al correr la suite en paralelo, sin tragarse ningun fallo, y contar las saltadas |
| `Runtimes.Tests.ps1` | Resolver la version de Git y de los JDK, las URL de descarga, el Python de python-build-standalone y el shell por cada JDK |
| `Semver.Tests.ps1` | `Test-SemverRange` contra los `engines` reales del CLI |
| `Shells.Tests.ps1` | Que el `.bat` generado **funciona al ejecutarlo en cmd**, incluso con una ruta hostil, y que `Use-Env` recupera de el la ruta exacta |
| `Uninstall.Tests.ps1` | `Uninstall-Env -Everything` y `%LOCALAPPDATA%\CriisDevKit`: que pregunta (con "no" por defecto), que se borra en cada caso, y que nunca (la clave de firma, las copias del PATH, lo de Use-Env si cmd lo llama, lo de detras de un enlace); lo tuyo (telefonos, bases de MariaDB, copias del estilo) siempre aparte, y las bases no con MariaDB en marcha (con un `mariadbd.exe` de mentira); y quitar PHP, MariaDB y Android con su propio `-Quitar` |
| `UpdateEnv.Tests.ps1` | Que el comando que `-Apply` ejecuta sea el mismo que se imprime, tambien el de PHP, Composer y MariaDB |
| `UseEnv.Tests.ps1` | Que `Use-Env` no enganche el perfil de PowerShell cuando la politica de ejecucion no lo dejaria cargar |
| `UserPath.Tests.ps1` | `Add-UserPathEntry` y `Remove-UserPathEntry` |
| `VCRuntime.Tests.ps1` | Que version y que DLL de Visual C++ necesita un programa, siguiendo la cadena, y que nunca se pise una de la otra arquitectura (ni las de ARM que trae el redistribuible x64); y por que no arranca un programa (`Doctor-App`) |

Esta tabla la vigila una prueba: un archivo de pruebas que no aparezca aqui pone la
suite en rojo. Se quedo desfasada dos veces antes de que la hubiera.

Ningun archivo de pruebas pasa de 2000 lineas (lo vigila otra): con `-Paralelo` cada
uno va en su proceso y el mas largo marca lo que tarda la suite entera. Las de PHP y
Android llegaron a 5800 y 4500 lineas y se partieron por temas; lo que comparten
(cargar la libreria y llevar a la carpeta temporal lo que el kit guarda de quien
pasa las pruebas) esta en `tests\Php.Comun.ps1` y `tests\Android.Comun.ps1`, que no
son `*.Tests.ps1`, como `tests\Helpers.ps1`. Un archivo nuevo de PHP o de Android
crea su `$RaizTmp`, carga el suyo y nada mas.

Ninguna prueba toca el registro, el PATH real ni la red. Las del PATH sustituyen por
mocks sus dos unicas puertas al sistema, `Get-RawUserPath` y `Save-UserPath`.

Los ejecutables, bundles y MSI que necesitan `Installers` y `VCRuntime` se fabrican
en la propia prueba (`New-PeDePrueba` en `tests\Helpers.ps1`, `makecab.exe` y la API
de Windows Installer), en vez de leer los de System32: esos cambian de arquitectura
segun la maquina, y en el runner no hay ningun programa MFC.

Las descargas se prueban contra `Start-ServidorDePrueba`, un servidor HTTP minimo sobre
`TcpListener` (no necesita admin, al reves que `HttpListener`) que se porta mal a
proposito: corta a mitad, cierra sin avisar, ignora `Range`, cambia de ETag o pide
credenciales de proxy. Los zips con nombres que `Compress-Archive` no deja crear
(`..\fuera.txt`) salen de `New-ZipDePrueba`.

### Pruebas que se saltan

Las del router del servidor de PHP (`lib\php\servidor-router.php`, opcion 84) son PHP:
solo se prueban arrancando un `php -S` de verdad y pidiendole cosas por un socket. Usan
el `php.exe` de `CRIISDEVKIT_PRUEBAS_PHP` o, si no, el del PATH; sin ninguno, **se
saltan**, no fallan. `Run-Tests` lo dice al final ("y 8 saltadas") y por archivo, para
que no pasen por probadas. La de instalar con una copia de paquetes (82, `-Copia`)
necesita ademas el `composer.phar` junto a ese `php.exe`, como en los PHP del kit, y no
usa la red. Para correrlas con un PHP del kit:

```powershell
$env:CRIISDEVKIT_PRUEBAS_PHP = 'C:\...\Php\php-8.3\php.exe'
.\bin\kit\Run-Tests.bat -Name Php
```

En el CI no se salta ninguna: tiene su PHP (ver abajo) y corre con
`CRIISDEVKIT_SIN_SALTADAS=1`, con la que `Run-Tests` da **una saltada por fallo**. Hasta
la 2.12 alli salian "N pruebas OK" con estas 9 sin probar.

### En cada push: un Windows que nadie ha tocado

`.github\workflows\pruebas.yml` corre la suite en `windows-latest` en cada push y en
cada pull request. Lo que aporta no es ejecutar las pruebas -eso ya lo hace
`Run-Tests.bat`- sino **donde** las ejecuta.

La maquina de desarrollo tiene Node, Java, Python y npm instalados de antes. Una
prueba que dependiera sin querer de algo de ahi pasaria siempre en local y fallaria
en cuanto alguien clonara el repositorio; el runner es esa segunda maquina, y no hay
otra forma de tenerla.

De paso comprueba la premisa de la que cuelga todo lo anterior: **que Pester 3.x
venga de fabrica**. Si una imagen de Windows deja de traerlo, el job lo dice con un
aviso en vez de instalarlo sin mas y seguir como si nada, porque eso cambiaria el
argumento de *Por que Pester 3.4*, aqui arriba.

Y antes de las pruebas pasa todos los `.ps1` por el analizador de sintaxis. Las pruebas
cargan `lib\` entera, pero de `scripts\` solo leen el texto de unos cuantos: un error
de sintaxis en un comando poco visitado no lo notaba nadie hasta ejecutarlo.

Despues pone **un PHP del kit** para las pruebas que lo necesitan
(`.github\actions\php-del-kit`, que usan este flujo y el de publicar): lo instala la 80
(`Setup-PhpEnv`) desde una copia del kit fuera del repositorio, asi que la 80 queda
probada de verdad en un Windows limpio (descarga, SHA-256, `php.ini`, la CA, Composer).
El PHP queda junto a esa copia, no donde lo buscaria el kit que se prueba: el resto de
la suite sigue viendo un equipo sin PHP. Lo que la 80 pone en el PATH de usuario se
quita en el mismo paso, y las pruebas lo encuentran por `CRIISDEVKIT_PRUEBAS_PHP`. Las
pruebas siguen sin ir a la red; la instalacion si, como la de cualquiera.

Lo que el CI **no** da: una prueba que no comprueba nada pasa en verde tambien alli.
Eso solo lo caza romperla a proposito y ver que se pone en rojo.

### El caso que justifica todo esto

Casi cada prueba cubre un fallo que existio de verdad, y **ninguno se reproduce en la
maquina de quien desarrolla el kit**:

| Fallo | Solo aparece si... |
|---|---|
| Todas las terminales rotas al abrirse | tu usuario se llama `O'Brien` |
| El PATH del shell cortado por la mitad | tu carpeta se llama `Marks & Spencer` |
| La contrasena del proxy filtrada a medias | tu clave contiene un `@` |
| Rutas reescapadas en bucle (`%%%%`) | tu ruta contiene un `%` |

Probar el kit a mano en la propia maquina no encuentra nada de esto. Por eso las
pruebas usan una carpeta llamada `Marks & Spencer 100% ^O'Brien`.

## Publicar una version

```powershell
# 1. Subir $KitVersion en lib\Common.ps1 (y el README, que la prueba lo vigila)
# 2. Escribir las notas en docs\novedades\X.Y.Z.md (40 lineas como mucho)
git tag v2.10.0
git push origin v2.10.0
```

La etiqueta dispara `.github\workflows\publicar.yml`, que:

1. comprueba que la etiqueta **es** la version del kit: si no, `Update-Kit`
   rechazaria el zip por decir ser otra;
2. pasa la suite entera: una version publicada la instala `Update-Kit` sin que nadie
   la mire;
3. empaqueta con `git archive` (solo lo del repositorio, con los `.bat` en CRLF) en
   `CriisDevKitPs-X.Y.Z.zip`, y escribe su SHA-256 en `CriisDevKitPs-X.Y.Z.zip.sha256`;
4. crea la release **como borrador** con los dos archivos y, como notas, las de
   `docs\novedades\X.Y.Z.md`.

**Las releases se quedan en borrador** (desde el 09/12/2026, y las de antes se
pasaron a borrador ese dia). Un borrador solo lo ve el dueno del repositorio, con su
sesion iniciada, y `Update-Kit` (que busca en `releases/latest`) no lo encuentra: el
de cualquier copia del kit (en el menu de las que lo traen, la 37) dice que no hay
ninguna version publicada, y ninguna se actualiza sola. El zip y su SHA-256 siguen en el borrador, para bajarlos a
mano. Para darle una version a todos: en GitHub, la release > *Edit* > *Publish
release*. Una prueba de `KitUpdate.Tests.ps1` vigila que el flujo no publique ninguna.

Las notas son lo que `Update-Kit` ensena antes de preguntar si se actualiza, y solo
ensena 40 lineas: lo primero, lo que cambia para quien ya lo usa (en la 2.10.0, los
numeros del menu). Una prueba exige que la version del kit tenga las suyas y que
quepan. Sin ellas, GitHub pondria solo un enlace a los cambios.

El nombre del zip es un contrato entre el flujo y `Update-Kit`, y hay una prueba
(`KitUpdate.Tests.ps1`) que lee los dos lados.

## Anadir una opcion al menu

Una fila en `Get-Opciones` (`lib\menu\Opciones.ps1`), y nada mas: numero, grupo,
seccion, texto, el `.bat`, palabras para buscarla y, al final, sus argumentos.
Ninguno; unos fijos (`@('-Fix')`); o un bloque que pregunta lo que haga falta y
devuelve los argumentos:

```powershell
$ops += Nueva 84 'PHP' 'El proyecto' 'Servidor web de desarrollo (php -S)' 'Start-PhpServer.bat' 'servidor web localhost' {
    Write-Ayuda "La carpeta del proyecto PHP. Si tiene 'public', sirve esa (Laravel/Symfony)."
    Read-CarpetaPhp
    $p = Read-Numero -Prompt 'Puerto [8000]'
    if ($p) { '-Puerto', $p }
}
```

Para preguntar, los de `lib\menu\Preguntas.ps1` (y los de Android, en
`lib\menu\Android.ps1`): `Read-Ruta` (quita las comillas de una ruta copiada del
Explorador), `Read-SiNo` (NO por defecto), `Read-Numero`, `Read-CarpetaPhp` y
`Read-ProyectoAndroid` (la carpeta de la ultima vez por defecto),
`Select-RuntimeInstalado`, y `Write-Ayuda` para explicar antes. Con `-Obligatoria`, dejar vacia una pregunta no ejecuta nada;
`Stop-Pregunta 'por que'` hace lo mismo desde cualquier punto. `Invoke-Opcion` no
sabe de ninguna opcion: solo pregunta lo que dice la fila y llama al `.bat`.

Una opcion que hace **varias cosas** las ensena numeradas con `Read-Accion`: una
`New-Accion` por cada una, con su texto, las letras con que se elegia antes (siguen
valiendo y salen en gris: los mensajes del kit dicen "la 99 y d") y lo que pregunta.
La primera es la de Intro. Lo que se escribe detras del numero o de la letra le llega
como `$Resto` (`q phalcon`), y una con `-Libre` recibe ademas lo que no es ninguna (el
nombre de una variable en la 97). Nada de letras nuevas a mano en una pregunta: cada
opcion las tenia a su manera.

```powershell
Read-Accion @(
    New-Accion 'Ver las que puso el kit'
    New-Accion 'Quitar una' -Letras 'q', 'quitar' -Hacer { param($Resto) '-Nombre', (& $extension $Resto), '-Quitar' }
)
```

**Los numeros de un grupo se acaban** (PHP usa del 80 al 99) y no se reutilizan
(`Get-OpcionesRetiradas`). Lo nuevo entra como una accion de la opcion de su tema, como
el estado del sistema en la 99; solo un tema que no tenga sitio en ninguna llevaria un
numero nuevo, y seria la 100.

Si el comando trabaja con un telefono **ya abierto** (el registro, una captura...), la
fila lleva `-Telefono`: sin ninguno, el menu ofrece abrir el emulador antes de
preguntar nada, en vez de dejar que el comando falle. Una prueba exige que lo lleve
toda opcion cuyo comando busca el telefono (`Resolve-AndroidDeviceSerie`).

`Menu.Tests.ps1` ejecuta cada opcion con respuestas de ejemplo y un `.bat` de
mentira, y comprueba con que argumentos se llama, cuantas preguntas hace y cuando no
ejecuta nada. Una opcion nueva tiene que salir alli en algun caso.

La ayuda de una opcion (`?84` en el menu) es la del comando que lanza: su bloque
`.SYNOPSIS` / `.DESCRIPTION` / `.PARAMETER`, la misma que da `Get-Help`. Para que
PowerShell la reconozca, el comando **empieza por ese bloque** y el `#Requires -Version
5.1` va **detras**: delante, `Get-Help` no veia la de ningun comando. Y ninguna linea del
bloque puede empezar por punto y letra (`.php`, `._pth`): la toma por una palabra
clave que no existe y descarta el bloque entero. Una prueba de `Documentacion.Tests.ps1`
lo vigila en todos.

## Anadir un runtime nuevo

El patron esta pensado para crecer (Java, Go, .NET, Git portable...):

1. Crear `scripts\setup\Setup-<Runtime>Env.ps1` y `scripts\start\Start-<Runtime>Env.ps1`
   (su consola): el catalogo pide los dos, y una prueba lo vigila.
2. Empezar cada uno con `. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lib\Common.ps1")`
   y su cabecera con `Write-KitTitulo`, en espanol como las demas ("Gradle, sin admin",
   "Consola de Gradle"): una prueba vigila que no vuelva el ingles.
3. Anadirlo al catalogo (`Get-RuntimeCatalog`, con su `Carpeta`, su `Patron` y el
   nombre de su `Shell`) y sacar de ahi sus rutas: `Get-RuntimeRoot`,
   `Get-RuntimeInstallPath` y `Get-RuntimeShellPath`. Las demas carpetas del kit
   (Apps, VCRuntime, Php, MariaDB, Android) salen de `Get-KitCarpeta`. Ninguna se
   escribe a mano (`Join-Path $WorkspaceRoot 'Java\...'`): una prueba de
   `Catalog.Tests.ps1` lo vigila. Usar `Invoke-Download` para bajar,
   `Test-ZipIntegrity` antes de extraer y `Add-UserPathEntry` para el PATH.
4. Copiar un `.bat` de `bin\setup\` y otro de `bin\start\` y cambiarles el nombre del
   `.ps1`. Todos tienen el mismo codigo y ninguno escribe su cabecera, que ya la
   escribe el script (lo vigila `Documentacion.Tests.ps1`).
5. Anadir una comprobacion en la parte de `lib\doctor\` que le toque (`Runtimes.ps1`
   para un runtime), llamarla desde el cuerpo de `Doctor-Env.ps1`, y el archivo a la
   lista `$expected` de `Test-KitIntegrity` (en `lib\doctor\Entorno.ps1`).

### Doctor: las comprobaciones en `lib\Doctor.ps1` y `lib\doctor\`

`Doctor-Env.ps1` es solo los parametros y el orden en que se comprueba; las casi tres
mil lineas de comprobaciones estan en `lib\doctor\`, un archivo por tema (`Base`: el
estado, `-Fix` y como se escribe cada comprobacion; `Sondas`, `Red`, `Runtimes`,
`AndroidPhp`, `Editor`, `Instalado`, `Entorno` e `Informe`), y `lib\Doctor.ps1` solo
los carga, como `lib\Php.ps1` y `lib\Android.ps1`. Una parte nueva va en su lista (lo
vigila una prueba). **No lo carga `Common.ps1`**: solo Doctor y sus pruebas, para que
el resto de comandos no paguen lo que no usan.

Antes estaba todo en el script, que al terminar sale con `exit`. Para probar una
funcion habia que sacarla con el analizador de sintaxis (`Get-TextoDeFunciones`); ahora
basta con cargar el archivo. Asi se prueban las comprobaciones de red en paralelo y
la lectura de versiones sin ejecutar `ng`, que bajaron Doctor de 13-17 s a 3-4 s.

### Las librerias partidas: un cargador y una carpeta

`lib\Doctor.ps1`, `lib\Php.ps1`, `lib\Android.ps1`, `lib\Catalog.ps1` y `lib\Menu.ps1`
solo cargan sus partes, una por tema, de la carpeta con su nombre **en minusculas**
(`lib\doctor\`, `lib\php\`, `lib\android\`, `lib\catalog\`, `lib\menu\`): es donde las
busca `tools\Build-PaqueteAndroid.ps1` para meter en el paquete solo las funciones que
usa. `Base.ps1`, si la hay, va la primera (lo que las demas leen al cargarse). Una
parte nueva va en la lista de su cargador, y una prueba por libreria vigila que la
lista y la carpeta coincidan. `lib\Catalog.ps1` es el unico de los cinco que carga
`Common.ps1`.

En lo de PHP, todo JSON (el `composer.json` y el `composer.lock` de un proyecto, su
`config.json`, el `auth.json` de Composer y lo que sacan las herramientas) se lee con
`ConvertFrom-PhpJson` (`lib\php\Json.ps1`), nunca con `ConvertFrom-Json`: el de
PowerShell 5.1 no lee una clave vacia (`"psr-4": {"": "src/"}`) ni dos que solo cambian
en mayusculas, y con eso el kit no veia nada del proyecto. Lo vigila una prueba.

### El menu: el bucle en `Menu.ps1`, lo demas en `lib\menu\`

`scripts\kit\Menu.ps1` es solo el bucle: pintar la pantalla, leer lo que se escribe y
hacerlo. Lo demas esta en `lib\menu\` (lo carga `lib\Menu.ps1`): lo instalado
(`Estado`), los grupos y la tabla de opciones (`Opciones`), las pantallas
(`Pantallas`), la ayuda de una opcion (`Ayuda`), lo que se escribe y la busqueda
(`Elegir`), las preguntas (`Preguntas` y `Android`) y ejecutar una opcion
(`Ejecutar`). Como con Doctor, las pruebas cargan `lib\Menu.ps1` y prueban las
funciones de verdad; una funcion nueva va en su parte, nunca en el script (lo vigila
una prueba). Las pruebas que miran como esta escrito algo del menu leen
`Get-TextoDelMenu` (`tests\Helpers.ps1`), el bucle y todas sus partes, y no un archivo
concreto.

### Convencion: las funciones no llaman a `exit`

Una funcion que falla **explica el motivo y devuelve `$null`**; quien la llama
decide si eso es fatal. Los `exit` viven solo en el cuerpo del script:

```powershell
$version = Resolve-MiRuntimeVersion -Requested $Pedida
if (-not $version) { exit 1 }
```

Es la misma convencion que ya siguen `Invoke-Download` (`$true`/`$false`) e
`Invoke-JsonApi` (`$null`) en `Common.ps1`, y existe por dos motivos: una funcion
que llama a `exit` **no se puede probar** (se lleva por delante el proceso de
pruebas) y **no se puede reutilizar** desde un script que instale varios runtimes
seguidos, porque el primer fallo aborta todo lo demas.

No hay que reescribir proxy, TLS, reintentos ni manejo de PATH: ya vienen de `Common.ps1`.

### Los shells se generan con las rutas escapadas

Un `.bat` tiene dos contextos y cada uno escapa distinto, asi que hay dos funciones:

| Donde | Que protege | Ejemplo generado |
|---|---|---|
| `set "VAR=..."` | las comillas cubren `&`, `\|`, `^`, `<`, `>`; queda el `%` | `set "PATH=C:\Marks & Spencer 100%%\bin;%PATH%"` |
| `echo ...` | no admite comillas: hay que escapar a mano | `echo Ruta: C:\Marks ^& Spencer 100%%` |

Con `set PATH=` **sin** comillas, un `&` en la ruta partia la linea en dos comandos
y el shell quedaba con el PATH a medias. Nombres asi son de lo mas normal en una
carpeta corporativa.

`Use-Env` vuelve a **leer** estos shells para saber que rutas antepone cada uno, asi
que su expresion regular acepta las comillas como opcionales: los shells generados
por una version anterior del kit siguen en disco y tienen que seguir entendiendose.

### Lo que ofrece `lib\Common.ps1`

| Funcion | Para que |
|---|---|
| `Write-Log` | Log con timestamp y color |
| `Read-KitSiNo` | Pregunta si o no (`s`, `si`, `y`, `yes`; lo demas es no). Sin nadie delante, no, en vez de fallar |
| `Read-KitTexto` | Pregunta un texto (`-Secreto`: sin que se vea). Sin nadie delante, vacio. Las preguntas de un comando van por estas dos; las del menu, por `lib\menu\Preguntas.ps1` |
| `Get-KitCopiaLibre` | Donde guardar una copia de antes de cambiar algo sin pisar otra del mismo segundo (`-002`, `-003`...) |
| `Invoke-Download` | Descarga con proxy, TLS, reintentos, reanudacion, progreso, SHA-256, cache y diagnostico |
| `Expand-ZipArchive` | Saca un zip (unas 3 veces mas rapido que `Expand-Archive`), sin dejar media instalacion si falla |
| `Invoke-JsonApi` | GET de una API JSON con el mismo tratamiento de proxy |
| `Invoke-ParallelProbes` | Varias peticiones de red a la vez (Doctor; la 82, si los paquetes de una copia estan en Packagist): el total es el de la mas lenta |
| `Get-Sha256FromShasums` | Lee un `SHASUMS256.txt` remoto |
| `Get-FileSha256` | SHA-256 de un archivo local |
| `Test-ZipIntegrity` | Detecta zips truncados antes de extraer |
| `Test-SemverRange` | Comprueba una version contra un rango npm (`^`, `~`, `>=`, `\|\|`) |
| `Add-UserPathEntry` | Anade al PATH (al principio por defecto), sin duplicar |
| `Remove-UserPathEntry` | Quita entradas exactas o todo lo que cuelgue de una carpeta |
| `Show-PathConflicts` | Avisa si ya hay otras versiones del runtime en el PATH |
| `Resolve-DownloadProxy` | Devuelve el proxy a usar para una URL |
| `Split-ProxyCredential` | Separa la URL del proxy en direccion limpia y credenciales |
| `Add-ProxyToRequest` | Rellena proxy y credenciales en los parametros de una peticion |
| `Resolve-SourceUrl` | Reescribe una URL segun las reglas de espejo de `sources.json` |
| `Resolve-KitUrl` | La URL por la que se sale de verdad (oficial o espejo) |
| `Get-HashFromChecksumText` | Saca el hash de un archivo de checksum suelto |
| `Get-RuntimeCatalog` | Que runtimes hay, con que script se instala cada uno |
| `Read-DevEnvManifest` | Valida un `devenv.json` y devuelve el plan de instalacion |
| `Format-ProxyForDisplay` | Oculta la clave de una URL de proxy antes de mostrarla |
| `Protect-ProxySecrets` | Igual, pero en cualquier punto de un texto (errores de .NET) |
| `Test-ProxyUsable` | Valida la URL del proxy y explica el `%5C` de las cuentas de dominio |
| `Start-KitLog` | Abre el registro en archivo de la ejecucion |
| `Get-UnsupportedSemverComparators` | Terminos de un rango que `Test-SemverRange` no sabe leer |
| `ConvertTo-PsLiteral` | Escapa un valor para codigo PowerShell generado (comillas simples) |
| `ConvertTo-CmdLiteral` | Escapa un valor para `set "VAR=..."` de un `.bat` |
| `ConvertFrom-CmdLiteral` | Lo deshace, al volver a leer un shell generado |
| `ConvertTo-CmdEchoText` | Escapa un valor para una linea `echo` de un `.bat` |
| `Invoke-NativeCommand` | Ejecuta un `.exe` sin que su stderr aborte el script |
| `Restore-EnvVar` | Devuelve una variable de entorno a su valor previo |
| `Get-WebText` | GET que devuelve texto (listados HTML), con proxy |

`Invoke-NativeCommand` es obligatorio para llamar a `python`, `pip`, `npm`, `ng`, `7z`
o `innounp`. En PowerShell 5.1 todo lo que un `.exe` escribe en stderr se convierte en
un `ErrorRecord`, y con `$ErrorActionPreference = "Stop"` eso aborta el script aunque
el comando fuera solo una comprobacion. Ni `2>$null` ni `*> $null` lo impiden.

### npm y la configuracion del usuario

`Setup-AngularEnv` **no** ejecuta `npm config set`: eso escribiria en
`%USERPROFILE%\.npmrc` de forma permanente y dejaria el npm que el usuario ya tuviera
apuntando su cache dentro de este kit. En su lugar se usan `NPM_CONFIG_PREFIX` y
`NPM_CONFIG_CACHE`, solo para el proceso y en el shell generado.

`Test-SemverRange` cubre lo que usan los campos `engines` en la practica: `^`, `~`,
`>=`, `<=`, `>`, `<`, `=`, alternativas con `||`, conjunciones separadas por espacio,
comodines (`14.x`, `20.19.*`) y versiones parciales (`20` equivale a `20.x.x`).

No es semver completo: **los rangos con guion (`1.2 - 1.5`) siguen sin soportarse**.
La diferencia es que ahora se avisa en vez de descartarlos en silencio:
`Get-UnsupportedSemverComparators` senala los terminos que no se entienden y
`Setup-AngularEnv` los reporta una vez, antes de elegir la version de Node.

Los comodines si se anadieron, porque `"node": "14.x"` es de lo mas comun en un campo
`engines` y antes se interpretaba como **exactamente 14.0.0**: cualquier Node 14.21
quedaba descartado y nadie se enteraba.

## Anadir un ajuste de prueba del telefono (opcion 68)

Los ajustes de `Start-AndroidSettings` (tema, letra, red, animaciones, idioma) son
una tabla, `$AndroidAjustes` en `lib\android\Ajustes.ps1`. Un ajuste nuevo es:

1. Una fila en la tabla: su `Clase` (como se habla con Android: `setting`, `uimode`,
   `avion` o `locale`), sus `Valores` o su `Escala`, como se ensena (`Textos`,
   `Mixto`), la `Ayuda` del error y los numeros que ofrece el menu (`Menu`).
2. Su parametro en `Start-AndroidSettings.ps1`, con el mismo nombre que el `Param`
   de la fila (y su `.PARAMETER`).

Entender lo que se pide, apuntar el valor de antes en el telefono, ensenarlo,
deshacerlo con `-Restaurar` y el menu salen de la fila. Una `Clase` nueva si pide
tocar `Read-AndroidAjuste` y `Write-AndroidAjuste`.

Lo que **no** se cambia es el `Id` de una fila que ya existe: es la clave que queda
apuntada en los telefonos, y cambiarlo dejaria sin deshacer lo ya cambiado. Lo vigila
una prueba (`Android.Tests.ps1`, "la tabla de ajustes"), igual que la que comprueba
que cada fila tiene su parametro y la que anade una fila de mentira y la recorre entera.
