# A FRESH Ubuntu 24.04 server, like the office machine on day one.
# Docker is NOT installed here on purpose: you install it yourself (see OFFICE-SERVER.md).
FROM ubuntu:24.04
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      ca-certificates curl openssl ufw iptables iproute2 nano less \
 && rm -rf /var/lib/apt/lists/*
# A container may not change kernel settings, so ufw only manages firewall rules here.
RUN sed -i 's|^IPV6=yes|IPV6=no|' /etc/default/ufw && : > /etc/ufw/sysctl.conf
# The ufw + Docker fix, ready to add in step 7 of OFFICE-SERVER.md.
COPY ufw-docker-after.rules /root/ufw-docker-after.rules
COPY --chmod=755 start-docker /usr/local/bin/start-docker
COPY --chmod=755 boot.sh /usr/local/bin/boot.sh
WORKDIR /root
# Runs at "power on": turns ufw back on and starts Docker if it's installed, then stays up.
# Log in with: docker compose exec server bash
CMD ["boot.sh"]
