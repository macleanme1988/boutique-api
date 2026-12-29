#!/usr/bin/env bash
# Task 5 telemetry-overhead benchmark - Linux runner.   Run from the deploy folder:   bash perf/run_bench.sh [--quick]
# Options: --quick  (1 rep, 2 configs, 15 s)   --reps N (3)   --duration S (60)   --warmup S (20)   --vus N (4)
set -u
cd "$(dirname "$0")/.." || exit 1

REPS=3; DURATION=60; WARMUP=20; VUS=4; QUICK=0; FIRST=1; CUSTOM=""
while [ $# -gt 0 ]; do
  case "$1" in
    --quick) QUICK=1 ;;
    --reps) REPS=$2; shift ;;
    --duration) DURATION=$2; shift ;;
    --warmup) WARMUP=$2; shift ;;
    --vus) VUS=$2; shift ;;
    --first-rep) FIRST=$2; shift ;;
    --configs) CUSTOM=$2; shift ;;
    *) echo "unknown option $1"; exit 1 ;;
  esac
  shift
done

CONFIGS="off on-s100-short on-s100-long on-s10-short on-s10-long on-s1-short on-s1-long"
if [ "$QUICK" = 1 ]; then REPS=1; DURATION=15; WARMUP=5; CONFIGS="off on-s100-short"; fi
[ -n "$CUSTOM" ] && CONFIGS="$CUSTOM"
LAST=$((FIRST+REPS-1)); TAG=$(date +%H%M%S)

PLATFORM=linux
OUT="$PWD/perf/results/${PLATFORM}-$(hostname)"
mkdir -p "$OUT"; chmod 777 "$OUT"
API=boutique-deploy-api-1; COLL=boutique-deploy-otel-collector-1; DB=boutique-deploy-db-1
K6IMG=grafana/k6:1.0.0

dc() { docker compose -p boutique-deploy --env-file .env -f docker-compose.yml -f perf/docker-compose.otel.yml --profile otel "$@"; }

set_config() {
  export OTEL_ENABLED=false OTEL_TRACES_SAMPLER=parentbased_traceidratio OTEL_TRACES_SAMPLER_ARG=1.0
  export OTEL_BSP_SCHEDULE_DELAY=5000 OTEL_BLRP_SCHEDULE_DELAY=5000 OTEL_METRIC_EXPORT_INTERVAL=5000
  [ "$1" = off ] && return 0
  local s iv
  s=$(echo "$1" | cut -d- -f2); iv=$(echo "$1" | cut -d- -f3)
  export OTEL_ENABLED=true
  case "$s" in s100) OTEL_TRACES_SAMPLER_ARG=1.0 ;; s10) OTEL_TRACES_SAMPLER_ARG=0.1 ;; s1) OTEL_TRACES_SAMPLER_ARG=0.01 ;; esac
  case "$iv" in
    short) OTEL_BSP_SCHEDULE_DELAY=500; OTEL_BLRP_SCHEDULE_DELAY=500; OTEL_METRIC_EXPORT_INTERVAL=1000 ;;
    long) OTEL_BSP_SCHEDULE_DELAY=30000; OTEL_BLRP_SCHEDULE_DELAY=30000; OTEL_METRIC_EXPORT_INTERVAL=30000 ;;
  esac
  export OTEL_TRACES_SAMPLER_ARG OTEL_BSP_SCHEDULE_DELAY OTEL_BLRP_SCHEDULE_DELAY OTEL_METRIC_EXPORT_INTERVAL
}

wait_api() {
  local t=0
  while [ "$t" -lt 900 ]; do
    if docker exec "$API" python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=25)" >/dev/null 2>&1; then return 0; fi
    sleep 5; t=$((t+5))
  done
  return 1
}

start_stack() {   # $1 = config name
  set_config "$1"
  if [ "$1" = off ]; then
    dc rm -sf otel-collector >/dev/null 2>&1
    dc up -d --no-deps --force-recreate api
  else
    dc up -d --no-deps --force-recreate otel-collector api
  fi
  wait_api || return 1
  sleep 5
}

sampler() {   # $1 = csv file, $2 = space separated container names
  while true; do
    ts=$(date +%s)
    docker stats --no-stream --format '{{.Name}},{{.CPUPerc}},{{.MemUsage}}' $2 2>/dev/null | sed "s/^/$ts,/"
  done >> "$1"
}

run_k6() {   # $1 = duration, $2 = run id, $3 = result file name, $4 = log file
  docker run --rm --network boutique-deploy_default --user "$(id -u):$(id -g)" \
    -e K6_NO_USAGE_REPORT=true -e BASE_URL=http://api:8000 -e VUS="$VUS" -e DURATION="${1}s" \
    -e RUN_ID="$2" -e RESULT_FILE="/results/$3" \
    -v "$PWD/perf/k6:/scripts:ro" -v "$OUT:/results" "$K6IMG" run --quiet /scripts/workflow.js > "$4" 2>&1
}

echo "== Preparing =="
{
  echo "date_utc=$(date -u +%FT%TZ)"; echo "host=$(hostname)"; echo "platform=$PLATFORM"
  echo "kernel=$(uname -r)"; echo "cpus=$(nproc)"; echo "mem_mb=$(free -m | awk '/Mem:/{print $2}')"
  echo "docker=$(docker version --format '{{.Server.Version}}')"
  echo "reps=$REPS duration_s=$DURATION warmup_s=$WARMUP vus=$VUS quick=$QUICK configs=$CONFIGS"
} > "$OUT/env.txt"
docker pull "$K6IMG" >/dev/null && docker pull otel/opentelemetry-collector-contrib:0.119.0 >/dev/null
dc up -d db || exit 1
[ -f "$OUT/index.csv" ] || echo "rep,config,status" > "$OUT/index.csv"

rep=$FIRST
while [ "$rep" -le "$LAST" ]; do
  ORDER="$CONFIGS"
  if [ $((rep % 2)) -eq 0 ]; then ORDER=$(echo "$CONFIGS" | tr ' ' '\n' | tac | tr '\n' ' '); fi
  for c in $ORDER; do
    echo "== rep $rep / $LAST  config $c =="
    if ! start_stack "$c"; then echo "  API did not become ready"; echo "$rep,$c,api_not_ready" >> "$OUT/index.csv"; continue; fi
    run_k6 "$WARMUP" "w${rep}$(echo "$c" | tr -d -)${TAG}" "warm.json" "$OUT/warm.log"
    names="$API $DB"; [ "$c" != off ] && names="$names $COLL"
    stats="$OUT/rep${rep}_${c}_stats.csv"; : > "$stats"
    sampler "$stats" "$names" & SPID=$!
    run_k6 "$DURATION" "r${rep}$(echo "$c" | tr -d -)${TAG}" "rep${rep}_${c}.json" "$OUT/rep${rep}_${c}.log"; rc=$?
    kill "$SPID" 2>/dev/null; wait "$SPID" 2>/dev/null
    echo "$rep,$c,k6_exit_$rc" >> "$OUT/index.csv"
    tail -n 2 "$OUT/rep${rep}_${c}.log"
  done
  rep=$((rep+1))
done

echo "== Restoring baseline (telemetry off) =="
start_stack off
echo "Done. Results are in $OUT"
