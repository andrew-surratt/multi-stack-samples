variable "application_name" {
  description = "Application name"
  type        = string
}

variable "environment" {
  description = "Deployment environment"
  type        = string
}

variable "region" {
  description = "AWS region"
  type        = string
}

variable "ecs_cluster_arn" {
  description = "ARN of the ECS cluster to run the bootstrap task in"
  type        = string
}

variable "public_subnet_ids" {
  description = "Public subnet IDs used to provide temporary outbound internet access to the bootstrap task"
  type        = list(string)
}

variable "security_group_id" {
  description = "Security group ID assigned to the bootstrap task"
  type        = string
}

variable "database_host" {
  description = "Hostname of the private PostgreSQL database"
  type        = string
}

variable "database_port" {
  description = "Port of the PostgreSQL database"
  type        = number
}

variable "database_name" {
  description = "Database name for which the IAM login receives CONNECT permission"
  type        = string
}

variable "database_username" {
  description = "PostgreSQL login created for the web API"
  type        = string
}

variable "database_resource_id" {
  description = "RDS resource ID used to scope the bootstrap task IAM database connection"
  type        = string
}

variable "master_user_secret_arn" {
  description = "ARN of the RDS-managed master user secret; used only by the bootstrap task"
  type        = string
}

variable "container_image" {
  description = "Web API container image containing the Drizzle migrations"
  type        = string
}

variable "ecr_repository_arn" {
  description = "ARN of the ECR repository containing the bootstrap container image"
  type        = string
}