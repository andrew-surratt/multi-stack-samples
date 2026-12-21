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

cd "$root"
plan=${1:?Usage: apply-terraform.sh PLAN_FILE 0|2 [--approved]}
status=${2:?Usage: apply-terraform.sh PLAN_FILE 0|2 [--approved]}
[[ $status == 0 || $status == 2 ]] || { printf 'Invalid plan status\n' >&2; exit 1; }
[[ -f $plan ]] || { printf 'Plan file missing\n' >&2; exit 1; }
if [[ $status == 2 ]]; then
  tag_file="${plan}.ecr-tag"
  [[ -f $tag_file ]] || { printf 'Plan tag record missing; create a fresh plan with scripts/plan-terraform.sh\n' >&2; exit 1; }
  IFS=$'\t' read -r planned_web_api_tag planned_sqs_consumer_tag < "$tag_file"
  [[ -n $planned_web_api_tag && -n $planned_sqs_consumer_tag ]] || {
    printf 'Plan tag record is invalid; create a fresh plan with scripts/plan-terraform.sh\n' >&2
    exit 1
  }
  TF_VAR_ECR_IMAGE_TAG=$(get_ecr_tag web_api "$TF_VAR_ENVIRONMENT" "$TF_VAR_REGION")
  TF_VAR_SQS_CONSUMER_ECR_IMAGE_TAG=$(get_ecr_tag sqs_consumer "$TF_VAR_ENVIRONMENT" "$TF_VAR_REGION")
  export TF_VAR_ECR_IMAGE_TAG TF_VAR_SQS_CONSUMER_ECR_IMAGE_TAG
  [[ $TF_VAR_ECR_IMAGE_TAG == "$planned_web_api_tag" ]] || {
    printf 'web_api SSM tag does not match the tag used to create the plan (%s)\n' "$planned_web_api_tag" >&2
    exit 1
  }
  [[ $TF_VAR_SQS_CONSUMER_ECR_IMAGE_TAG == "$planned_sqs_consumer_tag" ]] || {
    printf 'sqs_consumer SSM tag does not match the tag used to create the plan (%s)\n' "$planned_sqs_consumer_tag" >&2
    exit 1
  }
fi
if [[ ${3:-} != --approved ]]; then
  printf 'Apply the reviewed plan (if changed)? Type yes to continue: '
  read -r answer
  [[ $answer == yes ]] || { printf 'Not approved\n' >&2; exit 1; }
fi
if [[ $status == 2 ]]; then
  "$root/scripts/init-terraform.sh"
  export TF_DATA_DIR="$root/.terraform/${DEPLOYMENT}"
  terraform apply -input=false "$plan"
fi
