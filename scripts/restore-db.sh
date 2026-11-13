#!/usr/bin/env bash
set -euo pipefail

# Automated PostgreSQL Database Restore Script for Vertex Docs (Linux/macOS)
if [ "$#" -ne 1 ]; then
    echo "Usage: $0 <path_to_backup.sql.gz>"
    exit 1
fi

BACKUP_FILE="$1"
DB_USER="${DB_USER:-vertex_docs_app}"
DB_NAME="${DB_NAME:-vertex_docs_db}"
DB_HOST="${DB_HOST:-localhost}"

if [ ! -f "$BACKUP_FILE" ]; then
    echo "[Restore] Error: Backup file not found: $BACKUP_FILE"
    exit 1
fi

echo "[Restore] Restoring database $DB_NAME from $BACKUP_FILE..."

if command -v docker &> /dev/null && docker ps | grep -q vertex_docs_postgres; then
    gunzip -c "$BACKUP_FILE" | docker exec -i vertex_docs_postgres psql -U "$DB_USER" -d "$DB_NAME"
else
    gunzip -c "$BACKUP_FILE" | psql -U "$DB_USER" -h "$DB_HOST" -d "$DB_NAME"
fi

echo "[Restore] Database restored successfully from backup."
