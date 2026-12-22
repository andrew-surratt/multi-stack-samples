variable "APPLICATION_NAME" {
  description = "Application Name"
  type        = string
  default     = "management-platform"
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

variable "PRIVATE" {
  description = "Set to true to place resources in private subnets when possible (recommended); false to use public subnets (for development or testing)"
  type        = bool
  default     = true
}

variable "ENABLE_EPHEMERAL" {
  description = "Set to true to spin up ephemeral resources; false to tear them down"
  type        = bool
  default     = true
}

variable "DATABASE_NAME" {
  description = "Name of the PostgreSQL database"
  type        = string
  default     = "application"
}

variable "DATABASE_MASTER_USERNAME" {
  description = "RDS-managed master username"
  type        = string
  default     = "dbadmin"
}

variable "DATABASE_IAM_USERNAME" {
  description = "PostgreSQL login used by the web API with IAM database authentication"
  type        = string
  default     = "web_api"
}

variable "DOMAIN" {
  description = "Domain name"
  type        = string
}

variable "ECR_REPOSITORY_NAME" {
  description = "ECR Repository Name"
  type        = string
}

variable "ECR_IMAGE_TAG" {
  description = "Tag of the web API image to deploy"
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,127}$", var.ECR_IMAGE_TAG))
    error_message = "ECR_IMAGE_TAG must be a valid Docker image tag."
  }
}
