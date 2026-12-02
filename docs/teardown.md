# Teardown

Do this after the demo, once the last test report and screenshots are committed.

```bash
./scripts/teardown.sh                # destroys the lab, keeps the state bucket
./scripts/teardown.sh --with-state   # also deletes the state bucket at the very end
```

It asks you to type the suffix, then runs `terraform destroy`. Terraform works out the order from the dependencies, so:

1. Macie and GuardDuty (if on), the API, WAF, Lambda, Cognito, secret and parameters go first
2. Buckets are emptied, every version and delete marker (`force_destroy`), and deleted
3. EBS default encryption is turned back off
4. The KMS keys go last, because everything else is encrypted with them. They aren't deleted immediately; they are scheduled for deletion after 7 days. Until then you can still cancel with `aws kms cancel-key-deletion` if you find something you forgot
5. The teammates' IAM users, their login profiles and MFA devices, and the `DPLabTeam` group are removed

It leaves account-level S3 Block Public Access on (the script removes it from the state first, so `destroy` doesn't touch it). There's no reason to turn that off.

The account owner then deletes their own IAM user by hand if the account is being closed.

Check nothing tagged is left:

```bash
aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=DataProtection \
  --query 'ResourceTagMappingList[].ResourceARN'
```

KMS keys pending deletion still show up here for 7 days. That's expected. Keep an eye on Billing for a few days after.

If `destroy` stops on an error, read the message, fix the cause and run the script again. Terraform only retries what is still left.
