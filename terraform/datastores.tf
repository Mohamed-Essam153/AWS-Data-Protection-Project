# Week 2 - DynamoDB customers table on the DB key, and an optional small RDS
# PostgreSQL instance (encrypted, private, TLS forced, master password managed in
# Secrets Manager).

resource "aws_dynamodb_table" "customers" {
  name         = "dp-lab-customers"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "customerId"

  attribute {
    name = "customerId"
    type = "S"
  }

  # Encryption at rest is always on in DynamoDB; we choose our own key so we can see
  # and control its use.
  server_side_encryption {
    enabled     = true
    kms_key_arn = aws_kms_key.this["db"].arn
  }

  point_in_time_recovery {
    enabled = true
  }

  tags = {
    DataClassification = "Confidential"
  }
}

resource "aws_db_parameter_group" "postgres" {
  count       = var.enable_rds ? 1 : 0
  name        = "dp-lab-postgres17"
  family      = "postgres17"
  description = "dp-lab postgres - force TLS for every client connection"

  parameter {
    name  = "rds.force_ssl"
    value = "1"
  }
}

resource "aws_db_instance" "main" {
  count = var.enable_rds ? 1 : 0

  identifier        = "dp-lab-db"
  engine            = "postgres"
  engine_version    = var.rds_engine_version
  instance_class    = var.rds_instance_class
  allocated_storage = 20
  storage_type      = "gp3"

  username                      = "dpadmin"
  manage_master_user_password   = true # password lives in Secrets Manager, rotated by RDS
  master_user_secret_kms_key_id = aws_kms_key.this["secrets"].arn

  storage_encrypted = true
  kms_key_id        = aws_kms_key.this["db"].arn

  publicly_accessible      = false
  multi_az                 = false
  backup_retention_period  = 1
  deletion_protection      = false
  delete_automated_backups = true
  skip_final_snapshot      = true
  parameter_group_name     = aws_db_parameter_group.postgres[0].name

  tags = {
    DataClassification = "Confidential"
  }
}
