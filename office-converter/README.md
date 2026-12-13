# JM Vertex Docs — Isolated Native LibreOffice Worker (`office-converter`)

Standalone HTTP microservice wrapping native headless LibreOffice (`soffice`) for high-fidelity conversion of `DOC`, `DOCX`, `XLS`, `XLSX`, `PPT`, and `PPTX` documents to PDF **without Docker**.

> **Important Deployment Rule:** Do **not** install or run LibreOffice inside the existing Render Free (512 MB RAM) Node backend container. Run this worker either locally during development/testing or on a separate Linux host (`>= 1.5–2 GB` RAM) managed by `systemd`.

---

## Security & Resource Controls

- **Unprivileged OS Account:** Systemd unit runs under `User=vertex-lo` / `Group=vertex-lo` with `NoNewPrivileges=yes`, `ProtectSystem=strict`, `ProtectHome=yes`, and `PrivateTmp=yes`.
- **Outbound Network Restriction:** `IPAddressDeny=any` + `IPAddressAllow=localhost` blocks SSRF / XXE / external spreadsheet link fetches at OS firewall level.
- **Macro & External Link Hardening:** Writes an ephemeral `user/registrymodifications.xcu` inside every job's isolated `-env:UserInstallation` setting `MacroSecurityLevel=3` and `DisableMacrosExecution=true`.
- **Validation Before Execution:** Enforces `25 MB` max input, `150 MB` max unpacked ZIP size, `100:1` max compression ratio, `10,000` max entries, ZIP path-traversal checks, `<!DOCTYPE`/`<!ENTITY` DTD rejection, and OLE2/ZIP encryption checks before launching `soffice`.
- **Concurrency & Timeout:** Serializes conversion (`MAX_CONCURRENT_JOBS=1`, bounded wait queue) and kills any hung `soffice` process tree via `SIGKILL`/`taskkill` at `45s`.
- **Ephemeral Cleanup:** Every job uses a UUID temp working dir and UUID user profile deleted inside `try/finally`, backed by a 5-minute stale-dir reaper.

---

## Metric-Compatible Fonts (Linux Worker)

Windows proprietary fonts (`Calibri`, `Cambria`, `Arial`, `Times New Roman`, `Segoe UI`) are not bundled in standard Linux distributions. Install these free open-source metric-compatible packages directly on the Linux worker (via `apt-get`, no Docker):

- `fonts-crosextra-carlito` (metric-compatible with `Calibri`)
- `fonts-crosextra-caladea` (metric-compatible with `Cambria`)
- `fonts-liberation` (metric-compatible with `Arial`, `Times New Roman`, `Courier New`)
- `fonts-noto-core` & `fonts-dejavu-core` (Unicode, accented scripts, CJK fallback)

---

## Local Development Setup

### Windows / macOS / Linux Local Testing

1. Install LibreOffice desktop/headless directly on your machine (no Docker needed):
   - **Windows:** Install official LibreOffice (`https://www.libreoffice.org/download/download-libreoffice/`) so `C:\Program Files\LibreOffice\program\soffice.exe` exists (or set `LIBREOFFICE_BIN`).
   - **Ubuntu/Debian:** `sudo apt-get install --no-install-recommends libreoffice-writer libreoffice-calc libreoffice-impress fonts-liberation fonts-crosextra-carlito fonts-crosextra-caladea fonts-noto-core`
2. Build or start the worker locally:
   ```powershell
   cd office-converter
   $env:INTERNAL_SERVICE_SECRET = "replace_with_your_32plus_char_local_dev_secret"
   npm run build
   npm start
   ```
   Or run directly with Node 24:
   ```powershell
   $env:INTERNAL_SERVICE_SECRET = "replace_with_your_32plus_char_local_dev_secret"
   npm run dev
   ```
3. Point local `backend/.env` to the worker:
   ```env
   OFFICE_CONVERTER_URL=http://127.0.0.1:8001
   OFFICE_CONVERTER_SECRET=<same secret as worker INTERNAL_SERVICE_SECRET>
   ```
4. Verify health:
   ```powershell
   curl http://127.0.0.1:8001/health
   ```
