terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.80.0, < 6.0.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # Remote state in the bucket made by terraform/bootstrap. The bucket name and
  # region are passed by scripts/terraform/deploy.sh (-backend-config), because backend
  # blocks can't use variables. use_lockfile = native S3 state locking (TF >= 1.10).
  backend "s3" {
    key          = "dp-lab/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = var.aws_region

  # Every resource gets these tags automatically (Week 0 tagging standard).
  default_tags {
    tags = {
      Owner       = var.owner
      Environment = "Lab"
      Project     = "DataProtection"
      ManagedBy   = "Terraform"
    }
  }
}
