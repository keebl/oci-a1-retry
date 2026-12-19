#!/bin/bash
# Usage: curl -fsSL <raw>/install-heartbeat.sh | sudo bash -s <topic>
set -euo pipefail
T=${1:?topic}
R=https://raw.githubusercontent.com/keebl/oci-a1-retry/claude/project-thread-045mcx
curl -fsSL $R/heartbeat.sh -o /usr/local/bin/etm-heartbeat.sh; chmod 755 /usr/local/bin/etm-heartbeat.sh
echo "HB_TOPIC=$T" > /etc/etm-heartbeat.env
cat > /etc/systemd/system/etm-heartbeat.service <<U
[Unit]
Description=Hourly heartbeat to ntfy
[Service]
Type=oneshot
ExecStart=/usr/local/bin/etm-heartbeat.sh
U
cat > /etc/systemd/system/etm-heartbeat.timer <<U
[Unit]
Description=Hourly heartbeat
[Timer]
OnBootSec=2min
OnUnitActiveSec=1h
[Install]
WantedBy=timers.target
U
systemctl daemon-reload; systemctl enable --now etm-heartbeat.timer
/usr/local/bin/etm-heartbeat.sh && echo "heartbeat ok on $(hostname)"
