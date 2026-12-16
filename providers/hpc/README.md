# Run Lean on Slurm

Run `./byom hpc` from the repository root on the computer that runs your
client. BYOM submits a Slurm job and forwards HTTP over SSH. The
printed URL is local to the runner. For a container or notebook, the
client process must be able to reach that same loopback interface.

For Fritz or Helma, see the [NHR@FAU setup guide](FAU.md).

## 1. Check access

- **Runner** — Bash, OpenSSH, `curl` and `jq`. Install OpenSSL to generate an API key or supply `LEAN_API_KEY`.
- **Cluster** — Slurm, x86-64 compute nodes with Apptainer and a writable
  directory shared by the login and compute nodes.
- **SSH** — Configure OpenSSH for the login host and the short compute
  hostnames Slurm returns. Include any jump host. The site must allow
  SSH and local port forwarding to your allocated node.

Sign in interactively first if required. Replace `cluster-login` with
your SSH alias. This check should return without prompting.

```sh
ssh -o BatchMode=yes cluster-login 'bash -lc "squeue --me"'
```

## 2. Configure the worker

Save this example on the runner as
`${XDG_CONFIG_HOME:-$HOME/.config}/lean-byom/hpc.conf`.
Replace the paths with **absolute paths on the cluster**. The parent
workspace must already exist. Values are literal, without quotes or
shell expansion.

```ini
login=cluster-login
work-dir=/shared/your-directory
image=/shared/images/lean-byom.sif
```

Choose a [Mathlib variant](../../server/README.md#mathlib-variants).
Both use the same [Dockerfile](../../server/Dockerfile).

| `image` value | What `create` does |
| --- | --- |
| Absolute path ending in `.sif` | Copies the file into the worker directory. Allow space for both copies. |
| `REGISTRY/IMAGE@sha256:DIGEST` | Submits a separate conversion job and waits for Apptainer to pull the image. |

Use a prebuilt SIF if compute nodes cannot authenticate to the registry
or reach it. Run the conversion as the Slurm user to keep the
bundled Lean toolchain readable. Give each new SIF a new path. BYOM reuses the staged
copy when the path stays the same.

BYOM owns only `.lean-byom` under `work-dir`. If omitted, the workspace
defaults to the login shell’s `$WORK`, falling back to `$HOME`. Keep your
input SIF outside the managed directory.

### Site-specific options

| Config entry | When to set it |
| --- | --- |
| `partition`, `account`, `qos`, `mem` | Your site requires explicit Slurm settings. Otherwise Slurm chooses. |
| `cpus`, `walltime` | Change the defaults of 4 CPUs and `01:00:00` for new jobs. |
| `apptainer-module` | Apptainer needs an environment module on compute nodes. |
| `srun=true` | Your site launches the worker as a job step. |
| `ssh-config` | Use a separate OpenSSH config file on the runner. |
| `wait` | Change the 600-second wait for startup or cancellation. This does not extend walltime. |
| `local-port` | Request a specific loopback port instead of an automatically chosen one. |

For multiple clusters, pass `--config FILE` **before** the command on
every invocation. CLI options override `BYOM_HPC_LOGIN` and
`BYOM_HPC_IMAGE`, which override the config file. See `./byom hpc --help`.

## 3. Create and start

BYOM generates an API key on first creation. To choose it yourself, export
`LEAN_API_KEY` on the runner before `create`. The worker directory holds
the key. Keep it private.

With the config above, stage the image once and start the worker.
`start` reuses an active job in this workspace if one exists.

```sh
./byom hpc create
./byom hpc start
```

Keep this terminal open. BYOM prints the job ID and log path, then
checks a small Lean proof through the tunnel before printing
the HTTP base `URL` and `API_KEY`. Use those values in the client.

**Ctrl+C closes the tunnel. The job still consumes its allocation.**
To reconnect, run `./byom hpc start JOB_ID`. Use the newly printed URL
because the local port may change.
The API key survives restarts and image changes until `destroy`.

## 4. Check, stop or remove

In a second terminal, `status` checks the job through a temporary tunnel
and omits credentials. With `--json`, progress goes to stderr. Only
`start` returns credentials and keeps its tunnel open.

```sh
./byom hpc status
```

Save the job log before `stop`, which cancels the job and removes its
managed log. To update, stop first, change `image`, then repeat `create`
and `start`. Use `destroy` only to remove the staged worker and its files.
The original SIF remains in place.

```sh
./byom hpc stop
./byom hpc destroy
```

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Quota or write failure | Check space and file counts. Pick a writable shared `work-dir`. Node-local scratch cannot hold the staged image. |
| Conversion failed | Read `.lean-byom/stage.log` on the cluster. Check the registry, proxy, module and Slurm allocation. |
| Cold startup | On shared storage the first proof can take tens of seconds. BYOM allows up to 90 seconds per startup probe within the overall `wait` limit. |
| Too many open files | Check `ulimit -Sn` and `ulimit -Hn` inside the job. A 4,096-file hard limit was insufficient to load Lake in our build environment. Ask the site about higher limits if needed. |
| Pending or timed out | Check `squeue --me` on the login host. A timeout can leave a job queued. Reconnect by ID. |
| Running but unreachable | Read the printed job log. From the runner, try `ssh NODE hostname` while the allocation is active. Verify the node’s host key and forwarding policy. |
| Multiple jobs | Append the intended ID to `start`, `status` or `stop`. An explicit ID uses that job’s workspace. |

See the [protocol tests](../../test/README.md) to check a live worker.
