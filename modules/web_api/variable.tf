variable "application_name" {
  description = "Application Name"
  type = string
}

variable "environment" {
  description = "Environment"
  type = string
}

variable "private" {
  description = "Whether the resources should be created in the private subnet"
  type = bool
  default = true
}

variable "region" {
  description = "AWS Region"
  type = string
}

variable "domain" {
  description = "Domain name"
  type = string
}

variable "subdomain" {
  description = "Subdomain"
  type = string
}

variable "public_subnet_ids" {
  description = "Public Subnet IDs"
  type = list(string)
}

variable "private_subnet_ids" {
  description = "Private Subnet IDs"
  type = list(string)
}

variable "private_route_table_ids" {
  description = "Private Route Table IDs"
  type = list(string)
}

variable "vpc_id" {
  description = "The ID of the VPC"
  type = string
}

variable "ecr_image_url" {
  description = "ECR Image URL"
  type = string
}

variable "cache_policy_id" {
  description = "Cloudfront Cache Policy ID"
  type = string
}

variable "origin_request_policy_id" {
  description = "Cloudfront Origin Request Policy ID"
  type = string
}
