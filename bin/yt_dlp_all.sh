#!/bin/sh

# Do _not_ exit on error
set +e

readonly categories="audiobooks
audiobooks_playlists_from_various_channels
debates
podcasts
podcasts_video
oneoffs
oneoffs_video
playlists
playlists_video
playlists_from_various_channels
playlists_from_various_channels_video
playlists_order_by_date
playlists_order_by_date_video
playlists_order_by_title
playlists_order_by_title_video
shakespeare"

for i in ${categories}
do
	yt-dlp --config-locations "${HOME}"/.yt-dlp/"${i}" -a "${HOME}"/cosmos/documents/yt_dlp_todo_"${i}"
done
