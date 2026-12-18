# PHP y Composer

PHP portable y Composer, sin permisos de administrador, y preparados para la red de
la empresa.

> Parte de la documentacion de **CriisDevKit**. Vuelta al [README](../README.md).

## Como se usa

Menu (`Menu.bat`), opciones **80** (instalar: pregunta la version, Intro = la por
defecto) y **81** (abrir el shell). O desde una consola:

```powershell
.\bin\setup\Setup-PhpEnv.bat               la ultima estable de la linea por defecto
.\bin\setup\Setup-PhpEnv.bat -PhpVersion 8.3
.\bin\start\Start-PhpEnv.bat               abre una consola con PHP y Composer
```

Otra linea (p. ej. la 8.3 que pide un proyecto) se instala **al lado** de las que ya
tengas: cada una en su carpeta (`Php\php-8.3`), con su `php.ini` y sus extensiones.

En el menu, las opciones de un proyecto (82 a 92, 96 a 99, y crear su base con la 94) preguntan
su carpeta y **ofrecen la de la ultima vez**: `Carpeta del proyecto [C:\proyectos\mi-api]`,
y con Intro se usa esa. Se apunta la que se da en cualquiera de ellas (tambien la de un
proyecto nuevo de la 82, una vez creado) en `%LOCALAPPDATA%\CriisDevKit\php-proyecto.txt`;
si la carpeta ya no existe, no se ofrece. **La primera vez hay que darla**: Intro no es
"la carpeta actual", porque desde el menu esa es la del kit (la 85 dejaba alli un
`.vscode\launch.json` y la 94 creaba una base con su nombre). Por consola, sin `-Path`,
si es la carpeta actual.

El shell que deja (`php<linea>-shell.bat`, p. ej. `php84-shell.bat`) abre una consola
con `php` y `composer` en el PATH. `COMPOSER_HOME` (config) y `COMPOSER_CACHE_DIR` (los
paquetes ya bajados) apuntan dentro del kit, no al perfil del usuario, asi que es
portable. Esa cache la comparten **todas las lineas de PHP y todos los proyectos**: lo
que Composer baja en uno se reaprovecha en los demas (menos descargas, mas rapido, y se
nota sobre todo con proxy). Vive en `Php\composer-cache`, aparte del home, y se puede
borrar sin perder la config.

### Con varias lineas de PHP: cada proyecto usa la suya

Si tienes mas de una linea instalada (p. ej. 8.4 y 8.2), los comandos de un proyecto
(servidor, pruebas, revisar, lint, depurar e instalar dependencias) usan **la mas alta
que encaje con el `composer.json`** del proyecto (su clave `"php"`), no siempre la mas
nueva. Un proyecto que pide `"^8.1 <8.4"` va con la 8.2 sin que tengas que decir nada, y
el kit lo avisa en una linea ("PHP 8.2.27: el que pide el composer.json..."). Se decide
con la version completa (8.2.27, leida de la instalacion), asi que `">=8.2.5"` se
evalua bien.

- Si el proyecto no pide version, o la que pide la cumple la mas nueva: la mas nueva,
  como siempre, y sin decir nada.
- Si no encaja ninguna: la mas nueva, con un aviso de que instales una que encaje.
- `-Version 8.3` manda siempre sobre lo que diga el proyecto.
- El shell (`Start-PhpEnv`) y un proyecto nuevo (`-Nuevo`) no tienen `composer.json`:
  la mas nueva.

**Fijar la de un proyecto** (opcion **96**): un proyecto que no dice su version (o la
dice mal) y tiene que ir con otra, la de produccion por ejemplo, se fija una vez y desde
entonces todos los comandos usan esa en esa carpeta:

```powershell
.\bin\env\Use-PhpVersion.bat -Path C:\proyectos\mi-api -Version 8.3   fijarla
.\bin\env\Use-PhpVersion.bat -Path C:\proyectos\mi-api                con cual trabaja, y por que
.\bin\env\Use-PhpVersion.bat -Path C:\proyectos\mi-api -Quitar
.\bin\env\Use-PhpVersion.bat -Lista
```

Se guarda en el kit (`%LOCALAPPDATA%\CriisDevKit\php-lineas.txt`), **no en el
proyecto**: su repositorio no cambia, y su `composer.json` tampoco. La fijada manda
sobre lo que pida el `composer.json` (y si no encaja con el, se avisa: Composer se
quejara), y `-Version` en un comando manda sobre la fijada, para esa vez. Si la fijada
no esta instalada, los comandos no eligen otra por su cuenta: lo dicen, con como
instalarla o quitarla.

## Lo que instala, y como lo verifica

| | De donde | Como se comprueba |
|---|---|---|
| PHP (Windows, NTS x64) | `windows.php.net` (su `releases.json`) | el **SHA-256** que publica ese mismo indice |
| Composer | `getcomposer.org` (canal estable de `/versions`) | el **SHA-256** del `.sha256sum` de junto al `.phar` |
| Bundle de CA raiz (`cacert.pem`) | `curl.se` | su **SHA-256** |
| PHPStan (opcion 90, si el proyecto no trae el suyo) | sus releases de GitHub (`phpstan.phar`) | el **SHA-256** que GitHub publica de cada archivo (`digest`) |
| PHP-CS-Fixer (opcion 91, si el proyecto no trae formateador) | sus releases de GitHub (`php-cs-fixer.phar`) | igual: el **SHA-256** (`digest`) |

Se elige la version **NTS** (sin hilos), que es la de linea de comandos, de 64 bits. En
una maquina ARM se usa la x64 emulada (PHP no publica build nativa para Windows ARM,
como Git). El `php.ini` sale del `php.ini-production` que trae PHP, con las extensiones
que Composer necesita activadas (openssl, curl, mbstring, fileinfo, zip), las de las
**bases de datos** (pdo_sqlite, sqlite3, pdo_mysql, mysqli) y el `extension_dir` puesto.
Sin las de las bases de datos, un proyecto da "could not find driver": Laravel 11 y
posteriores usan SQLite por defecto, y con MariaDB (93 y 94) hacen falta pdo_mysql y
mysqli. Un PHP instalado antes se pone al dia **volviendo a pasar por la 80** (activa las
que falten sin reinstalar ni tocar lo demas del `php.ini`), o con el Diagnostico y
reparar (31).

## Extensiones que no vienen con PHP: Phalcon y las demas (95)

Algunos proyectos necesitan una extension que PHP no trae, como **Phalcon** (el
framework es la propia extension), o una que trae apagada, como **pdo_pgsql** para
PostgreSQL. Menu, opcion **95**, o desde una consola:

```powershell
.\bin\setup\Setup-PhpExtension.bat phalcon                      la mas nueva para tu PHP
.\bin\setup\Setup-PhpExtension.bat phalcon -Version 5.9.3       una version concreta
.\bin\setup\Setup-PhpExtension.bat phalcon -PhpVersion 8.3      en otro de tus PHP
.\bin\setup\Setup-PhpExtension.bat pdo_pgsql                    una que viene apagada: la activa
.\bin\setup\Setup-PhpExtension.bat phalcon -Quitar
.\bin\setup\Setup-PhpExtension.bat -Lista                       las que puso el kit en cada PHP
.\bin\setup\Setup-PhpExtension.bat phalcon -Version 5.9.3 -Path C:\proyectos\mi-api   fijada para ese proyecto
.\bin\setup\Setup-PhpExtension.bat phalcon -Path C:\proyectos\mi-api                  la fijada (en otro equipo)
.\bin\setup\Setup-PhpExtension.bat phalcon -Path C:\proyectos\mi-api -Soltar          deja de fijarla
```

**Una version fijada por proyecto.** Hay librerias que solo funcionan con una version de
la extension (con Phalcon 5.9.3, y no con la mas nueva). Con `-Path` y `-Version`, la 95 la
pone en el PHP de ese proyecto y la deja **fijada** para el (como la linea de PHP de la 96:
en `%LOCALAPPDATA%\CriisDevKit\php-extensiones.txt`, no en el proyecto). Desde entonces la
83 la vigila: si su PHP tiene otra, o no la tiene, es un problema, y con `-Arreglar` pone
la fijada. En el menu, al dar una version, la 95 pregunta para que proyecto fijarla.

Una extension se compila para **una linea de PHP y un compilador** concretos: la de PHP
8.3 no carga en PHP 8.4. El equipo de PHP las compila para Windows y las sirve en
`downloads.php.net`, y el kit busca la que encaja con **tu** PHP (su linea, su
compilador, NTS y 64 bits): por defecto, la version estable mas nueva que la tenga (la
lista de versiones sale de PECL). Una linea de PHP vieja solo la tienen versiones viejas:
en **PHP 7.4, la mas nueva de Phalcon es la 4.1.2** (las 5.x empiezan en PHP 8.0). El kit
mira una a una las 15 mas nuevas y, si tu linea es mas vieja que todas ellas, sigue hacia
atras **partiendo en dos** (Phalcon tiene 57 versiones y cada una es una consulta de casi
un segundo: una a una era casi un minuto; asi son unos segundos), y lo dice: "La mas nueva
de phalcon para PHP 7.4 es la 4.1.2". Si para tu linea no hay ninguna, dice para cuales si,
y esa linea se instala con la 80.

| | De donde | Como se comprueba |
|---|---|---|
| Extensiones (Phalcon, apcu...) | `downloads.php.net` (las builds de PECL para Windows) | ese servidor **no publica SHA-256**: el zip entero, la DLL de 64 bits y hecha para tu linea de PHP (su recurso de version), y que **PHP la carga** (`php --ri`) |

Si PHP no la carga, el `php.ini` y `ext\` vuelven a como estaban: una extension que no
carga haria que PHP avisara en cada comando. Lo que pone el kit se apunta junto a ese
PHP (`.criisdevkit-extensiones`: version, el zip de donde salio y el SHA-256 de la DLL)
y **se conserva al actualizarlo** a su ultimo parche (35 y 36), como Xdebug: una
extension es de la linea, no del parche. Quitar una que puso el kit borra su DLL; una que
viene con PHP solo se apaga.

No se ponen por aqui las que traen otras DLL que necesitan junto a `php.exe` (imagick, por
ejemplo): el kit lo dice y no toca nada. Xdebug la pone la opcion 85.

**Una que necesita otra cargada antes**, como **Phalcon 4, que necesita `psr`** (Phalcon 5
ya no): PHP no la carga y lo dice al arrancar ("Cannot load module 'phalcon' because
required module 'psr' is not loaded"). El kit lee ese aviso, pone la otra igual que la
primera (la que encaja con tu PHP, comprobada), deja su linea **delante** en el `php.ini`
(PHP las carga en orden) y vuelve a probar: "Tambien psr 1.2.0". Si aun asi no carga,
quedan fuera las dos. Y una que otra necesita no se deja quitar (`-Quitar psr` con Phalcon
4 activa): sin ella, Phalcon dejaria de cargar; primero se quita Phalcon. Comprobado con
PHP 7.4.33, psr 1.2.0 y Phalcon 4.1.2.

### SQL Server (`pdo_sqlsrv`)

Se pone igual (`Setup-PhpExtension.bat pdo_sqlsrv`, o la 83 con `-Arreglar` si el proyecto
conecta con `"sqlsrv:..."`), pero necesita ademas el **ODBC Driver for SQL Server** de
Microsoft, y ese **se instala con admin**: Windows solo ve los drivers ODBC registrados para
todo el equipo (registrarlo solo para tu usuario no funciona: se probo). El driver de PHP
carga sin el, pero no conecta. El kit mira cual hay (del registro, sin admin) y lo dice en
la 95, en la 83 (si el proyecto usa SQL Server) y en el Doctor:

| Que hay | Que pasa |
|---|---|
| El 17 (con o sin el 18) | Lo usa el de PHP, que busca primero el 17. Sin pegas. |
| Solo el 18 | Vale, pero **cifra la conexion por defecto**: un SQL Server con un certificado que el equipo no reconoce falla con *"The certificate chain was issued by an authority that is not trusted"*. Lo bueno es que IT haga confiar ese certificado; si no, `TrustServerCertificate=yes` en la conexion. |
| Solo el 13 | El driver de PHP vale hasta su 5.12 (el kit la elige sola). |
| Ninguno (o uno mas viejo) | No conectara: hay que pedir a IT el *Microsoft ODBC Driver 18 for SQL Server* (x64). |

## La CA de la empresa

Para que el HTTPS funcione **dentro y fuera** de la red del trabajo, el kit baja el
bundle de CA raiz publicas (`cacert.pem`) y, si tiene guardada la CA de la empresa, se
la **anade** (no la sustituye). El `php.ini` apunta ahi con `openssl.cafile` y
`curl.cainfo`, y el shell pone `COMPOSER_CAFILE` al mismo archivo.

Asi, en la red del trabajo -donde todo el TLS lo re-firma la CA de la empresa- Composer
y las llamadas `https` de PHP confian en el certificado; y en casa siguen valiendo las
raices publicas. Si la CA de la empresa se guarda **despues** de instalar PHP, cualquier
`Setup-*` del kit la reaplica (`Sync-CorpNet`), o se vuelve a pasar por la opcion 80.

El bundle vive en `Php\php-<linea>\extras\ssl\cacert.pem`. Como las raices publicas
cambian pocas veces al ano, el kit guarda una copia (`%LOCALAPPDATA%\CriisDevKit\cacert-cache`)
y la **reutiliza unos dias**: instalar una segunda linea de PHP no vuelve a bajar el
mismo bundle. Con `-Force` se baja fresco. La CA de la empresa se anade siempre encima
de la copia de cada linea, nunca a la cache.

## El proxy de la empresa

Composer **no** guarda el proxy en su `config.json`: solo lo lee del entorno
(`HTTP_PROXY` y `HTTPS_PROXY`, porque por debajo es curl). Por eso, si el kit detecta
un proxy, el shell de PHP lo pone al abrirse -con el usuario y la clave si el proxy los
pide-, igual que hace con la CA. Asi Composer sale a la red sin que tengas que tocar tu
entorno, y al cerrar la consola esas variables desaparecen.

Las credenciales van codificadas en la URL (una cuenta de dominio `DOMINIO\usuario`
queda como `DOMINIO%5Cusuario`; una clave con `@`, como `%40`), y dentro del `.bat` el
`%` se escribe duplicado para que `cmd` no lo confunda con un argumento del script. Hay
una prueba que ejecuta el `.bat` de verdad y comprueba que la URL llega intacta.

Un cambio de proxy o de clave se recoge rehaciendo el shell: lo hace `Use-CorpCert`,
`Doctor-Env -Fix` (`Update-GeneratedShells`) o volver a pasar por la opcion 80. El
`Doctor-Env` muestra en su seccion de red si el shell de cada PHP lleva ya el proxy.

Con el proxy va tambien **`NO_PROXY`**: lo de esta maquina (`localhost`, `127.0.0.1`,
`::1`), para que un servidor local (`php artisan serve`, `composer run dev`) no mande al
proxy sus propias llamadas, **mas lo que ya tengas tu** en tu `NO_PROXY` (por ejemplo,
los servidores de la intranet): el kit lo suma, nunca lo sustituye. El shell lo suma al
abrirse, asi que un cambio en tu `NO_PROXY` vale sin rehacerlo. Es lo mismo en todos los
sitios donde el kit le da el proxy a PHP o a Composer: el shell (81), preparar (82),
revisar (83), los scripts de Composer (87) y la consola del framework con `-ConProxy`
(86). Lo monta una sola funcion, `Get-PhpProxyVariables`.

## En el Doctor

`Doctor-Env` trae una seccion **PHP** que resume, de un vistazo, si todo esta en su
sitio (no toca nada, solo lee):

```powershell
.\bin\kit\Doctor-Env.bat
```

Por cada linea de PHP instalada dice:

- la **version** que arranca (`php -r echo PHP_VERSION`), y si PHP **avisa al
  arrancar** (una DLL que no esta, una extension repetida...): ese aviso sale en todo lo
  que ejecutes;
- si **Xdebug** esta en modo depuracion (como lo deja la 85): cada `php` intenta
  conectar con VS Code y va mas lento. Es lo que se quiere mientras depuras; despues,
  `Start-PhpDebug.bat -Apagar` (ver mas abajo). No se apaga con `-Fix`: apagarlo por
  sorpresa estorbaria a quien esta depurando;
- las **extensiones** que pide Composer (openssl, curl, mbstring, fileinfo, zip) y las
  de las **bases de datos** (pdo_sqlite, sqlite3, pdo_mysql, mysqli): si falta alguna,
  avisa, y con `-Fix` (opcion 31) las activa en su `php.ini`;
- si el `php.ini` tiene alguna extension **activada dos veces** (asi quedaba `mysqli`
  tras crear una base con la 94 en la 2.11.0): PHP avisa "already loaded" en cada
  arranque; `-Fix` la deja en una;
- si la **CA de la empresa** esta en el bundle de PHP -solo cuando el kit tiene una CA
  guardada-, porque sin ella Composer falla con "SSL certificate problem";
- la **version de Composer** (o que no esta, y se baja con `Setup-PhpEnv`).

Si no hay ninguna linea instalada, lo dice y recuerda el `Setup-PhpEnv.bat`.

Y, si hay MariaDB (93 y 94), una seccion **MariaDB**: la version instalada, sus datos
(donde estan y de que version son: si son de una mas nueva que la instalada no
arrancaria, y lo dice en rojo con lo que hay que instalar; si son de una mas vieja, que
se pondran al dia al arrancarla), si esta **en marcha** (y como pararla) y, si no, si
otro programa ocupa su puerto (otro MySQL, XAMPP...) y no podria arrancar. Sin MariaDB,
esa seccion no sale.

## Revisar un proyecto antes de empezar

Menu, opcion **83**, o desde una consola:

```powershell
.\bin\start\Start-PhpCheck.bat                   revisa la carpeta actual
.\bin\start\Start-PhpCheck.bat -Path C:\proyectos\mi-api
.\bin\start\Start-PhpCheck.bat -Path C:\proyectos\mi-api -Audit    y sus vulnerabilidades
.\bin\start\Start-PhpCheck.bat -Path C:\proyectos\mi-api -Arreglar y poner las que falten
```

Junta las extensiones que **necesita** el proyecto, cada una con su porque, y las
compara con las que tiene activas su PHP:

- las que declara su `composer.json` (las claves `ext-*`);
- las que piden **sus dependencias**, de su `composer.lock` (`mpdf/mpdf` pide `gd` y
  `mbstring`; `phalcon/devtools`, `phalcon`), que el `composer.json` no dice;
- las que se ven **en su codigo** aunque no las declare nadie: una conexion PDO
  (`"pgsql:"`, `"sqlsrv:"`, `"mysql:"`...), Phalcon (`use Phalcon\...`) y algunas
  funciones y clases que solo existen con su extension (`imagecreate...`: gd; `new
  SoapClient`: soap; `new ZipArchive`: zip...). Sin entrar en `vendor\` (eso lo dice el
  `composer.lock`), `node_modules\` ni las caches, y **sin contar lo comentado** (las
  lineas que empiezan por `//`, `#`, `*` o `/*`): un `//return new \PDO("sqlsrv:...")`
  dejado al lado del de verdad no es lo que usa el proyecto;
- y la base de sus `.env` (`DB_CONNECTION=pgsql` en Laravel, `DATABASE_URL=postgresql://...`
  en Symfony).

```
Necesita 6 extension(es):
  gd           FALTA   (mpdf/mpdf (composer.lock))
  pdo_pgsql    FALTA   (Module.php:6)
  phalcon      FALTA   (Module.php:3)
  ...
```

Asi se ve **antes** de un `composer install`, en vez de descubrirlo con un error a medio
camino. Solo lee, salvo con **`-Arreglar`** (en el menu, la accion 3, no la de Intro):
entonces pone las que falten, como la 95: las que vienen con PHP (`pdo_pgsql`,
`gd`) se activan, y las demas (Phalcon, `pdo_sqlsrv`) se bajan.

Mira tambien la **version de PHP que acepta cada dependencia** (su `composer.lock`): si
alguna no acepta la de este proyecto, la nombra y cuenta como problema.

**SQL Server con `dblib:`** (FreeTDS, la de Linux): en PHP para Windows no hay
`pdo_dblib` (ni en 7.4 ni en 8.x), asi que un proyecto que conecta con
`"dblib:host=..."` no conecta en tu equipo. La 83 lo dice como problema, con donde esta,
y cuenta como `pdo_sqlsrv`, que es lo que hay en Windows:

```
SQL Server con 'dblib:' (FreeTDS), que no existe en PHP para Windows: en tu copia, conecta con 'sqlsrv:' (pdo_sqlsrv).
  Module.php:178: ya tiene la de 'sqlsrv:' comentada en Module.php:179
  models\ApiModel.php:76: ya tiene la de 'sqlsrv:' comentada en models\ApiModel.php:75
    Lleva el puerto (host:puerto): en 'sqlsrv:' va con coma, server=host,puerto.
```

Ese cambio es del codigo y va **solo en tu copia** (no se sube): en un servidor Linux
`dblib:` si funciona. La 83 lo puede hacer por ti (ver "Adaptar el codigo a este
equipo", abajo).

**Su `config.json`, contra lo que lee su codigo** (si lo tiene): las conexiones que usa y
no tiene, lo demas que lee y no tiene, y lo que tiene con otra forma (una conexion donde
su codigo espera un texto, o al reves), con el archivo y la linea. Lo que tiene con otra
forma cuenta como **problema**: la API falla en esa linea. Se cambia a mano, en tu copia
(lleva claves); el detalle, en la 97 `b` (abajo).

```
Su config.json, contra lo que lee su codigo:
  Le faltan conexiones que usa: central. Se las pones con la 97 y b.
  En su config.json, 'urlServicio' es una conexion (host, port, dbname, username, password), y su codigo lo usa como un valor (models\Empleados.php:16): ...
  Su codigo lee de su config.json lo que no tiene: rutas (Module.php:11).
```

**Que Phalcon pide el codigo**, si usa Phalcon: la **4** (que solo existe para PHP 7.x; la
3 no esta en PECL y la 4 es lo mas cerca) o la **5** (PHP 8.0 en adelante). Un codigo de
una no arranca con la otra: en la 5, `Phalcon\Di` paso a `Phalcon\Di\Di` y
`registerNamespaces` a `setNamespaces`. Lo dice su codigo (`\Phalcon\DI::getDefault()`,
`use Phalcon\Di;`, `Phalcon\Loader`, `->registerNamespaces(` son de la 4; `Phalcon\Di\Di`,
`Phalcon\Autoload\Loader`, `Phalcon\Support\...`, `->setNamespaces(` de la 5), sin contar
las lineas comentadas; sin pistas en el codigo, el `ext-phalcon` de su `composer.json` y
su `composer.lock`, si solo acepta una de las dos.

```
Phalcon 4: lo pide su codigo (Module.php:16 ->registerNamespaces).
  Phalcon 4 necesita PHP 7.4 (Phalcon 4 solo existe para PHP 7.x), y este es PHP 8.3.37.
  Fija su linea:  .\bin\env\Use-PhpVersion.bat -Path "C:\proyectos\mi-api" -Version 7.4
```

Si el PHP del proyecto no vale para esa Phalcon (o tiene la otra activa), o el codigo
mezcla las dos, o una dependencia pide la otra, cuenta como problema. Con `-Arreglar`
baja **esa**: hasta la 4.x o desde la 5.0 (con la 4, tambien `psr`, que necesita).
Comprobado con PHP 7.4.33 y 8.3.37 de verdad.

### Adaptar el codigo a este equipo (Phalcon 4 a 5, dblib)

Si el codigo es de **Phalcon 4** y el PHP del proyecto es 8.x, o conecta con **`dblib:`**
y trae al lado la linea de `sqlsrv:` comentada, la 83 ensena **cada cambio** (archivo,
linea, antes y despues) y pregunta si hacerlo, **solo en tu copia**:

```
Se puede adaptar su codigo a este equipo, solo en tu copia (no lo subas):
  Module.php:16  (registerNamespaces es setNamespaces en Phalcon 5)
    - $loader->registerNamespaces([
    + $loader->setNamespaces([
  Module.php:56  (la de 'sqlsrv:', que estaba comentada (en PHP para Windows no hay 'dblib:'))
    - //"sqlsrv:server={$config->host};Database={$config->dbname};",
    + "sqlsrv:server={$config->host};Database={$config->dbname};",
  Module.php:57  (la de 'dblib:', comentada)
    - "dblib:host={$config->host}:$config->port;dbname={$config->dbname}",
    + //"dblib:host={$config->host}:$config->port;dbname={$config->dbname}",
  OJO, Module.php:56: la de 'dblib:' lleva el puerto (host:puerto) y la de 'sqlsrv:' no: ...
  Aplicar los 3 cambios? Se guarda una copia de cada archivo para deshacerlo [s/N]
```

```powershell
.\bin\start\Start-PhpCheck.bat -Path C:\proyectos\mi-api -Adaptar     sin preguntar
.\bin\start\Start-PhpCheck.bat -Path C:\proyectos\mi-api -Deshacer    dejarlo como estaba
```

En el menu, la 83 lo pregunta; para deshacer, la 83 y `4` (o `d`, como antes), y despues
la carpeta.

- **Solo cambios mecanicos** de nombre: `Phalcon\Di` es `Phalcon\Di\Di`, `Phalcon\Loader`
  es `Phalcon\Autoload\Loader`, y `registerNamespaces`, `registerDirs`,
  `registerClasses`, `registerFiles` y `registerExtensions` son `setNamespaces`,
  `setDirectories`, `setClasses`, `setFiles` y `setExtensions`. Lo que se movio y ademas
  cambio por dentro (`Phalcon\Text`, `Phalcon\Escaper`, `Phalcon\Crypt`,
  `Phalcon\Version`) lo dice, para hacerlo **a mano**.
- **Los comentarios no se tocan**: ni las lineas comentadas, ni lo que va detras de `//`
  o `#`, ni lo de dentro de `/* */`. La unica excepcion es la linea de `sqlsrv:`
  comentada junto a la de `dblib:`: se le quita el `//` (y a la de `dblib:` se le pone),
  con su sangria. Una `dblib:` sin esa linea al lado, a mano.
- **Byte a byte**: lo que no cambia queda igual (tildes, BOM, fines de linea). Despues
  pasa `php -l` por cada archivo cambiado.
- **Se puede deshacer**: antes de escribir copia cada archivo en
  `%LOCALAPPDATA%\CriisDevKit\adaptar-copias` (fuera del proyecto: no se sube). Con
  `-Deshacer` vuelven los que siguen como los dejo el kit; uno que cambiaste despues no
  se pisa (te dice donde esta su copia).
- **No lo subas**: git lo vera como cambiado, y en produccion sigue como estaba. Mientras
  este adaptado, la 83 lo recuerda.
- La otra salida, sin tocar el codigo: PHP 7.4 con Phalcon 4 (`Use-PhpVersion`, 96).

Comprobado con un proyecto de Phalcon 4 de verdad: adaptado, `php -l` limpio, y con
PHP 8.4 y Phalcon 5.9.3 arranca (sus rutas responden y llega a conectar con la base).

Tambien comprueba la **version de PHP** que pide el proyecto (la clave `"php"`, p. ej.
`">=8.2"`, `"^8.1"`, `"8.*"`, con `||`) y avisa si la linea del kit no encaja, para no
chocar con Composer luego. Entiende `^`, `~`, los comparadores y el comodin; lo que no
sepa leer con seguridad no lo da por mal (no avisa en falso).

Devuelve codigo de salida 1 si falta alguna extension (o no se pudo poner, con
`-Arreglar`) o la version no encaja, util para encadenarlo en un script. Compara contra el PHP que usarian los demas comandos en ese
proyecto (ver *Con varias lineas de PHP*); con `-Version 8.3`, contra esa linea.

Con **`-Audit`** ademas busca **vulnerabilidades conocidas** en las dependencias
(`composer audit`, sobre el `composer.lock`: no hace falta `vendor\`, vale recien
clonado). De cada una dice el paquete, que es, su CVE, a que versiones afecta y el
enlace, y como actualizarlo; cada paquete afectado cuenta como problema (codigo 1). Un
paquete abandonado se dice, con su sustituto, pero no cuenta. Va a la red (los avisos de
seguridad de Packagist): si no llega, lo dice sin darlo por problema del proyecto. En el
menu va en la accion de Intro (la 1); la 2 revisa sin ir a la red y la 3 pone ademas las
extensiones que falten (`-Arreglar`).

Con **`-Outdated`** ademas lista las dependencias con version nueva (`composer outdated`,
solo informativo). Eso si va a la red (consulta Packagist) y necesita el proyecto con
`composer install` hecho, por eso no va por defecto.

## Preparar un proyecto (Composer)

Menu, opcion **82**, o `Start-PhpProject.bat`. Usa el Composer del kit (con su cache,
su CA y el proxy de la empresa si lo hay, puestos al vuelo) sin abrir antes el shell:

```powershell
.\bin\start\Start-PhpProject.bat                        composer install en la carpeta actual
.\bin\start\Start-PhpProject.bat -Path C:\proyectos\mi-api
.\bin\start\Start-PhpProject.bat -Nuevo laravel -Path C:\proyectos\blog
```

Sin `-Nuevo`, hace `composer install` en un proyecto que ya tiene `composer.json`. Con
`-Nuevo <framework>`, empieza uno nuevo con `composer create-project` en la carpeta
`-Path`; los frameworks que conoce son **laravel**, **symfony** y **slim**.

**Antes de instalar, prueba sus repositorios privados** (como la 98 `-Probar`) y dice de
cada uno si responde y, si no, por que. **Los que no responden se los salta**: Composer
se pararia en ellos con un `curl error` que no dice nada. Lo hace con un
`composer.json` temporal (el tuyo no se toca; ver la copia de paquetes, abajo), y si
no le queda ninguno y el proyecto apagaba Packagist (`"packagist": false`), lo
enciende: lo publico, al menos, se baja. Lo que solo estaba en ellos no se podra bajar;
para eso, la copia de paquetes.

```
Probando sus repositorios privados...
  nexus.empresa.com: NO responde: se corta la conexion segura nada mas empezar: ...
  gitlab.empresa.com: NO responde: ese nombre no existe (DNS): ...
Composer se salta los que no responden: https://nexus.empresa.com/..., https://gitlab.empresa.com/...
  Y con Packagist, que el proyecto apagaba (ninguno de sus repositorios responde): lo publico se baja de alli.
```

**Avisos de seguridad.** Composer, desde la 2.9, no instala versiones con
vulnerabilidades conocidas, y un proyecto viejo pide a veces justo esas. Si
`composer install` falla por eso, la 82 lo repite de prueba (`--dry-run`, sin
instalar) para saber que paquetes fueron, los dice y pregunta si instalarlas igual,
**solo en este equipo** (`[s/N]`). Lo seguro es subirlas en el `composer.json`; para
tener en desarrollo lo mismo que en produccion, se puede decir que si. Con
`-PermitirVulnerables` no pregunta. Lo que contestas **se recuerda para ese proyecto**:
la proxima vez instala igual sin preguntar, y lo dice. Para que vuelva a preguntar,
`-Preguntar` (en el menu, la 82 y `p`).

### Sin acceso a un repositorio privado: una copia de paquetes

Si el repositorio privado del proyecto (un Nexus, un GitLab) no responde, ya no existe o
no te dan acceso, lo que solo estaba alli (el framework de la casa) no se puede bajar.
Si tienes la carpeta `vendor` de otro equipo o de otro proyecto que lo tenga, sale de
ahi:

```powershell
.\bin\start\Start-PhpProject.bat -Path C:\proyectos\mi-api -Copia C:\copias\vendor
.\bin\start\Start-PhpProject.bat -Path C:\proyectos\mi-api -Copia C:\copias\vendor -Forzar casa/marco
.\bin\start\Start-PhpProject.bat -Path C:\proyectos\mi-api -SinCopia
.\bin\start\Start-PhpProject.bat -OlvidarCopias
```

En el menu, en la 82, `c` (y la carpeta de la copia) o `sin`.

- **De la copia sale solo lo que no esta en Packagist** (el kit le pregunta por cada
  nombre) y lo que eso necesite; lo demas se baja de Packagist, **al dia**. Las
  versiones de una copia suelen ser viejas: con avisos de seguridad, o de antes del PHP
  que usas. Si Packagist no responde, sale de la copia todo lo que tenga.
- **Si la version de la copia no encaja** con lo que pide el proyecto (la copia trae
  la 2.0 y pide la 2.1), lo dice y pregunta si usarla igual; con `-Forzar
  vendor/paquete`, sin preguntar. Si le faltara algo, se veria al probar el proyecto.
  Lo que contestas se recuerda para ese proyecto (`-Preguntar` lo olvida).
- **Tu `composer.json` no se toca.** Composer lee uno temporal
  (`composer.criisdevkit-copia.json`, junto al tuyo, por la variable `COMPOSER`) con
  los paquetes de la copia, con los repositorios del proyecto que **responden** (los
  demas, no) y con Packagist, y al terminar se borra, con su `.lock`. Los paquetes se
  **copian** al `vendor` del proyecto: despues, la copia se puede borrar.
- **Se recuerda** (en `%LOCALAPPDATA%\CriisDevKit\composer-copias.txt`): la proxima
  vez, la 82 la usa sola si alguno de sus repositorios privados **no responde** y en
  ella hay algo de lo que pide que no este en Packagist. `-SinCopia`, esa vez no;
  `-OlvidarCopias`, nunca mas.
- La copia es la carpeta `vendor` (con su `composer\installed.json`, que es lo que dice
  que hay dentro) o la carpeta que la tiene. Puede haber varias: de cada paquete, la
  version mas alta que encaje.

Comprobado con Composer 2.11.4 y una copia real: el framework de la casa sale de la
copia, forzado en el proyecto que pedia una version mas nueva, y lo demas (39 paquetes)
de Packagist.

## Repositorios privados: las credenciales de Composer (98)

Un proyecto que saca sus dependencias de un repositorio privado (un Nexus, un Satis, un
GitLab de la empresa) necesita usuario y clave. Composer las pide la primera vez y, si
le dices que si, las guarda **en claro** en el `auth.json` de su `COMPOSER_HOME`, que en
el kit es `Php\composer-home` (y `Php\` puede estar en OneDrive). El kit no:

- Las guarda **cifradas con tu cuenta de Windows** (DPAPI: solo tu usuario, en este
  equipo, las descifra) en `%LOCALAPPDATA%\CriisDevKit\composer-credenciales.txt`; nunca
  en el proyecto ni en la carpeta del kit.
- Se las da a Composer **en memoria** (la variable `COMPOSER_AUTH`, con la forma de un
  `auth.json`) cuando lo lanza el: la consola de PHP (81), preparar el proyecto (82),
  revisarlo (83) y los scripts de Composer (87). Cada uno dice en una linea para que
  servidores (`Credenciales de Composer (98): nexus.empresa.com`), nunca las claves. Si
  ya tienes tu propio `COMPOSER_AUTH`, manda el tuyo.
- La clave se **pregunta siempre sin que se vea**: no hay parametro para darla, asi no
  queda en el historial de la consola.

Menu, opcion **98**, o `Set-ComposerAuth.bat`:

```powershell
.\bin\env\Set-ComposerAuth.bat -Path C:\proyectos\mi-api        los que pide el proyecto; pregunta las que falten
.\bin\env\Set-ComposerAuth.bat -Servidor https://nexus.empresa.com/repository/composer/ -Usuario mi.usuario
.\bin\env\Set-ComposerAuth.bat -Tipo github                     un token de github.com
.\bin\env\Set-ComposerAuth.bat                                  las guardadas (servidor y usuario)
.\bin\env\Set-ComposerAuth.bat -Servidor nexus.empresa.com -Quitar
.\bin\env\Set-ComposerAuth.bat -Importar                        cifrar las que Composer guardo en claro
```

El servidor se puede dar como la URL tal cual esta en el `composer.json`: el kit toma su
host y su puerto **tal cual estan escritos** (mayusculas y `:443` incluidos), que es como
los busca Composer; mejor copiarla de ahi que escribirla a mano. Una por servidor.

**Un GitLab de la empresa** (un repositorio `vcs`): Composer lo lee con **git**, asi que
hace falta Git en el PATH (`Setup-GitEnv.bat`). Como clave, un **token personal** de
GitLab con permiso `read_repository`, y tu usuario; Composer los usa para el `git clone`.

**La 83 lo revisa**: lista los repositorios privados del `composer.json`, **si
responden** (los prueba: va a la red, solo a esos servidores; uno que no, o con
credenciales que no valen, cuenta como problema si el proyecto aun no tiene sus
dependencias instaladas; con `vendor\` ya instalado, para arrancar no hacen falta y
solo se avisa), si tienen
credenciales (cifradas, en claro en el `auth.json` de Composer, o ninguna), si alguno va
por `http` (la clave viajaria en claro) y si falta Git para los que se leen con git (eso
si cuenta como problema: sin git, `composer install` no puede). La **82** avisa antes de
instalar de los que no tienen credenciales y, al terminar, si Composer guardo alguna en
claro (para pasarla a cifrada con `-Importar`).

**Probarlos sin pasar por Composer** (`-Probar`; en el menu, la 98 y `p`). Cuando un
repositorio privado falla, Composer da un `curl error 35` que no dice nada. La 98 prueba
cada uno de los del proyecto y dice:

```powershell
.\bin\env\Set-ComposerAuth.bat -Path C:\proyectos\mi-api -Probar
```

- **Si responde y, si no, por que**: el nombre no existe (DNS), no acepta la conexion
  (puerto cerrado o cortafuegos), no contesta a tiempo, su certificado no es de confianza
  en este equipo, o **se corta la conexion segura nada mas empezar** (lo normal cuando tu
  usuario no tiene acceso a ese servidor: un tunel de acceso privado acepta la conexion
  en tu propio equipo y la corta). Por el tipo de fallo de Windows, no por su texto.
- **Si las credenciales valen** (las de la 98, por Basic): valen, no valen (401/403),
  faltan, o no hacen falta. Por `http` no se mandan: irian en claro.
- **Si tiene lo de la casa**: lo que pide el proyecto y no esta en Packagist, mirado en
  su `available-packages`, su `metadata-url` o sus paquetes escritos. Un `vcs` (un
  GitLab) se prueba como lo lee git (`info/refs`).
- **Packagist, de referencia**, antes que ellos (por el mismo proxy que Composer). Al
  final dice que quiere decir: si llegas a Packagist y no a tu repositorio, es ese
  servidor o el camino hasta el (la VPN, un cortafuegos, su certificado); si tampoco
  llegas a Packagist, es la salida de este equipo (la red, el proxy o la CA: la 33 lo
  mira entero). Packagist sin responder tambien cuenta como problema: Composer no
  podria bajar lo publico.

Sale con 1 si algo no esta bien, y entonces recuerda la copia de paquetes (82,
`-Copia`) por si el repositorio no responde.

Comprobado con Composer 2.11.4 contra un repositorio privado que pide usuario y clave:
sin ellas, `401`; con las de la 98, instala, y no queda ningun `auth.json` en claro.
Abierto con doble clic (sin la 81), el shell de PHP no las tiene: Composer las pide.

## Ejecutar las pruebas (PHPUnit / Pest)

Menu, opcion **88**, o `Start-PhpTest.bat`. Detecta el runner en `vendor\bin` (Pest si
esta, si no PHPUnit), lo corre con el PHP del kit y al terminar resume cuantas pruebas
pasan y cuantas fallan:

```powershell
.\bin\start\Start-PhpTest.bat                     en la carpeta actual
.\bin\start\Start-PhpTest.bat -Path C:\proyectos\mi-api
```

Ademas de lo que imprime el propio runner, el kit anade una linea
("Todas pasan: N" o "Fallan F de N"), como con las pruebas de Android. Si no encuentra
PHPUnit ni Pest, recuerda hacer antes `composer install` (opcion 82). El codigo de
salida es el del runner: 0 si todo pasa.

### La cobertura: que codigo ejecutan las pruebas

Con **`-Cobertura`** (en el menu, la 88 lo pregunta) mide ademas que lineas de tu codigo
pasan por las pruebas y cuales no. Al terminar dice el resumen y abre el informe HTML
(en verde lo que ejecutan las pruebas, en rojo lo que no):

```powershell
.\bin\start\Start-PhpTest.bat -Cobertura
.\bin\start\Start-PhpTest.bat -Cobertura -SinAbrir      dice donde esta el informe, sin abrirlo
```

```
Cobertura: 45.12% de las lineas (37 de 82); metodos 66.67%, clases 50%
  El informe (en verde lo que ejecutan las pruebas, en rojo lo que no): ...\index.html
```

- **Con Xdebug en modo cobertura**, sin tocar el `php.ini`: si no lo carga ya (la 85 lo
  deja cargado), el kit lo carga **solo para esta ejecucion**, asi lo demas sigue sin
  Xdebug. Si no esta, lo baja como la 85 (de xdebug.org, contra su SHA-256). Tarda mas
  que sin cobertura: Xdebug apunta cada linea que se ejecuta.
- **Que codigo mide**: el que diga el `phpunit.xml` (`<source>`, o `<coverage>` en
  PHPUnit 9); si no dice nada, el de las carpetas del `composer.json` (`autoload`).
- **El informe va fuera del proyecto** (`%LOCALAPPDATA%\CriisDevKit\php-cobertura`, uno
  por proyecto, rehecho cada vez): no ensucia el repositorio, y `Doctor-Env.bat -Fix` lo
  vacia al liberar espacio.
- Probado de punta a punta con PHP 8.4, Xdebug 3.5 bajado por el kit y PHPUnit 11.

## Revisar sin ejecutar (lint + validate)

Menu, opcion **89**, o `Start-PhpLint.bat`. Comprueba la salud del proyecto **sin
ejecutar nada** (rapido y seguro):

```powershell
.\bin\start\Start-PhpLint.bat                     la carpeta actual
.\bin\start\Start-PhpLint.bat -Path C:\proyectos\mi-api
.\bin\start\Start-PhpLint.bat -Paralelo            varios archivos a la vez
```

Pasa `php -l` a cada `.php` del proyecto -menos lo de `vendor` y `node_modules`, que es
de terceros- para cazar errores de sintaxis (y los de compilacion que `php -l` tambien
ve, como una funcion declarada dos veces), y valida el `composer.json` con
`composer validate`. Al final resume lo que haya que mirar y cuanto tardo; devuelve
codigo de salida 1 si encontro algo.

Cada `php -l` es un proceso, y en un proyecto grande se nota. **`-Paralelo`** revisa
varios a la vez (uno por nucleo, como mucho 8): el resultado es exactamente el mismo,
en el mismo orden, solo tarda menos. No es lo de por defecto porque en un portatil
justo, varios php a la vez lo dejan lento mientras dura; si el proyecto tiene 200
archivos o mas, al terminar te dice el comando para probarlo.

## Analisis estatico (PHPStan / Psalm)

Menu, opcion **90**, o `Start-PhpAnalyze.bat`. Busca errores **sin ejecutar nada**, mas
alla de la sintaxis: metodos que no existen, argumentos de mas o de menos, tipos que no
encajan, codigo que nunca se ejecuta...

```powershell
.\bin\start\Start-PhpAnalyze.bat                       la carpeta actual
.\bin\start\Start-PhpAnalyze.bat -Path C:\proyectos\mi-api -Nivel 5
.\bin\start\Start-PhpAnalyze.bat -Rutas src\Controller  solo esa carpeta (o archivo)
```

Al terminar ensena los errores por archivo y linea, con su identificador
(`[method.notFound]`), cuantos hay, y los que mas se repiten. Devuelve 1 si encontro
algo, como el lint.

**Que analizador.** El del proyecto si lo trae en `vendor\bin` (su version y su
configuracion son las que valen): PHPStan, o Psalm si es lo que usa (con su
`psalm.xml`; `-Herramienta psalm` para elegirlo si tiene los dos). Si no trae ninguno,
el **PHPStan del kit**: el `phpstan.phar` oficial de sus releases de GitHub, comprobado
contra el SHA-256 que GitHub publica de cada archivo. Se guarda en `Php\herramientas`,
uno por version, y se pregunta por una nueva como mucho una vez por semana (`-Actualizar`
para ya); sin red, se usa el que haya.

De cada herramienta (PHPStan, y PHP-CS-Fixer en la 91) se guardan **las 3 versiones
usadas por ultima vez**: al bajar una nueva se borran las demas. Por uso y no por
numero de version, para que un proyecto que pide una antigua (`^1.12`) no la vea
borrada al momento y la tenga que bajar cada vez.

Si el `composer.json` pide una version de PHPStan (`"phpstan/phpstan": "^1.12"`), se baja
la mas nueva que la cumpla: una configuracion de la 1.x no siempre vale en la 2.x. De
algunas versiones viejas GitHub no publica el SHA-256 (las de antes de mediados de 2025);
si el proyecto pide justo una de esas, el kit no la baja sin poder comprobarla y te dice
que instales sus dependencias (opcion 82): entonces se usa la suya, de `vendor\bin`.

**Que revisa y a que nivel.** Con el `phpstan.neon` del proyecto (o `phpstan.neon.dist`,
`phpstan.dist.neon`...), lo que diga el. Sin el, las carpetas del autoload del
`composer.json` (las de `autoload`, no las de pruebas), al **nivel 2**: metodos y
propiedades que no existen y argumentos de mas o de menos, lo que casi siempre es un
fallo de verdad. El 0 de PHPStan, comprobado con la 2.4, no ve ni un metodo que no
existe. Para mas, `-Nivel 5` (comprueba tambien los tipos de los argumentos) y asi
hasta el 10. Psalm no tiene nivel por linea de comandos: va en su `psalm.xml`.

Sin `vendor\` (sin `composer install`), PHPStan no conoce las clases de las dependencias
y saldrian como que no existen: si el proyecto usa paquetes, el kit avisa antes de
empezar.

## Estilo de codigo (revisar o arreglar)

Menu, opcion **91**, o `Start-PhpStyle.bat`. El formato del codigo: espacios, llaves,
sangria, lineas en blanco...

```powershell
.\bin\start\Start-PhpStyle.bat                  revisa (no cambia nada)
.\bin\start\Start-PhpStyle.bat -Diff            y ensena que cambiaria
.\bin\start\Start-PhpStyle.bat -Arreglar        lo arregla (antes guarda una copia)
.\bin\start\Start-PhpStyle.bat -Rutas src\Controller -Arreglar
```

**Con que.** El formateador del proyecto si lo trae en `vendor\bin`, con sus reglas:
**Laravel Pint**, **PHP-CS-Fixer** o **PHPCS** (que arregla con `phpcbf`), en ese orden.
Si no trae ninguno, el **PHP-CS-Fixer del kit**, bajado como el PHPStan de la opcion 90
(de GitHub, contra su SHA-256), con la configuracion del proyecto
(`.php-cs-fixer.dist.php`) si la tiene, o **PSR-12** sobre las carpetas del
`composer.json` (tambien las de pruebas). Si el proyecto tiene `pint.json` o
`phpcs.xml` pero no la herramienta, el kit no lo cambia por PSR-12 (no son sus
reglas): te dice que instales sus dependencias (opcion 82).

**Revisar no toca nada**: dice que archivos no cumplen (con PHPCS, cada aviso con su
linea, y cuales no se arreglan solos) y sale con 1. **`-Arreglar`** primero revisa,
copia los archivos que va a cambiar a `%LOCALAPPDATA%\CriisDevKit\estilo-copias`
(se guardan las 10 ultimas), los arregla, y vuelve a revisar para decirte lo que
queda: lo que no se arregla solo, como una clase sin namespace. Con git no hace falta
la copia, pero no todos los proyectos estan en git.

**Lo que no hace.** No deja nada en el proyecto: sin configuracion, PHP-CS-Fixer
ofrece crear una y, como nadie contesta, la crea en el proyecto junto con un
`.gitignore` (comprobado con la 3.95); la PSR-12 del kit va en un archivo temporal
fuera. Y respeta el salto de linea del proyecto: PSR-12 pide LF, y en un proyecto de
Windows con CRLF daria por mal formateados todos los archivos y al arreglar mezclaria
los dos. El kit mira cual usa la mayoria de los `.php` y se lo dice a PHP-CS-Fixer (a
PHPCS, le quita la regla de LF).

**La segunda vez va mas rapido.** Con la PSR-12 del kit, PHP-CS-Fixer recuerda que
archivos ya estaban bien y no los vuelve a mirar mientras no cambien. Lo guarda fuera
del proyecto, uno por proyecto, en `%LOCALAPPDATA%\CriisDevKit\estilo-cache`. No da
nada por bueno que no lo este: un archivo con algo que arreglar se vuelve a revisar
siempre, y la cache se descarta sola si cambian las reglas, el salto de linea, la
version de PHP o la de PHP-CS-Fixer. Se puede borrar cuando quieras: es de lo que
`Doctor-Env.bat -Fix` vacia para liberar espacio, porque se vuelve a calcular. Con la
configuracion del propio proyecto, la cache es cosa suya (`.php-cs-fixer.cache`, si la
usa).

## La consola del framework (artisan, bin/console)

Menu, opcion **86**, o `Start-PhpConsole.bat`. El `php artisan ...` de Laravel o el
`php bin/console ...` de Symfony (tambien `spark` de CodeIgniter 4, `bin\cake.php` de
CakePHP y `yii`), ejecutado desde la carpeta del proyecto con **el PHP que pide su
`composer.json`**:

```powershell
.\bin\start\Start-PhpConsole.bat                        la lista de comandos del framework
.\bin\start\Start-PhpConsole.bat migrate --seed
.\bin\start\Start-PhpConsole.bat -Path C:\proyectos\tienda make:controller FacturaController
.\bin\start\Start-PhpConsole.bat tinker                 interactivo, como siempre
```

Es lo mismo que escribir `php artisan ...` en el shell de PHP (opcion 81), sin tener que
ir a la carpeta ni elegir la version de PHP. Lo que le pases va **tal cual** al
framework, y sale con su mismo codigo de salida. Las opciones del kit solo cuentan **al
principio** y con su nombre entero: `-Path` (el proyecto), `-Version` (la linea de PHP)
y `-ConProxy`. No son parametros de PowerShell a proposito: PowerShell acepta
abreviaturas, y el `-v` (mas detalle) de artisan o de Symfony se lo habria quedado como
`-Version`. Para pasarle al framework algo que se llame igual, va detras de `--`.

Antes de empezar comprueba lo que haria fallar al framework con un error poco claro: sin
`vendor\` no arranca (te dice que prepares las dependencias, opcion 82), y a un Laravel
sin `.env` le recuerda copiar el `.env.example` y generar la clave (`key:generate`).

**El proxy.** Por defecto la app no recibe el proxy de la empresa: casi ningun comando de
consola sale a internet, y con `HTTP_PROXY` puesto hasta sus llamadas a `localhost`
irian al proxy. Para los que si salen, **`-ConProxy`**: le pasa `HTTP_PROXY` y
`HTTPS_PROXY`, con `NO_PROXY` para lo de esta maquina y lo que ya tuvieras (ver "El
proxy de la empresa"). Los certificados de la empresa
ya los tiene: van en el `php.ini` del kit.

## Los scripts de Composer (composer run)

Menu, opcion **87**, o `Start-PhpScript.bat`. Los `scripts` del `composer.json` del
proyecto (`test`, `lint`, `dev`...):

```powershell
.\bin\start\Start-PhpScript.bat                          cuales hay y que hace cada uno
.\bin\start\Start-PhpScript.bat test
.\bin\start\Start-PhpScript.bat test --filter=Factura    lo de detras, se le pasa al script
.\bin\start\Start-PhpScript.bat -Path C:\proyectos\tienda dev
```

Sin nombre, ensena los scripts con su descripcion (la de `scripts-descriptions`) o lo
que lanzan, y aparte los que Composer lanza solo al instalar o actualizar
(`post-autoload-dump`...). Con un nombre lo lanza con `composer run-script`, con el
Composer del kit y **el PHP que pide el proyecto**, desde su carpeta, y sale con el
codigo del script. Un nombre que no esta (Composer distingue mayusculas) lo dice y
ensena la lista.

- **Sin el limite de tiempo de Composer**: por defecto corta a los 5 minutos lo que
  lanza un script, y un servidor o un "watch" (`composer run dev`) se cortaba.
- **Con el entorno del kit**: su cache de Composer, la CA de la empresa y el proxy, con
  `NO_PROXY` para lo de esta maquina (sumado al tuyo, ver "El proxy de la empresa"): un
  script que arranca un servidor local no manda al proxy las llamadas a `localhost`.
  Preparar (82) y revisar (83) usan el mismo entorno.
- Un script que llama a `php` a secas (no `@php`) usa tambien el PHP del proyecto: va
  el primero del PATH mientras dura.
- **Con Node, si el script la necesita**: ver "Node para npm y npx" justo debajo.

Los argumentos funcionan como en la consola del framework (86): las opciones del kit
(`-Path`, `-Version`) solo al principio, lo demas para el script, y `--` para separar.

### Node para npm y npx (81, 86 y 87)

El `composer run dev` de Laravel lanza `npm run dev` (Vite), y los instaladores como
Breeze o Jetstream lanzan `npm install`. Sin Node en el PATH fallan con un "npm no se
reconoce". Por eso el shell de PHP (81), la consola del framework (86) y los scripts de
Composer (87) ponen una **Node del kit** (la de `Setup-NodeEnv`) al principio del PATH
mientras duran, con la CA de la empresa para npm (como el shell de Node). Lo dicen en
una linea:

```
Node del kit en el PATH: node-22 (para npm y npx).
```

- **Cual**: la que pide el proyecto (`.nvmrc`, `.node-version` o `engines.node` de su
  `package.json`) si esta instalada; si no pide ninguna, la mas alta. El shell (81) no
  es de un proyecto: la mas alta.
- **Si la que pide no esta**, pone la mas alta y avisa de como instalar la otra
  (`Setup-NodeEnv.bat -NodeVersion 20`).
- **Si ya tienes un `node` en el PATH** (uno tuyo), no toca nada: manda el tuyo.
- **Si el kit no tiene ninguna Node** y el proyecto tiene `package.json`, avisa de que un
  script que llame a npm fallara y de como instalarla.

## El registro del proyecto, en vivo (92)

Menu, opcion **92**, o `Start-PhpLog.bat`. Lo que la app escribe en su registro (log)
mientras la pruebas: el error que acaba de dar una pagina, sin ir a buscar el archivo.

```powershell
.\bin\start\Start-PhpLog.bat                          el del proyecto de la carpeta actual
.\bin\start\Start-PhpLog.bat -Path C:\proyectos\tienda -Nivel warning
.\bin\start\Start-PhpLog.bat -Archivo C:\proyectos\tienda\storage\logs\worker.log
.\bin\start\Start-PhpLog.bat -SinSeguir                las ultimas lineas, y termina
```

- **Cual**: el del framework, el `.log` que se escribio el ultimo de su carpeta:
  `storage\logs` (Laravel), `var\log` (Symfony), `writable\logs` (CodeIgniter 4), `logs`
  (CakePHP) o `runtime\logs` (Yii 2). Si todavia no hay ninguno, espera a que aparezca.
- Ensena las ultimas 30 lineas (`-Lineas`) y **se queda mirando lo que llega**, hasta
  Ctrl+C (en el menu, vuelve al menu).
- **Los errores en rojo, los avisos en amarillo.** De la traza de una excepcion, las
  lineas seguidas de `vendor\` se resumen en una ("... 14 linea(s) de vendor\"): queda
  a la vista por donde paso tu codigo. Con `-Completo`, enteras.
- **`-Nivel warning`** (en el menu, "solo avisos y errores"): lo de debajo no sale, ni
  su traza. Tambien `info`, `notice` o `error`.
- **Un archivo por dia** (el canal `daily` de Laravel, CodeIgniter): cuando empieza uno
  nuevo, pasa a el solo y lo dice.
- **No bloquea el archivo**: la app sigue escribiendo y se puede borrar o vaciar mientras
  tanto (si se vacia, sigue desde el principio).
## La base de datos: MariaDB portable (93 y 94)

Menu, opcion **93** (instalarla) y **94** (arrancarla, pararla, crear la base de un
proyecto), o `Setup-MariaDB.bat` y `Start-MariaDB.bat`. Sin admin y sin servicio de
Windows: un MariaDB para tus proyectos que se arranca cuando lo necesitas.

```powershell
.\bin\setup\Setup-MariaDB.bat                         la LTS mas reciente
.\bin\start\Start-MariaDB.bat                         arrancarla y ver que bases hay
.\bin\start\Start-MariaDB.bat -CrearBase -Path C:\proyectos\tienda
.\bin\start\Start-MariaDB.bat -Consola -Nombre tienda
.\bin\start\Start-MariaDB.bat -Exportar -Path C:\proyectos\tienda          copiarla a un .sql
.\bin\start\Start-MariaDB.bat -Importar D:\volcado.sql -Path C:\proyectos\tienda
.\bin\start\Start-MariaDB.bat -Parar
```

- **Que instala**: la ultima LTS de mariadb.org (o la linea de `-Version`), contra el
  SHA-256 que publica su API, en `MariaDB\mariadb-X.Y` de la carpeta de trabajo.
- **Los datos, aparte**: en `%LOCALAPPDATA%\CriisDevKit\mariadb-datos`, no en la carpeta
  de trabajo, que puede estar en OneDrive (una base de datos abierta que se sincroniza
  se corrompe). Quitar los programas (`Setup-MariaDB.bat -Quitar`) no los toca, ni
  `Doctor-Env.bat -Fix` al liberar espacio. Desinstalar todo (`Uninstall-Env.bat
  -Everything`) pregunta por ellos aparte, y con MariaDB en marcha ni pregunta.
- **Solo en 127.0.0.1**, puerto 3306 (o el siguiente libre si ya hay otro MySQL): no se
  ve desde la red y no salta el aviso del firewall. Sigue en marcha aunque cierres la
  consola, hasta `-Parar`. Para que no se olvide: la pantalla principal del menu la
  ensena como `mariadb 11.8 (en marcha)`, y al salir del menu con la `q` lo dice y
  pregunta si pararla (con "no" por defecto).
- **La clave de root** se genera al prepararla y se guarda en `cliente.cnf`, en la
  carpeta de los datos: el kit nunca la pone en la linea de comandos.
- **`-CrearBase`**: la base del proyecto (`utf8mb4`) con el nombre de su carpeta (o
  `-Nombre`) y **un usuario solo para ella**, con una clave al azar; activa `pdo_mysql`
  en el PHP del kit si no la tenia (uno instalado con una version anterior del kit), y
  dice lo que va en el `.env`:

```
DB_CONNECTION=mysql
DB_HOST=127.0.0.1
DB_PORT=3306
DB_DATABASE=tienda
DB_USERNAME=tienda
DB_PASSWORD=...
```

  (y el `DATABASE_URL` de Symfony). La clave no se guarda en el kit: apuntala en el
  `.env`. Si la base ya existia, no la cambia; con `-NuevaClave`, una nueva.
- **`-EscribirEnv`** (en el menu, la 94 con `b` lo pregunta, con "si" por defecto): en
  vez de solo ensenarla, **escribe la conexion con su clave** en el proyecto. En un
  Laravel, en su `.env`: las lineas `DB_*` que ya tenga se cambian y las que trae
  comentadas (Laravel 11 viene con SQLite y las de MySQL con `#`) se descomentan; si
  aun no tiene `.env`, lo hace desde `.env.example` y te recuerda generar su clave
  (`key:generate`, con la 86). En un Symfony, `DATABASE_URL` en su `.env.local` (el
  `.env` se sube al repositorio; el `.env.local`, no). Antes guarda una copia del que
  habia **fuera del proyecto**, en `%LOCALAPPDATA%\CriisDevKit\env-copias`: lleva
  claves, y una copia junto al `.env` acabaria subida al repositorio sin querer. Con
  otro framework, ensena las lineas para ponerlas a mano. Si el usuario ya existia, su
  clave no se sabe: `-NuevaClave -EscribirEnv`. Probado con MariaDB 11.8 de verdad: con
  lo que deja en el `.env` se entra a la base como su usuario.
- **`-Exportar`** (en el menu, la 94 con `e`): copia la base de un proyecto a un `.sql`
  (`mariadb-dump`: sus tablas con sus datos, vistas, rutinas y eventos, de una vez y sin
  parar nada), en `Descargas\CriisDevKit-MariaDB` o en `-Archivo`. Sin `CREATE
  DATABASE`: se carga en la base que se quiera, aqui o en otro equipo.
- **`-Importar archivo.sql`** (la 94 con `i`): carga un `.sql` en la base de un proyecto
  -un volcado que te pasan, o una copia de `-Exportar`-. La base tiene que existir
  (`-CrearBase`). **Si ya tiene tablas, antes guarda una copia de como estaba** (un
  volcado suele traer `DROP TABLE`), en `%LOCALAPPDATA%\CriisDevKit\mariadb-copias`
  (las 10 ultimas de cada base); si el `.sql` falla a medias, dice el error de MariaDB y
  el comando para dejarla como estaba. Un `.sql` guardado con el Bloc de notas (con BOM)
  vale igual. Si el `.sql` trae su propio `USE otra_base`, se carga en esa.
- Probado con MariaDB 11.8 de verdad: exportar con tildes y enes, estropear los datos,
  importar la copia (vuelven, y queda la de antes), un `.sql` con BOM, uno con un error
  y una base que no existe.
- **Actualizarla**: `Setup-MariaDB.bat -Version 12.3` (o `-Force` para la ultima de la
  misma linea). Al arrancar con la nueva, `Start-MariaDB` pone los datos al dia
  (`mariadb-upgrade`). Con una MariaDB mas vieja que los datos no arranca: no los
  entenderia, y lo dice.
- Probado de punta a punta: instalar la 11.8, crear la base de un proyecto, conectar
  desde PHP, actualizar a la 12.3 (con su `mariadb-upgrade`), cambiar la clave, negarse
  a abrir los datos con la 11.8, y quitarla dejando los datos.
## Depurar con Xdebug en VS Code

Menu, opcion **85**, o `Start-PhpDebug.bat`. Deja listo el depurar paso a paso:

```powershell
.\bin\start\Start-PhpDebug.bat -Path C:\proyectos\mi-api
```

Baja de xdebug.org la DLL de **Xdebug** que encaja con la build del PHP del kit (linea,
compilador, NTS, arquitectura), **verificada por SHA-256**; la activa en el `php.ini` en
modo debug (puerto **9003**) y escribe un `.vscode\launch.json` de "Listen for Xdebug"
en el proyecto. Ademas **instala sola la extension "PHP Debug"** en el VS Code que usas
(se prefiere el del equipo; si no hay, el portable del kit), con el proxy de la empresa;
si no puede, te lo dice. Despues, en VS Code: pon un breakpoint y pulsa **F5**; lanza tu
PHP (p. ej. el servidor de la opcion 84) y el breakpoint parara. Si ya habia un
`launch.json`, no lo toca.

Si VS Code abre el proyecto en **Modo restringido**, la depuracion no funciona. El kit
te dice una vez que carpeta confiar (la que contiene tus proyectos) para que no vuelva a
pasar, sin tocar la seguridad de tu VS Code; si ya se abrio restringido:
`Ctrl+Shift+P` > *Workspaces: Manage Workspace Trust* > *Trust*.

`Doctor` lo resume en su seccion *Depuracion (VS Code)*: que VS Code se usaria, si ya
tiene "PHP Debug" y, si es el portable del kit, si sigue en Modo restringido (`-Fix` lo
quita). La extension se instala sola la primera vez que depuras, no con `-Fix`.

**Donde Xdebug solo estorba, se apaga.** Con Xdebug activo, cada `php` intenta conectar
con VS Code al arrancar (y, si no esta escuchando, avisa de que no pudo), y todo va mas
lento. Por eso las pruebas (88), el lint (89, que lanza un `php` por archivo), el
analisis (90) y el estilo (91) lo apagan mientras duran (`XDEBUG_MODE=off`, que manda
sobre el `php.ini`), y lo dicen en una linea. El servidor (84), la consola (86) y los
scripts de Composer (87) lo dejan como esta: ahi si se depura.

Para **depurar las pruebas** con un breakpoint, pon tu el modo en una consola y lanzalas
desde ella; si `XDEBUG_MODE` ya esta puesto, el kit no lo toca:

```bat
set XDEBUG_MODE=debug
.\bin\start\Start-PhpTest.bat -Path C:\proyectos\mi-api
```

**Cuando acabes de depurar**, apagalo sin quitarlo (el `Doctor` te lo recuerda):

```powershell
.\bin\start\Start-PhpDebug.bat -Apagar -Version 8.4
```

Deja `xdebug.mode=off` en el `php.ini` de ese PHP: la DLL sigue, y el servidor, la
consola y Composer vuelven a ir a su velocidad, sin el aviso "Time-out connecting to
debugging client" en cada `php`. Volver a pasar por la 85 lo enciende otra vez.
Comprobado con PHP 8.4.28 y Xdebug 3.5.3.

## Servidor web de desarrollo

Menu, opcion **84**, o `Start-PhpServer.bat`. Levanta el servidor embebido de PHP
(`php -S`) sobre un proyecto, para verlo en el navegador sin montar Apache ni Nginx:

```powershell
.\bin\start\Start-PhpServer.bat                    sirve la carpeta actual en :8000
.\bin\start\Start-PhpServer.bat -Path C:\proyectos\mi-api -Puerto 8080
```

Si el proyecto tiene una carpeta `public` (Laravel, Symfony, Slim), sirve esa; si no,
la raiz. Usa el PHP del kit con su `php.ini` (extensiones y CA). Escucha en
`127.0.0.1` (solo este equipo); con `-Direccion 0.0.0.0` se ve desde otros equipos de
la red. Se para con **Ctrl+C**. Es un servidor **de desarrollo**: atiende de uno en
uno y no vale para produccion.

Si el puerto esta ocupado, usa el **siguiente libre** en vez de fallar al arrancar
(`Get-PuertoLibre`/`Test-PuertoOcupado`), y al empezar **abre el navegador** solo en la
URL (`-SinNavegador` para no abrirlo).

### Apps hechas para Apache: su `.htaccess`

`php -S` **no lee el `.htaccess`**. Una app hecha para Apache (Phalcon, Slim, un
framework propio) manda todo a `index.php` con una regla de `mod_rewrite`, y sin ella
cada ruta da 404; peor, el servidor sirve lo que el `.htaccess` escondia: el
`config.json` con la clave de la base, el `.env`, el `.git`. Si el proyecto tiene
`.htaccess`, el kit lo lee al arrancar (`Get-PhpHtaccess`) y su router
(`lib\php\servidor-router.php`) hace en cada peticion lo que haria Apache:

| Del `.htaccess` | Lo que hace el kit |
|---|---|
| `RewriteRule ^((?s).*)$ index.php?_url=/$1 [QSA,L]` (Phalcon) | lo que no es un archivo va a `index.php` con `_url=/<ruta>` y la consulta original detras (`QSA`); `SCRIPT_NAME` y `PHP_SELF` son `/index.php`, sin `PATH_INFO`, y corre en su carpeta (los `require './...'` funcionan) |
| `RewriteRule ^ index.php [L]` con `!-d` (Laravel), `%{ENV:BASE}/index.php` (Symfony), `[NC]`, un patron negado (`!\.css$`) | igual, con su patron, sin consulta, y sin tocar las carpetas que existen si lleva `!-d` |
| `<FilesMatch "...">` o `<Files "...">` con `RedirectMatch 404`, `Require all denied` o `Deny from all` | esos archivos dan **404** |
| `SetEnv NOMBRE valor` | la variable, en `getenv()` y en `$_SERVER` |
| `php_value` / `php_flag` | `-d nombre=valor` al arrancar `php -S`, solo para ese servidor |
| `RewriteRule .* - [E=HTTP_AUTHORIZATION:...]` | nada: `php -S` ya pasa la cabecera `Authorization` |

Lo que existe se sirve siempre tal cual (es el `RewriteCond %{REQUEST_FILENAME} !-f` que
llevan todos). Y, haya `.htaccess` o no, el router **nunca sirve nada que empiece por
punto** (`.git`, `.env`, el propio `.htaccess`; `.well-known` si). Para saber como se
llama de verdad lo pedido usa `realpath()`: en Windows `Config.JSON` y `CONFIG~1.JSO` son
el mismo `config.json`, y `config.json::$DATA` es su contenido; `php -S` a secas los
sirve los tres (comprobado con PHP 8.3).

Al arrancar dice que imita y que no (una redireccion `[R=301]`, `Header`...):

```
.htaccess: php -S no lo lee; el kit hace lo que haria Apache:
           - lo que no es un archivo va a index.php?_url=/$1  (^((?s).*)$)
           - no sirve (404) los archivos que encajan con: (\.(bak|config|ini|log|json)|~)$
           - no sirve nada que empiece por punto (.git, .env, el propio .htaccess)
           - no se imita: Header
```

Un `404` del router sale tambien en la consola del servidor (`[kit] /config.json: 404,
el .htaccess no deja servirlo`). Con `-SinHtaccess`, `php -S` tal cual.

### Varios servicios a la vez: un sistema (99)

Un sistema hecho de varios proyectos (las APIs que usa un mismo frontal, cada una en su
puerto) se levantaba de uno en uno con la 84. Menu, opcion **99**, o
`Start-PhpServicios.bat`: se apunta cada proyecto **una vez** con su puerto y despues se
levantan **todos de golpe**, cada uno en su ventana:

```powershell
.\bin\start\Start-PhpServicios.bat -Agregar -Path C:\proyectos\api-uno -Puerto 8081
.\bin\start\Start-PhpServicios.bat -Agregar -Path C:\proyectos\api-dos -Puerto 8082
.\bin\start\Start-PhpServicios.bat                 levantarlos todos
.\bin\start\Start-PhpServicios.bat -Lista          cuales hay, con que PHP, y cuales estan en marcha
.\bin\start\Start-PhpServicios.bat -Estado         todo de cada uno (abajo): vendor, repositorios, conexiones...
.\bin\start\Start-PhpServicios.bat -Parar          pararlos
.\bin\start\Start-PhpServicios.bat -Reiniciar -Path api-uno    reiniciar solo ese (99 y r, o "r api-uno")
```

Cada ventana es la **84 de siempre** (`Start-PhpServer`), asi que cada servicio va con
**su** PHP (el fijado con la 96 o el que pide su `composer.json`: uno en 7.4 y otro en
8.2 a la vez, sin problema), sus variables de entorno (97) y su `.htaccess`. La ventana
lleva en el titulo el puerto y el proyecto, para distinguirlas. Antes de abrir nada dice
de cada uno con que PHP ira (de la interfaz, "archivos estaticos": el servidor de PHP la
sirve tal cual y su version no cuenta), y si su puerto ya esta ocupado (ya levantado: no
se abre otra vez) o su carpeta ya no existe. Pon el **puerto de produccion** de cada
uno, si lo sabes: asi el frontal no cambia.

Despues de abrir las ventanas **espera a que cada uno responda** (15 s como mucho entre
todos) y lo dice: abrir la ventana no es que arranque. El que no responde cuenta como
fallo (el comando sale con 1), y su ventana se queda abierta con el porque.

**Cuando hace falta reiniciar** (y cuando no). El codigo PHP, el `config.json`, los
archivos nuevos o borrados y los de la interfaz se leen **en cada peticion**: basta con
recargar el navegador (el kit no enciende opcache). Lo que se lee **al arrancar** si pide
reiniciar: las variables de la 97, el `.htaccess`, y su PHP o sus extensiones (95, 96).
Para eso, **uno solo**, sin bajar los demas: la 99 y `r` (o `r` y su nombre: `r api-uno`;
vale su numero en la lista, su puerto, su carpeta o un trozo de su nombre que solo lleve
uno). Lo para (su `php -S` y su ventana, y la de antes si lo habias parado con Ctrl+C,
que se queda abierta), espera a que suelte el puerto, lo vuelve a levantar **sin abrir
otra vez el navegador** y espera a que responda: unos 3 s. Los demas ni se enteran. Si
estaba parado, solo lo levanta; si su puerto es de otro programa, no lo toca.

`-Parar` cierra solo los `php -S` **del kit** que escuchan en esos puertos (y su
ventana); un PHP de otro sitio en ese puerto no se toca. La lista se guarda en el kit
(`%LOCALAPPDATA%\CriisDevKit\php-servicios.txt`), no en los proyectos; puede haber varios
sistemas (`-Sistema <nombre>`), y si solo hay uno no hace falta decirlo.

**La interfaz del sistema** (la web que llama a esas APIs: unos archivos HTML, JS y CSS
que se sirven tal cual, como la carpeta compilada `dist` de una app de AngularJS) se
apunta igual, con `-Interfaz` (en el menu, la 99, `a`, y "si" a "es la interfaz"):

```powershell
.\bin\start\Start-PhpServicios.bat -Agregar -Path C:\proyectos\web\dist -Puerto 8000 -Interfaz
.\bin\start\Start-PhpServicios.bat -Desapuntar     la interfaz como estaba (99 y d)
```

Su configuracion suele llamar a cada API en su servidor (`http://10.0.0.5:8081/api/`).
Al levantarlos, el kit busca en sus `.js` y `.json` (sin sus librerias, y sin lo
comentado) las direcciones **cuyo puerto es el de una API de este sistema** y ensena el
cambio de cada una a `http://127.0.0.1:<puerto>`; pregunta y, si dices que si, lo hace
con una copia (como la 83) que `-Desapuntar` vuelve a poner. Las demas direcciones (las
APIs que no tienes en tu equipo) siguen yendo a su servidor. Por eso conviene dar a cada
API **su puerto de produccion**: lo unico que cambia es el servidor. La interfaz se abre
en el navegador; las APIs, no. No subas ese cambio: git lo vera.

**Las demas APIs, a otro servidor.** La primera vez, la 99 pregunta a que servidor van
las APIs de la interfaz que no estan en tu equipo, agrupadas por el servidor al que
llaman ahora ("Las demas APIs de la interfaz (71 direcciones) van a 10.0.0.5. A que
servidor? [Intro = ese mismo]"). Si das otro (un nombre o una IP), sus direcciones
pasan a el, con su mismo puerto, en el mismo cambio que ensena y pregunta. Se recuerda;
para cambiarlo: la 99 y `s` (`-CambiarServidor`). `-Desapuntar` deshace todo.

Comprobado con una interfaz de verdad (AngularJS compilada, unas 50 APIs en su
configuracion): cambia solo las 3 de este equipo, y el servidor del kit la sirve entera.

**El estado del sistema, todo junto** (la 99 y `e`, o `-Estado`). Lo que se sabe de cada
servicio estaba repartido entre la 82, la 83, la 97, la 98 y la 99; aqui sale junto, y
cada cosa dice con que opcion se arregla. No cambia nada:

```
  :8081   C:\proyectos\api-uno
         PHP 8.4.1, el que pide su composer.json (^8.1).
         Levantado (php -S del kit).
         vendor NO coincide con su composer.lock: le faltan 1 (acme/dos). Vuelve a instalar con la 82.
         Repositorio repo.ejemplo.com responde.
         Conexiones sin datos en su config.json: db (password). La 97 y b.
  :8000   C:\proyectos\web\dist  [interfaz]
         Archivos estaticos (el servidor de PHP los sirve tal cual).
         Parado.
         1 direcciones de tus APIs de este equipo aun van a su servidor: al levantarla, la 99 las cambia.
         Las demas APIs (47 direcciones) van a 10.0.0.5.
```

- **Su PHP** y por que ese (el fijado con la 96, el que pide su `composer.json` o el mas
  reciente), y si esta **levantado**: por el kit, o su puerto lo usa otro programa (y la
  99 no podria levantarlo ahi).
- **Su `vendor`**, contra su `composer.lock`: si le faltan paquetes o tiene otra version
  (alguien actualizo el `composer.lock` y aqui no se volvio a instalar: la 82).
- **Sus repositorios privados**, probados como la 98 `p`: si responden y si tu credencial
  vale. Va a la red; cada repositorio se prueba una vez aunque lo usen varias APIs.
- **Sus conexiones** a base de datos: las que su codigo usa y su `config.json` no tiene, y
  las que estan sin datos (la 97 y `b`). Y **lo demas que lee de su `config.json`**, si
  no encaja (abajo, en la 97 `b`): en rojo lo que tiene con otra forma, en amarillo lo que
  no tiene.
- **Codigo adaptado por el kit** que sigue sin deshacer (la 83 en una API, la 99 en la
  interfaz): para no subirlo sin querer.
- De **la interfaz**: cuantas direcciones van ya a este equipo, cuantas de tus APIs aun
  van a su servidor y a que servidor van las demas (y a cual pasaran, si se lo dijiste a
  la 99).

## Variables de entorno de un proyecto (97)

Menu, opcion **97**, o `Set-PhpVariables.bat`. Una app que lee su configuracion con
`getenv()` (la ruta de su `config.json`, la cadena de la base, una clave) la espera del
servidor: el `SetEnv` de Apache, el `-e` de Docker. Aqui se guardan **por proyecto** y se
las ponen el servidor (84), la consola del framework (86), los scripts de Composer (87) y
las pruebas (88), solo a ellos: el entorno de tu usuario no cambia.

```powershell
.\bin\env\Set-PhpVariables.bat -Path C:\proyectos\mi-api -Nombre APP_CONFIG -Valor C:\config\mi-api.json
.\bin\env\Set-PhpVariables.bat -Path C:\proyectos\mi-api -Nombre APP_CONFIG -DesdeArchivo C:\config\mi-api.json
.\bin\env\Set-PhpVariables.bat -Path C:\proyectos\mi-api -Nombre DB_PASSWORD     la pregunta, sin que se vea
.\bin\env\Set-PhpVariables.bat -Path C:\proyectos\mi-api                         las suyas
.\bin\env\Set-PhpVariables.bat -Path C:\proyectos\mi-api -Nombre APP_CONFIG -Quitar
.\bin\env\Set-PhpVariables.bat -Lista
```

- Se guardan en el kit (`%LOCALAPPDATA%\CriisDevKit\php-variables.txt`), **nunca en el
  proyecto**: en su repositorio no entra nada.
- Las que son **claves** (su nombre lleva `PASSWORD`, `SECRET`, `TOKEN`, `KEY`, `PASS`...,
  o su valor es una URL con usuario y clave, `pgsql://usuario:clave@...`) van **cifradas
  con tu cuenta de Windows** (DPAPI: solo tu usuario, en este equipo, las descifra) y
  nunca se ensenan; sin `-Valor`, se preguntan sin que se vea lo que escribes. `-Secreta`
  (en el menu, `c NOMBRE`) cifra cualquier otra.
- **Desde un archivo** (`-DesdeArchivo`, o `@ruta` cuando la pregunta): para una variable
  que es **la configuracion entera en JSON** (hay frameworks que la leen asi de una
  variable). Un `config.json` va en varias lineas y una variable de entorno en una: pegado
  en la pregunta, la consola solo leia la primera. El kit lo deja en una linea **sin
  cambiar nada** de dentro de sus cadenas, y si lleva claves dentro (`"password":`,
  `Password=` de una cadena de conexion) lo guarda **cifrado**, aunque el nombre de la
  variable no lo parezca. Al ensenar las guardadas, un valor largo sale recortado.
  Comprobado con PHP 8.3: la app lo lee entero con `getenv()` y `json_decode`.
- Al arrancar, cada comando dice **cuales** pone (`Variables del proyecto (97):
  APP_CONFIG, DB_PASSWORD`), nunca sus valores.
- En el servidor, las guardadas mandan sobre las `SetEnv` del `.htaccess` (que son las de
  serie del repositorio), y tambien van a `$_SERVER`, como con `SetEnv`.
- Si apuntas una ruta que no existe, lo avisa: la app no la encontrara.

### Las conexiones a base de datos de su config.json (97, b)

Una API que lee sus conexiones de un `config.json` en su raiz (una seccion por base:
`"db": { "host": ..., "port": ..., "dbname": ..., "username": ..., "password": ... }`)
tiene que llevarlas rellenas para arrancar en tu equipo, y el del repositorio suele
venir vacio. En la 97, con su carpeta, `b`:

```powershell
.\bin\env\Set-PhpVariables.bat -Path C:\proyectos\mi-api -Conexiones
.\bin\env\Set-PhpVariables.bat -Path C:\proyectos\mi-api -Conexiones -Deshacer
```

- Encuentra sus conexiones (las secciones con `dbname`, `username` o `password`) y,
  de cada una, **pregunta** sus campos: servidor, puerto, base, usuario y clave. Intro
  deja lo que tiene (o lo que contestaste la ultima vez); la clave **no se ve** al
  escribirla.
- Si su codigo usa como conexion una seccion que su `config.json` no tiene (lee sus
  campos, `$config->db->dbname`, o se la pasa entera a un adaptador de base de datos),
  la ofrece **crear**, con esos cinco campos. Lo demas que lea (`$config->apiUrl`) no
  es una conexion y no se ofrece. Tambien la ve a traves de una variable
  (`$cfg = $config->db;` y despues `$cfg->host`).
- **Lo demas que lee su codigo** de su `config.json` (una URL, un texto) no se pregunta:
  se dice, con el archivo y la linea donde lo lee, para cambiarlo a mano.
  - En **rojo**, lo que tiene con otra forma, porque asi la API falla en esa linea: una
    conexion (con `dbname`, `username` o `password`) donde su codigo espera un valor
    (`$uri = $di->get('config')->urlServicio;` y `new SoapClient($uri)`: "must be of type
    ?string, stdClass given"), o un texto donde lee campos. La primera es como la 97 `b`
    de antes del 17/12/2026 creaba lo que no era una conexion: esa ya **no se toma por
    conexion** ni se pregunta; pon en su sitio su valor.
  - En **amarillo**, lo que lee y no tiene, salvo lo que mira con `isset()`, `empty()`
    o `??` (cuenta con que falte).
  - Lo dicen igual la 83, la 99 (`-Estado`, y al levantarlos) y aqui. Sin `config.json`
    no se compara: puede leer su configuracion de otro sitio.
- Lo que contestas **se recuerda** (en `%LOCALAPPDATA%\CriisDevKit\php-conexiones.txt`,
  las claves **cifradas** con tu cuenta de Windows): si un `git pull` le vuelve a dejar
  el `config.json` vacio, la proxima vez basta con Intro.
- Antes de escribir, ensena que cambia (**nunca las claves**: "cambiada"), dice si el
  **servidor de cada una contesta** en su puerto (el de la seccion, el que lleve el host,
  `srv,1433`, o los de los tipos de base que usa su codigo: 5432, 1433, 3306) y pregunta.
  Solo eso: **el usuario y la clave no se prueban** (habria que saber el tipo de cada base
  y su DSN entero). Si no contesta, avisa; escribirlo lo decides tu.
  Escribe con una **copia** de antes (fuera del proyecto, en
  `%LOCALAPPDATA%\CriisDevKit\conexiones-copias`: lleva claves, y al desinstalar se
  pregunta aparte); `b d` lo deja como estaba (si no tenia `config.json`, quita el que
  le hizo el kit). Si solo cambian valores, cambian en su
  sitio y lo demas queda igual; si hay que crear secciones, el archivo se reescribe
  entero, ordenado.
- **No subas ese `config.json`**: lleva tus claves.
- La 99, al levantarlos, avisa de los que tienen conexiones sin datos o les falta una
  seccion que lee su codigo, y de lo demas de su `config.json` que no encaja.

## Si algo falla

- **Composer no se fia del HTTPS ("SSL certificate problem"):** falta la CA. En la red
  del trabajo, guardala con la opcion de la CA de la empresa y vuelve a pasar por la 80.
- **"openssl extension is required":** el `php.ini` no se cargo; comprueba que abres el
  shell del kit (que lo pone), o reinstala con la opcion 80.
- **"could not find driver":** a ese PHP le faltan las extensiones de las bases de
  datos. Vuelve a pasar por la 80, o Diagnostico y reparar (31).
- **"Module mysqli is already loaded" en cada comando:** el `php.ini` la tiene activada
  dos veces. Diagnostico y reparar (31), o vuelve a pasar por la 80.
- **No descarga (proxy):** el kit usa el proxy que tengas configurado; si pide usuario y
  clave, ponlo en `HTTPS_PROXY` antes de instalar.
- **"curl error 35 ... unexpected eof" con un repositorio privado:** el servidor corta
  la conexion antes de empezar; suele ser que tu usuario no tiene acceso a el (o ya no
  existe), aunque `Test-NetConnection` diga que el puerto responde (un tunel de acceso
  privado lo acepta en tu propio equipo). Si tienes la carpeta `vendor` de otro equipo:
  la 82 con `-Copia` (ver "Sin acceso a un repositorio privado").
- **"affected by security advisories":** Composer no instala esas versiones; la 82
  pregunta si instalarlas igual (ver "Avisos de seguridad").

## Quitarlo

```powershell
.\bin\setup\Setup-PhpEnv.bat -Quitar
```

Borra la carpeta `Php` y quita sus rutas del PATH. Es lo mismo que la opcion 38 con
`php` (o `Uninstall-Env.bat -Runtime Php`); desinstalar todo (`-Everything`) tambien lo
quita, y los programas de MariaDB, y pregunta aparte por tus bases.
