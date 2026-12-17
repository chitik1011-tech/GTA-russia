#!/usr/bin/env bash
set -euo pipefail

version=4.5.1-stable
base="https://github.com/godotengine/godot-builds/releases/download/${version}"
editor="Godot_v${version}_linux.x86_64"
templates="Godot_v${version}_export_templates.tpz"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"
curl --fail --silent --show-error --location --retry 4 -o "$editor.zip" "$base/$editor.zip"
curl --fail --silent --show-error --location --retry 4 -o "$templates" "$base/$templates"

# Published SHA512-SUMS.txt on the official 4.5.1-stable release.
sha512sum --check <<SUMS
5bccbed65a94b82c7c319fdb15719ee8113a6e503976cc54e16f1c61fe95f3d74e5e40b8449b5bb89ff7f424574c20af01a4f5ef08b389e4dc338b245185b0b9  $editor.zip
8a65c73541184fbcf1a7afedb37c9c15ed0f3babdaafe36ff47ccc515548ac84bc7563ba5b94c253e6085b121ac608b7e03d35dfc0b2c8c690a646a8755b57e5  $templates
SUMS

bin="$HOME/.local/bin"
template_dir="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/${version/-/.}"
settings_dir="${XDG_CONFIG_HOME:-$HOME/.config}/godot"
mkdir -p "$bin" "$template_dir" "$settings_dir"
unzip -jo "$editor.zip" "$editor" -d "$bin"
mv "$bin/$editor" "$bin/godot"
chmod +x "$bin/godot"
unzip -jo "$templates" 'templates/android_debug.apk' 'templates/android_release.apk' -d "$template_dir"
printf '%s\n' "$bin" >>"$GITHUB_PATH"
# The standard native APK export uses the Godot-built templates; no Gradle plugin or NDK.
cat >"$settings_dir/editor_settings-4.5.tres" <<SETTINGS
[gd_resource type="EditorSettings" format=3]

[resource]
export/android/android_sdk_path = "$ANDROID_HOME"
export/android/java_sdk_path = "$JAVA_HOME"
SETTINGS
"$bin/godot" --version
