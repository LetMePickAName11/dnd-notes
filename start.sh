#!/usr/bin/env bash
# Runs your own server. Each task has its own file next to this one:
#   ./start.sh       first run and every start: asks a few questions the first time, updates to the newest version
#                    when there is one (AUTO_UPDATE in .env), starts, waits until it's up
#   ./setup.sh       asks the questions again, e.g. to go from "only this computer" to online
#   ./update.sh      back up, download the newest version, then restart
#   ./backup.sh      copy the database and uploads into ./backups/<date>, keeping the newest 14
#   ./logs.sh        follow the app's log
#   ./stop.sh        stop everything (your data stays)
#   ./admin.sh ...   maintenance, e.g. "./admin.sh reset-link <username>" (see "./admin.sh help")
# They all run this file with the task's name, e.g. "./start.sh update" is the same as "./update.sh".
# update also brings these files up to date (with git, or by downloading the release), then asks about new settings.
set -euo pipefail
NEW_ENV=0
cd "$(dirname "$0")"
# .env holds the database password and backups hold everything: only this user may read what's created here
umask 077

say() { printf '\n%s\n' "$*"; }
fail() { printf '\nError: %s\n' "$*" >&2; exit 1; }

command -v docker >/dev/null 2>&1 || fail "Docker isn't installed. Get it from https://docs.docker.com/get-docker/ and run this again."
docker compose version >/dev/null 2>&1 || fail "'docker compose' isn't available. Install Docker Compose v2 (it comes with Docker Desktop)."
docker info >/dev/null 2>&1 || fail "Docker isn't running. Start Docker (Docker Desktop on Windows/Mac) and run this again. On Windows, Docker Desktop needs WSL 2: if it complains about WSL, run 'wsl --install' in an administrator terminal, restart, and start Docker Desktop again (https://docs.docker.com/desktop/setup/install/windows-install/)."

# Random letters and digits. "|| true": head closing the pipe early is expected, not an error (pipefail)
random_string() { LC_ALL=C tr -dc "$1" </dev/urandom 2>/dev/null | head -c "$2" || true; }

env_value() { grep -E "^$1=" .env 2>/dev/null | tail -n1 | cut -d= -f2- | tr -d '\r' || true; }

# Sets KEY=value in .env: replaces the setting (or a commented-out "#KEY=" line), or adds it at the end
set_env() {
  local key="$1" value="$2"
  if grep -qE "^#?${key}=" .env; then
    awk -v key="$key" -v value="$value" '
      !done && $0 ~ "^#?" key "=" { print key "=" value; done = 1; next }
      $0 ~ "^" key "=" { next }
      { print }
    ' .env > .env.tmp && cat .env.tmp > .env && rm -f .env.tmp
  else
    printf '%s=%s\n' "$key" "$value" >> .env
  fi
}

# Asks a question with a default (Enter keeps it); the answer is in $REPLY
ask() {
  local question="$1" default="${2:-}"
  if [ -n "$default" ]; then read -r -p "$question [$default]: " REPLY; else read -r -p "$question: " REPLY; fi
  REPLY="${REPLY:-$default}"
}

# This machine's address on the home network, for "home network" setups (empty if not found)
lan_address() {
  { hostname -I 2>/dev/null | awk '{print $1}'; ipconfig getifaddr en0 2>/dev/null; ipconfig getifaddr en1 2>/dev/null; } | grep -m1 -E '^[0-9.]+$' || true
}

# The questions: who should reach the server, and how. Writes the answers to .env.
setup() {
  ensure_env
  [ -t 0 ] || fail "Setup asks questions; run it in a terminal (./setup.sh)."
  local port; port="$(env_value PORT)"; port="${port:-8080}"
  say "Who will use this server?
  1) Only this computer, to try it out (others can't reach it)
  2) People on your home network (same Wi-Fi), without HTTPS
  3) Your group over the internet, with a free DuckDNS name (HTTPS)
  4) Your group over the internet, with your own domain name (HTTPS)"
  ask "Choose 1-4" "$(current_mode)"
  case "$REPLY" in
    1)
      set_env BIND_ADDRESS 127.0.0.1; set_env DOMAIN ""; set_env COMPOSE_PROFILES ""
      set_env PUBLIC_URL "http://localhost:${port}"; set_env BEHIND_REVERSE_PROXY false
      ;;
    2)
      ask "This computer's address on your network" "$(lan_address)"
      [ -n "$REPLY" ] || fail "Without this computer's address, players can't be sent links. Find it in your network settings and run ./setup.sh again."
      set_env BIND_ADDRESS 0.0.0.0; set_env DOMAIN ""; set_env COMPOSE_PROFILES ""
      set_env PUBLIC_URL "http://${REPLY}:${port}"; set_env BEHIND_REVERSE_PROXY false
      say "Tip: give this computer a fixed address in your router, so the links keep working."
      ;;
    3)
      say "Make a name at https://www.duckdns.org first (sign in, add a subdomain). Its page shows your token."
      local current; current="$(env_value DUCKDNS_SUBDOMAIN)"
      ask "Your DuckDNS name, without .duckdns.org" "$current"
      local name="${REPLY%.duckdns.org}"
      [ -n "$name" ] || fail "A DuckDNS name is needed for this choice."
      ask "Your DuckDNS token (Enter keeps the current one)" ""
      [ -n "$REPLY" ] && set_env DUCKDNS_TOKEN "$REPLY"
      [ -n "$(env_value DUCKDNS_TOKEN)" ] || fail "The DuckDNS token is needed: it lets this server keep the name pointing at your home."
      set_env DUCKDNS_SUBDOMAIN "$name"; set_env DOMAIN "${name}.duckdns.org"; set_env COMPOSE_PROFILES "https,duckdns"
      set_env PUBLIC_URL "https://${name}.duckdns.org"; set_env BEHIND_REVERSE_PROXY true; set_env BIND_ADDRESS 127.0.0.1
      say_ports
      ;;
    4)
      ask "Your domain, e.g. notes.example.com (it must point at your home's public IP)" "$(env_value DOMAIN)"
      local domain="${REPLY#https://}"; domain="${domain%/}"
      [ -n "$domain" ] || fail "A domain is needed for this choice."
      set_env DOMAIN "$domain"; set_env COMPOSE_PROFILES "https"; set_env DUCKDNS_SUBDOMAIN ""
      set_env PUBLIC_URL "https://${domain}"; set_env BEHIND_REVERSE_PROXY true; set_env BIND_ADDRESS 127.0.0.1
      say_ports
      ;;
    *) fail "Choose 1, 2, 3 or 4." ;;
  esac
  if [ "${1:-}" != from-start ]; then say "Saved in .env. Start the server (or restart it, if it's running) with ./start.sh"; fi
}

say_ports() {
  say "Your router must forward ports 80 and 443 to this computer, and your internet connection needs its own public
IP address (not shared, \"CGNAT\"). See README.md, \"Make it reachable for your group\"."
}

# Which setup answer matches .env now (the default when asking again)
current_mode() {
  if [ -n "$(env_value DUCKDNS_SUBDOMAIN)" ] && [ -n "$(env_value DOMAIN)" ]; then echo 3
  elif [ -n "$(env_value DOMAIN)" ]; then echo 4
  elif [ "$(env_value BIND_ADDRESS)" = "0.0.0.0" ]; then echo 2
  else echo 1
  fi
}

# Who can reach the server, in one line, after it started
say_reachable() {
  local public="$1" port="$2"
  case "$(current_mode)" in
    1) say "Running for this computer only: open ${public}
Players can't reach it yet, and invite links won't work for them. To change that, run ./setup.sh" ;;
    2) say "Running on your home network: players on the same network open ${public}
(This computer can also use http://localhost:${port})" ;;
    *)
      if curl -fsS --max-time 10 "${public}/healthz" >/dev/null 2>&1; then
        say "Running online at ${public}"
      else
        say "Running, and set up for ${public}, but that address didn't answer from here yet.
The first start can take a minute while the HTTPS certificate is made. If it stays this way, check the port
forwarding (README.md). Some routers can't reach their own public address from inside: try a phone on mobile data.
This computer can always use http://localhost:${port}"
      fi
      ;;
  esac
}

ensure_env() {
  if [ ! -f .env ]; then
    cp .env.example .env
    say "Created .env from .env.example."
    NEW_ENV=1
  fi
  # Line endings from Windows editors would end up inside the values
  if grep -q $'\r' .env; then sed -i.bak 's/\r$//' .env && rm -f .env.bak; fi
  chmod 600 .env
  if [ -z "$(env_value POSTGRES_PASSWORD)" ]; then
    local password
    password="$(random_string 'A-Za-z0-9' 40)"
    if grep -qE '^POSTGRES_PASSWORD=' .env; then
      sed -i.bak "s/^POSTGRES_PASSWORD=.*/POSTGRES_PASSWORD=${password}/" .env && rm -f .env.bak
    else
      printf '\nPOSTGRES_PASSWORD=%s\n' "$password" >> .env
    fi
    say "Generated a database password in .env. Keep that file safe; it isn't needed anywhere else."
  fi
  if ! grep -qE '^ADMIN_SETUP_TOKEN=' .env; then
    printf '\nADMIN_SETUP_TOKEN=%s\n' "$(random_string 'a-z0-9' 12)" >> .env
  elif [ -z "$(env_value ADMIN_SETUP_TOKEN)" ]; then
    local token
    token="$(random_string 'a-z0-9' 12)"
    sed -i.bak "s/^ADMIN_SETUP_TOKEN=.*/ADMIN_SETUP_TOKEN=${token}/" .env && rm -f .env.bak
  fi
  add_missing_settings
}

# A newer version can bring new settings in .env.example. Ones missing from .env are added to its end with their
# explanation. In a terminal it asks for each one (Enter keeps the default); otherwise the defaults are used.
# Nothing already in .env is changed.
add_missing_settings() {
  local have comments="" line name value added=""
  have="$(grep -oE '^#?[A-Z_][A-Z0-9_]*=' .env | tr -d '#=')"
  while IFS= read -r line <&3 || [ -n "$line" ]; do
    line="${line%$'\r'}"
    if [[ "$line" =~ ^#?([A-Z_][A-Z0-9_]*)= ]]; then
      name="${BASH_REMATCH[1]}"
      if ! grep -qx "$name" <<<"$have"; then
        value="${line#*=}"
        if [[ "$line" != \#* ]] && [ -t 0 ]; then
          [ -n "$added" ] || say "This version adds settings to .env:"
          printf '\n  %s = %s\n' "$name" "${value:-(empty)}"
          [ -z "$comments" ] || printf '%s' "$comments" | sed 's/^# \{0,1\}/  /'
          read -r -p "  Press Enter to keep ${value:-it empty}, or type another value: " REPLY
          [ -z "$REPLY" ] || value="$REPLY"
          line="${name}=${value}"
        fi
        [ -n "$added" ] || printf '\n# --- Added by a newer version ---\n' >> .env
        printf '%s%s\n' "$comments" "$line" >> .env
        added="${added:+$added, }$name"
        have="$have"$'\n'"$name"
      fi
      comments=""
    elif [[ "$line" == \#* ]]; then
      comments="$comments$line"$'\n'
    else
      comments=""
    fi
  done 3< .env.example
  if [ -n "$added" ] && [ ! -t 0 ]; then
    say "Added new settings to the end of .env with their defaults: $added"
  fi
}

# Where the files for hosts are published (the release zips this folder came from)
HOST_REPO="LetMePickAName11/dnd-notes"

# The newest release, e.g. v0.6.0; empty without internet (or when GitHub doesn't answer)
latest_release_tag() {
  curl -fsSL --max-time 20 "https://api.github.com/repos/${HOST_REPO}/releases/latest" 2>/dev/null \
    | grep -m1 '"tag_name"' | sed -E 's/.*"tag_name": *"([^"]+)".*/\1/' || true
}

# Whether start updates by itself: unless AUTO_UPDATE=false, or VERSION pins a release
wants_auto_update() {
  local auto; auto="$(env_value AUTO_UPDATE | tr '[:upper:]' '[:lower:]')"
  [ "$auto" != false ] && [ "$auto" != no ] && [ -z "$(env_value VERSION)" ]
}

# Which release runs here, written after each start or update (compared with the newest on start)
remember_version() {
  local tag="${1:-}"
  [ -n "$tag" ] || tag="$(latest_release_tag)"
  [ -z "$tag" ] || printf '%s\n' "$tag" > .app-version
}

# Starts the database for a backup (after a reboot it may not run yet) and waits until it answers
db_up_for_backup() {
  docker compose up -d db >/dev/null 2>&1 || return 1
  for _ in $(seq 1 30); do
    docker compose exec -T db pg_isready -U dndnotes -d dndnotes >/dev/null 2>&1 && return 0
    sleep 2
  done
  return 1
}

# Brings this folder's files (scripts, compose.yaml, Caddyfile, .env.example, README) up to date: with git if it's a
# git clone, otherwise by downloading the release (VERSION in .env, or the newest). .env and backups/ aren't touched.
# Prints "changed" when something changed, so the caller can start the new scripts, or "handover:<tag>" when that
# release has no scripts anymore (the D&D Notes Dashboard took over: see hand_over).
refresh_files() {
  if [ -d .git ]; then
    # Before pulling: once the scripts are gone upstream, pulling would delete the one running now
    # (Only with a branch to compare with: a clone on a detached tag has none)
    if git rev-parse --verify --quiet '@{u}' >/dev/null && git fetch --quiet >&2 && ! git cat-file -e '@{u}:start.sh' 2>/dev/null; then
      local newest; newest="$(latest_release_tag)"
      [ -z "$newest" ] || { echo "handover:${newest}"; return 0; }
    fi
    local before; before="$(git rev-parse HEAD 2>/dev/null || true)"
    git pull --ff-only >&2 || { echo "Couldn't update this folder with git; the app is still updated." >&2; return 0; }
    [ "$(git rev-parse HEAD 2>/dev/null || true)" = "$before" ] || echo changed
    return 0
  fi
  local tag version; version="$(env_value VERSION)"
  if [ -n "$version" ]; then
    tag="v${version#v}"
  else
    tag="$(latest_release_tag)"
  fi
  if [ -z "$tag" ]; then
    echo "Couldn't check for newer scripts (no internet, or GitHub didn't answer); the app is still updated." >&2
    return 0
  fi
  if [ "$(cat .files-version 2>/dev/null || true)" = "$tag" ]; then return 0; fi
  local temporary; temporary="$(mktemp -d)"
  if curl -fsSL --max-time 120 "https://github.com/${HOST_REPO}/archive/refs/tags/${tag}.tar.gz" \
      | tar -xz -C "$temporary" --strip-components=1 2>/dev/null && [ -f "$temporary/compose.yaml" ] && [ ! -f "$temporary/start.sh" ]; then
    rm -rf "$temporary"
    echo "handover:${tag}"
    return 0
  elif [ -f "$temporary/start.sh" ]; then
    rm -f "$temporary/.env" && rm -rf "$temporary/backups"
    cp -Rf "$temporary"/. ./
    chmod +x ./*.sh 2>/dev/null || true
    printf '%s\n' "$tag" > .files-version
    echo "Updated this folder's scripts and settings files to ${tag}." >&2
    echo changed
  else
    echo "Couldn't download the files of ${tag}; the app is still updated." >&2
  fi
  rm -rf "$temporary"
}

# From the release that removes these scripts on, D&D Notes runs with the D&D Notes Dashboard: one program for
# everything these scripts do, with a page in the browser. This downloads it into this folder (checked against the
# release's checksums), lets it finish the update, and opens it. Returns (instead of exiting) when it can't, so the
# update carries on with these scripts and the next one tries again.
hand_over() {
  local tag="$1" archive program temporary expected actual
  case "$(uname -s)-$(uname -m)" in
    Darwin-*) archive=dnd-notes-mac.zip; program=./DndNotesDashboard.app/Contents/MacOS/DndNotesDashboard ;;
    Linux-x86_64) archive=dnd-notes-linux-x64.tar.gz; program=./dnd-notes-dashboard ;;
    *)
      say "From ${tag} on, D&D Notes runs with the D&D Notes Dashboard, which isn't built for this computer
($(uname -s), $(uname -m)) yet. Ask for it on GitHub (${HOST_REPO}); until then these scripts keep the version you have."
      return 1
      ;;
  esac
  temporary="$(mktemp -d)"
  local base="https://github.com/${HOST_REPO}/releases/download/${tag}"
  if ! curl -fsSL --max-time 300 -o "$temporary/$archive" "$base/$archive" \
      || ! curl -fsSL --max-time 60 -o "$temporary/checksums.txt" "$base/checksums.txt"; then
    rm -rf "$temporary"
    say "Couldn't download the D&D Notes Dashboard of ${tag}; updating with these scripts this time, the next update tries again."
    return 1
  fi
  expected="$(awk -v name="$archive" '$2 == name || $2 == "*" name { print $1 }' "$temporary/checksums.txt")"
  actual="$({ sha256sum "$temporary/$archive" 2>/dev/null || shasum -a 256 "$temporary/$archive"; } | awk '{ print $1 }')"
  if [ -z "$expected" ] || [ "$expected" != "$actual" ]; then
    rm -rf "$temporary"
    say "The D&D Notes Dashboard download didn't match its checksum, so it isn't used. Updating with these scripts this time."
    return 1
  fi
  mkdir -p "$temporary/unpacked"
  if [ "$archive" = dnd-notes-mac.zip ]; then
    unzip -q "$temporary/$archive" -d "$temporary/unpacked"
    rm -rf ./DndNotesDashboard.app
    cp -R "$temporary/unpacked/DndNotesDashboard.app" ./
  else
    tar -xzf "$temporary/$archive" -C "$temporary/unpacked"
    cp "$temporary/unpacked/dnd-notes/dnd-notes-dashboard" ./
  fi
  chmod +x "$program"
  rm -rf "$temporary"
  if [ "$archive" = dnd-notes-mac.zip ]; then
    say "From now on, run D&D Notes with the D&D Notes Dashboard: double-click DndNotesDashboard.app in this folder.
It finishes this update now, then opens its page in your browser. (These scripts aren't needed anymore.)"
  else
    say "From now on, run D&D Notes with the D&D Notes Dashboard: ./dnd-notes-dashboard in this folder (its page in your
browser), or ./dnd-notes-dashboard help for the commands. It finishes this update now. (These scripts aren't needed anymore.)"
  fi
  local code=0
  "$program" update || code=$?
  if [ "$archive" = dnd-notes-mac.zip ]; then
    open ./DndNotesDashboard.app 2>/dev/null || true
  elif [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
    (nohup ./dnd-notes-dashboard >/dev/null 2>&1 &)
  fi
  exit "$code"
}

wait_until_up() {
  local port url
  port="$(env_value PORT)"; port="${port:-8080}"
  url="http://localhost:${port}"
  printf 'Waiting for the app to start'
  for _ in $(seq 1 90); do
    if curl -fsS "${url}/healthz" >/dev/null 2>&1; then
      local public; public="$(env_value PUBLIC_URL)"
      say_reachable "${public:-$url}" "$port"
      if curl -fsS "${url}/api/auth/options" 2>/dev/null | grep -q '"isFirstAccount":true'; then
        say "Create your account first: it becomes the server's admin. Sign-up asks for this setup code: $(env_value ADMIN_SETUP_TOKEN)"
      fi
      return 0
    fi
    printf '.'; sleep 2
  done
  fail "The app didn't come up within 3 minutes. See what happened with: ./logs.sh"
}

# Fails (returns 1) when anything couldn't be copied, so an update doesn't go ahead without a backup
backup() {
  local dir; dir="backups/$(date +%Y-%m-%d_%H%M%S)"
  mkdir -p "$dir"
  docker compose exec -T db pg_dump -U dndnotes -d dndnotes -Fc -f /tmp/dndnotes.dump || { rm -rf "$dir"; return 1; }
  docker compose cp db:/tmp/dndnotes.dump "$dir/dndnotes.dump" || { rm -rf "$dir"; return 1; }
  # The uploads are in the app's volume: copied through its container, made (not started) if there's none yet
  docker compose create app >/dev/null 2>&1 || true
  docker compose cp app:/app/data "$dir/data" || { rm -rf "$dir"; return 1; }
  chmod -R go-rwx backups 2>/dev/null || true
  say "Backed up to $dir. Keep a copy somewhere other than this machine."
  # Keep the newest KEEP_BACKUPS (default 14); older ones are removed
  local keep; keep="$(env_value KEEP_BACKUPS)"; keep="${keep:-14}"
  ls -1d backups/*/ 2>/dev/null | sort -r | tail -n +"$((keep + 1))" | while read -r old; do rm -rf "$old"; done
}

case "${1:-start}" in
  start)
    ensure_env
    # The very first start asks the setup questions (not when run by a scheduler, without a terminal)
    if [ "${NEW_ENV:-0}" = 1 ] && [ -t 0 ]; then setup from-start; fi
    # Every start but the very first: update first when there's a newer version (AUTO_UPDATE)
    if [ "${NEW_ENV:-0}" != 1 ] && wants_auto_update; then
      say "Checking for a newer version..."
      newest="$(latest_release_tag)"
      if [ -z "$newest" ]; then
        echo "Couldn't check (no internet, or GitHub didn't answer). Starting the version you have."
      elif [ "$newest" != "$(cat .app-version 2>/dev/null || true)" ]; then
        if [ -f .app-version ]; then
          say "A new version is out: ${newest}. Updating before starting; this takes a few minutes."
        else
          say "Making sure you have the newest version (${newest}) before starting; this can take a few minutes."
        fi
        echo "(To update only when you run ./update.sh, set AUTO_UPDATE=false in .env.)"
        exec bash ./start.sh update --from-start
      else
        echo "You have the newest version (${newest})."
      fi
    fi
    docker compose up -d --build
    wait_until_up
    [ -f .app-version ] || remember_version
    ;;
  update)
    ensure_env
    # The second round ("--refreshed") is the new version of this script, started below after the files changed
    if [ "${2:-}" != --refreshed ]; then
      say "Step 1 of 3: backing up your data (into backups/)..."
      if ! db_up_for_backup || ! backup; then
        if [ "${2:-}" = --from-start ]; then
          say "Couldn't make a backup, so not updating now. Starting the version you have; run ./update.sh later."
          docker compose up -d --build
          wait_until_up
          exit 0
        fi
        fail "Couldn't make a backup, so nothing was updated. See what's wrong with: docker compose ps"
      fi
      refreshed="$(refresh_files)"
      case "$refreshed" in
        changed) exec bash ./start.sh update --refreshed ;;
        # Exits when the Dashboard took over; otherwise the update carries on here
        handover:*) hand_over "${refreshed#handover:}" || true ;;
      esac
    fi
    newest="$(env_value VERSION)"; [ -z "$newest" ] || newest="v${newest#v}"
    [ -n "$newest" ] || newest="$(latest_release_tag)"
    say "Step 2 of 3: downloading ${newest:-the newest version} (progress below; can take a few minutes)..."
    # --ignore-buildable: skip an app you build yourself (compose.build.yaml); older Compose versions lack it
    pulled=1
    docker compose pull --ignore-buildable 2>/dev/null || docker compose pull || pulled=0
    if [ "$pulled" = 1 ]; then
      say "Step 3 of 3: starting it..."
    else
      # Not remembered as updated, so the next start tries again
      say "Couldn't download the new version (no connection to the image registry?). Starting the version you have; the next start tries again."
    fi
    docker compose up -d --build
    # The replaced version's image is now unused; free the space
    [ "$pulled" = 0 ] || docker image prune -f >/dev/null
    wait_until_up
    [ "$pulled" = 0 ] || remember_version "$newest"
    ;;
  setup) setup ;;
  backup) backup ;;
  logs) docker compose logs -f app ;;
  stop) docker compose stop; say "Stopped. Start again with ./start.sh" ;;
  admin) shift; docker compose exec app dotnet DndNotes.Api.dll admin "$@" ;;
  *) sed -n '2,10p' "$0"; exit 1 ;;
esac
