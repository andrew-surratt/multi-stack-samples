variable "application_name" {
  description = "Application Name"
  type        = string
}

variable "environment" {
  description = "Environment"
  type        = string
}

variable "region" {
  description = "AWS Region"
  type        = string
}

variable "ecr_image_url" {
  description = "ECR Image URL"
  type        = string
}

variable "events_table_name" {
  description = "Name of the shared DynamoDB events table"
  type        = string
}

variable "events_table_arn" {
  description = "ARN of the shared DynamoDB events table"
  type        = string
}
