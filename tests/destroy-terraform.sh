#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/elsewhere"

cat > "$tmp/bin/terraform" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
printf 'TF_DATA_DIR=%s DEPLOYMENT=%s TF_VAR_REGION=%s TF_VAR_OWNER=%s TF_VAR_ENVIRONMENT=%s TF_VAR_APPLICATION_NAME=%s TF_VAR_DOMAIN=%s TF_VAR_ECR_REPOSITORY_NAME=%s\n' \
  "${TF_DATA_DIR:-}" "${DEPLOYMENT:-}" "${TF_VAR_REGION:-}" "${TF_VAR_OWNER:-}" \
  "${TF_VAR_ENVIRONMENT:-}" "${TF_VAR_APPLICATION_NAME:-}" "${TF_VAR_DOMAIN:-}" \
  "${TF_VAR_ECR_REPOSITORY_NAME:-}" >> "$COMMAND_LOG"
printf 'TF_VAR_ECR_IMAGE_TAG=%s TF_VAR_SQS_CONSUMER_ECR_IMAGE_TAG=%s\n' \
  "${TF_VAR_ECR_IMAGE_TAG:-}" "${TF_VAR_SQS_CONSUMER_ECR_IMAGE_TAG:-}" >> "$COMMAND_LOG"
printf 'terraform' >> "$COMMAND_LOG"
for argument in "$@"; do
  printf ' <%s>' "$argument" >> "$COMMAND_LOG"
done
printf '\n' >> "$COMMAND_LOG"
if [[ ${TERRAFORM_FAIL_ON:-} == ${1:-} ]]; then
  exit 31
fi
STUB

cat > "$tmp/bin/aws" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
printf 'aws %s\n' "$*" >> "$AWS_LOG"
if [[ ${1:-} == ssm && ${2:-} == get-parameter ]]; then
  case " $* " in
    *' /web_api/'*) printf '%s\n' "${SSM_WEB_API_TAG:-api-image}" ;;
    *' /sqs_consumer/'*) printf '%s\n' "${SSM_SQS_CONSUMER_TAG:-sqs-image}" ;;
    *) printf 'Unexpected SSM parameter: %s\n' "$*" >&2; exit 2 ;;
  esac
else
  printf 'Unexpected AWS command: %s\n' "$*" >&2
  exit 2
fi
STUB

chmod +x "$tmp/bin/terraform" "$tmp/bin/aws"
export PATH="$tmp/bin:$PATH"
export COMMAND_LOG="$tmp/commands.log"
export AWS_LOG="$tmp/aws.log"
export PROD_ENV_FILE="$tmp/no-env"
export TF_BACKEND_BUCKET=app-state-bucket
export TF_BACKEND_KEY=sample/production.tfstate
export TF_BACKEND_REGION=us-east-1
export TF_VAR_REGION=us-east-1
export TF_VAR_OWNER=sample-owner
export TF_VAR_ENVIRONMENT=production
export TF_VAR_APPLICATION_NAME=sample-app
export TF_VAR_DOMAIN=example.com
export TF_VAR_ECR_REPOSITORY_NAME=sample-repo
export SSM_WEB_API_TAG=api-image
export SSM_SQS_CONSUMER_TAG=sqs-image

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

cat > "$tmp/test.env" <<'ENV'
TF_BACKEND_BUCKET=env-state-bucket
TF_BACKEND_KEY=env/production.tfstate
TF_BACKEND_REGION=us-west-2
TF_VAR_REGION=us-west-2
TF_VAR_OWNER=env-owner
TF_VAR_ENVIRONMENT=env-production
TF_VAR_APPLICATION_NAME=env-app
TF_VAR_DOMAIN=env.example.com
TF_VAR_ECR_REPOSITORY_NAME=env-repo
ENV
: > "$COMMAND_LOG"
env -i "PATH=$PATH" "COMMAND_LOG=$COMMAND_LOG" "AWS_LOG=$AWS_LOG" "PROD_ENV_FILE=$tmp/test.env" \
  "SSM_WEB_API_TAG=env-api-image" "SSM_SQS_CONSUMER_TAG=env-sqs-image" "$root/scripts/destroy-terraform.sh"
commands=$(<"$COMMAND_LOG")
assert_contains "$commands" 'TF_VAR_REGION=us-west-2 TF_VAR_OWNER=env-owner TF_VAR_ENVIRONMENT=env-production TF_VAR_APPLICATION_NAME=env-app TF_VAR_DOMAIN=env.example.com TF_VAR_ECR_REPOSITORY_NAME=env-repo'
assert_contains "$commands" 'TF_VAR_ECR_IMAGE_TAG=env-api-image TF_VAR_SQS_CONSUMER_ECR_IMAGE_TAG=env-sqs-image'
assert_contains "$commands" 'terraform <init> <-input=false> <-backend-config=bucket=env-state-bucket> <-backend-config=key=env/production.tfstate> <-backend-config=region=us-west-2>'
assert_contains "$commands" 'terraform <destroy>'
assert_contains "$(<"$AWS_LOG")" 'aws ssm get-parameter --name /web_api/env-production/ecr_tag --query Parameter.Value --output text --region us-west-2'
assert_contains "$(<"$AWS_LOG")" 'aws ssm get-parameter --name /sqs_consumer/env-production/ecr_tag --query Parameter.Value --output text --region us-west-2'

unset DEPLOYMENT
: > "$COMMAND_LOG"
(cd "$tmp/elsewhere" && "$root/scripts/destroy-terraform.sh")
commands=$(<"$COMMAND_LOG")
assert_contains "$commands" "TF_DATA_DIR=$root/.terraform/production DEPLOYMENT= TF_VAR_REGION=us-east-1 TF_VAR_OWNER=sample-owner TF_VAR_ENVIRONMENT=production TF_VAR_APPLICATION_NAME=sample-app TF_VAR_DOMAIN=example.com TF_VAR_ECR_REPOSITORY_NAME=sample-repo"
assert_contains "$commands" 'TF_VAR_ECR_IMAGE_TAG=api-image TF_VAR_SQS_CONSUMER_ECR_IMAGE_TAG=sqs-image'
assert_contains "$commands" 'terraform <init> <-input=false> <-backend-config=bucket=app-state-bucket> <-backend-config=key=sample/production.tfstate> <-backend-config=region=us-east-1>'
assert_contains "$commands" 'terraform <destroy>'
destroy_command=$(printf '%s\n' "$commands" | sed -n '/^terraform <destroy>/p')
[[ $destroy_command == 'terraform <destroy>' ]] || { printf 'Unexpected destroy command: %s\n' "$destroy_command" >&2; exit 1; }

export DEPLOYMENT=staging
: > "$COMMAND_LOG"
(cd "$tmp/elsewhere" && "$root/scripts/destroy-terraform.sh")
commands=$(<"$COMMAND_LOG")
assert_contains "$commands" "TF_DATA_DIR=$root/.terraform/staging DEPLOYMENT=staging"

expect_failure 1 env -i "PATH=$PATH" "PROD_ENV_FILE=$tmp/no-env" "$root/scripts/destroy-terraform.sh"
assert_contains "$(<"$tmp/output.log")" 'TF_VAR_REGION is required'

unset TF_BACKEND_KEY
expect_failure 1 "$root/scripts/destroy-terraform.sh"
assert_contains "$(<"$tmp/output.log")" 'TF_BACKEND_KEY is required'
export TF_BACKEND_KEY=sample/production.tfstate

export DEPLOYMENT=invalid/name
: > "$COMMAND_LOG"
expect_failure 1 "$root/scripts/destroy-terraform.sh"
assert_contains "$(<"$tmp/output.log")" 'Invalid deployment name'
[[ ! -s $COMMAND_LOG ]] || { printf 'Terraform ran for an invalid deployment\n' >&2; exit 1; }

export DEPLOYMENT=production
export TERRAFORM_FAIL_ON=destroy
: > "$COMMAND_LOG"
expect_failure 31 "$root/scripts/destroy-terraform.sh"
unset TERRAFORM_FAIL_ON

printf 'destroy-terraform tests passed\n'