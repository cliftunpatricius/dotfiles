#!/bin/sh

set -e

readonly _track_shift="${1}"

test -n "${_track_shift}" || {
	printf 'Provide a track shift value\n' >&2
	exit 1
}

find . -type f -iname '*.flac' | while read -r i
do
	track_old="$(printf '%s' "${i}" | sed -E 's/^\.\///' | awk -F '.' '{print $1;}')"
	track_for_compute="$(printf '%s' "${track_old}" | sed -E 's/^0//')"
	track_new="$(printf '%02s' "$(( track_for_compute + _track_shift ))")"

	title="$(printf '%s' "${i}" | sed -E 's/^\.\///' | awk -F '.' '{print $2;}')"

	mv "${track_old}.${title}.flac" "${track_new}.${title}.flac"
done
