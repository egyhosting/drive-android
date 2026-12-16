#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 EgyHosting
# SPDX-License-Identifier: AGPL-3.0-or-later OR GPL-2.0-only
#
# Emulator smoke test for the R8 (minified) release of EgyHosting Drive. No server account is used.
#
#   egd-emulator-test.sh <baseline.apk> <r8.apk> <mapping.txt> <out-dir>
#
# baseline.apk: the unminified build that is live on Google Play, signed with the same key.
#   1. upgrade:  install baseline, launch, monkey, start every activity  -> install -r R8 build, launch, start every
#                activity again. An activity that crashes only in the R8 build is an R8 regression.
#   2. fresh:    uninstall, install the R8 build, launch, monkey.
# Fails on: any crash of the R8 build outside the activity sweep, an activity that crashes only in the R8 build,
# and linkage errors (NoSuchMethodError, NoClassDefFoundError, ...) logged by the R8 build's processes.
set -u
export LC_ALL=C

BASELINE_APK=$1
R8_APK=$2
MAPPING=$3
OUT=$4
PKG=com.egyhosting.drive
MONKEY_SEED=4242
MONKEY_EVENTS=1500
BASELINE_MONKEY_EVENTS=300
LINKAGE_ERRORS='NoSuchMethodError|NoSuchFieldError|NoClassDefFoundError|AbstractMethodError|IncompatibleClassChangeError|VerifyError'
PLATFORM_CLASS='^NoClassDefFoundError: Failed resolution of: L(java|javax|android|dalvik)/'
REFLECTION_WARNINGS='ClassNotFoundException|JsonSyntaxException|JsonIOException|Unable to invoke no-args constructor|Resources\$NotFoundException|InflateException'

mkdir -p "$OUT/screens" "$OUT/sweep"
SUMMARY="$OUT/summary.txt"
FAILURES="$OUT/failures.txt"
: > "$SUMMARY"
: > "$FAILURES"

aapt2=$(ls "$ANDROID_HOME"/build-tools/*/aapt2 | sort -V | tail -1)
retrace=$(ls "$ANDROID_HOME"/cmdline-tools/*/bin/retrace 2>/dev/null | head -1)

note() { echo "$*" | tee -a "$SUMMARY"; }
fail() { echo "$*" | tee -a "$FAILURES"; }

prepare_device() {
  adb root > /dev/null 2>&1 && sleep 3 && adb wait-for-device
  adb logcat -G 16M > /dev/null 2>&1
  # Crash dialogs would cover the next activity in the sweep.
  adb shell settings put global show_first_crash_dialog 0
  adb shell settings put secure show_first_crash_dialog_dev_option 0
  adb shell settings put global hide_error_dialogs 1
}

grant_permissions() {
  adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS > /dev/null 2>&1 || true
}

clear_crashes() { adb logcat -b crash -c; }

# Prints crash buffer entries of our package (empty when there was no crash).
crashes() { adb logcat -b crash -d -v threadtime | grep -A60 "Process: $PKG" ; }

screenshot() { adb exec-out screencap -p > "$OUT/screens/$1.png" 2>/dev/null || true; }

launch() {
  adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1
  sleep 12
}

run_monkey() {
  local phase=$1 events=$2
  adb shell monkey -p "$PKG" --pct-syskeys 0 --pct-appswitch 5 --throttle 200 -s "$MONKEY_SEED" -v "$events" \
    > "$OUT/monkey-$phase.txt" 2>&1
  local code=$? sent
  sent=$(grep -cE '^ *:Sending|^Events injected' "$OUT/monkey-$phase.txt")
  note "$phase: monkey exit $code, $(grep -m1 -E '^Events injected' "$OUT/monkey-$phase.txt" || echo 'no events injected line')"
  [ "$sent" -gt 0 ] || fail "$phase: monkey did not run (see monkey-$phase.txt)"
}

# Records "crash|ok <exception>" per activity into $OUT/sweep/<phase>.txt.
sweep_activities() {
  local phase=$1 activity result
  : > "$OUT/sweep/$phase.txt"
  for activity in $ACTIVITIES; do
    clear_crashes
    timeout 30 adb shell am start -W -n "$PKG/$activity" > /dev/null 2>&1
    sleep 3
    result=$(crashes)
    if [ -n "$result" ]; then
      echo "$activity crash $(echo "$result" | grep -m1 -oE '(Caused by: )?[a-zA-Z0-9_.$]+(Exception|Error)[^ ]*' | tail -1)" \
        >> "$OUT/sweep/$phase.txt"
      echo "$result" > "$OUT/sweep/$phase-$(basename "$activity").crash.txt"
    else
      echo "$activity ok" >> "$OUT/sweep/$phase.txt"
    fi
    adb shell am force-stop "$PKG"
  done
  note "$phase: activity sweep $(grep -c ' ok' "$OUT/sweep/$phase.txt") ok, $(grep -c ' crash' "$OUT/sweep/$phase.txt") crash"
}

# Crash check outside the sweep: everything in the crash buffer since the last clear.
# A crash of the production build is reported but is not an R8 failure.
check_crashes() {
  local phase=$1 result report=fail
  [ "${2:-}" = baseline ] && report=note
  result=$(crashes)
  if [ -n "$result" ]; then
    echo "$result" > "$OUT/crash-$phase.txt"
    if [ -n "$retrace" ] && [ -f "$MAPPING" ]; then
      "$retrace" "$MAPPING" "$OUT/crash-$phase.txt" > "$OUT/crash-$phase.retraced.txt" 2>&1 || true
    fi
    $report "$phase: app crashed: $(echo "$result" | grep -m1 -E 'Exception|Error')"
  else
    note "$phase: no crash"
  fi
}

app_pids() {
  grep -oE "Start proc [0-9]+:$PKG[:/]" "$1" | grep -oE '[0-9]+' | sort -u | paste -sd'|'
}

# Linkage errors in any log line of the app's processes; logged-and-caught ones count too.
# Linkage errors in any log line of the app's processes, logged-and-caught ones too. The production build is the
# reference: only errors (error type + missing class or member) it does not have are R8 regressions.
check_log() {
  local phase=$1 log=$2 pids new known names platform
  pids=$(app_pids "$log")
  [ -n "$pids" ] || { fail "$phase: no app process seen in logcat"; return; }
  awk -v p="^($pids)\$" '$3 ~ p' "$log" > "$OUT/logcat-$phase-app.txt"
  grep -oE "($LINKAGE_ERRORS)[^;]*;?" "$OUT/logcat-$phase-app.txt" | sort -u > "$OUT/linkage-$phase.txt"
  note "$phase: $(grep -cE "$REFLECTION_WARNINGS" "$OUT/logcat-$phase-app.txt") log lines matching reflection/resource warning patterns"
  grep -E "$REFLECTION_WARNINGS" "$OUT/logcat-$phase-app.txt" | cut -c32- | cut -c1-200 | sort | uniq -c | sort -rn | head -3 \
    | while read -r line; do note "  $phase warning x$line"; done
  [ "$phase" = baseline ] && { note "baseline: linkage errors: $(paste -sd'|' "$OUT/linkage-baseline.txt")"; return; }
  known=$(comm -12 "$OUT/linkage-$phase.txt" "$OUT/linkage-baseline.txt" | paste -sd'|')
  [ -z "$known" ] || note "$phase: linkage errors also in the production build: $known"
  new=$(comm -23 "$OUT/linkage-$phase.txt" "$OUT/linkage-baseline.txt")
  # Platform classes missing on this API level (newer Android APIs, desktop Java such as javax.swing used by an
  # unused library) only fail verification of code that is never run here; R8 changes which classes ART verifies.
  platform=$(echo "$new" | grep -E "$PLATFORM_CLASS")
  [ -z "$platform" ] || note "$phase: platform classes missing on this API level (not R8): $(echo "$platform" | paste -sd'|')"
  new=$(echo "$new" | grep -vE "$PLATFORM_CLASS")
  [ -n "$new" ] || return 0
  names=$(grep -E "$LINKAGE_ERRORS" "$OUT/logcat-$phase-app.txt" | grep -oE 'Class<[^>]+>' | sort -u | head -10 \
    | sed -E 's/Class<(.*)>/\1/' | while read -r obf; do
        echo "$obf=$(grep -m1 -E "^[^ ]+ -> ${obf//./\\.}:\$" "$MAPPING" | cut -d' ' -f1)"; done | paste -sd' ')
  fail "$phase: linkage errors not in the production build: $(echo "$new" | paste -sd'|') | classes: $names"
}

start_logcat() {
  adb logcat -c
  adb logcat -v threadtime > "$OUT/logcat-$1.txt" 2>&1 &
  LOGCAT_PID=$!
}

stop_logcat() { kill "$LOGCAT_PID" 2> /dev/null; wait "$LOGCAT_PID" 2> /dev/null; }

ACTIVITIES=$("$aapt2" dump xmltree --file AndroidManifest.xml "$R8_APK" \
  | awk '/E: (activity|activity-alias) /{want=1; next} want && /android:name\(/ { match($0, /="[^"]+"/);
      print substr($0, RSTART + 2, RLENGTH - 3); want=0 } /E: /{want=0}' | sort -u)
note "activities in manifest: $(echo "$ACTIVITIES" | wc -l)"
[ "$(echo "$ACTIVITIES" | wc -l)" -ge 10 ] || fail "could not read the activity list from the manifest"
note "device: API $(adb shell getprop ro.build.version.sdk | tr -d '\r'), $(adb shell getprop ro.product.cpu.abi | tr -d '\r')"

prepare_device

# 1. Upgrade from the production build.
adb uninstall "$PKG" > /dev/null 2>&1
start_logcat baseline
adb install "$BASELINE_APK" > "$OUT/install-baseline.txt" 2>&1 || fail "baseline: install failed: $(cat "$OUT/install-baseline.txt")"
grant_permissions
clear_crashes
launch
screenshot 1-baseline-first-launch
check_crashes baseline-launch baseline
run_monkey baseline "$BASELINE_MONKEY_EVENTS"
check_crashes baseline-monkey baseline
clear_crashes
sweep_activities baseline
stop_logcat
check_log baseline "$OUT/logcat-baseline.txt"

start_logcat upgrade
adb install -r "$R8_APK" > "$OUT/install-upgrade.txt" 2>&1 || fail "upgrade: install -r failed: $(cat "$OUT/install-upgrade.txt")"
note "upgrade: installed versionCode $(adb shell dumpsys package "$PKG" | grep -m1 -oE 'versionCode=[0-9]+')"
clear_crashes
launch
screenshot 2-upgrade-first-launch
check_crashes upgrade-launch
sweep_activities upgrade
stop_logcat
check_log upgrade "$OUT/logcat-upgrade.txt"

# Activities that crash only after the switch to the R8 build.
regressions=$(join <(grep ' crash' "$OUT/sweep/upgrade.txt" | sort) <(grep ' ok' "$OUT/sweep/baseline.txt" | sort) \
  | awk '{print $1" "$3}')
if [ -n "$regressions" ]; then
  fail "upgrade: activities crashing only in the R8 build: $regressions"
fi
note "both builds crash (missing extras without an account, not R8): \
$(join <(grep ' crash' "$OUT/sweep/upgrade.txt" | sort) <(grep ' crash' "$OUT/sweep/baseline.txt" | sort) | awk '{print $1}' | paste -sd' ')"

# 2. Fresh install.
adb uninstall "$PKG" > /dev/null 2>&1
start_logcat fresh
adb install "$R8_APK" > "$OUT/install-fresh.txt" 2>&1 || fail "fresh: install failed: $(cat "$OUT/install-fresh.txt")"
grant_permissions
clear_crashes
launch
screenshot 3-fresh-first-launch
check_crashes fresh-launch
clear_crashes
run_monkey fresh "$MONKEY_EVENTS"
check_crashes fresh-monkey
screenshot 4-fresh-after-monkey
stop_logcat
check_log fresh "$OUT/logcat-fresh.txt"

if [ -s "$FAILURES" ]; then
  note "RESULT: FAIL"
  exit 1
fi
note "RESULT: PASS"
