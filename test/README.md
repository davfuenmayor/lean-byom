# Verification

## Local checks

Run these commands from the repository root with Bash, `jq` and OpenSSH.
ShellCheck is optional. The provider tests run the CLI against local
fixtures. They check repeated commands, ownership, failure recovery and
resource state before and after each lifecycle pair.

```sh
shellcheck -x byom providers/common.sh providers/*/*.sh test/*.sh
bash test/fly.sh
bash test/hetzner.sh
bash test/hpc.sh
```

## Live protocol checks

Use the URL and API key from `start`. On Slurm,
keep the SSH tunnel open and run the test in another terminal.
From the repository root, run all five [examples](../examples/README.md)
with Bash, `curl` and `jq`. The suite checks a valid proof, a targeted
Mathlib import, an admitted proof, an error on line 3 and the four
showcase proofs using `MathlibSlim`.

```bash
export LEAN_URL=https://YOUR-HOST
read -rs -p 'API key: ' LEAN_API_KEY
echo
export LEAN_API_KEY
bash test/protocol.sh
```

## Live lifecycle checks

Use a dedicated [Fly app](../providers/fly/README.md),
[Hetzner project](../providers/hetzner/README.md) or
[Slurm workspace](../providers/hpc/README.md). Record the initial inventory.
These tests can incur charges or use a cluster allocation.

1. Run `create` twice, then `destroy` twice. Compare the inventory with
   the original. The operator's app, project or workspace stays in place.
2. Create again. Run `start` twice and compare credentials. On Slurm, use
   separate terminals and check that both tunnels reach the same job.
   Run `status` and the protocol suite above.
3. Run `stop` twice. Check that the worker is offline and retains its
   configuration. On Fly, check that requests cannot wake it.
4. Start again. Expect the same API key. Stop and destroy the
   worker, then check the inventory again.
