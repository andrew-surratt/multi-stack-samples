output "api_url" {
  value = aws_route53_record.route53_record.fqdn
}

output "security_group_id" {
  description = "ID of the ECS task security group"
  value       = module.ecs_service.security_group_id
}
