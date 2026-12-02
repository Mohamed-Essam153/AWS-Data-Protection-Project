# Key policy design

Deliverable 8. Owner: Ammar. All five policies are built from one `aws_iam_policy_document` in [kms.tf](../terraform/kms.tf); the S3 key's is the fullest (it adds the Macie statement).

| Sid | Who | Can do | Why |
|---|---|---|---|
| `EnableIAMPolicies` | the account | `kms:*` | Lets IAM policies grant key access, and stops the key from becoming unmanageable. Never remove it |
| `KeyAdministrators` | `KeyAdminRoleArn` | create, describe, enable/disable, change policy, rotate, schedule deletion. **No encrypt or decrypt** | Separation of duties: whoever manages the key can't read the data |
| `KeyUsersCryptoOnly` | `KeyUserRoleArn` | Encrypt, Decrypt, ReEncrypt, GenerateDataKey, DescribeKey | Using the key without being able to change it |
| `AllowGrantsForAWSResources` | `KeyUserRoleArn` | Create/List/Revoke grants, **only when** `kms:GrantIsForAWSResource` is true | S3, RDS, EBS, DynamoDB need grants; a person can't hand out grants to arbitrary principals |
| `AllowMacieToDecrypt` (S3 key only) | Macie's service-linked role | Decrypt | Without it Macie can't read SSE-KMS objects ([AWS docs](https://docs.aws.amazon.com/macie/latest/user/discovery-supported-encryption-types.html)) |

## Two design choices worth explaining

**Macie's role is matched by condition, not named as principal.** The usual statement names `AWSServiceRoleForAmazonMacie` directly. That role only exists once Macie is enabled, and KMS rejects a policy naming a principal that doesn't exist. Since we deploy the keys first and Macie is optional, we use `Principal: *` with `aws:PrincipalArn` set to the role's ARN and `kms:CallerAccount` set to our account. Same effect, works in any order.

**Separation of duties is real only if the roles are different.** By default Terraform puts whoever runs it (your IAM user) in both `key_admin_arn` and `key_user_arn`, and every one of us is an administrator anyway (risk R-05), so `EnableIAMPolicies` lets us do everything. To demonstrate it properly, create two IAM roles that our users can assume (e.g. `dp-lab-key-admin-role` with KMS management permissions only, `dp-lab-key-user-role` with crypto only, **neither** with AdministratorAccess), put their ARNs in `KEY_ADMIN_ARN` / `KEY_USER_ARN` in `config.env`, redeploy, assume the admin role and show it gets AccessDenied on `kms:Decrypt`.

## Optional hardening

Restrict a key to one service with `kms:ViaService`. We do this in the IAM policies of the Lambda role and the analytics role, so even with their credentials you can't call `kms:Decrypt` directly on some stolen ciphertext:

```yaml
Condition:
  StringEquals:
    kms:ViaService: s3.us-east-1.amazonaws.com
```

## Rules

- Copy ARNs exactly from the IAM console: users are `arn:aws:iam::<account>:user/<name>`, roles `arn:aws:iam::<account>:role/<name>`. Key policies can name users and roles, not groups.
- Never remove `EnableIAMPolicies` or all the administrators. Getting a key back after that needs AWS Support.
