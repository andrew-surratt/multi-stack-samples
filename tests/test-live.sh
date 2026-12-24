#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/elsewhere"

cat > "$tmp/bin/terraform" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail

printf 'TF_DATA_DIR=%s terraform' "${TF_DATA_DIR:-}" >> "$TERRAFORM_LOG"
for argument in "$@"; do printf ' <%s>' "$argument" >> "$TERRAFORM_LOG"; done
printf '\n' >> "$TERRAFORM_LOG"

if [[ ${TERRAFORM_FAIL_ON:-} == ${1:-} ]]; then
  exit "${TERRAFORM_FAIL_STATUS:-31}"
fi

case ${1:-} in
  init) exit 0 ;;
  output)
    output_name=${3:-}
    if [[ ${MISSING_OUTPUT:-} == "$output_name" ]]; then exit 40; fi
    case $output_name in
      aws_account_id) printf '%s' "${DEPLOYED_ACCOUNT:-123456789012}" ;;
      aws_region) printf '%s' "${DEPLOYED_REGION:-us-east-1}" ;;
      api_url) printf '%s' "${API_URL:-api.example.com}" ;;
      network_vpc_id) printf '%s' 'vpc-123' ;;
      network_vpc_name) printf '%s' 'vpc-sample-production' ;;
      network_vpc_cidr) printf '%s' '10.0.0.0/16' ;;
      network_internet_gateway_id) printf '%s' 'igw-123' ;;
      network_public_subnet_ids) printf '%s' '["subnet-pub1","subnet-pub2"]' ;;
      network_public_subnet_cidrs) printf '%s' '["10.0.101.0/24","10.0.102.0/24"]' ;;
      network_private_subnet_ids) printf '%s' '["subnet-priv1","subnet-priv2"]' ;;
      network_private_subnet_cidrs) printf '%s' '["10.0.1.0/24","10.0.2.0/24"]' ;;
      network_availability_zones) printf '%s' '["us-east-1a","us-east-1b","us-east-1c"]' ;;
      network_public_route_table_ids) printf '%s' '["rtb-pub1","rtb-pub2"]' ;;
      network_private_route_table_ids) printf '%s' '["rtb-priv1","rtb-priv2"]' ;;
      *) printf 'Unexpected Terraform output: %s\n' "$output_name" >&2; exit 41 ;;
    esac
    ;;
  *) printf 'Unexpected Terraform command: %s\n' "${1:-}" >&2; exit 42 ;;
esac
STUB

cat > "$tmp/bin/aws" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail

printf 'aws' >> "$AWS_LOG"
for argument in "$@"; do printf ' <%s>' "$argument" >> "$AWS_LOG"; done
printf '\n' >> "$AWS_LOG"

if [[ ${AWS_FAIL_ON:-} == "${1:-}:${2:-}" ]]; then exit 32; fi

if [[ ${1:-} == sts && ${2:-} == get-caller-identity ]]; then
  printf '%s\n' "${AWS_ACCOUNT_ID:-123456789012}"
  exit 0
fi

[[ ${1:-} == ec2 ]] || { printf 'Unexpected AWS command\n' >&2; exit 43; }
case ${2:-} in
  describe-vpcs)
    vpc_cidr=10.0.0.0/16
    [[ ${NETWORK_DRIFT:-} != vpc ]] || vpc_cidr=10.1.0.0/16
    printf '{"Vpcs":[{"VpcId":"vpc-123","CidrBlock":"%s","State":"available","Tags":[{"Key":"Name","Value":"vpc-sample-production"}]}]}\n' "$vpc_cidr"
    ;;
  describe-subnets)
    printf '%s\n' '{"Subnets":[' \
      '{"SubnetId":"subnet-pub1","VpcId":"vpc-123","CidrBlock":"10.0.101.0/24","AvailabilityZone":"us-east-1a","State":"available"},' \
      '{"SubnetId":"subnet-pub2","VpcId":"vpc-123","CidrBlock":"10.0.102.0/24","AvailabilityZone":"us-east-1b","State":"available"},' \
      '{"SubnetId":"subnet-priv1","VpcId":"vpc-123","CidrBlock":"10.0.1.0/24","AvailabilityZone":"us-east-1a","State":"available"},' \
      '{"SubnetId":"subnet-priv2","VpcId":"vpc-123","CidrBlock":"10.0.2.0/24","AvailabilityZone":"us-east-1b","State":"available"}]}'
    ;;
  describe-internet-gateways)
    printf '%s\n' '{"InternetGateways":[{"InternetGatewayId":"igw-123","Attachments":[{"VpcId":"vpc-123","State":"available"}]}]}'
    ;;
  describe-route-tables)
    printf '%s\n' '{"RouteTables":[' \
      '{"RouteTableId":"rtb-pub1","VpcId":"vpc-123","Associations":[{"SubnetId":"subnet-pub1","Main":false}],"Routes":[{"DestinationCidrBlock":"10.0.0.0/16","GatewayId":"local","State":"active"},{"DestinationCidrBlock":"0.0.0.0/0","GatewayId":"igw-123","State":"active"}]},' \
      '{"RouteTableId":"rtb-pub2","VpcId":"vpc-123","Associations":[{"SubnetId":"subnet-pub2","Main":false}],"Routes":[{"DestinationCidrBlock":"10.0.0.0/16","GatewayId":"local","State":"active"},{"DestinationCidrBlock":"0.0.0.0/0","GatewayId":"igw-123","State":"active"}]},' \
      '{"RouteTableId":"rtb-priv1","VpcId":"vpc-123","Associations":[{"SubnetId":"subnet-priv1","Main":false}],"Routes":[{"DestinationCidrBlock":"10.0.0.0/16","GatewayId":"local","State":"active"}]},' \
      '{"RouteTableId":"rtb-priv2","VpcId":"vpc-123","Associations":[{"SubnetId":"subnet-priv2","Main":false}],"Routes":[{"DestinationCidrBlock":"10.0.0.0/16","GatewayId":"local","State":"active"}]}]}'
    ;;
  *) printf 'Unexpected EC2 command: %s\n' "${2:-}" >&2; exit 44 ;;
esac
STUB

cat > "$tmp/bin/npm" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail

printf 'npm' >> "$NPM_LOG"
while (($#)); do
  printf ' <%s>' "$1" >> "$NPM_LOG"
  shift
done
printf ' [LIVE_TEST_API_URL=%s] [LIVE_TEST_ATTEMPTS=%s] [LIVE_TEST_DELAY_SECONDS=%s]\n' \
  "${LIVE_TEST_API_URL:-}" "${LIVE_TEST_ATTEMPTS:-}" "${LIVE_TEST_DELAY_SECONDS:-}" >> "$NPM_LOG"
exit "${NPM_EXIT:-0}"
STUB

chmod +x "$tmp/bin/terraform" "$tmp/bin/aws" "$tmp/bin/npm"
export PATH="$tmp/bin:$PATH"
export PROD_ENV_FILE="$tmp/no-env"
export TERRAFORM_LOG="$tmp/terraform.log"
export AWS_LOG="$tmp/aws.log"
export NPM_LOG="$tmp/npm.log"
export TF_BACKEND_BUCKET=app-state-bucket
export TF_BACKEND_KEY=sample/production.tfstate
export TF_BACKEND_REGION=us-east-1
export TF_VAR_REGION=us-east-1
export LIVE_TEST_ATTEMPTS=2
export LIVE_TEST_DELAY_SECONDS=0

assert_contains() {
  [[ $1 == *"$2"* ]] || { printf 'Expected to find: %s\nIn: %s\n' "$2" "$1" >&2; exit 1; }
}

assert_not_contains() {
  [[ $1 != *"$2"* ]] || { printf 'Did not expect to find: %s\nIn: %s\n' "$2" "$1" >&2; exit 1; }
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

export DEPLOYMENT=production
: > "$TERRAFORM_LOG"
: > "$AWS_LOG"
: > "$NPM_LOG"
(cd "$tmp/elsewhere" && "$root/scripts/test-live.sh") >"$tmp/output.log"
output=$(<"$tmp/output.log")
assert_contains "$output" 'All live environment checks passed'
assert_contains "$(<"$TERRAFORM_LOG")" "TF_DATA_DIR=$root/.terraform/production terraform <init> <-input=false> <-backend-config=bucket=app-state-bucket> <-backend-config=key=sample/production.tfstate> <-backend-config=region=us-east-1>"
assert_contains "$(<"$TERRAFORM_LOG")" 'terraform <output> <-raw> <aws_account_id>'
assert_contains "$(<"$AWS_LOG")" '<--region> <us-east-1>'
[[ $(wc -l < "$NPM_LOG" | tr -d ' ') == 1 ]] || { printf 'Expected the Node live suite to run once\n' >&2; exit 1; }
assert_contains "$(<"$NPM_LOG")" "npm <--prefix> <$root/modules/web_api> <run> <test:live>"
assert_contains "$(<"$NPM_LOG")" '[LIVE_TEST_API_URL=https://api.example.com] [LIVE_TEST_ATTEMPTS=2] [LIVE_TEST_DELAY_SECONDS=0]'

export DEPLOYMENT=staging
: > "$TERRAFORM_LOG"
(cd "$tmp/elsewhere" && "$root/scripts/test-live.sh") >"$tmp/output.log"
assert_contains "$(<"$TERRAFORM_LOG")" "TF_DATA_DIR=$root/.terraform/staging terraform <init>"
export DEPLOYMENT=production

export LIVE_TEST_API_URL=https://api.example.com
: > "$NPM_LOG"
"$root/modules/web_api/test-live.sh"
assert_contains "$(<"$NPM_LOG")" '<run> <test:live> [LIVE_TEST_API_URL=https://api.example.com]'
unset LIVE_TEST_API_URL

export MISSING_OUTPUT=aws_region
: > "$TERRAFORM_LOG"
: > "$AWS_LOG"
expect_failure 1 "$root/scripts/test-live.sh"
assert_contains "$(<"$tmp/output.log")" 'Required Terraform output "aws_region" is unavailable'
assert_not_contains "$(<"$AWS_LOG")" 'describe-vpcs'
unset MISSING_OUTPUT

export API_URL='api.example.com/path'
: > "$NPM_LOG"
expect_failure 1 "$root/scripts/test-live.sh"
assert_contains "$(<"$tmp/output.log")" 'Invalid API hostname in Terraform output'
[[ ! -s $NPM_LOG ]] || { printf 'Node live suite ran for an invalid API hostname\n' >&2; exit 1; }
unset API_URL

export MISSING_OUTPUT=api_url
expect_failure 1 "$root/scripts/test-live.sh"
assert_contains "$(<"$tmp/output.log")" 'Required Terraform output "api_url" is unavailable'
unset MISSING_OUTPUT

export TF_VAR_REGION=us-west-2
expect_failure 1 "$root/scripts/test-live.sh"
assert_contains "$(<"$tmp/output.log")" 'does not match deployed region us-east-1'
export TF_VAR_REGION=us-east-1

export AWS_ACCOUNT_ID=999999999999
: > "$AWS_LOG"
expect_failure 1 "$root/scripts/test-live.sh"
assert_contains "$(<"$tmp/output.log")" 'does not match deployed account 123456789012'
assert_not_contains "$(<"$AWS_LOG")" 'describe-vpcs'
unset AWS_ACCOUNT_ID

export DEPLOYMENT=invalid/name
: > "$TERRAFORM_LOG"
expect_failure 1 "$root/scripts/test-live.sh"
assert_contains "$(<"$tmp/output.log")" 'Invalid deployment name'
[[ ! -s $TERRAFORM_LOG ]] || { printf 'Terraform ran for an invalid deployment\n' >&2; exit 1; }
export DEPLOYMENT=production

export TERRAFORM_FAIL_ON=init
export TERRAFORM_FAIL_STATUS=27
expect_failure 1 "$root/scripts/test-live.sh"
assert_contains "$(<"$tmp/output.log")" 'Unable to initialize the application Terraform backend'
unset TERRAFORM_FAIL_ON TERRAFORM_FAIL_STATUS

export AWS_FAIL_ON=sts:get-caller-identity
expect_failure 1 "$root/scripts/test-live.sh"
assert_contains "$(<"$tmp/output.log")" 'Unable to verify the current AWS account'
unset AWS_FAIL_ON

export DEPLOYMENT=staging
export NPM_EXIT=29
expect_failure 1 "$root/scripts/test-live.sh"
output=$(<"$tmp/output.log")
assert_contains "$output" 'web_api live check failed (exit 29)'
assert_contains "$output" 'Live environment checks failed'
unset DEPLOYMENT NPM_EXIT

printf 'test-live tests passed\n'