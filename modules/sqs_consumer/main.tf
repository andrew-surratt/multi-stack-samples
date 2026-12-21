locals {
  sqs_queue_name = "app-updates-queue-${var.application_name}-${var.environment}"
  sqs_dlq_name   = "app-updates-dlq-${var.application_name}-${var.environment}"
  sns_topic_name = "app-updates-${var.application_name}-${var.environment}"
}

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

resource "aws_iam_role" "event_bridge_role" {
  name = "event-bridge-${var.application_name}-${var.environment}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "scheduler.amazonaws.com"
      }
    }]
  })
}

resource "aws_iam_role_policy" "event_bridge_role_policy" {
  name = "event-bridge-${var.application_name}-${var.environment}"
  role = aws_iam_role.event_bridge_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      "Action" : [
        "sns:Publish"
      ],
      "Effect" : "Allow",
      "Resource" : "*"
    }]
  })
}

resource "aws_scheduler_schedule" "app_updates" {
  name       = "app-updates-${var.application_name}-${var.environment}"
  group_name = "default"

  flexible_time_window {
    mode = "OFF"
  }

  schedule_expression = "rate(10 minutes)"

  target {
    arn      = aws_sns_topic.app_updates.arn
    role_arn = aws_iam_role.event_bridge_role.arn

    input = jsonencode({
      MessageBody = "OK"
    })
  }
}

data "aws_iam_policy_document" "assume_sns" {
  statement {
    actions = ["sts:AssumeRole"]
    effect  = "Allow"
    principals {
      type        = "Service"
      identifiers = ["sns.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "sns_success" {
  name = "sns-success-${var.application_name}-${var.environment}"

  assume_role_policy = data.aws_iam_policy_document.assume_sns.json
}

resource "aws_iam_role_policy" "sns_success" {
  name = "sns-success-${var.application_name}-${var.environment}"
  role = aws_iam_role.sns_success.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      "Action" : [
        "logs:CreateLogGroup",
        "logs:CreateLogStream",
        "logs:PutLogEvents",
        "logs:PutMetricFilter",
        "logs:PutRetentionPolicy"
      ],
      "Effect" : "Allow",
      "Resource" : "*"
    }]
  })
}

resource "aws_iam_role" "sns_fail" {
  name = "sns-fail-${var.application_name}-${var.environment}"

  assume_role_policy = data.aws_iam_policy_document.assume_sns.json
}

resource "aws_iam_role_policy" "sns_fail" {
  name = "sns-fail-${var.application_name}-${var.environment}"
  role = aws_iam_role.sns_fail.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      "Action" : [
        "logs:CreateLogGroup",
        "logs:CreateLogStream",
        "logs:PutLogEvents",
        "logs:PutMetricFilter",
        "logs:PutRetentionPolicy"
      ],
      "Effect" : "Allow",
      "Resource" : "*"
    }]
  })
}

resource "aws_xray_resource_policy" "sns_active_tracing" {
  policy_name = "sns-active-tracing-${var.application_name}-${var.environment}"

  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "SNSAccess"
      Effect = "Allow"
      Principal = {
        Service = "sns.amazonaws.com"
      }
      Action = [
        "xray:PutTraceSegments",
        "xray:GetSamplingRules",
        "xray:GetSamplingTargets"
      ]
      Resource = "*"
      Condition = {
        StringEquals = {
          "aws:SourceAccount" = data.aws_caller_identity.current.account_id
        }
        StringLike = {
          "aws:SourceArn" = "arn:${data.aws_partition.current.partition}:sns:${var.region}:${data.aws_caller_identity.current.account_id}:${local.sns_topic_name}"
        }
      }
    }]
  })
}

resource "aws_sns_topic" "app_updates" {
  name           = local.sns_topic_name
  display_name   = "App Updates"
  tracing_config = "Active"

  sqs_success_feedback_sample_rate = 100
  sqs_success_feedback_role_arn    = aws_iam_role.sns_success.arn
  sqs_failure_feedback_role_arn    = aws_iam_role.sns_fail.arn

  depends_on = [aws_xray_resource_policy.sns_active_tracing]
}

resource "aws_sqs_queue" "app_updates_dead_letter_queue" {
  name                      = local.sqs_dlq_name
  message_retention_seconds = 1209600
}

resource "aws_sqs_queue" "app_updates_queue" {
  name   = local.sqs_queue_name
  policy = data.aws_iam_policy_document.sqs_queue_policy.json

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.app_updates_dead_letter_queue.arn
    maxReceiveCount     = 5
  })
}

resource "aws_sns_topic_subscription" "app_updates_sqs_target" {
  topic_arn = aws_sns_topic.app_updates.arn
  protocol  = "sqs"
  endpoint  = aws_sqs_queue.app_updates_queue.arn
}

data "aws_iam_policy_document" "sqs_queue_policy" {
  policy_id = "arn:aws:sqs:${var.region}:${data.aws_caller_identity.current.account_id}:${local.sqs_queue_name}/SQSDefaultPolicy"

  statement {
    sid    = "app_updates_sqs_target"
    effect = "Allow"

    principals {
      type        = "Service"
      identifiers = ["sns.amazonaws.com"]
    }

    actions = [
      "SQS:SendMessage",
    ]

    resources = [
      "arn:aws:sqs:${var.region}:${data.aws_caller_identity.current.account_id}:${local.sqs_queue_name}",
    ]

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"

      values = [
        aws_sns_topic.app_updates.arn,
      ]
    }
  }
}

resource "aws_iam_role" "lambda_exec_role" {
  name = "lambda-sqs-${var.application_name}-${var.environment}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "lambda.amazonaws.com"
      }
    }]
  })
}

resource "aws_iam_role_policy" "lambda_sqs_policy" {
  name = "lambda-sqs-${var.application_name}-${var.environment}"
  role = aws_iam_role.lambda_exec_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes"
        ]
        Resource = aws_sqs_queue.app_updates_queue.arn
      },
      {
        Effect = "Allow"
        Action = [
          "dynamodb:BatchGetItem",
          "dynamodb:BatchWriteItem",
          "dynamodb:DeleteItem",
          "dynamodb:GetItem",
          "dynamodb:PutItem",
          "dynamodb:Query",
          "dynamodb:Scan",
          "dynamodb:UpdateItem"
        ]
        Resource = var.events_table_arn
      },
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:*:*:*"
      },
      {
        Effect = "Allow"
        Action = [
          "xray:PutTraceSegments",
          "xray:PutTelemetryRecords"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_lambda_function" "sqs_handler" {
  function_name = "sqs-handler-${var.application_name}-${var.environment}"
  role          = aws_iam_role.lambda_exec_role.arn

  package_type = "Image"
  image_uri    = var.ecr_image_url

  timeout = 30

  tracing_config {
    mode = "Active"
  }

  environment {
    variables = {
      EVENTS_TABLE_NAME = var.events_table_name
    }
  }

  depends_on = [aws_iam_role_policy.lambda_sqs_policy]
}

resource "aws_lambda_event_source_mapping" "sqs_to_lambda" {
  event_source_arn = aws_sqs_queue.app_updates_queue.arn
  function_name    = aws_lambda_function.sqs_handler.arn
  batch_size       = 10
  enabled          = true
}
