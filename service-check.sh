#!/usr/bin/env bash
# Report whether systemd services are running. Never restarts or changes them.
set -uo pipefail

usage() {
  cat <<'USAGE'
Usage: service-check.sh [SERVICE...]

With service names, checks that each one is active.
With no names, lists every failed service.
Exit codes: 0 = OK, 2 = a service is down, 3 = cannot check
USAGE
}

die() { echo "service-check: $1" >&2; exit 3; }

case ${1:-} in
  -h|--help) usage; exit 0 ;;
  -*) die "unknown option $1 (try -h)" ;;
esac

command -v systemctl >/dev/null || die "systemctl not found; this script needs systemd"

if (( $# == 0 )); then
  failed=$(systemctl list-units --type=service --state=failed --no-legend --plain) \
    || die "could not talk to systemd"
  if [[ -z $failed ]]; then
    echo "OK        no failed services"
    exit 0
  fi
  while read -r unit _; do printf 'FAILED    %s\n' "$unit"; done <<<"$failed"
  exit 2
fi

status=0
for service in "$@"; do
  # is-active exits non-zero for a stopped service, so read its text instead.
  state=$(systemctl is-active -- "$service" 2>/dev/null)
  [[ -n $state ]] || die "could not talk to systemd"
  if [[ $state == active ]]; then
    printf 'OK        %s\n' "$service"
  else
    printf 'DOWN      %s (%s)\n' "$service" "$state"
    status=2
  fi
done
exit "$status"
