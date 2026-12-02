#!/usr/bin/env bash
# Prints a fresh Cognito ID token for the test user (valid ~60 minutes).
#   export TOKEN=$(./scripts/get-token.sh)
set -euo pipefail
source "$(dirname "$0")/lib.sh"
require aws jq
load_config
load_outputs
ensure_terraform
tf_init
USER_JSON=$(tf output -json test_user)

aws cognito-idp initiate-auth --auth-flow USER_PASSWORD_AUTH --client-id "$USER_POOL_CLIENT_ID" \
  --auth-parameters "USERNAME=$(jq -r .username <<<"$USER_JSON"),PASSWORD=$(jq -r .password <<<"$USER_JSON")" \
  --query AuthenticationResult.IdToken --output text
