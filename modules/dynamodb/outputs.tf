output "table_name" {
  description = "Name of the DynamoDB table"
  value       = var.table_name
}

output "table_id" {
  description = "ID of the DynamoDB table"
  value       = module.dynamodb_table.dynamodb_table_id
}

output "table_arn" {
  description = "ARN of the DynamoDB table"
  value       = module.dynamodb_table.dynamodb_table_arn
}

output "table_stream_arn" {
  description = "ARN of the DynamoDB stream, or an empty string when streams are disabled"
  value       = module.dynamodb_table.dynamodb_table_stream_arn
}

output "table_stream_label" {
  description = "Timestamp label of the DynamoDB stream"
  value       = module.dynamodb_table.dynamodb_table_stream_label
}