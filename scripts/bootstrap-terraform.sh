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

# Provision the state bucket first, then the remaining bootstrap resources.

: "${DEPLOYMENT:?DEPLOYMENT is required}"
: "${TF_BACKEND_BUCKET:?TF_BACKEND_BUCKET is required}"
: "${TF_BACKEND_KEY:?TF_BACKEND_KEY is required}"
: "${TF_BACKEND_REGION:?TF_BACKEND_REGION is required}"
: "${TF_VAR_REGION:?TF_VAR_REGION is required}"
: "${TF_VAR_OWNER:?TF_VAR_OWNER is required}"
: "${TF_VAR_ENVIRONMENT:?TF_VAR_ENVIRONMENT is required}"
: "${TF_VAR_APPLICATION_NAME:?TF_VAR_APPLICATION_NAME is required}"
: "${TF_VAR_ECR_REPOSITORY_NAME:?TF_VAR_ECR_REPOSITORY_NAME is required}"

deployment=${DEPLOYMENT}
[[ $deployment =~ ^[a-zA-Z0-9_-]+$ ]] || { printf 'Invalid deployment name\n' >&2; exit 1; }

cd "$root/modules/bootstrap_state"
export TF_DATA_DIR="$root/modules/bootstrap_state/.terraform/$deployment"
terraform init -input=false

if state_output=$(terraform state list 2>&1); then
  state_resources=$state_output
else
  case $state_output in
    *'No state file was found'*) state_resources= ;;
    *)
      printf 'Unable to read bootstrap state bucket state (terraform state list failed)\n' >&2
      exit 1
      ;;
  esac
fi

resource_is_tracked() {
  [[ $'\n'"$state_resources"$'\n' == *$'\n'"$1"$'\n'* ]]
}

import_if_present() {
  local address=$1
  local import_id=$2
  local absent_pattern=$3
  local lookup_output
  shift 3

  resource_is_tracked "$address" && return 0

  if lookup_output=$("$@" 2>&1); then
    if [[ $lookup_output == None ]]; then
      printf 'No existing AWS configuration found for %s; Terraform will create it if required.\n' "$address"
      return 0
    fi
    printf 'Importing existing AWS resource: %s\n' "$address"
    terraform import -input=false \
      "-var=BACKEND_BUCKET=$TF_BACKEND_BUCKET" \
      "-var=REGION=$TF_BACKEND_REGION" \
      "$address" "$import_id"
    state_resources+=$'\n'"$address"
  elif [[ $lookup_output =~ $absent_pattern ]]; then
    printf 'No existing AWS resource found for %s; Terraform will create it if required.\n' "$address"
  else
    printf 'Unable to check AWS resource %s\n' "$address" >&2
    return 1
  fi
}

bucket_address=aws_s3_bucket.terraform_state
if resource_is_tracked "$bucket_address"; then
  bucket_exists=true
elif bucket_lookup=$(aws --profile deployment --region "$TF_BACKEND_REGION" s3api head-bucket --bucket "$TF_BACKEND_BUCKET" 2>&1); then
  bucket_exists=true
  printf 'Importing existing AWS resource: %s\n' "$bucket_address"
  terraform import -input=false \
    "-var=BACKEND_BUCKET=$TF_BACKEND_BUCKET" \
    "-var=REGION=$TF_BACKEND_REGION" \
    "$bucket_address" "$TF_BACKEND_BUCKET"
  state_resources+=$'\n'"$bucket_address"
else
  case $bucket_lookup in
    *404*|*NoSuchBucket*)
      bucket_exists=false
      printf 'No existing AWS resource found for %s; Terraform will create it if required.\n' "$bucket_address"
      ;;
    *)
      printf 'Unable to check AWS resource %s\n' "$bucket_address" >&2
      exit 1
      ;;
  esac
fi

if [[ $bucket_exists == true ]]; then
  import_if_present \
    aws_s3_bucket_versioning.enabled "$TF_BACKEND_BUCKET" '^$' \
    aws --profile deployment --region "$TF_BACKEND_REGION" s3api get-bucket-versioning \
    --bucket "$TF_BACKEND_BUCKET" --query Status --output text
  import_if_present \
    aws_s3_bucket_server_side_encryption_configuration.default "$TF_BACKEND_BUCKET" \
    'ServerSideEncryptionConfigurationNotFoundError' \
    aws --profile deployment --region "$TF_BACKEND_REGION" s3api get-bucket-encryption \
    --bucket "$TF_BACKEND_BUCKET"
  import_if_present \
    aws_s3_bucket_public_access_block.public_access "$TF_BACKEND_BUCKET" \
    'NoSuchPublicAccessBlockConfiguration' \
    aws --profile deployment --region "$TF_BACKEND_REGION" s3api get-public-access-block \
    --bucket "$TF_BACKEND_BUCKET"
fi

terraform apply \
  "-var=BACKEND_BUCKET=$TF_BACKEND_BUCKET" \
  "-var=REGION=$TF_BACKEND_REGION"

cd "$root/modules/bootstrap_resources"
export TF_DATA_DIR="$root/modules/bootstrap_resources/.terraform/$deployment"
terraform init -input=false \
  -backend-config="bucket=$TF_BACKEND_BUCKET" \
  -backend-config="key=${TF_BACKEND_KEY}.bootstrap" \
  -backend-config="region=$TF_BACKEND_REGION"

terraform apply
