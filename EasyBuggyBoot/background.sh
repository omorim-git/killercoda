#!/bin/bash
set -eu

rm -f /tmp/easybuggy-ready

docker pull tamura246/easybuggy-boot:latest

docker run -d \
  --name easybuggy \
  --memory=2g \
  --cpus=2 \
  -e TZ=Asia/Tokyo \
  -p 127.0.0.1:8443:443 \
  tamura246/easybuggy-boot:latest

for i in $(seq 1 120); do
    if curl -kfsS --max-time 3 \
        https://127.0.0.1:8443/ > /dev/null; then
        touch /tmp/easybuggy-ready
        exit 0
    fi
    sleep 2
done

docker logs easybuggy
exit 1