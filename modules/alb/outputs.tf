output "listener_arn" {
  description = "ARN of the shared HTTPS listener"
  value       = module.alb.listeners["https"].arn
}

output "security_group_id" {
  description = "ID of the shared ALB security group"
  value       = module.alb.security_group_id
}

output "arn" {
  description = "ARN of the shared ALB"
  value       = module.alb.arn
}

output "dns_name" {
  description = "DNS name of the shared ALB"
  value       = module.alb.dns_name
}

output "zone_id" {
  description = "Hosted zone ID of the shared ALB"
  value       = module.alb.zone_id
}