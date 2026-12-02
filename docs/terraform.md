# Terraform alternative

**The deployed and tested version of this project is CloudFormation** ([infra/](../infra/), [scripts/deploy.sh](../scripts/deploy.sh)). The same lab is also written in Terraform in [terraform/](../terraform/) so we can compare the two tools. It passes `terraform fmt`, `terraform validate` and a checkov security scan on every pull request, but it is **not** what our test reports and screenshots come from.

Don't deploy both into the same account with the same `SUFFIX`: they create resources with the same names. `scripts/terraform/deploy.sh` refuses to run while the CloudFormation stacks exist.

## How the two map

| CloudFormation | Terraform | Notes |
|---|---|---|
| [00-foundation.yaml](../infra/00-foundation.yaml) | [foundation.tf](../terraform/foundation.tf) | |
| [01-kms.yaml](../infra/01-kms.yaml) | [kms.tf](../terraform/kms.tf) | One policy document builds all five key policies (`for_each`) instead of five copies |
| [02-s3.yaml](../infra/02-s3.yaml) | [s3.tf](../terraform/s3.tf) | Account Block Public Access is a resource instead of a CLI call |
| [03-datastores.yaml](../infra/03-datastores.yaml) | [datastores.tf](../terraform/datastores.tf) | |
| [04-app.yaml](../infra/04-app.yaml) | [app.tf](../terraform/app.tf) | The API's TLS security policy has no Terraform argument yet, so it's set with the AWS CLI from `terraform_data` |
| [05-detection.yaml](../infra/05-detection.yaml) | [detection.tf](../terraform/detection.tf) | |
| [post-deploy.sh](../scripts/post-deploy.sh) | [data-seed.tf](../terraform/data-seed.tf), [kms.tf](../terraform/kms.tf), [app.tf](../terraform/app.tf) | EBS default encryption, SecureString, fake data upload, DynamoDB rows and the Cognito test user are all resources |
| [create-team-users.sh](../scripts/create-team-users.sh) | [iam-team.tf](../terraform/iam-team.tf) | |
| CloudFormation keeps state itself | S3 bucket from [bootstrap/](../terraform/bootstrap/main.tf), native locking | |

## What we learned comparing them

- **CloudFormation** needs nothing installed in CloudShell and AWS keeps the state, but a few account settings have no resource type, so they end up in shell scripts.
- **Terraform** can express those settings too, previews every change (`plan`) and can be checked by tools like checkov, but needs a state bucket and its own install. Brand-new AWS features sometimes reach CloudFormation first (the REST API security policy is an example).

## Running it (only in a clean account)

```bash
./scripts/terraform/deploy.sh --plan-only   # see what it would create
./scripts/terraform/deploy.sh               # plan, ask, apply
./tests/run-tests.sh                        # same tests, same outputs file
./scripts/terraform/teardown.sh             # destroy
```

Terraform 1.10.5 is installed into `~/.local/bin` (checksum verified). Providers are cached in `/tmp` because CloudShell's home folder is only 1 GB. Findings from checkov that we accept are listed with their reasons in [terraform/.checkov.yaml](../terraform/.checkov.yaml).
