#!/usr/bin/env bash
set -euo pipefail
set +x

: "${LIVE_TEST_API_URL:?LIVE_TEST_API_URL is required; run scripts/test-live.sh}"

module_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
exec npm --prefix "$module_dir" run test:live