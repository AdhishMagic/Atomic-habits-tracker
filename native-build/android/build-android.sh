#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
SDK="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}"
: "${SDK:?Set ANDROID_SDK_ROOT to Android SDK path}"
: "${ECJ_JAR:?Set ECJ_JAR to the Eclipse compiler JAR (3.39.0 used in the verified build)}"
B="$SDK/build-tools/${ANDROID_BUILD_TOOLS:-35.0.1}"; P="$SDK/platforms/android-35/android.jar"; O="out-local"
mkdir -p "$O/gen" "$O/classes" "$O/dex" ../deliver
"$B/aapt2" compile --dir res -o "$O/res.zip"
"$B/aapt2" link -I "$P" --manifest AndroidManifest.xml --java "$O/gen" -o "$O/unsigned-base.apk" "$O/res.zip"
mapfile -d '' -t SOURCES < <(find src "$O/gen" -name '*.java' -print0)
java -jar "$ECJ_JAR" -source 1.8 -target 1.8 -bootclasspath "$P:$B/core-lambda-stubs.jar" -d "$O/classes" "${SOURCES[@]}"
mapfile -d '' -t CLASSES < <(find "$O/classes" -name '*.class' -print0)
"$B/d8" --min-api 26 --lib "$P" --output "$O/dex" "${CLASSES[@]}"
(cd "$O/dex" && zip -q ../unsigned-base.apk classes.dex)
"$B/zipalign" -f 4 "$O/unsigned-base.apk" "$O/aligned.apk"
if [[ -n "${KEYSTORE:-}" ]]; then
 : "${KEYSTORE_PASSWORD_FILE:?Set KEYSTORE_PASSWORD_FILE to a private file outside the repository}"
 "$B/apksigner" sign --ks "$KEYSTORE" --ks-pass "file:$KEYSTORE_PASSWORD_FILE" --out ../deliver/AtomicHabit-Android-custom.apk "$O/aligned.apk"
 "$B/apksigner" verify --verbose ../deliver/AtomicHabit-Android-custom.apk
else
 cp "$O/aligned.apk" ../deliver/AtomicHabit-Android-unsigned.apk
 echo 'Unsigned APK built. Set your private signing keystore outside this project to install.'
fi
