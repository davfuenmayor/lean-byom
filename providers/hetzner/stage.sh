#!/usr/bin/env bash
# Run on the VM. Pull both images before replacing the stopped pod.
set -euo pipefail
cd "$(dirname "$0")"
cat > .env.next
while IFS= read -r setting; do export "${setting?}"; done < .env.next
caddy=docker.io/library/caddy:2.11.9
podman pull "$caddy"
# An interrupted replacement must be retried, even with the previous image.
if [[ -f .env ]]; then sed -i '/^BYOM_CONFIG=/d' .env; fi
podman pod create --replace --name byom -p 80:80 -p 443:443
podman create --pod byom --name lean --restart on-failure \
  --memory 3g --memory-swap 5g --cpus 2 --stop-timeout 30 \
  --env LEAN_SERVER_MAX_REPL_MEM=8G --env LEAN_SERVER_API_KEY \
  --pull=never "$BYOM_IMAGE"
podman create --pod byom --name caddy --restart on-failure \
  --env BYOM_HOST -v "$PWD/Caddyfile:/etc/caddy/Caddyfile:ro" \
  -v caddy_data:/data -v caddy_config:/config "$caddy"
mv .env.next .env
