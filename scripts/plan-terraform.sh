#!/usr/bin/env bash
set -euo pipefail
set +x

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
env_file=${PROD_ENV_FILE:-"$root/.prod.env"}
if [[ -f $env_file ]]; then
  set -a
  source "$env_file"
  set +a
fi
unset TF_LOG TF_LOG_PATH TF_LOG_CORE TF_LOG_PROVIDER
source "$root/scripts/ecr-tag-ssm.sh"

: "${DEPLOYMENT:?DEPLOYMENT is required}"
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
deployment=${DEPLOYMENT}
plan=${1:?Usage: plan-terraform.sh PLAN_FILE}
[[ $plan = /* ]] || plan="$root/$plan"
tag_file="${plan}.ecr-tag"
plan_dir=${plan%/*}
for previous_plan in "$plan_dir"/*.tfplan; do
  [[ -e $previous_plan ]] || continue
  rm -f -- "$previous_plan" "$previous_plan.ecr-tag"
done
rm -f -- "$plan" "$tag_file"
trap 'rm -f -- "$plan" "$tag_file"' EXIT
"$root/scripts/init-terraform.sh"
export TF_DATA_DIR="$root/.terraform/$deployment"
terraform validate
set +e
terraform plan -input=false -out="$plan" -detailed-exitcode
status=$?
set -e
case $status in
  0|2)
    terraform show -no-color "$plan"
    printf '%s\t%s\n' "$TF_VAR_ECR_IMAGE_TAG" "$TF_VAR_SQS_CONSUMER_ECR_IMAGE_TAG" > "$tag_file"
    trap - EXIT
    exit "$status"
    ;;
  *) exit "$status" ;;
esac
