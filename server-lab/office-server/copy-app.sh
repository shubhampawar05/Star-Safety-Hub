#!/bin/sh
# Copies the server-lab code onto the office server into /opt/server-lab.
# On the real server you'd use git clone or scp instead. Secrets (.env) are never copied.
set -e
cd "$(dirname "$0")/.."
COPYFILE_DISABLE=1 tar --no-xattrs --exclude=node_modules --exclude=dist --exclude=.env \
  -czf - api web docker-compose.yml .env.example \
  | docker exec -i office-server sh -c 'mkdir -p /opt/server-lab && tar -xzf - -C /opt/server-lab'
echo "Copied to office-server:/opt/server-lab"
docker exec office-server ls -A /opt/server-lab
