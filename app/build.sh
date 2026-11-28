#!/data/data/com.termux/files/usr/bin/bash
# Build a Dockstation app on the phone, in Termux. No Android Studio/Gradle.
#   pkg install aapt2 d8 apksigner zipalign zip unzip openjdk-21 curl
#   app/build.sh                         -> app/build/dockstation.apk (the phone app)
#   app/build.sh ../tv dockstation-tv    -> tv/build/dockstation-tv.apk (the TV app)
set -euo pipefail
HERE=$(cd "${1:-$(dirname "$0")}" && pwd)
NAME=${2:-dockstation}
OUT="$HERE/build"
SDK="$HOME/.dockstation/sdk"
KEYSTORE="$HOME/.dockstation/app-signing.jks"   # keep it: updates must be signed with the same key

# Full android.jar files (Termux's aapt one has resources only), from Google's SDK repository.
#  - API 35 (Android 15, this phone) for compiling the Java code
#  - API 33 for linking resources: Termux's aapt2 (Android 13 era) cannot parse newer
#    resource tables ("illegal map type 'string'")
fetch_jar() {   # api zip sha1
  local jar="$SDK/android-$1.jar"
  if [[ ! -f $jar ]]; then
    mkdir -p "$SDK"
    curl -fL -o "$SDK/$2" "https://dl.google.com/android/repository/$2"
    echo "$3  $SDK/$2" | sha1sum -c - >&2
    unzip -p "$SDK/$2" '*/android.jar' > "$jar"
    rm "$SDK/$2"
  fi
  echo "$jar"
}
JAR=$(fetch_jar 35 platform-35_r02.zip 0bb560a90a7a2cbd0dd8348224d518b638fe7949)
LINK_JAR=$(fetch_jar 33 platform-33-ext3_r03.zip 394bc86d8d3452aa4d419b67743025a6fb2cd9d0)

rm -rf "$OUT"; mkdir -p "$OUT/gen" "$OUT/classes" "$OUT/dex"

aapt2 compile --dir "$HERE/res" -o "$OUT/res.zip"
aapt2 link -I "$LINK_JAR" --manifest "$HERE/AndroidManifest.xml" \
  --min-sdk-version 30 --target-sdk-version 34 \
  --java "$OUT/gen" -o "$OUT/unsigned.apk" "$OUT/res.zip"

javac -source 8 -target 8 -Xlint:-options -bootclasspath "$JAR" -d "$OUT/classes" \
  $(find "$HERE/src" "$OUT/gen" -name '*.java')
# Termux's d8 crashes (NullPointerException) on inner, anonymous and lambda classes compiled by
# javac 21; only top-level and static nested classes work. Fail early with a clear message.
bad=$(cd "$OUT/classes" && for f in $(find . -name '*$*.class'); do
  c=${f#./}; c=${c%.class}
  if javap -p -cp . "${c//\//.}" | grep -q ' this\$0;'; then echo "$c"; fi
done)
[[ -z $bad ]] || { echo "Non-static nested classes (make them static): $bad" >&2; exit 1; }
d8 --release --min-api 30 --lib "$JAR" --output "$OUT/dex" $(find "$OUT/classes" -name '*.class')
(cd "$OUT/dex" && zip -q -j "$OUT/unsigned.apk" classes.dex)
zipalign -f -p 4 "$OUT/unsigned.apk" "$OUT/aligned.apk"

if [[ ! -f $KEYSTORE ]]; then
  keytool -genkeypair -keystore "$KEYSTORE" -storepass dockstation -keypass dockstation \
    -alias dockstation -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Dockstation" >/dev/null
fi
apksigner sign --ks "$KEYSTORE" --ks-pass pass:dockstation --key-pass pass:dockstation \
  --out "$OUT/$NAME.apk" "$OUT/aligned.apk"
apksigner verify "$OUT/$NAME.apk"
echo "Built $OUT/$NAME.apk"
