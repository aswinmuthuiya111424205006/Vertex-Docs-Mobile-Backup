# Automated PostgreSQL Database Backup Script for Vertex Docs
# Run daily or on automated cron / task scheduler

$BackupDir = Join-Path $PSScriptRoot "..\backups"
if (!(Test-Path $BackupDir)) {
    New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
}

$Timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$BackupFile = Join-Path $BackupDir "vertex_docs_db_$Timestamp.sql.gz"

Write-Host "[Backup] Starting automated PostgreSQL backup to $BackupFile..."

# Execute pg_dump via Docker or local pg_dump
if (Get-Command docker -ErrorAction SilentlyContinue) {
    docker exec -t vertex_docs_postgres pg_dump -U vertex_docs_app vertex_docs_db | gzip > $BackupFile
} else {
    pg_dump -U vertex_docs_app -h localhost -d vertex_docs_db | gzip > $BackupFile
}

Write-Host "[Backup] Backup completed successfully: $BackupFile"

# Retention policy: Purge backups older than 30 days
Get-ChildItem -Path $BackupDir -Filter "*.sql.gz" | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-30) } | Remove-Item -Force
Write-Host "[Backup] 30-day retention sweep finished."
