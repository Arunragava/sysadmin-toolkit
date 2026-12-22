#!/usr/bin/env bash
# Back up a folder to a dated .tar.gz, verify it, and remove old copies.
set -uo pipefail

usage() {
  cat <<'USAGE'
Usage: backup.sh -s SOURCE -d DESTINATION [-n NAME] [-k COUNT]

  -s SOURCE       folder to back up
  -d DESTINATION  folder to store backups in (created if missing)
  -n NAME         name for the backup files (default: the source folder's name)
  -k COUNT        how many backups to keep (default 7, 0 = keep all)
  -h              show this help

Old backups are removed only after the new one has been verified. Use a
different NAME for each source if two folders share the same name.
Exit codes: 0 = OK, 1 = made, but files changed while reading,
            2 = failed, 3 = usage error
USAGE
}

die() { echo "backup: $1" >&2; exit "${2:-2}"; }

src='' dest='' name='' keep=7
while getopts ':s:d:n:k:h' opt; do
  case $opt in
    s) src=$OPTARG ;;
    d) dest=$OPTARG ;;
    n) name=$OPTARG ;;
    k) keep=$OPTARG ;;
    h) usage; exit 0 ;;
    :) die "-$OPTARG needs a value" 3 ;;
    *) die "unknown option -$OPTARG (try -h)" 3 ;;
  esac
done
shift $((OPTIND - 1))

(( $# == 0 )) || die "unexpected argument: $1" 3
[[ -n $src && -n $dest ]] || die "both -s and -d are needed (try -h)" 3
[[ -d $src ]] || die "source folder not found: $src" 3
[[ $keep =~ ^(0|[1-9][0-9]{0,4})$ ]] || die "-k must be a whole number" 3

src=$(realpath -- "$src") || die "cannot read $src"
[[ $src != / ]] || die "backing up / is not supported; choose a folder" 3
# Checked before the folder is created, so a refused run leaves nothing behind.
dest=$(realpath -m -- "$dest") || die "cannot use $dest"
[[ $dest/ != "$src"/* ]] || die "the destination must be outside the source folder" 3

name=${name:-$(basename -- "$src")}
[[ $name != */* && $name != .* ]] || die "choose a backup name with -n (no slashes or leading dot)" 3

umask 077   # backups may hold private data, so only the owner can read them
mkdir -p -- "$dest" || die "cannot create $dest"

file=$name-$(date +%Y%m%d-%H%M%S).tar.gz
[[ ! -e $dest/$file ]] || die "$file already exists; try again in a second"
partial=$dest/.$file.partial
trap 'rm -f -- "$partial"' EXIT
trap 'exit 2' INT TERM

status=0
tar -czf "$partial" -C "$(dirname -- "$src")" -- "$(basename -- "$src")"
case $? in
  0) ;;
  1) status=1; echo "WARNING   some files changed while they were being read" ;;
  *) die "tar failed; no backup was made and old backups were kept" ;;
esac

tar -tzf "$partial" >/dev/null || die "the new backup is unreadable; old backups were kept"
mv -- "$partial" "$dest/$file" || die "could not save $dest/$file"
(cd -- "$dest" && sha256sum -- "$file" >"$file.sha256") || die "could not write the checksum"
echo "OK        $dest/$file ($(du -h -- "$dest/$file" | cut -f1))"

if (( keep > 0 )); then
  d='[0-9]'
  # Matches only this script's own file names. Globs sort oldest first.
  # shellcheck disable=SC2206
  old=("$dest/$name"-$d$d$d$d$d$d$d$d-$d$d$d$d$d$d.tar.gz)
  for (( i = 0; i < ${#old[@]} - keep; i++ )); do
    rm -f -- "${old[i]}" "${old[i]}.sha256" || die "could not remove ${old[i]}"
    echo "REMOVED   ${old[i]}"
  done
fi
exit "$status"
