#!/bin/sh
# Takes the office server back to the end of step 5: app running, firewall off, no rules.
# Docker, the app and its database stay. Use it to redo steps 6-8 (e.g. before recording).
set -e
cd "$(dirname "$0")"
echo "Removing all firewall rules and the ufw + Docker fix..."
docker exec office-server sh -c 'ufw --force reset >/dev/null && rm -f /etc/ufw/*.rules.20*'
echo "Restarting the server to clear old rules from memory..."
docker compose restart server >/dev/null 2>&1
for i in $(seq 1 60); do
  docker exec office-server curl -s -m 2 http://localhost:8080/api/health 2>/dev/null | grep -q '"status":"ok"' && break
  sleep 2
done
echo ""
docker exec office-server ufw status
./test.sh
echo ""
echo "Ready. If all three say got in, start again at step 6."
