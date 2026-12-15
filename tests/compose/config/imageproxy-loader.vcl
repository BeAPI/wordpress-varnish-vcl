# Compose stack: signed urls module, imgproxy runs with IMGPROXY_KEY/IMGPROXY_SALT.
include "config/imageproxy-backend.vcl";
include "vcl/includes/imageproxy.signed.vcl";
