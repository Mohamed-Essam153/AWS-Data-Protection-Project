#!/usr/bin/env bash
# Deploys (or updates) the whole lab with Terraform. Safe to re-run.
#
#   cp config.example.env config.env   # edit it first
#   ./scripts/deploy.sh                # plan, ask, apply
#   ./scripts/deploy.sh --plan-only    # just show what would change
set -euo pipefail
source "$(dirname "$0")/lib.sh"

require aws jq curl unzip python3
load_config
refuse_root
ensure_terraform

log "Account $(account_id | redact), region $AWS_REGION, suffix $SUFFIX"

# 1. State bucket (once). Its own small state stays in terraform/bootstrap.
if ! aws s3api head-bucket --bucket "$(state_bucket)" >/dev/null 2>&1; then
  log "Creating the Terraform state bucket $(state_bucket)"
  TF_DATA_DIR=/tmp/dp-lab-tf/bootstrap terraform -chdir="$TF_DIR/bootstrap" init -input=false >/dev/null
  TF_DATA_DIR=/tmp/dp-lab-tf/bootstrap terraform -chdir="$TF_DIR/bootstrap" apply -input=false -auto-approve
fi

# 2. Fake data (Terraform uploads it, so the files must exist before planning)
log "Generating fake data"
python3 -c "import faker" 2>/dev/null || pip3 install --user --quiet faker
(cd "$REPO_ROOT" && python3 tools/generate_fake_data.py)

# 3. Plan and apply
log "terraform init"
tf_init
log "terraform plan"
tf plan -input=false -out=/tmp/dp-lab-tf/main.tfplan

[[ "${1:-}" == "--plan-only" ]] && { log "Plan only - nothing changed."; exit 0; }

read -r -p "Apply this plan? Type yes: " answer
[[ "$answer" == "yes" ]] || die "Cancelled"
tf apply -input=false /tmp/dp-lab-tf/main.tfplan
rm -f /tmp/dp-lab-tf/main.tfplan

# 4. Outputs for the tests and helper scripts
write_outputs
load_outputs

log "Done. API: $API_URL"
log "Confirm the SNS subscription email if you haven't, then run ./tests/run-tests.sh"
if [[ $(tf output -json team_initial_passwords | jq length) -gt 0 ]]; then
  log "Teammates' one-time console passwords: ./scripts/team-passwords.sh (share each one privately)"
fi
