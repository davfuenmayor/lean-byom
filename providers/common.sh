#!/usr/bin/env bash
# Operator input, results and worker credentials.

fail() {
  echo "$*" >&2
  exit 1
}

require_commands() {
  local command_name
  for command_name in "$@"; do
    command -v "$command_name" >/dev/null || fail "Required command: $command_name"
  done
}

read_token() {
  local token
  if [[ -n "$1" ]]; then token=$(cat < "$1")
  elif [[ -n "$2" ]]; then token=$2
  else
    read -r -s -p "$3: " token || { echo "No $3 supplied." >&2; return 1; }
    echo >&2
  fi
  [[ -n "$token" ]] || { echo 'Empty provider token' >&2; return 1; }
  printf '%s' "$token"
}

is_pinned_image() {
  [[ "$1" =~ ^[a-zA-Z0-9][a-zA-Z0-9._:/-]*@sha256:[a-f0-9]{64}$ ]]
}

# Preserve stdout for the final result while provider commands print progress.
json=false
enable_json() {
  require_commands jq
  if ! $json; then
    exec 4>&1 1>&2
    json=true
  fi
}

result() {
  $json || return 0
  jq -cn --arg drift "${drift:-}" --arg state "$1" --arg activity "${2:-}" --arg url "${3:-}" --arg secret "${4:-}" '
    {state:$state}
    + (if $drift == "" then {} else {drift:($drift | split(", "))} end)
    + (if $activity == "" then {} else {activity:$activity} end)
    + (if $secret == "" then {} else {url:$url, api_key:$secret} end)' >&4
}

new_api_key() {
  local value=${LEAN_API_KEY:-}
  if [[ -z "$value" ]]; then
    require_commands openssl
    value=$(openssl rand -hex 24) || return
  fi
  [[ "$value" != *[[:cntrl:]]* ]] || { echo 'Invalid LEAN_API_KEY.' >&2; return 1; }
  printf '%s' "$value"
}

probe() {
  # A cold REPL may take tens of seconds, especially on shared storage.
  local url=$1 key=$2 seconds=90
  if [[ -n ${3:-} ]] && (( $3 < seconds )); then seconds=$3; fi
  (( seconds > 0 )) || return 1
  curl -fsS --max-time "$((seconds + 5))" "$url/api/check" \
    -H "Authorization: Bearer $key" -H 'Content-Type: application/json' \
    -d '{"snippets":[{"id":"ready","code":"example : True := by trivial"}],"timeout":'"$seconds"'}' |
    jq -e '.results | length == 1 and (.[0] | .id == "ready" and .error == null and
      (.response.env | type == "number") and (.response.messages // [] | length == 0))' >/dev/null
}

verify_lean() {
  local provider_name=$1 action=$2 url=$3 key=$4 attempt deadline
  if [[ "$action" == start ]]; then
    deadline=$((SECONDS + 135))
    for ((attempt=1; attempt<=60; attempt++)); do
      if probe "$url" "$key" "$((deadline - SECONDS))" 2>/dev/null; then break; fi
      ((attempt < 60 && SECONDS + 2 < deadline)) ||
        fail "Public Lean verification failed. Run ./byom $provider_name status with the same access options."
      sleep 2
    done
  else
    probe "$url" "$key" || fail "Authenticated Lean request failed for $url/api/check."
    echo 'PASS: Public HTTPS and API key authentication.'
  fi

  print_credentials "$url" "$key" "${5:-}"
}

print_credentials() {
  local url=$1 key=$2
  if $json; then
    result started "${3:-}" "$url" "$key"
  else
    printf '\n=== Lean server credentials ===\nURL=%s\nAPI_KEY=%s\n===============================\n' "$url" "$key"
  fi
}

# Optional caller-supplied deployment identity, independent of display names.
# shellcheck disable=SC2034
inventory=false
deployment=${BYOM_OWNER:-}
[[ -z $deployment || $deployment =~ ^[a-z0-9][a-z0-9-]{0,40}$ ]] || fail 'Invalid BYOM_OWNER'

check_deployment() {
  [[ -z $deployment || $deployment == "$1" ]] || fail 'Deployment owner mismatch'
}

enable_inventory() {
  [[ $1 == status ]] || fail 'Use status --inventory'
  # Read by the provider after option parsing.
  # shellcheck disable=SC2034
  inventory=true
  enable_json
}

inventory_result() {
  jq -cn --arg id "$1" --arg state "$2" --arg activity "${3:-}" '
    {state:$state, id:$id} + (if $activity == "" then {} else {activity:$activity} end)' >&4
  exit 0
}
