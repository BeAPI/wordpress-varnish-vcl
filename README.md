# WordPress Varnish VCL

Varnish Cache VCL configuration optimized for WordPress and WooCommerce. The main flow stays in `default.vcl`. **Site-specific settings** (ACL, backends, imgproxy toggle and backend) live under `config/`. **Reusable VCL logic** stays under `vcl/includes/` (do not fork unless you need custom behaviour).

## Features

- **WordPress-aware caching**: Bypass cache for logged-in users, AJAX, auth, and WooCommerce sessions
- **Cookie normalization**: Strips tracking and analytics cookies (GA, WooTracker, etc.) for better hit ratio
- **Purge / BAN**: PURGE and BAN methods restricted by ACL (localhost by default)
- **Static & big files**: Dedicated handling for static assets (Cache-Control respected; 1d default when omitted); large files (>10 MB) delivered uncacheable
- **WebSockets**: Pipe for `Upgrade: websocket` requests
- **Tracking params**: Removes common UTM and campaign query parameters from the cache key
- **Grace & TTL**: Configurable grace period, 500/404 handling, and Cache-Control respect
- **Accept-Encoding normalization**: Reduces cache fragmentation (br > gzip > none)
- **Backend health checks**: Automatic probe to detect backend failures
- **imgproxy** (opt-in): Dedicated backend for WordPress upload images — URLs automatically rewritten to imgproxy format (supports processing params, unsigned or signed URLs)
- **Protected uploads**: Files under `uploads/_pda/` (Prevent Direct Access plugin) always reach WordPress with cookies, uncached and never through imgproxy
- **Security**: HTTPOXY mitigation, debug headers only exposed with `X-Debug` request header

## Requirements

- Varnish Cache 4.x (or compatible)
- Varnish modules: `std`, `directors` (and optionally `xkey` if you use it)

## Structure

```
.
├── default.vcl
├── config/
│   ├── acl.vcl
│   ├── backends.vcl
│   ├── imageproxy-loader.vcl      # enable/disable imgproxy (which includes are loaded)
│   └── imageproxy-backend.vcl     # imgproxy host/port (used when imageproxy is enabled)
├── vcl/
│   └── includes/
│       ├── imageproxy.disabled.vcl
│       ├── imageproxy.vcl         # imgproxy routing & URL rewrite logic, unsigned urls (not host config)
│       └── imageproxy.signed.vcl  # same, for signed urls (imgproxy with key/salt)
├── CHANGELOG.md
├── README.md
└── LICENSE
```

## Installation

1. Copy `default.vcl` to your server (e.g. `/etc/varnish/default.vcl`).
2. Edit `config/backends.vcl` and `config/acl.vcl` to match your environment.
3. Start or reload Varnish:

   ```bash
   varnishd -f /etc/varnish/default.vcl
   # or
   varnishreload
   ```

## Configuration

Core configuration is under `config/` and loaded by `default.vcl`:

- **Backend**: Adjust `.host`, `.port`, and `.probe` in `config/backends.vcl` (`backend backend1`).
- **Purge ACL**: Add allowed IPs in `config/acl.vcl` (`acl purge_acl`).
- **Debug**: Send an `X-Debug: 1` request header to see `X-Cacheable` in the response.

### Default TTL when backend has no Cache-Control

By default, when the backend sends **no** `Cache-Control` header, the VCL forces a 1 hour TTL so the response is cached. This avoids uncacheable pages when WordPress (or the backend) omits cache headers.

To **disable** this and only cache responses that explicitly send cache headers (or a positive TTL):

1. In `default.vcl`, in `vcl_backend_response`, find the block `# -- Default TTL when the backend sends no Cache-Control --`.
2. Comment out the entire `if (!beresp.http.Cache-Control) { ... }` block (the three lines inside the `if` and the `if` itself).

After disabling, responses without `Cache-Control` keep `beresp.ttl = 0` and are marked uncacheable by the next block; they will not be stored in the cache.

## imgproxy (optional)

Image processing via [imgproxy](https://imgproxy.net/) is supported but **disabled by default**. When enabled, WordPress upload images (`content/uploads/...`) are routed to a dedicated imgproxy backend and URLs are rewritten to the imgproxy format automatically.

To enable:

1. In `config/imageproxy-loader.vcl`, switch the includes:
   - comment `include "vcl/includes/imageproxy.disabled.vcl";`
   - uncomment `include "config/imageproxy-backend.vcl";` and **one** logic include:
     - `include "vcl/includes/imageproxy.vcl";` for unsigned URLs (imgproxy without `IMGPROXY_KEY` / `IMGPROXY_SALT`)
     - `include "vcl/includes/imageproxy.signed.vcl";` for signed URLs (see [Signed URLs](#signed-urls))
2. In `config/imageproxy-backend.vcl`, adjust `.host` and `.port` in `backend imgproxy` to match your imgproxy instance.
3. Configure the imgproxy service as described in [imgproxy service configuration](#imgproxy-service-configuration).

This way, you only touch files under `config/` (not `default.vcl`).

Supported image extensions (imgproxy Community): `jpg`, `jpeg`, `png`, `webp`, `gif`, `avif`, `tiff`, `tif`, `bmp`, `ico`, `heic`, `heif`, `svg`.

URL rewriting handles both single-site and multisite WordPress installs, with or without processing parameters:

| Incoming URL | Rewritten URL sent to imgproxy |
|---|---|
| `/content/uploads/2025/10/photo.jpg` | `/insecure/plain/local:///content/uploads/2025/10/photo.jpg` |
| `/rs:fill:500:500/content/uploads/2025/10/photo.jpg` | `/insecure/rs:fill:500:500/plain/local:///content/uploads/2025/10/photo.jpg` |
| `/content/uploads/sites/2/2025/10/photo.jpg` | `/insecure/plain/local:///content/uploads/sites/2/2025/10/photo.jpg` |

### Signed URLs

Use `vcl/includes/imageproxy.signed.vcl` when imgproxy runs with `IMGPROXY_KEY` / `IMGPROXY_SALT` and WordPress signs its URLs ([beapi-auto-imgproxy](https://github.com/BeAPI/beapi-auto-imgproxy) >= 1.1.0 with `IMG_PROXY_KEY` / `IMG_PROXY_SALT`). imgproxy then rejects `/insecure/...` URLs, so the unsigned module cannot be used.

imgproxy must also trust the fixed signature Varnish uses for plain upload URLs (`IMGPROXY_TRUSTED_SIGNATURES=varnish-plain`, see [imgproxy service configuration](#imgproxy-service-configuration)).

- Same routing and rewriting as the unsigned module, with the signature (43 URL-safe base64 characters) as first segment instead of `insecure`.
- Plain upload URLs (no signature, no option) also go to imgproxy, with the `varnish-plain` signature: same AVIF/WebP conversion as the unsigned module.
- `varnish-plain` is not 43 characters long: a browser sending `/varnish-plain/{options}/...` is not routed to imgproxy.
- The rewrite keeps the URL as encoded by the browser, as covered by the signature.
- A wrong signature gets a `403` from imgproxy.

| Incoming URL | Rewritten URL sent to imgproxy |
|---|---|
| `/{signature}/app/uploads/2025/10/photo.jpg` | `/{signature}/plain/local:///app/uploads/2025/10/photo.jpg` |
| `/{signature}/rs:fill:500:500/app/uploads/2025/10/photo.jpg` | `/{signature}/rs:fill:500:500/plain/local:///app/uploads/2025/10/photo.jpg` |
| `/{signature}/app/uploads/sites/2/2025/10/photo.jpg` | `/{signature}/plain/local:///app/uploads/sites/2/2025/10/photo.jpg` |
| `/app/uploads/2025/10/photo.jpg` | `/varnish-plain/plain/local:///app/uploads/2025/10/photo.jpg` |

### imgproxy service configuration

The VCL only rewrites URLs: the imgproxy service must match it.

| Variable | Value | Module |
|---|---|---|
| `IMGPROXY_ALLOWED_SOURCES` | `local://` | both |
| `IMGPROXY_LOCAL_FILESYSTEM_ROOT` | directory holding `app/uploads/` (or `content/uploads/`), e.g. `/images/` | both |
| `IMGPROXY_AUTO_WEBP` / `IMGPROXY_AUTO_AVIF` | `true` to convert images per `Accept` | both |
| `IMGPROXY_KEY` / `IMGPROXY_SALT` | same hex pair as WordPress (`IMG_PROXY_KEY` / `IMG_PROXY_SALT`) | signed only |
| `IMGPROXY_TRUSTED_SIGNATURES` | `varnish-plain` | signed only |

- **imgproxy must listen on localhost only** (e.g. `127.0.0.1:8083:8080` in Docker Compose), reached by Varnish and never exposed publicly. The `varnish-plain` signature is public: anyone who reaches imgproxy directly can use it with any processing option, which bypasses the URL signing.
- Mount the uploads read-only so that `local://` paths match the URL: the file behind `/app/uploads/2025/10/photo.jpg` must be `${IMGPROXY_LOCAL_FILESYSTEM_ROOT}app/uploads/2025/10/photo.jpg` (e.g. mount `web/app/uploads/` on `/images/app/uploads/`).
- With `IMGPROXY_AUTO_WEBP` / `IMGPROXY_AUTO_AVIF` / `IMGPROXY_AUTO_JXL`, imgproxy answers with `Vary: Accept`. For requests routed to imgproxy, the modules keep only `image/jxl`, `image/avif` and `image/webp` in `Accept`, in this order, so that every browser shares the same cache variants instead of one per `Accept` string. Without `IMGPROXY_AUTO_JXL`, browsers that accept JPEG XL get their own variant of the same image.
- Without option, imgproxy still re-encodes the image (default quality, metadata stripped, AVIF/WebP per `Accept`). Default options for every URL, `varnish-plain` included, go in imgproxy's `default` preset (`IMGPROXY_PRESETS`), not in the VCL.

## Cache key (hash)

- **Pages**: Protocol (X-Forwarded-Proto), Accept-Encoding (normalized), optional Cookie (when WordPress-related cookies are present), plus default (host, URL, etc.).
- **Static files**: Protocol, Accept-Encoding (normalized), and URL path only (no cookie, **no host** in hash).
  Exception: `.txt` and `.xml` files (`robots.txt`, XML sitemaps) also include the host, since WordPress generates them per site.

### Static files: shared vs per-domain cache

By default, static files are cached **without the host in the hash key**. This means a file at the same path on two different domains shares a single cache entry:

```
domain1.com/app/uploads/photo.jpg  ──┐
                                     ├──> same cache entry
domain2.com/app/uploads/photo.jpg  ──┘
```

This is optimal for **WordPress multisite** setups where uploads are physically shared across domains (same files, same paths).

If your domains serve **different static files at the same path** (e.g. different themes per domain), you need per-domain caching. In `vcl_hash`, find the `else` branch for static files and add `hash_data(req.http.host)`:

```vcl
    } else {
        hash_data(req.url);
        hash_data(req.http.host);
        return (lookup);
    }
```

This change is also documented inline in `default.vcl` (search for "cache static files per domain").

## License

GPL v2. See [LICENSE](LICENSE).

## Author

[BeAPI](https://beapi.fr)
