#!/usr/bin/env bash
# Week 0: password policy, the DPLabTeam group (AdministratorAccess + RequireMFA) and
# one IAM user per name in TEAM_USERS (config.env). Run it once, as the account
# owner's own IAM user, before or after deploy.sh. Safe to re-run.
#
# Each NEW user gets a random one-time password, printed here once and stored
# nowhere. Send each one privately. Users must change it and set up MFA at first
# sign-in. No access keys are created: all CLI work runs in CloudShell.
set -euo pipefail
source "$(dirname "$0")/lib.sh"
require aws jq python3
load_config
caller_principal_arn >/dev/null   # refuses to run as root

[[ ${SHARED_ACCOUNT:-false} != true ]] || die "SHARED_ACCOUNT=true: the password policy is account-wide and these users would be admins over the owner's other workloads. Ask the account owner to create any users instead."
[[ -n "${TEAM_USERS:-}" ]] || die "Set TEAM_USERS in config.env, e.g. TEAM_USERS=ahmed.shaaban,ammar,ahmed.ali"
GROUP=DPLabTeam
POLICY_FILE="$REPO_ROOT/week-0-setup/require-mfa-policy.json"

log "Password policy: 14+ characters, all character types, no reuse of last 24, 90-day max age"
aws iam update-account-password-policy --minimum-password-length 14 \
  --require-symbols --require-numbers --require-uppercase-characters --require-lowercase-characters \
  --allow-users-to-change-password --password-reuse-prevention 24 --max-password-age 90

if ! aws iam get-group --group-name "$GROUP" >/dev/null 2>&1; then
  log "Creating group $GROUP"
  aws iam create-group --group-name "$GROUP" >/dev/null
fi
# Broader than least privilege - accepted for the lab, risk R-05 in the risk register.
aws iam attach-group-policy --group-name "$GROUP" --policy-arn arn:aws:iam::aws:policy/AdministratorAccess
aws iam put-group-policy --group-name "$GROUP" --policy-name RequireMFA --policy-document "file://$POLICY_FILE"

new_password() {
  python3 -c 'import secrets,string
a=string.ascii_letters+string.digits
print("Dp-" + "".join(secrets.choice(a) for _ in range(16)) + "#7aZ")'
}

echo
printf '%-20s %s\n' "USER" "ONE-TIME PASSWORD"
IFS=',' read -r -a USERS <<< "$TEAM_USERS"
for raw in "${USERS[@]}"; do
  user=$(echo "$raw" | xargs)
  [[ -n "$user" ]] || continue
  [[ "$user" =~ ^[A-Za-z0-9+=,.@_-]{1,64}$ ]] || die "'$user' is not a valid IAM user name (no spaces)"
  if aws iam get-user --user-name "$user" >/dev/null 2>&1; then
    aws iam add-user-to-group --user-name "$user" --group-name "$GROUP"
    printf '%-20s %s\n' "$user" "(already exists - unchanged)"
    continue
  fi
  aws iam create-user --user-name "$user" \
    --tags Key=Owner,Value="$OWNER" Key=Environment,Value=Lab Key=Project,Value=DataProtection >/dev/null
  aws iam add-user-to-group --user-name "$user" --group-name "$GROUP"
  pw=$(new_password)
  aws iam create-login-profile --user-name "$user" --password "$pw" --password-reset-required >/dev/null
  printf '%-20s %s\n' "$user" "$pw"
done
echo
log "Sign-in URL: https://$(account_id).signin.aws.amazon.com/console"
log "Send each password privately. Each user sets a new password, then assigns an MFA device."
