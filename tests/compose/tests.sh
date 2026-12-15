#!/usr/bin/env bash
# Integration checks through Varnish, run by the "tests" service of compose.yml.
set -u

V=http://varnish
failures=0

# get <path> [curl args...]: request through Varnish; headers in $H, body in $B.
get() {
    local path=$1
    shift
    B=$(curl -s -D /tmp/headers "$@" "$V$path")
    H=$(tr -d '\r' < /tmp/headers)
}

# hdr <name>: value of a response header from the last get.
hdr() {
    printf '%s\n' "$H" | awk -v name="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')" '
        { split($0, kv, ": ") }
        tolower(kv[1]) == name { sub(/^[^:]*: /, ""); print; exit }'
}

status() {
    printf '%s\n' "$H" | head -1 | cut -d' ' -f2
}

# check <label> <expected> <actual>
check() {
    if [ "$3" = "$2" ]; then
        echo "ok    $1"
        return
    fi
    echo "FAIL  $1: expected '$2', got '$3'"
    failures=$((failures + 1))
}

# sign <imgproxy path>: imgproxy signature, as beapi-auto-imgproxy computes it.
sign() {
    php -r 'echo rtrim(strtr(base64_encode(hash_hmac("sha256", hex2bin(getenv("IMGPROXY_SALT")) . $argv[1], hex2bin(getenv("IMGPROXY_KEY")), true)), "+/", "-_"), "=");' "$1"
}

# Ready only once Varnish answers with a 2xx from the origin (-f fails on 5xx, e.g. origin still starting).
ready=
for _ in $(seq 30); do
    curl -sf -o /dev/null "$V/sample-page/" && ready=1 && break
    sleep 1
done
if [ -z "$ready" ]; then
    echo "FAIL  stack not ready after 30s"
    exit 1
fi

echo "== Pages"
get / -H "X-Debug: 1"
first=$B
check "front page without Cache-Control: forced TTL" "YES:Forced" "$(hdr X-Cacheable)"
get / -H "X-Debug: 1"
check "front page: second request is a HIT" "HIT" "$(hdr X-Cache)"
check "front page: same body from cache" "$first" "$B"

get / -H "X-Debug: 1" -H "Cookie: wordpress_logged_in_abc=admin"
check "logged-in visitor bypasses the cache" "NO:Logged in/Got Sessions" "$(hdr X-Cacheable)"

get /cached-page/ -H "X-Debug: 1"
get /cached-page/ -H "X-Debug: 1"
check "backend Cache-Control max-age: cached" "HIT" "$(hdr X-Cache)"

get /wp-admin/ -H "X-Debug: 1"
check "wp-admin bypasses the cache" "NO:Logged in/Got Sessions" "$(hdr X-Cacheable)"

get /cookie-page/ -H "X-Debug: 1"
check "page with Set-Cookie: not cached" "NO:Got Cookies" "$(hdr X-Cacheable)"
get /cookie-page/ -H "X-Debug: 1"
check "page with Set-Cookie: second request is a MISS" "MISS" "$(hdr X-Cache)"

get /error/ -H "X-Debug: 1"
check "500: status passed through" "500" "$(status)"
check "500 from wp_die(): not cached (max-age=0)" "NO:TTL0" "$(hdr X-Cacheable)"
get /error/ -H "X-Debug: 1"
check "500 from wp_die(): second request is a MISS" "MISS" "$(hdr X-Cache)"

get /forbidden/ -H "X-Debug: 1"
check "403: not cached" "NO:403" "$(hdr X-Cacheable)"

get /redirect/ -H "X-Debug: 1"
check "302: not cached" "NO:302" "$(hdr X-Cacheable)"
check "302: backend port removed from Location" "http://varnish/sample-page/" "$(hdr Location)"

get /moved/
check "301: backend port removed from Location" "http://varnish/sample-page/" "$(hdr Location)"
get /moved/ -H "X-Debug: 1"
check "301: cached" "HIT" "$(hdr X-Cache)"

get /missing/ -H "X-Debug: 1"
check "404: cached" "YES:404" "$(hdr X-Cacheable)"

get /sample-page/
check "Server header removed" "" "$(hdr Server)"
check "X-Powered-By header removed" "" "$(hdr X-Powered-By)"
check "Via header removed" "" "$(hdr Via)"
check "debug headers hidden without X-Debug" "" "$(hdr X-Cache)"

echo "== Static files"
get /robots.txt -H "Host: a.example.com"
robots_a=$B
get /robots.txt -H "Host: b.example.com"
check "robots.txt is generated per host" "1" "$([ "$robots_a" != "$B" ] && [[ $B == *b.example.com* ]] && echo 1)"

get /wp-sitemap.xml -H "Host: a.example.com" -H "X-Debug: 1"
get /wp-sitemap.xml -H "Host: b.example.com" -H "X-Debug: 1"
check "sitemap is cached per host" "MISS" "$(hdr X-Cache)"

get "/app/uploads/2025/10/document.pdf?ver=6.4" -H "Host: a.example.com" -H "Cookie: wordpress_logged_in_abc=admin" -H "X-Debug: 1"
check "upload: cookie ignored, forced TTL" "YES:Forced" "$(hdr X-Cacheable)"
check "upload: served by the origin" "application/pdf" "$(hdr Content-Type)"
get /app/uploads/2025/10/document.pdf -H "Host: b.example.com" -H "X-Debug: 1"
check "upload: shared across hosts and query strings" "HIT" "$(hdr X-Cache)"

get /big.zip -H "X-Debug: 1" -o /dev/null
check "file over 10 MB: full length delivered" "10485761" "$(hdr Content-Length)"
check "file over 10 MB: not stored" "NO:UNCACHEABLE" "$(hdr X-Cacheable)"
get /big.zip -H "X-Debug: 1" -o /dev/null
check "file over 10 MB: second request is a MISS" "MISS" "$(hdr X-Cache)"

echo "== imgproxy (signed urls)"
img=/app/uploads/2025/10/photo.png
sig=$(sign "/rs:fill:32:32/plain/local://$img")

get "/$sig/rs:fill:32:32$img" -H "Accept: image/webp,*/*" -o /dev/null
check "signed url: WebP for a WebP browser" "image/webp" "$(hdr Content-Type)"
get "/$sig/rs:fill:32:32$img" -H "Accept: image/webp,*/*" -H "X-Debug: 1" -o /dev/null
check "signed url: cached" "HIT" "$(hdr X-Cache)"
get "/$sig/rs:fill:32:32$img" -H "Accept: image/avif,image/webp,*/*" -o /dev/null
check "signed url: AVIF for an AVIF browser" "image/avif" "$(hdr Content-Type)"
get "/$sig/rs:fill:32:32$img" -H "Accept: */*" -o /dev/null
check "signed url: original format otherwise" "image/png" "$(hdr Content-Type)"

ms=/app/uploads/sites/2/2025/10/photo.png
get "/$(sign "/plain/local://$ms")$ms" -o /dev/null
check "signed url, multisite, no options" "200" "$(status)"

get "/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/rs:fill:32:32$img" -o /dev/null
check "wrong signature: refused by imgproxy" "403" "$(status)"

get "$img" -H "Accept: image/webp,*/*" -o /dev/null
check "plain upload url: served through imgproxy" "image/webp" "$(hdr Content-Type)"

echo "== Prevent Direct Access"
pda=/app/uploads/sites/2/_pda/2025/10/photo.png

get "$pda" -H "Cookie: wp-pda=allowed" -H "Accept: image/webp,*/*" -H "X-Debug: 1" -o /dev/null
check "protected file: allowed visitor gets it from WordPress" "image/png" "$(hdr Content-Type)"
check "protected file: not cached" "NO:Protected" "$(hdr X-Cacheable)"
get "$pda" -o /dev/null
check "protected file: anonymous visitor refused, not served from cache" "403" "$(status)"

# imgproxy reads files with no access check: none of these may reach it.
get "/$(sign "/rs:fill:32:32/plain/local://$pda")/rs:fill:32:32$pda" -o /dev/null
check "protected file, valid signature: sent to WordPress, not imgproxy" "404" "$(status)"
get /app/uploads/sites/2/%5Fpda/2025/10/photo.png -o /dev/null
check "protected file, percent-encoded path: refused" "403" "$(status)"
get /app/uploads/sites/2/2025/../_pda/2025/10/photo.png --path-as-is -o /dev/null
check "protected file, dot segments: refused" "403" "$(status)"
get /app/uploads/sites/2//_pda/2025/10/photo.png -o /dev/null
check "protected file, double slash: refused" "403" "$(status)"

echo "== Purge"
get / -X PURGE
check "PURGE from outside purge_acl: refused" "405" "$(status)"

echo
if [ "$failures" -gt 0 ]; then
    echo "$failures check(s) failed"
    exit 1
fi
echo "all checks passed"
