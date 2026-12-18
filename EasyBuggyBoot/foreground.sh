#!/bin/bash

echo "EasyBuggy Boot is starting..."

for i in $(seq 1 180); do
    if [ -f /tmp/easybuggy-ready ]; then
        clear
        echo "========================================"
        echo " EasyBuggy Boot is ready."
        echo "========================================"
        echo
        echo "Container status:"
        docker ps
        exit 0
    fi
    sleep 2
done

echo "ERROR: EasyBuggy Boot startup timed out."
docker logs --tail 50 easybuggy 2>/dev/null
exit 1