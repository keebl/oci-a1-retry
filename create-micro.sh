#!/bin/bash
# Run once on the helper (as root): launches the second Always Free
# E2.1.Micro "etm-collector" in the same subnet, prints and pushes its IP.
set -uo pipefail
export OCI_CLI_AUTH=instance_principal SUPPRESS_LABEL_WARNING=True
OCI=/opt/oci/bin/oci
NAME=etm-collector
SHAPE=VM.Standard.E2.1.Micro
SSH_PUBKEY='ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAPRIwgJhj787Xl7Z5NUnLVQP6yBorVnX661bEw9Bmzd evetrademanager-oracle'
[[ -f /etc/a1-retry.env ]] && . /etc/a1-retry.env
notify() { [[ -n "${NTFY_TOPIC:-}" ]] && curl -fsS -m 10 -H "Title: Oracle collector" -d "$*" "https://ntfy.sh/$NTFY_TOPIC" >/dev/null || true; }

MD=http://169.254.169.254/opc/v2; H="Authorization: Bearer Oracle"
COMP=$(curl -fs -H "$H" $MD/instance/compartmentId)
AD=$(curl -fs -H "$H" $MD/instance/availabilityDomain)
VNIC=$(curl -fs -H "$H" $MD/vnics/ | python3 -c 'import sys,json;print(json.load(sys.stdin)[0]["vnicId"])')
SUBNET=$($OCI network vnic get --vnic-id "$VNIC" --query 'data."subnet-id"' --raw-output)

ID=$($OCI compute instance list -c "$COMP" --display-name "$NAME" --all --raw-output \
  --query "data[?\"lifecycle-state\"!='TERMINATED'] | [0].id")
if [[ -z "$ID" || "$ID" == null ]]; then
  IMG=$($OCI compute image list -c "$COMP" --operating-system "Canonical Ubuntu" \
    --operating-system-version 24.04 --shape $SHAPE --sort-by TIMECREATED \
    --sort-order DESC --all --raw-output \
    --query "data[?!contains(\"display-name\", 'Minimal')] | [0].id")
  printf '%s\n' "$SSH_PUBKEY" > /tmp/collector.pub
  ID=$($OCI compute instance launch -c "$COMP" --availability-domain "$AD" \
    --display-name "$NAME" --shape $SHAPE --image-id "$IMG" \
    --subnet-id "$SUBNET" --assign-public-ip true \
    --ssh-authorized-keys-file /tmp/collector.pub \
    --wait-for-state RUNNING --query 'data.id' --raw-output) || { echo "launch failed"; exit 1; }
fi
IP=$($OCI compute instance list-vnics --instance-id "$ID" --raw-output --query 'data[0]."public-ip"')
echo "etm-collector: $ID  IP: $IP"
notify "collector running, IP $IP"
