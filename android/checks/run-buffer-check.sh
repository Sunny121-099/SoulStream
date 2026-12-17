#!/usr/bin/env bash
set -euo pipefail
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/classes"
# Use compile-time types from the preview build, then run against the APK.
while IFS= read -r file; do
  unzip -p "$file" classes.jar > "$work/$(basename "$file").jar"
done < <(find "$HOME/.gradle/caches/modules-2/files-2.1/androidx.media3" -name '*.aar')
sdk="$ANDROID_HOME/platforms/android-36/android.jar"
tools="$(find "$ANDROID_HOME/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)"
javac --release 8 -classpath "$sdk:$work/*" -d "$work/classes" android/checks/BackBufferProbe.java
"$tools/d8" --min-api 24 --lib "$sdk" --output "$work/probe.jar" "$work"/classes/com/soulstream/audio/*.class
adb push "$work/probe.jar" /data/local/tmp/retained.jar
adb shell chmod 444 /data/local/tmp/retained.jar
apk="$(adb shell pm path "$1" | tr -d '\r' | sed -n '1s/^package://p')"
test -n "$apk"
# Media3 reads android.os.Build. app_process registers Android framework JNI
# before invoking the probe, unlike a bare dalvikvm invocation.
result="$(adb shell "CLASSPATH='/data/local/tmp/retained.jar:$apk' app_process /system/bin com.soulstream.audio.BackBufferProbe")"
printf '%s\n' "$result"
grep -q 'Media3 sample queue passed:' <<< "$result"
