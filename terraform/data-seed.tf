# Fake data (never real data). scripts/terraform/deploy.sh runs tools/generate_fake_data.py
# first, so the CSV files exist before Terraform plans.
#
# Every object is classified three ways: prefix, DataClassification object tag, and
# the bucket's own DataClassification tag.

locals {
  notes_export_key = var.notes_export_remediated ? "restricted/notes-export.csv" : "internal/notes-export.csv"
  notes_export_cls = var.notes_export_remediated ? "Restricted" : "Internal"

  fake_objects = {
    products     = { file = "products.csv", key = "public/products.csv", cls = "Public", storage = "STANDARD" }
    staff        = { file = "staff-directory.csv", key = "internal/staff-directory.csv", cls = "Internal", storage = "STANDARD" }
    customers    = { file = "customers.csv", key = "confidential/customers.csv", cls = "Confidential", storage = "STANDARD" }
    payments     = { file = "payments.csv", key = "restricted/payments.csv", cls = "Restricted", storage = "STANDARD" }
    patients     = { file = "patients.csv", key = "restricted/patients.csv", cls = "Restricted", storage = "STANDARD" }
    patients_old = { file = "patients.csv", key = "archive/patients-2024.csv", cls = "Restricted", storage = "GLACIER_IR" }

    # The planted mistake: support notes with card numbers, labelled Internal. Macie
    # has to find it in Week 4. Set notes_export_remediated = true to apply the fix.
    notes = { file = "notes-export.csv", key = local.notes_export_key, cls = local.notes_export_cls, storage = "STANDARD" }
  }
}

resource "aws_s3_object" "fake" {
  for_each = local.fake_objects

  bucket        = aws_s3_bucket.data.id
  key           = each.value.key
  source        = "${var.data_dir}/${each.value.file}"
  source_hash   = filemd5("${var.data_dir}/${each.value.file}")
  content_type  = "text/csv"
  storage_class = each.value.storage
  # No server_side_encryption argument: the upload sends no header, so the bucket
  # default (SSE-KMS with dp-lab-s3) applies and the bucket policy allows it.

  tags = {
    DataClassification = each.value.cls
  }

  depends_on = [
    aws_s3_bucket_policy.data,
    aws_s3_bucket_server_side_encryption_configuration.data,
  ]
}

# ---------------------------------------------------------------- DynamoDB rows
resource "aws_dynamodb_table_item" "customers" {
  for_each = {
    "C-0001" = "gold"
    "C-0002" = "silver"
    "C-0003" = "silver"
  }

  table_name = aws_dynamodb_table.customers.name
  hash_key   = aws_dynamodb_table.customers.hash_key
  item = jsonencode({
    customerId = { S = each.key }
    tier       = { S = each.value }
    name       = { S = "Fake Customer ${substr(each.key, 5, 1)}" }
    email      = { S = "customer${substr(each.key, 5, 1)}@example.com" }
  })
}
