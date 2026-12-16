# Run Lean on Hetzner Cloud

BYOM creates an Ubuntu VM, registers an SSH key and opens ports 22, 80
and 443. It installs Podman on the VM and runs Lean and Caddy in one
pod. Caddy handles TLS and forwards requests over loopback. You need
no local container runtime.

## 1. Prepare the project

The project owner sets up access in a browser. The runner is the computer
that runs BYOM. It can be a different machine.

1. Open [Hetzner Console](https://console.hetzner.com/). Select an existing
   project or choose **New project**, enter `byom` and click **Add project**.
2. Go to **Security → API tokens → Generate API token**. Enter a description
   such as `byom-setup` and choose **Read & Write**.
3. Generate the token and copy it before closing the dialog. Hetzner shows
   it once. Save just the token in `$HOME/hetzner.token` on the BYOM runner.

The [token](https://docs.hetzner.com/cloud/api/getting-started/generating-api-token/)
selects the project and can manage **all** its resources. Keep it with
the operator. Users only need the worker credentials.

## 2. Prepare the runner

Use Linux or macOS with Bash, [`hcloud`](https://github.com/hetznercloud/cli/releases/latest),
OpenSSH, `tar`, `jq` and `curl`. Install OpenSSL to generate an API key or set `LEAN_API_KEY`.

Check access from the repository root. A new project lists no servers.
No saved `hcloud` context is required.

```sh
export HCLOUD_TOKEN="$(cat "$HOME/hetzner.token")"
hcloud server list
```

BYOM also accepts `--token FILE`, which takes precedence over `HCLOUD_TOKEN`.
It prompts if neither is supplied.

**Keep the SSH key across runs.** On first creation BYOM generates
`~/.ssh/byom-lean-byom` if missing. Save the private key and its adjacent
`.known_hosts` file. A replacement token cannot recover the key.
On a disposable runner, mount persistent storage at `~/.ssh` or pass
`--ssh-key-file PATH` with an existing private key to `create`, `start`
and `status`.

## 3. Create the worker

Choose [slim or full Mathlib](../../server/README.md#mathlib-variants).
Set `IMAGE` to the published amd64 image by digest. For a private image, export `BYOM_REGISTRY_AUTH_FILE`
with the path to a Podman auth file containing only that registry's credentials.
BYOM copies it over SSH to a temporary file on the VM and deletes it after the pull.

BYOM generates an API key on first creation. To supply your own, export
`LEAN_API_KEY` before creating the worker. Use a single line without control characters.

Use `--sslip` for automatic DNS. For your own domain, replace it with
`--hostname HOST` and point the DNS A record to the IP below before starting.

```sh
IMAGE='REGISTRY/lean-byom@sha256:PASTE_THE_DIGEST'
./byom hetzner create "$IMAGE" --sslip
hcloud server ip lean-byom
```

Creation stages the pod and powers off the VM. The default is a `cx23`
in `fsn1`. If unavailable, check capacity and pricing with
`hcloud server-type describe cpx22` and retry with `--type cpx22`.
You can also select another `--location`. Choose x86. [Container limits](stage.sh)
apply independently of VM size. To change the worker name, pass `--name NAME`
on every command.

## 4. Start and verify

`start` waits for a verified public connection before printing credentials.
`status` retrieves them again while running and leaves a stopped VM off.

```sh
./byom hetzner start
./byom hetzner status
```

Give users the printed HTTPS URL and API key. The VM keeps the key
across restarts and image changes.

## 5. Stop, update or remove

**[Billing](https://docs.hetzner.com/cloud/billing/faq/) continues while stopped.**
`stop` keeps the disk and waits up to two minutes for shutdown. To update,
repeat `create` with the new image while stopped, then run `start`.
BYOM remembers the hostname.

```sh
./byom hetzner stop
```

To end billing for the worker, destroy the stopped VM. This deletes its
disk, firewall and registered SSH key. The local private key stays on
the runner. Check the project inventory before revoking a temporary
token under **Security → API tokens**.

```sh
./byom hetzner destroy
hcloud server list
hcloud firewall list
hcloud ssh-key list
hcloud primary-ip list
```
