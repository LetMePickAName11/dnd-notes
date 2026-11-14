# One command to run your own server (Windows PowerShell). Usage:
#   .\start.ps1            first run and every start: creates .env if needed, starts, waits until it's up
#   .\start.ps1 update     back up, download the newest version, then restart
#   .\start.ps1 backup     copy the database and uploads into .\backups\<date>, keeping the newest 14
#   .\start.ps1 logs       follow the app's log
#   .\start.ps1 stop       stop everything (your data stays)
#   .\start.ps1 admin ...  maintenance, e.g. ".\start.ps1 admin reset-link <username>" (see ".\start.ps1 admin help")
# If PowerShell refuses to run scripts: powershell -ExecutionPolicy Bypass -File .\start.ps1
param([string]$Command = "start", [Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest = @())
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

function Fail($message) { Write-Host "`nError: $message" -ForegroundColor Red; exit 1 }

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { Fail "Docker isn't installed. Get Docker Desktop from https://docs.docker.com/get-docker/ and run this again." }
docker compose version *> $null; if ($LASTEXITCODE -ne 0) { Fail "'docker compose' isn't available. Update Docker Desktop." }
docker info *> $null; if ($LASTEXITCODE -ne 0) { Fail "Docker isn't running. Start Docker Desktop and run this again." }

function Get-EnvValue($name) {
    if (-not (Test-Path .env)) { return "" }
    $line = Get-Content .env | Where-Object { $_ -match "^$name=" } | Select-Object -Last 1
    if ($line) { return $line.Substring($name.Length + 1) } else { return "" }
}

function Ensure-Env {
    if (-not (Test-Path .env)) {
        Copy-Item .env.example .env
        Write-Host "Created .env from .env.example."
    }
    if (-not (Get-EnvValue "POSTGRES_PASSWORD")) {
        $chars = [char[]]"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
        $bytes = New-Object byte[] 40
        [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
        $password = -join ($bytes | ForEach-Object { $chars[$_ % $chars.Length] })
        $content = Get-Content .env
        if ($content -match "^POSTGRES_PASSWORD=") {
            $content = $content -replace "^POSTGRES_PASSWORD=.*", "POSTGRES_PASSWORD=$password"
        } else {
            $content += "POSTGRES_PASSWORD=$password"
        }
        # UTF-8 without a byte order mark, which Docker Compose reads correctly (also on Windows PowerShell 5)
        [System.IO.File]::WriteAllLines((Join-Path $PSScriptRoot ".env"), [string[]]$content)
        Write-Host "Generated a database password in .env. Keep that file safe; it isn't needed anywhere else."
    }
    if (-not (Get-EnvValue "ADMIN_SETUP_TOKEN")) {
        $chars = [char[]]"abcdefghijklmnopqrstuvwxyz0123456789"
        $bytes = New-Object byte[] 12
        [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
        $token = -join ($bytes | ForEach-Object { $chars[$_ % $chars.Length] })
        $content = @(Get-Content .env)
        if ($content -match "^ADMIN_SETUP_TOKEN=") {
            $content = $content -replace "^ADMIN_SETUP_TOKEN=.*", "ADMIN_SETUP_TOKEN=$token"
        } else {
            $content += "ADMIN_SETUP_TOKEN=$token"
        }
        [System.IO.File]::WriteAllLines((Join-Path $PSScriptRoot ".env"), [string[]]$content)
    }
    Add-MissingSettings
}

# A newer version can bring new settings in .env.example. Ones missing from .env (set or commented out) are
# copied to its end with their comments and defaults; nothing already in .env is changed.
function Add-MissingSettings {
    $have = @{}
    foreach ($line in Get-Content .env) { if ($line -cmatch '^#?([A-Z_][A-Z0-9_]*)=') { $have[$Matches[1]] = $true } }
    $added = @()
    $names = @()
    $comments = @()
    foreach ($line in Get-Content .env.example) {
        if ($line -cmatch '^#?([A-Z_][A-Z0-9_]*)=') {
            $name = $Matches[1]
            if (-not $have.ContainsKey($name)) {
                $added += $comments
                $added += $line
                $names += $name
                $have[$name] = $true
            }
            $comments = @()
        } elseif ($line.StartsWith("#")) {
            $comments += $line
        } else {
            $comments = @()
        }
    }
    if ($added.Count -gt 0) {
        $content = @(Get-Content .env) + "" + "# --- Added from .env.example by a newer version ---" + $added
        [System.IO.File]::WriteAllLines((Join-Path $PSScriptRoot ".env"), [string[]]$content)
        Write-Host "Added new settings to the end of .env with their defaults: $($names -join ', ')"
    }
}

function Wait-UntilUp {
    $port = Get-EnvValue "PORT"; if (-not $port) { $port = "8080" }
    $url = "http://localhost:$port"
    Write-Host -NoNewline "Waiting for the app to start"
    for ($i = 0; $i -lt 90; $i++) {
        try {
            Invoke-WebRequest "$url/healthz" -UseBasicParsing -TimeoutSec 3 *> $null
            $public = Get-EnvValue "PUBLIC_URL"; if (-not $public) { $public = $url }
            Write-Host "`n`nRunning. Open $public"
            try {
                $options = Invoke-RestMethod "$url/api/auth/options" -TimeoutSec 3
                if ($options.isFirstAccount) {
                    Write-Host "Create your account first: it becomes the server's admin. Sign-up asks for this setup code: $(Get-EnvValue 'ADMIN_SETUP_TOKEN')"
                }
            } catch { }
            return
        } catch { Write-Host -NoNewline "."; Start-Sleep -Seconds 2 }
    }
    Fail "The app didn't come up within 3 minutes. See what happened with: .\start.ps1 logs"
}

function Backup {
    $dir = "backups\" + (Get-Date -Format "yyyy-MM-dd_HHmmss")
    New-Item -ItemType Directory -Force $dir | Out-Null
    docker compose exec -T db pg_dump -U dndnotes -d dndnotes -Fc -f /tmp/dndnotes.dump
    docker compose cp db:/tmp/dndnotes.dump "$dir\dndnotes.dump"
    docker compose cp app:/app/data "$dir\data"
    Write-Host "`nBacked up to $dir. Keep a copy somewhere other than this machine."
    # Keep the newest KEEP_BACKUPS (default 14); older ones are removed
    $keep = Get-EnvValue "KEEP_BACKUPS"; if (-not $keep) { $keep = 14 }
    Get-ChildItem backups -Directory | Sort-Object Name -Descending | Select-Object -Skip ([int]$keep) | Remove-Item -Recurse -Force
}

switch ($Command) {
    "start" {
        Ensure-Env
        docker compose up -d --build
        if ($LASTEXITCODE -ne 0) { Fail "Docker Compose couldn't start the app; see the message above. Settings are in .env." }
        Wait-UntilUp
    }
    "update" {
        Ensure-Env
        if ((docker compose ps --status running --services 2>$null) -contains "db") { Backup }
        if (Test-Path .git) { git pull --ff-only }
        # --ignore-buildable: skip an app you build yourself (compose.build.yaml); older Compose versions lack it
        docker compose pull --ignore-buildable 2>$null; if ($LASTEXITCODE -ne 0) { docker compose pull }
        docker compose up -d --build
        if ($LASTEXITCODE -ne 0) { Fail "Docker Compose couldn't start the app; see the message above. Settings are in .env." }
        # The replaced version's image is now unused; free the space
        docker image prune -f | Out-Null
        Wait-UntilUp
    }
    "backup" { Backup }
    "logs" { docker compose logs -f app }
    "stop" { docker compose stop; Write-Host "`nStopped. Start again with .\start.ps1" }
    "admin" { docker compose exec app dotnet DndNotes.Api.dll admin @Rest }
    default { Get-Content $PSCommandPath -TotalCount 7 | ForEach-Object { $_.TrimStart('#', ' ') }; exit 1 }
}
