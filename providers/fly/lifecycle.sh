#!/usr/bin/env bash
set -euo pipefail
provider=$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source-path=SCRIPTDIR
# shellcheck source=../common.sh
source "$provider/../common.sh"

app=${FLY_APP:-} region=fra instance='' token_file='' action=start image=''
usage() {
  echo 'Usage: ./byom fly [create IMAGE|start|stop|status|destroy] [--app NAME] [--instance ID] [--token FILE] [--json]'
  echo 'Set --app NAME or FLY_APP. Token: --token FILE, FLY_API_TOKEN, then prompt.'
  echo 'create requires IMAGE@sha256:DIGEST. Optional: --region REGION (default: fra).'
  echo 'Use --json for one result on stdout and progress on stderr.'
  exit "${1:-2}"
}

fail() {
  echo "$*" >&2
  exit 1
}

case "${1:-}" in create|start|stop|status|destroy) action=$1; shift ;; esac
if [[ $action == create ]]; then
  case "${1:-}" in -h|--help) usage 0 ;; esac
  image=${1:-}
  is_pinned_image "$image" || usage >&2
  shift
fi
while (($#)); do
  case "$1" in
    -h|--help) usage 0 ;;
    --json) enable_json; shift; continue ;;
  esac
  [[ $# -ge 2 && -n "$2" && "$2" != --* ]] || usage >&2
  case "$1" in
    --app) app=$2 ;;
    --instance) instance=$2 ;;
    --token) token_file=$2 ;;
    --region) [[ $action == create ]] || usage >&2; region=$2 ;;
    *) usage >&2 ;;
  esac
  shift 2
done
[[ "$app" =~ ^[a-z0-9][a-z0-9-]*$ && "$region" =~ ^[a-z]{3}$ ]] || usage >&2
[[ -z "$instance" || "$instance" =~ ^[a-z0-9]+$ ]] || usage >&2
require_commands fly jq
FLY_API_TOKEN=$(read_token "$token_file" "${FLY_API_TOKEN:-}" 'Fly app deploy token')
[[ "$FLY_API_TOKEN" =~ ^FlyV1[[:blank:]][^[:space:]]+$ ]] || fail 'Expected the whole FlyV1 token'
unset FLY_ACCESS_TOKEN
export FLY_API_TOKEN

probe() {
  curl -fsS --max-time 15 "$url/api/check" \
    -H "Authorization: Bearer $key" -H 'Content-Type: application/json' \
    -d '{"snippets":[{"id":"ready","code":"example : True := by trivial"}],"timeout":10}' |
    jq -e '.results | length == 1 and (.[0] | .id == "ready" and .error == null and
      (.response.env | type == "number") and (.response.messages // [] | length == 0))' >/dev/null
}

select_machine() {
  local candidates
  machines=$(fly machine list --app "$app" --json | jq -c '
    if type == "array" or . == null then
      [.[]? | select(.state != "destroyed" and .state != "destroying")]
    else error("Expected Fly Machine list") end')
  candidates=$(jq -c --arg id "$instance" '
    [.[] | select(($id == "" or .id == $id) and .config.metadata.lean_byom == "true")]
  ' <<< "$machines")
  if [[ $(jq length <<< "$candidates") -gt 1 ]]; then
    jq -r '.[] | [.id, (if .state == "suspended" then "asleep" elif .state == "started" then "awake" else .state end)] | @tsv' <<< "$candidates" >&2
    fail "Choose an owned Machine in $app with --instance ID."
  fi
  machine=$(jq -c '.[0]' <<< "$candidates")
  id=$(jq -r '.id // empty' <<< "$machine")
  if [[ -z "$id" && -n "$instance" ]]; then
    if jq -e --arg id "$instance" 'any(.[]; .id == $id)' <<< "$machines" >/dev/null; then
      fail "Machine $instance is outside lean-byom ownership."
    fi
    case "$action" in
      stop|destroy|status) ;;
      *) fail "Machine $instance was not found in $app." ;;
    esac
  fi
  state=$(jq -r '.state // empty' <<< "$machine")
  cordoned=$(jq -r '.cordoned // false' <<< "$machine")
}

check_route() {
  local conflict
  conflict=$(jq -r --arg id "$id" --slurpfile profile "$provider/machine.json" '
    [$profile[0].services[].ports[].port] as $ports |
    first(.[] | select(.id != $id and .cordoned != true) |
      .config.services[]?.ports[]?.port | select(IN($ports[]))) // empty
  ' <<< "$machines")
  [[ -z "$conflict" ]] || fail "Port $conflict is configured on another uncordoned Machine in $app."
}

wait_for_staging() {
  if [[ "$state" == created ]]; then
    echo "Waiting for Fly to prepare Machine $id..."
    fly machine wait "$id" --app "$app" --state stopped --wait-timeout 5m
    select_machine
    [[ "$state" == stopped ]] || fail "Machine $instance did not finish staging."
  fi
}

cordon() {
  if [[ "$cordoned" != true ]]; then
    fly machine cordon "$id" --app "$app"
    cordoned=true
  fi
}

prepare_probe() {
  command -v curl >/dev/null || fail 'Required command: curl'
  url="https://$app.fly.dev:8443"
  key=$(jq -r '.config.env.LEAN_SERVER_API_KEY // empty' <<< "$machine")
  [[ -n "$key" && "$key" != *[[:cntrl:]]* ]] || fail "Machine $id needs a valid LEAN_SERVER_API_KEY."
}

# Compare declared fields and array lengths, ignoring defaults added by Fly.
configuration_drift() {
  jq -r --slurpfile profile "$provider/machine.json" '
    .config as $actual | $profile[0] as $wanted |
    [$wanted | paths(type != "object") as $path |
      getpath($path) as $expected | ($actual | getpath($path)) as $found |
      select(if ($expected | type) == "array" then
        ($found | type) != "array" or ($found | length) != ($expected | length)
      else $expected != $found end) | $path[0]] | unique | join(", ")
  ' <<< "$machine"
}

write_machine() {
  local target="https://api.machines.dev/v1/apps/$app/machines"
  if [[ -n "$id" ]]; then target="$target/$id"; fi
  require_commands curl
  # Apply the profile offline. Preserve runtime keys, labels and unrelated settings.
  jq -c --slurpfile profile "$provider/machine.json" --arg region "$region" \
    --arg image "$image" --arg digest "$release_digest" --arg key "${key:-}" '
    ((.config // {}) * $profile[0]) as $config |
    {skip_launch:true, skip_service_registration:true, config:$config} +
    (if .id then {} else {name:"lean-byom", region:$region} end) |
    .config.image = $image |
    .config.metadata.lean_byom_release = $digest |
    if $key != "" then .config.env.LEAN_SERVER_API_KEY = $key else . end
  ' <<< "$machine" |
    curl -fsS --max-time 120 -H "Authorization: $FLY_API_TOKEN" -H 'Content-Type: application/json' \
      --data-binary @- "$target" |
    jq -er '.id | select(type == "string" and length > 0)'
}

select_machine
# Keep subsequent reads pinned to the original target.
instance=$id
drift=''
if [[ -n "$id" && ( "$action" == status || "$action" == create ) ]]; then
  drift=$(configuration_drift)
  if [[ -n "$drift" ]]; then echo "Configuration drift on $id: $drift" >&2; fi
fi
case "$action" in
  create)
    key=''
    release_digest=${image##*@}
    if [[ -z "$id" ]]; then
      check_route
      key=${LEAN_API_KEY:-}
      if [[ -z "$key" ]]; then
        command -v openssl >/dev/null || fail 'Set LEAN_API_KEY or install openssl to generate one.'
        key=$(openssl rand -hex 24)
      fi
      [[ "$key" != *[[:cntrl:]]* ]] || fail "Invalid LEAN_API_KEY."
      instance=$(write_machine) || fail "Could not confirm Machine creation. Check status before retrying."
    else
      wait_for_staging
      digest=$(jq -r '.config.metadata.lean_byom_release // empty' <<< "$machine")
      if [[ "$digest" == "$release_digest" && -z "$drift" ]]; then
        case "$state" in
          stopped) cordon; result stopped ;;
          started) result started awake ;;
          suspended) result started asleep ;;
          *) fail "Machine $id is $state. Retry when its state settles." ;;
        esac
        echo "Release already installed on Machine $id in $app."
        exit 0
      fi
      [[ "$state" == stopped ]] || fail "Stop Machine $id before changing its release or configuration."
      check_route
      cordon
      updated=$(write_machine) || fail "Could not confirm Machine update. Check status before retrying."
      [[ "$updated" == "$id" ]] || fail "Unexpected Machine ID after update."
    fi
    select_machine
    wait_for_staging
    [[ "$state" == stopped ]] || fail "Machine $id did not finish staging."
    installed=$(jq -r '.config.metadata.lean_byom_release // empty' <<< "$machine")
    [[ "$installed" == "$release_digest" ]] || fail "Machine $id has not applied the requested release. Retry create."
    cordon
    drift=$(configuration_drift)
    [[ -z "$drift" ]] || fail "Configuration drift after deployment: $drift"
    echo "Staged release on Machine $id in $app (stopped)."
    result stopped
    exit 0
    ;;
  stop)
    [[ -n "$id" ]] || { echo "No matching Machine in $app."; result destroyed; exit 0; }
    wait_for_staging
    cordon
    if [[ "$state" == suspending ]]; then
      fly machine wait "$id" --app "$app" --state suspended --wait-timeout 1m
      state=suspended
    fi
    case "$state" in
      stopped) ;;
      stopping) fly machine wait "$id" --app "$app" --state stopped --wait-timeout 1m ;;
      *) fly machine stop "$id" --app "$app" --signal SIGTERM --timeout 30 --wait-timeout 1m ;;
    esac
    echo "Stopped Fly Machine $id in $app."
    result stopped
    exit 0
    ;;
  destroy)
    [[ -n "$id" ]] || { echo "No matching Machine in $app."; result destroyed; exit 0; }
    [[ "$state" == stopped || "$state" == created ]] || fail "Stop Machine $id before destroying the deployment."
    wait_for_staging
    fly machine destroy "$id" --app "$app"
    result destroyed
    exit 0
    ;;
  status)
    [[ -n "$id" ]] || { echo "No deployment in $app (destroyed or never created)."; result destroyed; exit 0; }
    case "$state" in
      created) echo "Machine $id in $app is still staging."; result created; exit 0 ;;
      stopped) echo "Machine $id in $app is created (stopped, cordoned=$cordoned)."; result stopped; exit 0 ;;
      suspended)
        [[ "$cordoned" != true ]] || fail "Machine $id is asleep and cordoned. Run start or stop."
        echo "Machine $id in $app is started (asleep)."
        result started asleep
        exit 0 ;;
      started) [[ "$cordoned" != true ]] || fail "Machine $id is awake but cordoned. Run start or stop." ;;
      *) echo "Machine $id in $app is $state."; result "$state"; exit 0 ;;
    esac
    check_route
    prepare_probe
    ;;
  start)
    [[ -n "$id" ]] || fail "No owned Machine in $app. Run ./byom fly create IMAGE."
    check_route
    wait_for_staging
    prepare_probe
    case "$state" in
      started) ;;
      stopping)
        fly machine wait "$id" --app "$app" --state stopped --wait-timeout 1m
        fly machine start "$id" --app "$app" --wait ;;
      starting) fly machine wait "$id" --app "$app" --state started ;;
      suspending)
        fly machine wait "$id" --app "$app" --state suspended --wait-timeout 1m
        fly machine start "$id" --app "$app" --wait ;;
      stopped|suspended) fly machine start "$id" --app "$app" --wait ;;
      *) fail "Machine $id is $state. Try again when its state settles." ;;
    esac
    if [[ "$cordoned" == true ]]; then
      fly machine uncordon "$id" --app "$app"
    fi
    ;;
esac

echo "Machine $id in $app is started (awake)."
if [[ "$action" == start ]]; then
  deadline=$((SECONDS + 135))
  for ((attempt=1; attempt<=60; attempt++)); do
    if probe 2>/dev/null; then break; fi
    ((attempt < 60 && SECONDS + 2 < deadline)) ||
      fail "Public Lean verification failed. Run ./byom fly status with the same app and token."
    sleep 2
  done
else
  probe || fail "Authenticated Lean request failed for $url/api/check."
  echo 'PASS: Public HTTPS and API key authentication.'
fi

if $json; then
  result started awake "$url" "$key"
else
  printf '\n=== Lean server credentials ===\nURL=%s\nAPI_KEY=%s\n===============================\n' "$url" "$key"
fi
