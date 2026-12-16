#!/usr/bin/env bash
set -euo pipefail
state="$BYOM_WORK_DIR/jobs/$SLURM_JOB_ID"
mkdir -p "$BYOM_WORK_DIR/jobs"
mkdir -m 700 "$state"
scratch=''
child=''
cleanup() {
  [[ -z "$scratch" ]] || rm -rf -- "$scratch"
  rm -rf -- "$state"
}
stop() {
  if [[ -n "$child" ]]; then
    kill -TERM "$child" 2>/dev/null || true
    wait "$child" || true
  fi
  exit 143
}
trap cleanup EXIT
trap stop INT TERM

scratch=$(mktemp -d "${TMPDIR:-/tmp}/byom-hpc.XXXXXXXX")
port=$(shuf -i 20000-60000 -n 1)

export APPTAINER_TMPDIR="${APPTAINER_TMPDIR:-$scratch}"
export APPTAINER_CACHEDIR="${APPTAINER_CACHEDIR:-$BYOM_WORK_DIR/apptainer-cache}"
cpus="${SLURM_CPUS_PER_TASK:-1}"
runner=(apptainer)
if [[ ${BYOM_USE_SRUN:-false} == true ]]; then
  runner=(srun --ntasks=1 "--cpus-per-task=$cpus" "${runner[@]}")
fi
if [[ -n ${BYOM_APPTAINER_MODULE:-} ]]; then
  # The login shell supplies the module function and expands its arguments.
  # shellcheck disable=SC2016
  runner=(bash --login -c 'module load "$1" || exit; shift; exec "$@"' byom
    "$BYOM_APPTAINER_MODULE" "${runner[@]}")
fi
echo "Starting Lean on $(hostname) (Slurm job $SLURM_JOB_ID)"
export APPTAINERENV_LEAN_SERVER_API_KEY
APPTAINERENV_LEAN_SERVER_API_KEY=$(cat "$BYOM_WORK_DIR/api-key")
[[ -n "$APPTAINERENV_LEAN_SERVER_API_KEY" ]]
"${runner[@]}" exec --cleanenv --no-eval --contain --no-mount home,cwd,hostfs,/home --pwd /opt/kimina \
  --bind "$scratch:/tmp" \
  --env "ELAN_HOME=/root/.elan,LEAN_SERVER_PORT=$port,LEAN_SERVER_HOST=127.0.0.1,LEAN_SERVER_MAX_REPL_MEM=8G,LEAN_NUM_THREADS=$cpus" \
  "$BYOM_IMAGE" /opt/kimina/.venv/bin/python -m server &
child=$!
# Publish the port once Kimina accepts connections. The runner checks a proof.
while kill -0 "$child" 2>/dev/null; do
  if (: > "/dev/tcp/127.0.0.1/$port") 2>/dev/null; then
    printf '%s\n' "$port" > "$state/port"
    break
  fi
  sleep 1
done
wait "$child"
