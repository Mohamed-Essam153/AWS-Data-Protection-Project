# Week 4 - Amazon Macie with a custom EmployeeID identifier, GuardDuty with S3
# Protection, and EventBridge rules that email findings to the team. Both services
# are optional because they cost money after the trial period.

resource "aws_macie2_account" "this" {
  count                        = var.enable_macie ? 1 : 0
  finding_publishing_frequency = "FIFTEEN_MINUTES"
  status                       = "ENABLED"
}

resource "aws_macie2_custom_data_identifier" "employee_id" {
  count                  = var.enable_macie ? 1 : 0
  name                   = "EmployeeID"
  description            = "Internal employee number, e.g. EMP-123456"
  regex                  = "EMP-\\d{6}"
  keywords               = ["emp_id", "employee"]
  maximum_match_distance = 50

  depends_on = [aws_macie2_account.this]
}

resource "aws_cloudwatch_event_rule" "macie_findings" {
  count = var.enable_macie ? 1 : 0
  name  = "dp-lab-macie-findings"
  event_pattern = jsonencode({
    source        = ["aws.macie"]
    "detail-type" = ["Macie Finding"]
  })
}

resource "aws_cloudwatch_event_target" "macie_findings" {
  count = var.enable_macie ? 1 : 0
  rule  = aws_cloudwatch_event_rule.macie_findings[0].name
  arn   = aws_sns_topic.alerts.arn
}

resource "aws_guardduty_detector" "this" {
  count                        = var.enable_guardduty ? 1 : 0
  enable                       = true
  finding_publishing_frequency = "FIFTEEN_MINUTES"
}

resource "aws_guardduty_detector_feature" "s3" {
  count       = var.enable_guardduty ? 1 : 0
  detector_id = aws_guardduty_detector.this[0].id
  name        = "S3_DATA_EVENTS"
  status      = "ENABLED"
}

resource "aws_cloudwatch_event_rule" "guardduty_high" {
  count       = var.enable_guardduty ? 1 : 0
  name        = "dp-lab-guardduty-high"
  description = "GuardDuty findings with severity 7 or higher"
  event_pattern = jsonencode({
    source        = ["aws.guardduty"]
    "detail-type" = ["GuardDuty Finding"]
    detail = {
      severity = [{ numeric = [">=", 7] }]
    }
  })
}

resource "aws_cloudwatch_event_target" "guardduty_high" {
  count = var.enable_guardduty ? 1 : 0
  rule  = aws_cloudwatch_event_rule.guardduty_high[0].name
  arn   = aws_sns_topic.alerts.arn
}
