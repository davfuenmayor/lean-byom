#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
# shellcheck source-path=SCRIPTDIR
# shellcheck source=../common.sh
source "$root/providers/common.sh"
# shellcheck source-path=SCRIPTDIR
# shellcheck source=ssh.sh
source "$root/providers/hetzner/ssh.sh"
name=lean-byom location=fsn1 type=cx23 token_file='' key_file='' hostname='' sslip=false action=start image=''
case "${1:-}" in create|start|stop|status|destroy) action=$1; shift ;; esac
usage() {
  echo 'Usage: ./byom hetzner [create IMAGE|start|stop|status|destroy] [--name NAME] [--token FILE] [--ssh-key-file PATH] [--json]' >&2
  echo 'create requires IMAGE@sha256:DIGEST. Optional: --location LOCATION (fsn1) and --type TYPE (cx23).' >&2
  echo 'New server: choose --sslip or --hostname HOST. The default SSH key is ~/.ssh/byom-NAME.' >&2
  echo "Default server: $name. Token: --token FILE, HCLOUD_TOKEN, then prompt." >&2
  echo 'Use status --inventory for passive JSON without credentials.'
  echo 'Use --json for one result on stdout and progress on stderr.' >&2
  exit "${1:-2}"
}
if [[ ${1:-} == --help || ${1:-} == -h ]]; then usage 0 2>&1; fi
if [[ $action == create ]]; then
  if [[ -n ${BYOM_REGISTRY_AUTH_FILE:-} ]]; then
    [[ -f "$BYOM_REGISTRY_AUTH_FILE" && -r "$BYOM_REGISTRY_AUTH_FILE" ]] || fail 'Cannot read BYOM_REGISTRY_AUTH_FILE'
  fi
  image=${1:-}
  is_pinned_image "$image" || usage
  shift
fi
while (($#)); do
  case "$1" in
    -h|--help) usage 0 2>&1 ;;
    --inventory) enable_inventory "$action"; shift; continue ;;
    --json) enable_json; shift; continue ;;
    --sslip) [[ $action == create ]] || usage; sslip=true; shift; continue ;;
  esac
  [[ $# -ge 2 && -n "$2" && "$2" != --* ]] || usage
  case "$1" in
    --location|--type|--hostname) [[ $action == create ]] || usage ;;
  esac
  case "$1" in
    --name) name=$2 ;; --location) location=$2 ;; --type) type=$2 ;;
    --token) token_file=$2 ;; --ssh-key-file) key_file=$2 ;;
    --hostname) hostname=$2 ;; *) usage ;;
  esac
  shift 2
done
[[ "$name" =~ ^[a-z][a-z0-9-]*$ && "$location" =~ ^[a-z0-9]+$ && "$type" =~ ^[a-z0-9]+$ ]] || usage
if $sslip; then [[ -z "$hostname" ]] || usage
elif [[ -n "$hostname" ]]; then [[ "$hostname" =~ ^[a-z0-9][a-z0-9.-]+\.[a-z]+$ ]] || usage; fi
require_commands hcloud
HCLOUD_TOKEN=$(read_token "$token_file" "${HCLOUD_TOKEN:-}" 'Hetzner project Read & Write token')
export HCLOUD_TOKEN
# Authenticate before creating local keys or cloud resources.
# Only an absent resource may be created. A failed lookup or foreign label is fatal.
has_owned_resource() {
  local kind=$1 target=${2:-$key_name} names owner
  names=$(hcloud "$kind" list -o noheader -o columns=name) || exit 1
  [[ $'\n'"$names"$'\n' == *$'\n'"$target"$'\n'* ]] || return 1
  if [[ -n $deployment ]]; then
    owner=$(hcloud "$kind" describe "$target" -o 'format={{index .Labels "byom-owner"}}') || exit 1
    check_deployment "$owner"
  fi
  owner=$(hcloud "$kind" describe "$target" -o 'format={{index .Labels "lean-byom"}}') || exit 1
  [[ $owner == "$name" ]] || fail "Refusing to manage unowned $kind: $target"
}

exists=false
state=absent
key_name="byom-$name"
labels=()
if [[ -n $deployment ]]; then labels=(--label "byom-owner=$deployment"); fi
if has_owned_resource server "$name"; then
  exists=true
  state=$(hcloud server describe "$name" -o 'format={{.Status}}')
fi
if $inventory; then
  $exists || inventory_result "" destroyed
  server_id=$(hcloud server describe "$name" -o 'format={{.ID}}')
  case "$state" in
    off) inventory_result "$server_id" stopped ;;
    running) inventory_result "$server_id" started ;;
    *) inventory_result "$server_id" "$state" ;;
  esac
fi
if [[ $action == status ]]; then
  case "$state" in
    absent) echo "No deployment for $name (destroyed or never created)."; result destroyed; exit 0 ;;
    off) echo "Server $name is created (stopped)."; result stopped; exit 0 ;;
    running) ;;
    *) echo "Server $name is $state."; result "$state"; exit 0 ;;
  esac
fi
if [[ $action == destroy ]]; then
  [[ $state == absent || $state == off ]] || fail "Stop $name before destroying the deployment."
  # Check every owner before deleting anything. Missing resources are fine on retry.
  firewall=false
  ssh_key=false
  if has_owned_resource firewall; then firewall=true; fi
  if has_owned_resource ssh-key; then ssh_key=true; fi
  if $exists; then hcloud server delete "$name"; fi
  if $firewall; then hcloud firewall delete "$key_name"; fi
  if $ssh_key; then hcloud ssh-key delete "$key_name"; fi
  result destroyed
  exit 0
fi
if [[ $action == stop ]]; then
  if ! $exists; then echo "No server named $name."; result destroyed; exit 0; fi
  [[ "$state" == off ]] || hcloud server shutdown "$name" --wait --wait-timeout 2m
  echo "Stopped Hetzner server $name."
  result stopped
  exit 0
fi
if ! $exists && [[ $action != create ]]; then
  fail "No server named $name. Run ./byom hetzner create IMAGE with --sslip or --hostname HOST."
fi

if ! $exists && ! $sslip && [[ -z "$hostname" ]]; then
  echo 'Supply --sslip or --hostname HOST for a new server.' >&2
  exit 2
fi
if [[ $action != create ]]; then require_commands curl jq; fi
require_commands ssh
if [[ $action == create ]]; then require_commands tar; fi
if [[ -z "$key_file" ]]; then
  key_file="$HOME/.ssh/byom-$name"
  if ! $exists && [[ ! -e "$key_file" && ! -e "$key_file.pub" ]]; then
    require_commands ssh-keygen
    mkdir -p "$HOME/.ssh"
    echo "Creating deployment SSH key at $key_file."
    ssh-keygen -q -t ed25519 -N '' -f "$key_file"
  fi
fi
[[ -f "$key_file" ]] || fail "Supply the deployment SSH key ($key_file)."
remote() { hetzner_ssh "$name" "$key_file" "$@"; }
dir=/opt/lean-byom/providers/hetzner

requested_host() {
  if $sslip; then
    local ip
    ip=$(hcloud server describe "$name" -o 'format={{.PublicNet.IPv4.IP}}')
    [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo 'Server has no public IPv4.' >&2; return 1; }
    printf '%s.sslip.io\n' "$ip"
  else
    printf '%s\n' "$hostname"
  fi
}

provision() {
  local architecture public_key existing
  require_commands ssh-keygen
  architecture=$(hcloud server-type describe "$type" -o 'format={{.Architecture}}')
  [[ "$architecture" == x86 ]] || { echo 'The shared image currently requires an x86 server type' >&2; exit 1; }
  public_key=$(ssh-keygen -y -f "$key_file")
  if has_owned_resource ssh-key; then
    existing=$(hcloud ssh-key describe "$key_name" -o 'format={{.PublicKey}}')
    [[ "$existing" == "$public_key" ]] || { echo "SSH key $key_name already exists with different material" >&2; exit 1; }
  else hcloud ssh-key create --name "$key_name" --public-key "$public_key" --label "lean-byom=$name" "${labels[@]}" 2>&1; fi
  if ! has_owned_resource firewall; then
    hcloud firewall create --name "$key_name" --rules-file "$root/providers/hetzner/firewall.json" --label "lean-byom=$name" "${labels[@]}" 2>&1
  fi
  hcloud server create --name "$name" --location "$location" --type "$type" --image ubuntu-24.04 \
    --start-after-create=false --ssh-key "$key_name" --firewall "$key_name" --label "lean-byom=$name" "${labels[@]}" 2>&1
}

key=
if ! $exists; then
  key=$(new_api_key)
  provision
  state=off
fi
if [[ $state == off ]]; then
  # create uses the VM to stage files. An unsuccessful start also returns it to off.
  # shellcheck disable=SC2317
  restore_power() {
    local status=$?
    trap - EXIT
    if [[ $action == create || $status != 0 ]]; then
      if [[ $(hcloud server describe "$name" -o 'format={{.Status}}') != off ]]; then
        hcloud server shutdown "$name" --wait --wait-timeout 2m 2>&1 || status=1
      fi
    fi
    if [[ $action == create && $status == 0 ]]; then result stopped; fi
    exit "$status"
  }
  trap restore_power EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  hcloud server poweron "$name" 2>&1
elif [[ $state != running ]]; then
  echo "FAIL: Server $name is $state. Retry when its power state settles." >&2
  exit 1
fi

if [[ $action != status ]]; then
  ready=false
  for ((attempt=0; attempt<60; attempt++)); do
    if remote true 2>/dev/null; then ready=true; break; fi
    sleep 2
  done
  $ready || fail "SSH startup timed out. Check access to $name with $key_file and its .known_hosts file."
fi

exec 3>&1
installed=$(remote "if test -f $dir/.env; then cat $dir/.env; fi" 2>&3)
installed_host=$(sed -n 's/^BYOM_HOST=//p' <<< "$installed")
if $sslip || [[ -n "$hostname" ]]; then hostname=$(requested_host); else hostname=$installed_host; fi
if [[ -z "$hostname" ]]; then
  echo "No staged release on $name. Run ./byom hetzner create IMAGE --sslip or use --hostname HOST." >&2
  exit 1
fi
[[ "$hostname" =~ ^[a-z0-9][a-z0-9.-]+\.[a-z]+$ ]] || {
  echo 'Supply --sslip or --hostname HOST when creating the server.' >&2
  exit 1
}

if [[ -n "$installed" ]]; then
  key=$(sed -n 's/^LEAN_SERVER_API_KEY=//p' <<< "$installed")
elif $exists && [[ "$action" == create ]]; then
  key=$(new_api_key)
fi
[[ -n "$key" && "$key" != *[[:cntrl:]]* ]] || fail 'Missing or invalid Lean API key.'

if [[ $action == create ]]; then
  # Stage again if the VM setup changed, even for the same image.
  config=$(cat "$root/providers/hetzner/"{Caddyfile,bootstrap.sh,stage.sh} | cksum | awk '{print $1}')
  if [[ "$installed_host" == "$hostname" ]] &&
     grep -Fxq "BYOM_IMAGE=$image" <<< "$installed" &&
     grep -Fxq "BYOM_CONFIG=$config" <<< "$installed"; then
    echo "Release staged on $name for $hostname."
    if [[ $state == running ]]; then result started; fi
    exit 0
  fi
  [[ $state == off ]] || { echo "Stop $name before changing its release." >&2; exit 1; }
  remote "mkdir -p $dir"
  tar -C "$root/providers/hetzner" -cf - Caddyfile bootstrap.sh stage.sh |
    remote "tar -xf - -C $dir"
  remote "bash $dir/bootstrap.sh"
  if [[ -n ${BYOM_REGISTRY_AUTH_FILE:-} ]]; then
    remote "set -e; auth=\$(mktemp /run/byom.XXXXXX); trap 'rm -f \$auth' EXIT; cat >\$auth; podman pull --authfile \$auth '$image'" < "$BYOM_REGISTRY_AUTH_FILE"
  else
    remote "podman pull '$image'"
  fi
  printf '%s\n' "BYOM_HOST=$hostname" "BYOM_IMAGE=$image" "BYOM_CONFIG=$config" "LEAN_SERVER_API_KEY=$key" |
    remote "bash $dir/stage.sh"
  echo "Release staged on $name for $hostname."
  exit 0
fi

url="https://$hostname"
if [[ $action == start ]]; then remote 'podman pod start byom >/dev/null' 2>&1; fi
verify_lean hetzner "$action" "$url" "$key"
