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
stage. The runner needs no local Node installation.

The [patch](kimina-split.patch) preserves imports such as
`import Mathlib.Data.Nat.Prime.Basic`. Upstream expands these to the
entire library. Kimina restores source positions using the original
header length.

## Mathlib variants

Choose the variant at build time. Both use the same API and work offline.

| Build argument | Available imports |
| --- | --- |
| `MATHLIB=slim` | `MathlibSlim`, the four modules it imports and their dependencies. |
| `MATHLIB=full` (Dockerfile default) | All of Mathlib, including `import Mathlib`, plus `MathlibSlim`. |

[**MathlibSlim.lean**](MathlibSlim.lean) lists the showcase imports, one
per line. It covers natural primes, polynomial identities, linear arithmetic
and numeric normalization. The [example](../examples/Slim.lean) exercises
all four. Use specific imports or `import MathlibSlim` on slim workers.
Neither `import Mathlib` nor `import Mathlib.Tactic` is available there.

The [setup patch](kimina-setup.patch) passes the selected modules to
Mathlib’s cache and to Lake. An unrestricted `lake build` would rebuild
the whole library. The image build checks the showcase proof before packaging.

## Runtime configuration

On Fly and Hetzner, Kimina listens on port 8000. Fly terminates TLS on port 8443. On Hetzner,
Caddy terminates TLS on port 443 and forwards requests over loopback
inside the same Podman pod.

On Slurm, Kimina binds a job-specific loopback port. SSH forwards it
to a local HTTP endpoint on the runner.

All providers run one REPL. `LEAN_SERVER_MAX_REPL_MEM=8G` limits virtual
address space. The [Fly Machine](../providers/fly/machine.json) has 4 GiB
of RAM and the [Hetzner container](../providers/hetzner/stage.sh) has a
3 GiB memory limit. BYOM passes the worker key as `LEAN_SERVER_API_KEY`.

The API key controls access to the service. Lean code can execute commands,
so run the worker for a person or group that trusts one another.

