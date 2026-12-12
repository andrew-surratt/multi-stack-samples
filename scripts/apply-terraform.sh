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
plan=${1:?Usage: terraform-apply.sh PLAN_FILE 0|2 [--approved]}
status=${2:?Usage: terraform-apply.sh PLAN_FILE 0|2 [--approved]}
[[ $status == 0 || $status == 2 ]] || { printf 'Invalid plan status\n' >&2; exit 1; }
[[ -f $plan ]] || { printf 'Plan file missing\n' >&2; exit 1; }
if [[ ${3:-} != --approved ]]; then
  printf 'Apply the reviewed plan (if changed)? Type yes to continue: '
  read -r answer
  [[ $answer == yes ]] || { printf 'Not approved\n' >&2; exit 1; }
fi
if [[ $status == 2 ]]; then
  "$root/scripts/init-terraform.sh"
  export TF_DATA_DIR="$root/.terraform/${DEPLOYMENT:-production}"
  terraform apply -input=false "$plan"
fi
