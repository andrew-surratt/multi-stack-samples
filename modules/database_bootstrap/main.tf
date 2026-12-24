locals {
  task_family    = "database-bootstrap-${var.application_name}-${var.environment}"
  container_name = "database-bootstrap"
  log_group_name = "/${var.application_name}/${var.environment}/database-bootstrap"
  task_def_name  = "${local.task_family}-task"
}

data "aws_partition" "current" {}

data "aws_caller_identity" "current" {}

resource "aws_cloudwatch_log_group" "this" {
  name              = local.log_group_name
  retention_in_days = 7
}

resource "aws_iam_role" "execution" {
  name = "database-bootstrap-exec-${var.application_name}-${var.environment}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "sts:AssumeRole"
      Principal = {
        Service = "ecs-tasks.amazonaws.com"
      }
    }]
  })
}

resource "aws_iam_role_policy" "execution" {
  name = "database-bootstrap-exec-${var.application_name}-${var.environment}"
  role = aws_iam_role.execution.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue"]
      Resource = var.master_user_secret_arn
      }, {
      Effect   = "Allow"
      Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
      Resource = "${aws_cloudwatch_log_group.this.arn}:*"
      }, {
      Effect   = "Allow"
      Action   = ["ecr:GetAuthorizationToken"]
      Resource = "*"
      }, {
      Effect = "Allow"
      Action = [
        "ecr:BatchCheckLayerAvailability",
        "ecr:GetDownloadUrlForLayer",
        "ecr:BatchGetImage"
      ]
      Resource = var.ecr_repository_arn
    }]
  })
}

resource "aws_iam_role" "task" {
  name = "database-bootstrap-task-${var.application_name}-${var.environment}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "sts:AssumeRole"
      Principal = {
        Service = "ecs-tasks.amazonaws.com"
      }
    }]
  })
}

resource "aws_iam_role_policy" "task_rds_connect" {
  name = "database-bootstrap-rds-connect-${var.application_name}-${var.environment}"
  role = aws_iam_role.task.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "rds-db:connect"
      Resource = "arn:${data.aws_partition.current.partition}:rds-db:${var.region}:${data.aws_caller_identity.current.account_id}:dbuser:${var.database_resource_id}/${var.database_username}"
    }]
  })
}

resource "aws_ecs_task_definition" "this" {
  family                   = local.task_family
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn

  container_definitions = jsonencode([{
    name      = local.container_name
    image     = var.container_image
    essential = true
    command   = ["sh", "-c", "npm run db:bootstrap && npm run db:migrate"]
    environment = [
      { name = "AWS_REGION", value = var.region },
      { name = "DATABASE_HOST", value = var.database_host },
      { name = "DATABASE_PORT", value = tostring(var.database_port) },
      { name = "DATABASE_NAME", value = var.database_name },
      { name = "DATABASE_USERNAME", value = var.database_username }
    ]
    secrets = [
      {
        name      = "PGUSER"
        valueFrom = "${var.master_user_secret_arn}:username::"
      },
      {
        name      = "PGPASSWORD"
        valueFrom = "${var.master_user_secret_arn}:password::"
      }
    ]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.this.name
        "awslogs-region"        = var.region
        "awslogs-stream-prefix" = "bootstrap"
      }
    }
  }])

  tags = {
    Name = local.task_def_name
  }
}

resource "terraform_data" "run" {
  input = aws_ecs_task_definition.this.arn

  triggers_replace = [
    aws_ecs_task_definition.this.arn,
    var.ecs_cluster_arn,
    var.database_host,
    var.database_name,
    var.database_username,
    var.database_resource_id,
    var.container_image,
    join(",", var.private_subnet_ids),
    var.security_group_id
  ]

  depends_on = [
    aws_iam_role_policy.execution,
    aws_iam_role_policy.task_rds_connect
  ]

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command = <<-EOT
      set -euo pipefail

      task_response="$(aws ecs run-task \
        --region "${var.region}" \
        --cluster "${var.ecs_cluster_arn}" \
        --task-definition "${aws_ecs_task_definition.this.arn}" \
        --launch-type FARGATE \
        --network-configuration '${jsonencode({
    awsvpcConfiguration = {
      subnets        = var.private_subnet_ids
      securityGroups = [var.security_group_id]
      assignPublicIp = "DISABLED"
    }
})}' \
        --output json)"

      task_arn="$(printf '%s' "$task_response" | python3 -c 'import json, sys; data = json.load(sys.stdin); print(data["tasks"][0]["taskArn"] if data.get("tasks") else "")')"
      if [ -z "$task_arn" ]; then
        failures="$(printf '%s' "$task_response" | python3 -c 'import json, sys; print(json.load(sys.stdin).get("failures", []))')"
        printf 'Failed to start database bootstrap task: %s\n' "$failures" >&2
        exit 1
      fi

      aws ecs wait tasks-stopped \
        --region "${var.region}" \
        --cluster "${var.ecs_cluster_arn}" \
        --tasks "$task_arn"

      task_result="$(aws ecs describe-tasks \
        --region "${var.region}" \
        --cluster "${var.ecs_cluster_arn}" \
        --tasks "$task_arn" \
        --output json)"
      exit_code="$(printf '%s' "$task_result" | python3 -c 'import json, sys; data = json.load(sys.stdin); containers = data["tasks"][0].get("containers", []); print(next((container.get("exitCode", "") for container in containers if container.get("name") == "database-bootstrap"), ""))')"
      if [ "$exit_code" != "0" ]; then
        diagnostic="$(printf '%s' "$task_result" | python3 -c 'import json, sys; task = json.load(sys.stdin)["tasks"][0]; print("stoppedReason=%s containers=%s" % (task.get("stoppedReason", ""), [(container.get("name"), container.get("reason")) for container in task.get("containers", [])]))')"
        printf 'Database bootstrap task failed (exit code: %s): %s\n' "$exit_code" "$diagnostic" >&2
        exit 1
      fi
    EOT
}
}