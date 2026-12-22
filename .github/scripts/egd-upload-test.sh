#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 EgyHosting
# SPDX-License-Identifier: AGPL-3.0-or-later OR GPL-2.0-only
#
# Uploads files from the emulator to a throwaway Nextcloud server that runs on the same machine.
#
#   egd-upload-test.sh <app.apk> <out-dir>
#
# Expects the server on http://10.0.2.2:8080 (as seen by the emulator) with the test account below.
set -u
export LC_ALL=C

APK=$1
OUT=$2
PKG=com.egyhosting.drive
SERVER=http://10.0.2.2:8080
HOST_DAV=http://localhost:8080/remote.php/dav/files/admin
TEST_USER=admin
TEST_PASSWORD=throwaway-test-only
WAIT_SECONDS=150

mkdir -p "$OUT/screens"
SUMMARY="$OUT/summary.txt"
: > "$SUMMARY"
note() { echo "$*" | tee -a "$SUMMARY"; }
screenshot() { adb exec-out screencap -p > "$OUT/screens/$1.png" 2>/dev/null || true; }
dump_ui() { adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1; adb pull -q /sdcard/ui.xml "$OUT/ui-$1.xml" > /dev/null 2>&1; }
visible_text() { grep -oE ' text="[^"]+"' "$OUT/ui-$1.xml" 2>/dev/null | cut -d'"' -f2 | tr '\n' '|' | head -c 700; }

# Taps the first element whose resource id or text matches.
tap() {
  local bounds
  dump_ui tap
  bounds=$(tr '>' '\n' < "$OUT/ui-tap.xml" | grep -E "resource-id=\"$PKG:id/$1\"|text=\"$2\"" | grep -oE 'bounds="[^"]+"' | head -1 | grep -oE '[0-9]+' | tr '\n' ' ')
  [ -n "$bounds" ] || { note "tap: no $1 / $2 on screen: $(visible_text tap)"; return 1; }
  # shellcheck disable=SC2086
  set -- $bounds
  adb shell input tap $((($1 + $3) / 2)) $((($2 + $4) / 2))
}

adb root > /dev/null 2>&1 && sleep 3 && adb wait-for-device
adb logcat -G 16M
adb install -g "$APK" > /dev/null || { note "install failed"; exit 1; }

adb shell am start -W -n "$PKG/com.owncloud.android.authentication.AuthenticatorActivity" > /dev/null
sleep 8
adb shell "am start -W -n $PKG/com.owncloud.android.authentication.AuthenticatorActivity -a android.intent.action.VIEW -d 'nc://login/server:$SERVER&user:$TEST_USER&password:$TEST_PASSWORD'" > /dev/null
sleep 25
note "accounts: $(adb shell dumpsys account | grep -oE 'Account \{name=[^}]*' | sort -u | tr '\n' ' ')"
screenshot login; dump_ui login; note "after login: $(visible_text login)"

upload() {
  local name=$1 mime=$2 collection=$3 dir=$4 id status=missing i
  adb push "$OUT/$name" "/sdcard/$dir/$name" > /dev/null
  adb shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file:///sdcard/$dir/$name" > /dev/null
  adb shell content call --uri content://media --method scan_volume --arg external_primary > /dev/null 2>&1
  sleep 5
  id=$(adb shell content query --uri "content://media/external/$collection/media" --projection _id:_display_name | grep "$name" | grep -oE '_id=[0-9]+' | cut -d= -f2 | head -1)
  adb shell "am start -W -n $PKG/com.owncloud.android.ui.activity.ReceiveExternalFilesActivity -a android.intent.action.SEND -t $mime --eu android.intent.extra.STREAM content://media/external/$collection/media/$id --grant-read-uri-permission" > /dev/null
  sleep 8
  screenshot "share-$name"
  tap uploader_choose_folder Upload
  for i in $(seq 1 $((WAIT_SECONDS / 5))); do
    sleep 5
    if curl -sf -o /dev/null -u "$TEST_USER:$TEST_PASSWORD" "$HOST_DAV/$name"; then status="uploaded after ~$((i * 5)) s"; break; fi
  done
  note "UPLOAD $name (media id ${id:-none}): $status"
  if [ "$status" = missing ]; then
    adb shell am start -W -n "$PKG/com.owncloud.android.ui.activity.UploadListActivity" > /dev/null 2>&1
    sleep 4; screenshot "list-$name"; dump_ui list; note "upload list: $(visible_text list)"
  fi
}

upload photo.jpg image/jpeg images Pictures
upload tone.mp3 audio/mpeg audio Music
upload clip.mp4 video/mp4 video Movies

adb shell dumpsys jobscheduler "$PKG" > "$OUT/jobs.txt" 2>&1
adb logcat -d -v time > "$OUT/logcat.txt"
if grep -q missing "$SUMMARY"; then note "RESULT: FAIL"; else note "RESULT: PASS"; fi
