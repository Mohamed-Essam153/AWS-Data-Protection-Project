# Deployment

Everything is Terraform. [scripts/deploy.sh](../scripts/deploy.sh) is a thin wrapper that installs the pinned Terraform version, creates the state bucket once, generates the fake data, and runs `terraform plan` / `apply` with the values from `config.env`.

## Before you start

- An AWS account where you sign in with your own IAM user and MFA. If the account is brand new, do [week 0](../week-0-setup/account-setup.md) first. Don't deploy as the root user; Terraform refuses to.
- One region for everything. We use `us-east-1`.
- AWS CloudShell. It already has the AWS CLI, `jq`, `curl`, `unzip` and Python 3, and it is signed in as you, so there are no access keys to manage. `deploy.sh` installs Terraform into `~/.local/bin` (checksum verified).

## 1. Get the code and configure

```bash
git clone https://github.com/Mohamed-Essam153/AWS-Data-Protection-Project.git
cd AWS-Data-Protection-Project
cp config.example.env config.env
nano config.env
```

The values that matter:

| Setting | What to put |
|---|---|
| `SUFFIX` | 4-8 lowercase letters/digits. Bucket names are global, so pick something unlikely to be taken. Everyone on the team uses the same one. |
| `ALERT_EMAIL` | Where security alerts and budget alerts go |
| `OWNER` | Your name, ends up in the `Owner` tag |
| `TEAM_USERS` | Teammates' IAM user names, comma separated (not the account owner's own user) |
| `ENABLE_*` | Leave `false` for the first deploy |

`config.env` is in `.gitignore`. `scripts/lib.sh` turns each setting into a Terraform variable (`TF_VAR_*`).

## 2. Deploy

```bash
./scripts/deploy.sh               # plan, then asks before applying
./scripts/deploy.sh --plan-only   # just show what would change
```

What it does, in order:

1. Installs Terraform if needed
2. First run only: `terraform/bootstrap` creates `dp-lab-tfstate-<suffix>`, the encrypted, versioned bucket that holds the state. Locking uses S3's native lock file, so two people can't apply at once
3. Generates the fake CSV files ([tools/generate_fake_data.py](../tools/generate_fake_data.py))
4. `terraform init`, `terraform plan`, then asks you to type `yes` before `terraform apply`
5. Saves the outputs (bucket names, API URL, pool IDs) to `~/.dp-lab/outputs.env` for the tests and helper scripts

The first apply creates about 110 resources and takes around 10 minutes (RDS adds another 10).

AWS sends a confirmation email for the SNS subscription. Click it, otherwise you won't get any alerts.

If `TEAM_USERS` is set, get each teammate's one-time password with `./scripts/team-passwords.sh` and send it to them privately. They must change it and set up MFA at first sign-in.

## 3. Test

```bash
./tests/run-tests.sh
```

See [testing.md](testing.md). The report lands in `evidence/`.

## Turning the paid parts on and off

Edit `config.env` and run `./scripts/deploy.sh` again. The plan shows exactly what will be created or destroyed.

| Flag | Needed for |
|---|---|
| `ENABLE_RDS=true` | Week 2 RDS evidence and the `rds.force_ssl` check (test T17). Takes ~10 minutes to create. |
| `ENABLE_WAF=true` | Week 3 WAF test (T24) and the demo |
| `ENABLE_MACIE=true` | Week 4 - then run `./scripts/run-macie-job.sh` |
| `ENABLE_GUARDDUTY=true` | Week 4 - then run `./scripts/guardduty-samples.sh` |

If the account already has a GuardDuty detector or an Access Analyzer in the region, leave `ENABLE_GUARDDUTY=false` / set `CREATE_ACCESS_ANALYZER=false`, the existing ones work just as well for the tests.

## Working with Terraform directly

The wrapper is optional. With `config.env` loaded you can run any Terraform command:

```bash
source scripts/lib.sh && load_config && tf_init
tf plan                              # same as terraform -chdir=terraform plan
tf state list                        # every resource Terraform manages
tf output api_url
```

## Updating the Lambda

Change [app/handler.py](../app/handler.py), run the unit tests, then `./scripts/deploy.sh`. Terraform zips the file (`archive_file`), and the zip name includes its hash, so the function picks up the new code.

```bash
pip install -r tests/requirements.txt
python -m pytest tests/unit -q
```

## Team workflow

Each member works in a branch (`week-2/kms-keys`, `week-3/api-waf`, ...) and opens a pull request. GitHub Actions runs `terraform fmt`, `terraform validate`, checkov and the unit tests. The lead reviews, checks there is nothing sensitive in the diff, and merges. Only one person applies at a time; the state lock enforces it. Details in [team.md](team.md).
