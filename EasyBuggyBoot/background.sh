#!/bin/bash
set -Eeuo pipefail
umask 077
DIR=/tmp/easybuggy-training
mkdir -p "$DIR"
rm -f "$DIR/ready" "$DIR/failed" "$DIR/browser-password"
: > "$DIR/setup.log"
exec >>"$DIR/setup.log" 2>&1
APP_IMAGE=tamura246/easybuggy-boot:latest
BROWSER_IMAGE=jlesage/chromium:latest
NET=easybuggy-net
log() { printf '[%s] %s\n' "$(date '+%H:%M:%S')" "$*"; }
fail() {
  local rc=$?
  trap - EXIT
  if (( rc != 0 )); then
    log "ERROR: setup failed (exit=$rc)"
    docker ps -a 2>/dev/null || true
    for c in easybuggy chromium; do docker logs --tail 30 "$c" 2>/dev/null || true; done
    log "Containers and network retained for troubleshooting."
    touch "$DIR/failed"
  fi
}
trap fail EXIT
log '[1/7] Checking Docker and host resources'
for i in $(seq 1 60); do
  if docker info >/dev/null 2>&1; then break; fi
  if (( i == 60 )); then exit 1; fi
  sleep 2
done
AVAILABLE_CPUS=$(docker info --format '{{.NCPU}}')
APP_CPUS=$(awk -v n="$AVAILABLE_CPUS" 'BEGIN {if (n < 1) exit 1; printf "%.2f", n * 0.8}')
log "Docker CPUs=$AVAILABLE_CPUS; EasyBuggy CPU limit=$APP_CPUS"
free -h
df -h /var/lib/docker || df -h /
log '[2/7] Pulling EasyBuggy image'
timeout 600 docker pull "$APP_IMAGE"
log '[3/7] Pulling Chromium image'
timeout 600 docker pull "$BROWSER_IMAGE"
log '[4/7] Creating isolated network and starting EasyBuggy'
docker rm -f chromium easybuggy >/dev/null 2>&1 || true
if docker network inspect "$NET" >/dev/null 2>&1; then
  if [ "$(docker network inspect -f '{{.Internal}}' "$NET")" != true ]; then
    log "ERROR: existing $NET is not an internal network"
    exit 1
  fi
  log "Reusing internal network $NET"
else
  docker network create --internal "$NET"
fi
docker run -d --name easybuggy --network "$NET" --memory=2g --cpus="$APP_CPUS" -e TZ=Asia/Tokyo "$APP_IMAGE"
log '[5/7] Waiting for EasyBuggy HTTPS response'
APP_IP=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' easybuggy)
log "EasyBuggy container IP=$APP_IP"
START=$SECONDS
NEXT_REPORT=0
while true; do
  if [ "$(docker inspect -f '{{.State.Running}}' easybuggy)" != true ]; then
    log 'ERROR: EasyBuggy container stopped during startup'
    exit 1
  fi
  if curl -kfsS --noproxy '*' --max-time 5 "https://$APP_IP/" -o /dev/null 2>"$DIR/https-error.log"; then
    log "EasyBuggy HTTPS ready after $((SECONDS - START))s"
    break
  fi
  ELAPSED=$((SECONDS - START))
  if (( ELAPSED >= 300 )); then
    log 'ERROR: EasyBuggy HTTPS startup timed out'
    cat "$DIR/https-error.log"