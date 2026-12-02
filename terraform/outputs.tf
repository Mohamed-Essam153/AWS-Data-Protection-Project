# scripts/terraform/deploy.sh writes these to ~/.dp-lab/outputs.env for the test and helper scripts.

output "data_bucket" {
  value = aws_s3_bucket.data.id
}

output "logs_bucket" {
  value = aws_s3_bucket.logs.id
}

output "trail_bucket" {
  value = aws_s3_bucket.trail.id
}

output "artifacts_bucket" {
  value = aws_s3_bucket.artifacts.id
}

output "access_point_arn" {
  value = aws_s3_access_point.analytics.arn
}

output "analytics_role_arn" {
  value = aws_iam_role.analytics.arn
}

output "table_name" {
  value = aws_dynamodb_table.customers.name
}

output "kms_key_arns" {
  value = { for k, key in aws_kms_key.this : k => key.arn }
}

output "demo_key_id" {
  value = aws_kms_key.this["demo"].key_id
}

output "api_url" {
  value = "${aws_api_gateway_stage.prod.invoke_url}/customer"
}

output "api_id" {
  value = aws_api_gateway_rest_api.api.id
}

output "user_pool_id" {
  value = aws_cognito_user_pool.users.id
}

output "user_pool_client_id" {
  value = aws_cognito_user_pool_client.cli.id
}

output "secret_arn" {
  value = aws_secretsmanager_secret.partner_api_key.arn
}

output "function_name" {
  value = aws_lambda_function.api.function_name
}

output "rds_endpoint" {
  value = var.enable_rds ? aws_db_instance.main[0].address : ""
}

output "macie_employee_id_identifier" {
  value = var.enable_macie ? aws_macie2_custom_data_identifier.employee_id[0].id : ""
}

output "guardduty_detector_id" {
  value = var.enable_guardduty ? aws_guardduty_detector.this[0].id : ""
}

output "options" {
  value = {
    waf       = var.enable_waf
    rds       = var.enable_rds
    macie     = var.enable_macie
    guardduty = var.enable_guardduty
  }
}

output "test_user" {
  description = "Cognito test user for the API tests (read by scripts/get-token.sh)."
  value = {
    username = "dp-lab-tester@example.com"
    password = random_password.test_user.result
  }
  sensitive = true
}

output "team_initial_passwords" {
  description = "One-time console passwords; each user must change it at first sign-in."
  value       = { for u, p in aws_iam_user_login_profile.team : u => p.password }
  sensitive   = true
}
