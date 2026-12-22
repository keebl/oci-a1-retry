#!/bin/bash
# Run in Oracle Cloud Shell BEFORE upgrading to Pay As You Go:
#   bash <(curl -fsSL https://raw.githubusercontent.com/keebl/oci-a1-retry/claude/project-thread-045mcx/free-guard.sh)
# 1) A quota policy so nothing beyond the Always Free amounts can be created:
#    A1 at most 2 OCPU / 12 GB, no other compute cores or memory (the two
#    existing E2.1.Micro keep running; a NEW micro would need the quota raised),
#    block + boot volumes together at most 200 GB.
# 2) A monthly budget of 1 (account currency) with an e-mail at the first cent.
# Safe to run again: it skips what already exists.
set -euo pipefail
TEN=${OCI_TENANCY:?run this in Oracle Cloud Shell}
echo "== Current boot/block volumes (GB):"
oci bv boot-volume list -c "$TEN" --all --query 'data[?"lifecycle-state"!=`TERMINATED`].["display-name","size-in-gbs"]' --output table || true
oci bv volume list -c "$TEN" --all --query 'data[?"lifecycle-state"!=`TERMINATED`].["display-name","size-in-gbs"]' --output table || true

if oci limits quota list -c "$TEN" --all --query 'data[?name==`always-free-guard`].id' --raw-output | grep -q ocid; then
  echo "== Quota always-free-guard exists already"
else
  oci limits quota create -c "$TEN" --name always-free-guard \
    --description "Block everything beyond the Always Free amounts" \
    --statements '["zero compute-core quotas in tenancy","set compute-core quota standard-a1-core-count to 2 in tenancy","set compute-core quota standard-a1-core-regional-count to 2 in tenancy","zero compute-memory quotas in tenancy","set compute-memory quota standard-a1-memory-count to 12 in tenancy","set compute-memory quota standard-a1-memory-regional-count to 12 in tenancy","set block-storage quota total-storage-gb to 200 in tenancy"]' \
    --query 'data.statements' >/dev/null && echo "== Quota always-free-guard created"
fi

# (an empty query prints a text line, so only trust real OCIDs)
bid=$(oci budgets budget list -c "$TEN" --all --query 'data[?"display-name"==`free-guard`].id | [0]' --raw-output 2>/dev/null | grep '^ocid' || true)
if [[ -z $bid ]]; then
  bid=$(oci budgets budget create -c "$TEN" --amount 1 --reset-period MONTHLY \
    --target-type COMPARTMENT --targets "[\"$TEN\"]" --display-name free-guard \
    --query data.id --raw-output)
  echo "== Budget free-guard created"
else
  echo "== Budget free-guard exists"
fi
if oci budgets alert-rule list --budget-id "$bid" --all --query 'data[].id' --raw-output 2>/dev/null | grep -q ocid; then
  echo "== Alert rule exists:"
else
  read -rp "E-mail for the cost alert: " mail
  oci budgets alert-rule create --budget-id "$bid" --type ACTUAL --threshold 1 \
    --threshold-type PERCENTAGE --recipients "$mail" --display-name first-cent \
    --message "Oracle Cloud is charging money. Check Billing > Cost Analysis." >/dev/null
  echo "== Alert rule created:"
fi
oci budgets alert-rule list --budget-id "$bid" --all --query 'data[].[threshold,"threshold-type",recipients]' --output table
echo "== Done. Quota statements:"
qid=$(oci limits quota list -c "$TEN" --all --query 'data[?name==`always-free-guard`].id | [0]' --raw-output)
oci limits quota get --quota-id "$qid" --query 'data.statements' --output table
