<?php
/*
 * Router del kit para el servidor de desarrollo de PHP (php -S). Lo pone
 * Start-PhpServer (opcion 84) cuando el proyecto tiene .htaccess o variables
 * de entorno guardadas (opcion 97). php -S no lee el .htaccess: esto hace, en
 * cada peticion, lo que haria Apache con el.
 *
 *   - Lo que existe se sirve tal cual (el "RewriteCond %{REQUEST_FILENAME} !-f"
 *     de siempre); lo demas va al front controller de su RewriteRule, con su
 *     consulta (_url=/<ruta>) y, si lleva QSA, la original detras.
 *   - Los archivos que su <FilesMatch> no deja servir dan 404. Y nunca se sirve
 *     nada que empiece por punto (.git, .env, el propio .htaccess).
 *   - Las variables del proyecto, y las de SetEnv, tambien en $_SERVER (como
 *     las deja SetEnv); getenv() ya las ve, porque son del proceso.
 *
 * Que hacer lo decide el kit al leer el .htaccess (Get-PhpHtaccess) y llega en
 * la variable CRIISDEVKIT_SERVIDOR (JSON). Aqui no se lee ningun archivo.
 *
 * Para saber si existe y como se llama de verdad se usa realpath(): en Windows,
 * "Config.JSON" y "CONFIG~1.JSO" son el mismo config.json, y php -S los sirve.
 * Con ':' ni se mira el disco: "config.json::$DATA" es su contenido, y php -S
 * tambien lo sirve. Comprobado con PHP 8.3.
 *
 * La app se ejecuta aqui mismo, en el ambito global, como si fuera el script
 * pedido. Por eso todo lo de aqui empieza por $__kit y se borra antes.
 */

$__kitCfg = json_decode((string) getenv('CRIISDEVKIT_SERVIDOR'), true);
if (!is_array($__kitCfg)) {
    $__kitCfg = array();
}

foreach ((isset($__kitCfg['variables']) ? (array) $__kitCfg['variables'] : array()) as $__kitN) {
    $__kitV = getenv((string) $__kitN);
    if ($__kitV !== false) {
        $_SERVER[(string) $__kitN] = $__kitV;
    }
}

// La ruta pedida sin la consulta, decodificada (como la compara Apache).
$__kitRuta = (string) $_SERVER['REQUEST_URI'];
$__kitQ = strpos($__kitRuta, '?');
if ($__kitQ !== false) {
    $__kitRuta = substr($__kitRuta, 0, $__kitQ);
}
$__kitRuta = rawurldecode($__kitRuta);
$__kitRaiz = realpath((string) $_SERVER['DOCUMENT_ROOT']);
if ($__kitRaiz === false) {
    $__kitRaiz = rtrim((string) $_SERVER['DOCUMENT_ROOT'], '/\\');
}

$__kitRaro = strpos($__kitRuta, ':') !== false || strpos($__kitRuta, "\0") !== false;
$__kitReal = $__kitRaro ? false : realpath($__kitRaiz . $__kitRuta);
if ($__kitReal !== false && strncasecmp($__kitReal, $__kitRaiz, strlen($__kitRaiz)) !== 0) {
    $__kitReal = false;
}

if ($__kitReal !== false) {
    $__kitNo = '';
    foreach (preg_split('~[\\\\/]+~', substr($__kitReal, strlen($__kitRaiz)), -1, PREG_SPLIT_NO_EMPTY) as $__kitP) {
        if ($__kitP[0] === '.' && strcasecmp($__kitP, '.well-known') !== 0) {
            $__kitNo = 'empieza por punto';
        }
    }
    // Su <FilesMatch>, sin distinguir mayusculas: en Windows un DATOS.JSON tambien es un .json.
    if ($__kitNo === '' && is_file($__kitReal) && !empty($__kitCfg['bloqueo'])
        && preg_match("\x01" . $__kitCfg['bloqueo'] . "\x01i", basename($__kitReal)) === 1) {
        $__kitNo = 'el .htaccess no deja servirlo';
    }
    if ($__kitNo !== '') {
        file_put_contents('php://stderr', '[kit] ' . $__kitRuta . ': 404, ' . $__kitNo . "\n");
        http_response_code(404);
        header('Content-Type: text/plain; charset=utf-8');
        echo "Not Found\n";
        return true;
    }
    if (is_file($__kitReal)) {
        // Lo sirve php -S en esta misma peticion: que no vea nada de aqui.
        unset($__kitCfg, $__kitN, $__kitV, $__kitRuta, $__kitQ, $__kitRaiz, $__kitRaro, $__kitReal, $__kitNo, $__kitP);
        return false;
    }
}

$__kitCarpeta = $__kitReal !== false && is_dir($__kitReal);
$__kitRel = ltrim($__kitRuta, '/');
foreach ((isset($__kitCfg['reglas']) ? (array) $__kitCfg['reglas'] : array()) as $__kitR) {
    if (!empty($__kitR['noCarpetas']) && $__kitCarpeta) {
        continue;
    }
    $__kitM = array();
    $__kitSi = preg_match("\x01" . $__kitR['patron'] . "\x01" . (empty($__kitR['nc']) ? '' : 'i'), $__kitRel, $__kitM) === 1;
    if (!empty($__kitR['negado'])) {
        $__kitSi = !$__kitSi;
        $__kitM = array();
    }
    $__kitFront = $__kitRaiz . DIRECTORY_SEPARATOR . str_replace('/', DIRECTORY_SEPARATOR, ltrim((string) $__kitR['front'], '/'));
    if (!$__kitSi || !is_file($__kitFront)) {
        continue;
    }

    // Su consulta, con $1..$9 de lo que capturo el patron. Sin consulta, la
    // original sigue tal cual, como en Apache.
    $__kitConsulta = (string) $__kitR['consulta'];
    if ($__kitConsulta !== '') {
        $__kitConsulta = preg_replace_callback('~\$(\d)~', function ($x) use ($__kitM) {
            return isset($__kitM[(int) $x[1]]) ? $__kitM[(int) $x[1]] : '';
        }, $__kitConsulta);
        if (!empty($__kitR['qsa']) && isset($_SERVER['QUERY_STRING']) && $_SERVER['QUERY_STRING'] !== '') {
            $__kitConsulta .= '&' . $_SERVER['QUERY_STRING'];
        }
        $_SERVER['QUERY_STRING'] = $__kitConsulta;
        $_GET = array();
        parse_str($__kitConsulta, $_GET);
        $_REQUEST = array_merge($_GET, $_POST);
    }

    $_SERVER['SCRIPT_FILENAME'] = $__kitFront;
    $_SERVER['SCRIPT_NAME'] = '/' . ltrim(str_replace('\\', '/', (string) $__kitR['front']), '/');
    $_SERVER['PHP_SELF'] = $_SERVER['SCRIPT_NAME'];
    unset($_SERVER['PATH_INFO'], $_SERVER['PATH_TRANSLATED'], $_SERVER['ORIG_PATH_INFO'], $_SERVER['ORIG_SCRIPT_NAME'], $_SERVER['ORIG_SCRIPT_FILENAME']);
    chdir(dirname($__kitFront));
    unset($__kitCfg, $__kitN, $__kitV, $__kitRuta, $__kitQ, $__kitRaiz, $__kitRaro, $__kitReal, $__kitNo, $__kitP, $__kitCarpeta, $__kitRel, $__kitR, $__kitM, $__kitSi, $__kitFront, $__kitConsulta);
    require $_SERVER['SCRIPT_FILENAME'];
    return true;
}

// Nada que hacer: php -S como siempre. Salvo con ':', que no debe llegar al disco.
if ($__kitRaro) {
    http_response_code(404);
    echo "Not Found\n";
    return true;
}
unset($__kitCfg, $__kitN, $__kitV, $__kitRuta, $__kitQ, $__kitRaiz, $__kitRaro, $__kitReal, $__kitNo, $__kitP, $__kitCarpeta, $__kitRel, $__kitR, $__kitM, $__kitSi, $__kitFront, $__kitConsulta);
return false;
