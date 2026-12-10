# =============================================================================
# SITE CONFIGURATION — customize for your stack
# =============================================================================
# Toggle imgproxy integration: choose one path below. Defaults keep imgproxy
# off; enable it only if your stack runs imgproxy and you load
# config/imageproxy-backend.vcl with correct host/port.
# =============================================================================
#
# Imageproxy module toggle:
# - default: disabled (no-op subs; no imgproxy backend)
# - enable: comment disabled include, uncomment backend + ONE logic include:
#   - imageproxy.vcl: unsigned urls (/insecure/...), imgproxy without key/salt
#   - imageproxy.signed.vcl: signed urls (beapi-auto-imgproxy >= 1.1.0), imgproxy with IMGPROXY_KEY/IMGPROXY_SALT
#     and IMGPROXY_TRUSTED_SIGNATURES=varnish-plain
include "vcl/includes/imageproxy.disabled.vcl";
# include "config/imageproxy-backend.vcl";
# include "vcl/includes/imageproxy.vcl";
# include "vcl/includes/imageproxy.signed.vcl";
