locals {
  subnet_ids = var.private ? var.private_subnet_ids : var.public_subnet_ids
}

data "aws_acm_certificate" "acm_certificate" {
  domain      = var.domain
  statuses    = ["ISSUED"]
  types       = ["AMAZON_ISSUED"]
  most_recent = true
}

module "alb" {
  source  = "terraform-aws-modules/alb/aws"
  version = "~> 10.4.0"

  name                       = "web-api-${var.application_name}-${var.environment}"
  load_balancer_type         = "application"
  enable_deletion_protection = false

  vpc_id   = var.vpc_id
  subnets  = local.subnet_ids
  internal = var.private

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
    }
  }
}