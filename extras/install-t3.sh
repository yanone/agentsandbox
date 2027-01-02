#!/bin/bash
# Copyright 2026 Yanone
# SPDX-License-Identifier: GPL-3.0-or-later
# Installs one fixed version of the T3 Code server for all boxes.
# Usage: ./install-t3.sh [VERSION]
# Update on purpose: change the version and the checksums below, or pass a
# version and compare the checksum it prints.
set -euo pipefail
[ "$(id -u)" = 0 ] || exec sudo -- "$(realpath "$0")" "$@"

pinned=0.1.18
declare -A sums=(
    [x64]=f0e117ca1fd9319a6161db432f99db7f51ef26d59e1efdb5dd3001eab97f75b2
    [arm64]=2ca70437fa3e5ab01db0c9f97a8d4a8e9cd5f774815522816536f1ba6ed09bb5
)
version=${1:-$pinned}
case $(uname -m) in x86_64) arch=x64 ;; aarch64) arch=arm64 ;; *) echo "Unsupported processor" >&2; exit 1 ;; esac
file=t3-$version-linux-$arch.tar.gz
url=https://github.com/pingdotgg/t3code/releases/download/v$version

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL --proto '=https' -o "$tmp/$file" "$url/$file"
if [ "$version" = "$pinned" ]; then
    want=${sums[$arch]}
else
    want=$(curl -fsSL --proto '=https' "$url/SHA256SUMS" | awk -v f="$file" '$2 == f || $2 == "*" f {print $1}')
    echo "Not the pinned version. Published checksum: $want"
fi
echo "$want  $tmp/$file" | sha256sum -c --quiet
dir=/opt/agentsandbox/t3-$version
rm -rf "$dir"
mkdir -p "$dir" /usr/local/bin
tar -xzf "$tmp/$file" -C "$dir" --strip-components=1 --no-same-owner
chmod -R go-w "$dir"
ln -sfn "$dir/t3" /usr/local/bin/t3
if command -v restorecon >/dev/null; then restorecon -R /opt/agentsandbox /usr/local/bin/t3; fi
echo "Installed T3 Code $version. If an older version is running in a box, restart that box: box restart BOX"
