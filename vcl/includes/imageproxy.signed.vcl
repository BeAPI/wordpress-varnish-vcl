# Requires IMGPROXY_TRUSTED_SIGNATURES=varnish-plain on imgproxy: Varnish cannot sign, so plain upload urls
# use this fixed signature. It is not 43 characters long, so a browser cannot send it with its own options.

sub imageproxy_recv {
    # Route WordPress uploads, signed or plain, to imgproxy backend.
    if (req.url ~ "^/([A-Za-z0-9_-]{43}/(.*)?)?((content|app)/uploads/(sites/)?[0-9]+/.+)\.(jpg|jpeg|png|webp|gif|avif|tiff|tif|bmp|ico|heic|heif|svg)(\?.*)?$") {
        set req.backend_hint = imgproxy;

        # imgproxy varies on Accept (IMGPROXY_AUTO_*) and only reads the formats below: keep those, in a fixed
        # order, so every browser shares the same cache variants. A new format is one more line.
        # shortcut: substring match, ignores q=0 (no browser sends it for images), parse q-values if one does.
        set req.http.X-Imgproxy-Accept = "";
        if (req.http.Accept ~ "image/jxl") { set req.http.X-Imgproxy-Accept = req.http.X-Imgproxy-Accept + ",image/jxl"; }
        if (req.http.Accept ~ "image/avif") { set req.http.X-Imgproxy-Accept = req.http.X-Imgproxy-Accept + ",image/avif"; }
        if (req.http.Accept ~ "image/webp") { set req.http.X-Imgproxy-Accept = req.http.X-Imgproxy-Accept + ",image/webp"; }
        if (req.http.X-Imgproxy-Accept == "") {
            unset req.http.Accept;
        } else {
            set req.http.Accept = regsub(req.http.X-Imgproxy-Accept, "^,", "");
        }
        unset req.http.X-Imgproxy-Accept;
    }
}

sub imageproxy_backend_fetch {
    # Rewrite request URL to imgproxy format, keeping the signature (43 url-safe base64 chars) as first segment.
    if (bereq.backend == imgproxy) {
        unset bereq.http.If-Modified-Since;
        unset bereq.http.ETag;
        unset bereq.http.Cache-Control;

        # With processing params, multisite (e.g. /{signature}/rs:fill:500:500/content|app/uploads/sites/2/img.jpg)
        if (bereq.url ~ "^/([A-Za-z0-9_-]{43})/(.+)(/(content|app)/uploads/sites/[0-9]+/.+)$") {
            set bereq.url = regsub(bereq.url, "^/([A-Za-z0-9_-]{43})/(.+)(/(content|app)/uploads/sites/[0-9]+/.+)$", "/\1/\2/plain/local://\3");
        }
        # Without processing params, multisite (e.g. /{signature}/content|app/uploads/sites/2/img.jpg)
        elsif (bereq.url ~ "^/([A-Za-z0-9_-]{43})(/(content|app)/uploads/sites/[0-9]+/.+)$") {
            set bereq.url = regsub(bereq.url, "^/([A-Za-z0-9_-]{43})(/(content|app)/uploads/sites/[0-9]+/.+)$", "/\1/plain/local://\2");
        }
        # With processing params, single site (e.g. /{signature}/rs:fill:500:500/content|app/uploads/2025/10/img.jpg)
        elsif (bereq.url ~ "^/([A-Za-z0-9_-]{43})/(.+)(/(content|app)/uploads/[0-9]+/.+)$") {
            set bereq.url = regsub(bereq.url, "^/([A-Za-z0-9_-]{43})/(.+)(/(content|app)/uploads/[0-9]+/.+)$", "/\1/\2/plain/local://\3");
        }
        # Without processing params, single site (e.g. /{signature}/content|app/uploads/2025/10/img.jpg)
        elsif (bereq.url ~ "^/([A-Za-z0-9_-]{43})(/(content|app)/uploads/[0-9]+/.+)$") {
            set bereq.url = regsub(bereq.url, "^/([A-Za-z0-9_-]{43})(/(content|app)/uploads/[0-9]+/.+)$", "/\1/plain/local://\2");
        }
        # Plain url, multisite (e.g. /content|app/uploads/sites/2/img.jpg)
        elsif (bereq.url ~ "^(/(content|app)/uploads/sites/[0-9]+/.+)$") {
            set bereq.url = regsub(bereq.url, "^(/(content|app)/uploads/sites/[0-9]+/.+)$", "/varnish-plain/plain/local://\1");
        }
        # Plain url, single site (e.g. /content|app/uploads/2025/10/img.jpg)
        elsif (bereq.url ~ "^(/(content|app)/uploads/[0-9]+/.+)$") {
            set bereq.url = regsub(bereq.url, "^(/(content|app)/uploads/[0-9]+/.+)$", "/varnish-plain/plain/local://\1");
        }
    }
}
