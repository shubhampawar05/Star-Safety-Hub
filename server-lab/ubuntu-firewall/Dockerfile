# A stand-in for the office Ubuntu server: real Ubuntu with ufw.
# It forwards port 80 to the server-lab app (web container), so the firewall sits in front of your app.
FROM ubuntu:24.04
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ufw iptables socat iproute2 \
 && rm -rf /var/lib/apt/lists/*
# A container may not change kernel settings, so ufw only manages firewall rules here.
RUN sed -i 's|^IPV6=yes|IPV6=no|' /etc/default/ufw && : > /etc/ufw/sysctl.conf
CMD ["socat", "TCP-LISTEN:80,fork,reuseaddr", "TCP:web:80"]
