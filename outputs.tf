data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

output "aws_account_id" {
  description = "AWS account containing the application deployment"
  value       = data.aws_caller_identity.current.account_id
}

output "aws_region" {
  description = "AWS region containing the application deployment"
  value       = data.aws_region.current.region
}

output "api_url" {
  description = "URL of the Web API"
  value       = var.ENABLE_EPHEMERAL ? module.web_api[0].api_url : null
}

output "database_endpoint" {
  description = "Hostname of the private PostgreSQL instance"
  value       = var.ENABLE_EPHEMERAL ? module.rds[0].endpoint : null
}

output "database_port" {
  description = "Port of the private PostgreSQL instance"
  value       = var.ENABLE_EPHEMERAL ? module.rds[0].port : null
}

output "database_name" {
  description = "Name of the PostgreSQL database"
  value       = var.ENABLE_EPHEMERAL ? module.rds[0].database_name : null
}

output "database_iam_username" {
  description = "PostgreSQL login configured for IAM database authentication"
  value       = var.ENABLE_EPHEMERAL ? var.DATABASE_IAM_USERNAME : null
}

output "database_resource_id" {
  description = "RDS resource ID used to scope IAM database authentication"
  value       = var.ENABLE_EPHEMERAL ? module.rds[0].resource_id : null
}

output "sqs_dead_letter_queue_url" {
  description = "URL of the SQS consumer dead-letter queue"
  value       = var.ENABLE_EPHEMERAL ? module.sqs_consumer[0].sqs_dead_letter_queue_url : null
}

output "sqs_dead_letter_queue_arn" {
  description = "ARN of the SQS consumer dead-letter queue"
  value       = var.ENABLE_EPHEMERAL ? module.sqs_consumer[0].sqs_dead_letter_queue_arn : null
}

output "network_vpc_id" {
  value = module.network.vpc_id
}

output "network_vpc_name" {
  value = module.network.vpc_name
}

output "network_vpc_cidr" {
  value = module.network.vpc_cidr
}

output "network_internet_gateway_id" {
  value = module.network.internet_gateway_id
}

output "network_public_subnet_ids" {
  value = module.network.public_subnet_ids
}

output "network_public_subnet_cidrs" {
  value = module.network.public_subnet_cidrs
}

output "network_private_subnet_ids" {
  value = module.network.private_subnet_ids
}

output "network_private_subnet_cidrs" {
  value = module.network.private_subnet_cidrs
}

output "network_availability_zones" {
  value = module.network.availability_zones
}

output "network_public_route_table_ids" {
  value = module.network.public_route_table_ids
}

output "network_private_route_table_ids" {
  value = module.network.private_route_table_ids
}
