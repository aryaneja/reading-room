#!/bin/sh
# Name: Reading Room
# Author: Reading Room
# Icon: /mnt/us/koreader/plugins/readingroom.koplugin/readingroom.png
# DontUseFBInk
export KOREADER_READING_ROOM=newsblur
# KOReader temporarily owns the display. Hand the URL to the system browser
# only after the Kindle UI has resumed. Never evaluate article text as shell.
READING_ROOM_BROWSER=$(mktemp /tmp/readingroom.XXXXXX) || READING_ROOM_BROWSER=
export READING_ROOM_BROWSER
trap 'if [ -n "$READING_ROOM_BROWSER" ]; then rm -f "$READING_ROOM_BROWSER"; fi' EXIT
/mnt/us/koreader/koreader.sh --kual --asap /mnt/us/documents
status=$?
if [ "$status" = 0 ] && [ -s "$READING_ROOM_BROWSER" ]; then
    IFS= read -r url < "$READING_ROOM_BROWSER"
    case "$url" in
        https://*|http://*) lipc-set-prop com.lab126.appmgrd start "app://com.lab126.browser#going?url=$url" ;;
    esac
fi
exit "$status"
