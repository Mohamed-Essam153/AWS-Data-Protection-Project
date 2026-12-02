#!/usr/bin/env bash
# The fix for the Macie finding on internal/notes-export.csv (card numbers in an
# "Internal" file).
#
# The move itself is code: set NOTES_EXPORT_REMEDIATED=true in config.env and run
# ./scripts/deploy.sh - Terraform puts the file under restricted/ with the Restricted
# tag and deletes it from internal/. This script then does the clean-up Terraform
# can't: removes the old versions left under internal/ and shows who read the file
# while it sat in the wrong place.
set -euo pipefail
source "$(dirname "$0")/lib.sh"
require aws jq
load_config
load_outputs

SRC=internal/notes-export.csv
DST=restricted/notes-export.csv

[[ "${NOTES_EXPORT_REMEDIATED:-false}" == "true" ]] \
  || die "Set NOTES_EXPORT_REMEDIATED=true in config.env and run ./scripts/deploy.sh first"
aws s3api head-object --bucket "$DATA_BUCKET" --key "$DST" >/dev/null 2>&1 \
  || die "$DST not found - run ./scripts/deploy.sh first"

log "$DST classification: $(aws s3api get-object-tagging --bucket "$DATA_BUCKET" --key "$DST" \
      --query "TagSet[?Key=='DataClassification'].Value | [0]" --output text)"

log "Removing old versions and delete markers left under $SRC"
DEL=$(mktemp)
aws s3api list-object-versions --bucket "$DATA_BUCKET" --prefix "$SRC" --output json \
  | jq -c '{Objects: ([.Versions[]?, .DeleteMarkers[]?] | map({Key, VersionId})), Quiet: true}' > "$DEL"
if [[ "$(jq '.Objects | length' "$DEL")" -gt 0 ]]; then
  aws s3api delete-objects --bucket "$DATA_BUCKET" --delete "file://$DEL" >/dev/null
fi
rm -f "$DEL"

log "Who accessed $SRC (S3 server access logs, can lag by a few hours):"
TMP=$(mktemp -d)
aws s3 cp "s3://$LOGS_BUCKET/data-bucket/" "$TMP" --recursive --only-show-errors || true
grep -h "$SRC" "$TMP"/* 2>/dev/null | awk '{print $3, $4, $6, $8, $10}' | redact || echo "  (no log lines yet)"
rm -rf "$TMP"

log "Done. Record this in week-4-compliance/macie-report.md and risk R-01."
