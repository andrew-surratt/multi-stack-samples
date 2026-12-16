#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/elsewhere"

cat > "$tmp/bin/aws" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
printf 'aws %s\n' "$*" >> "$COMMAND_LOG"

if [[ $1 == sts && $2 == get-caller-identity ]]; then
  [[ ${AWS_FAIL_ON:-} != sts ]] || exit 26
  printf '%s\n' "${AWS_ACCOUNT_ID_STUB:-123456789012}"
elif [[ $1 == ecr && $2 == get-login-password ]]; then
  [[ ${AWS_FAIL_ON:-} != ecr ]] || exit 25
  printf '%s\n' ecr-password
elif [[ $1 == ssm && $2 == put-parameter ]]; then
  [[ ${AWS_FAIL_ON:-} != ssm ]] || exit 27
else
  printf 'Unexpected AWS command: %s\n' "$*" >&2
  exit 2
fi
STUB

cat > "$tmp/bin/docker" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
printf 'docker' >> "$COMMAND_LOG"
for argument in "$@"; do
  printf ' %s' "$argument" >> "$COMMAND_LOG"
done
if [[ ${1:-} == login ]]; then
  password=''
  IFS= read -r password || true
  printf ' password=%s' "$password" >> "$COMMAND_LOG"
fi
printf '\n' >> "$COMMAND_LOG"

if [[ ${DOCKER_FAIL_ON:-} == build && ${1:-} == buildx ]]; then
  exit 23
fi
if [[ ${DOCKER_FAIL_ON:-} == sqs && ${1:-} == buildx && " $* " == *sqs-handler-* ]]; then
  exit 23
fi
if [[ ${DOCKER_FAIL_ON:-} == login && ${1:-} == login ]]; then
  exit 24
fi
STUB

chmod +x "$tmp/bin/aws" "$tmp/bin/docker"
export PATH="$tmp/bin:$PATH"
export COMMAND_LOG="$tmp/commands.log"
export PROD_ENV_FILE="$tmp/no-env"

export AWS_ACCOUNT_ID_STUB=123456789012
export TF_VAR_REGION=us-east-1
export TF_VAR_ECR_REPOSITORY_NAME=sample-repo
export TF_VAR_ENVIRONMENT=prod
export TAG=local-test-1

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

cat > "$tmp/example.env" <<'ENV'
TF_VAR_REGION=us-west-2
TF_VAR_ENVIRONMENT=staging
TF_VAR_ECR_REPOSITORY_NAME=example-repo
ENV

env -i "PATH=$PATH" "COMMAND_LOG=$COMMAND_LOG" "PROD_ENV_FILE=$tmp/example.env" \
  "AWS_ACCOUNT_ID_STUB=123456789012" "TAG=config-test-1" "$root/scripts/publish-images.sh"
commands=$(<"$COMMAND_LOG")
assert_contains "$commands" 'aws sts get-caller-identity --region us-west-2 --query Account --output text'
assert_contains "$commands" '123456789012.dkr.ecr.us-west-2.amazonaws.com/api-example-repo:config-test-1'
assert_contains "$commands" 'aws ssm put-parameter --name /web_api/staging/ecr_tag --type String --value config-test-1 --overwrite --region us-west-2'

: > "$COMMAND_LOG"
(cd "$tmp/elsewhere" && "$root/scripts/publish-images.sh")
commands=$(<"$COMMAND_LOG")
registry=123456789012.dkr.ecr.us-east-1.amazonaws.com
assert_contains "$commands" "aws sts get-caller-identity --region us-east-1 --query Account --output text"
assert_contains "$commands" "aws ecr get-login-password --region us-east-1"
assert_contains "$commands" "docker login --username AWS --password-stdin $registry password=ecr-password"
assert_contains "$commands" "docker buildx build --platform linux/amd64 --provenance=false --push --tag $registry/api-sample-repo:local-test-1 $root/modules/web_api"
assert_contains "$commands" "docker buildx build --platform linux/amd64 --provenance=false --push --tag $registry/sqs-handler-sample-repo:local-test-1 $root/modules/sqs_consumer"
assert_contains "$commands" 'aws ssm put-parameter --name /web_api/prod/ecr_tag --type String --value local-test-1 --overwrite --region us-east-1'
assert_contains "$commands" 'aws ssm put-parameter --name /sqs_consumer/prod/ecr_tag --type String --value local-test-1 --overwrite --region us-east-1'

export TF_VAR_REGION=cn-north-1
: > "$COMMAND_LOG"
(cd "$tmp/elsewhere" && "$root/scripts/publish-images.sh")
commands=$(<"$COMMAND_LOG")
assert_contains "$commands" '123456789012.dkr.ecr.cn-north-1.amazonaws.com.cn'

expect_failure 1 env -i "PATH=$PATH" "PROD_ENV_FILE=$tmp/no-env" "$root/scripts/publish-images.sh"
assert_contains "$(<"$tmp/output.log")" 'TF_VAR_REGION is required'

export TF_VAR_REGION=us-east-1
export TAG='invalid:tag'
: > "$COMMAND_LOG"
expect_failure 1 "$root/scripts/publish-images.sh"
assert_contains "$(<"$tmp/output.log")" 'Invalid Docker tag'
[[ ! -s $COMMAND_LOG ]] || { printf 'Commands ran for an invalid tag\n' >&2; exit 1; }

export TAG=local-test-1
export DOCKER_FAIL_ON=build
: > "$COMMAND_LOG"
expect_failure 23 "$root/scripts/publish-images.sh"
commands=$(<"$COMMAND_LOG")
[[ $commands != *'aws ssm put-parameter'* ]] || { printf 'Saved SSM tags after an image build failed\n' >&2; exit 1; }
unset DOCKER_FAIL_ON

export DOCKER_FAIL_ON=sqs
: > "$COMMAND_LOG"
expect_failure 23 "$root/scripts/publish-images.sh"
commands=$(<"$COMMAND_LOG")
assert_contains "$commands" 'docker buildx build --platform linux/amd64 --provenance=false --push --tag 123456789012.dkr.ecr.us-east-1.amazonaws.com/api-sample-repo:local-test-1'
assert_contains "$commands" 'docker buildx build --platform linux/amd64 --provenance=false --push --tag 123456789012.dkr.ecr.us-east-1.amazonaws.com/sqs-handler-sample-repo:local-test-1'
[[ $commands != *'aws ssm put-parameter'* ]] || { printf 'Saved SSM tags after the SQS image build failed\n' >&2; exit 1; }
unset DOCKER_FAIL_ON

export TF_VAR_ENVIRONMENT=bad/environment
: > "$COMMAND_LOG"
expect_failure 1 "$root/scripts/publish-images.sh"
assert_contains "$(<"$tmp/output.log")" 'Invalid TF_VAR_ENVIRONMENT'
[[ ! -s $COMMAND_LOG ]] || { printf 'Commands ran for an invalid environment name\n' >&2; exit 1; }
export TF_VAR_ENVIRONMENT=prod

export AWS_FAIL_ON=ssm
: > "$COMMAND_LOG"
expect_failure 27 "$root/scripts/publish-images.sh"
unset AWS_FAIL_ON

export AWS_FAIL_ON=ecr
: > "$COMMAND_LOG"
expect_failure 25 "$root/scripts/publish-images.sh"
unset AWS_FAIL_ON

export DOCKER_FAIL_ON=login
: > "$COMMAND_LOG"
expect_failure 24 "$root/scripts/publish-images.sh"
unset DOCKER_FAIL_ON

printf 'publish-images tests passed\n'