#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/elsewhere"

cat > "$tmp/bin/terraform" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
printf 'TF_DATA_DIR=%s DEPLOYMENT=%s TF_VAR_region=%s TF_VAR_owner=%s TF_VAR_environment=%s TF_VAR_application_name=%s TF_VAR_domain=%s TF_VAR_ecr_repository_name=%s\n' \
  "${TF_DATA_DIR:-}" "${DEPLOYMENT:-}" "${TF_VAR_region:-}" "${TF_VAR_owner:-}" \
  "${TF_VAR_environment:-}" "${TF_VAR_application_name:-}" "${TF_VAR_domain:-}" \
  "${TF_VAR_ecr_repository_name:-}" >> "$COMMAND_LOG"
printf 'terraform' >> "$COMMAND_LOG"
for argument in "$@"; do
  printf ' <%s>' "$argument" >> "$COMMAND_LOG"
done
printf '\n' >> "$COMMAND_LOG"
if [[ ${TERRAFORM_FAIL_ON:-} == ${1:-} ]]; then
  exit 31
fi
STUB

chmod +x "$tmp/bin/terraform"
export PATH="$tmp/bin:$PATH"
export COMMAND_LOG="$tmp/commands.log"
export TF_BACKEND_BUCKET=app-state-bucket
export TF_BACKEND_KEY=sample/production.tfstate
export TF_BACKEND_REGION=us-east-1
export TF_VAR_region=us-east-1
export TF_VAR_owner=sample-owner
export TF_VAR_environment=production
export TF_VAR_application_name=sample-app
export TF_VAR_domain=example.com
export TF_VAR_ecr_repository_name=sample-repo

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

unset DEPLOYMENT
: > "$COMMAND_LOG"
(cd "$tmp/elsewhere" && "$root/scripts/destroy-terraform.sh")
commands=$(<"$COMMAND_LOG")
assert_contains "$commands" "TF_DATA_DIR=$root/.terraform/production DEPLOYMENT= TF_VAR_region=us-east-1 TF_VAR_owner=sample-owner TF_VAR_environment=production TF_VAR_application_name=sample-app TF_VAR_domain=example.com TF_VAR_ecr_repository_name=sample-repo"
assert_contains "$commands" 'terraform <init> <-input=false> <-backend-config=bucket=app-state-bucket> <-backend-config=key=sample/production.tfstate> <-backend-config=region=us-east-1>'
assert_contains "$commands" 'terraform <destroy>'
destroy_command=$(printf '%s\n' "$commands" | sed -n '/^terraform <destroy>/p')
[[ $destroy_command == 'terraform <destroy>' ]] || { printf 'Unexpected destroy command: %s\n' "$destroy_command" >&2; exit 1; }

export DEPLOYMENT=staging
: > "$COMMAND_LOG"
(cd "$tmp/elsewhere" && "$root/scripts/destroy-terraform.sh")
commands=$(<"$COMMAND_LOG")
assert_contains "$commands" "TF_DATA_DIR=$root/.terraform/staging DEPLOYMENT=staging"

expect_failure 1 env -i "PATH=$PATH" "$root/scripts/destroy-terraform.sh"
assert_contains "$(<"$tmp/output.log")" 'TF_VAR_region is required'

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