output "sqs_queue_url" {
  value = aws_sqs_queue.app_updates_queue.url
}

output "sqs_dead_letter_queue_url" {
  value = aws_sqs_queue.app_updates_dead_letter_queue.url
}

output "sqs_dead_letter_queue_arn" {
  value = aws_sqs_queue.app_updates_dead_letter_queue.arn
}
