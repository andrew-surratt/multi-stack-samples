variable "application_name" {
  description = "Application Name"
  type        = string
}

variable "environment" {
  description = "Environment"
  type        = string
}

variable "domain" {
  description = "Domain name for the HTTPS listener certificate"
  type        = string
}

variable "private" {
  description = "Whether the load balancer is internal and uses private subnets"
  type        = bool
}

variable "public_subnet_ids" {
  description = "Public subnet IDs"
  type        = list(string)
}

variable "private_subnet_ids" {
  description = "Private subnet IDs"
  type        = list(string)
}

variable "vpc_id" {
  description = "ID of the VPC containing the load balancer"
  type        = string
}