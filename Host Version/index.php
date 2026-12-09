<?php
/*
 * PGClock — Host Version (PHP proxy for shared hosting)
 *
 * Upload index.php, .htaccess and index.html of this folder to the root of a
 * (sub)domain on your host, then set BASE_URL below to your Pasarguard panel.
 * Requirements: Apache/LiteSpeed with mod_rewrite, PHP 7.0+ with cURL.
 *
 *  - Browser visits to /sub/<token> show the template (index.html of this folder).
 *  - Everything else (/info, /apps, /links, /usage, client apps) is proxied to the panel.
 */

// ===================== Settings =====================
const BASE_URL = 'https://panel:8443';  // example : https://panel.domain.com:8443
const SERVE_LOCAL_TEMPLATE = true;       // show index.html of this folder to browsers
const REWRITE_SUB_LINKS = true;          // point subscription links in /info and /apps to this host
const VERIFY_SSL = false;                // true if the panel has a valid certificate
const REQUEST_TIMEOUT = 25;              // seconds
// ====================================================

function pg_fail($code, $message)
{
    http_response_code($code);
    header('Content-Type: text/plain; charset=utf-8');
    header('Cache-Control: no-store');
    exit($message);
}

function pg_request_headers()
{
    if (function_exists('getallheaders')) {
        $headers = getallheaders();
        if (is_array($headers)) return $headers;
    }
    $headers = [];
    foreach ($_SERVER as $key => $value) {
        if (strpos($key, 'HTTP_') === 0) {
            $name = str_replace(' ', '-', ucwords(strtolower(str_replace('_', ' ', substr($key, 5)))));
            $headers[$name] = $value;
        }
    }
    return $headers;
}

function pg_is_https()
{
    if (!empty($_SERVER['HTTPS']) && strtolower($_SERVER['HTTPS']) !== 'off') return true;
    if (isset($_SERVER['SERVER_PORT']) && (string)$_SERVER['SERVER_PORT'] === '443') return true;
    if (isset($_SERVER['HTTP_X_FORWARDED_PROTO']) && stripos($_SERVER['HTTP_X_FORWARDED_PROTO'], 'https') !== false) return true;
    if (isset($_SERVER['HTTP_X_FORWARDED_SSL']) && strtolower($_SERVER['HTTP_X_FORWARDED_SSL']) === 'on') return true;
    if (isset($_SERVER['HTTP_CF_VISITOR']) && stripos($_SERVER['HTTP_CF_VISITOR'], 'https') !== false) return true;
    return false;
}

function pg_client_ip()
{
    foreach (['HTTP_CF_CONNECTING_IP', 'HTTP_X_REAL_IP', 'REMOTE_ADDR'] as $key) {
        if (!empty($_SERVER[$key])) return trim($_SERVER[$key]);
    }
    return '';
}

function pg_rewrite_sub_links($body, $subPath, $publicSub)
{
    $plain = preg_quote($subPath, '#');
    $body = preg_replace('#https?://[^\s"\'<>?\#&]*?' . $plain . '(?![\w-])#i', $publicSub, $body);

    $encodedPath = preg_quote(str_replace('/', '%2F', $subPath), '#');
    $body = preg_replace(
        '#https?%3A%2F%2F(?:(?!%3F|%23|%26)[^\s"\'<>?\#&])*?' . $encodedPath . '(?![\w-])#i',
        rawurlencode($publicSub),
        $body
    );
    return $body;
}

// ---------- request checks ----------
if (empty($_SERVER['HTTP_USER_AGENT'])) {
    http_response_code(403);
    exit("<h2>Access Denied</h2></br>You don't have permission to view this site.</br>Error code:403 forbidden");
}

$method = isset($_SERVER['REQUEST_METHOD']) ? strtoupper($_SERVER['REQUEST_METHOD']) : 'GET';
if ($method !== 'GET' && $method !== 'HEAD') {
    header('Allow: GET, HEAD');
    pg_fail(405, 'Method Not Allowed');
}

// ---------- path relative to this folder ----------
$uri = isset($_SERVER['REQUEST_URI']) ? $_SERVER['REQUEST_URI'] : '/';
$qpos = strpos($uri, '?');
$path = $qpos === false ? $uri : substr($uri, 0, $qpos);
$query = $qpos === false ? '' : substr($uri, $qpos + 1);

$baseDir = rtrim(str_replace('\\', '/', dirname(isset($_SERVER['SCRIPT_NAME']) ? $_SERVER['SCRIPT_NAME'] : '/')), '/');
if ($baseDir !== '' && $baseDir !== '.') {
    if ($path === $baseDir) {
        $path = '/';
    } elseif (strpos($path, $baseDir . '/') === 0) {
        $path = substr($path, strlen($baseDir));
    }
} else {
    $baseDir = '';
}
$path = '/' . ltrim($path, '/');
if ($path === '/index.php' || $path === '/index.html') $path = '/';

$publicBase = (pg_is_https() ? 'https' : 'http') . '://' . (isset($_SERVER['HTTP_HOST']) ? $_SERVER['HTTP_HOST'] : 'localhost') . $baseDir;

// ---------- subscription page for browsers ----------
$accept = isset($_SERVER['HTTP_ACCEPT']) ? $_SERVER['HTTP_ACCEPT'] : '';
$template = __DIR__ . '/index.html';
if (
    SERVE_LOCAL_TEMPLATE &&
    stripos($accept, 'text/html') !== false &&
    preg_match('#^/(?:[^/]+/[^/]+/?)?$#', $path) &&
    is_file($template)
) {
    header('Content-Type: text/html; charset=utf-8');
    header('Cache-Control: no-cache');
    header('X-Content-Type-Options: nosniff');
    if ($method !== 'HEAD') readfile($template);
    exit;
}

if (!function_exists('curl_init')) pg_fail(500, 'PHP cURL extension is not enabled on this host.');

// ---------- proxy to the panel ----------
$target = rtrim(BASE_URL, '/') . $path . ($query !== '' ? '?' . $query : '');

$skipRequest = [
    'host', 'connection', 'keep-alive', 'proxy-connection', 'proxy-authorization', 'te', 'trailer',
    'transfer-encoding', 'upgrade', 'content-length', 'content-type', 'accept-encoding', 'cookie',
    'x-forwarded-for', 'x-forwarded-host', 'x-forwarded-proto', 'x-forwarded-port', 'x-real-ip', 'expect',
    'forwarded', 'via', 'cdn-loop', 'true-client-ip',
];
$forward = [];
foreach (pg_request_headers() as $name => $value) {
    $lowerName = strtolower($name);
    if (in_array($lowerName, $skipRequest, true) || strpos($lowerName, 'cf-') === 0) continue;
    $forward[] = $name . ': ' . $value;
}
$clientIp = pg_client_ip();
if ($clientIp !== '') {
    $chain = isset($_SERVER['HTTP_X_FORWARDED_FOR']) ? trim($_SERVER['HTTP_X_FORWARDED_FOR']) . ', ' : '';
    $forward[] = 'X-Forwarded-For: ' . $chain . $clientIp;
    $forward[] = 'X-Real-IP: ' . $clientIp;
}
$forward[] = 'X-Forwarded-Proto: ' . (pg_is_https() ? 'https' : 'http');
if (isset($_SERVER['HTTP_HOST'])) $forward[] = 'X-Forwarded-Host: ' . $_SERVER['HTTP_HOST'];

$ch = curl_init($target);
curl_setopt_array($ch, [
    CURLOPT_RETURNTRANSFER => true,
    CURLOPT_HEADER => true,
    CURLOPT_FOLLOWLOCATION => false,
    CURLOPT_CONNECTTIMEOUT => 10,
    CURLOPT_TIMEOUT => REQUEST_TIMEOUT,
    CURLOPT_ENCODING => '',
    CURLOPT_HTTPHEADER => $forward,
    CURLOPT_USERAGENT => $_SERVER['HTTP_USER_AGENT'],
    CURLOPT_SSL_VERIFYPEER => VERIFY_SSL,
    CURLOPT_SSL_VERIFYHOST => VERIFY_SSL ? 2 : 0,
    CURLOPT_NOBODY => $method === 'HEAD',
]);

$response = curl_exec($ch);
if ($response === false) {
    curl_close($ch);
    pg_fail(502, 'Error ! Panel is not reachable.');
}
$status = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
$headerSize = (int)curl_getinfo($ch, CURLINFO_HEADER_SIZE);
curl_close($ch);

$rawHeaders = substr($response, 0, $headerSize);
$body = (string)substr($response, $headerSize);

// keep only the last header block (skips "100 Continue" and similar)
$blocks = preg_split("/\r?\n\r?\n/", trim($rawHeaders));
$lastBlock = end($blocks);

$skipResponse = [
    'connection', 'keep-alive', 'transfer-encoding', 'content-length', 'content-encoding',
    'set-cookie', 'alt-svc', 'strict-transport-security', 'server', 'date', 'trailer', 'upgrade',
];
$headersOut = [];
$contentType = '';
foreach (preg_split("/\r?\n/", (string)$lastBlock) as $i => $line) {
    if ($i === 0 || strpos($line, ':') === false) continue;
    list($name, $value) = explode(':', $line, 2);
    $name = trim($name);
    $value = trim($value);
    $lower = strtolower($name);
    if ($name === '' || in_array($lower, $skipResponse, true)) continue;
    if ($lower === 'content-type') $contentType = strtolower($value);
    if ($lower === 'location') {
        $panelBase = rtrim(BASE_URL, '/');
        if (stripos($value, $panelBase) === 0) {
            $value = $publicBase . substr($value, strlen($panelBase));
        } elseif (strpos($value, '/') === 0 && strpos($value, '//') !== 0) {
            $value = $publicBase . $value;
        }
    }
    $headersOut[] = [$name, $value];
}

if (
    REWRITE_SUB_LINKS && $status === 200 && $body !== '' &&
    strpos($contentType, 'json') !== false &&
    preg_match('#^(/.+?)/(?:info|apps)/?$#', $path, $m)
) {
    $body = pg_rewrite_sub_links($body, $m[1], $publicBase . $m[1]);
}

http_response_code($status > 0 ? $status : 502);
foreach ($headersOut as $header) {
    header($header[0] . ': ' . $header[1], false);
}
if ($method !== 'HEAD') echo $body;
