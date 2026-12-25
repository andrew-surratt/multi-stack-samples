#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
web_api="$root/modules/web_api"
sqs_consumer="$root/modules/sqs_consumer"

require_command() {
    if ! command -v "$1" >/dev/null 2>&1; then
        printf '%s is required to lint and format the modules\n' "$1" >&2
        exit 1
    fi
}

require_command terraform
require_command npm
require_command uv

printf '== Terraform format ==\n'
(cd "$root" && terraform fmt -recursive)

for terraform_root in "$root" "$root/modules/bootstrap_resources" "$root/modules/bootstrap_state"; do
    relative_path=${terraform_root#"$root"}
    relative_path=${relative_path#/}
    printf '\n== Terraform validation: %s ==\n' "${relative_path:-.}"
    terraform -chdir="$terraform_root" init -backend=false -input=false -lockfile=readonly
    terraform -chdir="$terraform_root" validate
done

printf '\n== Web API format ==\n'
npm --prefix "$web_api" run format

printf '\n== Web API lint ==\n'
npm --prefix "$web_api" run lint

printf '\n== SQS consumer format ==\n'
uv tool run --from 'ruff==0.14.0' ruff format "$sqs_consumer"

printf '\n== SQS consumer lint ==\n'
uv tool run --from 'ruff==0.14.0' ruff check --fix "$sqs_consumer"

printf '\nAll module linting and formatting completed\n'