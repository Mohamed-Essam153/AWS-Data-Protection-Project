# Week 2 - five customer managed keys (one per data domain), yearly rotation, key
# policies that split key administration from key use, and an alert on critical
# key changes.

locals {
  kms_keys = {
    s3 = {
      description    = "dp-lab key for the S3 data bucket (including Glacier IR objects)"
      classification = "Restricted"
      allow_grants   = true
      allow_macie    = true # Macie must decrypt SSE-KMS objects to scan them
    }
    db = {
      description    = "dp-lab key for RDS and DynamoDB"
      classification = "Confidential"
      allow_grants   = true
      allow_macie    = false
    }
    ebs = {
      description    = "dp-lab default key for new EBS volumes"
      classification = "Internal"
      allow_grants   = true
      allow_macie    = false
    }
    secrets = {
      description    = "dp-lab key for Secrets Manager and Parameter Store SecureStrings"
      classification = "Restricted"
      allow_grants   = true
      allow_macie    = false
    }
    demo = {
      description    = "dp-lab demo key for the KMS lab - the only key we disable on purpose"
      classification = "None"
      allow_grants   = false
      allow_macie    = false
    }
  }

  key_admin_actions = [
    "kms:Create*",
    "kms:Describe*",
    "kms:Enable*",
    "kms:List*",
    "kms:Put*",
    "kms:Update*",
    "kms:Revoke*",
    "kms:Disable*",
    "kms:Get*",
    "kms:Delete*",
    "kms:TagResource",
    "kms:UntagResource",
    "kms:ScheduleKeyDeletion",
    "kms:CancelKeyDeletion",
    "kms:RotateKeyOnDemand",
  ]

  key_user_actions = [
    "kms:Encrypt",
    "kms:Decrypt",
    "kms:ReEncrypt*",
    "kms:GenerateDataKey*",
    "kms:DescribeKey",
  ]

  macie_role_arn = "arn:${local.partition}:iam::${local.account_id}:role/aws-service-role/macie.amazonaws.com/AWSServiceRoleForAmazonMacie"
}

data "aws_iam_policy_document" "kms" {
  for_each = local.kms_keys

  # Lets IAM policies grant access and stops the key from becoming unmanageable.
  # Never remove it.
  statement {
    sid       = "EnableIAMPolicies"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = [local.account_root_arn]
    }
  }

  # Separation of duties: administrators manage the key but cannot encrypt or decrypt.
  statement {
    sid       = "KeyAdministrators"
    actions   = local.key_admin_actions
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = [local.key_admin_arn]
    }
  }

  statement {
    sid       = "KeyUsersCryptoOnly"
    actions   = local.key_user_actions
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = [local.key_user_arn]
    }
  }

  # S3, RDS, EBS and DynamoDB use grants. A person can't hand grants to arbitrary principals.
  dynamic "statement" {
    for_each = each.value.allow_grants ? [1] : []
    content {
      sid       = "AllowGrantsForAWSResources"
      actions   = ["kms:CreateGrant", "kms:ListGrants", "kms:RevokeGrant"]
      resources = ["*"]
      principals {
        type        = "AWS"
        identifiers = [local.key_user_arn]
      }
      condition {
        test     = "Bool"
        variable = "kms:GrantIsForAWSResource"
        values   = ["true"]
      }
    }
  }

  # Macie's service-linked role only exists after Macie is enabled, and KMS rejects a
  # policy naming a principal that doesn't exist. So we match the role by ARN instead.
  dynamic "statement" {
    for_each = each.value.allow_macie ? [1] : []
    content {
      sid       = "AllowMacieToDecrypt"
      actions   = ["kms:Decrypt"]
      resources = ["*"]
      principals {
        type        = "AWS"
        identifiers = ["*"]
      }
      condition {
        test     = "StringEquals"
        variable = "kms:CallerAccount"
        values   = [local.account_id]
      }
      condition {
        test     = "StringEquals"
        variable = "aws:PrincipalArn"
        values   = [local.macie_role_arn]
      }
    }
  }
}

resource "aws_kms_key" "this" {
  for_each = local.kms_keys

  description             = each.value.description
  enable_key_rotation     = true
  rotation_period_in_days = 365
  deletion_window_in_days = var.kms_deletion_window_days
  policy                  = data.aws_iam_policy_document.kms[each.key].json

  tags = {
    Name               = "dp-lab-${each.key}"
    DataClassification = each.value.classification
  }
}

resource "aws_kms_alias" "this" {
  for_each      = local.kms_keys
  name          = "alias/dp-lab-${each.key}"
  target_key_id = aws_kms_key.this[each.key].key_id
}

# ---------------------------------------------------------------- alert
resource "aws_cloudwatch_event_rule" "kms_critical_changes" {
  name        = "dp-lab-kms-critical-changes"
  description = "Email the team when a key is disabled, scheduled for deletion or its policy changes"
  event_pattern = jsonencode({
    source        = ["aws.kms"]
    "detail-type" = ["AWS API Call via CloudTrail"]
    detail = {
      eventSource = ["kms.amazonaws.com"]
      eventName   = ["DisableKey", "ScheduleKeyDeletion", "PutKeyPolicy"]
    }
  })
}

resource "aws_cloudwatch_event_target" "kms_critical_changes" {
  rule = aws_cloudwatch_event_rule.kms_critical_changes.name
  arn  = aws_sns_topic.alerts.arn
}

# ---------------------------------------------------------------- EBS default encryption
# Per-region account setting: every new volume is encrypted with dp-lab-ebs even if
# whoever creates it forgets. Destroying these resources turns it back off.
resource "aws_ebs_encryption_by_default" "this" {
  enabled = true
}

resource "aws_ebs_default_kms_key" "this" {
  key_arn = aws_kms_key.this["ebs"].arn
}
