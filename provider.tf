provider "aws" {
  region = var.REGION

  default_tags {
    tags = {
      Application = "${var.APPLICATION_NAME}-${var.ENVIRONMENT}"
      Environment = var.ENVIRONMENT
      Owner       = var.OWNER
    }
  }
}

terraform {
  required_providers {
    aws = {
      version = "~> 6.61.0"
    }
  }

  required_version = "~> 1.15.8"

  backend "s3" {
    use_lockfile = true
  }
}
