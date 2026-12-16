#!/usr/bin/env bash
# Runs on the newly provisioned Ubuntu server, not the deployer's computer.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
cloud-init status --wait >/dev/null
if ! command -v podman >/dev/null; then
  apt-get update
  apt-get install -y podman
fi
# Leave room for temporary memory spikes during imports.
if [[ ! -f /swapfile ]]; then
  fallocate -l 2G /swapfile
  chmod 600 /swapfile
  mkswap /swapfile >/dev/null
fi
if ! swapon --show=NAME --noheadings | grep -qx /swapfile; then swapon /swapfile; fi
if ! grep -q '^/swapfile ' /etc/fstab; then echo '/swapfile none swap sw 0 0' >> /etc/fstab; fi
