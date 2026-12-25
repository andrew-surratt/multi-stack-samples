# SQS Consumer

This module provisions a scheduled SQS-to-Lambda example. An EventBridge schedule publishes a message to SNS every 10 minutes; SNS forwards it to an SQS queue, which invokes the container-image Lambda. The handler logs received records and writes one `sqs_consumer` item with a UUIDv7 ID to the shared DynamoDB events table per invocation. Messages that fail processing are sent to a dead-letter queue after five receives.

## Use as a Terraform module

Build and publish the Lambda image from this directory, then pass its ECR image URI and the shared events table details to the module:

```hcl
module "sqs_consumer" {
  source = "./modules/sqs_consumer"

  application_name  = var.application_name
  environment       = var.environment
  region            = var.region
  ecr_image_url     = var.sqs_consumer_image
  events_table_name = module.events_table.table_name
  events_table_arn  = module.events_table.table_arn
}
```

All six arguments are required. The module exports `sqs_queue_url`, `sqs_dead_letter_queue_url`, and `sqs_dead_letter_queue_arn`.

## Local development

Local tests use Python 3.15 with `uv` 0.14.0 and `just` 1.59.0. From this directory, install dependencies and run the unit tests with `just`:

```bash
just install
just test
```