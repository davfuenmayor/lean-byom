# Lean server reference

The server is Kimina. It accepts Lean source in an authenticated JSON
request, runs it with Lean 4.26.0 and Mathlib, and returns results in JSON.
Use the base URL and API key from the operator. [Kimina upstream](https://github.com/project-numina/kimina-lean-server)

| Endpoint | Behavior |
| --- | --- |
| `GET /health` | Unauthenticated service readiness. |
| `POST /api/check` | Checks source. Send `Authorization: Bearer API_KEY`. |

A verification request carries a nonempty `snippets` array with a unique `id` and
`code` per file. Match `results` to requests by `id`. Worker
failures appear as `error`. For a Lean verdict, inspect
`response.messages` for error diagnostics and `response.sorries` for proof
holes. Lean can also report an admitted proof as a warning.
[Request examples](../examples/README.md)

## Image

The [Dockerfile](Dockerfile) builds [Kimina at fb2393d](https://github.com/project-numina/kimina-lean-server/tree/fb2393de3461db35eda4c714e3fd21187e92ec90)
with Lean, the community REPL and Mathlib at v4.26.0. It uses Kimina's
setup script and locked Python dependencies. Prisma uses Node during the
remote build to generate Kimina's Python client. Node stays in the build
stage. The deployer needs no local Node installation.

The [patch](kimina-split.patch) preserves imports such as
`import Mathlib.Data.Nat.Prime.Basic`. Upstream expands these to the
entire library. Kimina restores source positions using the original
header length.

The server listens on port 8000. `LEAN_SERVER_API_KEY` supplies the worker
key. Fly terminates HTTPS and forwards port 8443 to 8000. The Fly profile
uses one REPL with an 8 GiB virtual address-space limit on a 4 GiB Machine
with no attached volume.

The API key controls access to the service. Lean code can execute commands,
so run the worker for a person or group that trusts one another.

