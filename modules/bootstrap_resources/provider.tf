provider "aws" {
  region  = var.REGION
  profile = "deployment"

  default_tags {
    tags = {
      Application = "${var.APPLICATION_NAME}-${var.ENVIRONMENT}"
      Environment = var.ENVIRONMENT
      Owner       = var.OWNER
    }
  }
}

terraform {
  backend "s3" {
    use_lockfile = true
  }

  required_providers {
    aws = {
      version = "~> 6.61.0"
    }
  }

  required_version = "~> 1.15.8"
}