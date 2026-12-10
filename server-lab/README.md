# Server Lab

A small app with the same shape as the planned office server, for learning networking and deployment on a Mac.

```
browser ─► web: Nginx + React (only published port) ─► api: Node/Express ─► db: PostgreSQL
                    frontend network                     both networks      backend network (internal)
```

- **[LAB.md](LAB.md)**: the step-by-step lab. Start here.
- **[FINDINGS.md](FINDINGS.md)**: fill in what you discover about the office network.
- **[SERVER-CHECKLIST.md](SERVER-CHECKLIST.md)**: hardware and vendor checklist.
- **[office-server/OFFICE-SERVER.md](office-server/OFFICE-SERVER.md)**: practise the whole office server setup: fresh Ubuntu → install Docker → deploy → firewall → test from the network.
- **[ubuntu-firewall/UBUNTU-FIREWALL.md](ubuntu-firewall/UBUNTU-FIREWALL.md)**: watch Ubuntu's firewall (ufw) block and allow access to this app.

Quick start:

```bash
cp .env.example .env   # then put real passwords in .env
./start.sh             # builds, starts, and prints the URLs to open
```

## Where do I open it?

Only the `web` container (Nginx) has a published port, so every URL goes through it. The port is `HTTP_PORT` in `.env` (default `8080`).

| From | URL | Works when |
|---|---|---|
| This Mac | `http://localhost:8080` | always |
| Another device on the same Wi-Fi / VPN | `http://<this Mac's IP>:8080` | `BIND_ADDR=0.0.0.0` in `.env` |
| API health check | `http://localhost:8080/api/health` | always |

The API (port 3000) and PostgreSQL (5432) are **not** reachable from outside Docker on purpose. Reach the API through Nginx at `/api/...`.

How to see the exact URLs:

- `./start.sh` prints them when it finishes.
- The `web` container prints them every time it starts. In Docker Desktop open the `web` container's **Logs** tab, or run:

  ```bash
  docker compose logs web
  ```

- This Mac's IP on the office network (Wi-Fi):

  ```bash
  ipconfig getifaddr en0
  ```

  If you started with plain `docker compose up` instead of `./start.sh`, the web log can't know this IP and shows `<this Mac's IP>`; use this command to fill it in. The IP can change when the router hands out a new one.
