# D&D Notes: self-hosting

A shared note-taking app for D&D groups: notes with links, NPCs, locations with maps, quests, player characters
and a loot pool, each note public to the group or private to one player. You run it yourself, for your group.

Everything runs in Docker: the app (one ready-made image), Postgres, and optionally Caddy for HTTPS. You need a
machine that stays on (a home server, a spare PC, a small VPS) with Docker installed. The app itself contacts
nothing outside your server: no accounts elsewhere, no tracking.

## 1. Start it

Install [Docker](https://docs.docker.com/get-docker/) (Docker Desktop on Windows and Mac). On Windows, Docker
Desktop needs WSL 2: if it complains about WSL, open PowerShell as administrator, run `wsl --install`, restart, and
start Docker Desktop again.

Then get this folder, either with git (easiest to update) or as a zip from the Releases page (unpack it first):

```bash
git clone https://github.com/LetMePickAName11/dnd-notes.git
cd dnd-notes
```

and start it:

- **Windows:** double-click `start.cmd` (or run `.\start.cmd` in a terminal in this folder)
- **Linux, Mac:** `./start.sh`

The first time, it asks **who will use the server**:

1. **Only this computer**, to try it out. Nobody else can reach it, so invite links won't work for others yet.
2. **Your home network** (same Wi-Fi), without HTTPS.
3. **Your group over the internet** with a free DuckDNS name (HTTPS).
4. **Your group over the internet** with your own domain (HTTPS).

Starting with 1 is fine: run `setup.cmd` (or `./setup.sh`) later to go online, then start again. For 3 and 4, read
[Make it reachable for your group](#2-make-it-reachable-for-your-group) first.

The script then creates `.env` with a random database password, downloads and starts everything, and ends by
saying where the app is and who can reach it. Docker restarts it by itself after the machine restarts; if it
isn't running, start it again the same way.

Open the address it shows and **create your account first**: the first account becomes the server's admin. The
start page asks for the setup code the script printed (it's also `ADMIN_SETUP_TOKEN` in `.env`), so nobody else
can claim the server before you.

As the admin you create the games (My games, New game). Invite your group from a game's settings. If someone else
runs the game, invite them and make them its owner under Players; you can stay in as a player or leave.

### Everything you can run

Each task has its own file in this folder. On Windows double-click the `.cmd` file (or run it in a terminal, e.g.
`.\backup.cmd`); on Linux and Mac run the `.sh` file (e.g. `./backup.sh`).

| File | What it does |
| --- | --- |
| `start` | Starts the server (the first time: asks who will use it) |
| `setup` | Asks again who will use the server, e.g. to go from "only this computer" to online |
| `update` | Backs up, downloads the newest version and restarts |
| `backup` | Copies the database and uploads into `backups/<date>` |
| `logs` | Shows what the app is doing (Ctrl+C stops showing; the app keeps running) |
| `stop` | Stops everything; your data stays |
| `admin` | Maintenance from the command line, see [Locked out](#locked-out-or-the-admin-forgot-their-password) |

Windows: the `.cmd` files run `start.ps1` for you, so PowerShell's "running scripts is disabled on this system"
doesn't get in the way. You never need to change that setting.

## 2. Make it reachable for your group

The app shouldn't be on the internet without HTTPS: logins and passwords would travel unencrypted. Caddy (included,
optional) handles HTTPS and renews its Let's Encrypt certificate automatically. `setup` asks for the domain (or the
DuckDNS name and token) and fills in `.env`; what you do yourself is getting a name and opening the ports. You need:

1. **A domain name** pointing at your public IP address, e.g. `notes.example.com`.
   Let's Encrypt doesn't issue certificates for bare IP addresses. If your home IP changes now and then, use
   dynamic DNS (many routers have it built in, or your DNS provider may offer an updater).
   **Free option, DuckDNS:** sign in at https://www.duckdns.org, add a name (e.g. `mygroup` gives
   `mygroup.duckdns.org`), and copy the token shown at the top of the page. `setup` asks for both; a small container
   then keeps the name pointing at your IP.
   The token lets anyone point your name elsewhere: keep it in `.env` only. If it leaks, make a new one on the
   DuckDNS page and run `setup` again.
2. **Port forwarding** on the router: TCP 80 and TCP+UDP 443 to the machine running Docker.
   Port 80 is needed for getting the certificate and for redirecting to HTTPS.
   Don't forward 8080 or 5432.
3. **The firewall** on that machine must allow 80 and 443 (Windows asks the first time Docker opens them).
4. **`setup`** with answer 3 (DuckDNS) or 4 (your own domain). It fills in `DOMAIN`, `COMPOSE_PROFILES`,
   `PUBLIC_URL`, `BEHIND_REVERSE_PROXY` and `BIND_ADDRESS` in `.env`.

Then `start` again. It checks whether the address answers and says so. The first start can take a minute while Caddy gets the certificate;
`docker compose logs caddy` shows how it's going. Open `https://notes.example.com` from a phone on mobile data
(not your Wi-Fi) to check that it works from outside.

**If it doesn't work from outside**, check whether your provider uses CGNAT: compare the WAN/Internet IP your
router shows with what a "what is my IP" site says. If they differ, ports can't be forwarded to you; ask the
provider for a public IPv4 address, or run it on a small VPS instead.

**Only your home network**: `setup` answer 2 makes it reachable at `http://<this computer's IP>:8080` for
everyone on your Wi-Fi, without HTTPS. Fine for playing around one table; not for the internet.

**Without opening ports**: run it on `BIND_ADDRESS=0.0.0.0` inside a VPN that every player joins (e.g. WireGuard).
That's the most private option, but every player has to set up the VPN.

## Updating

`start` updates by itself: when a newer version is out, it says so, backs up and updates before starting (a few
minutes, mostly downloading). If the backup doesn't work out, it starts the version you have instead and doesn't
update. To update only when you choose, set `AUTO_UPDATE=false` in `.env` and run `update` (`update.cmd` on
Windows, `./update.sh` on Linux and Mac) yourself.

An update does everything in one go:

1. makes a backup, and stops there if it can't;
2. brings the files in this folder up to date: the scripts, `compose.yaml`, `Caddyfile`, `.env.example` and this
   README. With a git clone that's `git pull`; otherwise it downloads them from the release. `.env` and `backups/`
   are never touched;
3. asks about settings the new version adds, showing what each one does; press Enter to keep the default. (Run by
   a scheduler, without anyone to answer, it uses the defaults and says so.) Nothing already in `.env` changes;
4. downloads the new version of the app and restarts. Database changes are applied when the app starts.

To stay on one release, set `VERSION` in `.env` (e.g. `VERSION=0.3.0`); `start` then doesn't update, and `update`
only changes something after you change that number. The Releases page lists what changed in each version.

Since `update` replaces `compose.yaml` and `Caddyfile`, don't change those: put your own additions in a
`compose.override.yaml` next to them, which Docker Compose reads on top of `compose.yaml` and `update` leaves alone.

**Folders from before this way of updating** (version 0.4.2 and older, unpacked from a zip): their `update` only
updates the app. Once, download the newest release zip, unpack it, copy `.env` (and `backups/`) from the old folder
into it and run `update` there. Your games aren't in the folder: they're in Docker, and the new folder uses the
same ones. From then on `update` keeps the folder up to date by itself.

## Backups

Two things hold all data: the database and the uploaded images. `backup` (`backup.cmd`, `./backup.sh`)
copies both into `backups/<date>` and keeps the newest 14 (`KEEP_BACKUPS` in `.env`).

**Every night, automatically**: let the machine's scheduler run it.

- Linux, Mac: `crontab -e` and add a line like
  `30 4 * * * cd /path/to/dnd-notes && ./backup.sh >> backups/backup.log 2>&1`
- Windows: in Task Scheduler, create a daily task with program `C:\path\to\dnd-notes\backup.cmd` and "Start in"
  set to that folder. (Tasks made earlier that run `start.ps1 backup` keep working.)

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
./admin.sh list                   # accounts, and who's admin or locked out
./admin.sh reset-link <username>  # prints a reset link to open in a browser (works once, for a day)
./admin.sh unlock <username>      # lift a lockout after too many wrong passwords
./admin.sh promote <username>     # make someone else an admin too
./admin.sh blocked                # addresses blocked after too many wrong passwords
./admin.sh unblock <address>      # let one in again, e.g. your own
```

**Recognised devices.** A browser that has logged into an account before is recognised (by a cookie the server
signs). Someone guessing a player's password elsewhere can't lock that player out: their own browser keeps logging in
normally. Only devices that never logged into the account wait when it's under attack (up to 15 minutes).

**Blocked addresses.** Three wrong passwords from one internet address block it for good, so nobody gets to keep
guessing. The admin unblocks it on the Server page (Blocked addresses), which lists the usernames tried from it.
This computer and your home network are never blocked, and recognised devices get through anyway. If you're the one
blocked on a new device while away from home, unblock your address with `admin unblock` on the server, or from home.

**Visitors' addresses (Windows and Mac).** Docker Desktop hides visitors' real internet addresses from the app:
every visitor seems to come from Docker's own address. Blocking addresses then can't work (it simply does nothing),
and logins are protected by recognised devices and per-account limits instead, which is enough for a group's server.
Unknown devices then share one budget of login requests, so it's three times as large there (30 a minute).
The Server page says when this is the case. On Linux, with Docker itself rather than Docker Desktop, the app sees
real addresses and blocking works too.

On Windows run `.\admin.cmd list` and so on in a terminal in this folder; without the scripts,
`docker compose exec app dotnet DndNotes.Api.dll admin ...`.

## The Server page

As the admin you get a **Server** page (next to Settings) with:

- an overview: version, accounts, games, image storage per game and free disk space, and who can reach the
  server (with a warning when you're not using the address players get);
- who may create accounts (overrides `REGISTRATION` in `.env` until you set it back);
- who may upload images (overrides `IMAGE_UPLOADS` the same way);
- accounts: reset links, new accounts, usernames, unlocking, retiring and deleting;
- all games, to take one over or **import** one from an export zip (a game moved from another server, or brought
  back from a player's export);
- the **activity log**: who did what and when, per game or for the whole server. Private things are only described
  as "a private note" and the like, never by name.

## Logs

`logs` (`logs.cmd`, `./logs.sh`, or `docker compose logs -f app`) shows what the app is doing; `docker compose logs caddy` shows
the HTTPS side.

## Settings

All in `.env`, in four groups: basics, who can reach the server (filled in by `setup`), email, and advanced
settings you can usually leave alone. `.env.example` explains each one. After editing, run `start` again to apply it.
Notepad works, but an editor that colours `.env` files (e.g. VS Code) makes it easier to read.
Less common settings (external login through Keycloak/Authentik, rate limits) can be added to the `app`
service's `environment` in `compose.yaml`.

| What | Where |
| --- | --- |
| Who can sign up | `REGISTRATION`: `Open`, `InviteOnly` (default) or `Closed` |
| Who can upload images | `IMAGE_UPLOADS`: `Everyone` (default) or `GameOwners` (each game's owner and the server's admins; players pick from the images shared with them) |
| Password reset emails | `SMTP_*`; without them the admin makes reset links on the Server page |
| Image sizes | `MAX_IMAGE_SIDE`: images are stored at most this many pixels wide or tall (default 8192); browsers shrink bigger ones before uploading. Raising it, raise `MEMORY_LIMIT` too. `MAX_UPLOAD_BYTES`: largest file per upload (default 10 MB, at most 50 MB) |
| Image storage | `MAX_BYTES_PER_GAME`, `MAX_BYTES_PER_USER`, `MAX_TOTAL_BYTES`, counted after conversion to WebP. The server's admins only count against the total |
| Health check for monitoring | `GET /healthz` (app and database) |

If you use your own reverse proxy instead of Caddy (nginx, Traefik), forward to `127.0.0.1:8080`, set
`BEHIND_REVERSE_PROXY=true`, and allow request bodies of at least the upload limit (nginx: `client_max_body_size 11m;`).
