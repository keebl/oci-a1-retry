#!/bin/bash
# Sets up the wide market collector (etm-collect -source hubs) on a fresh
# Ubuntu 24.04 server: Hetzner (amd64) or the Oracle A1 (arm64).
# Run ON THE MAC, from anywhere:
#   bash <(curl -fsSL https://raw.githubusercontent.com/keebl/oci-a1-retry/claude/project-thread-045mcx/collector-setup.sh) root@<ip>
# (Oracle: ubuntu@<ip>). Uses the SSH key and the collector files in
# ~/Claude/Projects/evetrademanager-server/. Safe to run again: it keeps data and token.
set -euo pipefail
T=${1:?usage: collector-setup.sh user@ip}
B=~/Claude/Projects/evetrademanager-server
K=$B/oracle_etm; C=$B/collect
O=(-i "$K" -o StrictHostKeyChecking=accept-new)
arch=$(ssh "${O[@]}" "$T" uname -m)
case $arch in
  x86_64) bin=$C/etm-collect ;;
  aarch64) bin=$C/etm-collect-arm64 ;;
  *) echo "unknown arch $arch"; exit 1 ;;
esac
[[ -f $bin && -f $C/books.json ]] || { echo "missing $bin or $C/books.json"; exit 1; }
echo "== $T ($arch): copying collector"
scp "${O[@]}" "$bin" "$T:/tmp/etm-collect"
scp "${O[@]}" "$C/books.json" "$T:/tmp/etm-books.json"
ssh "${O[@]}" "$T" 'sudo bash -s' <<'REMOTE'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
oracle=0; [[ -d /etc/iptables ]] && grep -q 'REJECT' /etc/iptables/rules.v4 2>/dev/null && oracle=1
hostnamectl set-hostname etm-hubs
apt-get update -q && apt-get install -yq unattended-upgrades curl
if [[ $oracle == 0 ]]; then   # Oracle images already firewall via iptables + security list
  apt-get install -yq ufw && ufw allow OpenSSH && ufw --force enable
fi
id etm >/dev/null 2>&1 || useradd --system --home /var/lib/etm-collect --shell /usr/sbin/nologin etm
install -d -o etm -g etm /var/lib/etm-collect /opt/etm /etc/etm
install -m 755 /tmp/etm-collect /opt/etm/etm-collect
[[ -f /var/lib/etm-collect/books.json ]] || install -m 644 -o etm -g etm /tmp/etm-books.json /var/lib/etm-collect/books.json
rm -f /tmp/etm-collect /tmp/etm-books.json
if [[ ! -f /etc/etm/collect.env ]]; then
  printf 'ETM_COLLECT_TOKEN=%s\nETM_NTFY_TOPIC=etm-4d163bab44cf3627-sim-hubs\n' "$(openssl rand -hex 24)" > /etc/etm/collect.env
  chown etm:etm /etc/etm/collect.env; chmod 600 /etc/etm/collect.env
fi
memlim=$(( $(awk '/MemTotal/{print $2}' /proc/meminfo) * 3 / 4 / 1024 ))MiB   # 75% of RAM
cat > /etc/systemd/system/etm-collect.service <<U
[Unit]
Description=evetrademanager order book collector, whole hubs, and simulation
After=network-online.target
Wants=network-online.target
[Service]
User=etm
Group=etm
WorkingDirectory=/var/lib/etm-collect
ExecStart=/opt/etm/etm-collect -db /var/lib/etm-collect/collect.db -books /var/lib/etm-collect/books.json -listen 127.0.0.1:8091 -source hubs -sim-books 0 -sim-hours 5,19 -retention 30
EnvironmentFile=/etc/etm/collect.env
Environment=GOMEMLIMIT=$memlim
Restart=on-failure
RestartSec=10
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/var/lib/etm-collect
PrivateTmp=true
[Install]
WantedBy=multi-user.target
U
systemctl daemon-reload
systemctl enable etm-collect
systemctl restart etm-collect
curl -fsSL https://raw.githubusercontent.com/keebl/oci-a1-retry/claude/project-thread-045mcx/install-heartbeat.sh | bash -s etm-4d163bab44cf3627-hb
sleep 3
echo "etm-collect: $(systemctl is-active etm-collect)"
REMOTE
