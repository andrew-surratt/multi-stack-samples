#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
env_file=${PROD_ENV_FILE:-"$root/.prod.env"}
if [[ -f $env_file ]]; then
  set -a
  source "$env_file"
  set +a
fi
source "$root/scripts/ecr-tag-ssm.sh"

: "${TF_VAR_REGION:?TF_VAR_REGION is required}"
: "${TF_VAR_OWNER:?TF_VAR_OWNER is required}"
: "${TF_VAR_ENVIRONMENT:?TF_VAR_ENVIRONMENT is required}"
: "${TF_VAR_APPLICATION_NAME:?TF_VAR_APPLICATION_NAME is required}"
: "${TF_VAR_DOMAIN:?TF_VAR_DOMAIN is required}"
: "${TF_VAR_ECR_REPOSITORY_NAME:?TF_VAR_ECR_REPOSITORY_NAME is required}"
TF_VAR_ECR_IMAGE_TAG=$(get_ecr_tag web_api "$TF_VAR_ENVIRONMENT" "$TF_VAR_REGION")
TF_VAR_SQS_CONSUMER_ECR_IMAGE_TAG=$(get_ecr_tag sqs_consumer "$TF_VAR_ENVIRONMENT" "$TF_VAR_REGION")
export TF_VAR_ECR_IMAGE_TAG TF_VAR_SQS_CONSUMER_ECR_IMAGE_TAG

cd "$root"
deployment=${DEPLOYMENT:-production}
"$root/scripts/init-terraform.sh"
export TF_DATA_DIR="$root/.terraform/$deployment"
terraform destroy
