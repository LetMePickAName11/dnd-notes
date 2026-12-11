# D&D Notes: self-hosting

A shared note-taking app for D&D groups: notes with links, NPCs, locations with maps, quests, player characters
and a loot pool, each note public to the group or private to one player. You run it yourself, for your group.

Everything runs in Docker: the app (one ready-made image), Postgres, and optionally Caddy for HTTPS. You need a
machine that stays on (a home server, a spare PC, a small VPS) with Docker installed. The app itself contacts
nothing outside your server: no accounts elsewhere, no tracking.

You run it with the **D&D Notes Dashboard**: one small program that sets the server up, starts, stops, updates and
backs it up, from a page in your browser.

## 1. Start it

Install [Docker](https://docs.docker.com/get-docker/) (Docker Desktop on Windows and Mac) and start it once. On
Windows, Docker Desktop needs WSL 2: if it complains about WSL, open PowerShell as administrator, run
`wsl --install`, restart, and start Docker Desktop again.

Download the Dashboard for your computer from the [Releases page](https://github.com/LetMePickAName11/dnd-notes/releases/latest)
and unpack it into a folder of its own (your server's settings and backups end up there too):

| Computer | Download | Then |
| --- | --- | --- |
| Windows | `dnd-notes-windows.zip` | Double-click `DndNotesDashboard.exe` |
| Mac (Apple Silicon or Intel) | `dnd-notes-mac.zip` | Double-click `DndNotesDashboard.app` |
| Linux (x64) | `dnd-notes-linux-x64.tar.gz` | Run `./dnd-notes-dashboard` |

**The first time**, your computer warns about a program from the internet that isn't signed (signing costs money
every year; this is a free project):

- **Windows** shows "Windows protected your PC": click **More info**, then **Run anyway**.
- **Mac** says it can't check the app: open **System Settings**, **Privacy & Security**, scroll down and click
  **Open Anyway** next to DndNotesDashboard, then open it again.

It opens its page in your browser and walks you through the setup:

1. It checks that Docker is installed and running, and says what to do if it isn't.
2. It asks **who will use the server**:
   - **Only this computer**, to try it out. Nobody else can reach it, so invite links won't work for others yet.
   - **Your home network** (same Wi-Fi), without HTTPS.
   - **Your group over the internet** with a free DuckDNS name (HTTPS).
   - **Your group over the internet** with your own domain (HTTPS).

   Starting with "only this computer" is fine: change it later under Settings. For the internet, read
   [Make it reachable for your group](#2-make-it-reachable-for-your-group) first.
3. **Save and start** downloads D&D Notes and starts it (a few minutes the first time).

Then **create your account first**: it becomes the server's admin. The Dashboard's "Create the admin account" button
opens the sign-up page with the setup code filled in, so nobody else can claim the server before you.

As the admin you create the games (My games, New game). Invite your group from a game's settings. If someone else
runs the game, invite them and make them its owner under Players; you can stay in as a player or leave.

**Closing the Dashboard's page doesn't stop D&D Notes**: it keeps running for your players, and Docker starts it again
after the computer restarts. The Dashboard itself quits a minute after its page is closed; open it again whenever you
need it.

### The Dashboard

| Screen | What it does |
| --- | --- |
| Home | Running or not, the address players use, the version and the last backup. Start, Stop, Open the app |
| Update | What's new in the newest version, and Update now |
| Backups | Back up now, the backups made so far, how many to keep |
| Accounts | Password reset links, unlocking accounts and addresses, making someone admin: for when someone can't get into the app itself |
| Settings | Who can reach the server, who can join (sign-up and image uploads), email, updating on start, and a few advanced settings |
| Logs | What the app is doing, live, to copy when asking for help |

### Without the page

The same program works in a terminal, e.g. on a Linux server without a screen (on Windows `.\DndNotesDashboard.exe`;
on a Mac `./DndNotesDashboard.app/Contents/MacOS/DndNotesDashboard`):

```
dnd-notes-dashboard start            start; update first when there's a newer version (unless turned off)
dnd-notes-dashboard start --no-update
dnd-notes-dashboard stop             stop everything (your data stays)
dnd-notes-dashboard update           back up, download the newest version, restart
dnd-notes-dashboard backup           copy the database and uploads into backups/<date>
dnd-notes-dashboard logs             follow the app's log (Ctrl+C stops following; the app keeps running)
dnd-notes-dashboard setup            ask again who will use the server
dnd-notes-dashboard status           running or not, version, addresses, last backup
dnd-notes-dashboard admin <...>      maintenance, see "Locked out" below
dnd-notes-dashboard page --port N    the page without opening a browser, e.g. through an SSH tunnel
```

They end with exit code 0 when they worked, so they fit in a scheduled task or a systemd unit.

## 2. Make it reachable for your group

The app shouldn't be on the internet without HTTPS: logins and passwords would travel unencrypted. Caddy (included,
optional) handles HTTPS and renews its Let's Encrypt certificate automatically. The Dashboard asks for the domain (or
the DuckDNS name and token) and fills in `.env`; what you do yourself is getting a name and opening the ports. You
need:

1. **A domain name** pointing at your public IP address, e.g. `notes.example.com`.
   Let's Encrypt doesn't issue certificates for bare IP addresses. If your home IP changes now and then, use
   dynamic DNS (many routers have it built in, or your DNS provider may offer an updater).
   **Free option, DuckDNS:** sign in at https://www.duckdns.org, add a name (e.g. `mygroup` gives
   `mygroup.duckdns.org`), and copy the token shown at the top of the page. The Dashboard asks for both; a small
   container then keeps the name pointing at your IP.
   The token lets anyone point your name elsewhere: it's kept in `.env` only. If it leaks, make a new one on the
   DuckDNS page and enter it under Settings.
2. **Port forwarding** on the router: TCP 80 and TCP+UDP 443 to the machine running Docker.
   Port 80 is needed for getting the certificate and for redirecting to HTTPS.
   Don't forward 8080 or 5432.
3. **The firewall** on that machine must allow 80 and 443 (Windows asks the first time Docker opens them).
4. **Settings** (or the first setup): "Online, with a free DuckDNS name" or "Online, with my own domain". The
   "Check" button there says where the name points now.

Saving restarts the server. It then checks whether the address answers and says so. The first start can take a
minute while Caddy gets the certificate; `docker compose logs caddy` shows how it's going. Open
`https://notes.example.com` from a phone on mobile data (not your Wi-Fi) to check that it works from outside.

**If it doesn't work from outside**, check whether your provider uses CGNAT: compare the WAN/Internet IP your
router shows with what a "what is my IP" site says. If they differ, ports can't be forwarded to you; ask the
provider for a public IPv4 address, or run it on a small VPS instead.

**Only your home network** makes it reachable at `http://<this computer's IP>:8080` for everyone on your Wi-Fi,
without HTTPS. Fine for playing around one table; not for the internet.

**Without opening ports**: run it on `BIND_ADDRESS=0.0.0.0` inside a VPN that every player joins (e.g. WireGuard).
That's the most private option, but every player has to set up the VPN.

## Updating

Starting updates by itself: when a newer version is out, it says so, backs up and updates before starting (a few
minutes, mostly downloading). If the backup doesn't work out, it starts the version you have instead and doesn't
update. To update only when you choose, turn off "Update on start" under Settings and use the Update screen.

An update does everything in one go:

1. makes a backup, and stops there if it can't;
2. brings the files in this folder up to date: `compose.yaml`, `Caddyfile`, `.env.example` and this README (with a
   git clone that's `git pull`). `.env` and `backups/` are never touched;
3. adds settings the new version brings to `.env`, with their defaults (in a terminal, `update` asks for each one);
   nothing already in `.env` changes;
4. downloads the new version of the app and restarts. Database changes are applied when the app starts;
5. updates the Dashboard itself when the release has a newer one.

To stay on one release, enter it under Settings, Advanced, "Version to run" (`VERSION` in `.env`, e.g. `0.3.0`);
starting then doesn't update, and updating only changes something after you change that number. The Releases page
lists what changed in each version.

Since updating replaces `compose.yaml` and `Caddyfile`, don't change those: put your own additions in a
`compose.override.yaml` next to them, which Docker Compose reads on top of `compose.yaml` and updating leaves alone.

**Coming from the old scripts** (`start.sh`, `start.cmd` and the rest): their next update hands over to the Dashboard
by itself. It downloads the Dashboard into the same folder, finishes the update and opens it; from then on use the
Dashboard. Its first start moves the old scripts into `old-scripts/`, which you can delete. Nothing else changes:
same `.env`, same data.

## Backups

Two things hold all data: the database and the uploaded images. A backup (Backups, "Back up now", or
`dnd-notes-dashboard backup`) copies both into `backups/<date>` and keeps the newest 14 (changeable on the Backups
screen).

**Every night, automatically**: let the machine's scheduler run it.

- Linux: `crontab -e` and add a line like
  `30 4 * * * /path/to/dnd-notes/dnd-notes-dashboard backup >> /path/to/dnd-notes/backups/backup.log 2>&1`
- Mac: the same with `/path/to/DndNotesDashboard.app/Contents/MacOS/DndNotesDashboard backup`
- Windows: in Task Scheduler, create a daily task with program `C:\path\to\dnd-notes\DndNotesDashboard.exe`,
  argument `backup`, and "Start in" set to that folder.

Backups on the same disk don't help if that disk fails: copy the `backups` folder elsewhere now and then (a USB
drive, another computer, a cloud folder you trust).

By hand, in a terminal in this folder (these work the same in bash and PowerShell):

```bash
# Back up (to the current folder)
docker compose exec db pg_dump -U dndnotes -d dndnotes -Fc -f /tmp/dndnotes.dump
docker compose cp db:/tmp/dndnotes.dump ./dndnotes.dump
docker compose cp app:/app/data ./dndnotes-data

# Restore (into a running stack; replaces what's there). For a backup the Dashboard made, use the
# dndnotes.dump and data in its backups/<date> folder.
docker compose cp ./dndnotes.dump db:/tmp/dndnotes.dump
docker compose exec db pg_restore -U dndnotes -d dndnotes --clean --if-exists /tmp/dndnotes.dump
docker compose cp ./dndnotes-data/. app:/app/data
docker compose exec -u root app chown -R app:app /app/data   # copied files arrive owned by root
docker compose restart app
```

`dndnotes-data` holds the uploaded images and the keys that encrypt login cookies (without the keys, everyone
just has to log in again). Keep copies somewhere other than the server itself.

## Locked out, or the admin forgot their password

Without email, password resets go through the admin (Server, Accounts). If the admin can't log in either, use the
Dashboard's **Accounts** screen, or the same in a terminal:

```bash
dnd-notes-dashboard admin list                   # accounts, and who's admin or locked out
dnd-notes-dashboard admin reset-link <username>  # a reset link to open in a browser (works once, for a day)
dnd-notes-dashboard admin unlock <username>      # lift a lockout after too many wrong passwords
dnd-notes-dashboard admin promote <username>     # make someone else an admin too
dnd-notes-dashboard admin blocked                # addresses blocked after too many wrong passwords
dnd-notes-dashboard admin unblock <address>      # let one in again, e.g. your own
```

Without the Dashboard: `docker compose exec app dotnet DndNotes.Api.dll admin ...` in this folder.

**Recognised devices.** A browser that has logged into an account before is recognised (by a cookie the server
signs). Someone guessing a player's password elsewhere can't lock that player out: their own browser keeps logging in
normally. Only devices that never logged into the account wait when it's under attack (up to 15 minutes).

**Blocked addresses.** Three wrong passwords from one internet address block it for good, so nobody gets to keep
guessing. The admin unblocks it on the Server page (Blocked addresses), which lists the usernames tried from it.
This computer and your home network are never blocked, and recognised devices get through anyway. If you're the one
blocked on a new device while away from home, unblock your address on the Dashboard's Accounts screen, or from home.

**Visitors' addresses (Windows and Mac).** Docker Desktop hides visitors' real internet addresses from the app:
every visitor seems to come from Docker's own address. Blocking addresses then can't work (it simply does nothing),
and logins are protected by recognised devices and per-account limits instead, which is enough for a group's server.
Unknown devices then share one budget of login requests, so it's three times as large there (30 a minute).
The Server page says when this is the case. On Linux, with Docker itself rather than Docker Desktop, the app sees
real addresses and blocking works too.

## The Server page

As the admin you get a **Server** page (next to Settings) with:

- an overview: version, accounts, games, image storage per game and free disk space, and who can reach the
  server (with a warning when you're not using the address players get);
- who may create accounts and who may upload images (shown there; the host changes them in the Dashboard's Settings,
  which keeps them in `.env` as `REGISTRATION` and `IMAGE_UPLOADS`);
- accounts: reset links, new accounts, usernames, unlocking, retiring and deleting;
- all games, to take one over or **import** one from an export zip (a game moved from another server, or brought
  back from a player's export);
- the **activity log**: who did what and when, per game or for the whole server. Private things are only described
  as "a private note" and the like, never by name.

## Logs

The Dashboard's **Logs** screen (or `dnd-notes-dashboard logs`, or `docker compose logs -f app`) shows what the app
is doing; `docker compose logs caddy` shows the HTTPS side.

## Settings

The Dashboard's Settings screen covers who can reach the server, who can join, email, updating and the usual limits. Everything is
in `.env`, in four groups: basics, who can reach the server, email, and advanced settings you can usually leave
alone. `.env.example` explains each one. After editing `.env` by hand, start the server again to apply it (Stop,
then Start). Less common settings (external login through Keycloak/Authentik, rate limits) can be added to the `app`
service's `environment` in a `compose.override.yaml`.

| What | Where |
| --- | --- |
| Who can sign up | Settings, Who can join (`REGISTRATION`: `Open`, `InviteOnly` (default) or `Closed`) |
| Who can upload images | Settings, Who can join (`IMAGE_UPLOADS`: `Everyone` (default) or `GameOwners`: each game's owner and the server's admins; players pick from the images shared with them) |
| Password reset emails | Settings, Email (`SMTP_*`); without them the admin makes reset links on the Server page |
| Image sizes | `MAX_IMAGE_SIDE`: images are stored at most this many pixels wide or tall (default 8192); browsers shrink bigger ones before uploading. Raising it, raise `MEMORY_LIMIT` too. `MAX_UPLOAD_BYTES`: largest file per upload (default 10 MB, at most 50 MB) |
| Image storage | `MAX_BYTES_PER_GAME`, `MAX_BYTES_PER_USER`, `MAX_TOTAL_BYTES`, counted after conversion to WebP. The server's admins only count against the total |
| Health check for monitoring | `GET /healthz` (app and database) |

If you use your own reverse proxy instead of Caddy (nginx, Traefik), forward to `127.0.0.1:8080`, set
`BEHIND_REVERSE_PROXY=true`, and allow request bodies of at least the upload limit (nginx: `client_max_body_size 11m;`).
