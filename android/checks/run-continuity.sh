#!/usr/bin/env bash
set -euo pipefail
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/classes"
javac --release 8 -d "$work/classes" android/playback/com/soulstream/audio/PcmSplice.java android/checks/ContinuityProbe.java
tools="$(find "$ANDROID_HOME/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)"
"$tools/d8" --lib "$ANDROID_HOME/platforms/android-36/android.jar" --min-api 24 --output "$work/probe.jar" "$work"/classes/com/soulstream/audio/*.class
adb push "$work/probe.jar" /data/local/tmp/continuity.jar
adb shell chmod 444 /data/local/tmp/continuity.jar
adb shell dalvikvm -cp /data/local/tmp/continuity.jar com.soulstream.audio.ContinuityProbe
