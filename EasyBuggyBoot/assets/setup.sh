#!/bin/bash
set -Eeuo pipefail
umask 077
DIR=/tmp/easybuggy-training
mkdir -p "$DIR"
rm -f "$DIR/ready" "$DIR/failed" "$DIR/browser-password" "$DIR/browser-connection.txt"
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
docker run -d --name easybuggy --network "$NET" --memory=2g --cpus="$APP_CPUS" -e TZ=Asia/Tokyo -e SPRING_MVC_LOCALE=ja_JP -e SPRING_MVC_LOCALE_RESOLVER=fixed "$APP_IMAGE"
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
    docker logs --tail 100 easybuggy || true
    exit 1
  fi
  if (( ELAPSED >= NEXT_REPORT )); then
    log "Waiting for EasyBuggy (${ELAPSED}s/300s)"
    cat "$DIR/https-error.log"
    HTTP_STATUS=$(curl -sS --noproxy '*' --max-time 3 -o /dev/null -w '%{http_code}' "http://$APP_IP/" 2>/dev/null || true)
    log "HTTP diagnostic status: ${HTTP_STATUS:-unavailable} (HTTPS required for readiness)"
    docker logs --tail 5 easybuggy || true
    NEXT_REPORT=$((ELAPSED + 10))
  fi
  sleep 2
done
log '[6/7] Starting authenticated Chromium GUI'
# A separate bridge provides host ingress only to the GUI; the app stays internal.
PASSWORD=$(openssl rand -hex 16)
printf '%s\n' "$PASSWORD" > "$DIR/browser-password"
GUI_BIND=(-p 127.0.0.1:5800:5800)
if ip -4 addr show | grep -q '172\.30\.1\.2/'; then
  GUI_BIND+=(-p 172.30.1.2:5800:5800)
fi
docker run -d --name chromium --network bridge --shm-size=512m --memory=1g \
  -e TZ=Asia/Tokyo -e LANG=ja_JP.UTF-8 -e ENABLE_CJK_FONT=1 \
  -e CHROMIUM_CUSTOM_ARGS="--lang=ja --accept-lang=ja-JP,ja,en-US,en" \
  -e WEB_AUTHENTICATION=1 \
  -e WEB_AUTHENTICATION_ALLOW_INSECURE=1 -e SECURE_CONNECTION=0 \
  -e WEB_AUTHENTICATION_USERNAME=trainee -e WEB_AUTHENTICATION_PASSWORD="$PASSWORD" \
  -e WEB_AUTHENTICATION_TOKEN_VALIDITY_TIME=2 \
  -e VNC_LISTENING_PORT=-1 -e WEB_TERMINAL=0 -e WEB_FILE_MANAGER=0 \
  -e CHROMIUM_REMOTE_DEBUGGING=0 -e CHROMIUM_APP_URL=https://easybuggy/ \
  "${GUI_BIND[@]}" "$BROWSER_IMAGE"
docker network connect "$NET" chromium
# Restart after attaching the internal network so the startup URL resolves.
docker restart chromium >/dev/null
log '[7/7] Checking Chromium HTTP endpoint and container status'
for i in $(seq 1 90); do
  if [ "$(docker inspect -f '{{.State.Running}}' chromium)" != true ]; then
    log "ERROR: Chromium stopped during startup"
    exit 1
  fi
  if curl -fsS --noproxy '*' --max-time 5 http://127.0.0.1:5800/ -o /dev/null; then break; fi
  if (( i == 90 )); then exit 1; fi
  if (( i % 5 == 0 )); then log "Waiting for Chromium ($i/90)"; fi
  sleep 2
done
docker ps --filter name=easybuggy --filter name=chromium
GUI_URL=$(sed 's/PORT/5800/g' /etc/killercoda/host 2>/dev/null || true)
printf 'Browser URL: %s\nBrowser username: trainee\nBrowser password: %s\nEasyBuggy URL: https://easybuggy/\n' "${GUI_URL:-See intro.md browser link}" "$PASSWORD" > "$DIR/browser-connection.txt"
chmod 600 "$DIR/browser-connection.txt"
log 'READY: local service checks passed; open the GUI link and sign in.' 
touch "$DIR/ready"

# END EASYBUGGY SETUP
