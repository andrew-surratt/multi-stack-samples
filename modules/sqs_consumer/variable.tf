variable "application_name" {
  description = "Application Name"
  type = string
}

variable "environment" {
  description = "Environment"
  type = string
}

variable "region" {
  description = "AWS Region"
  type = string
}

variable "ecr_image_url" {
  description = "ECR Image URL"
  type = string
}
