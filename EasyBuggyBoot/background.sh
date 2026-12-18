#!/bin/bash
set -eu
SCRIPT=/root/setup.sh
for i in $(seq 1 60); do
  if [ -s "$SCRIPT" ] && bash -n "$SCRIPT" && grep -qx '# END EASYBUGGY SETUP' "$SCRIPT"; then
    exec bash "$SCRIPT"
  fi
  sleep 2
done
mkdir -p /tmp/easybuggy-training
printf '%s\n' 'ERROR: setup asset missing or incomplete' > /tmp/easybuggy-training/setup.log
touch /tmp/easybuggy-training/failed
exit 1
