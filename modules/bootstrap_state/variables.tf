variable "APPLICATION_NAME" {
  description = "Application Name"
  type        = string
}

variable "REGION" {
  description = "AWS Region"
  type        = string
}

variable "ENVIRONMENT" {
  description = "Environment"
  type        = string
}

variable "OWNER" {
  description = "Owner"
  type        = string
  sensitive   = true
}

variable "BACKEND_BUCKET" {
  description = "Application Terraform state bucket name"
  type        = string
}