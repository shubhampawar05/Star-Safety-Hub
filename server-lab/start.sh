#!/bin/sh
# Builds and starts the lab, then prints the URLs to open it.
set -e
cd "$(dirname "$0")"

[ -f .env ] || { echo "No .env yet. Run: cp .env.example .env  (then set the passwords)"; exit 1; }

# This Mac's address on the office network (Wi-Fi is usually en0, Ethernet en1).
HOST_LAN_IP="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || true)"
export HOST_LAN_IP

docker compose up -d --build --wait

PORT="$(grep -E '^HTTP_PORT=' .env | cut -d= -f2)"; PORT="${PORT:-8080}"
BIND="$(grep -E '^BIND_ADDR=' .env | cut -d= -f2)"; BIND="${BIND:-127.0.0.1}"

echo ""
echo "Server Lab is up. Open it at:"
echo "  On this Mac:        http://localhost:${PORT}"
if [ "$BIND" = "0.0.0.0" ] && [ -n "$HOST_LAN_IP" ]; then
  echo "  From other devices: http://${HOST_LAN_IP}:${PORT}   (same Wi-Fi / VPN)"
elif [ "$BIND" != "0.0.0.0" ]; then
  echo "  Other devices: blocked (BIND_ADDR=${BIND}). Set BIND_ADDR=0.0.0.0 in .env to allow them."
fi
echo ""
echo "These URLs are also printed in:  docker compose logs web"
