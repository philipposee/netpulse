terraform {
  required_version = ">= 1.11.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # bucket, region, encrypt and use_lockfile come from ../backend.hcl (local) or CI.
  backend "s3" {
    key = "app/terraform.tfstate"
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = var.project
      Layer     = "app"
      ManagedBy = "terraform"
    }
  }
}
