variable "application_name" {
  description = "Application Name"
  type        = string
}

variable "region" {
  description = "AWS Region"
  type        = string
}

variable "environment" {
  description = "Environment"
  type        = string
}

variable "owner" {
  description = "Owner"
  type        = string
}

variable "tf_bucket" {
  description = "Terraform state bucket name"
  type        = string
}

variable "ecr_repository_name" {
  description = "ECR Repository Name"
  type        = string
}
