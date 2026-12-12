output "api_repository_url" {
  description = "URL of the API ECR repository"
  value       = module.ecr_api.ecr_repository_url
}

output "sqs_handler_repository_url" {
  description = "URL of the SQS handler ECR repository"
  value       = module.ecr_sqs_handler.ecr_repository_url
}