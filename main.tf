locals {
  cf_caching_disabled_policy_id = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad"
  cf_origin_allviewer_policy_id = "216adef6-5c7f-47e4-b989-5492eafa07d3"
}

module "network" {
  source           = "./modules/network"
  environment      = var.ENVIRONMENT
  application_name = var.APPLICATION_NAME
}

module "events_table" {
  source     = "./modules/dynamodb"
  table_name = "events"
  hash_key   = "type"
  range_key  = "id"
  attributes = [
    { name = "type", type = "S" },
    { name = "id", type = "S" }
  ]
}

module "alb" {
  count  = var.ENABLE_EPHEMERAL ? 1 : 0
  source = "./modules/alb"

  application_name   = var.APPLICATION_NAME
  environment        = var.ENVIRONMENT
  domain             = var.DOMAIN
  private            = var.PRIVATE
  public_subnet_ids  = module.network.public_subnet_ids
  private_subnet_ids = module.network.private_subnet_ids
  vpc_id             = module.network.vpc_id

  depends_on = [module.network]
}

module "ecs_cluster" {
  count  = var.ENABLE_EPHEMERAL ? 1 : 0
  source = "./modules/ecs_cluster"

  application_name = var.APPLICATION_NAME
  environment      = var.ENVIRONMENT
}

data "aws_ecr_repository" "api" {
  name = "api-${var.ECR_REPOSITORY_NAME}"
}

module "web_api" {
  count                    = var.ENABLE_EPHEMERAL ? 1 : 0
  source                   = "./modules/web_api"
  environment              = var.ENVIRONMENT
  application_name         = var.APPLICATION_NAME
  region                   = var.REGION
  domain                   = var.DOMAIN
  subdomain                = "api"
  ecr_image_url            = "${data.aws_ecr_repository.api.repository_url}:${var.ECR_IMAGE_TAG}"
  private                  = var.PRIVATE
  public_subnet_ids        = module.network.public_subnet_ids
  private_subnet_ids       = module.network.private_subnet_ids
  private_route_table_ids  = module.network.private_route_table_ids
  vpc_id                   = module.network.vpc_id
  alb_listener_arn         = module.alb[0].listener_arn
  alb_security_group_id    = module.alb[0].security_group_id
  alb_arn                  = module.alb[0].arn
  alb_dns_name             = module.alb[0].dns_name
  alb_zone_id              = module.alb[0].zone_id
  ecs_cluster_arn          = module.ecs_cluster[0].cluster_arn
  events_table_name        = module.events_table.table_name
  events_table_arn         = module.events_table.table_arn
  cache_policy_id          = local.cf_caching_disabled_policy_id
  origin_request_policy_id = local.cf_origin_allviewer_policy_id
  depends_on               = [module.network]
}

data "aws_ecr_repository" "sqs_handler" {
  name = "sqs-handler-${var.ECR_REPOSITORY_NAME}"
}

module "sqs_consumer" {
  count             = var.ENABLE_EPHEMERAL ? 1 : 0
  source            = "./modules/sqs_consumer"
  environment       = var.ENVIRONMENT
  application_name  = var.APPLICATION_NAME
  region            = var.REGION
  ecr_image_url     = "${data.aws_ecr_repository.sqs_handler.repository_url}:${var.ECR_IMAGE_TAG}"
  events_table_name = module.events_table.table_name
  events_table_arn  = module.events_table.table_arn
  depends_on        = [module.network]
}
