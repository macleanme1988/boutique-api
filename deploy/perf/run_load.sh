#!/usr/bin/env bash
# Tasks 6 and 7 - load tests with resource monitoring (Linux).   Run from the deploy folder:
#   bash perf/run_load.sh --quick                 (about 6 minutes, checks everything works)
#   bash perf/run_load.sh --profiles "stress"     (one profile)      bash perf/run_load.sh   (stress, spike, soak)
# Options: --profiles "stress spike soak"  --maxvus 20  --soakmin 30  --quick
set -u
cd "$(dirname "$0")/.." || exit 1
PROFILES="stress spike soak"; MAXVUS=20; SOAKMIN=30; QUICK=0
while [ $# -gt 0 ]; do
  case "$1" in
    --profiles) PROFILES=$2; shift ;;
    --maxvus) MAXVUS=$2; shift ;;
    --soakmin) SOAKMIN=$2; shift ;;
    --quick) QUICK=1 ;;
    *) echo "unknown option $1"; exit 1 ;;
  esac
  shift
done
OUT="$PWD/perf/load-results/linux-$(hostname)"; mkdir -p "$OUT"; chmod 777 "$OUT"
API=boutique-deploy-api-1; DB=boutique-deploy-db-1; K6IMG=grafana/k6:1.0.0; PYIMG=python:3.12-slim
dc() { docker compose -p boutique-deploy --env-file .env -f docker-compose.yml "$@"; }

wait_api() {
  local t=0
  while [ "$t" -lt 900 ]; do
    docker exec "$API" python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=25)" >/dev/null 2>&1 && return 0
    sleep 5; t=$((t+5))
  done
  return 1
}

vm_sampler() {   # raw Linux counters every 5 s: ts,cpu(user,nice,sys,idle,iowait,irq,softirq,steal),mem_total_kb,mem_avail_kb,disk_rd_sectors,disk_wr_sectors,net_rx_bytes,net_tx_bytes
  echo "ts,cpu_user,cpu_nice,cpu_sys,cpu_idle,cpu_iowait,cpu_irq,cpu_softirq,cpu_steal,mem_total_kb,mem_avail_kb,disk_rd_sectors,disk_wr_sectors,net_rx_bytes,net_tx_bytes" > "$1"
  while true; do
    ts=$(date +%s)
    cpu=$(awk '/^cpu /{print $2","$3","$4","$5","$6","$7","$8","$9}' /proc/stat)
    mem=$(awk '/MemTotal/{t=$2}/MemAvailable/{a=$2}END{print t","a}' /proc/meminfo)
    disk=$(awk '$3 ~ /^(sd[a-z]|vd[a-z]|nvme[0-9]+n[0-9]+)$/ {r+=$6;w+=$10}END{print r+0","w+0}' /proc/diskstats)
    net=$(awk -F'[: ]+' 'NR>2 && $2!="lo"{rx+=$3;tx+=$11}END{print rx+0","tx+0}' /proc/net/dev)
    echo "$ts,$cpu,$mem,$disk,$net" >> "$1"
    sleep 5
  done
}

stats_sampler() {
  while true; do
    ts=$(date +%s)
    docker stats --no-stream --format '{{.Name}},{{.CPUPerc}},{{.MemUsage}},{{.NetIO}},{{.BlockIO}}' $API $DB 2>/dev/null | sed "s/^/$ts,/"
  done >> "$1"
}

{ echo "date_utc=$(date -u +%FT%TZ)"; echo "host=$(hostname)"; echo "platform=linux"; echo "kernel=$(uname -r)"; echo "cpus=$(nproc)"
  echo "mem_mb=$(free -m | awk '/Mem:/{print $2}')"; echo "docker=$(docker version --format '{{.Server.Version}}')"
  echo "profiles=$PROFILES maxvus=$MAXVUS soakmin=$SOAKMIN quick=$QUICK"; } > "$OUT/env.txt"
docker pull "$K6IMG" >/dev/null; docker pull "$PYIMG" >/dev/null
docker rm -f boutique-deploy-otel-collector-1 >/dev/null 2>&1
dc up -d db || exit 1

for p in $PROFILES; do
  echo "== profile $p =="
  docker ps -aq --filter status=created | xargs -r docker rm -f >/dev/null 2>&1
  dc up -d --no-deps --force-recreate api
  if ! wait_api; then echo "  API did not become ready - skipping $p"; continue; fi
  sleep 15
  tag=$(date +%H%M%S)
  rm -f "$OUT/$p".* "$OUT/${p}_"*
  vm_sampler "$OUT/${p}_vm.csv" & VPID=$!
  stats_sampler "$OUT/${p}_stats.csv" & SPID=$!
  start=$(date +%s)
  docker run --rm --network boutique-deploy_default --user "$(id -u):$(id -g)" \
    -e K6_NO_USAGE_REPORT=true -e K6_WEB_DASHBOARD=true -e K6_WEB_DASHBOARD_PORT=-1 -e K6_WEB_DASHBOARD_EXPORT="/results/$p.html" \
    -e BASE_URL=http://api:8000 -e PROFILE="$p" -e MAXVUS="$MAXVUS" -e SOAKMIN="$SOAKMIN" -e QUICK="$QUICK" -e RUN_ID="$p$tag" -e OUT_NAME="$p" \
    -v "$PWD/perf/k6:/scripts:ro" -v "$OUT:/results" "$K6IMG" run --out "json=/results/$p.ndjson.gz" /scripts/stress.js > "$OUT/$p.log" 2>&1
  rc=$?; end=$(date +%s)
  kill "$VPID" "$SPID" 2>/dev/null; wait "$VPID" "$SPID" 2>/dev/null
  echo "profile=$p start_epoch=$start end_epoch=$end k6_exit=$rc" > "$OUT/$p.meta"
  tail -n 3 "$OUT/$p.log"
  [ -f "$OUT/$p.ndjson.gz" ] && docker run --rm --user "$(id -u):$(id -g)" -v "$OUT:/r" -v "$PWD/perf:/s:ro" "$PYIMG" python /s/aggregate.py "/r/$p.ndjson.gz" "/r/${p}_timeline.csv"
  echo "  cooling down 60 s"; sleep 60
done
echo "Restoring normal stack"; dc up -d --no-deps --force-recreate api
echo "Done. Results are in $OUT  (upload everything EXCEPT the *.ndjson.gz files, which are large)"
