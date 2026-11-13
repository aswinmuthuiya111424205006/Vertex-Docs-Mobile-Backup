# Automated PostgreSQL Database Restore Script for Vertex Docs (Windows)
param(
    [Parameter(Mandatory=$true)]
    [string]$BackupZipFile,
    [string]$DbUser = "vertex_docs_app",
    [string]$DbName = "vertex_docs_db",
    [string]$DbHost = "localhost",
    [string]$DbPassword = $env:DB_PASSWORD
)

if (!(Test-Path $BackupZipFile)) {
    Write-Error "[Restore] Backup file not found: $BackupZipFile"
    exit 1
}

$TempDir = Join-Path $PSScriptRoot "..\backups\temp_restore"
if (Test-Path $TempDir) { Remove-Item $TempDir -Recurse -Force }
New-Item -ItemType Directory -Path $TempDir -Force | Out-Null

Write-Host "[Restore] Extracting backup archive $BackupZipFile..."
Expand-Archive -Path $BackupZipFile -DestinationPath $TempDir -Force

$SqlFile = Get-ChildItem -Path $TempDir -Filter "*.sql" | Select-Object -First 1
if (!$SqlFile) {
    Write-Error "[Restore] No .sql dump file found inside archive."
    exit 1
}

Write-Host "[Restore] Restoring database from $($SqlFile.FullName)..."
if ($DbPassword) {
    $env:PGPASSWORD = $DbPassword
}

if (Get-Command docker -ErrorAction SilentlyContinue) {
    Get-Content $SqlFile.FullName | docker exec -i vertex_docs_postgres psql -U $DbUser -d $DbName
} elseif (Get-Command psql -ErrorAction SilentlyContinue) {
    psql -U $DbUser -h $DbHost -d $DbName -f $SqlFile.FullName
} else {
    Write-Error "[Restore] Neither docker nor psql found on system PATH."
    exit 1
}

Remove-Item $TempDir -Recurse -Force
Write-Host "[Restore] Database restored successfully from backup."
