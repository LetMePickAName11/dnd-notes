# D&D Notes: self-hosting

A shared note-taking app for D&D groups: notes with links, NPCs, locations with maps, quests, player characters
and a loot pool, each note public to the group or private to one player. You run it yourself, for your group.

Everything runs in Docker: the app (one ready-made image), Postgres, and optionally Caddy for HTTPS. You need a
machine that stays on (a home server, a spare PC, a small VPS) with Docker installed. The app itself contacts
nothing outside your server: no accounts elsewhere, no tracking.

## 1. Start it

Install [Docker](https://docs.docker.com/get-docker/) (Docker Desktop on Windows and Mac). Then get this folder,
either with git (easiest to update) or as a zip from the Releases page:

```bash
git clone https://github.com/LetMePickAName11/dnd-notes.git
cd dnd-notes
```

and run from that folder:

```bash
./start.sh            # Linux, Mac
.\start.ps1           # Windows PowerShell
```

The script checks that Docker is running, creates `.env` with a random database password the first time, downloads
and starts everything, and tells you the address once it's up. Run the same command after a restart of the machine
if the app isn't running (it normally restarts by itself with Docker).

Open http://localhost:8080 and **create your account first**: the first account becomes the server's admin. Sign-up
asks for the setup code the script printed (it's also `ADMIN_SETUP_TOKEN` in `.env`), so nobody else can claim the
server before you. By default the app only answers on this machine anyway (`BIND_ADDRESS=127.0.0.1`).

As the admin you create the games (My games, New game). Invite your group from a game's settings. If someone else
runs the game, invite them and make them its owner under Players; you can stay in as a player or leave.

Other commands: `update`, `backup`, `logs`, `stop` and `admin` (below), e.g. `./start.sh logs`.

## 2. Make it reachable for your group

The app shouldn't be on the internet without HTTPS: logins and passwords would travel unencrypted. Caddy (included,
optional) handles HTTPS and renews its Let's Encrypt certificate automatically. You need:

1. **A domain name** pointing at your public IP address, e.g. `notes.example.com`.
   Let's Encrypt doesn't issue certificates for bare IP addresses. If your home IP changes now and then, use
   dynamic DNS (many routers have it built in, or your DNS provider may offer an updater).
   **Free option, DuckDNS:** sign in at https://www.duckdns.org, add a name (e.g. `mygroup` gives
   `mygroup.duckdns.org`), and copy the token shown at the top of the page. Put both in `.env` and add `duckdns`
   to `COMPOSE_PROFILES`; a small container then keeps the name pointing at your IP:

   ```ini
   DOMAIN=mygroup.duckdns.org
   COMPOSE_PROFILES=https,duckdns
   PUBLIC_URL=https://mygroup.duckdns.org
   DUCKDNS_SUBDOMAIN=mygroup
   DUCKDNS_TOKEN=<the token from the DuckDNS page>
   ```

   The token lets anyone point your name elsewhere: keep it in `.env` only. If it leaks, make a new one on the
   DuckDNS page.
2. **Port forwarding** on the router: TCP 80 and TCP+UDP 443 to the machine running Docker.
   Port 80 is needed for getting the certificate and for redirecting to HTTPS.
   Don't forward 8080 or 5432.
3. **The firewall** on that machine must allow 80 and 443 (Windows asks the first time Docker opens them).
4. **These settings in `.env`:**

   ```ini
   DOMAIN=notes.example.com
   COMPOSE_PROFILES=https
   PUBLIC_URL=https://notes.example.com
   BEHIND_REVERSE_PROXY=true
   BIND_ADDRESS=127.0.0.1
   ```

Then `./start.sh` (or `docker compose up -d`). The first start can take a minute while Caddy gets the certificate;
`docker compose logs caddy` shows how it's going. Open `https://notes.example.com` from a phone on mobile data
(not your Wi-Fi) to check that it works from outside.

**If it doesn't work from outside**, check whether your provider uses CGNAT: compare the WAN/Internet IP your
router shows with what a "what is my IP" site says. If they differ, ports can't be forwarded to you; ask the
provider for a public IPv4 address, or run it on a small VPS instead.

**Without opening ports**: run it on `BIND_ADDRESS=0.0.0.0` inside a VPN that every player joins (e.g. WireGuard).
That's the most private option, but every player has to set up the VPN.

## Updating

```bash
./start.sh update     # Windows: .\start.ps1 update
```

This makes a backup, downloads the newest release and restarts. If you got this folder with git, it also updates
these scripts (`git pull`). Database changes are applied automatically when the app starts.

To stay on one release, set `VERSION` in `.env` (e.g. `VERSION=0.3.0`); `update` then only changes something
after you change that number. The Releases page lists what changed in each version.

## Backups

Two things hold all data: the database and the uploaded images. `./start.sh backup` (or `.\start.ps1 backup`)
copies both into `backups/<date>` and keeps the newest 14 (`KEEP_BACKUPS` in `.env`).

**Every night, automatically**: let the machine's scheduler run it.

- Linux, Mac: `crontab -e` and add a line like
  `30 4 * * * cd /path/to/dnd-notes && ./start.sh backup >> backups/backup.log 2>&1`
- Windows: in Task Scheduler, create a daily task with program `powershell`, arguments
  `-ExecutionPolicy Bypass -File C:\path\to\dnd-notes\start.ps1 backup`, and "Start in" set to that folder.

Backups on the same disk don't help if that disk fails: copy the `backups` folder elsewhere now and then (a USB
drive, another computer, a cloud folder you trust).

By hand, these commands work the same in bash and PowerShell:

```bash
# Back up (to the current folder)
docker compose exec db pg_dump -U dndnotes -d dndnotes -Fc -f /tmp/dndnotes.dump
docker compose cp db:/tmp/dndnotes.dump ./dndnotes.dump
docker compose cp app:/app/data ./dndnotes-data

# Restore (into a running stack; replaces what's there)
docker compose cp ./dndnotes.dump db:/tmp/dndnotes.dump
docker compose exec db pg_restore -U dndnotes -d dndnotes --clean --if-exists /tmp/dndnotes.dump
docker compose cp ./dndnotes-data/. app:/app/data
docker compose exec -u root app chown -R app:app /app/data   # copied files arrive owned by root
docker compose restart app
```

`dndnotes-data` holds the uploaded images and the keys that encrypt login cookies (without the keys, everyone
just has to log in again). Keep copies somewhere other than the server itself.

## Locked out, or the admin forgot their password

Without email, password resets go through the admin (Server, Accounts). If the admin can't log in either, use
the command line on the server:

```bash
./start.sh admin list                   # accounts, and who's admin or locked out
./start.sh admin reset-link <username>  # prints a reset link to open in a browser (works once, for a day)
./start.sh admin unlock <username>      # lift a lockout after too many wrong passwords
./start.sh admin promote <username>     # make someone else an admin too
```

On Windows use `.\start.ps1 admin ...`; without the scripts, `docker compose exec app dotnet DndNotes.Api.dll admin ...`.

## The Server page

As the admin you get a **Server** page (next to Settings) with:

- an overview: version, accounts, games, image storage per game and free disk space;
- who may create accounts (overrides `REGISTRATION` in `.env` until you set it back);
- who may upload images (overrides `IMAGE_UPLOADS` the same way);
- accounts: reset links, new accounts, usernames, unlocking, retiring and deleting;
- all games, to take one over or **import** one from an export zip (a game moved from another server, or brought
  back from a player's export);
- the **activity log**: who did what and when, per game or for the whole server. Private things are only described
  as "a private note" and the like, never by name.

## Logs

`./start.sh logs` (or `docker compose logs -f app`) shows what the app is doing; `docker compose logs caddy` shows
the HTTPS side.

## Settings

All in `.env`; see `.env.example` for what each one does. After changing it, run `./start.sh` (or `docker compose up -d`) again
to apply it.
Less common settings (external login through Keycloak/Authentik, rate limits) can be added to the `app`
service's `environment` in `compose.yaml`.

| What | Where |
| --- | --- |
| Who can sign up | `REGISTRATION`: `Open`, `InviteOnly` (default) or `Closed` |
| Who can upload images | `IMAGE_UPLOADS`: `Everyone` (default) or `GameOwners` (each game's owner and the server's admins; players pick from the images shared with them) |
| Password reset emails | `SMTP_*`; without them the admin makes reset links on the Server page |
| Upload limits | `MAX_UPLOAD_BYTES`, `MAX_BYTES_PER_GAME`, `MAX_BYTES_PER_USER`, `MAX_TOTAL_BYTES` |
| Health check for monitoring | `GET /healthz` (app and database) |

If you use your own reverse proxy instead of Caddy (nginx, Traefik), forward to `127.0.0.1:8080`, set
`BEHIND_REVERSE_PROXY=true`, and allow request bodies of at least the upload limit (nginx: `client_max_body_size 10m;`).
