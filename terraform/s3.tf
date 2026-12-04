# Week 1 - the data bucket (classified prefixes, SSE-KMS, versioning, access logs,
# lifecycle), its bucket policy, an analytics access point limited to internal/,
# account-level Block Public Access and IAM Access Analyzer.

# ---------------------------------------------------------------- account level
# No bucket in the account can go public, whatever its own settings say.
resource "aws_s3_account_public_access_block" "account" {
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_accessanalyzer_analyzer" "account" {
  count         = var.create_access_analyzer ? 1 : 0
  analyzer_name = "dp-lab-analyzer"
  type          = "ACCOUNT"
}

# ---------------------------------------------------------------- logs bucket
resource "aws_s3_bucket" "logs" {
  bucket        = "dp-lab-logs-${var.suffix}"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "logs" {
  bucket                  = aws_s3_bucket.logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "logs" {
  bucket = aws_s3_bucket.logs.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Server access log destinations only support SSE-S3, not SSE-KMS.
resource "aws_s3_bucket_server_side_encryption_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id
  rule {
    id     = "expire-access-logs"
    status = "Enabled"
    filter {}
    expiration {
      days = 90
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

data "aws_iam_policy_document" "logs_bucket" {
  statement {
    sid       = "S3ServerAccessLogs"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.logs.arn}/data-bucket/*"]
    principals {
      type        = "Service"
      identifiers = ["logging.s3.amazonaws.com"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:${local.partition}:s3:::dp-lab-data-${var.suffix}"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.logs.arn, "${aws_s3_bucket.logs.arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "logs" {
  bucket     = aws_s3_bucket.logs.id
  policy     = data.aws_iam_policy_document.logs_bucket.json
  depends_on = [aws_s3_bucket_public_access_block.logs]
}

# ---------------------------------------------------------------- data bucket
resource "aws_s3_bucket" "data" {
  bucket        = "dp-lab-data-${var.suffix}"
  force_destroy = true # lab only: lets teardown delete every version

  tags = {
    DataClassification = "Restricted" # highest level it holds
  }
}

resource "aws_s3_bucket_versioning" "data" {
  bucket = aws_s3_bucket.data.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "data" {
  bucket                  = aws_s3_bucket.data.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ACLs disabled: only policies grant access.
resource "aws_s3_bucket_ownership_controls" "data" {
  bucket = aws_s3_bucket.data.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "data" {
  bucket = aws_s3_bucket.data.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.this["s3"].arn
    }
    bucket_key_enabled = true # far fewer KMS calls
  }
}

resource "aws_s3_bucket_logging" "data" {
  bucket        = aws_s3_bucket.data.id
  target_bucket = aws_s3_bucket.logs.id
  target_prefix = "data-bucket/"
  depends_on    = [aws_s3_bucket_policy.logs]
}

resource "aws_s3_bucket_lifecycle_configuration" "data" {
  bucket     = aws_s3_bucket.data.id
  depends_on = [aws_s3_bucket_versioning.data]

  rule {
    id     = "archive-internal"
    status = "Enabled"
    filter {
      prefix = "internal/"
    }
    transition {
      days          = 30
      storage_class = "STANDARD_IA"
    }
    transition {
      days          = 90
      storage_class = "GLACIER"
    }
    expiration {
      days = 365
    }
  }

  # Data minimisation: GDPR Art. 5(1)(e), PCI DSS req. 3.2.
  rule {
    id     = "restricted-short-retention"
    status = "Enabled"
    filter {
      prefix = "restricted/"
    }
    transition {
      days          = 90
      storage_class = "GLACIER"
    }
    expiration {
      days = 180
    }
  }

  # Old restricted data is still Restricted.
  rule {
    id     = "archive-restricted-retention"
    status = "Enabled"
    filter {
      prefix = "archive/"
    }
    expiration {
      days = 180
    }
  }

  # So versioning doesn't quietly keep deleted data forever.
  rule {
    id     = "cleanup-old-versions-and-uploads"
    status = "Enabled"
    filter {}
    expiration {
      expired_object_delete_marker = true
    }
    noncurrent_version_expiration {
      noncurrent_days = 30
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

data "aws_iam_policy_document" "data_bucket" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.data.arn, "${aws_s3_bucket.data.arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }

  statement {
    sid       = "DenyOldTLS"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.data.arn, "${aws_s3_bucket.data.arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "NumericLessThan"
      variable = "s3:TlsVersion"
      values   = ["1.2"]
    }
  }

  # Rejects uploads that explicitly ask for anything other than SSE-KMS. Uploads with
  # no header still go through and get the bucket default (SSE-KMS).
  statement {
    sid       = "DenyWrongEncryptionHeader"
    effect    = "Deny"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.data.arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "StringNotEquals"
      variable = "s3:x-amz-server-side-encryption"
      values   = ["aws:kms"]
    }
    condition {
      test     = "Null"
      variable = "s3:x-amz-server-side-encryption"
      values   = ["false"]
    }
  }

  # Lets access points owned by this account make the access decision. Principal "*"
  # (limited by s3:DataAccessPointAccount) is AWS's documented pattern; naming the
  # account root would also require each caller's IAM policy to allow the bucket object.
  statement {
    sid       = "DelegateToAccountAccessPoints"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.data.arn, "${aws_s3_bucket.data.arn}/*"]
    principals {
      type        = "AWS"
      identifiers = ["*"]
    }
    condition {
      test     = "StringEquals"
      variable = "s3:DataAccessPointAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_s3_bucket_policy" "data" {
  bucket     = aws_s3_bucket.data.id
  policy     = data.aws_iam_policy_document.data_bucket.json
  depends_on = [aws_s3_bucket_public_access_block.data]
}

# ---------------------------------------------------------------- analytics access point
locals {
  access_point_name = "dp-lab-analytics-ap"
  access_point_arn  = "arn:${local.partition}:s3:${local.region}:${local.account_id}:accesspoint/${local.access_point_name}"
}

data "aws_iam_policy_document" "analytics_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = [local.account_root_arn]
    }
  }
}

resource "aws_iam_role" "analytics" {
  name               = "dp-lab-analytics-role"
  description        = "Test role for the analytics team - may read internal/ through the access point only"
  assume_role_policy = data.aws_iam_policy_document.analytics_trust.json
}

data "aws_iam_policy_document" "analytics" {
  # Same prefix as the access point policy. Within one account an IAM allow is
  # enough on its own, so this must not be wider (found by test T08).
  statement {
    sid       = "GetInternalViaAccessPoint"
    actions   = ["s3:GetObject"]
    resources = ["${local.access_point_arn}/object/internal/*"]
  }

  # Can only decrypt through S3, never directly on some stolen ciphertext.
  statement {
    sid       = "DecryptS3KeyThroughS3"
    actions   = ["kms:Decrypt"]
    resources = [aws_kms_key.this["s3"].arn]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["s3.${local.region}.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy" "analytics" {
  name   = "read-through-access-point"
  role   = aws_iam_role.analytics.id
  policy = data.aws_iam_policy_document.analytics.json
}

data "aws_iam_policy_document" "access_point" {
  statement {
    sid       = "AnalyticsReadInternalOnly"
    actions   = ["s3:GetObject"]
    resources = ["${local.access_point_arn}/object/internal/*"]
    principals {
      type        = "AWS"
      identifiers = [aws_iam_role.analytics.arn]
    }
  }
}

resource "aws_s3_access_point" "analytics" {
  name   = local.access_point_name
  bucket = aws_s3_bucket.data.id
  policy = data.aws_iam_policy_document.access_point.json

  public_access_block_configuration {
    block_public_acls       = true
    block_public_policy     = true
    ignore_public_acls      = true
    restrict_public_buckets = true
  }
}
