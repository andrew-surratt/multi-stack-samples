locals {
  cluster_name = "web-api-cluster-${var.application_name}-${var.environment}"
}

resource "aws_iam_service_linked_role" "ecs" {
  aws_service_name = "ecs.amazonaws.com"
}

module "cluster" {
  source  = "terraform-aws-modules/ecs/aws//modules/cluster"
  version = "~> 6.10.0"

  depends_on = [aws_iam_service_linked_role.ecs]

  name = local.cluster_name

  default_capacity_provider_strategy = {
    FARGATE = {
      weight = 50
      base   = 20
    }
    FARGATE_SPOT = {
      weight = 50
    }
  }
}