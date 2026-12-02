# Troubleshooting

**`Error acquiring the state lock`.** Someone else (or an interrupted run) is applying. Wait, and if you're sure nobody is, `terraform -chdir=terraform force-unlock <ID>` with the ID from the message.

**`no space left on device` in CloudShell.** The home folder is 1 GB. The scripts keep Terraform's providers in `/tmp`; delete anything large you put in `~` yourself.

**Plan fails with `no file exists at .../data/...csv`.** The fake data wasn't generated. `deploy.sh` does it; if you run Terraform by hand, run `python3 tools/generate_fake_data.py` first.

**Someone changed a resource in the console.** Run `./scripts/deploy.sh --plan-only`: Terraform shows the drift, and applying puts it back to what the code says.

**`deploy.sh` says a bucket already exists.** Bucket names are global. Change `SUFFIX`.

**`aws_kms_key` fails with "MalformedPolicyDocument".** The ARN in `KEY_ADMIN_ARN` / `KEY_USER_ARN` doesn't exist or was typed wrong. Copy it from the IAM console. A user ARN looks like `arn:aws:iam::<account>:user/<name>`; a role ARN like `arn:aws:iam::<account>:role/<name>`. (Identity Center roles, if you ever use them, have a path, e.g. `arn:aws:iam::<account>:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_...`. Leave both empty and Terraform uses whoever runs it.)

**`aws_accessanalyzer_analyzer` fails.** There is already an account analyzer in this region. Set `CREATE_ACCESS_ANALYZER=false`.

**`aws_guardduty_detector` fails.** GuardDuty is already on in this account. Set `ENABLE_GUARDDUTY=false`; T27 can't check it then, but the console still shows it.

**`aws_db_instance` fails with an engine version error.** RDS retired that minor version. Run `aws rds describe-db-engine-versions --engine postgres --engine-version 17 --default-only --query 'DBEngineVersions[0].EngineVersion'` and put it in `RDS_ENGINE_VERSION` in `config.env`.

**AccessDenied when uploading to the data bucket.** You passed `--sse AES256` (denied on purpose) or your role can't use the S3 key. Upload without `--sse`.

**Macie reports objects as "unclassifiable".** Its service-linked role can't decrypt. The S3 key policy has a statement for it (`AllowMacieToDecrypt`, see [Macie docs](https://docs.aws.amazon.com/macie/latest/user/discovery-supported-encryption-types.html)); make sure the latest `kms.tf` is applied.

**API returns 401 even with a token.** The token expired (60 minutes) or you used the access token instead of the ID token. `export TOKEN=$(./scripts/get-token.sh)` again.

**API returns 403 for everything.** WAF's rate rule blocked your IP for a few minutes. Wait 5 minutes.

**API returns 502.** Look at the function logs: `aws logs tail /aws/lambda/dp-lab-api-fn --since 10m`. Usually the SecureString parameter or the secret is missing; run `./scripts/deploy.sh` again.

**No alert emails.** You didn't confirm the SNS subscription. Check spam for the confirmation from AWS Notifications.

**You can't find a teammate's resource.** Wrong region in the console.
