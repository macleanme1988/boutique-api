#!/usr/bin/env bash
# Service health verification + environment report (Linux).
#   bash verify.sh            -> prints a report and saves deploy/reports/linux-<host>.txt
# The Windows twin (windows\verify.ps1) writes the SAME key=value format so compare_reports.py can diff them.
set -uo pipefail
cd "$(dirname "$0")/.."            # -> deploy/
ENV_FILE=".env"
[ -f "$ENV_FILE" ] || { echo "No $ENV_FILE found in $(pwd). Run linux/deploy.sh first."; exit 2; }
set -a; . "./$ENV_FILE"; set +a
PORT="${API_PORT:-8000}"
BASE="http://127.0.0.1:${PORT}"
HOST="$(hostname)"
OUT="reports/linux-${HOST}.txt"
mkdir -p reports; : > "$OUT"

kv() { printf '%s=%s\n' "$1" "$2" | tee -a "$OUT"; }
section() { printf '\n# %s\n' "$1" | tee -a "$OUT"; }
sha() { sha256sum "$1" | cut -d' ' -f1; }

FAILS=0
check() {  # check <name> <expected> <actual>
  if [ "$2" = "$3" ]; then kv "check.$1" "PASS (HTTP $3)"; else kv "check.$1" "FAIL (expected $2, got $3)"; FAILS=$((FAILS+1)); fi
}
http() {   # http <method> <path> [json-body]  -> sets CODE, MS, BODY
  local tmp; tmp="$(mktemp)"
  if [ -n "${3:-}" ]; then
    out="$(curl -s -m 15 -o "$tmp" -w '%{http_code} %{time_total}' -X "$1" -H 'Content-Type: application/json' -d "$3" "$BASE$2" || true)"
  else
    out="$(curl -s -m 15 -o "$tmp" -w '%{http_code} %{time_total}' -X "$1" "$BASE$2" || true)"
  fi
  CODE="${out%% *}"; SEC="${out##* }"; BODY="$(cat "$tmp")"; rm -f "$tmp"
  MS="$(awk -v s="${SEC:-0}" 'BEGIN{printf "%d", s*1000}')"
}

kv report.platform linux
kv report.timestamp_utc "$(date -u +%Y-%m-%dT%H:%M:%SZ)"

section "Host (the VM)"
kv host.name "$HOST"
kv host.os "$(. /etc/os-release; echo "$PRETTY_NAME")"
kv host.kernel "$(uname -r)"
kv host.arch "$(uname -m)"
kv host.cpus "$(nproc)"
kv host.ram_total_mb "$(free -m | awk '/^Mem:/{print $2}')"
kv host.ram_available_mb "$(free -m | awk '/^Mem:/{print $7}')"
kv host.disk_total_gb "$(df -BG --output=size / | tail -1 | tr -dc 0-9)"
kv host.disk_free_gb "$(df -BG --output=avail / | tail -1 | tr -dc 0-9)"
kv host.virtualization "$(systemd-detect-virt 2>/dev/null || echo unknown)"

section "Docker"
kv docker.edition "Docker Engine (native)"
kv docker.engine_version "$(docker info --format '{{.ServerVersion}}' 2>/dev/null)"
kv docker.compose_version "$(docker compose version --short 2>/dev/null)"
kv docker.os "$(docker info --format '{{.OperatingSystem}}' 2>/dev/null)"
kv docker.kernel "$(docker info --format '{{.KernelVersion}}' 2>/dev/null)"
kv docker.cpus_seen "$(docker info --format '{{.NCPU}}' 2>/dev/null)"
kv docker.ram_seen_mb "$(docker info --format '{{.MemTotal}}' 2>/dev/null | awk '{printf "%d", $1/1048576}')"
kv docker.storage_driver "$(docker info --format '{{.Driver}}' 2>/dev/null)"
kv docker.context "$(docker context show 2>/dev/null)"
kv docker.boot_autostart "$(systemctl is-enabled docker 2>/dev/null || echo unknown)"
kv overhead.engine_mem_mb "$(ps -C dockerd,containerd -o rss= 2>/dev/null | awk '{s+=$1} END{printf "%d", s/1024}')"

section "Configuration identity (must match the Windows VM)"
kv config.env_sha256 "$(sha "$ENV_FILE")"
kv config.compose_sha256 "$(sha docker-compose.yml)"
kv config.env_keys "$(grep -E '^[A-Za-z_][A-Za-z0-9_]*=' "$ENV_FILE" | cut -d= -f1 | sort | paste -sd, -)"
kv config.env_has_crlf "$(grep -c $'\r' "$ENV_FILE" || true)"
kv config.image_ref "${DOCKERHUB_USER}/boutique-api:${TAG}"

section "Image (must be identical on both)"
IMG="${DOCKERHUB_USER}/boutique-api:${TAG}"
kv image.id "$(docker image inspect "$IMG" --format '{{.Id}}' 2>/dev/null)"
kv image.repo_digest "$(docker image inspect "$IMG" --format '{{index .RepoDigests 0}}' 2>/dev/null)"
kv image.size_mb "$(docker image inspect "$IMG" --format '{{.Size}}' 2>/dev/null | awk '{printf "%d", $1/1048576}')"
kv image.architecture "$(docker image inspect "$IMG" --format '{{.Architecture}}' 2>/dev/null)"
kv image.user "$(docker image inspect "$IMG" --format '{{.Config.User}}' 2>/dev/null)"

section "Containers"
for svc in db api; do
  cid="$(docker compose --env-file "$ENV_FILE" ps -q "$svc" 2>/dev/null)"
  if [ -z "$cid" ]; then kv "container.$svc.state" "MISSING"; FAILS=$((FAILS+1)); continue; fi
  state="$(docker inspect "$cid" --format '{{.State.Status}}')"
  health="$(docker inspect "$cid" --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}')"
  kv "container.$svc.state" "$state"
  kv "container.$svc.health" "$health"
  kv "container.$svc.restart_policy" "$(docker inspect "$cid" --format '{{.HostConfig.RestartPolicy.Name}}')"
  kv "container.$svc.restart_count" "$(docker inspect "$cid" --format '{{.RestartCount}}')"
  [ "$state" = "running" ] || FAILS=$((FAILS+1))
  [ "$health" = "healthy" ] || FAILS=$((FAILS+1))
done
kv container.api.read_only "$(docker inspect "$(docker compose --env-file "$ENV_FILE" ps -q api)" --format '{{.HostConfig.ReadonlyRootfs}}' 2>/dev/null)"
docker stats --no-stream --format '{{.Name}}={{.MemUsage}}|{{.CPUPerc}}' 2>/dev/null | while IFS='=' read -r name rest; do
  case "$name" in boutique-deploy-*) kv "stats.$name" "$rest";; esac
done

section "Service health verification (HTTP)"
http GET /health;           check health 200 "$CODE"; kv latency.health_ms "$MS"
http GET /docs;             check swagger_ui 200 "$CODE"
http GET /openapi.json;     check openapi_json 200 "$CODE"
case "$BODY" in *Boutique*) kv check.openapi_title "PASS";; *) kv check.openapi_title "FAIL"; FAILS=$((FAILS+1));; esac
NAME="deploy-check-$(date +%s)"
http POST /categories "{\"name\":\"$NAME\",\"description\":\"created by verify.sh\"}"
check create_category 201 "$CODE"; kv latency.create_category_ms "$MS"
CID="$(printf '%s' "$BODY" | sed -n 's/.*"id":\([0-9]*\).*/\1/p')"
if [ -n "$CID" ]; then
  http GET "/categories/$CID";    check read_category 200 "$CODE"
  http DELETE "/categories/$CID"; check delete_category 204 "$CODE"
else
  kv check.read_category "FAIL (no id)"; kv check.delete_category "FAIL (no id)"; FAILS=$((FAILS+2))
fi
http GET /products/999999;  check unknown_product_404 404 "$CODE"
http GET "/search?q=dress"; check search 200 "$CODE"

section "Result"
kv deploy.seconds "${DEPLOY_SECONDS:-not-measured}"
kv failed_checks "$FAILS"
if [ "$FAILS" -eq 0 ]; then kv verdict PASS; else kv verdict FAIL; fi
echo; echo "Report saved to deploy/$OUT"
[ "$FAILS" -eq 0 ]
