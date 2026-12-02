# Week 0 - Account setup

Owner: Mohamed Essam (fake data: Ahmed Shaaban)

Most of the account is built by the templates, but a few things have to be done by hand before the first deploy, mainly because they involve the root user or people.

## 1. The account

The lab runs in **one free-tier AWS account created with a team member's personal email** (the "account owner"). Only the owner knows the root password and holds the root MFA device; root is never shared.

On day 1 the owner records in this file: plan type (Free / Paid / legacy 12-month free tier), credit balance, and the plan's end date, from **Billing and Cost Management > Free Tier** and **Credits**.

| Item | Value |
|---|---|
| Plan type | _fill in_ |
| Credits at start | _fill in_ |
| Plan end date | _fill in_ |

**Upgrade rule:** if any console page asks to upgrade the plan, stop and tell the lead. Only the account owner decides, because once credits run out charges go to a personal card. Otherwise the feature is documented as design only.

## 2. Root user (account owner only)

1. Sign in as root. **Security credentials**: assign an MFA device.
2. Make sure there are no root access keys. Delete any you find.
3. **Account > IAM user and role access to Billing information > Activate**, so the lead can watch costs without root.
4. **Billing preferences**: turn on Free Tier usage alerts if offered.
5. Sign out. Root is not used again except for emergencies.

Evidence: `W0-01-root-mfa.png` (MFA assigned, no access keys).

## 3. One IAM user per member, MFA enforced

We use IAM users rather than IAM Identity Center. On a standalone personal account, enabling Identity Center would turn it into an AWS Organizations management account, which is more than a four-week lab needs.

**By hand, once (account owner, as root):** create your own IAM user (e.g. `mohamed.essam`) with console access and the `AdministratorAccess` policy, assign it an MFA device, sign out of root and sign in with it. Terraform must not run as root, so this first user can't come from Terraform.

**Everything else is Terraform** ([iam-team.tf](../terraform/iam-team.tf)), applied by the account owner's user:

| Resource | What it does |
|---|---|
| `aws_iam_account_password_policy` | at least 14 characters, all character types, no reuse of the last 24, 90-day maximum age |
| `aws_iam_group` `DPLabTeam` + `AdministratorAccess` | the teammates' permissions |
| `aws_iam_group_policy` `RequireMFA` | denies everything except setting up MFA until the user has signed in with MFA (`aws:MultiFactorAuthPresent`) |
| `aws_iam_user` + `aws_iam_user_login_profile` | one user per name in `TEAM_USERS`, one-time password, must be changed at first sign-in. **No access keys**: all CLI work runs in CloudShell |

After the first deploy, `./scripts/team-passwords.sh` prints each teammate's one-time password; send each one privately. Each member signs in, sets a new password and assigns an MFA device.

Evidence: `W0-02-iam-users.png` (MFA column filled for every user), `W0-02-group-policies.png`.

AdministratorAccess for all four of us is more than least privilege. We accepted that for a four-week lab with enforced MFA, no access keys, CloudTrail, a budget alert and removal of all IAM users at teardown. It is risk R-05 in the [risk register](../week-4-compliance/risk-register.xlsx). In production each person would get a role scoped to the services they work on, through a central identity provider.

## 4. Everything else is code

The rest of week 0 is Terraform, in [foundation.tf](../terraform/foundation.tf) and [iam-team.tf](../terraform/iam-team.tf):

| Item | Resource |
|---|---|
| Budget with 50/80/100% alerts (`MONTHLY_BUDGET_USD`, $10 for our free-tier account) | `aws_budgets_budget.monthly` |
| CloudTrail, all regions, log file validation on | `aws_cloudtrail.main`, `aws_s3_bucket.trail` |
| Where alerts go | `aws_sns_topic.alerts` + email subscription |

Region: `us-east-1`. Naming: `dp-lab-<what>`, buckets get the team suffix. Every resource is tagged `Owner`, `Environment=Lab`, `Project=DataProtection`, `ManagedBy=Terraform` through the provider's `default_tags`; data resources also carry `DataClassification`.

Checked by tests T01 (CloudTrail) and T02 (budget).

## 5. Repository

- Branch protection on `main` (PR + 1 approval)
- Secret scanning and push protection turned on
- [.gitignore](../.gitignore) keeps out `config.env`, generated data and key material

## 6. Fake data

[tools/generate_fake_data.py](../tools/generate_fake_data.py) writes six CSV files with Faker (seeded, so the same every time):

| File | Classification | What's in it |
|---|---|---|
| `products.csv` | Public | SKUs, prices |
| `staff-directory.csv` | Internal | employee IDs (`EMP-123456`), names, work emails |
| `customers.csv` | Confidential | names, emails, phones, addresses, dates of birth |
| `payments.csv` | Restricted | card numbers, expiry, IBAN |
| `patients.csv` | Restricted | SSNs, diagnoses |
| `notes-export.csv` | looks Internal | support notes with card numbers pasted in. This is the mistake Macie has to find in week 4 |

`deploy.sh` runs the generator, then Terraform uploads the files ([data-seed.tf](../terraform/data-seed.tf)). The `data/` folder is git-ignored.
