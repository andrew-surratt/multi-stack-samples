locals {
  cluster_name = "web-api-cluster-${var.application_name}-${var.environment}"
}

resource "aws_iam_service_linked_role" "ecs" {
  aws_service_name = "ecs.amazonaws.com"
}

module "cluster" {
  source  = "terraform-aws-modules/ecs/aws//modules/cluster"
  version = "~> 7.9.0"

  depends_on = [aws_iam_service_linked_role.ecs]

  name = local.cluster_name

  cluster_capacity_providers          = ["FARGATE", "FARGATE_SPOT"]
  disable_v7_default_name_description = true

  default_capacity_provider_strategy = {
    FARGATE = {
      weight = 50
      base   = 1
    }
    FARGATE_SPOT = {
      weight = 50
    }
  }
}
