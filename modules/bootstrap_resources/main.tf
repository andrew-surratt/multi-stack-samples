resource "aws_resourcegroups_group" "resource_group" {
  name        = "group-${var.APPLICATION_NAME}-${var.ENVIRONMENT}"
  description = "All resources for ${var.APPLICATION_NAME}-${var.ENVIRONMENT}"

  resource_query {
    query = jsonencode({
      ResourceTypeFilters = ["AWS::AllSupported"]
      TagFilters = [
        {
          Key    = "Application"
          Values = ["${var.APPLICATION_NAME}-${var.ENVIRONMENT}"]
        },
        {
          Key    = "Environment"
          Values = [var.ENVIRONMENT]
        }
      ]
    })
  }
}

module "ecr_api" {
  source          = "../ecr"
  repository_name = "api-${var.ECR_REPOSITORY_NAME}"
}

module "ecr_sqs_handler" {
  source          = "../ecr"
  repository_name = "sqs-handler-${var.ECR_REPOSITORY_NAME}"
}