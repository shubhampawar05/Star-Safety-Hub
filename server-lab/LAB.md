# Server Lab: learn office hosting on your Mac

You will run a small app with the **same shape as the real office server** (React + Nginx + Node/Express + PostgreSQL in Docker), then reach it in three ways:

| Stage | Who can open the app | Needs router changes? |
|---|---|---|
| A. Localhost | Only your Mac | No |
| B. Office LAN | Anyone on office Wi-Fi | No |
| C. Private VPN (Tailscale) | Only devices you add, from anywhere | No |
| D. Public internet | Anyone on the internet (with login) | **Yes**, so we only study it, we don't do it |

Rules for the whole lab:
- **Read-only on the network.** Nothing here changes the router, Wi-Fi or firewall of the office. If a step says "ask the owner", do that before you continue.
- Run **one command at a time**, read the "What it means" part, then write the answer in [FINDINGS.md](FINDINGS.md).
- Each finding is either **Confirmed** (you saw it) or **Assumed** (you guessed it). Never mix them.

> **Note on the real project:** on 8 Dec 2026 we agreed the Star Safety Hub server is **LAN-only** (no outside access, no port forwarding). This lab still teaches VPN and public hosting so you understand the choice, but changing that decision needs the client's explicit OK.

---

## Part 0: Six ideas you need (5 minutes)

1. **Private IP** (`192.168.1.10`): your Mac's address *inside* the office. Only works inside the office. Many offices in the world use the same `192.168.1.x` numbers.
2. **Gateway / router** (`192.168.1.1`): the box that connects the office to the internet. Every packet leaving the office goes through it.
3. **Public IP**: the one address the whole office shares on the internet. The router swaps private IPs for the public IP on the way out. That swap is called **NAT**.
4. **NAT is one-way by default.** Inside → out works automatically. Outside → in is blocked, because the router doesn't know which inside device should get it. **Port forwarding** is the rule that says "traffic on port 443 goes to 192.168.1.50".
5. **CGNAT**: some ISPs don't give you a real public IP; they put many customers behind *their* NAT too. Then port forwarding on your router is useless, because the ISP's NAT blocks you first.
6. **Port**: a numbered door on one IP. `443` = HTTPS, `80` = HTTP, `22` = SSH, `5432` = PostgreSQL. A server only "exposes" the doors it listens on and that the firewall allows.

```
Office today:
  phone 192.168.1.x ─┐
  Mac   192.168.1.10 ─┼─► router 192.168.1.1 ─► ISP ─► internet
  (future server)    ─┘      (NAT: private → public IP)
```

---

## Part 1: Inspect the office network (read-only)

### 1.1 What does the internet see?

```bash
curl -4 https://api.ipify.org
```

- **What it does:** asks a public website "what IPv4 address did my request come from?". It only sends a normal web request.
- **What it means:** this is the address the office uses *outbound*. It does **not** prove that anyone can connect *inbound* to you.
- Write it in FINDINGS.md as `Public IP (outbound)`.

### 1.2 Is it the router's own address, or is there another NAT in between?

```bash
traceroute -n -m 4 1.1.1.1
```

- **What it does:** shows the first 4 "hops" (routers) your packets pass on the way to 1.1.1.1. `-n` shows numbers instead of names. It takes up to a minute; `* * *` lines are normal (that hop just doesn't answer).
- **What it means:**
  - Hop 1 should be `192.168.1.1` (your router). **Confirmed** gateway.
  - Look at hop 2 and later:
    - A normal public address → good sign, but still confirm in 1.3.
    - Private addresses (`10.x`, `172.16–31.x`, `100.64–127.x`) → **two possible meanings**, and traceroute can't tell them apart:
      1. The ISP's own internal routers just use private addresses (very common, harmless), **or**
      2. There's CGNAT or a second router, so your router doesn't have a public address.
    - Traceroute shows *which routers* you pass, not *where the address gets swapped (NAT)*. Only the router's WAN IP (1.3) settles it.

### 1.3 Router's WAN IP (only with the owner's permission)

The router's admin page shows the address the ISP gave it (called **WAN IP**, "Internet IP" or "PPPoE IP").

1. Ask the office owner: *"Can I log in to the router to read its status page? I won't change anything."*
2. Open `http://192.168.1.1` in a browser. The owner (or the vendor) types the password, not you if you weren't given it.
3. Find the **Status / Internet / WAN** page. **Read only. Don't click Save, Apply or Reboot.**
4. Also note: the router **brand and model**, and the **ISP name**.

**Compare it with 1.1:**

| Router WAN IP is… | Means |
|---|---|
| The same as the `curl` result | Office has its own public IPv4. Public hosting is *possible* later. |
| `100.64–127.x.x` | CGNAT. Port forwarding **cannot** work. Use VPN/tunnel instead. |
| `10.x`, `172.16–31.x`, `192.168.x` | Another router upstream (double NAT). Ask vendor/ISP. |
| Public, but different from `curl` | Something upstream changes it again. Ask the ISP. |

### 1.4 Does the public IP change? (static vs dynamic)

Run 1.1 again **tomorrow** and **after the router restarts** (don't restart it yourself). If the number changes, the IP is **dynamic**. Only the ISP can confirm "static IP" for sure; it's usually a paid add-on. Write it down as **Assumed** until the ISP or the bill confirms it.

### 1.5 Does the office have IPv6?

```bash
curl -6 --max-time 5 https://api64.ipify.org
```

- An address with colons (`2401:...`) → the ISP gives IPv6. Useful later, because IPv6 avoids CGNAT.
- An error/timeout → no IPv6. That's fine and common.

### 1.6 Are your phone and Mac on the same LAN?

On the phone: **Settings → Wi-Fi → (i) next to the office network** (iPhone) or **Wi-Fi → network details** (Android). Read its **IP address** and **router**.

- Phone IP is `192.168.1.something` and router `192.168.1.1` → same LAN as the Mac. **Confirmed.**
- Something else (e.g. `192.168.0.x` or `10.x`) → the phone is on a different network, maybe a **guest Wi-Fi**. Guest Wi-Fi often blocks devices from talking to each other.

Then, on the Mac:

```bash
arp -a | head -20
```

- **What it does:** lists devices your Mac has recently talked to on the LAN (IP and hardware address). Read-only.
- **What it means:** you'll see `192.168.1.1` (router) and maybe other office devices. Not every device shows up; it's only a recent-contacts list.

---

## Part 2: Stage A, run the stack on your Mac (localhost only)

### 2.1 Start Docker

Open **Docker Desktop** and wait until it says "Engine running". Then:

```bash
docker info --format '{{.ServerVersion}}'
```

A version number means the Docker engine is running. An error means Docker Desktop is still starting.

### 2.2 Create your secrets file

```bash
cd ~/Desktop/Star-Safety-Hub/server-lab && cp .env.example .env
```

Generate two random passwords (one per run):

```bash
openssl rand -base64 18
```

Open `.env` and paste one into `POSTGRES_PASSWORD` and another into `ADMIN_PASSWORD`. Keep `BIND_ADDR=127.0.0.1` for now.

- **Why a `.env` file:** secrets stay out of the code and out of git (`.gitignore` already lists it). On the real server, the same file lives only on the server.

### 2.3 Build and start

```bash
docker compose up -d --build
```

- **What it does:** builds two images (`api`, and `web` = React build + Nginx), pulls PostgreSQL, creates two private Docker networks, and starts 3 containers in the background (`-d`). The first build takes a few minutes.

```bash
docker compose ps
```

- You should see `db`, `api`, `web`, each `Up (healthy)` or `Up`.
- Look at the **PORTS** column: only `web` shows an arrow, `127.0.0.1:8080->80/tcp` ("Mac port 8080 goes to container port 80"). `db` shows `5432/tcp` and `api` shows `3000/tcp` **without an arrow**: those ports are open only inside Docker's private networks, not on your Mac. **That is the most important security idea in this lab.**

### 2.4 Test it

```bash
curl -s http://localhost:8080/api/health
```

Expect `{"status":"ok","database":"connected",...}`. The request went: curl → Nginx (web) → API → PostgreSQL → back.

Open **http://localhost:8080** in a browser. Sign in with `ADMIN_USERNAME` / `ADMIN_PASSWORD` from `.env` and add a note. The note shows **from which IP** it was created. On a Mac that will be something like `172.19.0.1`; Part 4.3 explains why.

---

## Part 3: What is actually exposed?

### 3.1 Which ports is your Mac listening on?

```bash
lsof -nP -iTCP -sTCP:LISTEN | grep -iE 'docker|COMMAND'
```

- **What it does:** lists programs waiting for incoming TCP connections. Docker Desktop holds the published ports.
- **What it means:** you should see `127.0.0.1:8080`. `127.0.0.1` = "only this machine". You should **not** see 5432 or 3000.

### 3.2 Prove the database is not reachable

```bash
nc -vz -G 2 localhost 5432
```

- **What it does:** tries to open port 5432 and gives up after 2 seconds.
- **What it means:** `Connection refused` = good. PostgreSQL is running, but only inside Docker's private `backend` network. (If you have your own PostgreSQL installed on the Mac, it may answer; that's not the lab's database.)

### 3.3 How do admins reach the database then?

```bash
docker compose exec db psql -U lab -d lab -c "select id, text, created_from_ip from notes;"
```

- **What it does:** runs `psql` *inside* the db container. You get in because you control Docker on this machine, not through a network port.
- On the real server it's the same: you SSH to the server (from inside the office or through VPN), then run this. Port 5432 never opens to anyone.

### 3.4 See the private Docker networks

```bash
docker network ls | grep server-lab
```

You'll see `server-lab_frontend` and `server-lab_backend`. `web` is only on `frontend`, `db` only on `backend`, and `api` on both. So even Nginx cannot talk to the database directly.

### 3.5 Watch the traffic

```bash
docker compose logs -f web api
```

Reload the page in the browser and watch requests appear. Press `Ctrl+C` to stop watching (the app keeps running). Every line shows the client IP. Keep this open during Part 4.

---

## Part 4: Stage B, open it to the office LAN

This is how the real server will work if it stays **LAN-only**.

### 4.1 Check the Mac's own firewall (read-only)

```bash
/usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate
```

- `disabled` → macOS won't block incoming connections.
- `enabled` → macOS may ask "Allow Docker to accept incoming connections?" in the next step. Clicking **Allow** only affects this Mac; that's your call, not the office's.

### 4.2 Bind to all network interfaces

In `.env`, change `BIND_ADDR=127.0.0.1` to `BIND_ADDR=0.0.0.0`. Then:

```bash
docker compose up -d
```

- **What it does:** Compose sees a changed setting and recreates only the `web` container.
- **What `0.0.0.0` means:** "listen on every network this Mac is connected to": Wi-Fi, Ethernet, VPN. Run 3.1 again and you'll see `*:8080` instead of `127.0.0.1:8080`.

### 4.3 Open it from your phone

Phone on **office Wi-Fi**, then open **http://192.168.1.10:8080** (use the Mac's current IP from `ipconfig getifaddr en0`).

- **Works** → your LAN allows device-to-device traffic. **Confirmed.** Sign in and add a note from the phone, then compare the "from" IP of both notes.
- **Doesn't load:**
  1. Phone IP not `192.168.1.x`? It's on another network (guest Wi-Fi or mobile data). See 1.6.
  2. Same subnet but still nothing? The Wi-Fi may have **client/AP isolation** on (devices can't see each other). That's a router setting: write it down, don't change it. A wired server usually isn't affected, but tell the vendor.
  3. macOS firewall blocking Docker (see 4.1).

> **Docker Desktop detail:** on a Mac, Docker Desktop runs inside a small virtual machine, so the app shows a Docker address like `172.19.0.1` (the Docker network's gateway) for *every* visitor, even your phone. That's Docker Desktop doing its own NAT. On an Ubuntu server with normal Docker you'll see the real `192.168.1.x` address of each visitor. Same app, different host. Good to know when you read logs later.

### 4.4 Why the real server needs a fixed LAN IP

Your Mac got `192.168.1.10` from the router automatically (**DHCP**). It can change after a restart. A server must always be at the same address, otherwise everyone's bookmark breaks. Two ways, both done by the vendor:
- **DHCP reservation** on the router (router always gives the server the same IP), or
- **Static IP** set on the server, outside the router's DHCP range.

Also worth asking: a **local name** like `hub.office` or `starsafety.local`, so people don't type numbers.

### 4.5 Close it again

Set `BIND_ADDR=127.0.0.1` in `.env` and run `docker compose up -d`. Don't leave your laptop serving the office.

---

## Part 5: Stage C, private remote access with a VPN (Tailscale)

**Ask first:** this uses Tailscale, a third-party service (free for personal use, you create the account yourself). For the real client project, remote access needs the client's explicit OK. For this lab, it's only your own Mac and phone.

**Why it works without touching the router:** each device makes an *outbound* connection to Tailscale, which NAT always allows. Devices then talk to each other over an encrypted tunnel. It even works behind CGNAT. Only devices logged into **your** Tailscale account can reach the app; for everyone else it doesn't exist.

1. Install Tailscale on the Mac (tailscale.com/download or the Mac App Store) and on the phone. Sign in with the same account on both.
2. On the Mac, find its Tailscale address in the Tailscale menu bar icon, or:
   ```bash
   /Applications/Tailscale.app/Contents/MacOS/Tailscale ip -4
   ```
   It starts with `100.` (Tailscale borrows the CGNAT range for its private addresses. That's on purpose and not the same as your ISP's CGNAT.)
3. Set `BIND_ADDR=0.0.0.0`, run `docker compose up -d`.
4. On the phone: **turn Wi-Fi off** (use mobile data), open `http://100.x.y.z:8080`.
5. It loads → you just reached a laptop in the office from "outside", with zero router changes. Add a note and look at the "from" IP.
6. Turn Tailscale off on the phone and reload. It stops working. That's the protection.

Set `BIND_ADDR` back to `127.0.0.1` afterwards. Tailscale traffic is encrypted, so plain `http://` is acceptable inside it; Tailscale can also issue HTTPS certificates if you want them later.

Other tools in the same family: **WireGuard** (you run it yourself; needs one router port-forward), **Cloudflare Tunnel / Zero Trust** (outbound tunnel, can also publish publicly with a login page in front).

---

## Part 6: Stage D, public hosting (study only, don't do)

To make the app reachable by anyone on the internet, **all** of these must be true:

1. The office has its own public IPv4 (Part 1: WAN IP = curl IP, not CGNAT). Static is strongly preferred; dynamic needs **dynamic DNS**.
2. The router gets **port forwarding**: TCP 443 (and 80 for certificate renewal/redirect) → server's fixed LAN IP. *Router change → owner's authorization + vendor.*
3. A **domain** (e.g. `hub.example.com`) with a DNS **A record** pointing to the public IP.
4. **HTTPS certificates** (Let's Encrypt, free), added in Nginx. Without HTTPS, passwords travel in clear text across the internet.
5. Hardening: only 80/443 forwarded; never 22 (SSH) or 5432 (PostgreSQL); server firewall (`ufw`); automatic security updates; login rate limiting (this lab's API already limits 10 tries/15 min per IP); strong passwords or 2FA; logs and alerts; tested backups.
6. Someone is responsible for watching it. Public servers get scanned by bots within **minutes** of going online.

You can't safely "try" this from a laptop in the office, and you shouldn't: it would open the office network. If the business ever needs public access, a **Cloudflare Tunnel** (outbound, no port forwarding, works behind CGNAT) is the gentler path, but it's still a decision for the owner.

---

## Part 7: Run it like a server (operations practice)

### 7.1 Back up the database

```bash
mkdir -p backups && docker compose exec -T db pg_dump -U lab -d lab > backups/lab-$(date +%F).sql
```

- **What it does:** dumps the whole database as SQL into a dated file on your Mac.
- Check it's not empty: `ls -lh backups/`

### 7.2 Practise a restore (the part people skip)

Delete all notes, then restore:

```bash
docker compose exec db psql -U lab -d lab -c "truncate notes;"
```

```bash
docker compose exec -T db psql -U lab -d lab -c "drop schema public cascade; create schema public;" && docker compose exec -T db psql -U lab -d lab < backups/lab-$(date +%F).sql
```

Reload the app: the notes are back. **A backup you never restored is a hope, not a backup.**

### 7.3 Survive a restart

```bash
docker compose restart
```

Notes are still there, because the data lives in the `dbdata` **volume**, not in the container. `restart: unless-stopped` in the compose file means containers come back after the server reboots too.

### 7.4 Update the app

Change some text in `web/src/App.jsx`, then:

```bash
docker compose up -d --build web
```

Only `web` is rebuilt; the database keeps running. This is your future deploy step.

### 7.5 Stop vs delete

```bash
docker compose down
```

Stops and removes containers, **keeps** the database volume. `docker compose down -v` also **deletes all data**. Never run `-v` on the real server without a fresh backup.

---

## Part 8: Decide

| | LAN-only | VPN (Tailscale/WireGuard) | Public internet |
|---|---|---|---|
| Who can reach it | People in the office | Devices you enrol | Anyone (then login) |
| Router changes | None (just a fixed IP for the server) | None (Tailscale) / one port (WireGuard) | Port forward 80/443 |
| Needs public static IP | No | No | Yes (or tunnel) |
| Works behind CGNAT | Yes | Yes | No (unless tunnel) |
| Attack surface | Smallest | Small | Largest |
| Ongoing effort | Low | Low–medium | High |
| Fits Star Safety Hub decision (8 Dec) | **Yes** | Needs client OK | Needs client OK |

**Recommendation for now:** build and deploy as **LAN-only**. Design the app so adding a VPN later changes nothing in the code (it won't; you just proved that with `BIND_ADDR`).

Next: fill [FINDINGS.md](FINDINGS.md), then use [SERVER-CHECKLIST.md](SERVER-CHECKLIST.md) with the vendor.
