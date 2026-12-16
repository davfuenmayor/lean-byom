# Run Lean on Helma or Fritz at NHR@FAU

These settings worked for a short CPU job on each cluster. Start with
the [Slurm prerequisites](README.md#1-check-access).

## Reach the allocated node

Follow [FAU’s SSH instructions](https://doc.nhr.fau.de/access/ssh-command-line/)
to register your key. On the runner, add the following to `~/.ssh/config`
before any general defaults. Replace the username and key path.
BYOM connects to the login host to submit jobs, then tunnels directly
to the short node name returned by Slurm.

```sshconfig
Host helma fritz h??-?? f????
    HostName %h.nhr.fau.de
    ProxyJump csnhr.nhr.fau.de

Host csnhr.nhr.fau.de helma fritz h??-?? f????
    User YOUR_HPC_USER
    IdentityFile ~/.ssh/id_ed25519_hpc
    IdentitiesOnly yes
```

Sign in once with `ssh helma` or `ssh fritz` to verify host keys.
Load any passphrase-protected key into your SSH agent. Check that
BYOM can submit commands without prompting.

```sh
ssh -o BatchMode=yes helma 'bash -lc "squeue --me"'
```

## Choose shared storage

On the login host, create a directory under `$WORK` and copy its absolute
path into the config below. BYOM treats paths literally.

```sh
mkdir -p "$WORK/byom" && cd "$WORK/byom" && pwd -P
```

- **Disk quota exceeded** can mean the project ran out of files even
  with space left. For `$WORK` on Atuin, check both limits with
  `cat "/home/atuin/.quota/$(stat -c %G "$WORK").txt"`.
- **For temporary tests**, Fritz has purgeable `$FASTTMP`. On Helma we
  used shared `$HOME` after checking `quota -s`. Node-local `$TMPDIR`
  cannot serve as the workspace. See [FAU storage](https://doc.nhr.fau.de/data/filesystems/).
- **Image size** was about 2.78 GB in our test. Allow room for the original
  SIF and BYOM’s copy. For a registry pull, the conversion job may need
  `HTTPS_PROXY` and `HTTP_PROXY` set to `http://proxy.nhr.fau.de:80` in
  the cluster environment. See [FAU’s proxy guidance](https://doc.nhr.fau.de/faq/).

## Run a short job

Save `hpc.helma.conf` in the repository root on the runner. Replace both
paths with the shared directory and your [BYOM image](README.md#2-configure-the-worker).

```ini
login=helma
work-dir=/shared/your-directory/byom
image=/shared/images/lean-byom.sif
partition=preempt_cpu
cpus=8
walltime=00:10:00
```

[Helma](https://doc.nhr.fau.de/clusters/helma/#batch-processing) allows
small jobs on `preempt_cpu`. Longer jobs can be preempted after two hours.
The regular `cpu` partition requires multiples of 48 cores.

For [Fritz](https://doc.nhr.fau.de/clusters/fritz/), save a separate
`hpc.fritz.conf` with paths visible there. Use `login=fritz`,
`partition=singlenode`, `cpus=4`, `mem=12G` and `walltime=00:12:00`.
Fritz allocates a whole node even for this small request.

Run these commands from the repository root. Leave `start` open.

```sh
./byom hpc --config hpc.helma.conf create
./byom hpc --config hpc.helma.conf start
```

If the job runs but the tunnel fails, use `squeue --me -o "%i %T %B"`
on the login host to find the batch host. From the runner, try
`ssh NODE hostname` during your allocation. Verify the host key, then
repeat `start` with the job ID to reconnect.

Use a second terminal to check the worker. When finished, cancel the job
and remove the staged copy. Closing the tunnel alone leaves the job running.

```sh
./byom hpc --config hpc.helma.conf status
./byom hpc --config hpc.helma.conf stop
./byom hpc --config hpc.helma.conf destroy
```
