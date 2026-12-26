output "cluster_arn" {
  description = "ARN of the shared ECS cluster"
  value       = module.cluster.arn
}

output "cluster_name" {
  description = "Name of the shared ECS cluster"
  value       = module.cluster.name
}