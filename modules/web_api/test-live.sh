#!/usr/bin/env bash
set -euo pipefail
set +x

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
body=''
after=$(($(date +%s) * 1000))
message="live-test-${after}-$$"
events_url="https://${api_host}/events?after=${after}"

request_events() {
  local method=$1 url=$2 payload=${3:-}
  local -a curl_args=(
    --connect-timeout 5
    --max-time 10
    --silent
    --show-error
    --output "$response_file"
    --write-out '%{http_code}'
  )

  if [[ $method == POST ]]; then
    curl_args+=(--request POST --header 'Content-Type: application/json' --data "$payload")
  fi

  if http_status=$(curl "${curl_args[@]}" "$url"); then
    curl_status=0
  else
    curl_status=$?
  fi
  body=$(<"$response_file")
}

fail_live_check() {
  printf 'Web API live check failed after %s attempts (last HTTP status: %s, curl exit: %s)\n' \
    "$attempts" "${http_status:-unavailable}" "$curl_status" >&2
  exit 1
}

for ((attempt = 1; attempt <= attempts; attempt++)); do
  request_events GET "$events_url"
  if (( curl_status == 0 )) && [[ $http_status == 200 && $body == \[*\] ]]; then
    break
  fi

  if (( attempt < attempts )); then
    sleep "$delay"
  fi
done

if (( curl_status != 0 )) || [[ $http_status != 200 || $body != \[*\] ]]; then
  fail_live_check
fi

payload="[{\"message\":\"${message}\"}]"
request_events POST "https://${api_host}/events" "$payload"
if (( curl_status != 0 )) || [[ $http_status != 201 || $body != *"$message"* ]]; then
  fail_live_check
fi

for ((attempt = 1; attempt <= attempts; attempt++)); do
  request_events GET "$events_url"
  if (( curl_status == 0 )) && [[ $http_status == 200 && $body == *"$message"* ]]; then
    printf 'POST /events and GET /events returned the created event\n'
    exit 0
  fi

  if (( attempt < attempts )); then
    sleep "$delay"
  fi
done

fail_live_check