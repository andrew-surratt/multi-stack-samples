#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/elsewhere"

cat > "$tmp/bin/terraform" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
if [[ -n ${TF_LOG:-}${TF_LOG_PATH:-}${TF_LOG_CORE:-}${TF_LOG_PROVIDER:-} ]]; then
  printf 'Terraform trace logging remains enabled\n' >&2
  exit 97
fi
printf 'cwd=%s TF_DATA_DIR=%s terraform' "$PWD" "$TF_DATA_DIR" >> "$COMMAND_LOG"
for argument in "$@"; do
  printf ' <%s>' "$argument" >> "$COMMAND_LOG"
done
printf '\n' >> "$COMMAND_LOG"
if [[ ${1:-} == state && ${2:-} == list ]]; then
  if [[ ${TERRAFORM_STATE_ERROR:-false} == true ]]; then
    printf 'Error: local bootstrap state unavailable: %s\n' "${BOOTSTRAP_SECRET:-}" >&2
    exit 1
  fi
  if [[ ${TERRAFORM_STATE_MISSING:-false} == true ]]; then
    printf 'No state file was found! State management commands require a state file.\n' >&2
    exit 1
  fi
  printf '%s\n' "${TERRAFORM_STATE:-}"
fi
STUB

cat > "$tmp/bin/aws" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
printf 'aws' >> "$COMMAND_LOG"
for argument in "$@"; do
  printf ' <%s>' "$argument" >> "$COMMAND_LOG"
done
printf '\n' >> "$COMMAND_LOG"
case ${AWS_STUB_MODE:-present} in
  error)
    printf 'An error occurred (AccessDeniedException) during stubbed lookup: %s\n' "${BOOTSTRAP_SECRET:-}" >&2
    exit 254
    ;;
  absent)
    printf 'An error occurred (404) when calling the HeadBucket operation: Not Found\n' >&2
    exit 254
    ;;
esac
case " $* " in
  *' get-bucket-versioning '*)
    if [[ ${AWS_STUB_MODE:-present} == partial ]]; then
      printf 'None\n'
    else
      printf 'Enabled\n'
    fi
    ;;
  *' get-bucket-encryption '*|*' get-public-access-block '*)
    if [[ ${AWS_STUB_MODE:-present} == partial ]]; then
      if [[ " $* " == *' get-bucket-encryption '* ]]; then
        printf 'An error occurred (ServerSideEncryptionConfigurationNotFoundError)\n' >&2
      else
        printf 'An error occurred (NoSuchPublicAccessBlockConfiguration)\n' >&2
      fi
      exit 254
    fi
    ;;
esac
STUB

chmod +x "$tmp/bin/terraform"
chmod +x "$tmp/bin/aws"
export PATH="$tmp/bin:$PATH"
export COMMAND_LOG="$tmp/commands.log"
export PROD_ENV_FILE="$tmp/no-env"
export TERRAFORM_STATE=
export TERRAFORM_STATE_MISSING=true
export AWS_STUB_MODE=present
export TF_BACKEND_BUCKET=bootstrap-state-bucket
export TF_BACKEND_KEY=sample/production.tfstate
export TF_BACKEND_REGION=us-west-2
export TF_VAR_REGION=us-east-1
export TF_VAR_OWNER=sample-owner
export TF_VAR_ENVIRONMENT=production
export TF_VAR_APPLICATION_NAME=sample-app
export TF_VAR_ECR_REPOSITORY_NAME=sample-repo
export BOOTSTRAP_SECRET='do-not-log-this-secret'
unset TF_VAR_TF_BUCKET

assert_contains() {
  [[ $1 == *"$2"* ]] || { printf 'Expected to find: %s\nIn: %s\n' "$2" "$1" >&2; exit 1; }
}

assert_not_contains() {
  [[ $1 != *"$2"* ]] || { printf 'Unexpectedly found secret text in output\n' >&2; exit 1; }
}

: > "$COMMAND_LOG"
(cd "$tmp/elsewhere" && bash "$root/scripts/bootstrap-terraform.sh")
commands=$(<"$COMMAND_LOG")
assert_contains "$commands" "cwd=$root/modules/bootstrap_state TF_DATA_DIR=$root/modules/bootstrap_state/.terraform/production terraform <init> <-input=false>"
assert_contains "$commands" "cwd=$root/modules/bootstrap_state TF_DATA_DIR=$root/modules/bootstrap_state/.terraform/production terraform <state> <list>"
assert_contains "$commands" "cwd=$root/modules/bootstrap_state TF_DATA_DIR=$root/modules/bootstrap_state/.terraform/production terraform <import> <-input=false> <-var=BACKEND_BUCKET=bootstrap-state-bucket> <-var=REGION=us-west-2> <aws_s3_bucket.terraform_state> <bootstrap-state-bucket>"
assert_contains "$commands" "cwd=$root/modules/bootstrap_state TF_DATA_DIR=$root/modules/bootstrap_state/.terraform/production terraform <import> <-input=false> <-var=BACKEND_BUCKET=bootstrap-state-bucket> <-var=REGION=us-west-2> <aws_s3_bucket_versioning.enabled> <bootstrap-state-bucket>"
assert_contains "$commands" "cwd=$root/modules/bootstrap_state TF_DATA_DIR=$root/modules/bootstrap_state/.terraform/production terraform <import> <-input=false> <-var=BACKEND_BUCKET=bootstrap-state-bucket> <-var=REGION=us-west-2> <aws_s3_bucket_server_side_encryption_configuration.default> <bootstrap-state-bucket>"
assert_contains "$commands" "cwd=$root/modules/bootstrap_state TF_DATA_DIR=$root/modules/bootstrap_state/.terraform/production terraform <import> <-input=false> <-var=BACKEND_BUCKET=bootstrap-state-bucket> <-var=REGION=us-west-2> <aws_s3_bucket_public_access_block.public_access> <bootstrap-state-bucket>"
assert_contains "$commands" "cwd=$root/modules/bootstrap_state TF_DATA_DIR=$root/modules/bootstrap_state/.terraform/production terraform <apply> <-var=BACKEND_BUCKET=bootstrap-state-bucket> <-var=REGION=us-west-2>"
assert_contains "$commands" "cwd=$root/modules/bootstrap_resources TF_DATA_DIR=$root/modules/bootstrap_resources/.terraform/production terraform <init> <-input=false> <-backend-config=bucket=bootstrap-state-bucket> <-backend-config=key=sample/production.tfstate.bootstrap> <-backend-config=region=us-west-2>"
assert_contains "$commands" "cwd=$root/modules/bootstrap_resources TF_DATA_DIR=$root/modules/bootstrap_resources/.terraform/production terraform <apply>"
[[ $commands != *'bootstrap_resources TF_DATA_DIR='*'<state> <list>'* ]] || { printf 'Read state from bootstrap_resources during recovery\n' >&2; exit 1; }
[[ $commands != *'<module.ecr_'* ]] || { printf 'Imported an ECR resource during bootstrap_state recovery\n' >&2; exit 1; }

export TF_LOG=TRACE
export TF_LOG_PROVIDER=TRACE
if (cd "$tmp/elsewhere" && bash -x "$root/scripts/bootstrap-terraform.sh") >"$tmp/output.log" 2>&1; then
  :
else
  printf 'Expected bootstrap to succeed with shell and Terraform tracing requested\n' >&2
  exit 1
fi
assert_not_contains "$(<"$tmp/output.log")" "$BOOTSTRAP_SECRET"
unset TF_LOG TF_LOG_PROVIDER

export TERRAFORM_STATE=$'aws_s3_bucket.terraform_state\naws_s3_bucket_versioning.enabled'
export TERRAFORM_STATE_MISSING=false
: > "$COMMAND_LOG"
(cd "$tmp/elsewhere" && bash "$root/scripts/bootstrap-terraform.sh")
commands=$(<"$COMMAND_LOG")
[[ $commands != *'<aws_s3_bucket.terraform_state>'* ]] || { printf 'Already tracked state bucket was imported again\n' >&2; exit 1; }
[[ $commands != *'<aws_s3_bucket_versioning.enabled>'* ]] || { printf 'Already tracked bucket versioning was imported again\n' >&2; exit 1; }
assert_contains "$commands" "terraform <import> <-input=false> <-var=BACKEND_BUCKET=bootstrap-state-bucket> <-var=REGION=us-west-2> <aws_s3_bucket_server_side_encryption_configuration.default> <bootstrap-state-bucket>"
assert_contains "$commands" "terraform <import> <-input=false> <-var=BACKEND_BUCKET=bootstrap-state-bucket> <-var=REGION=us-west-2> <aws_s3_bucket_public_access_block.public_access> <bootstrap-state-bucket>"

export TERRAFORM_STATE=
export TERRAFORM_STATE_MISSING=true
export AWS_STUB_MODE=partial
: > "$COMMAND_LOG"
(cd "$tmp/elsewhere" && bash "$root/scripts/bootstrap-terraform.sh")
commands=$(<"$COMMAND_LOG")
assert_contains "$commands" "terraform <import> <-input=false> <-var=BACKEND_BUCKET=bootstrap-state-bucket> <-var=REGION=us-west-2> <aws_s3_bucket.terraform_state> <bootstrap-state-bucket>"
[[ $commands != *'<aws_s3_bucket_versioning.enabled>'* ]] || { printf 'Imported absent bucket versioning\n' >&2; exit 1; }
[[ $commands != *'<aws_s3_bucket_server_side_encryption_configuration.default>'* ]] || { printf 'Imported absent bucket encryption\n' >&2; exit 1; }
[[ $commands != *'<aws_s3_bucket_public_access_block.public_access>'* ]] || { printf 'Imported absent public-access block\n' >&2; exit 1; }

export TERRAFORM_STATE_MISSING=true
export AWS_STUB_MODE=absent
: > "$COMMAND_LOG"
(cd "$tmp/elsewhere" && bash "$root/scripts/bootstrap-terraform.sh")
commands=$(<"$COMMAND_LOG")
[[ $commands != *'<import>'* ]] || { printf 'Imported an AWS resource that does not exist\n' >&2; exit 1; }
assert_contains "$commands" "cwd=$root/modules/bootstrap_state TF_DATA_DIR=$root/modules/bootstrap_state/.terraform/production terraform <apply> <-var=BACKEND_BUCKET=bootstrap-state-bucket> <-var=REGION=us-west-2>"

export AWS_STUB_MODE=error
: > "$COMMAND_LOG"
if (cd "$tmp/elsewhere" && bash "$root/scripts/bootstrap-terraform.sh") >"$tmp/output.log" 2>&1; then
  printf 'Expected bootstrap to fail when the state bucket lookup is denied\n' >&2
  exit 1
fi
assert_contains "$(<"$tmp/output.log")" 'Unable to check AWS resource aws_s3_bucket.terraform_state'
assert_not_contains "$(<"$tmp/output.log")" "$BOOTSTRAP_SECRET"
commands=$(<"$COMMAND_LOG")
[[ $commands != *"cwd=$root/modules/bootstrap_state TF_DATA_DIR=$root/modules/bootstrap_state/.terraform/production terraform <apply>"* ]] || { printf 'Bootstrap state apply ran after AWS lookup failed\n' >&2; exit 1; }

export AWS_STUB_MODE=present
export TERRAFORM_STATE_ERROR=true
: > "$COMMAND_LOG"
if (cd "$tmp/elsewhere" && bash "$root/scripts/bootstrap-terraform.sh") >"$tmp/output.log" 2>&1; then
  printf 'Expected bootstrap to fail when local bootstrap state cannot be read\n' >&2
  exit 1
fi
assert_contains "$(<"$tmp/output.log")" 'Unable to read bootstrap state bucket state'
assert_not_contains "$(<"$tmp/output.log")" "$BOOTSTRAP_SECRET"
commands=$(<"$COMMAND_LOG")
[[ $commands != *'aws'* ]] || { printf 'AWS lookup ran after Terraform state read failed\n' >&2; exit 1; }

unset TF_BACKEND_BUCKET
: > "$COMMAND_LOG"
if bash "$root/scripts/bootstrap-terraform.sh" >"$tmp/output.log" 2>&1; then
  printf 'Expected bootstrap to fail without TF_BACKEND_BUCKET\n' >&2
  exit 1
fi
assert_contains "$(<"$tmp/output.log")" 'TF_BACKEND_BUCKET is required'
[[ ! -s $COMMAND_LOG ]] || { printf 'Terraform ran without TF_BACKEND_BUCKET\n' >&2; exit 1; }

export TF_BACKEND_BUCKET=bootstrap-state-bucket
unset TF_BACKEND_KEY
: > "$COMMAND_LOG"
if bash "$root/scripts/bootstrap-terraform.sh" >"$tmp/output.log" 2>&1; then
  printf 'Expected bootstrap to fail without TF_BACKEND_KEY\n' >&2
  exit 1
fi
assert_contains "$(<"$tmp/output.log")" 'TF_BACKEND_KEY is required'
[[ ! -s $COMMAND_LOG ]] || { printf 'Terraform ran without TF_BACKEND_KEY\n' >&2; exit 1; }

printf 'bootstrap-terraform tests passed\n'