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
```

## Live protocol checks

Use a running worker. Get its HTTPS URL and API key with `status`.
From the repository root, run all four [examples](../examples/README.md)
with Bash, `curl` and `jq`. The suite checks a valid proof, a targeted
Mathlib import, an admitted proof and an error on line 3.

```bash
export LEAN_URL=https://YOUR-HOST
read -rs -p 'API key: ' LEAN_API_KEY
echo
export LEAN_API_KEY
bash test/protocol.sh
```

## Live lifecycle checks

Use a dedicated [Fly app](../providers/fly/README.md) or
[Hetzner project](../providers/hetzner/README.md). Record the initial
inventory. These checks create billable resources.

1. Run `create` twice, then `destroy` twice. Compare the inventory with
   the original. The operator's app or project stays in place.
2. Create again. Run `start` twice and compare the credentials with
   `status`. Run the protocol suite above.
3. Run `stop` twice. Check that the worker is offline and retains its
   configuration. On Fly, check that requests cannot wake it.
4. Start again. Expect the same API key. Stop and destroy the
   worker, then check the inventory again.
