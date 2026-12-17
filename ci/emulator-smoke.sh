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
  local rc=$?
  timeout 12 adb logcat -d -v brief >"$out/logcat.txt" 2>&1 || true
  if (( rc != 0 )); then
    timeout 10 adb shell dumpsys activity activities >"$out/activities-failed.txt" 2>&1 || true
    timeout 10 adb exec-out screencap -p >"$out/severograd-failed.png" 2>/dev/null || true
  fi
  timeout 8 adb emu kill >/dev/null 2>&1 || true
}
trap cleanup EXIT
printf 'no\n' | avdmanager create avd --force --name gta_smoke \
  --package 'system-images;android-35;default;x86_64' --device 'pixel_2' \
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
emulator -avd gta_smoke -no-window -no-audio -no-snapshot -no-boot-anim -gpu swangle "${accel[@]}" >"$out/emulator.txt" 2>&1 &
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
adb shell wm size 720x1280
adb shell wm density 240
# Acknowledge Android's first-use full-screen tutorial only on this disposable AVD.
adb shell settings put secure immersive_mode_confirmations confirmed
adb install --no-incremental "$apk"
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
# Slow software-emulated runners can leave the Home launcher behind the game
# with an unrelated ANR dialog. Stop only that known launcher on this disposable AVD.
home_app="$(adb shell cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME | tr -d '\r' | tail -n 1 | cut -d / -f 1)"
case "$home_app" in
  com.android.launcher3|com.google.android.apps.nexuslauncher) adb shell am force-stop "$home_app" ;;
esac
focused=false
for attempt in $(seq 1 30); do
  adb shell dumpsys window windows >"$out/windows.txt"
  if grep 'mCurrentFocus=' "$out/windows.txt" | grep -Fq "$package/"; then
    focused=true
    break
  fi
  sleep 1
done
"$focused" || { echo 'Game never received Android window focus' >&2; exit 1; }
sleep 8
[[ "$(adb shell pidof -s "$package" | tr -d '\r')" == "$pid" ]]
adb shell dumpsys activity activities >"$out/activities.txt"
grep -E 'mResumedActivity|topResumedActivity' "$out/activities.txt" | grep -F "$package/"
adb logcat -d --pid="$pid" -v brief >"$out/game.txt"
if grep -E 'FATAL EXCEPTION|Fatal signal|SCRIPT ERROR|Parse Error|ShaderGLES3: Program linking failed|shader failed to compile' "$out/game.txt"; then
  exit 1
fi
rendered_frame() {
  local target="$1"
  # Godot may report scene readiness while Android is still presenting a clear frame.
  for attempt in $(seq 1 24); do
    if timeout 8 adb exec-out screencap -p >"$target" && python3 ci/check-frame.py "$target" >"$target.check.txt" 2>&1; then
      cat "$target.check.txt"
      return 0
    fi
    sleep 2
  done
  cat "$target.check.txt" >&2
  return 1
}
rendered_frame "$out/severograd-emulator.png"
# Exercise the real on-screen buttons, not keyboard emulation.
read -r move_x move_y car_x car_y gas_x gas_y < <(python3 - "$out/severograd-emulator.png" <<'PYTHON'
import struct
import sys
from pathlib import Path

png = Path(sys.argv[1]).read_bytes()
assert png.startswith(b"\x89PNG\r\n\x1a\n")
width, height = struct.unpack_from(">II", png, 16)
assert width > height, (width, height)
scale = min(width / 1280, height / 720)
left, top = (width - 1280 * scale) / 2, (height - 720 * scale) / 2
print(*(round(x) for a, b in [(203, 560), (963, 647), (1195, 624)]
        for x in (left + a * scale, top + b * scale)))
PYTHON
)
adb shell input swipe "$move_x" "$move_y" "$move_x" "$move_y" 1500
adb shell input swipe "$car_x" "$car_y" "$car_x" "$car_y" 230
wait_for_game_log() {
  local marker="$1" baseline="${2:-0}" observed
  for attempt in $(seq 1 12); do
    adb logcat -d --pid="$pid" -v brief >"$out/game.txt"
    observed="$(grep -Fc "$marker" "$out/game.txt" || true)"
    (( observed > baseline )) && return 0
    if [[ "$(adb shell pidof -s "$package" | tr -d '\r' || true)" != "$pid" ]]; then
      echo "Game process stopped while waiting for $marker" >&2
      return 1
    fi
    sleep 1
  done
  echo "Missing game-state marker after input: $marker" >&2
  return 1
}
wait_for_game_log GTA_RUSSIA_ENTERED_CAR
adb shell input swipe "$gas_x" "$gas_y" "$gas_x" "$gas_y" 1400
wait_for_game_log GTA_RUSSIA_DRIVING
rendered_frame "$out/severograd-driving.png"
echo 'Verified walking to the car, entering it, and accelerating via Android touch.'
# Android BACK must transition the existing game process into pause and back out.
# Compare log marker counts so an earlier resume cannot satisfy the new assertion.
paused_before="$(grep -Fc GTA_RUSSIA_PAUSED "$out/game.txt" || true)"
adb shell input keyevent KEYCODE_BACK
wait_for_game_log GTA_RUSSIA_PAUSED "$paused_before"
adb exec-out screencap -p >"$out/severograd-paused.png"
test -s "$out/severograd-paused.png"
resumed_before="$(grep -Fc GTA_RUSSIA_RESUMED "$out/game.txt" || true)"
adb shell input keyevent KEYCODE_BACK
wait_for_game_log GTA_RUSSIA_RESUMED "$resumed_before"
[[ "$(adb shell pidof -s "$package" | tr -d '\r')" == "$pid" ]]
adb shell dumpsys activity activities >"$out/activities.txt"
grep -E 'mResumedActivity|topResumedActivity' "$out/activities.txt" | grep -F "$package/"
if grep -E 'FATAL EXCEPTION|Fatal signal|SCRIPT ERROR|Parse Error|ShaderGLES3: Program linking failed|shader failed to compile' "$out/game.txt"; then
  exit 1
fi
echo 'Verified pause and resume with the Android Back key in the same game process.'
echo 'APK installed, booted to the game, and stayed resumed on the API 35 x86_64 emulator.'
