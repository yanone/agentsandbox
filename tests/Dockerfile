# Copyright 2026 Yanone
# SPDX-License-Identifier: GPL-3.0-or-later
FROM fedora:45
RUN dnf -y install --setopt=install_weak_deps=False systemd dbus-broker util-linux iproute shadow-utils sudo python3 openssl \
    curl git hostname util-linux-script openssh-server openssh-clients zsh nodejs nodejs-npm procps-ng diffutils findutils tar gzip glibc-langpack-en ca-certificates && dnf clean all
RUN useradd -m -u 1000 tester && echo 'tester ALL=(ALL) NOPASSWD: ALL' >/etc/sudoers.d/tester \
    && useradd -m -u 1001 other
RUN systemctl mask systemd-logind getty.target console-getty.service
# A normal computer mounts everything as shared; Docker does not.
RUN printf '[Unit]\nDefaultDependencies=no\nBefore=sysinit.target\n[Service]\nType=oneshot\nExecStart=mount --make-rshared /\n[Install]\nWantedBy=sysinit.target\n' \
    >/etc/systemd/system/shared.service && systemctl enable shared.service
COPY . /src
RUN mkdir -p /run/systemd && /src/extras/install-t3.sh
CMD ["/usr/sbin/init"]
