#!/usr/bin/env bash
# Runs every script against temporary files, a local port and stand-ins for
# df, systemctl and ping. Changes nothing outside its own temporary folder.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

tmp=$(mktemp -d)
server=''
cleanup() { [[ -n $server ]] && kill "$server" 2>/dev/null; rm -rf "$tmp"; }
trap cleanup EXIT

pass=0 fail=0
check() {  # check NAME EXPECTED_EXIT EXPECTED_TEXT COMMAND...
  local name=$1 want=$2 text=$3 out got
  shift 3
  out=$("$@" 2>&1); got=$?
  if [[ $got == "$want" && $out == *"$text"* ]]; then
    pass=$((pass + 1)); echo "ok    $name"
  else
    fail=$((fail + 1)); printf 'FAIL  %s (exit %s, wanted %s)\n%s\n' "$name" "$got" "$want" "$out"
  fi
}

mkdir "$tmp/bin"
cat >"$tmp/bin/df" <<'STUB'
#!/bin/sh
printf 'Use%% IUse%% Mounted on\n %s   %s /mnt/my data\n' "$SPACE" "$INODES"
STUB
cat >"$tmp/bin/systemctl" <<'STUB'
#!/bin/sh
case "$1 $3" in
  "is-active nginx") echo active ;;
  "is-active mysql") echo failed; exit 3 ;;
  "is-active "*) echo inactive; exit 4 ;;
  *) [ -z "$FAILED" ] || echo "$FAILED loaded failed failed Test" ;;
esac
STUB
cat >"$tmp/bin/ping" <<'STUB'
#!/bin/sh
exit "$PING"
STUB
chmod +x "$tmp"/bin/*
stub() { env "PATH=$tmp/bin:$PATH" "$@"; }

echo "# disk-check"
check "real disk"         0 "space"       ./disk-check.sh -w 99 -c 100 /
check "below levels"      0 "OK"          stub SPACE=50% INODES=5% ./disk-check.sh
check "warning"           1 "WARNING"     stub SPACE=80% INODES=5% ./disk-check.sh
check "critical"          2 "CRITICAL"    stub SPACE=90% INODES=5% ./disk-check.sh
check "inodes full"       2 "CRITICAL"    stub SPACE=10% INODES=99% ./disk-check.sh
check "no inode data"     0 "inodes   0%" stub SPACE=10% INODES=- ./disk-check.sh
check "mount with space"  0 "/mnt/my data" stub SPACE=1% INODES=1% ./disk-check.sh
check "bad level"         3 "whole"       ./disk-check.sh -w abc
check "levels reversed"   3 "lower"       ./disk-check.sh -w 95 -c 90
check "missing path"      3 "df could"    ./disk-check.sh "$tmp/none"

echo "# service-check"
check "running"           0 "OK"          stub ./service-check.sh nginx
check "one down"          2 "mysql (failed)" stub ./service-check.sh nginx mysql
check "unknown service"   2 "inactive"    stub ./service-check.sh nothere
check "none failed"       0 "no failed"   stub FAILED= ./service-check.sh
check "list failed"       2 "FAILED    a.service" stub FAILED=a.service ./service-check.sh

echo "# backup"
src="$tmp/my data" dest="$tmp/backups"
mkdir "$src"; echo hello >"$src/file one.txt"
check "makes a backup"    0 "OK"          ./backup.sh -s "$src" -d "$dest"
made=("$dest"/my\ data-*.tar.gz)
mkdir "$tmp/restore"; tar -xzf "${made[0]}" -C "$tmp/restore"
check "restores the same" 0 ""            diff -r "$src" "$tmp/restore/my data"
check "checksum matches"  0 "OK"          env -C "$dest" sha256sum -c "$(basename "${made[0]}").sha256"
check "owner-only file"   0 "600"         stat -c %a "${made[0]}"
for day in 01 02 03; do touch "$dest/my data-202001$day-000000.tar.gz"{,.sha256}; done
touch "$dest/my data-notes.tar.gz" "$dest/other-20200101-000000.tar.gz"
sleep 1
check "removes old"       0 "20200103"    ./backup.sh -s "$src" -d "$dest" -k 2
left=("$dest"/my\ data-[0-9]*.tar.gz)
check "keeps two"         0 "2"           echo "${#left[@]}"
check "keeps other files" 0 ""            ls "$dest/my data-notes.tar.gz" "$dest/other-20200101-000000.tar.gz"
check "inside source"     3 "outside"     ./backup.sh -s "$src" -d "$src/sub/backups"
check "nothing created"   1 ""            test -e "$src/sub"
check "missing source"    3 "not found"   ./backup.sh -s "$tmp/none" -d "$dest"
check "refuses /"         3 "not supported" ./backup.sh -s / -d "$dest"
printf '#!/bin/sh\nexit 2\n' >"$tmp/bin/tar"; chmod +x "$tmp/bin/tar"
before=$(ls -A "$dest")
sleep 1   # backup names are one per second
check "tar failure"       2 "old backups were kept" stub ./backup.sh -s "$src" -d "$dest" -k 1
check "nothing lost"      0 ""            test "$before" = "$(ls -A "$dest")"

echo "# network-check"
python3 - "$tmp/port" <<'PY' &
import os, socket, sys, time
s = socket.socket(); s.bind(("127.0.0.1", 0)); s.listen(5)
with open(sys.argv[1] + ".new", "w") as f: f.write(str(s.getsockname()[1]))
os.rename(sys.argv[1] + ".new", sys.argv[1])
time.sleep(120)
PY
server=$!
for _ in {1..50}; do [[ -s $tmp/port ]] && break; sleep 0.1; done
port=$(<"$tmp/port")
check "open port"         0 "port open"   ./network-check.sh "127.0.0.1:$port"
kill "$server"; wait "$server" 2>/dev/null; server=''
check "closed port"       2 "closed"      ./network-check.sh "127.0.0.1:$port"
check "unknown name"      2 "resolve"     ./network-check.sh no-such-host.invalid:80
check "ping reply"        0 "ping reply"  stub PING=0 ./network-check.sh 127.0.0.1
check "no ping reply"     2 "no ping"     stub PING=1 ./network-check.sh 127.0.0.1
check "port too high"     3 "range"       ./network-check.sh 127.0.0.1:70000
check "unsafe input"      3 "not a valid" ./network-check.sh 'a;id:80'
check "no arguments"      3 "at least"    ./network-check.sh

echo
echo "$pass passed, $fail failed"
(( fail == 0 ))
