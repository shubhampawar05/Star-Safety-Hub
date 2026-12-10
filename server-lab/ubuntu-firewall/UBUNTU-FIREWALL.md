# Ubuntu firewall lab (ufw)

Watch a real Ubuntu firewall block and allow access to the server-lab app.

```
office network 10.10.0.0/24            guest network 10.20.0.0/24
office-laptop 10.10.0.20 ──┐        ┌── guest-phone 10.20.0.20
                           ▼        ▼
                ubuntu-server (Ubuntu 24.04 + ufw)
                           │
                           ▼
                server-lab app: web ─► api ─► db
```

- **ubuntu-server**: plays the office server. Real Ubuntu 24.04 with ufw. It passes requests on to your app.
- **office-laptop**: a device on the office network. It should be allowed.
- **guest-phone**: a device on another network, like guest Wi-Fi. It should be blocked.

Run every command from this folder (`server-lab/ubuntu-firewall`).

## Start

The server-lab app must be running first:

```bash
../start.sh
```

```bash
docker compose up -d --build
```

## The two test commands

Ask for the app's health check from the office laptop:

```bash
docker compose exec office-laptop wget -qO- -T 3 http://10.10.0.10/api/health
```

Ask for it from the guest phone:

```bash
docker compose exec guest-phone wget -qO- -T 3 http://10.20.0.10/api/health
```

- `{"status":"ok",...}` means **you got in**.
- `wget: download timed out` means **the firewall blocked you**.

## Step 1: The default (firewall off)

A fresh Ubuntu server has ufw installed but switched off.

```bash
docker compose exec ubuntu-server ufw status
```

You'll see `Status: inactive`. Run both test commands: **both get in.** Anyone who can reach the server can use it.

## Step 2: Block everything coming in

```bash
docker compose exec ubuntu-server ufw default deny incoming
```

```bash
docker compose exec ubuntu-server ufw --force enable
```

Run both test commands: **both time out.** Nobody can get in now.

(On the real server, run `sudo ufw allow from <office subnet> to any port 22 proto tcp` **before** `ufw enable`, or you lock yourself out of SSH.)

## Step 3: Allow only the office network

```bash
docker compose exec ubuntu-server ufw allow from 10.10.0.0/24 to any port 80 proto tcp
```

Run both test commands:

- office-laptop: **gets in**
- guest-phone: **still blocked**

This is the rule from SERVER-CHECKLIST.md: "allow 80/443 from the office subnet only".

See the rules:

```bash
docker compose exec ubuntu-server ufw status numbered
```

## Step 4 (try yourself): Allow one device only

Remove rule 1, then allow only the guest phone's address:

```bash
docker compose exec ubuntu-server ufw delete 1
```

```bash
docker compose exec ubuntu-server ufw allow from 10.20.0.20 to any port 80 proto tcp
```

Now the guest phone gets in and the office laptop is blocked.

## Reset and stop

Switch the firewall off and remove all rules:

```bash
docker compose exec ubuntu-server ufw --force reset
```

Stop the lab containers (your app keeps running):

```bash
docker compose down
```

## What is different on the real server

- Here, sudo isn't needed because you're root in the container. On the server, put `sudo` before every `ufw` command.
- The office subnet won't be `10.10.0.0/24`. Find it on the server with `ip -4 addr`.
- Docker can get past ufw for ports it publishes. On the real server, bind the app to the server's office IP (`BIND_ADDR` in `.env`), not `0.0.0.0`.
- This lab tests from containers, not from your phone, because Docker Desktop on a Mac hides the phone's real IP. ufw would only see Docker's address, so office and guest rules couldn't tell them apart.
