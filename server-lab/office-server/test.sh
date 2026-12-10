#!/bin/sh
# Tries to open the app from three places and says who got in.
cd "$(dirname "$0")"
r(){ case "$1" in *'"status":"ok"'*) echo "✅ got in";; *) echo "❌ blocked";; esac; }
echo "Mac / phone   (http://$(ipconfig getifaddr en0):8090): $(r "$(curl -s -m 4 http://$(ipconfig getifaddr en0):8090/api/health)")"
echo "office-laptop (10.10.0.20 → 10.10.0.10): $(r "$(docker compose exec -T office-laptop wget -qO- -T 3 http://10.10.0.10:8080/api/health 2>&1)")"
echo "guest-phone   (10.20.0.20 → 10.20.0.10): $(r "$(docker compose exec -T guest-phone wget -qO- -T 3 http://10.20.0.10:8080/api/health 2>&1)")"
