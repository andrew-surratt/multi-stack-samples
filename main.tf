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

module "rds" {
  count  = var.ENABLE_EPHEMERAL ? 1 : 0
  source = "./modules/rds"

  identifier      = "${lower(var.APPLICATION_NAME)}-${lower(var.ENVIRONMENT)}-db"
  vpc_id          = module.network.vpc_id
  subnet_ids      = module.network.private_subnet_ids
  database_name   = var.DATABASE_NAME
  master_username = var.DATABASE_MASTER_USERNAME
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

resource "aws_security_group" "database_bootstrap" {
  count       = var.ENABLE_EPHEMERAL ? 1 : 0
  name        = "database-bootstrap-${lower(var.APPLICATION_NAME)}-${lower(var.ENVIRONMENT)}"
  description = "Outbound-only security group for the RDS IAM user bootstrap task"
  vpc_id      = module.network.vpc_id

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_vpc_security_group_ingress_rule" "database_bootstrap_to_rds" {
  count = var.ENABLE_EPHEMERAL ? 1 : 0

  security_group_id            = module.rds[0].security_group_id
  referenced_security_group_id = aws_security_group.database_bootstrap[0].id
  ip_protocol                  = "tcp"
  from_port                    = module.rds[0].port
  to_port                      = module.rds[0].port
  description                  = "PostgreSQL access from the one-off IAM user bootstrap task"
}

module "database_bootstrap" {
  count  = var.ENABLE_EPHEMERAL ? 1 : 0
  source = "./modules/database_bootstrap"

  application_name       = var.APPLICATION_NAME
  environment            = var.ENVIRONMENT
  region                 = var.REGION
  ecs_cluster_arn        = module.ecs_cluster[0].cluster_arn
  public_subnet_ids      = module.network.public_subnet_ids
  security_group_id      = aws_security_group.database_bootstrap[0].id
  database_host          = module.rds[0].endpoint
  database_port          = module.rds[0].port
  database_name          = module.rds[0].database_name
  database_username      = var.DATABASE_IAM_USERNAME
  database_resource_id   = module.rds[0].resource_id
  master_user_secret_arn = module.rds[0].master_user_secret_arn
  container_image        = "${data.aws_ecr_repository.api.repository_url}:${var.ECR_IMAGE_TAG}"
  ecr_repository_arn     = data.aws_ecr_repository.api.arn

  depends_on = [
    module.rds,
    module.ecs_cluster,
    module.network,
    aws_vpc_security_group_ingress_rule.database_bootstrap_to_rds
  ]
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
  database_host            = module.rds[0].endpoint
  database_port            = module.rds[0].port
  database_name            = module.rds[0].database_name
  database_username        = var.DATABASE_IAM_USERNAME
  database_resource_id     = module.rds[0].resource_id
  cache_policy_id          = local.cf_caching_disabled_policy_id
  origin_request_policy_id = local.cf_origin_allviewer_policy_id
  depends_on               = [module.network, module.database_bootstrap]
}

resource "aws_vpc_security_group_ingress_rule" "web_api_to_rds" {
  count = var.ENABLE_EPHEMERAL ? 1 : 0

  security_group_id            = module.rds[0].security_group_id
  referenced_security_group_id = module.web_api[0].security_group_id
  ip_protocol                  = "tcp"
  from_port                    = module.rds[0].port
  to_port                      = module.rds[0].port
  description                  = "PostgreSQL access from web API tasks"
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
