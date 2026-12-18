#!/bin/bash
DIR=/tmp/easybuggy-training
echo '=== EasyBuggy Boot setup ==='
echo 'Image pulls may take time. Progress follows below.'
for i in $(seq 1 60); do
  [ -f "$DIR/setup.log" ] && break
  sleep 1
done
if [ ! -f "$DIR/setup.log" ]; then echo 'ERROR: background log not found'; exit 1; fi
tail -n +1 -F "$DIR/setup.log" &
TAIL_PID=$!
trap 'kill "$TAIL_PID" 2>/dev/null || true' EXIT
for i in $(seq 1 2400); do
  if [ -f "$DIR/failed" ]; then
    sleep 1
    echo 'ERROR: setup failed. See /tmp/easybuggy-training/setup.log'
    exit 1
  fi
  if [ -f "$DIR/ready" ]; then
    sleep 1
    echo '=== Setup complete ==='
    echo 'Browser username: trainee'
    printf 'Browser password: '; cat "$DIR/browser-password"
    echo 'Open the browser link in the scenario instructions.'
    exit 0
  fi
  if (( i % 15 == 0 )); then echo "Setup in progress: ${i}s elapsed"; fi
  sleep 1
done
echo 'ERROR: foreground wait timed out; background may still be running.'
exit 1
