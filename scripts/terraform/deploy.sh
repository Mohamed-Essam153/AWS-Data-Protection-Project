#!/usr/bin/env bash
# ALTERNATIVE deployment with Terraform. The deployed and tested version of this
# project is CloudFormation (scripts/deploy.sh). Don't run both in the same account
# with the same SUFFIX: they create resources with the same names.
#
#   ./scripts/terraform/deploy.sh              # plan, ask, apply
#   ./scripts/terraform/deploy.sh --plan-only  # just show what would change
set -euo pipefail
source "$(dirname "$0")/lib.sh"

require aws jq curl unzip python3
load_tf_config
refuse_root
ensure_terraform

log "Account $(account_id | redact), region $AWS_REGION, suffix $SUFFIX"

if aws cloudformation describe-stacks --stack-name dp-lab-foundation >/dev/null 2>&1; then
  die "The CloudFormation deployment is in this account. Tear it down first (scripts/teardown.sh)."
fi

# 1. State bucket (once). Its own small state stays local in terraform/bootstrap.
if ! aws s3api head-bucket --bucket "$(state_bucket)" >/dev/null 2>&1; then
  log "Creating the Terraform state bucket $(state_bucket)"
  tf_bootstrap init -input=false >/dev/null
  tf_bootstrap apply -input=false -auto-approve -var "suffix=$SUFFIX" -var "owner=$OWNER" -var "aws_region=$AWS_REGION"
fi

# 2. Fake data (Terraform uploads it, so the files must exist before planning)
log "Generating fake data"
python3 -c "import faker" 2>/dev/null || { pip3 install --user --quiet faker 2>/dev/null || pip3 install --quiet faker; }
(cd "$REPO_ROOT" && python3 tools/generate_fake_data.py)

# 3. Plan and apply
tf_init
tf plan -input=false -out=/tmp/dp-lab-tf/main.tfplan
[[ "${1:-}" == "--plan-only" ]] && { log "Plan only - nothing changed."; exit 0; }

read -r -p "Apply this plan? Type yes: " answer
[[ "$answer" == "yes" ]] || die "Cancelled"
tf apply -input=false /tmp/dp-lab-tf/main.tfplan
rm -f /tmp/dp-lab-tf/main.tfplan

write_tf_outputs
load_outputs
log "Done. API: $API_URL"
log "Confirm the SNS subscription email, then run ./tests/run-tests.sh"
