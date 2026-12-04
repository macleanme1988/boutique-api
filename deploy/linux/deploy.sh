#!/usr/bin/env bash
# Deploy the Boutique stack on Linux (native Docker Engine).
#   bash deploy.sh
# What it does: checks Docker, makes sure .env exists, pulls the SAME image from Docker Hub,
# starts the stack, waits until it is healthy, then runs verify.sh.
set -euo pipefail
cd "$(dirname "$0")/.."            # -> deploy/
HERE="$(pwd)"
START=$(date +%s)

command -v docker >/dev/null || { echo "Docker is not installed. Run: bash linux/install-docker.sh"; exit 1; }
docker compose version >/dev/null 2>&1 || { echo "The Docker Compose plugin is missing."; exit 1; }
docker info >/dev/null 2>&1 || { echo "Cannot talk to Docker. Is the service running (sudo systemctl start docker) and are you in the 'docker' group (log out and in)?"; exit 1; }

if [ ! -f .env ]; then
  cp .env.example .env
  PASS="$(openssl rand -hex 16 2>/dev/null || head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
  sed -i "s/change-me-to-a-long-random-value/${PASS}/" .env
  echo "Created $HERE/.env with a random database password."
  echo ">>> Copy THIS SAME .env to the Windows VM so both machines use identical configuration."
fi
if grep -q 'change-me-to-a-long-random-value' .env; then
  echo "Edit $HERE/.env and set a real POSTGRES_PASSWORD, then run again."; exit 1
fi

echo "== Pulling images from Docker Hub"
docker compose --env-file .env pull

echo "== Starting the stack"
docker compose --env-file .env up -d

echo "== Waiting for the API to become healthy (max 150 s)"
for i in $(seq 1 75); do
  cid="$(docker compose --env-file .env ps -q api)"
  status="$(docker inspect "$cid" --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' 2>/dev/null || echo starting)"
  [ "$status" = "healthy" ] && break
  sleep 2
done
echo "API health: $status"
DEPLOY_SECONDS=$(( $(date +%s) - START ))
echo "Deployment took ${DEPLOY_SECONDS}s"
[ "$status" = "healthy" ] || { echo "Not healthy. Look at: docker compose --env-file .env logs --tail 50"; exit 1; }

echo
docker compose --env-file .env ps
echo
DEPLOY_SECONDS="$DEPLOY_SECONDS" bash linux/verify.sh
