output "security_group_id" {
  description = "ID of the RDS security group"
  value       = aws_security_group.this.id
}

output "endpoint" {
  description = "Hostname of the RDS instance"
  value       = module.rds.db_instance_address
}

output "port" {
  description = "Port of the RDS instance"
  value       = module.rds.db_instance_port
}

output "database_name" {
  description = "Name of the database on the RDS instance"
  value       = module.rds.db_instance_name
}

output "resource_id" {
  description = "RDS resource ID used to scope IAM database authentication"
  value       = module.rds.db_instance_resource_id
}

output "master_user_secret_arn" {
  description = "ARN of the RDS-managed master user secret; do not expose this to application tasks"
  value       = module.rds.db_instance_master_user_secret_arn
}