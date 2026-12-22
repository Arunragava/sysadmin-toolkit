#!/usr/bin/env bash
# Warn when a filesystem is running out of space or inodes.
set -uo pipefail

usage() {
  cat <<'USAGE'
Usage: disk-check.sh [-w PERCENT] [-c PERCENT] [PATH...]

  -w PERCENT  warning level (default 80)
  -c PERCENT  critical level (default 90)
  -h          show this help

With no PATH, every real filesystem is checked.
Exit codes: 0 = OK, 1 = warning, 2 = critical, 3 = usage error
USAGE
}

die() { echo "disk-check: $1" >&2; exit 3; }

warn=80 crit=90
while getopts ':w:c:h' opt; do
  case $opt in
    w) warn=$OPTARG ;;
    c) crit=$OPTARG ;;
    h) usage; exit 0 ;;
    :) die "-$OPTARG needs a value" ;;
    *) die "unknown option -$OPTARG (try -h)" ;;
  esac
done
shift $((OPTIND - 1))

for level in "$warn" "$crit"; do
  [[ $level =~ ^([1-9][0-9]?|100)$ ]] || die "levels must be whole numbers from 1 to 100"
done
(( warn < crit )) || die "the warning level must be lower than the critical level"

args=("--output=pcent,ipcent,target")
if (( $# )); then
  args+=(-- "$@")
else
  # Pseudo and read-only image filesystems always look full or empty.
  for type in tmpfs devtmpfs squashfs efivarfs iso9660; do args+=(-x "$type"); done
fi

out=$(df "${args[@]}") || die "df could not read one or more filesystems"

status=0
while read -r space inodes mount; do
  space=${space%\%} inodes=${inodes%\%}
  # df prints "-" where a filesystem does not report a value.
  [[ $space =~ ^[0-9]+$ ]] || space=0
  [[ $inodes =~ ^[0-9]+$ ]] || inodes=0
  worst=$(( space > inodes ? space : inodes ))

  label=OK level=0
  if (( worst >= crit )); then label=CRITICAL level=2
  elif (( worst >= warn )); then label=WARNING level=1
  fi
  (( level > status )) && status=$level
  printf '%-8s  space %3d%%  inodes %3d%%  %s\n' "$label" "$space" "$inodes" "$mount"
done < <(tail -n +2 <<<"$out")

exit "$status"
