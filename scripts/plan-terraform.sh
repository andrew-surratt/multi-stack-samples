#!/usr/bin/env bash
set -euo pipefail

: "${TF_VAR_region:?TF_VAR_region is required}"
: "${TF_VAR_owner:?TF_VAR_owner is required}"
: "${TF_VAR_environment:?TF_VAR_environment is required}"
: "${TF_VAR_application_name:?TF_VAR_application_name is required}"
: "${TF_VAR_domain:?TF_VAR_domain is required}"
: "${TF_VAR_ecr_repository_name:?TF_VAR_ecr_repository_name is required}"

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$root"
deployment=${DEPLOYMENT:-production}
plan=${1:?Usage: plan-terraform.sh PLAN_FILE}
[[ $plan = /* ]] || plan="$root/$plan"
rm -f -- "$plan"
trap 'rm -f -- "$plan"' EXIT
"$root/scripts/init-terraform.sh"
export TF_DATA_DIR="$root/.terraform/$deployment"
terraform validate
set +e
terraform plan -input=false -out="$plan" -detailed-exitcode
status=$?
set -e
case $status in
  0|2) terraform show -no-color "$plan"; trap - EXIT; exit "$status" ;;
  *) exit "$status" ;;
esac
