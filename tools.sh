#!/bin/bash
set -eu
source /etc/os-release
common='sysstat lsof strace net-tools iputils wget traceroute less zip unzip bzip2 rsync nano jq tree numactl bc file diffutils binutils hostname tar gzip findutils grep sed gawk coreutils'
if [ "$ID" = debian ]; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get -o Dir::Etc::sourcelist=sources.list.d/debian.sources -o Dir::Etc::sourceparts=- -o Acquire::Retries=3 update
    apt-get install -y --no-install-recommends ${common/iputils/iputils-ping} procps iproute2 \
        ca-certificates bind9-dnsutils netcat-openbsd curl vim xz-utils util-linux bsdextrautils fdisk time
    rm -rf /var/lib/apt/lists/*
else
    major=${VERSION_ID%%.*}
    microdnf --disablerepo='*' --enablerepo="ol${major}_baseos_latest" \
        --enablerepo="ol${major}_appstream" --setopt=install_weak_deps=0 install -y \
        ${common/coreutils/} procps-ng iproute bind-utils nmap-ncat which vim-enhanced xz util-linux time
fi
