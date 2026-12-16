#!/usr/bin/env bash
# Run against an actual worker, using the same files as the HTTP examples.
set -euo pipefail
cd "$(dirname "$0")/../examples"
: "${LEAN_URL:?Set the worker URL}" "${LEAN_API_KEY:?Set the worker API key}"

check() {
  local name=$1
  jq -n --arg id "$name" --rawfile code "$name.lean" \
    '{snippets:[{id:$id,code:$code}],timeout:180}' |
    curl -fsS --max-time 380 "$LEAN_URL/api/check" \
      -H "Authorization: Bearer $LEAN_API_KEY" -H 'Content-Type: application/json' --data-binary @- |
    jq -e --arg id "$name" --arg warning "declaration uses 'sorry'" '
      .results[0] | .id == $id and .error == null and (.response |
        (.env | type == "number") and
        if $id == "Broken" then any(.messages[]?; .severity == "error" and .pos.line == 3)
        else
          all(.messages[]?; .severity != "error") and
          (((.sorries | length > 0) or any(.messages[]?; .data == $warning)) == ($id == "Incomplete"))
        end)' >/dev/null
  echo "$name passed"
}

check Core
check Incomplete
check Prime
check Broken
check Slim
