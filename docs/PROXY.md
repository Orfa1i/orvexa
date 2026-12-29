# Orvexa Reverse Proxy & Mandatory TLS Termination (`PROXY.md`)

> **CRITICAL SECURITY REQUIREMENT — DO NOT EXPOSE BLOOD DIRECTLY**
>
> **Running Blood's HTTP server (`pkg/http`) on any non-loopback interface (`0.0.0.0`, LAN IP, or public IP) or without a TLS-terminating reverse proxy in front is strictly unacceptable.**
>
> In Blood `0.0.26`, `std.crypto`, BLAKE3 (`std.hash.Blake3`), and all Blood TLS packages (`pkg/tls`, `pkg/tls.io`, `pkg/http.tls`, `pkg/tls.openssl`) are **unaudited pre-alpha code** and explicitly marked by the Blood toolchain as **not for production**.
>
> Orvexa **must** bind plain HTTP strictly to loopback (`127.0.0.1:8080`, matching `orvexa.api.DEFAULT_API_PORT = 8080`) and terminate all external TLS 1.2/1.3 traffic in **Caddy** or **nginx** on the same host (or over an isolated loopback/host-local socket).

---

## 1. Architecture & Network Boundary

```text
  [Clinician Workstation / Web Client / API Caller]
                        │
                        │  HTTPS (TCP 443) — TLS 1.2 / 1.3
                        ▼
        ┌───────────────────────────────┐
        │   Caddy or nginx Edge Proxy   │  0.0.0.0:443 / [::]:443
        │  - TLS 1.2 / 1.3 termination  │  (80 -> 443 permanent redirect)
        │  - Security headers           │
        │  - Body size limit (1 MiB)    │
        │  - Per-IP & per-tenant limits │
        │  - PHI-free access logging    │
        └───────────────┬───────────────┘
                        │
                        │  Plain HTTP/1.1 over loopback ONLY
                        │  127.0.0.1:8080 (never externally reachable)
                        ▼
        ┌───────────────────────────────┐
        │     Orvexa API (Blood)        │  127.0.0.1:8080
        │  - pkg/http (no pkg/tls)      │
        │  - TenantScope auth & routing │
        │  - Zero PHI in logs/errors    │
        └───────────────────────────────┘
```

### Mandatory Proxy Controls

| Control | Requirement | Purpose |
|---|---|---|
| **Upstream bind** | `127.0.0.1:8080` only | Prevents bypassing TLS/headers/rate-limits and keeps Blood off public NICs. |
| **TLS versions** | TLS 1.2 & TLS 1.3 only (TLS 1.0/1.1/SSLv3 disabled) | Eliminates weak protocol downgrade attacks. |
| **Security headers** | `Strict-Transport-Security`, `Content-Security-Policy`, `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy` | Enforces HTTPS, prevents MIME sniffing, clickjacking, script injection, and PHI leakage via `Referer`. |
| **Request body limit** | `1 MiB` max for API payloads (`API_MAX_BODY_BYTES = 1_048_576`) | Mitigates memory exhaustion and JSON/buffer DoS against Blood's pre-alpha runtime. |
| **Rate limiting** | Per-IP and per-tenant limits (tighter limit on `POST /v1/cases`) | Prevents noisy-neighbor starvation across tenants and inference/pipeline flooding. |
| **Header sanitization** | Strip/overwrite client-supplied `X-Forwarded-*` and `X-Real-IP` | Prevents IP/scheme spoofing. |
| **Access logging** | No query strings, no `Authorization`, no `Idempotency-Key`, no request/response bodies | Preserves the Zero-PHI-in-logs invariant at the edge proxy layer. |

---

## 2. Production-Shaped Caddy Configuration (`Caddyfile`)

> **Note on Caddy rate limiting:** Caddy's `rate_limit` directive is provided by the standard [`caddy-ratelimit`](https://github.com/mholt/caddy-ratelimit) module (compile Caddy with `xcaddy build --with github.com/mholt/caddy-ratelimit`). All other directives below are built into upstream Caddy v2.

```caddyfile
{
	# Disable admin API on non-loopback; keep admin socket local-only
	admin 127.0.0.1:2019

	# Enforce modern TLS defaults globally
	servers {
		protocols h1 h2
		timeouts {
			read_body 15s
			read_header 5s
			write 30s
			idle 2m
		}
	}
}

# Redirect all plain HTTP traffic to HTTPS (handled automatically by Caddy,
# explicit block ensures strict 308 redirect without serving any content).
http://orvexa.example.org {
	redir https://{host}{uri} 308
}

orvexa.example.org {
	# 1. TLS 1.2 / 1.3 Termination (never in Blood)
	tls {
		protocols tls1.2 tls1.3
		ciphers TLS_ECDHE_ECDSA_WITH_AES_256_GCM_SHA384 TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384 TLS_ECDHE_ECDSA_WITH_CHACHA20_POLY1305_SHA256 TLS_ECDHE_RSA_WITH_CHACHA20_POLY1305_SHA256 TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256 TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256
	}

	# 2. PHI-Free Access Logging
	# Omit query strings, Authorization headers, idempotency keys, and bodies so no PHI or tokens reach disk logs.
	log {
		output file /var/log/caddy/orvexa-access.log {
			roll_size 50MiB
			roll_keep 10
		}
		format filter {
			wrap json
			fields {
				request>uri_path request>uri
				request>headers>Authorization delete
				request>headers>Cookie delete
				request>headers>Idempotency-Key delete
				request>headers>X-Idempotency-Key delete
				request>remote_ip ip_mask {
					ipv4 24
					ipv6 48
				}
			}
		}
	}

	# 3. Request Body Limit (1 MiB)
	request_body {
		max_size 1MB
	}

	# 4. Strict Security Headers
	header {
		Strict-Transport-Security "max-age=63072000; includeSubDomains; preload" always
		Content-Security-Policy "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self'; img-src 'self' data:; font-src 'self'; connect-src 'self'; object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'; upgrade-insecure-requests" always
		X-Content-Type-Options "nosniff" always
		X-Frame-Options "DENY" always
		Referrer-Policy "no-referrer" always
		Permissions-Policy "geolocation=(), microphone=(), camera=(), payment=(), usb=()" always
		Cross-Origin-Opener-Policy "same-origin" always
		Cross-Origin-Resource-Policy "same-origin" always
		-Server
		-X-Powered-By
	}

	# 5. Per-IP and Per-Tenant Rate Limiting
	# Requires github.com/mholt/caddy-ratelimit.
	rate_limit {
		# Per client IP baseline: 120 req/min across all routes
		zone orvexa_ip {
			key {remote_host}
			events 120
			window 1m
		}
		# Per-tenant limit keyed on X-Tenant-Id (fallback to IP when header absent)
		zone orvexa_tenant {
			match {
				header X-Tenant-Id *
			}
			key {http.request.header.X-Tenant-Id}
			events 600
			window 1m
		}
		# Tighter burst guard on case intake / AI pipeline trigger
		zone orvexa_intake {
			match {
				method POST
				path /v1/cases /v1/cases/*
			}
			key {http.request.header.X-Tenant-Id}:{remote_host}
			events 30
			window 1m
		}
	}

	# 6. Strict Loopback Proxy to Orvexa Blood HTTP Server
	reverse_proxy 127.0.0.1:8080 {
		# Reset/replace untrusted forwarding headers from clients
		header_up Host {upstream_hostport}
		header_up X-Real-IP {remote_host}
		header_up X-Forwarded-For {remote_host}
		header_up X-Forwarded-Proto https

		# Health probe against Blood's PHI-free readiness endpoint
		health_uri /healthz
		health_interval 10s
		health_timeout 2s
		health_status 200

		transport http {
			dial_timeout 3s
			response_header_timeout 30s
			read_timeout 30s
			write_timeout 15s
		}
	}
}
```

> **CSP Note:** `'wasm-unsafe-eval'` in `script-src` is included solely to allow Orvexa's `wasm32-unknown` `pkg/ui` web client bundle to instantiate WebAssembly. For an API-only deployment without the WASM web client, tighten `script-src` to `'none'` and `default-src` to `'none'`.

---

## 3. Production-Shaped nginx Configuration (`nginx.conf`)

All modules used below (`ngx_http_ssl_module`, `ngx_http_limit_req_module`, `ngx_http_limit_conn_module`, `ngx_http_headers_module`, `ngx_http_proxy_module`) are standard built-in nginx modules.

```nginx
user www-data;
worker_processes auto;
pid /run/nginx.pid;

events {
    worker_connections 2048;
    multi_accept on;
}

http {
    include       /etc/nginx/mime.types;
    default_type  application/octet-stream;

    # Prevent nginx version disclosure
    server_tokens off;

    # -------------------------------------------------------------------------
    # 1. PHI-Free Access Logging
    # Uses $uri (normalized path without query string) instead of $request,
    # and omits Authorization / Cookie / Idempotency-Key / request bodies so PHI never hits logs.
    # -------------------------------------------------------------------------
    log_format orvexa_no_phi escape=json '{'
        '"time":"$time_iso8601",'
        '"method":"$request_method",'
        '"path":"$uri",'
        '"status":$status,'
        '"bytes":$body_bytes_sent,'
        '"request_time":$request_time,'
        '"upstream_time":"$upstream_response_time",'
        '"tenant_present":"$has_tenant_header"'
    '}';

    access_log /var/log/nginx/orvexa-access.log orvexa_no_phi;
    error_log  /var/log/nginx/orvexa-error.log warn;

    # -------------------------------------------------------------------------
    # 2. Request Body & Timeout Hardening
    # -------------------------------------------------------------------------
    client_max_body_size       1m;
    client_body_buffer_size    16k;
    client_header_buffer_size  4k;
    large_client_header_buffers 4 8k;
    client_body_timeout        15s;
    client_header_timeout      5s;
    send_timeout               30s;
    keepalive_timeout          65s;

    # -------------------------------------------------------------------------
    # 3. Per-IP and Per-Tenant Rate Limiting Zones
    # -------------------------------------------------------------------------
    map $http_x_tenant_id $has_tenant_header {
        ""      "0";
        default "1";
    }

    # If X-Tenant-Id is missing, key falls back to client IP so unauthenticated
    # callers cannot share or exhaust a single empty-string bucket.
    map $http_x_tenant_id $tenant_limit_key {
        ""      "ip:$binary_remote_addr";
        default "tenant:$http_x_tenant_id";
    }

    # Key only POST /v1/cases* for tighter AI pipeline intake rate limiting
    map "$request_method:$uri" $intake_limit_key {
        ~^POST:/v1/cases  "$tenant_limit_key";
        default           "";
    }

    limit_req_status  429;
    limit_conn_status 429;

    # Per-IP baseline: 20 req/s (burst 40)
    limit_req_zone  $binary_remote_addr zone=orvexa_ip:10m     rate=20r/s;
    # Per-tenant quota: 100 req/s (burst 150)
    limit_req_zone  $tenant_limit_key   zone=orvexa_tenant:20m rate=100r/s;
    # Case intake / LLM pipeline trigger: 30 req/m (burst 10)
    limit_req_zone  $intake_limit_key   zone=orvexa_intake:20m rate=30r/m;
    # Concurrent connections per IP
    limit_conn_zone $binary_remote_addr zone=orvexa_conn_ip:10m;

    # -------------------------------------------------------------------------
    # 4. Strict Loopback Upstream (Blood pkg/http on 127.0.0.1:8080 ONLY)
    # -------------------------------------------------------------------------
    upstream orvexa_loopback {
        server 127.0.0.1:8080 max_fails=3 fail_timeout=10s;
        keepalive 32;
    }

    # Redirect all plain HTTP traffic to HTTPS
    server {
        listen 80;
        listen [::]:80;
        server_name orvexa.example.org;
        return 308 https://$host$request_uri;
    }

    # TLS 1.2 / 1.3 Termination Server
    server {
        listen 443 ssl http2;
        listen [::]:443 ssl http2;
        server_name orvexa.example.org;

        # 5. TLS 1.2 / 1.3 Certificates & Ciphers
        ssl_certificate     /etc/ssl/orvexa/fullchain.pem;
        ssl_certificate_key /etc/ssl/orvexa/privkey.pem;
        ssl_protocols       TLSv1.2 TLSv1.3;
        ssl_ciphers         ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256;
        ssl_prefer_server_ciphers on;
        ssl_session_timeout 1d;
        ssl_session_cache   shared:OrvexaTLS:10m;
        ssl_session_tickets off;

        # 6. Strict Security Headers (applied to all responses, including 4xx/5xx)
        add_header Strict-Transport-Security "max-age=63072000; includeSubDomains; preload" always;
        add_header Content-Security-Policy   "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self'; img-src 'self' data:; font-src 'self'; connect-src 'self'; object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'; upgrade-insecure-requests" always;
        add_header X-Content-Type-Options    "nosniff" always;
        add_header X-Frame-Options           "DENY" always;
        add_header Referrer-Policy           "no-referrer" always;
        add_header Permissions-Policy        "geolocation=(), microphone=(), camera=(), payment=(), usb=()" always;
        add_header Cross-Origin-Opener-Policy   "same-origin" always;
        add_header Cross-Origin-Resource-Policy "same-origin" always;

        # 7. Rate & Connection Limits
        limit_conn orvexa_conn_ip 50;
        limit_req  zone=orvexa_ip     burst=40  nodelay;
        limit_req  zone=orvexa_tenant burst=150 nodelay;
        limit_req  zone=orvexa_intake burst=10  nodelay;

        # 8. Proxy to Orvexa Loopback HTTP
        location / {
            proxy_pass http://orvexa_loopback;
            proxy_http_version 1.1;
            proxy_set_header Connection "";

            # Overwrite any client-spoofed forwarding headers
            proxy_set_header Host              $host;
            proxy_set_header X-Real-IP         $remote_addr;
            proxy_set_header X-Forwarded-For   $remote_addr;
            proxy_set_header X-Forwarded-Proto https;

            proxy_connect_timeout 3s;
            proxy_send_timeout    15s;
            proxy_read_timeout    30s;

            # Do not leak upstream internal headers
            proxy_hide_header X-Powered-By;
            proxy_hide_header Server;
        }
    }
}
```

---

## 4. Operational Verification Checklist

Run these checks before exposing any Orvexa deployment:

1. **Verify Blood listens on loopback only (no wildcard/public bind):**
   - Linux: `ss -lntp | grep 8080` must show `127.0.0.1:8080` (never `0.0.0.0:8080` or `*:8080`).
   - Windows: `netstat -ano -p TCP | findstr :8080` must show `127.0.0.1:8080`.
2. **Verify TLS 1.0 / 1.1 rejection and TLS 1.2 / 1.3 acceptance:**
   - `openssl s_client -connect orvexa.example.org:443 -tls1_1` must fail handshake.
   - `openssl s_client -connect orvexa.example.org:443 -tls1_3` must succeed.
3. **Verify mandatory security headers on both `200` and `4xx` responses:**
   - `curl -sI https://orvexa.example.org/healthz` must return `Strict-Transport-Security`, `Content-Security-Policy`, `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, and `Referrer-Policy: no-referrer`.
4. **Verify request body limit enforcement (`413 Content Too Large`):**
   - Sending `> 1 MiB` payload to `POST /v1/cases` must be rejected by the proxy (`413`) before reaching Orvexa.
5. **Verify rate limiting (`429 Too Many Requests`):**
   - Exceeding burst on `POST /v1/cases` must return `429` from the proxy.
6. **Verify PHI-free proxy logs:**
   - Inspect `/var/log/caddy/orvexa-access.log` or `/var/log/nginx/orvexa-access.log` after test traffic and assert zero query parameters, tokens, idempotency keys, or patient data appear.
