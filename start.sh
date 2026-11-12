#!/usr/bin/env bash
# One command to run your own server. Usage:
#   ./start.sh            first run and every start: creates .env if needed, starts, waits until it's up
#   ./start.sh update     back up, download the newest version, then restart
#   ./start.sh backup     copy the database and uploads into ./backups/<date>
#   ./start.sh logs       follow the app's log
#   ./start.sh stop       stop everything (your data stays)
#   ./start.sh admin ...  maintenance, e.g. "./start.sh admin reset-link <username>" (see "./start.sh admin help")
set -euo pipefail
cd "$(dirname "$0")"

say() { printf '\n%s\n' "$*"; }
fail() { printf '\nError: %s\n' "$*" >&2; exit 1; }

command -v docker >/dev/null 2>&1 || fail "Docker isn't installed. Get it from https://docs.docker.com/get-docker/ and run this again."
docker compose version >/dev/null 2>&1 || fail "'docker compose' isn't available. Install Docker Compose v2 (it comes with Docker Desktop)."
docker info >/dev/null 2>&1 || fail "Docker isn't running. Start Docker (Docker Desktop on Windows/Mac) and run this again."

env_value() { grep -E "^$1=" .env 2>/dev/null | tail -n1 | cut -d= -f2- || true; }

ensure_env() {
  if [ ! -f .env ]; then
    cp .env.example .env
    say "Created .env from .env.example."
  fi
  if [ -z "$(env_value POSTGRES_PASSWORD)" ]; then
    local password
    password="$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 40)"
    if grep -qE '^POSTGRES_PASSWORD=' .env; then
      sed -i.bak "s/^POSTGRES_PASSWORD=.*/POSTGRES_PASSWORD=${password}/" .env && rm -f .env.bak
    else
      printf '\nPOSTGRES_PASSWORD=%s\n' "$password" >> .env
    fi
    say "Generated a database password in .env. Keep that file safe; it isn't needed anywhere else."
  fi
}

wait_until_up() {
  local port url
  port="$(env_value PORT)"; port="${port:-8080}"
  url="http://localhost:${port}"
  printf 'Waiting for the app to start'
  for _ in $(seq 1 90); do
    if curl -fsS "${url}/healthz" >/dev/null 2>&1; then
      local public; public="$(env_value PUBLIC_URL)"
      say "Running. Open ${public:-$url}"
      say "The first account you create becomes the server's admin. Create yours before anyone else can reach the server."
      return 0
    fi
    printf '.'; sleep 2
  done
  fail "The app didn't come up within 3 minutes. See what happened with: ./start.sh logs"
}

backup() {
  local dir; dir="backups/$(date +%Y-%m-%d_%H%M%S)"
  mkdir -p "$dir"
  docker compose exec -T db pg_dump -U dndnotes -d dndnotes -Fc -f /tmp/dndnotes.dump
  docker compose cp db:/tmp/dndnotes.dump "$dir/dndnotes.dump"
  docker compose cp app:/app/data "$dir/data"
  say "Backed up to $dir. Keep a copy somewhere other than this machine."
}

case "${1:-start}" in
  start)
    ensure_env
    docker compose up -d --build
    wait_until_up
    ;;
  update)
    ensure_env
    if docker compose ps --status running --services 2>/dev/null | grep -qx db; then backup; fi
    if [ -d .git ]; then git pull --ff-only; fi
    # --ignore-buildable: skip an app you build yourself (compose.build.yaml); older Compose versions lack it
    docker compose pull --ignore-buildable 2>/dev/null || docker compose pull
    docker compose up -d --build
    # The replaced version's image is now unused; free the space
    docker image prune -f >/dev/null
    wait_until_up
    ;;
  backup) backup ;;
  logs) docker compose logs -f app ;;
  stop) docker compose stop; say "Stopped. Start again with ./start.sh" ;;
  admin) shift; docker compose exec app dotnet DndNotes.Api.dll admin "$@" ;;
  *) sed -n '2,8p' "$0"; exit 1 ;;
esac
