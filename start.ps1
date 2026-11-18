# Runs your own server on Windows. Use the .cmd files next to this one (double-click them, or run e.g. .\start.cmd):
#   start.cmd        first run and every start: asks a few questions the first time, starts, waits until it's up
#   setup.cmd        asks the questions again, e.g. to go from "only this computer" to online
#   update.cmd       back up, download the newest version, then restart
#   backup.cmd       copy the database and uploads into .\backups\<date>, keeping the newest 14
#   logs.cmd         follow the app's log
#   stop.cmd         stop everything (your data stays)
#   admin.cmd ...    maintenance, e.g. ".\admin.cmd reset-link <username>" (see ".\admin.cmd help")
# They run this script with the task's name and without PowerShell's "running scripts is disabled" check, e.g.
# powershell -ExecutionPolicy Bypass -File .\start.ps1 backup
param([string]$Command = "start", [Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest = @())
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

function Fail($message) { Write-Host "`nError: $message" -ForegroundColor Red; exit 1 }

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { Fail "Docker isn't installed. Get Docker Desktop from https://docs.docker.com/get-docker/ and run this again." }
docker compose version *> $null; if ($LASTEXITCODE -ne 0) { Fail "'docker compose' isn't available. Update Docker Desktop." }
docker info *> $null; if ($LASTEXITCODE -ne 0) {
    Fail ("Docker isn't running. Start Docker Desktop and run this again.`n" +
        "Docker Desktop needs WSL 2. If it complains about WSL: open PowerShell as administrator, run 'wsl --install', " +
        "restart the computer and start Docker Desktop again. More: https://docs.docker.com/desktop/setup/install/windows-install/")
}
$script:NewEnv = $false

function Get-EnvValue($name) {
    if (-not (Test-Path .env)) { return "" }
    $line = Get-Content .env | Where-Object { $_ -match "^$name=" } | Select-Object -Last 1
    if ($line) { return $line.Substring($name.Length + 1) } else { return "" }
}

# Sets KEY=value in .env: replaces the setting (or a commented-out "#KEY=" line), or adds it at the end
function Set-EnvValue($name, $value) {
    $content = @(Get-Content .env)
    $done = $false
    $result = foreach ($line in $content) {
        if ($line -cmatch "^#?$name=") {
            if (-not $done) { "$name=$value"; $done = $true }
        } else { $line }
    }
    if (-not $done) { $result = @($result) + "$name=$value" }
    [System.IO.File]::WriteAllLines((Join-Path $PSScriptRoot ".env"), [string[]]$result)
}

# Asks a question with a default (Enter keeps it)
function Ask($question, $default = "") {
    $prompt = if ($default) { "$question [$default]" } else { $question }
    $answer = Read-Host $prompt
    if ($answer) { return $answer.Trim() } else { return $default }
}

# This computer's address on the home network: the network card with a router (default gateway)
function Get-LanAddress {
    try {
        $config = Get-NetIPConfiguration -ErrorAction Stop | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq "Up" } | Select-Object -First 1
        if ($config) { return @($config.IPv4Address)[0].IPAddress }
    } catch { }
    return ""
}

# Which setup answer matches .env now (the default when asking again)
function Get-CurrentMode {
    if ((Get-EnvValue "DUCKDNS_SUBDOMAIN") -and (Get-EnvValue "DOMAIN")) { return "3" }
    if (Get-EnvValue "DOMAIN") { return "4" }
    if ((Get-EnvValue "BIND_ADDRESS") -eq "0.0.0.0") { return "2" }
    return "1"
}

function Write-Ports {
    Write-Host "`nYour router must forward ports 80 and 443 to this computer, and your internet connection needs its own public"
    Write-Host "IP address (not shared, `"CGNAT`"). See README.md, `"Make it reachable for your group`"."
}

# The questions: who should reach the server, and how. Writes the answers to .env.
function Setup([switch]$FromStart) {
    Ensure-Env
    $port = Get-EnvValue "PORT"; if (-not $port) { $port = "8080" }
    Write-Host "`nWho will use this server?"
    Write-Host "  1) Only this computer, to try it out (others can't reach it)"
    Write-Host "  2) People on your home network (same Wi-Fi), without HTTPS"
    Write-Host "  3) Your group over the internet, with a free DuckDNS name (HTTPS)"
    Write-Host "  4) Your group over the internet, with your own domain name (HTTPS)"
    switch (Ask "Choose 1-4" (Get-CurrentMode)) {
        "1" {
            Set-EnvValue BIND_ADDRESS "127.0.0.1"; Set-EnvValue DOMAIN ""; Set-EnvValue COMPOSE_PROFILES ""
            Set-EnvValue PUBLIC_URL "http://localhost:$port"; Set-EnvValue BEHIND_REVERSE_PROXY "false"
        }
        "2" {
            $address = Ask "This computer's address on your network" (Get-LanAddress)
            if (-not $address) { Fail "Without this computer's address, players can't be sent links. Find it with 'ipconfig' and run setup.cmd again." }
            Set-EnvValue BIND_ADDRESS "0.0.0.0"; Set-EnvValue DOMAIN ""; Set-EnvValue COMPOSE_PROFILES ""
            Set-EnvValue PUBLIC_URL "http://${address}:$port"; Set-EnvValue BEHIND_REVERSE_PROXY "false"
            Write-Host "`nTip: give this computer a fixed address in your router, so the links keep working."
            Write-Host "Windows may ask whether Docker may accept connections on private networks: allow it."
        }
        "3" {
            Write-Host "`nMake a name at https://www.duckdns.org first (sign in, add a subdomain). Its page shows your token."
            $name = (Ask "Your DuckDNS name, without .duckdns.org" (Get-EnvValue "DUCKDNS_SUBDOMAIN")) -replace '\.duckdns\.org$', ''
            if (-not $name) { Fail "A DuckDNS name is needed for this choice." }
            $token = Ask "Your DuckDNS token (Enter keeps the current one)"
            if ($token) { Set-EnvValue DUCKDNS_TOKEN $token }
            if (-not (Get-EnvValue "DUCKDNS_TOKEN")) { Fail "The DuckDNS token is needed: it lets this server keep the name pointing at your home." }
            Set-EnvValue DUCKDNS_SUBDOMAIN $name; Set-EnvValue DOMAIN "$name.duckdns.org"; Set-EnvValue COMPOSE_PROFILES "https,duckdns"
            Set-EnvValue PUBLIC_URL "https://$name.duckdns.org"; Set-EnvValue BEHIND_REVERSE_PROXY "true"; Set-EnvValue BIND_ADDRESS "127.0.0.1"
            Write-Ports
        }
        "4" {
            $domain = (Ask "Your domain, e.g. notes.example.com (it must point at your home's public IP)" (Get-EnvValue "DOMAIN")) -replace '^https://', '' -replace '/$', ''
            if (-not $domain) { Fail "A domain is needed for this choice." }
            Set-EnvValue DOMAIN $domain; Set-EnvValue COMPOSE_PROFILES "https"; Set-EnvValue DUCKDNS_SUBDOMAIN ""
            Set-EnvValue PUBLIC_URL "https://$domain"; Set-EnvValue BEHIND_REVERSE_PROXY "true"; Set-EnvValue BIND_ADDRESS "127.0.0.1"
            Write-Ports
        }
        default { Fail "Choose 1, 2, 3 or 4." }
    }
    if (-not $FromStart) { Write-Host "`nSaved in .env. Start the server (or restart it, if it's running) with start.cmd" }
}

# Who can reach the server, in a few lines, after it started
function Write-Reachable($public, $port) {
    switch (Get-CurrentMode) {
        "1" {
            Write-Host "`n`nRunning for this computer only: open $public"
            Write-Host "Players can't reach it yet, and invite links won't work for them. To change that, run setup.cmd"
        }
        "2" {
            Write-Host "`n`nRunning on your home network: players on the same network open $public"
            Write-Host "(This computer can also use http://localhost:$port)"
        }
        default {
            $answered = $false
            try { Invoke-WebRequest "$public/healthz" -UseBasicParsing -TimeoutSec 10 *> $null; $answered = $true } catch { }
            if ($answered) {
                Write-Host "`n`nRunning online at $public"
            } else {
                Write-Host "`n`nRunning, and set up for $public, but that address didn't answer from here yet."
                Write-Host "The first start can take a minute while the HTTPS certificate is made. If it stays this way, check the port"
                Write-Host "forwarding (README.md). Some routers can't reach their own public address from inside: try a phone on mobile data."
                Write-Host "This computer can always use http://localhost:$port"
            }
        }
    }
}

function Ensure-Env {
    if (-not (Test-Path .env)) {
        Copy-Item .env.example .env
        Write-Host "Created .env from .env.example."
        $script:NewEnv = $true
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
            Write-Reachable $public $port
            try {
                $options = Invoke-RestMethod "$url/api/auth/options" -TimeoutSec 3
                if ($options.isFirstAccount) {
                    Write-Host "Create your account first: it becomes the server's admin. Sign-up asks for this setup code: $(Get-EnvValue 'ADMIN_SETUP_TOKEN')"
                }
            } catch { }
            return
        } catch { Write-Host -NoNewline "."; Start-Sleep -Seconds 2 }
    }
    Fail "The app didn't come up within 3 minutes. See what happened with logs.cmd"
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
        # The very first start asks the setup questions (not when run by a scheduler, without anyone to answer)
        if ($script:NewEnv -and [Environment]::UserInteractive -and -not [Console]::IsInputRedirected) { Setup -FromStart }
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
    "setup" { Setup }
    "backup" { Backup }
    "logs" { docker compose logs -f app }
    "stop" { docker compose stop; Write-Host "`nStopped. Start again with start.cmd" }
    "admin" { docker compose exec app dotnet DndNotes.Api.dll admin @Rest }
    default { Get-Content $PSCommandPath -TotalCount 10 | ForEach-Object { $_.TrimStart('#', ' ') }; exit 1 }
}
