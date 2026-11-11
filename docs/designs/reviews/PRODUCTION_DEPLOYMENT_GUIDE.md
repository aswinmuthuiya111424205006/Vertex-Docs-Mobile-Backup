# Vertex Docs Backend — Production Deployment Guide

**Target Architecture:** Production Cloud Infrastructure  
**Stack:** Node.js 20+, Express.js 5, TypeScript 6, Prisma ORM, PostgreSQL 15+, Redis (optional), Nginx, PM2 / Docker  
**Date:** November 11, 2026  

---

## 1. System Architecture Overview

```
                      ┌────────────────────────────────────────┐
                      │    Vertex Docs Mobile (Android App)    │
                      └───────────────────┬────────────────────┘
                                          │ HTTPS (TLS 1.3)
                                          ▼
                      ┌────────────────────────────────────────┐
                      │       Nginx Reverse Proxy & SSL        │
                      │       (Let's Encrypt / Cloudflare)     │
                      └───────────────────┬────────────────────┘
                                          │ HTTP (Port 5000)
                                          ▼
                      ┌────────────────────────────────────────┐
                      │     Vertex Docs Node.js Backend        │
                      │     (PM2 Cluster / Docker Container)   │
                      └───┬───────────────┬────────────────┬───┘
                          │               │                │
            Prisma Query  │     AWS S3    │   Nodemailer   │  Razorpay SDK
                          ▼               ▼                ▼
     ┌──────────────────────┐  ┌─────────────┐  ┌──────────────┐  ┌───────────────┐
     │ PostgreSQL Database  │  │ Object Vault│  │ SMTP Gateway │  │ Payment APIs  │
     │ (AWS RDS / Supabase) │  │  (S3 / R2)  │  │  (SendGrid)  │  │  (Webhooks)   │
     └──────────────────────┘  └─────────────┘  └──────────────┘  └───────────────┘
```

---

## 2. Server Prerequisites & Environment

### 2.1 Hardware Sizing Recommendations
- **Minimum (Up to 1,000 active users):** 2 vCPU, 4 GB RAM, 40 GB NVMe SSD (Ubuntu 22.04 LTS or 24.04 LTS).
- **Recommended (Production High Availability):** 4 vCPU, 8 GB RAM, 100 GB NVMe SSD.

### 2.2 Software Requirements
- Node.js `v20.x` LTS or `v22.x` LTS.
- NPM `v10.x`+.
- PostgreSQL `15` or `16` with SSL enabled.
- Nginx with HTTP/2 and TLS 1.3.
- PM2 (`npm install -g pm2`).

---

## 3. Step-by-Step Backend Deployment

### Step 1: Clone & Configure Repository
```bash
# Clone to production directory
git clone https://github.com/Aswin9342373834/Vertex-Docs-Mobile-App-Development.git /var/www/vertex-docs
cd /var/www/vertex-docs/vertex-docs-backend

# Install production dependencies
npm ci --omit=dev
```

### Step 2: Configure Production Environment Variables
Create `/var/www/vertex-docs/vertex-docs-backend/.env` based on `.env.production.example`:
```bash
cp .env.production.example .env
nano .env
```
Ensure you provide:
- `NODE_ENV=production`
- `DATABASE_URL` with `sslmode=require`.
- High-entropy cryptographic secrets:
  ```bash
  openssl rand -base64 48
  ```
- Razorpay live credentials (`RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`, `RAZORPAY_WEBHOOK_SECRET`).
- SMTP credentials for password resets and signature request invitations.

### Step 3: Run Database Migrations
```bash
# Apply Prisma schema migrations to production database
npx prisma migrate deploy

# Generate Prisma Client
npx prisma generate
```

### Step 4: Build TypeScript Artifacts
```bash
npm run build
```
Verify that `dist/server.js` is generated.

---

## 4. Process Management with PM2

Create `ecosystem.config.js` in `vertex-docs-backend`:
```javascript
module.exports = {
  apps: [
    {
      name: "vertex-docs-api",
      script: "dist/server.js",
      instances: "max", // Cluster mode utilizing all CPU cores
      exec_mode: "cluster",
      autorestart: true,
      watch: false,
      max_memory_restart: "1G",
      env_production: {
        NODE_ENV: "production",
        PORT: 5000,
      },
    },
  ],
};
```

Launch the cluster:
```bash
pm2 start ecosystem.config.js --env production
pm2 save
pm2 startup
```

---

## 5. Nginx Reverse Proxy & SSL Configuration

Create `/etc/nginx/sites-available/vertexdocs.conf`:
```nginx
server {
    server_name api.vertexdocs.com;

    client_max_body_size 30M;

    location / {
        proxy_pass http://127.0.0.1:5000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection 'upgrade';
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_cache_bypass $http_upgrade;
        proxy_read_timeout 60s;
        proxy_connect_timeout 60s;
    }

    # Restrict hidden files
    location ~ /\. {
        deny all;
    }
}
```

Enable site and acquire SSL certificate:
```bash
ln -s /etc/nginx/sites-available/vertexdocs.conf /etc/nginx/sites-enabled/
nginx -t
systemctl reload nginx

# Install Certbot and generate SSL
sudo apt install certbot python3-certbot-nginx -y
sudo certbot --nginx -d api.vertexdocs.com
```

---

## 6. Automated Database Backup Procedure

Set up a daily automated backup script at `/usr/local/bin/backup-vertex-db.sh`:
```bash
#!/bin/bash
BACKUP_DIR="/var/backups/vertex-docs"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
FILENAME="$BACKUP_DIR/vertex_db_$TIMESTAMP.sql.gz"

mkdir -p $BACKUP_DIR

# Run pg_dump with compression
pg_dump -U vertex_admin -h 127.0.0.1 -d vertex_docs_db | gzip > $FILENAME

# Keep only the last 30 days of backups
find $BACKUP_DIR -type f -name "*.sql.gz" -mtime +30 -delete

echo "[$(date)] Backup completed: $FILENAME" >> /var/log/vertex-db-backup.log
```

Schedule in crontab (`crontab -e`):
```cron
# Run daily at 02:00 UTC
0 2 * * * /usr/local/bin/backup-vertex-db.sh
```

---

## 7. Verification & Health Check

After deployment, test the endpoint from an external network:
```bash
curl -I https://api.vertexdocs.com/health
```
Expected response:
```http
HTTP/2 200 
content-type: application/json; charset=utf-8
```
Payload:
```json
{"status":"healthy","database":"connected","timestamp":"2026-11-11T13:00:00.000Z"}
```
