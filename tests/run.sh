#!/bin/bash
# Copyright 2026 Yanone
# SPDX-License-Identifier: GPL-3.0-or-later
# Tests agentsandbox in a container with its own systemd. The container needs full
# privileges, so run this only with code you trust.
# Usage: tests/run.sh [files|net|life|cmds|link|ssh|reboot]   (default: all)
# Suites use separate containers, so several can run side by side.
set -euo pipefail
cd "$(dirname "$0")/.."
docker build -q -f tests/Dockerfile -t agentsandbox-test . >/dev/null
one() {
    local suite=$1 n=abtest-$1
    local clean="docker rm -f $n; docker volume rm $n-home $n-var"
    bash -c "$clean" >/dev/null 2>&1 || true
    up() { docker exec "$n" timeout 60 bash -c 'until systemctl is-active -q multi-user.target 2>/dev/null; do sleep .3; done'; }
    # shellcheck disable=SC2064
    [ -n "${KEEP:-}" ] || trap "($clean) >/dev/null 2>&1" EXIT
    docker run -d --name "$n" --privileged --cgroupns=private --tmpfs /run --tmpfs /tmp \
        -v "$n-home:/home" -v "$n-var:/var/lib/agentsandbox" agentsandbox-test >/dev/null
    up; docker exec "$n" /src/install.sh >/dev/null
    if [ "$suite" = reboot ]; then
        docker exec "$n" /src/tests/suite.sh before_reboot >/dev/null
        docker restart -t 20 "$n" >/dev/null; up
        docker exec "$n" /src/tests/suite.sh after_reboot
    else
        docker exec "$n" timeout 300 /src/tests/suite.sh "$suite"
    fi
}

logs=$(mktemp -d); failed=0
[ $# -gt 0 ] || set -- files net life cmds link ssh reboot
declare -a pids
for s; do (set +e; (set -e; one "$s") >"$logs/$s" 2>&1) & pids+=($!); done
i=0
for s; do wait "${pids[$i]}" || failed=1; i=$((i + 1)); cat "$logs/$s"; done
rm -rf "$logs"; exit $failed
