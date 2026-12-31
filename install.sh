#!/bin/bash
# Copyright 2026 Yanone
# SPDX-License-Identifier: GPL-3.0-or-later
# Installs agentsandbox. Run it again to update. Boxes keep
# running, only their open connections are cut.
set -euo pipefail
[ "$(id -u)" = 0 ] || exec sudo -- "$(realpath "$0")" "$@"
cd "$(dirname "$(realpath "$0")")"

version=$(systemctl --version | awk 'NR==1{print $2}')
[ "${version%%[!0-9]*}" -ge 258 ] || { echo "agentsandbox needs systemd 258 or newer, this is $version." >&2; exit 1; }
for tool in ip mount findmnt useradd python3; do
    command -v "$tool" >/dev/null || { echo "Missing: $tool" >&2; exit 1; }
done

if [ -e /usr/local/bin/box ] && ! grep -qs /etc/agentsandbox /usr/local/bin/box; then
    echo "Another program is already installed as /usr/local/bin/box. Remove or rename it first." >&2; exit 1
fi
install -D -m 755 bin/box /usr/local/bin/box
install -D -m 755 -t /usr/local/libexec/agentsandbox libexec/forward libexec/gate libexec/init libexec/probe
install -D -m 644 -t /usr/local/share/agentsandbox/presets share/presets/*
install -D -m 644 -t /etc/systemd/system systemd/*
if command -v restorecon >/dev/null; then
    restorecon -R /usr/local/bin/box /usr/local/libexec/agentsandbox /usr/local/share/agentsandbox /etc/systemd/system
fi
/usr/local/bin/box _update
systemctl daemon-reload
# These would otherwise stay on the old version.
systemctl try-restart 'agentsandbox-gate@*.service' 'agentsandbox-fwd-*.service'
echo 'Installed the command “box”. Try: box create myproject'
