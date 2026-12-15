# Deploy to Fly

Lean BYOM adds one Lean Machine to an existing Fly app. Pass the app name
and an app-scoped deploy token. The app needs public ingress IPs and port
8443 available for Lean. Other Machines can run in the same app.

## Prepare access

If the operator supplied the app name and a deploy token, skip to
[the build](#build-the-image). Otherwise, sign in as the app operator,
check the existing IPs and allocate only the missing addresses.

```sh
fly auth login
export FLY_APP=YOUR-APP
fly ips list --app "$FLY_APP"
```

For an app with no addresses, allocate shared IPv4 and public IPv6 once.

```sh
fly ips allocate-v4 --shared --app "$FLY_APP"
fly ips allocate-v6 --app "$FLY_APP"
```

Issue a token scoped to this app. A single token can manage all its Machines.
Save the complete output, including its `FlyV1 ` prefix. The example token
expires after two hours. Fly's default is 20 years if you omit the expiry.
[Fly access tokens](https://docs.fly.io/security/tokens)

```sh
fly tokens create deploy --app "$FLY_APP" --expiry 2h > "$HOME/byom.token"
```

## Build the image

The build and BYOM commands can run on another computer or in another shell.
Place the token at `$HOME/byom.token` on the runner or adjust the path.
Build from the repository root with the app token. Fly builds remotely and
pushes the image to the app's registry. Copy the SHA-256 digest from the
push output. You can skip the build if you already have a pinned image.
The runner needs neither Docker nor Podman.

```sh
export FLY_APP=YOUR-APP
export FLY_API_TOKEN="$(cat "$HOME/byom.token")"
fly deploy . --config providers/fly/fly.toml --app "$FLY_APP" --remote-only --build-only --push
```

`fly.toml` points Fly to the Dockerfile for the build. The settings for
Machines live in [machine.json](machine.json), which defaults to two
shared CPUs and 4 GiB of RAM.

## Run BYOM

Run from the repository root. Set `FLY_APP` in the BYOM shell.
An explicit `--app NAME` overrides it. Use `--token FILE` to pass the token file.
Without it, BYOM uses `FLY_API_TOKEN` or prompts for
the token. Set `IMAGE` to the pinned release from the build.

`create` stages the image and leaves a new Machine stopped. Pass
`--region REGION` to place it outside `fra`. BYOM generates a worker key
for a new Machine, or takes one from `LEAN_API_KEY` if you supply it.
The staged Machine keeps that key across image updates and restarts.

```sh
export FLY_APP=YOUR-APP
IMAGE="registry.fly.io/$FLY_APP@sha256:PASTE_THE_DIGEST"
./byom fly create "$IMAGE" --token "$HOME/byom.token"
./byom fly start --token "$HOME/byom.token"
./byom fly status --token "$HOME/byom.token"
```

`start` and `status` print `URL` and `API_KEY` after authenticating against
the public endpoint. Give those values to clients. They are independent
of the Fly deployment token.

When finished, stop the worker. Run `destroy` only to remove it permanently.

```sh
./byom fly stop --token "$HOME/byom.token"
./byom fly destroy --token "$HOME/byom.token"
```

## Lifecycle

| Command | Result |
| --- | --- |
| `create IMAGE` | A new Machine is **stopped**, outside public routing. Repeating the same release preserves an active worker. |
| `start` | The Machine is **started**. BYOM wakes it for verification and prints the current credentials. |
| `status` | Reports the state. Only an **awake** worker receives an authenticated probe and returns credentials. |
| `stop` | The Machine is **stopped** and outside routing. Requests cannot wake it until the next start. |
| `destroy` | The stopped Machine is **destroyed**. The app, IPs, and published images belong to the operator. |

While started, Fly moves the worker between **awake** and **asleep** according to traffic. Stop it explicitly before changing its image or destroying it, even when asleep. The Lean key survives restarts.
[Fly Proxy autostart](https://docs.fly.io/reference/fly-proxy-autostop-autostart)

## Updates and recovery

BYOM uses the Machines API through `curl` to create and update workers outside
routing. The Fly CLI handles discovery and lifecycle commands.
[Fly Machines API](https://docs.fly.io/machines/api/machines-resource)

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

## Troubleshooting

- If Fly returns `MANIFEST_UNKNOWN` after a push, retry when the registry
  can serve the new digest.
- A fresh Machine can take several minutes to pull the image. After
  `start`, call `status` to verify the endpoint and key.

