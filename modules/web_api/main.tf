locals {
  task_desired_count      = 1
  container_port          = 80
  container_name          = "web-api-${var.application_name}-${var.environment}"
  task_iam_role_name      = "web-api-task-${var.application_name}-${var.environment}"
  task_exec_iam_role_name = "web-api-task-exec-${var.application_name}-${var.environment}"
  fq_domain               = "${var.subdomain}.${var.domain}"
  cf_origin_id            = "web-api-${var.application_name}-${var.environment}"
  cf_vpc_origin_id        = "vpc-web-api-${var.application_name}-${var.environment}"
  subnet_ids              = var.private ? var.private_subnet_ids : var.public_subnet_ids
}

data "aws_partition" "current" {}

data "aws_caller_identity" "current" {}

data "aws_acm_certificate" "acm_certificate" {
  domain      = var.domain
  statuses    = ["ISSUED"]
  types       = ["AMAZON_ISSUED"]
  most_recent = true
}

data "aws_route53_zone" "route53_hosted_zone" {
  name = var.domain
}

resource "aws_route53_record" "route53_record" {
  name    = local.fq_domain
  type    = "A"
  zone_id = data.aws_route53_zone.route53_hosted_zone.zone_id

  dynamic "alias" {
    for_each = var.private ? [1] : []
    content {
      name                   = aws_cloudfront_distribution.web_api[0].domain_name
      zone_id                = aws_cloudfront_distribution.web_api[0].hosted_zone_id
      evaluate_target_health = false
    }
  }

  dynamic "alias" {
    for_each = var.private ? [] : [1]
    content {
      name                   = var.alb_dns_name
      zone_id                = var.alb_zone_id
      evaluate_target_health = false
    }
  }
}

resource "aws_cloudfront_vpc_origin" "alb" {
  count = var.private ? 1 : 0
  vpc_origin_endpoint_config {
    name                   = local.cf_vpc_origin_id
    arn                    = var.alb_arn
    http_port              = 80
    https_port             = 443
    origin_protocol_policy = "https-only"

    origin_ssl_protocols {
      items = [
        "TLSv1.2"
      ]
      quantity = 1
    }
  }
}

resource "aws_cloudfront_distribution" "web_api" {
  count = var.private ? 1 : 0

  enabled         = true
  is_ipv6_enabled = true
  price_class     = "PriceClass_100"
  aliases = [
    local.fq_domain
  ]

  origin {
    domain_name = var.alb_dns_name
    origin_id   = local.cf_origin_id
    vpc_origin_config {
      vpc_origin_id = aws_cloudfront_vpc_origin.alb[0].id
    }
  }

  default_cache_behavior {
    allowed_methods          = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods           = ["GET", "HEAD"]
    target_origin_id         = local.cf_origin_id
    viewer_protocol_policy   = "redirect-to-https"
    cache_policy_id          = var.cache_policy_id
    origin_request_policy_id = var.origin_request_policy_id
  }

  viewer_certificate {
    acm_certificate_arn = data.aws_acm_certificate.acm_certificate.arn
    ssl_support_method  = "sni-only"
  }

  restrictions {
    geo_restriction {
      restriction_type = "whitelist"
      locations        = ["US"]
    }
  }
}

resource "aws_lb_target_group" "web_api" {
  vpc_id                            = var.vpc_id
  protocol                          = "HTTP"
  port                              = local.container_port
  target_type                       = "ip"
  deregistration_delay              = 5
  load_balancing_cross_zone_enabled = true

  health_check {
    enabled             = true
    healthy_threshold   = 5
    interval            = 30
    matcher             = "200"
    path                = "/"
    port                = "traffic-port"
    protocol            = "HTTP"
    timeout             = 5
    unhealthy_threshold = 2
  }

  tags = {
    terraform-aws-modules = "alb"
  }
}

resource "aws_lb_listener_rule" "web_api" {
  listener_arn = var.alb_listener_arn
  priority     = 50000

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web_api.arn
  }

  condition {
    path_pattern {
      values = ["/*"]
    }
  }
}

module "ecs_service" {
  source  = "terraform-aws-modules/ecs/aws//modules/service"
  version = "~> 6.10.0"

  depends_on = [aws_lb_listener_rule.web_api]

  name        = "web_api"
  cluster_arn = var.ecs_cluster_arn

  cpu                      = 256
  memory                   = 512
  desired_count            = local.task_desired_count
  enable_autoscaling       = true
  autoscaling_min_capacity = 1
  autoscaling_max_capacity = 2
  autoscaling_policies = {
    cpu = {
      policy_type = "TargetTrackingScaling"
      target_tracking_scaling_policy_configuration = {
        predefined_metric_specification = {
          predefined_metric_type = "ECSServiceAverageCPUUtilization"
        }
        target_value = 70
      }
    }
  }
  subnet_ids       = local.subnet_ids
  vpc_id           = var.vpc_id
  assign_public_ip = var.private ? false : true

  tasks_iam_role_name                = local.task_iam_role_name
  tasks_iam_role_use_name_prefix     = false
  task_exec_iam_role_name            = local.task_exec_iam_role_name
  task_exec_iam_role_use_name_prefix = false
  task_exec_iam_role_policies = {
    ecr_pull = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
  }

  load_balancer = {
    service = {
      target_group_arn = aws_lb_target_group.web_api.arn
      container_name   = local.container_name
      container_port   = local.container_port
    }
  }

  security_group_ingress_rules = {
    service_port = {
      description                  = "Service port"
      from_port                    = local.container_port
      ip_protocol                  = "tcp"
      referenced_security_group_id = var.alb_security_group_id
    }
  }

  security_group_egress_rules = {
    all = {
      ip_protocol = "-1"
      cidr_ipv4   = "0.0.0.0/0"
    }
  }

  container_definitions = {
    (local.container_name) = {
      image                     = var.ecr_image_url
      essential                 = true
      cpu                       = 256
      memory                    = 512
      memoryReservation         = 100
      readonlyRootFilesystem    = false
      enable_cloudwatch_logging = true

      environment = [{
        name  = "PORT"
        value = local.container_port
        }, {
        name  = "EVENTS_TABLE_NAME"
        value = var.events_table_name
        }, {
        name  = "AWS_REGION"
        value = var.region
        }, {
        name  = "DATABASE_HOST"
        value = var.database_host
        }, {
        name  = "DATABASE_PORT"
        value = tostring(var.database_port)
        }, {
        name  = "DATABASE_NAME"
        value = var.database_name
        }, {
        name  = "DATABASE_USERNAME"
        value = var.database_username
      }]

      portMappings = [
        {
          name          = local.container_name
          containerPort = local.container_port
          protocol      = "tcp"
        }
      ]
    }
  }
}

resource "aws_iam_role_policy" "events_table" {
  name = "web-api-events-${var.application_name}-${var.environment}"
  role = module.ecs_service.tasks_iam_role_name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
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
    }]
  })
}

resource "aws_iam_role_policy" "rds_connect" {
  name = "web-api-rds-connect-${var.application_name}-${var.environment}"
  role = module.ecs_service.tasks_iam_role_name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "rds-db:connect"
      Resource = "arn:${data.aws_partition.current.partition}:rds-db:${var.region}:${data.aws_caller_identity.current.account_id}:dbuser:${var.database_resource_id}/${var.database_username}"
    }]
  })
}

resource "aws_security_group" "vpc_endpoints" {
  count       = var.private ? 1 : 0
  name        = "vpc-endpoints-${var.application_name}-${var.environment}"
  description = "VPC Endpoint Security Group"
  vpc_id      = var.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "allow_tls_ipv4" {
  count             = var.private ? 1 : 0
  security_group_id = aws_security_group.vpc_endpoints[0].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_endpoint" "s3" {
  count             = var.private ? 1 : 0
  vpc_id            = var.vpc_id
  service_name      = "com.amazonaws.${var.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = var.private_route_table_ids

  tags = {
    Name = "s3-${var.application_name}-${var.environment}"
  }
}

resource "aws_vpc_endpoint" "ecr_dkr" {
  count               = var.private ? 1 : 0
  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${var.region}.ecr.dkr"
  vpc_endpoint_type   = "Interface"
  private_dns_enabled = true
  security_group_ids  = [aws_security_group.vpc_endpoints[0].id]
  subnet_ids          = [var.private_subnet_ids[0]]

  tags = {
    Name = "ecr-dkr-${var.application_name}-${var.environment}"
  }
}

resource "aws_vpc_endpoint" "ecr_api" {
  count               = var.private ? 1 : 0
  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${var.region}.ecr.api"
  vpc_endpoint_type   = "Interface"
  private_dns_enabled = true
  security_group_ids  = [aws_security_group.vpc_endpoints[0].id]
  subnet_ids          = [var.private_subnet_ids[0]]

  tags = {
    Name = "ecr-api-${var.application_name}-${var.environment}"
  }
}

resource "aws_vpc_endpoint" "logs_api" {
  count               = var.private ? 1 : 0
  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${var.region}.logs"
  vpc_endpoint_type   = "Interface"
  private_dns_enabled = true
  security_group_ids  = [aws_security_group.vpc_endpoints[0].id]
  subnet_ids          = [var.private_subnet_ids[0]]

  tags = {
    Name = "logs-${var.application_name}-${var.environment}"
  }
}
