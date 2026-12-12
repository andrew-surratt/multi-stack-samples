#!/usr/bin/env bash
set -euo pipefail

: "${AWS_REGION:?AWS_REGION is required}"
: "${ECR_REPO_NAME:?ECR_REPO_NAME is required}"
: "${TAG:?TAG is required}"

[[ $AWS_REGION =~ ^[a-z0-9-]+$ ]] || { printf 'Invalid AWS_REGION\n' >&2; exit 1; }
[[ $ECR_REPO_NAME =~ ^[a-z0-9]+([._-][a-z0-9]+)*$ ]] || { printf 'Invalid ECR_REPO_NAME\n' >&2; exit 1; }
[[ ${#ECR_REPO_NAME} -le 244 ]] || { printf 'ECR_REPO_NAME is too long\n' >&2; exit 1; }
[[ $TAG =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,127}$ ]] || { printf 'Invalid Docker tag\n' >&2; exit 1; }

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
account_id=$(aws sts get-caller-identity --region "$AWS_REGION" --query Account --output text)
[[ $account_id =~ ^[0-9]{12}$ ]] || { printf 'Could not determine a valid AWS account ID\n' >&2; exit 1; }

registry_suffix=amazonaws.com
if [[ $AWS_REGION == cn-* ]]; then
  registry_suffix=amazonaws.com.cn
fi
registry="${account_id}.dkr.ecr.${AWS_REGION}.${registry_suffix}"

aws ecr get-login-password --region "$AWS_REGION" |
  docker login --username AWS --password-stdin "$registry"

docker buildx build --platform linux/amd64 --provenance=false --push \
  --tag "$registry/api-${ECR_REPO_NAME}:${TAG}" "$root/modules/web_api"
#docker buildx build --platform linux/amd64 --provenance=false --push \
#  --tag "$registry/sqs-handler-${ECR_REPO_NAME}:${TAG}" "$root/modules/sqs_consumer"
