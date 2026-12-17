#!/usr/bin/env bash
set -euo pipefail
apk="${1:?APK required}"
sdk_bin="$ANDROID_HOME/build-tools/35.0.0"
package="${2:?package required}"
unzip -tq "$apk"
"$sdk_bin/zipalign" -c 4 "$apk"
"$sdk_bin/apksigner" verify --verbose --print-certs "$apk"
badging="$("$sdk_bin/aapt" dump badging "$apk")"
grep -Fq "package: name='$package'" <<<"$badging"
grep -Eq "^launchable-activity: name='[^']+'" <<<"$badging"
grep -Eq "^native-code:.*'arm64-v8a'.*'x86_64'|^native-code:.*'x86_64'.*'arm64-v8a'" <<<"$badging"
if grep -Fq "uses-permission: name='android.permission.INTERNET'" <<<"$badging"; then
  echo 'Unexpected Internet permission in offline build' >&2
  exit 1
fi
printf '%s\n' "$badging"
