# Lean BYOM (Bring Your Own Machine)

Run Lean 4.26.0 with prebuilt Mathlib on infrastructure you control.
Users submit Lean source to Kimina over HTTPS or an SSH tunnel and receive diagnostics
and proof results.

## Prepare the runner

Choose a provider and follow its guide. The runner is the trusted Linux or
macOS computer that runs BYOM. It needs Bash and standard Unix utilities.
You can set up the provider account on another computer.

| Setup guide | Access to prepare | Additional tools on the runner |
| --- | --- | --- |
| [Fly](providers/fly/README.md) | Existing app and app-scoped deploy token | Fly CLI, `curl` and `jq` |
| [Hetzner Cloud](providers/hetzner/README.md) | Project and Read & Write token | `hcloud`, OpenSSH, `tar`, `curl` and `jq` |
| [Slurm](providers/hpc/README.md) ([FAU](providers/hpc/FAU.md)) | SSH access to login and compute nodes | OpenSSH, `curl` and `jq` |

The [slim image](server/README.md#mathlib-variants) supports the
[examples](examples/README.md) on all three providers. Choose the full
image on Hetzner or Slurm if you need arbitrary Mathlib imports.

Use a published amd64 image pinned as `REGISTRY/IMAGE@sha256:DIGEST`.
Fly can build the [server image](server/Dockerfile) remotely. The runner
needs no local container runtime or Lean installation. Slurm also accepts
a shared SIF.
Install OpenSSL on the runner to generate a key or supply `LEAN_API_KEY`.

Use short-lived provider tokens. On Fly and Hetzner, `--token FILE`
takes precedence over `FLY_API_TOKEN` or `HCLOUD_TOKEN`. BYOM prompts
if neither is available.

## Manage a worker

Run `./byom PROVIDER COMMAND` from the repository root. Omitting the
command runs `start`. Use `./byom PROVIDER --help` for options.

The lifecycle commands request a state. Repeating `create` with the
same settings preserves a running worker. Use `status` to inspect it.

| Command | What happens |
| --- | --- |
| `create IMAGE` | Stages the release. A new worker stays offline. Stop before changing the release. |
| `start` | Starts or reuses the worker and prints verified credentials. |
| `status` | Reports the state and checks a running worker without waking a sleeping one. |
| `stop` | Takes the worker offline and keeps the release for the next start. |
| `destroy` | Removes the stopped worker and its BYOM-managed resources. |

A **started** Fly Machine can be **awake** or **asleep**. Traffic wakes
it. After an explicit `stop`, only `start` restores service. On Hetzner,
**billing continues while stopped**. Use `destroy` to delete the VM.

## Give users access

Share the base `URL` and `API_KEY`. BYOM verifies them by checking a
small proof. The key survives restarts and image updates. To choose the
key yourself, set `LEAN_API_KEY` before the first `create`.

On Slurm, keep `./byom hpc start` running where the client can reach its
loopback HTTP URL. Use `start JOB_ID` to reconnect. `status` verifies the
worker through a temporary tunnel and omits credentials.

Keep provider tokens and SSH keys with the operator. Share a worker only
among users who trust each other. See the [examples](examples/README.md)
and [server reference](server/README.md) for client requests.

## Automation

Add `--json` to send progress to stderr and one result to stdout. This
requires `jq`. Check the exit code before reading credentials. The example
queries a Fly app using the operator's token file.

```sh
./byom fly status --app YOUR-APP --token "$HOME/byom.token" --json
```

A sleeping Machine returns `{"state":"started","activity":"asleep"}`.
An authenticated result includes `url` and `api_key`. On Fly, `drift`
lists settings that differ from the Machine profile. On Slurm,
`start --json` prints its result and keeps the tunnel open.

See the [test guide](test/README.md) for local and live checks.

## Automation

Use `status --inventory` with the usual target options for JSON containing
`state`, `id` and optional `activity`. This skips worker probes and omits
credentials. For Slurm select a workspace. On Fly, `destroying` still has
a Machine ID. Wait for `destroyed` with an empty ID before replacing it.
On Hetzner, inventory describes the VM. Retry an interrupted `destroy`
to remove the deployment’s remaining firewall and SSH key.

Set `BYOM_OWNER` to a unique lowercase identifier before creation and pass
it on every invocation to detect an unexpected deployment. The marker
guards against mistakes. Provider credentials still control access.

## License

[MIT](LICENSE) covers original code and documentation. Upstream projects
retain their own licenses. See [Kimina’s MIT notice](server/KIMINA-LICENSE).
