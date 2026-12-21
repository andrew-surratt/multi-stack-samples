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
source "$root/scripts/ecr-tag-ssm.sh"

: "${TF_VAR_REGION:?TF_VAR_REGION is required}"
: "${TF_VAR_ECR_REPOSITORY_NAME:?TF_VAR_ECR_REPOSITORY_NAME is required}"
: "${TF_VAR_ENVIRONMENT:?TF_VAR_ENVIRONMENT is required}"
: "${TAG:?TAG is required}"

[[ $TF_VAR_REGION =~ ^[a-z0-9-]+$ ]] || { printf 'Invalid TF_VAR_REGION\n' >&2; exit 1; }
[[ $TF_VAR_ENVIRONMENT =~ ^[A-Za-z0-9_.-]+$ ]] || { printf 'Invalid TF_VAR_ENVIRONMENT\n' >&2; exit 1; }
[[ $TF_VAR_ECR_REPOSITORY_NAME =~ ^[a-z0-9]+([._-][a-z0-9]+)*$ ]] || { printf 'Invalid TF_VAR_ECR_REPOSITORY_NAME\n' >&2; exit 1; }
[[ ${#TF_VAR_ECR_REPOSITORY_NAME} -le 244 ]] || { printf 'TF_VAR_ECR_REPOSITORY_NAME is too long\n' >&2; exit 1; }
[[ $TAG =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,127}$ ]] || { printf 'Invalid Docker tag\n' >&2; exit 1; }

if ! account_id=$(aws sts get-caller-identity --region "$TF_VAR_REGION" --query Account --output text 2>/dev/null); then
  printf 'Unable to determine the AWS account ID\n' >&2
  exit 1
fi
[[ $account_id =~ ^[0-9]{12}$ ]] || { printf 'Could not determine a valid AWS account ID\n' >&2; exit 1; }

registry_suffix=amazonaws.com
if [[ $TF_VAR_REGION == cn-* ]]; then
  registry_suffix=amazonaws.com.cn
fi
registry="${account_id}.dkr.ecr.${TF_VAR_REGION}.${registry_suffix}"

if aws ecr get-login-password --region "$TF_VAR_REGION" 2>/dev/null |
  docker login --username AWS --password-stdin "$registry" 2>/dev/null; then
  :
else
  status=$?
  printf 'Unable to authenticate with ECR\n' >&2
  exit "$status"
fi

docker buildx build --platform linux/amd64 --provenance=false --push \
  --tag "$registry/api-${TF_VAR_ECR_REPOSITORY_NAME}:${TAG}" "$root/modules/web_api"
docker buildx build --platform linux/amd64 --provenance=false --push \
  --tag "$registry/sqs-handler-${TF_VAR_ECR_REPOSITORY_NAME}:${TAG}" "$root/modules/sqs_consumer"

put_ecr_tag web_api "$TF_VAR_ENVIRONMENT" "$TAG" "$TF_VAR_REGION"
put_ecr_tag sqs_consumer "$TF_VAR_ENVIRONMENT" "$TAG" "$TF_VAR_REGION"
