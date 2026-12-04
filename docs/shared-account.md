# Deploying into someone else's account

We deploy the lab into a friend's pay-as-you-go account that already runs real workloads in Ireland (`eu-west-1`). Two rules: **don't touch anything of his**, and **keep the bill under $5**.

## Settings

In `config.env`:

```bash
AWS_REGION=us-east-1      # not eu-west-1, where his workloads are
SHARED_ACCOUNT=true
MONTHLY_BUDGET_USD=5
ENABLE_RDS=false          # turn on for ~1 hour only, see below
ENABLE_WAF=false
ENABLE_MACIE=false
ENABLE_GUARDDUTY=false
```

`./scripts/create-team-users.sh` refuses to run with `SHARED_ACCOUNT=true`: the IAM password policy is account-wide (a 90-day maximum age would expire the owner's own users' passwords), and the team users would be administrators over his other workloads.

## What `SHARED_ACCOUNT=true` changes

| Account-wide thing | Normal deploy | Shared account |
|---|---|---|
| Account-level S3 Block Public Access (all buckets, all regions) | Turned on | **Left alone.** Turning it on could break a public website of his. Our buckets still have their own Block Public Access (T04); T03 is skipped |
| CloudTrail | Creates a multi-region `dp-lab-trail` | **Reuses his trail** if one already records our region (a second copy of the same events is charged). Otherwise ours records **only the lab region**, so none of his other regions' activity ends up in a lab bucket |
| Budget | Whole account | **Only our region's costs**, so his Ireland spend doesn't set off our alerts |
| Access Analyzer | Creates one | Reuses an existing one in the region |
| EBS default encryption (per region) | Set to our key | Left alone if he already set his own key; T15 is skipped then |
| API Gateway CloudWatch role (per region) | Set to ours | Deploy stops if he already set one in that region |
| IAM password policy, team users | `create-team-users.sh` | Not run |

These checks run in every deploy, not only with `SHARED_ACCOUNT=true`.

## What it costs (us-east-1)

Everything below is pay-as-you-go, prorated. Prices from the AWS pricing pages, December 2026.

| Item | Rate | Plan | Expected |
|---|---|---|---|
| 5 KMS keys | $1 per key per month, prorated hourly; free once scheduled for deletion | Keep the lab up ~10 days | ~$1.70 |
| Demo key on-demand rotation (T13) | +$1/month on that one key | | ~$0.35 |
| Secrets Manager, 1 secret | $0.40/month | | ~$0.15 |
| S3, DynamoDB, Lambda, API Gateway, Cognito, SNS, EventBridge, CloudWatch Logs, Parameter Store, ACM, budget | free allowance or fractions of a cent at lab volumes | | < $0.20 |
| CloudTrail | free if it's the first copy of the events | reused or single-region | $0 |
| RDS (`ENABLE_RDS`) | small instance billed per hour | on for ~1 hour, run T17, off | < $0.10 |
| WAF (`ENABLE_WAF`) | ~$8/month prorated | on ~2 hours before the demo, off after | < $0.05 |
| Macie (`ENABLE_MACIE`) | 30-day trial; jobs free up to 1 GB a month | our data is a few KB | $0 if he never used Macie in us-east-1 |
| GuardDuty (`ENABLE_GUARDDUTY`) | 30-day trial per region | on for Week 4 + demo only | $0 if he never used GuardDuty in us-east-1 |
| **Total** | | | **about $2.50** |

The keys are most of it, so the cheapest plan is: deploy, collect evidence for all weeks within about a week, tear down, and redeploy a day before the final demo if it needs to be live.

## Never create in his account

CloudHSM, AWS Private CA, Site-to-Site or Client VPN, NAT gateways, interface VPC endpoints, EC2 instances, a domain in Route 53. They are billed by the hour or month and the project covers them as concepts only.

## Before and after

- Before: check the region is empty of his resources and that GuardDuty and Macie were never enabled there (otherwise their trials are gone - leave them off).
- After the demo: `./scripts/teardown.sh`. It deletes everything the lab created, schedules the KMS keys for deletion (no charge from then on) and leaves his settings as they were. Check the Bills page a few days later.
