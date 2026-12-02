data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "aws_region" "current" {}

# Turns the current sign-in (IAM user, or an assumed-role session) into an ARN
# that can be named in a key policy.
data "aws_iam_session_context" "current" {
  arn = data.aws_caller_identity.current.arn
}

locals {
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition
  region     = data.aws_region.current.name

  caller_arn    = data.aws_iam_session_context.current.issuer_arn
  key_admin_arn = var.key_admin_arn != "" ? var.key_admin_arn : local.caller_arn
  key_user_arn  = var.key_user_arn != "" ? var.key_user_arn : local.caller_arn

  account_root_arn = "arn:${local.partition}:iam::${local.account_id}:root"
}

# Refuse to run as the root user (Week 0 rule: root is for emergencies only).
resource "terraform_data" "not_root" {
  lifecycle {
    precondition {
      condition     = !endswith(data.aws_caller_identity.current.arn, ":root")
      error_message = "Don't run Terraform as the root user. Sign in with your own IAM user."
    }
  }
}
