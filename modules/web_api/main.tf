locals {
  task_desired_count = 1
  container_port = 80
  ecs_cluster_name   = "web-api-cluster-${var.application_name}-${var.environment}"
  container_name = "web-api-${var.application_name}-${var.environment}"
  fq_domain = "${var.subdomain}.${var.domain}"
  cf_origin_id = "web-api-${var.application_name}-${var.environment}"
  cf_vpc_origin_id = "vpc-web-api-${var.application_name}-${var.environment}"
  subnet_ids = var.private ? var.private_subnet_ids : var.public_subnet_ids
}

data "aws_acm_certificate" "acm_certificate" {
  domain               = "*.${var.domain}"
  statuses = ["ISSUED"]
  types = ["AMAZON_ISSUED"]
}

data "aws_route53_zone" "route53_hosted_zone" {
  name = var.domain
}

resource "aws_route53_record" "route53_record" {
  name    = local.fq_domain
  type    = "A"
  zone_id = data.aws_route53_zone.route53_hosted_zone.zone_id

  dynamic "alias" {
    for_each = var.private ? [1]: []
    content {
      name                   = aws_cloudfront_distribution.web_api[0].domain_name
      zone_id                = aws_cloudfront_distribution.web_api[0].hosted_zone_id
      evaluate_target_health = false
    }
  }

  dynamic "alias" {
    for_each = var.private ? []: [1]
    content {
      name                   = module.alb.dns_name
      zone_id                = module.alb.zone_id
      evaluate_target_health = false
    }
  }
}

resource "aws_cloudfront_vpc_origin" "alb" {
  count = var.private ? 1 : 0
  vpc_origin_endpoint_config {
    name                   = local.cf_vpc_origin_id
    arn                    = module.alb.arn
    http_port              = 80
    https_port             = 443
    origin_protocol_policy = "https-only"

    origin_ssl_protocols {
      items    = [
        "TLSv1.2"
      ]
      quantity = 1
    }
  }
}

resource "aws_cloudfront_distribution" "web_api" {
  count = var.private ? 1 : 0

  enabled = true
  is_ipv6_enabled = true
  price_class     = "PriceClass_100"
  aliases = [
    local.fq_domain
  ]

  origin {
      domain_name = module.alb.dns_name
      origin_id   = local.cf_origin_id
      vpc_origin_config {
        vpc_origin_id = aws_cloudfront_vpc_origin.alb[0].id
      }
  }

  default_cache_behavior {
    allowed_methods  = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods   = ["GET", "HEAD"]
    target_origin_id = local.cf_origin_id
    viewer_protocol_policy = "redirect-to-https"
    cache_policy_id = var.cache_policy_id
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

module "alb" {
  source  = "terraform-aws-modules/alb/aws"
  version = "~> 10.4.0"

  name = "web-api-${var.application_name}-${var.environment}"

  load_balancer_type = "application"
  enable_deletion_protection = false

  vpc_id  = var.vpc_id
  subnets = local.subnet_ids
  internal = var.private

  # Security Group
  security_group_ingress_rules = {
    all_http = {
      from_port   = 80
      to_port     = 80
      ip_protocol = "tcp"
      cidr_ipv4   = "0.0.0.0/0"
    }
    https = {
      from_port   = 443
      to_port     = 443
      ip_protocol = "tcp"
      cidr_ipv4   = "0.0.0.0/0"
    }
  }
  security_group_egress_rules = {
    all = {
      ip_protocol = "-1"
      cidr_ipv4   = "0.0.0.0/0"
    }
  }

  listeners = {
    http = {
      port     = 80
      protocol = "HTTP"

      redirect = {
        port        = "443"
        protocol    = "HTTPS"
        status_code = "HTTP_301"
      }
    }
    https = {
      port            = 443
      protocol        = "HTTPS"
      certificate_arn = data.aws_acm_certificate.acm_certificate.arn

      fixed_response = {
        content_type = "text/plain"
        message_body = "404: Page not found"
        status_code  = "404"
      }

      rules = {
        production = {
          priority = 1
          actions = [
            {
              weighted_forward = {
                target_groups = [
                  {
                    target_group_key = "web_api"
                    weight           = 100
                  }
                ]
              }
            }
          ]
          conditions = [
            {
              path_pattern = {
                values = ["/*"]
              }
            }
          ]
        }
      }
    }
  }

  target_groups = {
    web_api = {
      backend_protocol                  = "HTTP"
      backend_port                      = local.container_port
      target_type                       = "ip"
      deregistration_delay              = 5
      load_balancing_cross_zone_enabled = true

      health_check = {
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

      # There's nothing to attach here in this definition. Instead,
      # ECS will attach the IPs of the tasks to this target group
      create_attachment = false
    }
  }
}

module "ecs" {
  source = "terraform-aws-modules/ecs/aws"
  version = "~> 6.10.0"

  depends_on = [module.alb]

  cluster_name = local.ecs_cluster_name

  task_exec_iam_role_name = "${var.application_name}-${var.environment}"
  task_exec_iam_role_use_name_prefix = true

  # Cluster capacity providers
  default_capacity_provider_strategy = {
    FARGATE = {
      weight = 50
      base   = 20
    }
    FARGATE_SPOT = {
      weight = 50
    }
  }

  services = {
    web_api = {
      cpu = 256
      memory = 512
      desired_count = local.task_desired_count
      subnet_ids = local.subnet_ids
      assign_public_ip = var.private ? false : true

      task_exec_iam_role_policies = {
        ecr_pull = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
      }

      load_balancer = {
        service = {
          target_group_arn = module.alb.target_groups["web_api"].arn
          container_name   = local.container_name
          container_port   = local.container_port
        }
      }

      security_group_ingress_rules = {
        service_port = {
          description                  = "Service port"
          from_port                    = local.container_port
          ip_protocol                  = "tcp"
          referenced_security_group_id = module.alb.security_group_id
        }
      }

      security_group_egress_rules = {
        all = {
          ip_protocol = "-1"
          cidr_ipv4   = "0.0.0.0/0"
        }
      }

      # Container definition(s)
      container_definitions = {
        (local.container_name) = {
          image     = var.ecr_image_url
          essential = true
          cpu = 256
          memory = 512
          memoryReservation = 100
          readonlyRootFilesystem = false
          enable_cloudwatch_logging = true

          environment = [{
            name = "PORT"
            value = local.container_port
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
  }
}

resource "aws_security_group" "vpc_endpoints" {
  count = var.private ? 1 : 0
  name = "vpc-endpoints-${var.application_name}-${var.environment}"
  description = "VPC Endpoint Security Group"
  vpc_id = var.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "allow_tls_ipv4" {
  count = var.private ? 1 : 0
  security_group_id = aws_security_group.vpc_endpoints[0].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_endpoint" "s3" {
  count = var.private ? 1 : 0
  vpc_id = var.vpc_id
  service_name = "com.amazonaws.${var.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids = var.private_route_table_ids

  tags = {
    Name = "s3-${var.application_name}-${var.environment}"
  }
}

resource "aws_vpc_endpoint" "ecr_dkr" {
  count = var.private ? 1 : 0
  vpc_id = var.vpc_id
  service_name = "com.amazonaws.${var.region}.ecr.dkr"
  vpc_endpoint_type = "Interface"
  private_dns_enabled = true
  security_group_ids = [aws_security_group.vpc_endpoints[0].id]
  subnet_ids = [var.private_subnet_ids[0]]

  tags = {
    Name = "ecr-dkr-${var.application_name}-${var.environment}"
  }
}

resource "aws_vpc_endpoint" "ecr_api" {
  count = var.private ? 1 : 0
  vpc_id = var.vpc_id
  service_name = "com.amazonaws.${var.region}.ecr.api"
  vpc_endpoint_type = "Interface"
  private_dns_enabled = true
  security_group_ids = [aws_security_group.vpc_endpoints[0].id]
  subnet_ids = [var.private_subnet_ids[0]]

  tags = {
    Name = "ecr-api-${var.application_name}-${var.environment}"
  }
}

resource "aws_vpc_endpoint" "logs_api" {
  count = var.private ? 1 : 0
  vpc_id = var.vpc_id
  service_name = "com.amazonaws.${var.region}.logs"
  vpc_endpoint_type = "Interface"
  private_dns_enabled = true
  security_group_ids = [aws_security_group.vpc_endpoints[0].id]
  subnet_ids = [var.private_subnet_ids[0]]

  tags = {
    Name = "logs-${var.application_name}-${var.environment}"
  }
}
