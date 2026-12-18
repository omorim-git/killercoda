#!/bin/bash
set -Eeuo pipefail
umask 077
DIR=/tmp/easybuggy-training
mkdir -p "$DIR"
rm -f "$DIR/ready" "$DIR/failed"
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
    docker rm -f chromium easybuggy >/dev/null 2>&1 || true
    docker network rm "$NET" >/dev/null 2>&1 || true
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
free -h
df -h /var/lib/docker || df -h /
log '[2/7] Pulling EasyBuggy image'
timeout 600 docker pull "$APP_IMAGE"
log '[3/7] Pulling Chromium image'
timeout 600 docker pull "$BROWSER_IMAGE"
log '[4/7] Creating isolated network and starting EasyBuggy'
docker rm -f chromium easybuggy >/dev/null 2>&1 || true
docker network rm "$NET" >/dev/null 2>&1 || true
docker network create --internal "$NET"
docker run -d --name easybuggy --network "$NET" --memory=2g --cpus=2 -e TZ=Asia/Tokyo "$APP_IMAGE"
log '[5/7] Waiting for EasyBuggy HTTPS response'
APP_IP=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' easybuggy)
for i in $(seq 1 90); do
  if curl -kfsS --noproxy '*' --max-time 5 "https://$APP_IP/" -o /dev/null; then break; fi
  if (( i == 90 )); then exit 1; fi
  if (( i % 5 == 0 )); then log "Waiting for EasyBuggy ($i/90)"; docker logs --tail 3 easybuggy; fi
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
  -e TZ=Asia/Tokyo -e WEB_AUTHENTICATION=1 \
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
  if curl -fsS --noproxy '*' --max-time 5 http://127.0.0.1:5800/ -o /dev/null; then break; fi
  if (( i == 90 )); then exit 1; fi
  if (( i % 5 == 0 )); then log "Waiting for Chromium ($i/90)"; fi
  sleep 2
done
docker ps --filter name=easybuggy --filter name=chromium
log 'READY: local service checks passed; open the GUI link and sign in.'
touch "$DIR/ready"
