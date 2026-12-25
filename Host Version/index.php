<?php
/*
 * PGClock — Host Version (PHP proxy for shared hosting)
 *
 * Upload index.php, .htaccess and index.html of this folder to the root of a
 * (sub)domain on your host, then set BASE_URL below to your Pasarguard panel.
 * Requirements: Apache/LiteSpeed with mod_rewrite, PHP 7.0+ with cURL.
 *
 *  - Browser visits to /sub/<token> show the template (index.html of this folder).
 *  - Other subscription requests (/info, /apps, /links, /usage, client apps) are proxied to the panel.
 *  - Panel pages (/dashboard, /api, ...) are not reachable through this host.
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

function pg_ip_in_range($ip, $range)
{
    list($network, $bits) = explode('/', $range);
    $ipBin = @inet_pton($ip);
    $netBin = @inet_pton($network);
    if ($ipBin === false || $netBin === false || strlen($ipBin) !== strlen($netBin)) return false;
    $bytes = intdiv((int)$bits, 8);
    $rest = (int)$bits % 8;
    if (substr($ipBin, 0, $bytes) !== substr($netBin, 0, $bytes)) return false;
    if ($rest === 0) return true;
    $mask = 0xFF << (8 - $rest) & 0xFF;
    return (ord($ipBin[$bytes]) & $mask) === (ord($netBin[$bytes]) & $mask);
}

function pg_is_cloudflare($ip)
{
    // https://www.cloudflare.com/ips/
    $ranges = [
        '173.245.48.0/20', '103.21.244.0/22', '103.22.200.0/22', '103.31.4.0/22', '141.101.64.0/18',
        '108.162.192.0/18', '190.93.240.0/20', '188.114.96.0/20', '197.234.240.0/22', '198.41.128.0/17',
        '162.158.0.0/15', '104.16.0.0/13', '104.24.0.0/14', '172.64.0.0/13', '131.0.72.0/22',
        '2400:cb00::/32', '2606:4700::/32', '2803:f800::/32', '2405:b500::/32', '2405:8100::/32',
        '2a06:98c0::/29', '2c0f:f248::/32',
    ];
    foreach ($ranges as $range) {
        if (pg_ip_in_range($ip, $range)) return true;
    }
    return false;
}

// Visitor IP. Proxy headers can be sent by anyone, so they count only when the
// connection really comes from the host's own local proxy or from Cloudflare.
function pg_client_ip()
{
    $header = function ($key) {
        $value = isset($_SERVER[$key]) ? trim($_SERVER[$key]) : '';
        return filter_var($value, FILTER_VALIDATE_IP) ? $value : '';
    };
    $ip = $header('REMOTE_ADDR');
    $isPublic = filter_var($ip, FILTER_VALIDATE_IP, FILTER_FLAG_NO_PRIV_RANGE | FILTER_FLAG_NO_RES_RANGE);
    if ($ip !== '' && !$isPublic && $header('HTTP_X_REAL_IP') !== '') $ip = $header('HTTP_X_REAL_IP');
    if (pg_is_cloudflare($ip) && $header('HTTP_CF_CONNECTING_IP') !== '') $ip = $header('HTTP_CF_CONNECTING_IP');
    return $ip;
}

// Only subscription URLs (/<sub path>/<token>[/<format>]) may reach the panel.
function pg_is_subscription_path($path)
{
    $decoded = rawurldecode($path);
    if (preg_match('#[\x00-\x1f\\\\]|//|/\.#', $decoded)) return false;
    if (preg_match('#^/(?:api|dashboard|docs|redoc|openapi|statics|static|assets)(?:[/.]|$)#i', $decoded)) return false;
    if (preg_match('#\.(?:js|mjs|css|map|json|html?|php|ico|png|jpe?g|svg|webp|woff2?|ttf|txt|xml|webmanifest)/?$#i', $decoded)) return false;
    return (bool)preg_match('#^/[^/]+(?:/[^/]+){1,4}/?$#', $decoded);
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

if (!pg_is_subscription_path($path)) pg_fail(404, 'Not Found');

if (!function_exists('curl_init')) pg_fail(500, 'PHP cURL extension is not enabled on this host.');

// ---------- proxy to the panel ----------
$target = rtrim(BASE_URL, '/') . $path . ($query !== '' ? '?' . $query : '');

$skipRequest = [
    'host', 'connection', 'keep-alive', 'proxy-connection', 'proxy-authorization', 'te', 'trailer',
    'transfer-encoding', 'upgrade', 'content-length', 'content-type', 'accept-encoding', 'cookie', 'authorization',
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
    $forward[] = 'X-Forwarded-For: ' . $clientIp;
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
