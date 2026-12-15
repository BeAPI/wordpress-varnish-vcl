#!/bin/sh
# Writes a test config/ directory that shadows the repo's config/ through vcl_path.
# Usage: gen-config.sh <dir> <backend_addr> <backend_port> <disabled|unsigned|signed> [imgproxy_addr imgproxy_port]
set -eu

dir=$1
mode=$4
mkdir -p "$dir/config"

# No .probe: health checks would send extra requests to the varnishtest servers.
printf 'backend backend1 { .host = "%s"; .port = "%s"; }\n' "$2" "$3" > "$dir/config/backends.vcl"

case $mode in
    disabled)
        echo 'include "vcl/includes/imageproxy.disabled.vcl";' > "$dir/config/imageproxy-loader.vcl"
        ;;
    unsigned|signed)
        printf 'backend imgproxy { .host = "%s"; .port = "%s"; }\n' "$5" "$6" > "$dir/config/imageproxy-backend.vcl"
        logic=imageproxy.vcl
        [ "$mode" = signed ] && logic=imageproxy.signed.vcl
        printf 'include "config/imageproxy-backend.vcl";\ninclude "vcl/includes/%s";\n' "$logic" > "$dir/config/imageproxy-loader.vcl"
        ;;
    *)
        echo "unknown imgproxy mode: $mode" >&2
        exit 1
        ;;
esac
