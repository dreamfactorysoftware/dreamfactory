<?php

/**
 * Laravel - A PHP Framework For Web Artisans
 *
 * @author   Taylor Otwell <taylor@laravel.com>
 */
$uri = urldecode(
    parse_url($_SERVER['REQUEST_URI'], PHP_URL_PATH)
);
$path = __DIR__.'/public'.$uri;

// This file allows us to emulate Apache's "mod_rewrite" functionality from the
// built-in PHP web server. This provides a convenient way to test a Laravel
// application without having installed a "real" web server software here.
// Files under public/ are served as they are, except that public/index.php is
// the only PHP script that runs: other PHP files, directories holding an
// index.php and dotfiles (except .well-known) go to the front controller.
$isStaticFile = is_file($path) && ! preg_match('/\.(php\d*|phtml|phar|pht|phps)$/i', $path);
$isPlainDirectory = is_dir($path) && ! file_exists($path.'/index.php');

if ($uri !== '/' && ! preg_match('#/\.(?!well-known/)#', $uri) && ($isStaticFile || $isPlainDirectory)) {
    return false;
}

// Everything else is handled by the front controller.
$_SERVER['SCRIPT_FILENAME'] = __DIR__.'/public/index.php';
$_SERVER['SCRIPT_NAME'] = '/index.php';

require_once __DIR__.'/public/index.php';
