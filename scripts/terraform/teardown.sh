#!/usr/bin/env bash
# Destroys the ALTERNATIVE Terraform deployment. KMS keys are scheduled for deletion
# (7-day wait). Account-level S3 Block Public Access is left on.
#   ./scripts/terraform/teardown.sh [--with-state]
set -euo pipefail
source "$(dirname "$0")/lib.sh"
require aws jq
load_tf_config
refuse_root
ensure_terraform

read -r -p "This destroys the Terraform deployment in $AWS_REGION. Type the suffix ($SUFFIX) to continue: " answer
[[ "$answer" == "$SUFFIX" ]] || die "Cancelled"

(cd "$REPO_ROOT" && python3 tools/generate_fake_data.py >/dev/null 2>&1) || true  # files must exist to plan
tf_init
tf state rm aws_s3_account_public_access_block.account >/dev/null 2>&1 || true
tf destroy -input=false -auto-approve

if [[ "${1:-}" == "--with-state" ]]; then
  tf_bootstrap init -input=false >/dev/null
  tf_bootstrap destroy -input=false -auto-approve -var "suffix=$SUFFIX" -var "owner=$OWNER" -var "aws_region=$AWS_REGION"
fi
rm -f "$OUTPUTS_FILE" "$TEST_USER_FILE"
log "Done. Check: aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=DataProtection"
