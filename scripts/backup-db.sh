#!/usr/bin/env bash
set -euo pipefail

# Automated PostgreSQL Database Backup Script for Vertex Docs
# Run daily via crontab: 0 2 * * * /path/to/scripts/backup-db.sh

BACKUP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/backups"
mkdir -p "$BACKUP_DIR"

TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
BACKUP_FILE="$BACKUP_DIR/vertex_docs_db_${TIMESTAMP}.sql.gz"

echo "[Backup] Starting automated PostgreSQL backup to $BACKUP_FILE..."

if command -v docker &> /dev/null && docker ps | grep -q vertex_docs_postgres; then
    docker exec -t vertex_docs_postgres pg_dump -U "${DB_USER:-vertex_docs_app}" "${DB_NAME:-vertex_docs_db}" | gzip > "$BACKUP_FILE"
else
    pg_dump -U "${DB_USER:-vertex_docs_app}" -h "${DB_HOST:-localhost}" -d "${DB_NAME:-vertex_docs_db}" | gzip > "$BACKUP_FILE"
fi

echo "[Backup] Backup completed successfully: $BACKUP_FILE"

# Retention policy: Purge backups older than 30 days
find "$BACKUP_DIR" -name "*.sql.gz" -type f -mtime +30 -delete
echo "[Backup] 30-day retention sweep finished."
