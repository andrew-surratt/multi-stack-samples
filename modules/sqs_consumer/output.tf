output "sqs_queue_url" {
  value = aws_sqs_queue.app_updates_queue.url
}
