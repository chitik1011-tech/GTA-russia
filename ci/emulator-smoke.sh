#!/usr/bin/env bash
set -euo pipefail
apk="${1:?APK required}"
out="${2:?log directory required}"
package="${3:?package required}"
mkdir -p "$out"
# sdkmanager/avdmanager and emulator may otherwise pick different SDK homes.
export ANDROID_USER_HOME="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/severograd-android"
export ANDROID_AVD_HOME="$ANDROID_USER_HOME/avd"
unset ANDROID_SDK_HOME
mkdir -p "$ANDROID_AVD_HOME"
# Do not leave an emulator behind when an assertion fails.
cleanup() {
  timeout 12 adb logcat -d -v brief >"$out/logcat.txt" 2>&1 || true
  timeout 8 adb emu kill >/dev/null 2>&1 || true
}
trap cleanup EXIT
printf 'no\n' | avdmanager create avd --force --name gta_smoke \
  --package 'system-images;android-35;google_apis;x86_64' --device 'pixel_2' \
  --path "$ANDROID_AVD_HOME/gta_smoke.avd" 2>&1 | tee "$out/avd-create.txt"
emulator -list-avds | tee "$out/avd-list.txt"
if ! grep -Fxq gta_smoke "$out/avd-list.txt"; then
  ls -la "$ANDROID_AVD_HOME" >&2
  echo 'Emulator could not locate the newly created AVD.' >&2
  exit 1
fi
accel=()
if [[ ! -w /dev/kvm ]] || ! emulator -accel-check | grep -Eq 'KVM .* (usable|working)'; then
  accel=(-accel off)
fi
emulator -avd gta_smoke -no-window -no-audio -no-snapshot -no-boot-anim -gpu swiftshader_indirect "${accel[@]}" >"$out/emulator.txt" 2>&1 &
emu_pid=$!
booted=false
for attempt in $(seq 1 300); do
  if ! kill -0 "$emu_pid" 2>/dev/null; then
    tail -n 100 "$out/emulator.txt" >&2
    exit 1
  fi
  if [[ "$(timeout 5 adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)" == 1 ]]; then
    booted=true
    break
  fi
  sleep 2
done
"$booted" || { echo 'Emulator did not finish booting' >&2; exit 1; }
adb shell input keyevent 82
adb install "$apk"
adb logcat -c
component="$(adb shell cmd package resolve-activity --brief "$package" | tr -d '\r' | tail -n 1)"
[[ "$component" == "$package/"* ]]
adb shell am start -W -n "$component" >"$out/activity.txt"
cat "$out/activity.txt"
grep -Fq 'Status: ok' "$out/activity.txt"
pid=''
ready=false
for attempt in $(seq 1 100); do
  pid="$(adb shell pidof -s "$package" | tr -d '\r' || true)"
  if [[ "$pid" =~ ^[0-9]+$ ]] && adb logcat -d --pid="$pid" -v brief >"$out/game.txt" && grep -Fq 'GTA_RUSSIA_READY' "$out/game.txt"; then
    ready=true
    break
  fi
  sleep 1
done
"$ready" || { echo 'Game never reported scene readiness' >&2; exit 1; }
sleep 8
[[ "$(adb shell pidof -s "$package" | tr -d '\r')" == "$pid" ]]
adb shell dumpsys activity activities >"$out/activities.txt"
grep -E 'mResumedActivity|topResumedActivity' "$out/activities.txt" | grep -F "$package/"
adb logcat -d --pid="$pid" -v brief >"$out/game.txt"
if grep -E 'FATAL EXCEPTION|Fatal signal|SCRIPT ERROR|Parse Error' "$out/game.txt"; then
  exit 1
fi
adb exec-out screencap -p >"$out/severograd-emulator.png"
test -s "$out/severograd-emulator.png"
echo 'APK installed, booted to the game, and stayed resumed on the API 35 x86_64 emulator.'
