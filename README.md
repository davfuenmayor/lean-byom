# Lean BYOM (Bring Your Own Machine for Lean)

Lean BYOM runs a Lean proof-checking service on infrastructure you control.
Send Lean source to Kimina's HTTP API and get back diagnostics, source
positions, and proof holes. The image includes Lean 4.26.0 and prebuilt
Mathlib for Linux amd64. [Examples](examples/README.md)

## Run BYOM

On Fly, supply an existing app. BYOM adds a Lean Machine to that app and
manages its lifecycle.

Run BYOM on Linux or macOS with Bash, standard Unix utilities, the Fly CLI,
`jq`, and `curl`. For a generated API key, install OpenSSL. The
[Fly setup guide](providers/fly/README.md) covers account setup and remote
image builds.

A worker is **created** or **destroyed**. A newly created worker is **stopped**.
Repeating `create` with the same configuration leaves a **started** worker running.

Providers with automatic sleep can give more detail about a started worker.
Fly reports **awake** or **asleep**. Traffic wakes a sleeping worker.
After an explicit stop, run `start` to restore service.

| Command | State it ensures |
| --- | --- |
| `create IMAGE` | Stages a pinned release. Stop an existing Machine before changing its image. |
| `start` | Starts the worker and prints its URL and API key after an authenticated request succeeds. |
| `stop` | Stops the Machine and keeps the staged release available. |
| `status` | Reports the Machine state. Checks HTTPS and the API key when awake. |
| `destroy` | Removes a stopped Machine created by Lean BYOM. |

Run commands as `./byom fly COMMAND` from the repo root. The default command
is `start`. Run `./byom fly --help` for options. The Fly app, its public IPs,
and the published image belong to account setup.

## Automation

Add `--json` to a lifecycle command for one JSON object on stdout. Progress
goes to stderr. Use `jq` on the runner for this mode. Invalid arguments exit
with code 2. A failed operation exits nonzero. Read credentials only after
successful verification.

On Fly, set `FLY_APP` or pass `--app NAME` to override it. Pass a token file
with `--token FILE`, set `FLY_API_TOKEN`, or enter the token at the prompt.

```sh
./byom fly status --app YOUR-APP --token fly.token --json
```

A sleeping worker returns `{"state":"started","activity":"asleep"}`. An
awake worker that passes the check also returns `url` and `api_key`.
When settings differ from the Fly profile, `drift` lists the affected sections.

## Reference

- [Server API and image](server/README.md)
- [Fly setup and operation](providers/fly/README.md)
- [Request examples](examples/README.md)
- [Verification](test/README.md)

## License

Lean BYOM uses the [MIT license](LICENSE). Kimina retains its
[upstream MIT notice](server/KIMINA-LICENSE).

