#!/usr/bin/env bash
# Install native Docker Engine + Compose plugin on Ubuntu 22.04 / 24.04 (official Docker apt repository).
#   bash install-docker.sh
# Needs sudo. After it finishes, LOG OUT AND IN (or run: newgrp docker) so the docker group applies.
set -euo pipefail

if [ "$(id -u)" -eq 0 ]; then echo "Run as a normal user with sudo rights, not as root."; exit 1; fi
. /etc/os-release
case "${ID:-}" in ubuntu|debian) ;; *) echo "This script supports Ubuntu/Debian only (found: ${ID:-unknown})."; exit 1;; esac

echo "== 1/4 Remove old/unofficial packages (ignore 'not installed' messages)"
for pkg in docker.io docker-doc docker-compose podman-docker containerd runc; do
  sudo apt-get remove -y "$pkg" >/dev/null 2>&1 || true
done

echo "== 2/4 Add Docker's official apt repository"
sudo apt-get update -y
sudo apt-get install -y ca-certificates curl
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL "https://download.docker.com/linux/${ID}/gpg" -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/${ID} ${UBUNTU_CODENAME:-$VERSION_CODENAME} stable" \
  | sudo tee /etc/apt/sources.list.d/docker.list >/dev/null

echo "== 3/4 Install Docker Engine, CLI, containerd, Buildx and Compose"
sudo apt-get update -y
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

echo "== 4/4 Start Docker now and on every boot; let this user run docker without sudo"
sudo systemctl enable --now docker
sudo usermod -aG docker "$USER"

echo
sudo docker --version
sudo docker compose version
echo "Done. Log out and back in (or run 'newgrp docker'), then check:  docker run --rm hello-world"
