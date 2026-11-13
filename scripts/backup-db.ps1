# Automated PostgreSQL Database Backup Script for Vertex Docs (Windows)
# Run daily or on automated Task Scheduler

param(
    [string]$DbUser = "vertex_docs_app",
    [string]$DbName = "vertex_docs_db",
    [string]$DbHost = "localhost",
    [string]$DbPassword = $env:DB_PASSWORD
)

$BackupDir = Join-Path $PSScriptRoot "..\backups"
if (!(Test-Path $BackupDir)) {
    New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
}

$Timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$SqlFile = Join-Path $BackupDir "${DbName}_${Timestamp}.sql"
$ZipFile = "$SqlFile.zip"

Write-Host "[Backup] Starting automated PostgreSQL backup to $ZipFile..."

if ($DbPassword) {
    $env:PGPASSWORD = $DbPassword
}

# 1. Execute pg_dump
if (Get-Command docker -ErrorAction SilentlyContinue) {
    docker exec -t vertex_docs_postgres pg_dump -U $DbUser $DbName > $SqlFile
} elseif (Get-Command pg_dump -ErrorAction SilentlyContinue) {
    pg_dump -U $DbUser -h $DbHost -d $DbName -f $SqlFile
} else {
    Write-Error "[Backup] Neither docker nor pg_dump found on system PATH."
    exit 1
}

# 2. Compress using native Windows PowerShell zip compression
if (Test-Path $SqlFile) {
    Compress-Archive -Path $SqlFile -DestinationPath $ZipFile -Force
    Remove-Item $SqlFile -Force
    Write-Host "[Backup] Backup completed successfully: $ZipFile ($( (Get-Item $ZipFile).Length / 1KB ) KB)"
} else {
    Write-Error "[Backup] Dump file was not created."
    exit 1
}

# 3. Retention policy: Purge backups older than 30 days
Get-ChildItem -Path $BackupDir -Filter "*.zip" | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-30) } | Remove-Item -Force
Write-Host "[Backup] 30-day retention sweep finished."
