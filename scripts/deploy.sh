#!/usr/bin/env bash
# Deploys (or updates) the whole lab in order. Safe to re-run: unchanged stacks are skipped.
#
#   cp config.example.env config.env   # edit it first
#   ./scripts/deploy.sh
set -euo pipefail
source "$(dirname "$0")/lib.sh"

require aws jq zip python3
load_config

ACCOUNT=$(account_id)
log "Account $(echo "$ACCOUNT" | redact), region $AWS_REGION, suffix $SUFFIX"

CALLER_ARN=$(caller_principal_arn)
KEY_ADMIN=${KEY_ADMIN_ROLE_ARN:-$CALLER_ARN}
KEY_USER=${KEY_USER_ROLE_ARN:-$CALLER_ARN}
SHARED=${SHARED_ACCOUNT:-false}
[[ $SHARED == true ]] && warn "SHARED_ACCOUNT=true: account-wide settings that belong to the owner are left alone"

# 0. Look at what the account already has, so we don't duplicate or overwrite it.
# A trail that already records management events covers us; a second one is charged.
# A trail covers this region if it is multi-region or lives here.
OTHER_TRAILS=$(aws cloudtrail describe-trails --include-shadow-trails \
  --query "trailList[?Name!='dp-lab-trail'].Name" --output text)
COVERING=$(aws cloudtrail describe-trails --include-shadow-trails \
  --query "trailList[?Name!='dp-lab-trail' && (IsMultiRegionTrail || HomeRegion=='$AWS_REGION')].Name" --output text)
TRAIL_MULTI=true
# In someone else's account, never record their other regions into a lab bucket.
[[ $SHARED == true ]] && TRAIL_MULTI=false
if [[ -n "$COVERING" ]]; then
  CREATE_TRAIL_PARAM=false
  log "Existing CloudTrail trail(s) already record $AWS_REGION ($COVERING) - not creating a duplicate"
else
  CREATE_TRAIL_PARAM=true
  if [[ -n "$OTHER_TRAILS" ]]; then
    # Their trail covers other regions only: ours records just this region, so no
    # region gets a second (charged) copy of its events.
    TRAIL_MULTI=false
    log "Existing trail(s) don't cover $AWS_REGION - creating a single-region dp-lab-trail"
  fi
fi

OTHER_ANALYZER=$(aws accessanalyzer list-analyzers --type ACCOUNT \
  --query "analyzers[?name!='dp-lab-analyzer'].name | [0]" --output text 2>/dev/null || echo None)
if [[ "$OTHER_ANALYZER" != None && -n "$OTHER_ANALYZER" ]]; then
  CREATE_ANALYZER_PARAM=false
  log "Existing Access Analyzer '$OTHER_ANALYZER' found in $AWS_REGION - using it"
else
  CREATE_ANALYZER_PARAM=${CREATE_ACCESS_ANALYZER:-true}
fi

# API Gateway's CloudWatch role is one setting per region. Never replace someone else's.
APIGW_ROLE=$(aws apigateway get-account --query cloudwatchRoleArn --output text 2>/dev/null || echo None)
if [[ "$APIGW_ROLE" != None && -n "$APIGW_ROLE" && "$APIGW_ROLE" != *dp-lab-apigw-cloudwatch ]]; then
  die "API Gateway in $AWS_REGION already uses CloudWatch role $APIGW_ROLE. Deploy the lab in another region (AWS_REGION in config.env)."
fi

BUDGET_REGION=""
[[ $SHARED == true ]] && BUDGET_REGION=$AWS_REGION   # only count the lab region's costs

# 1. Foundation: CloudTrail, alerts topic, artifacts bucket, budget
deploy_stack dp-lab-foundation 00-foundation.yaml \
  "Suffix=$SUFFIX" "AlertEmail=$ALERT_EMAIL" "MonthlyBudgetUsd=${MONTHLY_BUDGET_USD:-20}" \
  "CreateTrail=$CREATE_TRAIL_PARAM" "TrailMultiRegion=$TRAIL_MULTI" "BudgetRegion=$BUDGET_REGION"

# 2. KMS keys
deploy_stack dp-lab-kms 01-kms.yaml \
  "KeyAdminRoleArn=$KEY_ADMIN" "KeyUserRoleArn=$KEY_USER"

# 3. Account-level Block Public Access (no CloudFormation resource for this one).
# It applies to every bucket in every region, so in someone else's account it could
# break a public website of theirs. Shared accounts skip it; our buckets have their own.
if [[ $SHARED == true ]]; then
  warn "Skipping account-level S3 Block Public Access (shared account). Bucket-level BPA stays on."
else
  log "Turning on account-level S3 Block Public Access"
  aws s3control put-public-access-block --account-id "$ACCOUNT" --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
fi

# 4. S3 data bucket, access point, analyzer
deploy_stack dp-lab-s3 02-s3.yaml \
  "Suffix=$SUFFIX" "CreateAccessAnalyzer=$CREATE_ANALYZER_PARAM"

# 5. DynamoDB (+ optional RDS). RDS retires minor versions, so if the configured one
# isn't offered any more, fall back to the region's current default PostgreSQL 17.
PG_VERSION=${RDS_ENGINE_VERSION:-17.9}
if [[ ${ENABLE_RDS:-false} == true ]] && [[ -z $(aws rds describe-db-engine-versions --engine postgres \
     --engine-version "$PG_VERSION" --query 'DBEngineVersions[0].EngineVersion' --output text 2>/dev/null | grep -v None) ]]; then
  PG_VERSION=$(aws rds describe-db-engine-versions --engine postgres --engine-version 17 --default-only \
    --query 'DBEngineVersions[0].EngineVersion' --output text)
  warn "PostgreSQL $RDS_ENGINE_VERSION isn't offered in $AWS_REGION - using $PG_VERSION"
fi
deploy_stack dp-lab-datastores 03-datastores.yaml \
  "EnableRds=${ENABLE_RDS:-false}" "DbEngineVersion=$PG_VERSION"

# 6. Package the Lambda and deploy the app stack
ARTIFACTS=$(stack_output dp-lab-foundation ArtifactsBucketName)
BUILD_DIR=$(mktemp -d)
cp "$REPO_ROOT/app/handler.py" "$BUILD_DIR/"
(cd "$BUILD_DIR" && zip -q handler.zip handler.py)
HASH=$(sha256sum "$REPO_ROOT/app/handler.py" | cut -c1-12)
LAMBDA_KEY="lambda/handler-$HASH.zip"
aws s3 cp "$BUILD_DIR/handler.zip" "s3://$ARTIFACTS/$LAMBDA_KEY" --only-show-errors
rm -rf "$BUILD_DIR"

deploy_stack dp-lab-app 04-app.yaml \
  "LambdaS3Key=$LAMBDA_KEY" "EnableWaf=${ENABLE_WAF:-false}"

# 7. Macie / GuardDuty
deploy_stack dp-lab-detection 05-detection.yaml \
  "EnableMacie=${ENABLE_MACIE:-false}" "EnableGuardDuty=${ENABLE_GUARDDUTY:-false}"

# 8. Save outputs for the other scripts
cat > "$OUTPUTS_FILE" <<EOF
DATA_BUCKET=$(stack_output dp-lab-s3 DataBucketName)
LOGS_BUCKET=$(stack_output dp-lab-s3 LogsBucketName)
ACCESS_POINT_ARN=$(stack_output dp-lab-s3 AccessPointArn)
ANALYTICS_ROLE_ARN=$(stack_output dp-lab-s3 AnalyticsRoleArn)
ARTIFACTS_BUCKET=$ARTIFACTS
TRAIL_BUCKET=$([[ $CREATE_TRAIL_PARAM == true ]] && stack_output dp-lab-foundation TrailBucketName || echo "")
TRAIL_CREATED=$CREATE_TRAIL_PARAM
SHARED_ACCOUNT=$SHARED
TABLE_NAME=$(stack_output dp-lab-datastores TableName)
API_URL=$(stack_output dp-lab-app ApiUrl)
API_ID=$(stack_output dp-lab-app ApiId)
USER_POOL_ID=$(stack_output dp-lab-app UserPoolId)
USER_POOL_CLIENT_ID=$(stack_output dp-lab-app UserPoolClientId)
SECRET_ARN=$(stack_output dp-lab-app SecretArn)
WAF_ENABLED=${ENABLE_WAF:-false}
RDS_ENABLED=${ENABLE_RDS:-false}
MACIE_ENABLED=${ENABLE_MACIE:-false}
GUARDDUTY_ENABLED=${ENABLE_GUARDDUTY:-false}
EOF
chmod 600 "$OUTPUTS_FILE"

# 9. Things CloudFormation can't do: EBS default encryption, SecureString, data, test user
"$REPO_ROOT/scripts/post-deploy.sh"

log "Done. API: $(stack_output dp-lab-app ApiUrl)"
log "Confirm the SNS subscription email if you haven't, then run ./tests/run-tests.sh"
