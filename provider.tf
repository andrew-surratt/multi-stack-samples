provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Application = "${var.application_name}-${var.environment}"
      Environment = var.environment
      Owner       = var.owner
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
