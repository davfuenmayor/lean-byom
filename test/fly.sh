#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -r -- "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/state"

cat > "$tmp/bin/fly" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
[[ $FLY_API_TOKEN == 'FlyV1 test-token' ]]
printf '%s\n' "$1 $2" >> "$CALLS"
file="$STATE/lean.json"
case "$1 $2" in
  'machine list')
    if [[ ${MOCK_FAIL:-} == empty ]]; then exit 0; fi
    jq -s '.' "$STATE"/*.json
    if [[ -f "$file" && $(jq -r .state "$file") == created ]]; then
      if [[ ${MOCK_FAIL:-} == staging ]]; then
        rm "$file"
      else
        jq '.state = "stopped"' "$file" > "$file.tmp"
        mv "$file.tmp" "$file"
      fi
    fi ;;
  'machine wait'|'machine start'|'machine stop')
    [[ $3 == lean1 ]]
    state=stopped
    [[ $2 != start ]] || state=started
    jq --arg state "$state" '.state = $state' "$file" > "$file.tmp"
    mv "$file.tmp" "$file" ;;
  'machine destroy')
    [[ $3 == lean1 && $(jq -r .state "$file") == stopped ]]
    rm "$file" ;;
  'machine cordon'|'machine uncordon')
    [[ $3 == lean1 ]]
    jq --arg command "$2" '.cordoned = ($command == "cordon")' "$file" > "$file.tmp"
    mv "$file.tmp" "$file" ;;
  *) exit 1 ;;
esac
MOCK
cat > "$tmp/bin/curl" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
if [[ ${!#} == https://api.machines.dev/v1/apps/test-app/machines/lean1 ]]; then
  file="$STATE/lean.json"
  jq -e --slurpfile previous "$file" '
    select(.skip_launch and .skip_service_registration and $previous[0].state == "stopped") |
    .config as $config | $previous[0] | .config = $config
  ' > "$file.tmp"
  mv "$file.tmp" "$file"
  cat "$file"
  exit 0
fi
if [[ ${!#} == https://api.machines.dev/v1/apps/test-app/machines ]]; then
  [[ ! -f "$STATE/lean.json" ]]
  echo 'machine create' >> "$CALLS"
  jq -ce '
    select(.skip_launch and .skip_service_registration and
      .config.env.LEAN_SERVER_API_KEY == "test-key" and
      .config.services[0].autostart and .config.services[0].autostop == "suspend" and
      .config.services[0].ports[0].port == 8443) |
    {id:"lean1",name:.name,state:"created",cordoned:true,config:.config}
  ' > "$STATE/lean.json"
  cat "$STATE/lean.json"
  exit 0
fi
[[ $(jq -r .state "$STATE/lean.json") == started ]]
[[ $* == *https://test-app.fly.dev:8443/api/check* && $* == *'Authorization: Bearer test-key'* ]]
if [[ -f "$STATE/retry" ]]; then
  rm "$STATE/retry"
  exit 1
fi
if [[ ${PROBE_FAIL:-0} == 1 ]]; then
  printf '%s\n' '{"results":[{"id":"ready","time":0.1,"response":{"env":1,"messages":[{"severity":"error"}]}}]}'
  exit 0
fi
jq -e '.timeout == 90 and .snippets == [{id:"ready",code:"example : True := by trivial"}]' <<< "${!#}" >/dev/null
printf '{"results":[{"id":"ready","time":0.1,"response":{"env":1}}]}\n'
MOCK
printf '#!/usr/bin/env bash\nexit 0\n' > "$tmp/bin/sleep"
chmod +x "$tmp/bin/"*
export PATH="$tmp/bin:$PATH" STATE="$tmp/state" CALLS="$tmp/calls" FLY_APP=test-app LEAN_API_KEY=test-key
printf 'FlyV1 test-token\n' > "$tmp/fly.token"
printf '%s\n' '{"id":"isabelle1","name":"isabelle-byom","state":"started","config":{"services":[{"ports":[{"port":443}]}]}}' > "$STATE/isabelle.json"
cp "$STATE/isabelle.json" "$tmp/original"
byom=("$root/byom" fly)
run() { FLY_API_TOKEN='FlyV1 test-token' "${byom[@]}" "$@"; }
printf -v digest '%064d' 1
printf -v other '%064d' 2
image="registry.example/test-app@sha256:$digest"
update="registry.example/test-app@sha256:$other"

if FLY_APP='' run status; then exit 1; fi
run status --json | jq -e '.state == "destroyed"' >/dev/null
if run start; then exit 1; fi
if run stop --instance isabelle1; then exit 1; fi
if run destroy --instance isabelle1; then exit 1; fi
# Even an exact name and route match cannot substitute for ownership.
printf '%s\n' '{"id":"other","name":"lean-byom","state":"started","config":{"services":[{"ports":[{"port":8443}]}]}}' > "$STATE/other.json"
if run stop --instance other; then exit 1; fi
if run create "$image"; then exit 1; fi
[[ ! -e "$STATE/lean.json" ]]
rm "$STATE/other.json"
if run create 'registry.example/test-app:latest'; then exit 1; fi
if MOCK_FAIL=staging run create "$image" --json > "$tmp/result" 2> "$tmp/error"; then exit 1; fi
[[ ! -s "$tmp/result" ]]
grep -Fq 'fly logs --app test-app --instance lean1 --no-tail' "$tmp/error"
: > "$CALLS"
run stop
run destroy
BYOM_OWNER=fixture FLY_API_TOKEN=wrong "${byom[@]}" create "$image" --token "$tmp/fly.token"
BYOM_OWNER=fixture run status --inventory | jq -e '.state == "stopped" and (.id | length > 0)' >/dev/null
# Empty responses and in-progress deletions cannot confirm removal.
if MOCK_FAIL=empty run status --inventory > "$tmp/result-empty"; then exit 1; fi
[[ ! -s "$tmp/result-empty" ]]
cp "$STATE/lean.json" "$tmp/original-machine"
jq '.state="destroying"' "$tmp/original-machine" > "$STATE/lean.json"
BYOM_OWNER=fixture run status --inventory | jq -e '.state == "destroying" and .id != ""' >/dev/null
if BYOM_OWNER=fixture run create "$image"; then exit 1; fi
cp "$tmp/original-machine" "$STATE/lean.json"
if BYOM_OWNER=other run destroy; then exit 1; fi
run create "$image"
[[ $(grep -c '^machine create$' "$CALLS") == 1 ]]
jq -e '.state == "stopped"' "$STATE/lean.json" >/dev/null
jq -e '.cordoned == true' "$STATE/lean.json" >/dev/null
run destroy
run destroy
[[ ! -e "$STATE/lean.json" ]]
cmp "$tmp/original" "$STATE/isabelle.json"

run create "$image"
# Repeating create with the same release repairs the profile and preserves operator environment.
jq '.config.guest.cpus=1 | .config.env.EXTRA="keep"' "$STATE/lean.json" > "$tmp/edited"
mv "$tmp/edited" "$STATE/lean.json"
run status --json | jq -e '.drift == ["guest"]' >/dev/null
run create "$image" --json | jq -e '.state == "stopped"' >/dev/null
jq -e '.config.guest.cpus == 2 and .config.env.EXTRA == "keep"' "$STATE/lean.json" >/dev/null
cp "$STATE/lean.json" "$tmp/staged"
touch "$STATE/retry"
run start > "$tmp/result"
grep -Fx 'URL=https://test-app.fly.dev:8443' "$tmp/result"
grep -Fx 'API_KEY=test-key' "$tmp/result"
run start >/dev/null
[[ $(grep -c '^machine start$' "$CALLS") == 1 ]]
run status --instance lean1 > "$tmp/result"
grep -Fq 'PASS: Public HTTPS and API key authentication.' "$tmp/result"
run status --json | jq -se 'length == 1 and .[0].api_key == "test-key"' >/dev/null
if PROBE_FAIL=1 run status --json > "$tmp/result" 2> "$tmp/error"; then exit 1; fi
[[ ! -s "$tmp/result" ]]
if grep -q '^API_KEY=' "$tmp/result"; then exit 1; fi
jq '.state="suspended"' "$STATE/lean.json" > "$tmp/sleeping"
mv "$tmp/sleeping" "$STATE/lean.json"
run status | grep -Fq 'started (asleep)'
[[ $(grep -c '^machine start$' "$CALLS") == 1 ]]
if run create "$update"; then exit 1; fi
if run destroy; then exit 1; fi
run stop
run stop
jq -e '.cordoned == true' "$STATE/lean.json" >/dev/null
cmp "$tmp/staged" "$STATE/lean.json"
[[ $(grep -c '^machine stop$' "$CALLS") == 1 ]]
[[ $(grep -c '^machine cordon$' "$CALLS") == 1 ]]
run status | grep -Fq "created (stopped"
run create "$update"
jq -e --arg digest "sha256:$other" '
  .state == "stopped" and .config.metadata.lean_byom_release == $digest
    and .config.env.LEAN_SERVER_API_KEY == "test-key"
' "$STATE/lean.json" >/dev/null
run start >/dev/null
[[ $(grep -c '^machine uncordon$' "$CALLS") == 2 ]]
run stop
run destroy
cmp "$tmp/original" "$STATE/isabelle.json"
echo 'Lean Fly lifecycle, authentication and shared-app checks passed.'
