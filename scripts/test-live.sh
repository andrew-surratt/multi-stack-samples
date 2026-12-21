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
: "${TF_VAR_REGION:?TF_VAR_REGION is required}"

cd "$root"
deployment=${DEPLOYMENT}
[[ $deployment =~ ^[a-zA-Z0-9_-]+$ ]] || { printf 'Invalid deployment name\n' >&2; exit 1; }
export TF_DATA_DIR="$root/.terraform/$deployment"

if ! "$root/scripts/init-terraform.sh"; then
  printf 'Unable to initialize the application Terraform backend\n' >&2
  exit 1
fi

required_output() {
  local name=$1 value
  if ! value=$(terraform output -raw "$name" 2>/dev/null) || [[ -z $value ]]; then
    printf 'Required Terraform output "%s" is unavailable; apply the updated application configuration first\n' "$name" >&2
    return 1
  fi
  printf '%s' "$value"
}

if ! deployed_account=$(required_output aws_account_id); then
  exit 1
fi
if ! deployed_region=$(required_output aws_region); then
  exit 1
fi
if ! api_url=$(required_output api_url); then
  exit 1
fi

if [[ $TF_VAR_REGION != "$deployed_region" ]]; then
  printf 'Configured region %s does not match deployed region %s\n' "$TF_VAR_REGION" "$deployed_region" >&2
  exit 1
fi

if ! caller_account=$(aws sts get-caller-identity \
  --query Account --output text --region "$deployed_region" 2>/dev/null); then
  printf 'Unable to verify the current AWS account\n' >&2
  exit 1
fi
if [[ $caller_account != "$deployed_account" ]]; then
  printf 'Current AWS account %s does not match deployed account %s\n' "$caller_account" "$deployed_account" >&2
  exit 1
fi

export LIVE_TEST_REGION="$deployed_region"
export LIVE_TEST_API_URL="$api_url"
printf 'Verified AWS account %s and region %s\n' "$deployed_account" "$deployed_region"

failed=0
for check in \
  "$root/modules/web_api/test-live.sh"; do
  name=${check#"$root/modules/"}
  name=${name%/test-live.sh}
  printf '\n== %s live check ==\n' "$name"
  if [[ ! -x $check ]]; then
    printf 'Required live check is missing or not executable: %s\n' "$check" >&2
    failed=1
  elif "$check"; then
    printf '%s live check passed\n' "$name"
  else
    status=$?
    printf '%s live check failed (exit %s)\n' "$name" "$status" >&2
    failed=1
  fi
done

if (( failed )); then
  printf '\nLive environment checks failed\n' >&2
  exit 1
fi

printf '\nAll live environment checks passed\n'
