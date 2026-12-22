#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/provider"
cat > "$tmp/bin/hcloud" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
[[ "$HCLOUD_TOKEN" == test-token ]]
printf '%s\n' "$*" >> "$MOCK_STATE/calls"
p="$MOCK_STATE/provider"
case "$1 $2" in
  'server list') [[ ! -f "$p/power" ]] || echo lean-byom ;;
  'server-type describe') echo "${MOCK_ARCH:-x86}" ;;
  'ssh-key list'|'firewall list')
    if [[ -e "$p/$1" ]]; then echo byom-lean-byom; fi ;;
  'ssh-key create'|'firewall create')
    [[ "$*" == *'--label lean-byom=lean-byom'* ]]
    touch "$p/$1" ;;
  'firewall describe'|'ssh-key describe')
    if [[ "$*" == *byom-owner* ]]; then echo fixture; exit 0; fi
    if [[ "$*" == *Labels* ]]; then echo "${MOCK_RESOURCE_OWNER:-lean-byom}"; exit 0; fi
    ssh-keygen -y -f "$MOCK_STATE/key" ;;
  'ssh-key delete'|'firewall delete') rm "$p/$1" ;;
  'server create')
    [[ "$*" == *'--start-after-create=false'* && "$*" == *'--firewall byom-lean-byom'* ]]
    echo off > "$p/power" ;;
  'server delete')
    [[ $(cat "$p/power") == off ]]
    rm "$p/power" "$p/env" ;;
  'server shutdown')
    [[ "$*" == *'--wait --wait-timeout 2m'* ]]
    echo off > "$p/power"
    if [[ -f "$p/serving" ]]; then rm "$p/serving"; fi ;;
  'server poweron') echo running > "$p/power" ;;
  'server describe')
    case "$*" in
      *byom-owner*) echo fixture ;;
      *ID*) echo 101 ;;
      *Labels*) echo "${MOCK_OWNER:-lean-byom}" ;;
      *PublicNet*) echo 203.0.113.10 ;;
      *Status*) cat "$p/power" ;;
    esac ;;
  'server ssh')
    [[ "$4" == -i && $(cat "$p/power") == running ]]
    echo 'SSH connected' >&2
    command=${!#}
    case "$command" in
      'tar -xf '*) tar -tf - > "$MOCK_STATE/archive" ;;
      'podman pull '*) [[ ${MOCK_PULL_FAIL:-0} == 0 ]] || exit 1 ;;
      *'/stage.sh') cat > "$p/env" ;;
      *'.env'*) if [[ -f "$p/env" ]]; then cat "$p/env"; fi ;;
      *'podman pod start byom'*) touch "$p/serving" ;;
      'true'|'mkdir -p /opt/lean-byom/providers/hetzner'|'bash /opt/lean-byom/providers/hetzner/bootstrap.sh') : ;;
      *) echo "Unexpected SSH command: $command" >&2; exit 1 ;;
    esac ;;
  *) echo "Unexpected command: $*" >&2; exit 1 ;;
esac
MOCK
cat > "$tmp/bin/curl" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
[[ -f "$MOCK_STATE/provider/serving" && ${MOCK_VERIFY_FAIL:-0} == 0 ]]
[[ "$*" == *'https://203.0.113.10.sslip.io/api/check'* ]]
[[ "$*" == *'Authorization: Bearer test-key='* ]]
echo '{"results":[{"id":"ready","response":{"env":1}}]}'
MOCK
chmod +x "$tmp/bin/hcloud" "$tmp/bin/curl"
export LEAN_API_KEY=test-key=
unset BYOM_REGISTRY_AUTH_FILE
export PATH="$tmp/bin:$PATH" HCLOUD_TOKEN=test-token MOCK_STATE="$tmp"
ssh-keygen -q -t ed25519 -N '' -f "$tmp/key"
printf 'test-token\n' > "$tmp/token with spaces"
printf -v digest '%064d' 1
image="registry.example.org/lean-byom@sha256:$digest"
expected=$'=== Lean server credentials ===\nURL=https://203.0.113.10.sslip.io\nAPI_KEY=test-key=\n==============================='
run() { "$root/byom" hetzner "$@" --ssh-key-file "$tmp/key"; }

if run start > "$tmp/result" 2>&1; then exit 1; fi
if LEAN_API_KEY=$'invalid\nkey' run create "$image" --sslip > "$tmp/result" 2>&1; then exit 1; fi
if MOCK_ARCH=arm run create "$image" --sslip > "$tmp/result" 2>&1; then exit 1; fi
[[ -z $(ls -A "$tmp/provider") ]]
# Deliver the same deployment twice, then remove exactly the provider resources it created.
HCLOUD_TOKEN=invalid run create "$image" --sslip --token "$tmp/token with spaces" > "$tmp/result"
BYOM_OWNER=fixture run status --inventory | jq -e '.state == "stopped" and .id == "101"' >/dev/null
if MOCK_RESOURCE_OWNER=foreign run destroy; then exit 1; fi
if BYOM_OWNER=foreign run destroy; then exit 1; fi
[[ $(cat "$tmp/provider/power") == off && ! -f "$tmp/provider/serving" ]]
grep -Fq "BYOM_IMAGE=$image" "$tmp/provider/env"
grep -Fxq stage.sh "$tmp/archive"
if grep -q '^API_KEY=' "$tmp/result"; then exit 1; fi
run create "$image" --json > "$tmp/result"
jq -se 'length == 1 and .[0].state == "stopped"' "$tmp/result" >/dev/null
[[ $(grep -Fc 'podman pull' "$tmp/calls") == 1 ]]
sed 's/^BYOM_CONFIG=.*/BYOM_CONFIG=old/' "$tmp/provider/env" > "$tmp/old"
cp "$tmp/old" "$tmp/provider/env"
run create "$image" > "$tmp/result"
[[ $(grep -Fc 'podman pull' "$tmp/calls") == 2 ]]
run destroy
run destroy
[[ -z $(ls -A "$tmp/provider") && -s "$tmp/key" ]]

run create "$image" --sslip > "$tmp/result"
export LEAN_API_KEY=ignored-after-creation
cp -R "$tmp/provider" "$tmp/staged"
run start > "$tmp/result"
[[ $(cat "$tmp/result") == *"$expected" ]]
run status --json | jq -e '.state == "started" and .api_key == "test-key="' >/dev/null
if run destroy > "$tmp/result" 2>&1; then exit 1; fi
printf -v other '%064d' 2
other="registry.example.org/lean-byom@sha256:$other"
if run create "$other" > "$tmp/result" 2>&1; then exit 1; fi
run start > "$tmp/result"
[[ $(cat "$tmp/result") == *"$expected" ]]
run stop
run stop
diff -r "$tmp/staged" "$tmp/provider"
if MOCK_OWNER=someone-else run destroy > "$tmp/result" 2>&1; then exit 1; fi
if MOCK_PULL_FAIL=1 run create "$other" > "$tmp/result" 2>&1; then exit 1; fi
diff -r "$tmp/staged" "$tmp/provider"
run create "$other" > "$tmp/result"
grep -Fq "BYOM_IMAGE=$other" "$tmp/provider/env"
grep -Fxq 'LEAN_SERVER_API_KEY=test-key=' "$tmp/provider/env"
cat > "$tmp/bin/sleep" <<'MOCK'
#!/bin/sh
exit 0
MOCK
chmod +x "$tmp/bin/sleep"
if MOCK_VERIFY_FAIL=1 run start > "$tmp/result" 2>&1; then exit 1; fi
if grep -q '^API_KEY=' "$tmp/result"; then exit 1; fi
run stop
run destroy
[[ -z $(ls -A "$tmp/provider") && -s "$tmp/key" ]]
# Retry after VM deletion succeeded but firewall and key deletion did not.
touch "$tmp/provider/firewall" "$tmp/provider/ssh-key"
if MOCK_RESOURCE_OWNER=foreign run destroy; then exit 1; fi
if BYOM_OWNER=foreign run destroy; then exit 1; fi
[[ -e "$tmp/provider/firewall" && -e "$tmp/provider/ssh-key" ]]
BYOM_OWNER=fixture run destroy
[[ -z $(ls -A "$tmp/provider") ]]
echo 'Hetzner create/destroy and start/stop pairs passed.'
