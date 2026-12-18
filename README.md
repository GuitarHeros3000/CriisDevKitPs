# Dev Environment (Sin Permisos de Administrador)

[![Pruebas](https://github.com/GuitarHeros3000/CriisDevKitPs/actions/workflows/pruebas.yml/badge.svg)](https://github.com/GuitarHeros3000/CriisDevKitPs/actions/workflows/pruebas.yml)

Configura entornos de desarrollo en laptops corporativas sin permisos de administrador.

## Documentacion

Esta pagina es la puerta de entrada: que es el kit, donde deja las cosas y como
empezar. Lo demas esta separado por temas, porque en un solo archivo de 90 KB ya no
lo encontraba nadie -y se desfasaba sin que se notara.

| | |
|---|---|
| [Los runtimes, uno a uno](docs/runtimes.md) | Angular, Python, Java, Git, Maven, Gradle, .NET y VS Code: como se instala cada uno, que version elige y con que se abre |
| [Mantener el entorno](docs/mantenimiento.md) | `Doctor`, `Verify-Env`, `Update-Env`, desinstalar, el registro, y que version responde cuando hay varias |
| [Redes corporativas](docs/red-corporativa.md) | Proxy, NTLM, la CA que intercepta TLS, el espejo interno y las firmas Authenticode |
| [Llevarse el entorno](docs/portabilidad.md) | El bundle para una maquina sin internet, y reproducir un entorno con `devenv.json` |
| [Install-NoAdmin](docs/install-noadmin.md) | Instalar software de terceros en modo portable |
| [Android](docs/android.md) | Compilar una app y abrirla en un telefono virtual ligero, de una vez: sin admin, sin Android Studio y sin avisos del firewall |
| [PHP y Composer](docs/php.md) | PHP portable y Composer sin admin, con su shell y la CA de la empresa en php.ini para que el HTTPS y Composer funcionen en la red del trabajo |
| [Runtime de Visual C++](docs/vcruntime.md) | Las DLL que pide un programa ajeno (2012, 2013 o 2015-2022), junto a el y sin admin; y por que no arranca un programa |
| [Trabajar en el kit](docs/desarrollo.md) | Las pruebas, el CI y como anadir un runtime nuevo |
| [Pendientes y decisiones](docs/pendientes.md) | Lo que falta comprobar en otra maquina, y lo que se decidio NO hacer |

## Por donde entrar: `Menu.bat`

El kit tiene 71 comandos y nadie se los sabe de memoria. `Menu.bat` los reune por
grupos, en una pantalla que ademas responde la pregunta con la que uno llega: **que hay
instalado** (los runtimes, y tambien PHP, Android y MariaDB, con un "en marcha" si
MariaDB lo esta: sigue aunque cierres la consola). Si no cabe en una linea, sigue en las
de debajo. Debajo, en cuanto los hay, el **ultimo proyecto** de Android y el de PHP:
lo que propondra Intro en sus opciones, para no compilar el que no era.

```
  ============================================================
   CriisDevKit v2.12.0   -   entornos de desarrollo sin admin
  ============================================================

   Instalado: python 3.12

     0  Empezar en un equipo nuevo

     i  Instalar  Python, Java, Node y 6 mas                1-9
     u  Usar      un shell, activarlo en toda terminal    20-24
     m  Mantener  diagnostico, actualizar, desinstalar    30-38
     e  Entorno   devenv.json, llevarlo a otra maquina    40-45
     o  Otros     software sin admin, Visual C++...       50-54
     a  Android   la app, el telefono, firmar una APK     60-77
     p  PHP       el proyecto, pruebas, estilo, MariaDB   80-99

     t  Todas las opciones     ?  Ayuda     q  Salir
```

Una letra abre su grupo, y dentro Intro vuelve. **Un numero va directo a su opcion
desde cualquier pantalla**: quien ya sabe que el registro de Android es la 63 no tiene
que pasar por el grupo. Los numeros van seguidos dentro de cada grupo (Android del 60 al
77, PHP del 80 al 99) y en el orden en que se usan.

**Una opcion que hace varias cosas las ensena numeradas** (la 99: levantarlos, ver su
estado, la lista, agregar uno...). Intro es la 1, la de siempre, y despues pregunta lo
que falte, de una en una. Las letras de antes siguen valiendo y salen en gris al lado
(`e` en la 99, `d` en la 83); lo que se escribe detras no se vuelve a preguntar
(`q phalcon` en la 95, `4 phalcon`).

La `r` **repite la ultima opcion con las mismas respuestas**: compilar, mirar el
registro, volver a compilar... sin contestar otra vez. Las pantallas la ofrecen en cuanto
hay algo que repetir.

**`?77` dice que hace una opcion sin ejecutarla** (tambien `? 77` o `77?`): la ayuda de
su comando, como se escribe en una consola y lo que admite. Despues, escribir su numero
la ejecuta. La `?` sola recuerda todo lo que se puede escribir. Es la misma ayuda que
da `Get-Help` por consola (`Get-Help .\scripts\start\Start-AndroidApp.ps1 -Full`).

Y si no sabes donde esta algo, **escribe lo que buscas**: `log`, `apk`, `proxy`,
`xdebug`, `firmar apk`... Sin tildes ni mayusculas, y vale el principio de una palabra
(`depur`). Se busca en el texto de cada opcion, en su comando (`Start-AndroidLog`) y en
otras palabras con las que se la conoce (`logcat`, `phpstan`, `bugreport`). Salen con su
grupo, y si encuentra una sola, Intro la abre:

```
  ============================================================
   CriisDevKit v2.12.0   >   buscar 'log'
  ============================================================

    63  Ver el registro de la app                     Android
    92  Ver el registro del proyecto (log)            PHP

     Intro  volver          q  salir
```

La `t` las ensena todas:

```
  ============================================================
   CriisDevKit v2.12.0   -   todas las opciones
  ============================================================

     0  Empezar en un equipo nuevo

   INSTALAR   (i)
     1  Python     [3.12]          6  Maven
     2  Java                       7  Gradle
     3  Node                       8  .NET SDK
     4  Angular                    9  VS Code
     5  Git

   USAR   (u)
    20  Abrir un shell
    21  Activar en toda terminal
    22  Desactivar todo (Use-Env)
    23  Dar los JDK a VS Code
    24  CA de la empresa en Java

   MANTENER   (m)
    30  Diagnostico
    31  Diagnostico y reparar
    32  Informe para un ticket
    33  Probar la red de la empresa
    34  Verificar lo instalado
    35  Ver actualizaciones
    36  Aplicar actualizaciones
    38  Desinstalar

   ENTORNO   (e)
    40  Reproducir un devenv.json
    41  Guardar devenv.json
    42  Fijar versiones (lock)
    43  Llevar a otra maquina
    44  Traer de otra maquina
    45  Dejar listo un proyecto

   OTROS   (o)
    50  Instalar software sin admin
    51  Runtime de Visual C++
    52  Por que no arranca un programa
    53  Pruebas del kit
    54  Que bloquea un archivo o un puerto

   ANDROID   (a)
    60  Compilar y probar una app
    61  Depurar la app en VS Code
    62  Ejecutar las pruebas de la app
    63  Ver el registro de la app
    64  Informe de la app para un ticket
    65  Abrir el telefono
    66  Captura o video de la pantalla
    67  Abrir un enlace en la app (deep link)
    68  Ajustes del telefono para probar
    69  Quitar la app o borrar sus datos
    70  Traer un archivo del telefono (o shell)
    71  Gestionar los telefonos virtuales
    72  Inspeccionar una APK (sin instalar)
    73  Firmar una APK
    74  Limpiar la cache de Gradle
    75  Conectar un movil por Wi-Fi
    76  Permisos de la app (dar, quitar)
    77  Medir la app (arranque, memoria)

   PHP   (p)
    80  Instalar PHP y Composer
    81  Abrir PHP (shell)
    82  Preparar un proyecto (composer)
    83  Revisar el proyecto (extensiones, seguridad)
    84  Servidor web de desarrollo (php -S)
    85  Depurar con Xdebug en VS Code
    86  Consola del framework (artisan, bin/console)
    87  Scripts de Composer (composer run)
    88  Ejecutar las pruebas (PHPUnit/Pest)
    89  Revisar sin ejecutar (lint + validate)
    90  Analisis estatico (PHPStan)
    91  Estilo de codigo (revisar o arreglar)
    92  Ver el registro del proyecto (log)
    93  Instalar MariaDB (sin admin)
    94  MariaDB: arrancar, parar, crear una base
    95  Extensiones (Phalcon, pdo_pgsql...)
    96  Version de PHP de un proyecto (fijarla)
    97  Variables de entorno de un proyecto
    98  Credenciales de Composer (repos privados)
    99  Varios servicios a la vez (un sistema)

     Intro  volver          q  salir
```

**No reimplementa nada.** Cada opcion llama al mismo `.bat` que usarias a mano, asi
que hereda su salida, sus confirmaciones y sus codigos de error. Y la lista de
runtimes sale del **catalogo**: uno nuevo aparece en el menu por el hecho de estar
ahi. Los `.bat` sueltos siguen funcionando igual; el menu es un atajo, no una capa.

Al acabar cada opcion, una linea dice como termino (**bien**, **con error** y su
codigo, o **cortado con Ctrl+C**) y una sola pausa deja leerlo antes de volver.

Las de Android que trabajan con un telefono ya abierto (el registro, una captura, los
ajustes...), si no hay ninguno, preguntan **"Lo abro ahora? [S/n]"**: con Intro abren
el emulador y siguen.

**Ctrl+C para el comando, no el menu**: el registro de la app, el servidor de PHP, la
consola del framework... Windows pregunta una vez "Desea terminar el trabajo por
lotes" (es el `.bat` del comando, igual que lanzado a mano) y se vuelve al menu.

Es de consola a proposito, aunque una ventana seria posible sin instalar nada
(WinForms viene con Windows). La salida del kit lleva color, progreso y el informe
del `Doctor`: una GUI tendria que capturarla y repintarla, y **eso es la mayor parte
del trabajo, no la ventana**.

## Estructura del kit

```
CriisDevKitPs/
├── Empezar.bat               Empieza por aqui en un equipo nuevo
├── Menu.bat                  Todo lo que sabe hacer el kit
├── bin/                      Los 71 comandos, agrupados igual que scripts/
│   ├── setup/                Setup-*.bat   instalar un runtime (y el SDK de Android)
│   ├── start/                Start-*.bat   abrir su shell (y el emulador, y una app de Android)
│   ├── env/                  Export, Import, Restore, Setup-Project, Uninstall,
│   │                         Update, Use-Env, Use-CorpCert, Use-VSCodeJava, Verify-Env
│   └── kit/                  Doctor-Env, Doctor-App, Install-NoAdmin,
│                             Install-VCRuntime, Run-Tests, Update-Kit
├── lib/                     La libreria, un archivo por responsabilidad
│   ├── Common.ps1           Rutas base y carga de los demas (es el unico que
│   │                        cargan los scripts; los otros salen de aqui)
│   ├── Log.ps1              Registro, informes y lo que se guarda en %LOCALAPPDATA%
│   ├── Arch.ps1             x64 o arm64, y como lo llama cada fuente
│   ├── Proxy.ps1            Proxy corporativo y espejo interno
│   ├── Download.ps1         Descargas, checksums, firmas, reintentos
│   ├── Semver.ps1           Rangos de version de npm
│   ├── Shells.ps1           Los .bat que genera el kit
│   ├── Tools.ps1            7z, innoextract, Node
│   ├── Installers.ps1       Leer .exe, bundles Burn y MSI sin ejecutarlos
│   ├── VCRuntime.ps1        Runtimes de Visual C++ para programas ajenos
│   ├── Runtimes.ps1         Git, Maven, Gradle, .NET, VS Code
│   ├── CorpNet.ps1          La CA de la empresa y el proxy por herramienta
│   ├── VSCode.ps1           Ajustes, extensiones y los JDK que conoce
│   ├── Catalog.ps1          Catalogo: carga las partes de catalog/
│   ├── catalog/             Los runtimes y sus rutas, el bundle, devenv.json y su
│   │                        lock, Python, versiones, la red: un archivo por tema
│   ├── UserPath.ps1         PATH de usuario y politica de ejecucion
│   ├── Doctor.ps1           Doctor: carga las partes de doctor/ (solo lo carga Doctor)
│   ├── doctor/              Las comprobaciones: la red, los runtimes, Android y PHP,
│   │                        VS Code, lo instalado, el PATH, el informe: una por tema
│   ├── Project.ps1          Que pide un proyecto (solo lo carga Setup-Project)
│   ├── KitUpdate.ps1        Actualizar el kit (solo lo carga Update-Kit)
│   ├── Android.ps1          Android: carga las partes de android/ (lo cargan
│   │                        los comandos de Android y Doctor)
│   ├── android/             El SDK sin sdkmanager, el emulador, compilar, el
│   │                        telefono, ajustes, informe, depurar: un archivo por tema
│   ├── Php.ps1              PHP: carga las partes de php/ (lo cargan los
│   │                        comandos de PHP y Doctor)
│   ├── php/                 Instalar PHP y Composer, el proyecto, pruebas,
│   │                        Xdebug, analisis, estilo...: un archivo por tema; y
│   │                        el router del servidor (servidor-router.php)
│   ├── Menu.ps1             El menu: carga las partes de menu/ (solo lo carga Menu)
│   └── menu/                Las opciones, las pantallas, las preguntas, ejecutar:
│                            un archivo por tema
├── sources.json.ejemplo         Espejo interno (opcional)
├── devenv.json.ejemplo          Manifiesto de entorno (para tus proyectos)
├── scripts/                  La implementacion, agrupada por lo que hace
│   ├── setup/                Setup-*.ps1   instalar un runtime
│   ├── start/                Start-*.ps1   abrir su shell
│   ├── env/                  Export, Import, Restore, Setup-Project, Uninstall,
│   │                         Update, Use-Env, Use-CorpCert, Use-VSCodeJava, Verify-Env
│   └── kit/                  Empezar, Menu, Doctor-Env, Doctor-App,
│                             Install-NoAdmin, Install-VCRuntime, Run-Tests,
│                             Update-Kit
├── docs/                     La documentacion por temas (ver el indice arriba)
├── tools/                    Para quien mantiene el kit: el paquete de Android para repartir
└── tests/                       Suite de Pester
```

### Que instala cada uno, y que esquiva

| Runtime | Como se distribuye | Necesitaba admin? |
|---|---|---|
| Node, Python, Java | zip oficial | no |
| Angular | npm sobre su propia Node | no |
| **Git** | **PortableGit** (7z autoextraible) | **si: su instalador lo exige** |
| Maven, Gradle | zip oficial | no |
| .NET SDK | `dotnet-install.ps1` de Microsoft | no, es per-user de fabrica |
| **VS Code** | **zip en modo portable** | **si: su instalador lo exige** |

Los dos en negrita son los que de verdad esquivan algo. El resto ya tenian un
camino limpio; lo que aporta el kit ahi es colocarlos, resolverles las versiones,
el PATH, los checksums y el proxy.

### x64 y arm64

Los portatiles corporativos ya llegan con Windows on ARM, asi que el kit detecta la
arquitectura y **descarga el binario nativo**. No hay nada que configurar.

| Runtime | arm64 |
|---|---|
| Java, Node, Angular, Python, .NET, VS Code | nativo |
| Maven, Gradle | Java puro: el mismo zip vale para las dos |
| **Git** | **no hay build arm64; se usa el x64 emulado** |

Git for Windows no publica un PortableGit para arm64. En una maquina ARM se coge el
x64 y Windows lo emula: funciona, y para Git -procesos cortos- no se nota. `Doctor`
lo dice en vez de callarlo, porque quien mida rendimiento tiene derecho a saber cual
de sus runtimes no es nativo.

La arquitectura se detecta con `OSArchitecture` y **no** con `PROCESSOR_ARCHITECTURE`.
Esa variable la lee el PROCESO, y en Windows on ARM un PowerShell x64 emulado responde
`AMD64`: preguntando asi, el kit se bajaria binarios x64 en una maquina ARM y nadie
sabria por que va lento.

```powershell
$env:CRIISDEVKIT_ARCH = 'arm64'    # forzarla
```

Sirve para dos cosas: probar las descargas de una arquitectura sin tener esa maquina
delante, y bajarse los x64 a proposito en una ARM si algo fallara. `Doctor` avisa
cuando esta forzada, para que nadie diagnostique a ciegas.

**Cada fuente llama a las arquitecturas como le da la gana**, y equivocarse da un 404
que no explica nada. Los nombres estan en un solo sitio (`lib\Arch.ps1`) y
comprobados contra las APIs reales; los raros son `Adoptium: aarch64` (no `arm64`)
y `python-build-standalone: x86_64` y `aarch64`.

Los `.bat` de la raiz son la interfaz publica: siempre se ejecutan desde ahi.
La logica vive en `scripts\`, y lo compartido en `lib\Common.ps1`.

## Donde se instala todo

El kit nunca instala dentro de si mismo. Crea carpetas **hermanas**:

```
Proyectos Individuales/
├── CriisDevKitPs/       (este kit)
├── Angular/
│   ├── node-v20.19.0-win-x64/
│   ├── angular-v18/
│   ├── angular-v19/
│   └── angular-v20/
├── Python/
│   ├── python-3.11/
│   └── python-3.12/
├── Java/
│   ├── jdk-17/
│   └── jdk-21/
├── Node/                    (Node suelto, independiente del de Angular)
│   └── node-22/
├── Git/
│   └── git-2.55/
├── Maven/
│   └── maven-3.9/
├── Gradle/
│   └── gradle-9.7/
├── Dotnet/
│   └── dotnet-10.0/
├── VSCode/
│   └── vscode-1.135/
│       └── data/            (tus ajustes y extensiones: esto lo hace portable)
├── Android/
│   ├── sdk/                 (platform-tools, build-tools, plataformas, emulador)
│   └── android-shell.bat
│                            (los telefonos virtuales van en %LOCALAPPDATA%)
├── Apps/                    (software instalado en modo portable)
│   ├── tools/               (7z e innoextract, si el kit los necesito)
│   └── <nombre-app>/
└── VCRuntime/               (DLL de Visual C++ para dejar junto a un programa)
    ├── vc-2012/
    │   ├── x86/
    │   └── x64/
    ├── vc-2013/
    └── vc-2015-2022/
```

Una carpeta por **linea**, no por version: `python-3.12`, `jdk-21`, `node-22`,
`git-2.55`. Asi `-Force` actualiza el parche DENTRO en vez de dejar una carpeta nueva
por cada version publicada.

## Ver el plan antes de descargar: `-WhatIf`

Todos los `Setup-*Env` aceptan `-WhatIf`. Resuelven la version por red (solo lectura) y
te dicen exactamente que pasaria, **sin tocar nada**:

```powershell
.\bin\setup\Setup-JavaEnv.bat -JavaVersion 21 -WhatIf
```
```
Se va a instalar:

  [release]  jdk-21.0.12+8
  [descarga] 195.6 MB  (SHA-256 verificado)
  [carpeta]  ...\Java\jdk-21
  [PATH]     ...\Java\jdk-21\bin
  [shell]    java21-shell.bat
  [JAVA_HOME] no se tocaria (usa -SetJavaHome si lo quieres)

-WhatIf: no se ha tocado nada.
```

Sirve sobre todo para tres cosas: ver **cuanto** vas a descargar antes de hacerlo por
un proxy lento, ver **que version exacta** se ha resuelto (el patch de Python o la
Node que pide ese Angular), y confirmar que `-Force` no va a borrar algo que querias.

## Por donde empezar

El flujo depende de si en esa maquina ya hay algo instalado con permisos de
administrador. `Doctor` te lo dice, asi que el orden es siempre el mismo:

```
1. .\bin\kit\Doctor-Env.bat                          Ver como esta la maquina
2. .\bin\setup\Setup-PythonEnv.bat -PythonVersion 3.12 Instalar lo que necesites
3. .\bin\kit\Doctor-Env.bat                          Comprobar quien responde
```

En el paso 3, mira la seccion **Que version responde**:

| Lo que ves | Que hacer |
|---|---|
| `[ok]` con la ruta del kit | Nada. Ya responde la del kit en cualquier terminal. |
| `[X] ... NO es la del kit` | Hay algo instalado con admin que la tapa. Usa `Start-*Env.bat`, o `Use-Env.bat` si la quieres global. |
| `[!] ... no es la del kit` | El kit la trae pero solo dentro de su shell (caso de `ng`). Usa `Start-AngularEnv.bat`. |

### Laptop bloqueada, sin nada instalado con admin

Es el caso para el que existe el kit. `Setup-*Env` **basta**: el PATH de usuario gana
porque no hay nada por delante. No hace falta `Use-Env` y no se crea ningun perfil.

### Maquina con runtimes ya instalados por IT

Ahi el PATH de maquina va por delante y tapa al del kit. Dos salidas:

- **`Start-*Env.bat`** — abre un shell con la version del kit. No deja rastro fuera
  de las carpetas que ya crea el setup. Es la opcion recomendada.
- **`Use-Env.bat`** — hace que gane tambien en terminales normales. Ver [que version responde cuando hay varias](docs/mantenimiento.md#que-version-responde-cuando-hay-varias).

### Desinstalar

```
1. .\bin\env\Use-Env.bat -Off                        Si lo habias activado
2. .\bin\env\Uninstall-Env.bat -Runtime Python -All  Retira carpetas y limpia el PATH
```

## Empezar en un equipo nuevo

```powershell
.\Empezar.bat
```

Los comandos ya estaban todos y `Doctor` ya te decia cual falta en cada caso. Lo que
no habia era el **orden**, y en un portatil recien formateado eso es justo lo que no
se sabe. Esto no instala nada por su cuenta: llama a los mismos `.bat` de siempre, en
la secuencia que tiene sentido, preguntando antes de cada paso y dejando saltar
cualquiera.

```
1. Como esta tu red        proxy, e interceptacion TLS
2. La CA de tu empresa     solo si la red la necesita
3. Las herramientas        desde tu devenv.json, o desde el menu
4. VS Code                 que conozca los JDK
5. Lo que el equipo tapa   explica Use-Env, sin activarlo
6. Como ha quedado         Doctor
```

El paso 5 **no hace nada**: solo explica que `Use-Env` es lo unico que sale de las
carpetas del kit, y deja que sea Doctor quien diga si de verdad hace falta. Activarlo
sigue siendo una decision aparte y explicita.

## Solucion de problemas

**Empieza siempre por aqui:**
```powershell
.\bin\kit\Doctor-Env.bat
```

**Error de ejecucion de scripts:**
```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
```

Los `.bat` ya usan `-ExecutionPolicy Bypass`, asi que normalmente no hace falta.

**npm falla detras del proxy:** npm tiene su propia configuracion, aparte de la del kit:
```powershell
npm config set proxy http://usuario:clave@proxy.empresa:8080
npm config set https-proxy http://usuario:clave@proxy.empresa:8080
```

**El PATH quedo raro:** cada modificacion guarda una copia previa en
`%LOCALAPPDATA%\CriisDevKit\path-backups\`.

**Laptop sin permisos de admin:**
- Todo funciona en carpetas de usuario
- Los shells .bat funcionan sin restricciones de PowerShell

