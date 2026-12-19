#!/bin/bash
# Runs on the free E2.1.Micro helper. Tries to launch the Always Free A1
# server; stops itself once it exists or after 14 days.
set -uo pipefail
export OCI_CLI_AUTH=instance_principal SUPPRESS_LABEL_WARNING=True
OCI=/opt/oci/bin/oci
NAME=evetrademanager
SSH_PUBKEY='ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAPRIwgJhj787Xl7Z5NUnLVQP6yBorVnX661bEw9Bmzd evetrademanager-oracle'
STATE=/var/lib/a1-retry; mkdir -p "$STATE"
log() { echo "$(date -u +%FT%TZ) $*"; }
[[ -f /etc/a1-retry.env ]] && . /etc/a1-retry.env
# ntfy.sh no longer sends anonymous email, so push only (app + Claude's hourly poll).
notify() { [[ -n "${NTFY_TOPIC:-}" ]] && curl -fsS -m 10 -H "Title: Oracle A1" -d "$*" "https://ntfy.sh/$NTFY_TOPIC" >/dev/null || true; }
stop() { log "stopping: $*"; notify "$*"; systemctl disable --now a1-retry.timer; exit 0; }

[[ -f $STATE/start ]] || date +%s > "$STATE/start"
(( $(date +%s) - $(cat "$STATE/start") > 14*86400 )) && stop "gave up after 14 days"

MD=http://169.254.169.254/opc/v2; H="Authorization: Bearer Oracle"
COMP=$(curl -fs -H "$H" $MD/instance/compartmentId)
AD=$(curl -fs -H "$H" $MD/instance/availabilityDomain)
VNIC=$(curl -fs -H "$H" $MD/vnics/ | python3 -c 'import sys,json;print(json.load(sys.stdin)[0]["vnicId"])')
SUBNET=$($OCI network vnic get --vnic-id "$VNIC" --query 'data."subnet-id"' --raw-output) || { log "auth/vnic lookup failed"; exit 0; }

ex=$($OCI compute instance list -c "$COMP" --display-name "$NAME" --all --raw-output \
  --query "data[?\"lifecycle-state\"!='TERMINATED'] | [0].id")
[[ -n "$ex" && "$ex" != null ]] && stop "A1 exists: $ex"

IMG=$($OCI compute image list -c "$COMP" --operating-system "Canonical Ubuntu" \
  --operating-system-version 24.04 --shape VM.Standard.A1.Flex --sort-by TIMECREATED \
  --sort-order DESC --all --raw-output \
  --query "data[?!contains(\"display-name\", 'Minimal')] | [0].id")
printf '%s\n' "$SSH_PUBKEY" > "$STATE/key.pub"

for s in 2:12 1:6; do
  o=${s%%:*}; m=${s##*:}
  out=$($OCI compute instance launch -c "$COMP" --availability-domain "$AD" \
    --display-name "$NAME" --shape VM.Standard.A1.Flex \
    --shape-config "{\"ocpus\":$o,\"memoryInGBs\":$m}" --image-id "$IMG" \
    --subnet-id "$SUBNET" --assign-public-ip true \
    --ssh-authorized-keys-file "$STATE/key.pub" --query 'data.id' --raw-output 2>&1) \
    && stop "launched $o OCPU/$m GB: $out"
  grep -qiE "capacity|TooManyRequests" <<<"$out" && { log "no capacity for $o/$m"; continue; }
  log "unexpected error: $out"; exit 0
done
