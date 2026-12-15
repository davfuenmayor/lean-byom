#!/usr/bin/env bash
# Shared deployer input and output. Provider resources and lifecycle stay in their scripts.

require_commands() {
  local command_name
  for command_name in "$@"; do
    command -v "$command_name" >/dev/null || { echo "Required command: $command_name" >&2; exit 1; }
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
