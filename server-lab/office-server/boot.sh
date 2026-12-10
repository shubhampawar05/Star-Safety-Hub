#!/bin/sh
# What happens when the server is switched on.
# On a real Ubuntu server, systemd does this for you; this container has no systemd.
# A real machine starts with an empty /run. Clear leftovers so Docker doesn't think it's already running.
rm -rf /var/run/docker /var/run/docker.pid /var/run/docker.sock /var/run/containerd
if grep -q '^ENABLED=yes' /etc/ufw/ufw.conf; then
  ufw --force enable >/dev/null && echo "boot: firewall (ufw) is on"
fi
if command -v dockerd >/dev/null; then
  start-docker
fi
echo "boot: office-server is up"
exec sleep infinity
