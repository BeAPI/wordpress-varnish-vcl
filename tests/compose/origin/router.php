<?php
/**
 * Fake WordPress origin for the PHP built-in server.
 *
 * Each route sends the status and headers WordPress (or a common plugin) sends for that kind of page.
 * Files that exist under the document root (uploads) are served as is.
 */

$path = parse_url( $_SERVER['REQUEST_URI'], PHP_URL_PATH ) ?: '/';
$host = $_SERVER['HTTP_HOST'] ?? '';

// Prevent Direct Access: Apache rewrites protected uploads (decoded, cleaned path) to WordPress,
// which serves the file only to a visitor its cookie allows.
$file = realpath( $_SERVER['DOCUMENT_ROOT'] . rawurldecode( $path ) );
if ( false !== $file && str_contains( $file, '/_pda/' ) ) {
	if ( 'allowed' !== ( $_COOKIE['wp-pda'] ?? '' ) ) {
		http_response_code( 403 );
		echo 'pda denied';
		return true;
	}
	header( 'Content-Type: image/png' );
	readfile( $file );
	return true;
}

if ( '/' !== $path && is_file( $_SERVER['DOCUMENT_ROOT'] . $path ) ) {
	return false;
}

// A unique body per backend hit: two equal bodies mean the second one came from the cache.
$hit = uniqid( '', true );

switch ( $path ) {
	// Anonymous front page: WordPress sends no Cache-Control.
	case '/':
	case '/sample-page/':
		echo "page {$path} {$hit}";
		break;

	// Page sending its own Cache-Control (e.g. a cache plugin).
	case '/cached-page/':
		header( 'Cache-Control: public, max-age=600' );
		echo "cached-page {$hit}";
		break;

	// nocache_headers() output, as on wp-admin and wp-login.php.
	case '/wp-admin/':
	case '/wp-login.php':
		header( 'Cache-Control: no-cache, must-revalidate, max-age=0, no-store, private' );
		header( 'Expires: Wed, 11 Jan 1984 05:00:00 GMT' );
		echo "admin {$hit}";
		break;

	// Front page where a plugin sets a cookie for an anonymous visitor (consent, language...).
	case '/cookie-page/':
		setcookie( 'pll_language', 'fr', 0, '/' );
		echo "cookie-page {$hit}";
		break;

	// Fatal error: wp_die() sends a 500 with nocache_headers().
	case '/error/':
		http_response_code( 500 );
		header( 'Cache-Control: no-cache, must-revalidate, max-age=0, no-store, private' );
		header( 'Expires: Wed, 11 Jan 1984 05:00:00 GMT' );
		echo "error {$hit}";
		break;

	case '/forbidden/':
		http_response_code( 403 );
		echo "forbidden {$hit}";
		break;

	// Backend port leaks into Location when WordPress runs behind a proxy on another port.
	case '/redirect/':
		header( "Location: http://{$host}:8080/sample-page/", true, 302 );
		break;

	case '/moved/':
		header( "Location: http://{$host}:8080/sample-page/", true, 301 );
		break;

	// Generated per site on multisite.
	case '/robots.txt':
		header( 'Content-Type: text/plain' );
		echo "robots for {$host} {$hit}";
		break;

	case '/wp-sitemap.xml':
		header( 'Content-Type: application/xml' );
		echo "<?xml version=\"1.0\"?><sitemapindex><!-- {$host} {$hit} --></sitemapindex>";
		break;

	// Over the 10 MB limit: Varnish must stream it without storing it.
	case '/big.zip':
		$size = 10 * 1024 * 1024 + 1;
		header( 'Content-Type: application/zip' );
		header( "Content-Length: {$size}" );
		$chunk = str_repeat( 'x', 1024 * 1024 );
		for ( $sent = 0; $sent < $size; $sent += strlen( $chunk ) ) {
			echo substr( $chunk, 0, min( strlen( $chunk ), $size - $sent ) );
		}
		break;

	default:
		http_response_code( 404 );
		echo "not found {$hit}";
}
