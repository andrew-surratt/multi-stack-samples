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

: "${DEPLOYMENT:?DEPLOYMENT is required}"
: "${TF_BACKEND_BUCKET:?TF_BACKEND_BUCKET is required}"
: "${TF_BACKEND_KEY:?TF_BACKEND_KEY is required}"
: "${TF_BACKEND_REGION:?TF_BACKEND_REGION is required}"

cd "$root"
deployment=${DEPLOYMENT}
[[ $deployment =~ ^[a-zA-Z0-9_-]+$ ]] || { printf 'Invalid deployment name\n' >&2; exit 1; }
export TF_DATA_DIR="$root/.terraform/$deployment"
terraform init -input=false \
  -backend-config="bucket=$TF_BACKEND_BUCKET" \
  -backend-config="key=$TF_BACKEND_KEY" \
  -backend-config="region=$TF_BACKEND_REGION"
