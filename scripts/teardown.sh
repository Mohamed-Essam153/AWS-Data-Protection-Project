#!/usr/bin/env bash
# Removes everything the lab created with terraform destroy. Run it after the demo,
# once evidence is committed. KMS keys are scheduled for deletion (7-day wait).
set -euo pipefail
source "$(dirname "$0")/lib.sh"
require aws jq
load_config
refuse_root
ensure_terraform

read -r -p "This destroys the whole dp-lab deployment in $AWS_REGION. Type the suffix ($SUFFIX) to continue: " answer
[[ "$answer" == "$SUFFIX" ]] || die "Cancelled"

(cd "$REPO_ROOT" && python3 tools/generate_fake_data.py >/dev/null 2>&1) || true  # files must exist to plan
tf_init

# Keep account-level S3 Block Public Access on after the lab: forget it instead of destroying it.
tf state rm aws_s3_account_public_access_block.account >/dev/null 2>&1 || true

tf destroy -input=false -auto-approve

if [[ "${1:-}" == "--with-state" ]]; then
  log "Deleting the state bucket too"
  TF_DATA_DIR=/tmp/dp-lab-tf/bootstrap terraform -chdir="$TF_DIR/bootstrap" init -input=false >/dev/null
  TF_DATA_DIR=/tmp/dp-lab-tf/bootstrap terraform -chdir="$TF_DIR/bootstrap" destroy -input=false -auto-approve
fi

rm -f "$OUTPUTS_FILE"
log "Left behind on purpose: account-level S3 Block Public Access (keep it on)"
[[ "${1:-}" == "--with-state" ]] || log "State bucket $(state_bucket) kept. Run with --with-state to remove it too."
log "Check nothing is left: aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=DataProtection"
