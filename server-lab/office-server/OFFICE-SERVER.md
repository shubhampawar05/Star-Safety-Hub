# Office server simulation

Practise the real office server setup on your Mac. You get a **fresh Ubuntu 24.04 machine** (a container). Then you:

1. install Docker on it
2. deploy server-lab
3. turn on the firewall
4. test access from the network
5. pull the plug

```
your phone / Mac ──► Mac 192.168.1.10:8090 ──┐
office-laptop 10.10.0.20 ── office network ──┼──► office-server (Ubuntu 24.04)
guest-phone   10.20.0.20 ── guest network  ──┘     10.10.0.10 / 10.20.0.10
                                                   └─ Docker ─► web ─► api ─► db
```

| Here | On the real server |
|---|---|
| office-server container | the Ubuntu machine in the office |
| `docker compose exec server bash` | `ssh admin@<server IP>` |
| office-laptop | a staff PC on the office network: should get in |
| guest-phone | a device on guest Wi-Fi or another network: should be blocked |
| Mac port 8090 | the server's port 8080 |

You'll use **two terminal tabs**:
- **Mac** tab: in the `server-lab/office-server` folder.
- **Server** tab: logged in to the server. You're root there, so commands have no `sudo`. On the real server, put `sudo` in front.

---

## 0. Switch the server on (Mac tab)

```bash
cd /Users/shubhamchopde/Desktop/Star-Safety-Hub/server-lab/office-server
```

```bash
docker compose up -d --build
```

## 1. Log in and look around (Server tab)

```bash
cd /Users/shubhamchopde/Desktop/Star-Safety-Hub/server-lab/office-server && docker compose exec server bash
```

You're now "on the server". Check it:

```bash
head -2 /etc/os-release
```

```bash
hostname -I
```

```bash
docker
```

You'll see Ubuntu 24.04 and its two IPs (office and guest). The last command answers `docker: command not found`: a fresh server has no Docker.

## 2. Install Docker (Server tab)

```bash
apt update
```

```bash
apt install -y docker.io docker-compose-v2
```

```bash
start-docker
```

(Real server: `sudo systemctl enable --now docker`. That starts Docker now and at every boot.)

```bash
docker run --rm hello-world
```

`Hello from Docker!` means Docker works.

## 3. Copy the app onto the server (Mac tab)

⚠️ Run this on the **Mac**, not on the server. If your prompt says `root@office-server`, you're on the server: use your other tab, or type `exit` first. The script sends the code from the Mac to the server, so the server can't run it.

```bash
cd /Users/shubhamchopde/Desktop/Star-Safety-Hub/server-lab/office-server
```

```bash
./copy-app.sh
```

Then go back to the server tab for step 4. If you typed `exit`, log in again with `docker compose exec server bash`.

This puts the code in `/opt/server-lab` on the server. Your `.env` is **not** copied: the server gets its own passwords.

(Real server: `git clone` the repo, or `scp` the folder.)

## 4. Configure and start the app (Server tab)

```bash
cd /opt/server-lab
```

```bash
cp .env.example .env
```

Make two random passwords and copy them:

```bash
openssl rand -hex 24; openssl rand -hex 24
```

Edit the settings:

```bash
nano .env
```

- Set `BIND_ADDR=0.0.0.0`.
- Paste one password into `POSTGRES_PASSWORD` and the other into `ADMIN_PASSWORD`.
- Save with Ctrl+O, Enter, then exit with Ctrl+X.

Only root may read the file:

```bash
chmod 600 .env
```

Build and start (the first build takes a few minutes):

```bash
docker compose up -d --build
```

```bash
docker compose ps
```

All three (db, api, web) should say `Up`.

## 5. Test from the network (Mac tab)

- **Your Mac or phone:** open **http://192.168.1.10:8090** in the browser.
- **Office laptop:**

  ```bash
  docker compose exec office-laptop wget -qO- -T 3 http://10.10.0.10:8080/api/health
  ```

- **Guest phone:**

  ```bash
  docker compose exec guest-phone wget -qO- -T 3 http://10.20.0.10:8080/api/health
  ```

`{"status":"ok",...}` = got in. `download timed out` (or the page won't load) = blocked.

Shortcut: `./test.sh` runs all three tests and prints ✅ got in or ❌ blocked for each.

Right now **all three get in.** There is no firewall yet.

## 6. Turn on the firewall (Server tab)

```bash
ufw default deny incoming
```

```bash
ufw allow from 10.10.0.0/24 to any port 22 proto tcp
```

(This allows SSH from the office network. On the real server, always do this **before** `ufw enable`, or you lock yourself out.)

```bash
ufw --force enable
```

Run the tests from step 5 again. **All three still get in!**

That is not a mistake. Docker adds its own firewall rules for published ports, and they skip ufw. On a real server this means the app stays open to everyone even though `ufw status` says "deny". That's the most common Docker security mistake.

## 7. Make ufw control Docker (Server tab)

Add the fix to ufw's rules, then reload:

```bash
cat /root/ufw-docker-after.rules >> /etc/ufw/after.rules
```

```bash
ufw reload
```

(The file is [ufw-docker-after.rules](ufw-docker-after.rules). On the real server, paste the same lines at the end of `/etc/ufw/after.rules` with `sudo nano`.)

Test again: **all three are blocked.** Now ufw decides.

Allow the office network:

```bash
ufw route allow proto tcp from 10.10.0.0/24 to any port 80
```

Test: **office laptop gets in, guest phone and your Mac/phone are blocked.**

Port `80` here is the web container's own port. Docker forwards server port 8080 → container port 80 before ufw checks it. `route` is used because the traffic is passed on to a container, not handled by Ubuntu itself.

Now let your Mac and phone in:

```bash
ufw route allow proto tcp from 192.168.65.0/24 to any port 80
```

Test: **Mac/phone and office laptop get in, guest phone is still blocked.**

`192.168.65.0/24` is Docker Desktop's network. Your phone's traffic reaches the server from there, not from its real `192.168.1.x` IP. On the real server you'd allow the office subnet, such as `192.168.1.0/24`, and the phone's real IP would count.

See all rules:

```bash
ufw status numbered
```

## 8. Power cut test (Mac tab)

```bash
docker compose restart server
```

Wait about 20 seconds, then run the step 5 tests again. The firewall comes back on, Docker starts, and the app starts again by itself (`restart: unless-stopped` in docker-compose.yml). Office and Mac/phone get in, guest is blocked.

See what happened at power-on:

```bash
docker compose logs server --tail 5
```

## Redo steps 6–8 (Mac tab)

Takes the server back to the end of step 5: app running, firewall off, no rules. Docker, the app and its data stay.

```bash
./reset-to-step5.sh
```

## 9. Clean up (Mac tab)

Switch off the server but keep everything you did:

```bash
docker compose stop
```

Throw the whole server away and start again from step 0:

```bash
docker compose down -v
```

---

## What's different on the real server

- **sudo:** you'll log in as a named admin user and put `sudo` before commands.
- **systemd:** it starts ufw and Docker at boot. Here, [boot.sh](boot.sh) does that job.
- **Docker install:** Docker's official apt repository (docs.docker.com/engine/install/ubuntu) is usually preferred over Ubuntu's `docker.io` package, because it gets newer versions. Both work.
- **Getting the code:** `git clone` or `scp` instead of `./copy-app.sh`.
- **Office subnet and server IP:** find them with `hostname -I` and `ip -4 addr`. Give the server a fixed IP (a DHCP reservation in the router) so the address doesn't change.
- **SSH:** key-based login only (see SERVER-CHECKLIST.md). There's no SSH in this simulation.
