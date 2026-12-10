# Office server: procurement and handover checklist

For the vendor conversation. Written for the **LAN-only** decision (8 Dec 2026). Items marked *(only if remote access is approved)* stay off unless the client says yes.

Hardware sizes below are a sensible starting point for a small office app (a few dozen users, web app + PostgreSQL in Docker). Confirm against the real app's load before buying.

## 1. Hardware

- [ ] Small tower server or business mini PC (not a consumer laptop)
- [ ] CPU: 4–8 cores, current generation
- [ ] RAM: 16 GB minimum, 32 GB preferred
- [ ] Storage: **2 × SSD in RAID 1 (mirror)**, 500 GB–1 TB each, so one failed disk doesn't stop the business
- [ ] Wired **Gigabit Ethernet** (server must not depend on Wi-Fi)
- [ ] **UPS** (battery backup), with USB cable so the server can shut down cleanly in a long power cut
- [ ] Separate backup disk or small NAS (for nightly backups)
- [ ] Warranty: next-business-day on-site if possible
- [ ] Physical place: ventilated, not on the floor, door that locks

## 2. Vendor installs

- [ ] **Ubuntu Server 24.04 LTS**, latest updates
- [ ] Hostname agreed (e.g. `starsafety-server`)
- [ ] **Fixed LAN IP**: DHCP reservation on the router *or* static IP outside the DHCP range. Write down: IP ______, gateway 192.168.1.1, DNS ______
- [ ] Optional local name (e.g. `hub.office`) in the router's DNS, if the router supports it
- [ ] Unattended security updates enabled (`unattended-upgrades`)
- [ ] Time sync on (NTP)
- [ ] Firewall (`ufw`) on: allow **80/443 from the office subnet only** and **SSH (22) from the office subnet only**. Nothing else.
- [ ] SSH: **key-based login only**, password login and root login disabled. Developer sends their **public** key (`~/.ssh/id_ed25519.pub`), never a private key.
- [ ] A named admin user for the developer with `sudo`
- [ ] Docker Engine + Docker Compose plugin installed
- [ ] UPS software installed and tested (pull the plug once)
- [ ] RAID health monitoring with an email or dashboard alert

## 3. Router / network (vendor + owner's authorization)

- [ ] Server plugged in by cable to the router or switch
- [ ] **Check how many Wi-Fi networks the client's office has**, and that every staff device's network can reach the server. (Our own office has two Wi-Fi networks that can't reach each other; found 9 Dec 2026.) If staff are split, the vendor either moves them to the server's network or connects the networks safely. Guests stay on an isolated guest network.
- [ ] **No port forwarding** to the server (LAN-only)
- [ ] Router admin password changed from default, stored by the owner
- [ ] Guest Wi-Fi (if any) separate from the office network
- [ ] *(only if remote access is approved)* VPN option agreed (Tailscale or WireGuard), who manages it, who gets access

## 4. Developer does (you)

- [ ] Deploy with `docker compose` like in the lab: only Nginx publishes ports; DB and API stay internal
- [ ] `.env` on the server only, readable only by the admin user (`chmod 600 .env`)
- [ ] HTTPS on the LAN: internal certificate (e.g. a small private CA like `mkcert`/`step-ca`, installed on office devices), or accept HTTP on the LAN only after the client understands the trade-off
- [ ] Nightly `pg_dump` to the backup disk, keep 14 daily + 8 weekly
- [ ] **Restore test** on day one, then monthly
- [ ] *(only if the client approves)* off-site copy of backups (encrypted)
- [ ] Log rotation for Docker (`max-size` in daemon config)
- [ ] Simple uptime check (a script or dashboard) and disk-space alert
- [ ] Written runbook: how to restart, update, restore, and who to call

## 5. Handover documents to collect from the vendor

- [ ] Server IP, hostname, admin username
- [ ] Where the RAID/UPS alerts go
- [ ] Warranty and support contact
- [ ] Router model, who holds its password
- [ ] ISP name, account number, support number
