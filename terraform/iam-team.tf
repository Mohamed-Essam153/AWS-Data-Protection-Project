# Week 0 - one IAM user per teammate, MFA enforced by policy, no access keys.
#
# The account owner creates their own admin IAM user by hand first (Terraform must
# not run as root). Everything else about the team's access is here.

resource "aws_iam_account_password_policy" "team" {
  count = var.manage_team_users ? 1 : 0

  minimum_password_length        = 14
  require_lowercase_characters   = true
  require_uppercase_characters   = true
  require_numbers                = true
  require_symbols                = true
  allow_users_to_change_password = true
  password_reuse_prevention      = 24
  max_password_age               = 90
}

resource "aws_iam_group" "team" {
  count = var.manage_team_users ? 1 : 0
  name  = "DPLabTeam"
}

# Broader than least privilege - accepted for the lab, risk R-05 in the risk register.
resource "aws_iam_group_policy_attachment" "team_admin" {
  count      = var.manage_team_users ? 1 : 0
  group      = aws_iam_group.team[0].name
  policy_arn = "arn:${local.partition}:iam::aws:policy/AdministratorAccess"
}

# Denies everything except setting up MFA until the user has signed in with MFA.
# "Bool" (not "BoolIfExists") on purpose: console sessions always carry the key, so a
# password-only sign-in is blocked, while CloudShell keeps working. Nobody gets access
# keys, so there are no long-term credentials this would miss.
data "aws_iam_policy_document" "require_mfa" {
  statement {
    sid       = "AllowListForMFASetup"
    actions   = ["iam:ListVirtualMFADevices", "iam:ListUsers"]
    resources = ["*"]
  }

  statement {
    sid = "AllowManageOwnMFAAndPassword"
    actions = [
      "iam:CreateVirtualMFADevice",
      "iam:EnableMFADevice",
      "iam:ResyncMFADevice",
      "iam:ListMFADevices",
      "iam:GetUser",
      "iam:ChangePassword",
      "iam:GetAccountPasswordPolicy",
    ]
    resources = [
      "arn:${local.partition}:iam::*:user/$${aws:username}",
      "arn:${local.partition}:iam::*:mfa/*",
    ]
  }

  statement {
    sid    = "DenyEverythingElseWithoutMFA"
    effect = "Deny"
    not_actions = [
      "iam:CreateVirtualMFADevice",
      "iam:EnableMFADevice",
      "iam:ResyncMFADevice",
      "iam:ListMFADevices",
      "iam:ListVirtualMFADevices",
      "iam:ListUsers",
      "iam:GetUser",
      "iam:ChangePassword",
      "iam:GetAccountPasswordPolicy",
      "sts:GetSessionToken",
    ]
    resources = ["*"]
    condition {
      test     = "Bool"
      variable = "aws:MultiFactorAuthPresent"
      values   = ["false"]
    }
  }
}

resource "aws_iam_group_policy" "require_mfa" {
  count  = var.manage_team_users ? 1 : 0
  name   = "RequireMFA"
  group  = aws_iam_group.team[0].name
  policy = data.aws_iam_policy_document.require_mfa.json
}

resource "aws_iam_user" "team" {
  for_each      = var.manage_team_users ? toset(var.team_users) : toset([])
  name          = each.value
  force_destroy = true # teardown removes MFA devices and login profiles too
}

resource "aws_iam_user_group_membership" "team" {
  for_each = aws_iam_user.team
  user     = each.value.name
  groups   = [aws_iam_group.team[0].name]
}

# One-time console password, must be changed at first sign-in. Read it with
#   terraform -chdir=terraform output -json team_initial_passwords
# and hand it over privately. It stays in the (encrypted) state file, which is
# acceptable for a lab user who changes it immediately.
resource "aws_iam_user_login_profile" "team" {
  for_each                = aws_iam_user.team
  user                    = each.value.name
  password_length         = 20
  password_reset_required = true

  lifecycle {
    ignore_changes = [password_length, password_reset_required]
  }
}
