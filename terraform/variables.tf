variable "aws_region" {
  description = "One region for everything."
  type        = string
  default     = "us-east-1"
}

variable "suffix" {
  description = "Short suffix shared by the team, used in globally unique bucket names."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]{4,8}$", var.suffix))
    error_message = "suffix must be 4-8 lowercase letters or digits."
  }
}

variable "alert_email" {
  description = "Receives security alerts (SNS) and budget alerts."
  type        = string

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.alert_email))
    error_message = "alert_email must be an email address."
  }
}

variable "owner" {
  description = "Goes into the Owner tag on every resource."
  type        = string
}

variable "monthly_budget_usd" {
  description = "Monthly cost budget. Low on purpose: the account is a personal free-tier account."
  type        = number
  default     = 10
}

# ---------------------------------------------------------------- team (Week 0)
variable "manage_team_users" {
  description = "Create the DPLabTeam group, MFA policy, password policy and the teammates' IAM users."
  type        = bool
  default     = true
}

variable "team_users" {
  description = "IAM user names for the teammates. The account owner's own admin user is created by hand before the first deploy and is not listed here."
  type        = list(string)
  default     = []
}

# ---------------------------------------------------------------- KMS (Week 2)
variable "key_admin_arn" {
  description = "IAM user or role that administers the keys (no encrypt/decrypt). Empty = whoever runs Terraform."
  type        = string
  default     = ""
}

variable "key_user_arn" {
  description = "IAM user or role that uses the keys for crypto. Empty = whoever runs Terraform."
  type        = string
  default     = ""
}

variable "kms_deletion_window_days" {
  description = "Waiting period before a scheduled key deletion completes."
  type        = number
  default     = 7

  validation {
    condition     = var.kms_deletion_window_days >= 7 && var.kms_deletion_window_days <= 30
    error_message = "Must be between 7 and 30 days."
  }
}

# ---------------------------------------------------------------- S3 (Week 1)
variable "create_access_analyzer" {
  description = "Set to false if the account already has an account-level analyzer in this region."
  type        = bool
  default     = true
}

variable "data_dir" {
  description = "Folder with the fake CSV files made by tools/generate_fake_data.py."
  type        = string
  default     = "../data"
}

variable "notes_export_remediated" {
  description = "Week 4 fix for the Macie finding: move notes-export.csv from internal/ to restricted/."
  type        = bool
  default     = false
}

# ---------------------------------------------------------------- optional, paid
variable "enable_rds" {
  description = "Small encrypted PostgreSQL instance. Costs per hour after the free tier."
  type        = bool
  default     = false
}

variable "rds_engine_version" {
  description = "Any PostgreSQL 17 minor version RDS still offers."
  type        = string
  default     = "17.6"
}

variable "rds_instance_class" {
  type    = string
  default = "db.t4g.micro"
}

variable "enable_waf" {
  description = "AWS WAF web ACL on the API. No free tier."
  type        = bool
  default     = false
}

variable "enable_macie" {
  type    = bool
  default = false
}

variable "enable_guardduty" {
  description = "Set to false if the account already has a GuardDuty detector in this region."
  type        = bool
  default     = false
}

# ---------------------------------------------------------------- API (Week 3)
variable "api_security_policy" {
  description = "TLS security policy for the REST API endpoint (TLS 1.2 and 1.3 only)."
  type        = string
  default     = "SecurityPolicy_TLS13_1_2_2021_06"
}

variable "api_throttle_rate" {
  type    = number
  default = 5
}

variable "api_throttle_burst" {
  type    = number
  default = 10
}
