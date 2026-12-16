variable "application_name" {
  description = "Application Name"
  type        = string
}

variable "environment" {
  description = "Environment"
  type        = string
}

variable "private" {
  description = "Whether the resources should be created in the private subnet"
  type        = bool
  default     = true
}

variable "region" {
  description = "AWS Region"
  type        = string
}

variable "domain" {
  description = "Domain name"
  type        = string
}

variable "subdomain" {
  description = "Subdomain"
  type        = string
}

variable "public_subnet_ids" {
  description = "Public Subnet IDs"
  type        = list(string)
}

variable "private_subnet_ids" {
  description = "Private Subnet IDs"
  type        = list(string)
}

variable "private_route_table_ids" {
  description = "Private Route Table IDs"
  type        = list(string)
}

variable "vpc_id" {
  description = "The ID of the VPC"
  type        = string
}

variable "alb_listener_arn" {
  description = "ARN of the shared HTTPS ALB listener"
  type        = string
}

variable "alb_security_group_id" {
  description = "ID of the shared ALB security group"
  type        = string
}

variable "alb_arn" {
  description = "ARN of the shared ALB"
  type        = string
}

variable "alb_dns_name" {
  description = "DNS name of the shared ALB"
  type        = string
}

variable "alb_zone_id" {
  description = "Hosted zone ID of the shared ALB"
  type        = string
}

variable "ecs_cluster_arn" {
  description = "ARN of the shared ECS cluster"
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

variable "cache_policy_id" {
  description = "Cloudfront Cache Policy ID"
  type        = string
}

variable "origin_request_policy_id" {
  description = "Cloudfront Origin Request Policy ID"
  type        = string
}
