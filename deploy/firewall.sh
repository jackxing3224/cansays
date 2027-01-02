#!/usr/bin/env bash
# Restrict public MySQL (tcp/3306) on the Docker host to a trusted admin CIDR.
# Usage: bash /opt/cansays/deploy/firewall.sh [admin_cidr] [docker_subnet]
# The Alibaba Cloud lightweight-server firewall must also allow tcp/3306
# (source 36.36.216.0/24 recommended) for external clients to reach this host.
set -euo pipefail

ADMIN_CIDR="${1:-36.36.216.0/24}"
DOCKER_CIDR="${2:-10.255.1.0/24}"

apply_chain() {
  local chain="$1"
  for spec in \
    "-p tcp --dport 3306 -s $DOCKER_CIDR -j ACCEPT" \
    "-p tcp --dport 3306 -s 127.0.0.0/8 -j ACCEPT" \
    "-p tcp --dport 3306 -s $ADMIN_CIDR -j ACCEPT" \
    "-p tcp --dport 3306 -j DROP"; do
    # shellcheck disable=SC2086
    while iptables -D "$chain" $spec 2>/dev/null; do :; done
  done
  # Insert DROP first, then the ACCEPT rules above it.
  iptables -I "$chain" 1 -p tcp --dport 3306 -j DROP
  iptables -I "$chain" 1 -p tcp --dport 3306 -s "$ADMIN_CIDR" -j ACCEPT
  if [ "$chain" = "INPUT" ]; then
    iptables -I "$chain" 1 -p tcp --dport 3306 -s 127.0.0.0/8 -j ACCEPT
  fi
  iptables -I "$chain" 1 -p tcp --dport 3306 -s "$DOCKER_CIDR" -j ACCEPT
}

apply_chain INPUT
apply_chain DOCKER-USER

echo "MySQL tcp/3306 allowed from: $ADMIN_CIDR (plus $DOCKER_CIDR and loopback)"
iptables -L INPUT -n | grep 3306 || true
iptables -L DOCKER-USER -n | grep 3306 || true
