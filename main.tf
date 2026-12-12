locals {
  cf_caching_disabled_policy_id  = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad"
  cf_origin_allviewer_policy_id  = "216adef6-5c7f-47e4-b989-5492eafa07d3"
}

module "network" {
  source           = "./modules/network"
  environment      = var.environment
  application_name = var.application_name
}

data "aws_ecr_repository" "api" {
  name = "api-${var.ecr_repository_name}"
}

module "web_api" {
  source                   = "./modules/web_api"
  environment              = var.environment
  application_name         = var.application_name
  region                   = var.region
  domain                   = var.domain
  subdomain                = "api"
  ecr_image_url            = "${data.aws_ecr_repository.api.repository_url}:latest"
  private                  = var.private
  public_subnet_ids        = module.network.public_subnet_ids
  private_subnet_ids       = module.network.private_subnet_ids
  private_route_table_ids  = module.network.private_route_table_ids
  vpc_id                   = module.network.vpc_id
  cache_policy_id          = local.cf_caching_disabled_policy_id
  origin_request_policy_id = local.cf_origin_allviewer_policy_id
  depends_on               = [module.network]
}

data "aws_ecr_repository" "sqs_handler" {
  name = "sqs-handler-${var.ecr_repository_name}"
}

