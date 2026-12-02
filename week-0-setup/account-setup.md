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

1. **By hand, once (account owner, as root):** create your own IAM user `mohamed.essam` with console access and `AdministratorAccess`, assign it an MFA device, sign out of root and sign in with it. Scripts refuse to run as root, so this first user can't come from code.
2. **Everything else is code:** set `TEAM_USERS=ahmed.shaaban,ammar,ahmed.ali` in `config.env` and run `./scripts/create-team-users.sh` in CloudShell. It sets the password policy (14+ characters, all character types, no reuse of the last 24, 90-day max age), creates the `DPLabTeam` group with `AdministratorAccess` plus the inline [`RequireMFA`](require-mfa-policy.json) policy, and creates the three users with a one-time password each.
3. The script prints each one-time password once (it is stored nowhere). Send each privately. **No access keys** are created: all CLI work runs in CloudShell.
4. Each member signs in, sets a new password and assigns an MFA device. Until they sign in with MFA, `RequireMFA` denies everything except setting up MFA.
5. Optional: an account alias so the sign-in URL doesn't show the account ID.

`RequireMFA` uses `Bool` rather than `BoolIfExists` on `aws:MultiFactorAuthPresent`: console sessions always carry the key, so a password-only sign-in is blocked, while CloudShell keeps working. Nobody has access keys, so there are no long-term credentials it would miss.

Evidence: `W0-02-iam-users.png` (MFA column filled for every user), `W0-02-group-policies.png`.

AdministratorAccess for all four of us is more than least privilege. We accepted that for a four-week lab with enforced MFA, no access keys, CloudTrail, a budget alert and removal of all IAM users at teardown. It is risk R-05 in the [risk register](../week-4-compliance/risk-register.xlsx). In production each person would get a role scoped to the services they work on, through a central identity provider.

## 4. Everything else is code

The rest of week 0 is in [00-foundation.yaml](../infra/00-foundation.yaml):

| Item | Resource |
|---|---|
| Budget with 50/80/100% alerts (`MONTHLY_BUDGET_USD`, $10 for our free-tier account) | `MonthlyBudget` |
| CloudTrail, all regions, log file validation on | `Trail`, `TrailBucket` |
| Where alerts go | `AlertsTopic` + email subscription |

Region: `us-east-1`. Naming: `dp-lab-<what>`, buckets get the team suffix. Every resource is tagged `Owner`, `Environment=Lab`, `Project=DataProtection` by `deploy.sh`; data resources also carry `DataClassification`.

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

`post-deploy.sh` runs the generator and uploads the files. The `data/` folder is git-ignored.
