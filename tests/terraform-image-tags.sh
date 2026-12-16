#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/elsewhere"

cat > "$tmp/bin/aws" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
printf 'aws %s\n' "$*" >> "$AWS_LOG"
if [[ ${1:-} != ssm || ${2:-} != get-parameter ]]; then
  printf 'Unexpected AWS command: %s\n' "$*" >&2
  exit 2
fi
parameter_name=
while [[ $# -gt 0 ]]; do
  if [[ $1 == --name ]]; then
    parameter_name=$2
    break
  fi
  shift
done
[[ ${AWS_FAIL_ON:-} != "$parameter_name" ]] || exit 25
case $parameter_name in
  /web_api/*/ecr_tag) printf '%s\n' "${SSM_WEB_API_TAG:-api-tag-1}" ;;
  /sqs_consumer/*/ecr_tag) printf '%s\n' "${SSM_SQS_CONSUMER_TAG:-sqs-tag-1}" ;;
  *) printf 'Unexpected SSM parameter: %s\n' "$parameter_name" >&2; exit 2 ;;
esac
STUB

cat > "$tmp/bin/terraform" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
printf 'TF_VAR_ECR_IMAGE_TAG=%s TF_VAR_SQS_CONSUMER_ECR_IMAGE_TAG=%s terraform' \
  "${TF_VAR_ECR_IMAGE_TAG:-}" "${TF_VAR_SQS_CONSUMER_ECR_IMAGE_TAG:-}" >> "$COMMAND_LOG"
for argument in "$@"; do
  printf ' <%s>' "$argument" >> "$COMMAND_LOG"
done
printf '\n' >> "$COMMAND_LOG"
case ${1:-} in
  plan)
    for argument in "$@"; do
      case $argument in -out=*) : > "${argument#-out=}" ;; esac
    done
    exit "${PLAN_STATUS:-2}"
    ;;
  apply) exit "${TERRAFORM_APPLY_STATUS:-0}" ;;
esac
STUB

chmod +x "$tmp/bin/aws" "$tmp/bin/terraform"
export PATH="$tmp/bin:$PATH"
export COMMAND_LOG="$tmp/terraform.log"
export AWS_LOG="$tmp/aws.log"
export PROD_ENV_FILE="$tmp/no-env"
export TF_BACKEND_BUCKET=app-state-bucket
export TF_BACKEND_KEY=sample/production.tfstate
export TF_BACKEND_REGION=us-east-1
export TF_VAR_REGION=us-east-1
export TF_VAR_OWNER=sample-owner
export TF_VAR_ENVIRONMENT=prod
export TF_VAR_APPLICATION_NAME=sample-app
export TF_VAR_DOMAIN=example.com
export TF_VAR_ECR_REPOSITORY_NAME=sample-repo
unset TAG

assert_contains() {
  [[ $1 == *"$2"* ]] || { printf 'Expected to find: %s\nIn: %s\n' "$2" "$1" >&2; exit 1; }
}

expect_failure() {
  expected_status=$1
  shift
  if "$@" >"$tmp/output.log" 2>&1; then
    status=0
  else
    status=$?
  fi
  [[ $status == "$expected_status" ]] || {
    printf 'Expected exit status %s, got %s:\n' "$expected_status" "$status" >&2
    cat "$tmp/output.log" >&2
    exit 1
  }
}

plan_file="$tmp/production.tfplan"
: > "$tmp/previous.tfplan"
: > "$tmp/previous.tfplan.ecr-tag"
: > "$COMMAND_LOG"
: > "$AWS_LOG"
if (cd "$tmp/elsewhere" && bash "$root/scripts/plan-terraform.sh" "$plan_file") >"$tmp/output.log" 2>&1; then
  status=0
else
  status=$?
fi
[[ $status == 2 ]] || { printf 'Expected plan status 2, got %s:\n' "$status" >&2; cat "$tmp/output.log" >&2; exit 1; }
[[ ! -e $tmp/previous.tfplan && ! -e $tmp/previous.tfplan.ecr-tag ]] || {
  printf 'Previous plan files were not removed\n' >&2
  exit 1
}
[[ -e $plan_file ]] || { printf 'New plan file was not created\n' >&2; exit 1; }
assert_contains "$(<"$AWS_LOG")" 'aws ssm get-parameter --name /web_api/prod/ecr_tag --query Parameter.Value --output text --region us-east-1'
assert_contains "$(<"$AWS_LOG")" 'aws ssm get-parameter --name /sqs_consumer/prod/ecr_tag --query Parameter.Value --output text --region us-east-1'
assert_contains "$(<"$COMMAND_LOG")" 'TF_VAR_ECR_IMAGE_TAG=api-tag-1 TF_VAR_SQS_CONSUMER_ECR_IMAGE_TAG=sqs-tag-1 terraform <plan>'
IFS=$'\t' read -r planned_web_api_tag planned_sqs_consumer_tag < "$plan_file.ecr-tag"
[[ $planned_web_api_tag == api-tag-1 && $planned_sqs_consumer_tag == sqs-tag-1 ]] || {
  printf 'Plan tag record did not contain both SSM tags\n' >&2
  exit 1
}

: > "$COMMAND_LOG"
: > "$AWS_LOG"
(cd "$tmp/elsewhere" && bash "$root/scripts/apply-terraform.sh" "$plan_file" 2 --approved)
assert_contains "$(<"$COMMAND_LOG")" 'TF_VAR_ECR_IMAGE_TAG=api-tag-1 TF_VAR_SQS_CONSUMER_ECR_IMAGE_TAG=sqs-tag-1 terraform <apply> <-input=false>'

export SSM_SQS_CONSUMER_TAG=sqs-tag-2
: > "$COMMAND_LOG"
expect_failure 1 bash "$root/scripts/apply-terraform.sh" "$plan_file" 2 --approved
assert_contains "$(<"$tmp/output.log")" 'sqs_consumer SSM tag does not match the tag used to create the plan'
[[ $(<"$COMMAND_LOG") != *'terraform <apply>'* ]] || { printf 'Applied a plan after its SSM tag changed\n' >&2; exit 1; }
unset SSM_SQS_CONSUMER_TAG

export AWS_FAIL_ON=/web_api/prod/ecr_tag
: > "$COMMAND_LOG"
expect_failure 1 bash "$root/scripts/plan-terraform.sh" "$tmp/failed.tfplan"
assert_contains "$(<"$tmp/output.log")" 'Unable to retrieve ECR tag from SSM parameter /web_api/prod/ecr_tag'
[[ ! -s $COMMAND_LOG ]] || { printf 'Terraform ran after an SSM lookup failed\n' >&2; exit 1; }

printf 'terraform image tag tests passed\n'