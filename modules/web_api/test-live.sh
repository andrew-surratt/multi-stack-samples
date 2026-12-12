#!/usr/bin/env bash
set -euo pipefail

: "${LIVE_TEST_API_URL:?LIVE_TEST_API_URL is required; run scripts/test-live.sh}"

api_host=${LIVE_TEST_API_URL#https://}
api_host=${api_host%/}
if [[ ! $api_host =~ ^[[:alnum:].-]+\.?$ ]]; then
  printf 'Invalid API hostname in Terraform output\n' >&2
  exit 1
fi

attempts=${LIVE_TEST_ATTEMPTS:-12}
delay=${LIVE_TEST_DELAY_SECONDS:-5}
if [[ ! $attempts =~ ^[1-9][0-9]*$ || ! $delay =~ ^[0-9]+$ ]]; then
  printf 'LIVE_TEST_ATTEMPTS must be positive and LIVE_TEST_DELAY_SECONDS must be non-negative integers\n' >&2
  exit 1
fi

response_file=$(mktemp)
trap 'rm -f "$response_file"' EXIT
http_status=''
curl_status=0

for ((attempt = 1; attempt <= attempts; attempt++)); do
  if http_status=$(curl \
    --connect-timeout 5 \
    --max-time 10 \
    --silent \
    --show-error \
    --output "$response_file" \
    --write-out '%{http_code}' \
    "https://${api_host}/"); then
    curl_status=0
  else
    curl_status=$?
  fi

  body=$(<"$response_file")
  if (( curl_status == 0 )) && [[ $http_status == 200 && $body == 'Hello World!' ]]; then
    printf 'HTTPS root endpoint returned HTTP 200 and the expected response\n'
    exit 0
  fi

  if (( attempt < attempts )); then
    sleep "$delay"
  fi
done

printf 'Web API live check failed after %s attempts (last HTTP status: %s, curl exit: %s)\n' \
  "$attempts" "${http_status:-unavailable}" "$curl_status" >&2
exit 1