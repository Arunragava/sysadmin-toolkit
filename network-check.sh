#!/usr/bin/env bash
# Check that hosts resolve and that TCP ports accept connections.
set -uo pipefail

usage() {
  cat <<'USAGE'
Usage: network-check.sh [-t SECONDS] HOST[:PORT]...

  -t SECONDS  time limit for each check (default 3)
  -h          show this help

HOST:PORT tests a TCP connection. HOST alone sends one ping.
Write IPv6 addresses in brackets: [::1]:443
Exit codes: 0 = all reachable, 2 = something failed, 3 = usage error
USAGE
}

die() { echo "network-check: $1" >&2; exit 3; }

limit=3
while getopts ':t:h' opt; do
  case $opt in
    t) limit=$OPTARG ;;
    h) usage; exit 0 ;;
    :) die "-$OPTARG needs a value" ;;
    *) die "unknown option -$OPTARG (try -h)" ;;
  esac
done
shift $((OPTIND - 1))

[[ $limit =~ ^[1-9][0-9]{0,2}$ ]] || die "-t must be a whole number of seconds"
(( $# )) || die "give at least one HOST or HOST:PORT (try -h)"

status=0
report() {  # report LABEL TARGET DETAIL
  printf '%-8s  %s  %s\n' "$1" "$2" "$3"
  [[ $1 == OK ]] || status=2
}

for target in "$@"; do
  if [[ $target =~ ^\[([0-9A-Fa-f:.]+)\](:([0-9]{1,5}))?$ ]]; then
    host=${BASH_REMATCH[1]} port=${BASH_REMATCH[3]}
  elif [[ $target =~ ^([A-Za-z0-9_][A-Za-z0-9._-]*)(:([0-9]{1,5}))?$ ]]; then
    host=${BASH_REMATCH[1]} port=${BASH_REMATCH[3]}
  else
    die "not a valid HOST or HOST:PORT: $target"
  fi

  if [[ -n $port ]]; then
    port=$((10#$port))
    (( port >= 1 && port <= 65535 )) || die "port out of range: $target"
  fi

  if ! timeout "$limit" getent ahosts "$host" >/dev/null; then
    report FAILED "$target" "name does not resolve"
  elif [[ -n $port ]]; then
    # shellcheck disable=SC2016
    if timeout "$limit" bash -c 'exec 3<>"/dev/tcp/$1/$2"' _ "$host" "$port" 2>/dev/null; then
      report OK "$target" "port open"
    else
      report FAILED "$target" "port closed or timed out"
    fi
  elif ! command -v ping >/dev/null; then
    die "ping is not installed; use HOST:PORT instead"
  elif ping -c 1 -W "$limit" "$host" >/dev/null 2>&1; then
    report OK "$target" "ping reply"
  else
    report FAILED "$target" "no ping reply"
  fi
done
exit "$status"
