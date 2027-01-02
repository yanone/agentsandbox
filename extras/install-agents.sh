#!/bin/bash
# Copyright 2026 Yanone
# SPDX-License-Identifier: GPL-3.0-or-later
# Installs or updates coding agents for all boxes, from their makers.
# Usage: ./install-agents.sh [claude] [codex] [antigravity]   (default: all)
set -euo pipefail
[ "$(id -u)" = 0 ] || exec sudo -- "$(realpath "$0")" "$@"
[ $# -gt 0 ] || set -- claude codex antigravity
get() { curl -fsSL --proto '=https' "$@"; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Signed packages from Anthropic's dnf repository. Later updates also come with
# the normal system updates.
claude() {
    local key=/etc/pki/rpm-gpg/RPM-GPG-KEY-claude-code
    command -v gpg >/dev/null || dnf -y -q install gnupg2
    get -o "$tmp/key" https://downloads.claude.ai/keys/claude-code.asc
    # https://code.claude.com/docs/en/setup
    [ "$(gpg --homedir "$tmp" --batch --with-colons --show-keys "$tmp/key" 2>/dev/null | awk -F: '$1 == "pub" {p = 1} $1 == "fpr" && p {print $10; p = 0}')" = \
        31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE ] || { echo "Claude Code: wrong signing key, stopping." >&2; exit 1; }
    install -m 644 "$tmp/key" "$key"
    cat >/etc/yum.repos.d/claude-code.repo <<REPO
[claude-code]
name=Claude Code
baseurl=https://downloads.claude.ai/claude-code/rpm/stable
enabled=1
gpgcheck=1
gpgkey=file://$key
REPO
    dnf -y -q install claude-code
    dnf -y -q upgrade claude-code
}

# The newest release on GitHub, compared with the checksum GitHub publishes.
codex() {
    local file sum url
    file=codex-$(uname -m)-unknown-linux-musl
    get -o "$tmp/release" https://api.github.com/repos/openai/codex/releases/latest
    read -r url sum < <(python3 -I - "$tmp/release" "$file.tar.gz" <<'PY'
import json, sys
a = next(a for a in json.load(open(sys.argv[1]))["assets"] if a["name"] == sys.argv[2])
print(a["browser_download_url"], a["digest"].removeprefix("sha256:"))
PY
    )
    get -o "$tmp/codex.tar.gz" "$url"
    echo "$sum  $tmp/codex.tar.gz" | sha256sum -c --quiet
    tar -xzf "$tmp/codex.tar.gz" -C "$tmp" --no-same-owner "$file"
    install -m 755 "$tmp/$file" /usr/local/bin/codex
}

# Google's installer changes shell settings, so it runs without rights and in
# a temporary home. It compares the checksum itself.
antigravity() {
    install -d -m 755 "$tmp/agy"
    chmod 711 "$tmp"
    get -o "$tmp/agy/install.sh" https://antigravity.google/cli/install.sh
    chown -R nobody: "$tmp/agy"
    (cd "$tmp/agy" && runuser -u nobody -- env -i HOME="$tmp/agy" PATH=/usr/bin SHELL=/bin/bash bash install.sh --dir "$tmp/agy/bin") >"$tmp/agy.log" 2>&1 ||
        { cat "$tmp/agy.log" >&2; exit 1; }
    install -m 755 "$tmp/agy/bin/agy" /usr/local/bin/agy
}

for agent; do
    case $agent in claude | codex | antigravity) ;; *) echo "Unknown: $agent. Choose from: claude codex antigravity" >&2; exit 1 ;; esac
done
for agent; do
    echo "Installing $agent …"
    "$agent"
done
if command -v restorecon >/dev/null; then restorecon /usr/local/bin/{codex,agy} 2>/dev/null || true; fi
echo "Done. Agents you start from now on use the new versions. For those of a running T3 Code: box restart BOX"
