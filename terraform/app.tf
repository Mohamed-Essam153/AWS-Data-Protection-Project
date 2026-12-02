# Week 3 - REST API (TLS 1.2+ policy, Cognito authorizer, throttling, access logs) in
# front of a least-privilege Lambda that reads DynamoDB, S3, Secrets Manager and
# Parameter Store. Optional AWS WAF web ACL.

# ---------------------------------------------------------------- secrets & config
resource "random_password" "partner_api_key" {
  length  = 32
  special = false
}

resource "aws_secretsmanager_secret" "partner_api_key" {
  name                    = "dp-lab/thirdparty/api-key"
  description             = "Fake third-party API key used by the demo function"
  kms_key_id              = aws_kms_key.this["secrets"].arn
  recovery_window_in_days = 7
}

# Terraform sets the first value only. Test T18 rotates it afterwards, so later
# values are ignored here (AWSCURRENT / AWSPREVIOUS stay under AWS's control).
resource "aws_secretsmanager_secret_version" "partner_api_key" {
  secret_id = aws_secretsmanager_secret.partner_api_key.id
  secret_string = jsonencode({
    provider = "fake-partner"
    api_key  = random_password.partner_api_key.result
  })

  lifecycle {
    ignore_changes = [secret_string]
  }
}

resource "aws_ssm_parameter" "table_name" {
  name        = "/dp-lab/app/table-name"
  description = "Plain config value (not secret)"
  type        = "String"
  value       = aws_dynamodb_table.customers.name
}

resource "aws_ssm_parameter" "partner_endpoint" {
  name        = "/dp-lab/app/partner-endpoint"
  description = "Partner endpoint, stored encrypted to show SecureString"
  type        = "SecureString"
  key_id      = aws_kms_alias.this["secrets"].name
  value       = "https://partner.example.com/v1"
}

# ---------------------------------------------------------------- Lambda
data "archive_file" "handler" {
  type        = "zip"
  source_file = "${path.module}/../app/handler.py"
  output_path = "${path.module}/.build/handler.zip"
}

resource "aws_s3_object" "handler" {
  bucket      = aws_s3_bucket.artifacts.id
  key         = "lambda/handler-${substr(data.archive_file.handler.output_sha256, 0, 12)}.zip"
  source      = data.archive_file.handler.output_path
  source_hash = data.archive_file.handler.output_md5
}

resource "aws_cloudwatch_log_group" "function" {
  name              = "/aws/lambda/dp-lab-api-fn"
  retention_in_days = 14
}

data "aws_iam_policy_document" "lambda_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "function" {
  name               = "dp-lab-api-fn-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_trust.json
}

data "aws_iam_policy_document" "function" {
  statement {
    sid       = "WriteOwnLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.function.arn}:*"]
  }

  statement {
    sid       = "ReadOneTable"
    actions   = ["dynamodb:GetItem"]
    resources = [aws_dynamodb_table.customers.arn]
  }

  statement {
    sid       = "ListInternalPrefixOnly"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.data.arn]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["internal/*"]
    }
  }

  statement {
    sid       = "ReadOneSecret"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_secretsmanager_secret.partner_api_key.arn]
  }

  statement {
    sid       = "ReadAppParams"
    actions   = ["ssm:GetParameter"]
    resources = ["arn:${local.partition}:ssm:${local.region}:${local.account_id}:parameter/dp-lab/app/*"]
  }

  statement {
    sid       = "DecryptSecretsKeyViaServices"
    actions   = ["kms:Decrypt"]
    resources = [aws_kms_key.this["secrets"].arn]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values = [
        "secretsmanager.${local.region}.amazonaws.com",
        "ssm.${local.region}.amazonaws.com",
      ]
    }
  }

  statement {
    sid       = "DecryptDbKeyViaDynamoDB"
    actions   = ["kms:Decrypt"]
    resources = [aws_kms_key.this["db"].arn]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["dynamodb.${local.region}.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy_attachment" "function_xray" {
  role       = aws_iam_role.function.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/AWSXRayDaemonWriteAccess"
}

resource "aws_iam_role_policy" "function" {
  name   = "dp-lab-api-least-privilege"
  role   = aws_iam_role.function.id
  policy = data.aws_iam_policy_document.function.json
}

resource "aws_lambda_function" "api" {
  function_name    = "dp-lab-api-fn"
  runtime          = "python3.12"
  handler          = "handler.lambda_handler"
  timeout          = 10
  memory_size      = 256
  role             = aws_iam_role.function.arn
  s3_bucket        = aws_s3_object.handler.bucket
  s3_key           = aws_s3_object.handler.key
  source_code_hash = data.archive_file.handler.output_base64sha256

  # X-Ray traces each request (well inside the free tier at lab volumes).
  tracing_config {
    mode = "Active"
  }

  logging_config {
    log_format = "Text"
    log_group  = aws_cloudwatch_log_group.function.name
  }

  # Names only - never secret values.
  environment {
    variables = {
      TABLE_NAME  = aws_dynamodb_table.customers.name
      BUCKET_NAME = aws_s3_bucket.data.id
      SECRET_ID   = aws_secretsmanager_secret.partner_api_key.arn
      PARAM_NAME  = aws_ssm_parameter.partner_endpoint.name
    }
  }

  depends_on = [aws_iam_role_policy.function, aws_iam_role_policy_attachment.function_xray]
}

# ---------------------------------------------------------------- Cognito
resource "aws_cognito_user_pool" "users" {
  name                     = "dp-lab-users"
  username_attributes      = ["email"]
  deletion_protection      = "INACTIVE"
  auto_verified_attributes = []

  admin_create_user_config {
    allow_admin_create_user_only = true
  }

  password_policy {
    minimum_length    = 12
    require_lowercase = true
    require_uppercase = true
    require_numbers   = true
    require_symbols   = true
  }
}

resource "aws_cognito_user_pool_client" "cli" {
  name                          = "dp-lab-cli"
  user_pool_id                  = aws_cognito_user_pool.users.id
  generate_secret               = false
  prevent_user_existence_errors = "ENABLED"
  explicit_auth_flows           = ["ALLOW_USER_PASSWORD_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]
  id_token_validity             = 60
  access_token_validity         = 60

  token_validity_units {
    id_token      = "minutes"
    access_token  = "minutes"
    refresh_token = "days"
  }
}

# Test user for the API tests and the demo. Its password is random and only kept in
# the encrypted Terraform state; scripts/get-token.sh uses it (via ~/.dp-lab/test-user.json).
resource "random_password" "test_user" {
  length           = 24
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
  min_special      = 2
  override_special = "!#%-_"
}

resource "aws_cognito_user" "tester" {
  user_pool_id   = aws_cognito_user_pool.users.id
  username       = "dp-lab-tester@example.com"
  password       = random_password.test_user.result
  message_action = "SUPPRESS"

  attributes = {
    email          = "dp-lab-tester@example.com"
    email_verified = "true"
  }
}

# ---------------------------------------------------------------- API Gateway
resource "aws_api_gateway_rest_api" "api" {
  name        = "dp-lab-api"
  description = "Demo API for the data protection project"

  endpoint_configuration {
    types = ["REGIONAL"]
  }
}

resource "aws_api_gateway_authorizer" "cognito" {
  name            = "dp-lab-cognito"
  rest_api_id     = aws_api_gateway_rest_api.api.id
  type            = "COGNITO_USER_POOLS"
  identity_source = "method.request.header.Authorization"
  provider_arns   = [aws_cognito_user_pool.users.arn]
}

resource "aws_api_gateway_resource" "customer" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_rest_api.api.root_resource_id
  path_part   = "customer"
}

resource "aws_api_gateway_method" "customer_get" {
  rest_api_id   = aws_api_gateway_rest_api.api.id
  resource_id   = aws_api_gateway_resource.customer.id
  http_method   = "GET"
  authorization = "COGNITO_USER_POOLS"
  authorizer_id = aws_api_gateway_authorizer.cognito.id
}

resource "aws_api_gateway_integration" "customer_get" {
  rest_api_id             = aws_api_gateway_rest_api.api.id
  resource_id             = aws_api_gateway_resource.customer.id
  http_method             = aws_api_gateway_method.customer_get.http_method
  type                    = "AWS_PROXY"
  integration_http_method = "POST"
  uri                     = aws_lambda_function.api.invoke_arn
}

resource "aws_lambda_permission" "api" {
  statement_id  = "AllowApiGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.api.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.api.execution_arn}/*/GET/customer"
}

# Regional REST APIs default to TLS_1_0. The AWS provider has no argument for the
# newer REST API security policies yet, so we set it with the AWS CLI. It re-runs
# whenever the API or the chosen policy changes.
resource "terraform_data" "api_security_policy" {
  triggers_replace = [aws_api_gateway_rest_api.api.id, var.api_security_policy]

  provisioner "local-exec" {
    command = <<-EOT
      aws apigateway update-rest-api --region ${local.region} \
        --rest-api-id ${aws_api_gateway_rest_api.api.id} \
        --patch-operations '[{"op":"replace","path":"/securityPolicy","value":"${var.api_security_policy}"},{"op":"replace","path":"/endpointAccessMode","value":"BASIC"}]' \
        > /dev/null
    EOT
  }
}

resource "aws_api_gateway_deployment" "api" {
  rest_api_id = aws_api_gateway_rest_api.api.id

  triggers = {
    redeploy = sha1(jsonencode([
      aws_api_gateway_resource.customer.id,
      aws_api_gateway_method.customer_get.id,
      aws_api_gateway_method.customer_get.authorizer_id,
      aws_api_gateway_integration.customer_get.id,
      terraform_data.api_security_policy.id,
    ]))
  }

  lifecycle {
    create_before_destroy = true
  }

  depends_on = [aws_api_gateway_integration.customer_get]
}

resource "aws_cloudwatch_log_group" "api_access" {
  name              = "/aws/apigateway/dp-lab-api"
  retention_in_days = 14
}

data "aws_iam_policy_document" "apigw_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["apigateway.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "apigw_cloudwatch" {
  name               = "dp-lab-apigw-cloudwatch"
  assume_role_policy = data.aws_iam_policy_document.apigw_trust.json
}

resource "aws_iam_role_policy_attachment" "apigw_cloudwatch" {
  role       = aws_iam_role.apigw_cloudwatch.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/service-role/AmazonAPIGatewayPushToCloudWatchLogs"
}

# Account-wide setting: API Gateway needs a role before any stage can write logs.
resource "aws_api_gateway_account" "this" {
  cloudwatch_role_arn = aws_iam_role.apigw_cloudwatch.arn
  depends_on          = [aws_iam_role_policy_attachment.apigw_cloudwatch]
}

resource "aws_api_gateway_stage" "prod" {
  rest_api_id   = aws_api_gateway_rest_api.api.id
  deployment_id = aws_api_gateway_deployment.api.id
  stage_name    = "prod"

  xray_tracing_enabled = true

  # Access logs only - no request/response bodies, so no customer data ends up in logs.
  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api_access.arn
    format = jsonencode({
      requestId = "$context.requestId"
      ip        = "$context.identity.sourceIp"
      time      = "$context.requestTime"
      method    = "$context.httpMethod"
      path      = "$context.resourcePath"
      status    = "$context.status"
      protocol  = "$context.protocol"
      user      = "$context.authorizer.claims.sub"
      waf       = "$context.waf.status"
    })
  }

  depends_on = [aws_api_gateway_account.this]
}

resource "aws_api_gateway_method_settings" "all" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  stage_name  = aws_api_gateway_stage.prod.stage_name
  method_path = "*/*"

  settings {
    throttling_rate_limit  = var.api_throttle_rate
    throttling_burst_limit = var.api_throttle_burst
    metrics_enabled        = true
    logging_level          = "ERROR" # execution logs for errors only - no request bodies
  }
}

# ---------------------------------------------------------------- WAF (optional)
resource "aws_wafv2_web_acl" "api" {
  count = var.enable_waf ? 1 : 0
  name  = "dp-lab-api-acl"
  scope = "REGIONAL"

  default_action {
    allow {}
  }

  rule {
    name     = "aws-common"
    priority = 1
    override_action {
      none {}
    }
    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesCommonRuleSet"
      }
    }
    visibility_config {
      sampled_requests_enabled   = true
      cloudwatch_metrics_enabled = true
      metric_name                = "aws-common"
    }
  }

  rule {
    name     = "aws-known-bad-inputs"
    priority = 2
    override_action {
      none {}
    }
    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesKnownBadInputsRuleSet"
      }
    }
    visibility_config {
      sampled_requests_enabled   = true
      cloudwatch_metrics_enabled = true
      metric_name                = "aws-known-bad-inputs"
    }
  }

  rule {
    name     = "rate-limit-per-ip"
    priority = 3
    action {
      block {}
    }
    statement {
      rate_based_statement {
        limit                 = 100
        evaluation_window_sec = 300
        aggregate_key_type    = "IP"
      }
    }
    visibility_config {
      sampled_requests_enabled   = true
      cloudwatch_metrics_enabled = true
      metric_name                = "rate-limit-per-ip"
    }
  }

  visibility_config {
    sampled_requests_enabled   = true
    cloudwatch_metrics_enabled = true
    metric_name                = "dp-lab-api-acl"
  }
}

resource "aws_wafv2_web_acl_association" "api" {
  count        = var.enable_waf ? 1 : 0
  resource_arn = aws_api_gateway_stage.prod.arn
  web_acl_arn  = aws_wafv2_web_acl.api[0].arn
}

# ---------------------------------------------------------------- cert expiry alert
resource "aws_cloudwatch_event_rule" "acm_expiry" {
  name        = "dp-lab-acm-expiry"
  description = "Alert when an ACM certificate is close to expiry"
  event_pattern = jsonencode({
    source        = ["aws.acm"]
    "detail-type" = ["ACM Certificate Approaching Expiration"]
  })
}

resource "aws_cloudwatch_event_target" "acm_expiry" {
  rule = aws_cloudwatch_event_rule.acm_expiry.name
  arn  = aws_sns_topic.alerts.arn
}
