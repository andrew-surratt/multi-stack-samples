#!/usr/bin/env bash
set -euo pipefail

# Run this only the first time initializing each environment

: "${TF_BACKEND_BUCKET:?TF_BACKEND_BUCKET is required}"
: "${TF_BACKEND_KEY:?TF_BACKEND_KEY is required}"
: "${TF_BACKEND_REGION:?TF_BACKEND_REGION is required}"
: "${TF_VAR_region:?TF_VAR_region is required}"
: "${TF_VAR_owner:?TF_VAR_owner is required}"
: "${TF_VAR_environment:?TF_VAR_environment is required}"
: "${TF_VAR_application_name:?TF_VAR_application_name is required}"
: "${TF_VAR_tf_bucket:?TF_VAR_tf_bucket is required}"
: "${TF_VAR_ecr_repository_name:?TF_VAR_ecr_repository_name is required}"

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$root/modules/bootstrap"
deployment=${DEPLOYMENT:-production}
[[ $deployment =~ ^[a-zA-Z0-9_-]+$ ]] || { printf 'Invalid deployment name\n' >&2; exit 1; }
export TF_DATA_DIR="$root/modules/bootstrap/.terraform/$deployment"

terraform init \
  -backend-config="bucket=$TF_BACKEND_BUCKET" \
  -backend-config="key=$TF_BACKEND_KEY" \
  -backend-config="region=$TF_BACKEND_REGION"

terraform apply
