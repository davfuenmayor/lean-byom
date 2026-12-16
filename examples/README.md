# Check Lean files over HTTP

Use the URL and API key from the operator. On Slurm, keep the tunnel
open and use the local HTTP URL. Run these commands
from the repository root with Bash, `curl` and `jq`. Replace the example URL,
including the port if present, and enter the key at the prompt. Give the
request a source file from this directory. The function below sends the file
verbatim in the `code` field and reports the first result.

```bash
export LEAN_URL='https://YOUR-APP.fly.dev:8443'
read -rs -p 'API key: ' LEAN_API_KEY
echo
export LEAN_API_KEY
curl -fsS "$LEAN_URL/health"

check() {
  jq -n --arg id "$1" --rawfile code "$1" \
    '{snippets: [{id: $id, code: $code}], timeout: 180}' |
    curl -fsS "$LEAN_URL/api/check" \
      -H "Authorization: Bearer $LEAN_API_KEY" \
      -H 'Content-Type: application/json' \
      --data-binary @- |
    jq '.results[0]'
}
```

| File | What to look for |
| --- | --- |
| [Core.lean](Core.lean) | An accepted proof using Lean's standard library. |
| [Prime.lean](Prime.lean) | An accepted proof using a targeted Mathlib import. |
| [Broken.lean](Broken.lean) | A diagnostic with severity `error` on line 3. |
| [Incomplete.lean](Incomplete.lean) | A proof hole from `sorry`. |

```bash
check examples/Core.lean
check examples/Prime.lean
check examples/Broken.lean
check examples/Incomplete.lean
```

For a proof verdict, inspect the individual result. Kimina can return HTTP
200 with a Lean error. Check `error` for worker failures, then
`response.messages` for errors and `response.sorries` for admitted proofs.
Lean can also report an admitted proof as a warning. Review the theorem's
statement and any axioms separately.

## Send more than one proof

Pass multiple entries in `snippets` and use `id` to match each result
to its file. This example sends two proofs that use Lean's standard library.

```bash
jq -n --rawfile core examples/Core.lean --rawfile hole examples/Incomplete.lean \
  '{snippets: [{id: "core", code: $core}, {id: "hole", code: $hole}]}' |
  curl -fsS "$LEAN_URL/api/check" \
    -H "Authorization: Bearer $LEAN_API_KEY" \
    -H 'Content-Type: application/json' \
    --data-binary @-
```

