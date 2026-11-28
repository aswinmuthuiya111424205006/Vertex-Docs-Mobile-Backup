# JM Vertex Docs — Authenticated Local Ollama Proxy

This lightweight Node.js proxy exposes **only** safe inference endpoints from your local Ollama daemon (`http://127.0.0.1:11434`) on `http://127.0.0.1:8787` behind a constant-time Bearer token check, rate limiting, 1 MB body cap, and request timeouts.

## Security Controls
- **Loopback-only binding**: Binds exclusively to `127.0.0.1:8787` (never `0.0.0.0`).
- **Fail-closed startup**: Refuses to start if `OLLAMA_PROXY_TOKEN` is missing or shorter than 32 characters.
- **Constant-time auth**: Validates `Authorization: Bearer <token>` using SHA-256 + `crypto.timingSafeEqual`.
- **Strict route allowlist**: Allows only `GET /api/tags`, `POST /api/chat`, and `POST /api/generate`. Administrative routes (`/api/pull`, `/api/push`, `/api/delete`, `/api/create`, `/api/copy`, `/api/blobs`, `/api/show`) are blocked with `403 Forbidden`.
- **Resource limits**: 1 MB max request body (`413`), 65s upstream timeout (`504`), and 30 req/min rate limit (`429`).
- **Streaming**: Pipes NDJSON chunks from Ollama directly to the caller without full-response buffering.
- **No secret logging**: Never logs tokens, headers, or document prompts.

## Windows PowerShell Startup Instructions

1. **Generate a strong random token** (do not commit it):
   ```powershell
   $env:OLLAMA_PROXY_TOKEN = -join ((1..32) | ForEach-Object { "{0:x2}" -f (Get-Random -Maximum 256) })
   ```

2. **Ensure Ollama is running locally** on `127.0.0.1:11434` with `qwen3:1.7b` pulled:
   ```powershell
   ollama list
   ```

3. **Start the authenticated local proxy** (in PowerShell Window 1):
   ```powershell
   node tools/ollama-tunnel-proxy/proxy.mjs
   ```

4. **Start Cloudflare Quick Tunnel targeting ONLY port 8787** (in PowerShell Window 2):
   ```powershell
   cloudflared tunnel --url http://127.0.0.1:8787
   ```
   Copy the generated `https://<random>.trycloudflare.com` URL.

5. **Configure Backend Environment (Development / Staging Only)**:
   Set these environment variables on your backend instance (never in Flutter or Git):
   - `AI_PROVIDER=ollama` (or `auto`)
   - `OLLAMA_BASE_URL=https://<random>.trycloudflare.com`
   - `OLLAMA_API_KEY=<same OLLAMA_PROXY_TOKEN>`
   - `OLLAMA_MODEL=qwen3:1.7b`
   - `OLLAMA_TUNNEL_ENABLED=true`
   - `OLLAMA_TUNNEL_ALLOWED_EMAILS=your-dev-email@example.com`
