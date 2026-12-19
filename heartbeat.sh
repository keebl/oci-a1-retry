#!/bin/bash
# Hourly heartbeat to ntfy (topic in /etc/etm-heartbeat.env). Silent priority.
set -uo pipefail
. /etc/etm-heartbeat.env
h=$(hostname)
mem=$(free -m | awk '/Mem:/{printf "%d/%dMB",$3,$2}')
swap=$(free -m | awk '/Swap:/{printf "%dMB",$3}')
disk=$(df -h / | awk 'NR==2{print $5}')
load=$(cut -d' ' -f1 /proc/loadavg)
msg="host=$h mem=$mem swap=$swap disk=$disk load=$load"
for u in a1-retry.timer etm etm-collect caddy; do
  systemctl list-unit-files "$u*" --no-legend 2>/dev/null | grep -q . || continue
  st=$(systemctl is-active "$u"); msg="$msg $u=$st"
  [[ $u == etm-collect ]] && msg="$msg collect_errors_1h=$(journalctl -u etm-collect --since -1h --no-pager -q 2>/dev/null | grep -c 'requests failed')"
done
[[ -f /var/log/a1-retry.log ]] && msg="$msg retry_last=\"$(tail -1 /var/log/a1-retry.log)\""
db=/var/lib/etm-collect/collect.db
if [[ -f $db ]]; then  # WAL mode: newest of db and -wal
  m=$(stat -c %Y $db ${db}-wal 2>/dev/null | sort -n | tail -1)
  msg="$msg db_mb=$(( $(stat -c %s $db)/1048576 )) db_age_min=$(( ($(date +%s)-m)/60 ))"
fi
curl -fsS -m 10 -H "Title: heartbeat $h" -H "Priority: 1" -d "$msg" "https://ntfy.sh/$HB_TOPIC" >/dev/null
