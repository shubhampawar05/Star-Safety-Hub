#!/bin/sh
# Runs once when the web container starts (Nginx runs every script in /docker-entrypoint.d/).
# Prints where you can open the app, so it shows up in `docker compose logs web` and Docker Desktop.
PORT="${HTTP_PORT:-8080}"
echo ""
echo "=================================================================="
echo " Server Lab is starting. Open it at:"
echo ""
echo "   On this machine:   http://localhost:${PORT}"
if [ "${BIND_ADDR}" = "0.0.0.0" ]; then
  if [ -n "${HOST_LAN_IP}" ]; then
    echo "   From other devices: http://${HOST_LAN_IP}:${PORT}   (same Wi-Fi / VPN)"
  else
    echo "   From other devices: http://<this machine's IP>:${PORT}   (same Wi-Fi / VPN)"
    echo "                       find the IP with:  ipconfig getifaddr en0  (Mac)"
    echo "                                          hostname -I             (Ubuntu)"
    echo "                       or start with ./start.sh to print it here"
  fi
else
  echo "   Other devices: blocked (BIND_ADDR=${BIND_ADDR:-127.0.0.1})."
  echo "   Set BIND_ADDR=0.0.0.0 in .env to open it to the office network."
fi
echo ""
echo "   Health check:      http://localhost:${PORT}/api/health"
echo "=================================================================="
echo ""
