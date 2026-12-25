#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

if ! command -v python3 >/dev/null 2>&1; then
    printf 'python3 is required to run the unit tests\n' >&2
    exit 1
fi

if ! command -v uv >/dev/null 2>&1; then
    if ! python3 -m pip --version >/dev/null 2>&1; then
        python3 -m ensurepip --upgrade --user
    fi
    python3 -m pip install --user "uv==0.14.0"
    export PATH="$(python3 -m site --user-base)/bin:$PATH"
fi

if ! command -v just >/dev/null 2>&1; then
    uv tool install "rust-just==1.59.0"
    export PATH="$(uv tool dir --bin):$PATH"
fi

printf '== web_api unit tests ==\n'
npm --prefix "$root/modules/web_api" test -- --runInBand

printf '\n== web_api live-test unit tests ==\n'
npm --prefix "$root/modules/web_api" run test:live:unit

printf '\n== sqs_consumer unit tests ==\n'
(cd "$root/modules/sqs_consumer" && just test)

printf '\nAll unit tests passed\n'