variable "application_name" {
  description = "Application Name"
  type = string
  default = "management-platform"
}

variable "region" {
  description = "AWS Region"
  type = string
}

variable "environment" {
  description = "Environment"
  type = string
}

variable "owner" {
  description = "Owner"
  type = string
}

variable "private" {
  description = "Whether the resources should be created in the private subnet"
  type = bool
  default = true
}

variable "domain" {
  description = "Domain name"
  type = string
}

variable "ecr_repository_name" {
  description = "ECR Repository Name"
  type = string
}
