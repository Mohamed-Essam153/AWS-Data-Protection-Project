#!/usr/bin/env bash
# Prints each teammate's one-time console password (they must change it at first
# sign-in). Share each one privately - never in the repo or a group chat.
set -euo pipefail
source "$(dirname "$0")/lib.sh"
require aws jq
load_config
ensure_terraform
tf_init
echo "Sign-in URL: https://$(account_id).signin.aws.amazon.com/console"
tf output -json team_initial_passwords | jq -r 'to_entries[] | "\(.key)\t\(.value)"'
