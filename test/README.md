# Verification

Run the lifecycle test from the repository root. It uses Fly and HTTP
fixtures and requires Bash and `jq`.

```sh
bash test/fly.sh
shellcheck -x byom providers/common.sh providers/fly/*.sh test/*.sh
```

The fixtures verify JSON output, ownership, route conflicts, configuration
repair, credential recovery, and both lifecycle pairs.

The image build checks that Kimina preserves a targeted Mathlib import
and keeps the next command on line 3. On a live worker, verify those
behaviors with the Prime and Broken examples.

For a running deployment, use `./byom fly status` with the same app and
a valid Fly app token. For an awake Machine it sends a small proof
to `/api/check` to verify authentication and REPL readiness. The
[HTTP examples](../examples/README.md) cover actual proof checks,
diagnostics, and proof holes.

Run all four examples against an existing worker with `LEAN_URL` and
`LEAN_API_KEY` set. The test checks the verdicts and the error on line 3.

```sh
bash test/protocol.sh
```
