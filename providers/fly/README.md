# Run Lean on Fly

BYOM adds one Lean Machine to an existing app. Other Machines can share
the app. Reserve port 8443 for this worker.

Use the [slim image](../../server/README.md#mathlib-variants) for Fly.
The full image expanded to 9.47 GB and failed to unpack. Use Hetzner
or Slurm for full Mathlib.

## 1. Prepare the app

If you already have the app name and token, go to [the build](#2-build-the-image).
Otherwise, sign in and set the name of the app. Create the app only
if it does not exist, then check its public addresses.

```sh
fly auth login
export FLY_APP=YOUR-APP
# For a new app only: fly apps create "$FLY_APP"
fly ips list --app "$FLY_APP"
```

For an app with no addresses, allocate shared IPv4 and public IPv6 once.

```sh
fly ips allocate-v4 --shared --app "$FLY_APP"
fly ips allocate-v6 --app "$FLY_APP"
```

Issue a token scoped to this app. A single token can manage all its Machines.
Save the complete output, including its `FlyV1 ` prefix. The example token
expires after two hours. If you omit `--expiry`, the default is 20 years.
[Fly access tokens](https://docs.fly.io/security/tokens)

```sh
fly tokens create deploy --app "$FLY_APP" --expiry 2h > "$HOME/byom.token"
```

## 2. Build the image

The build and BYOM commands can run on another computer or in another shell.
Place the token at `$HOME/byom.token` on the runner or adjust the path.
Build from the repository root with the app token. Fly builds remotely and
pushes the image to the app's registry. On the `pushing manifest for` line, copy
the 64 hexadecimal digits after `@sha256:`. Ignore layer hashes.
Skip this step if you already have a pinned image.
The runner needs neither Docker nor Podman.

```sh
export FLY_APP=YOUR-APP
export FLY_API_TOKEN="$(cat "$HOME/byom.token")"
fly deploy . --config providers/fly/fly.toml --app "$FLY_APP" --remote-only --build-only --push
```

[fly.toml](fly.toml) selects the Dockerfile and `MATHLIB=slim`.
Machine settings live in [machine.json](machine.json), which defaults to two
shared CPUs and 4 GiB of RAM.

## 3. Create and start the worker

Run from the repository root. Set `FLY_APP` in the BYOM shell.
An explicit `--app NAME` overrides it. Use `--token FILE` to pass the token file.
Without it, BYOM uses `FLY_API_TOKEN` or prompts for
the token. Set `IMAGE` to the pinned release from the build.

`create` stages the image and leaves a new Machine stopped. Pass
`--region REGION` to place it outside `fra`. BYOM generates a worker API key
for a new Machine, or takes one from `LEAN_API_KEY` if you supply it.
The staged Machine keeps that key across image updates and restarts.
On a cold start the first proof can take over a minute. Wait for the
credentials before sending requests.

```sh
export FLY_APP=YOUR-APP
IMAGE="registry.fly.io/$FLY_APP@sha256:PASTE_THE_DIGEST"
./byom fly create "$IMAGE" --token "$HOME/byom.token"
./byom fly start --token "$HOME/byom.token"
./byom fly status --token "$HOME/byom.token"
```

`start` and `status` print `URL` and `API_KEY` after authenticating against
the public HTTPS endpoint. Give those values to clients. They are independent
of the Fly deployment token.

## 4. Stop or remove the worker

Run `stop` to keep the Machine available for another start. Run `destroy`
only if you want to delete it. The app, IPs and registry images remain.

```sh
./byom fly stop --token "$HOME/byom.token"
./byom fly destroy --token "$HOME/byom.token"
```

While started, [Fly Proxy](https://docs.fly.io/reference/fly-proxy-autostop-autostart)
can put the Machine to sleep and wake it on demand. An explicit `stop`
removes it from routing. Even an asleep Machine needs `stop` before
an update or removal. The API key survives restarts.

## Updates and recovery

`status` reports differences from [machine.json](machine.json) by section.
Stop the worker and repeat `create IMAGE` to apply changes, even for the same
image. BYOM merges declared object fields, replaces service arrays, and keeps
extra environment variables and metadata. Region applies at creation.

If `create` is interrupted, check `status` and repeat the original command.
`start` retries readiness during startup. Rerunning it verifies the endpoint
and prints current credentials. To recover credentials from an awake worker
without starting an idle one, use `status`.

BYOM only manages Machines marked with `lean_byom`. If several match,
pass `--instance ID` to select one.

If staging fails, run the `fly logs` command printed by BYOM. Fly can
remove the Machine after an image pull fails. For `MANIFEST_UNKNOWN`
just after a push, wait for the registry to serve the digest and retry
`create`. An unpacking space error calls for checking the expanded image
size, even when the registry push succeeded.
