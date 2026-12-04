#!/usr/bin/env bash
# Terraform helpers for the ALTERNATIVE Terraform deployment. Sourced, not run.
# Builds on the shared helpers in scripts/lib.sh (config, outputs, logging).

# shellcheck source=../lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

TF_DIR="$REPO_ROOT/terraform"
TERRAFORM_VERSION="${TERRAFORM_VERSION:-1.10.5}"

# CloudShell's home folder is only 1 GB and the AWS provider alone is several hundred
# MB, so provider downloads live in /tmp (re-downloaded in a new session, that's fine).
export TF_PLUGIN_CACHE_DIR="${TF_PLUGIN_CACHE_DIR:-/tmp/dp-lab-tf/plugin-cache}"
export TF_IN_AUTOMATION=1
export PATH="$HOME/.local/bin:$PATH"

# config.env -> Terraform input variables (TF_VAR_*)
load_tf_config() {
  load_config
  [[ "${ALERT_EMAIL:-you@example.com}" != "you@example.com" ]] || die "Set ALERT_EMAIL in config.env"
  mkdir -p "$TF_PLUGIN_CACHE_DIR"
  export TF_VAR_aws_region="$AWS_REGION"
  export TF_VAR_suffix="$SUFFIX"
  export TF_VAR_alert_email="$ALERT_EMAIL"
  export TF_VAR_owner="$OWNER"
  export TF_VAR_monthly_budget_usd="${MONTHLY_BUDGET_USD:-10}"
  export TF_VAR_manage_team_users="${MANAGE_TEAM_USERS:-true}"
  TF_VAR_team_users=$(printf '%s' "${TEAM_USERS:-}" | jq -Rc 'split(",") | map(gsub("^\\s+|\\s+$";"")) | map(select(length>0))')
  export TF_VAR_team_users
  export TF_VAR_key_admin_arn="${KEY_ADMIN_ROLE_ARN:-}"
  export TF_VAR_key_user_arn="${KEY_USER_ROLE_ARN:-}"
  export TF_VAR_create_access_analyzer="${CREATE_ACCESS_ANALYZER:-true}"
  export TF_VAR_notes_export_remediated="${NOTES_EXPORT_REMEDIATED:-false}"
  export TF_VAR_enable_rds="${ENABLE_RDS:-false}"
  export TF_VAR_rds_engine_version="${RDS_ENGINE_VERSION:-17.9}"
  export TF_VAR_enable_waf="${ENABLE_WAF:-false}"
  export TF_VAR_enable_macie="${ENABLE_MACIE:-false}"
  export TF_VAR_enable_guardduty="${ENABLE_GUARDDUTY:-false}"
  export TF_VAR_data_dir="$REPO_ROOT/data"
}

refuse_root() {
  [[ $(aws sts get-caller-identity --query Arn --output text) != *:root ]] \
    || die "Don't run this as the root user. Sign in with your own IAM user."
}

# Installs the pinned Terraform version into ~/.local/bin (checksum verified).
ensure_terraform() {
  if command -v terraform >/dev/null 2>&1 && \
     [[ $(terraform version -json | jq -r .terraform_version) == "$TERRAFORM_VERSION" ]]; then
    return 0
  fi
  log "Installing Terraform $TERRAFORM_VERSION"
  local tmp base="https://releases.hashicorp.com/terraform/$TERRAFORM_VERSION"
  local zip="terraform_${TERRAFORM_VERSION}_linux_amd64.zip"
  tmp=$(mktemp -d)
  curl -fsSL -o "$tmp/$zip" "$base/$zip"
  curl -fsSL -o "$tmp/SHA256SUMS" "$base/terraform_${TERRAFORM_VERSION}_SHA256SUMS"
  (cd "$tmp" && grep " $zip\$" SHA256SUMS | sha256sum -c -) || die "Terraform checksum mismatch"
  mkdir -p "$HOME/.local/bin"
  unzip -o -q "$tmp/$zip" terraform -d "$HOME/.local/bin"
  rm -rf "$tmp"
}

state_bucket() { echo "dp-lab-tfstate-$SUFFIX"; }

# terraform in the main configuration, with the .terraform folder kept in /tmp
tf() { TF_DATA_DIR="/tmp/dp-lab-tf/main" terraform -chdir="$TF_DIR" "$@"; }
tf_bootstrap() { TF_DATA_DIR="/tmp/dp-lab-tf/bootstrap" terraform -chdir="$TF_DIR/bootstrap" "$@"; }

tf_init() {
  tf init -input=false \
    -backend-config="bucket=$(state_bucket)" \
    -backend-config="region=$AWS_REGION" >/dev/null
}

# Writes the same ~/.dp-lab/outputs.env and test-user.json the CloudFormation
# deployment writes, so tests/run-tests.sh and the helper scripts work unchanged.
write_tf_outputs() {
  local j
  j=$(tf output -json)
  {
    echo "DATA_BUCKET=$(jq -r .data_bucket.value <<<"$j")"
    echo "LOGS_BUCKET=$(jq -r .logs_bucket.value <<<"$j")"
    echo "ACCESS_POINT_ARN=$(jq -r .access_point_arn.value <<<"$j")"
    echo "ANALYTICS_ROLE_ARN=$(jq -r .analytics_role_arn.value <<<"$j")"
    echo "ARTIFACTS_BUCKET=$(jq -r .artifacts_bucket.value <<<"$j")"
    echo "TRAIL_BUCKET=$(jq -r .trail_bucket.value <<<"$j")"
    echo "TABLE_NAME=$(jq -r .table_name.value <<<"$j")"
    echo "API_URL=$(jq -r .api_url.value <<<"$j")"
    echo "API_ID=$(jq -r .api_id.value <<<"$j")"
    echo "USER_POOL_ID=$(jq -r .user_pool_id.value <<<"$j")"
    echo "USER_POOL_CLIENT_ID=$(jq -r .user_pool_client_id.value <<<"$j")"
    echo "SECRET_ARN=$(jq -r .secret_arn.value <<<"$j")"
    echo "MACIE_IDENTIFIER_ID=$(jq -r .macie_employee_id_identifier.value <<<"$j")"
    echo "GUARDDUTY_DETECTOR_ID=$(jq -r .guardduty_detector_id.value <<<"$j")"
    echo "WAF_ENABLED=$(jq -r .options.value.waf <<<"$j")"
    echo "RDS_ENABLED=$(jq -r .options.value.rds <<<"$j")"
    echo "MACIE_ENABLED=$(jq -r .options.value.macie <<<"$j")"
    echo "GUARDDUTY_ENABLED=$(jq -r .options.value.guardduty <<<"$j")"
  } > "$OUTPUTS_FILE"
  chmod 600 "$OUTPUTS_FILE"
  (umask 077 && tf output -json test_user > "$TEST_USER_FILE")
}
