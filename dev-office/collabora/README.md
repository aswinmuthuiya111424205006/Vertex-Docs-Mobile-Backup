# Local Collabora Online Development Edition (CODE) Setup

**Important:** Collabora CODE is for **local development and testing only**. Do not deploy CODE to production or expose port `9980` to the internet.

## System Requirements
- **CPU:** 2+ cores recommended (`cpus: 2.0` configured in Compose)
- **RAM:** 2 GB minimum (`mem_limit: 2g` configured; ~150–300 MB per active document)
- **Disk:** ~2.5 GB free space for the `collabora/code:latest` container image and temporary session buffers

## Setup Steps (Local Development)
1. Install Docker Desktop (not currently installed on this host at initial setup time).
2. Copy `.env.example` to `.env` in `dev-office/collabora/` and set local credentials:
   ```powershell
   Copy-Item .env.example .env
   ```
3. Start Collabora CODE bound strictly to `127.0.0.1:9980`:
   ```powershell
   docker compose up -d
   ```
4. Verify discovery endpoint locally:
   ```powershell
   curl.exe -s http://127.0.0.1:9980/hosting/discovery
   ```
5. For USB-connected physical Android phone testing, forward both backend (`5000`) and CODE (`9980`):
   ```powershell
   adb reverse tcp:5000 tcp:5000
   adb reverse tcp:9980 tcp:9980
   ```
