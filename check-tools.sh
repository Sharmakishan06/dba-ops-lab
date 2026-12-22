#!/usr/bin/env bash
# Safe smoke tests inside a disposable container as the database OS user.
set -eu
export LC_ALL=C TERM=xterm
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cd "$dir"
printf 'Testing as %s\n' "$(id -un)"
failed=0
passed=0
check() {
    local name=$1
    shift
    if ! command -v "$name" >/dev/null; then
        echo "MISSING $name"
    elif "$name" "$@" >result 2>error; then
        passed=$((passed+1))
        return
    else
        echo "FAILED $name $*"
        head -c 250 error
    fi
    failed=$((failed+1))
}
check id
check whoami
check hostname
check uname -a
check date
check uptime
check env
check printenv HOME
check pwd
check which bash
check type bash
check ulimit -a
check getent passwd "$(id -u)"
check ps -ef
check pgrep -f bash
check pkill --version
check kill -0 $$
check top -b -n 1
check free -m
check vmstat
check pidstat -p $$
check mpstat
check iostat -x
check sar -u 1 1
check lsof -p $$
check watch --version
check strace -V
check lscpu
if numactl --version >/dev/null 2>&1; then check numactl --version; else check numactl --hardware; fi
check nice true
check nohup true
check timeout 3 true
check sleep 0
check df -h
check du -sh .
check lsblk
check mount
check findmnt
check fdisk --version
check stat .
check mkdir scratch
check touch scratch/a
check chmod 600 scratch/a
check chown --version
check cp scratch/a b
check mv b c
check ln -s c link
check readlink link
check realpath c
check rm c link scratch/a
check rmdir scratch
check ls -la
check find . -type f
check xargs echo </dev/null
check ip addr
check ss -lnt
check netstat -an
check ping -c 1 -W 2 127.0.0.1
check nc -h
check tree .
check /usr/bin/time true
check traceroute --version
check dig -v
check nslookup -version
check curl --version
check wget --version
check gzip --version
check gunzip --version
check bzip2 --help
check xz --version
check tar -czf test.tar.gz --files-from /dev/null
check rsync --version
printf 'db 1\ndb 2\n' > sample
check zip -q test.zip sample
check unzip -t test.zip
check cat sample
check head sample
check tail sample
check grep db sample
check awk '{print $2}' sample
check sed 's/db/ops/g' sample
check cut -d ' ' -f2 sample
check sort sample
check uniq sample
check wc -l sample
check tr a-z A-Z <sample
check tee copy <sample
check diff sample copy
check cmp sample copy
check file sample
check strings sample
check less --version
check more --version
check vi --version
check vim --version
check nano --version
check jq -n '1+1'
check bc <<< '2+2'
check column -t sample
check sha256sum sample
check md5sum sample
check basename /tmp/db
check dirname /tmp/db
check printf '%s' ok
check bash --version
echo "$passed checks passed, $failed failed"
test "$failed" = 0
