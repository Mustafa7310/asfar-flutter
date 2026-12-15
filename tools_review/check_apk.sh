#!/usr/bin/env bash
# Hard packaging gate for a release APK.
# Fails on the defect that shipped on 2026-12-13: resources.arsc compressed with
# deflate (unzip -t, apksigner and zipalign all passed on that file, Android refused it).
set -euo pipefail

APK="${1:?usage: check_apk.sh <apk> [expected-native-code] [reference-apk]}"
EXPECT_ABI="${2:-}"
REF_APK="${3:-}"

[ -f "$APK" ] || { echo "FAIL: $APK not found"; exit 1; }
echo "== check_apk: $APK ($(stat -c %s "$APK") bytes)"

BT="$(ls -d "${ANDROID_HOME:-$HOME/Android/Sdk}"/build-tools/* 2>/dev/null | tail -1)"
[ -n "$BT" ] || { echo "FAIL: no build-tools found"; exit 1; }

# 1. resources.arsc must be STORED (compress_type 0). Android rejects it otherwise.
python3 - "$APK" <<'PY'
import sys, zipfile
apk = sys.argv[1]
z = zipfile.ZipFile(apk)
try:
    i = z.getinfo('resources.arsc')
except KeyError:
    sys.exit('FAIL: resources.arsc missing from ' + apk)
if i.compress_type != 0:
    sys.exit('FAIL: resources.arsc is compressed (compress_type=%d); must be Stored' % i.compress_type)
print('PASS: resources.arsc is Stored (%d bytes)' % i.file_size)
PY

# 2. Archive integrity.
unzip -tq "$APK" >/dev/null || { echo "FAIL: unzip -t"; exit 1; }
echo "PASS: unzip -t"

# 3. 16 KB page alignment and zip alignment.
"$BT/zipalign" -c -P 16 4 "$APK" || { echo "FAIL: zipalign -c -P 16 4"; exit 1; }
echo "PASS: zipalign -c -P 16 4"

# 4. Signature: v2 and v3 verified with the Asfar certificate.
"$BT/apksigner" verify -v --print-certs "$APK" > /tmp/sig.txt 2>&1 || { echo "FAIL: apksigner verify"; cat /tmp/sig.txt; exit 1; }
grep -q "Verified using v2 scheme (APK Signature Scheme v2): true" /tmp/sig.txt || { echo "FAIL: no v2 signature"; cat /tmp/sig.txt; exit 1; }
grep -q "Verified using v3 scheme (APK Signature Scheme v3): true" /tmp/sig.txt || { echo "FAIL: no v3 signature"; cat /tmp/sig.txt; exit 1; }
grep -q "6f5d3521bc76569090368df310b966bb563298ac9d1b7b7756ebb27fdd951cdb" /tmp/sig.txt || { echo "FAIL: unexpected signing certificate"; cat /tmp/sig.txt; exit 1; }
echo "PASS: v2 + v3 signatures, Asfar certificate"

# 5. Badging: version and native code.
"$BT/aapt2" dump badging "$APK" > /tmp/badging.txt 2>/dev/null || { echo "FAIL: aapt2 dump badging"; exit 1; }
VNAME="$(grep -oE "versionName='[^']+'" /tmp/badging.txt | head -1 | cut -d"'" -f2)"
VCODE="$(grep -oE "versionCode='[^']+'" /tmp/badging.txt | head -1 | cut -d"'" -f2)"
NC="$(grep -oE "native-code: .*" /tmp/badging.txt | head -1)"
echo "versionName=$VNAME versionCode=$VCODE $NC"
# الرقم المتوقع يُقرأ من pubspec.yaml، فلا تتعطل البوابة عند كل رفع إصدار.
EXP_NAME="$(grep '^version:' pubspec.yaml | head -1 | cut -d: -f2 | cut -d+ -f1 | tr -d ' \r')"
EXP_CODE="$(grep '^version:' pubspec.yaml | head -1 | cut -d: -f2 | cut -d+ -f2 | tr -d ' \r')"
[ -n "$EXP_NAME" ] && [ -n "$EXP_CODE" ] || { echo "FAIL: cannot read version from pubspec.yaml"; exit 1; }
[ "$VNAME" = "$EXP_NAME" ] || { echo "FAIL: versionName $VNAME != $EXP_NAME"; exit 1; }
[ "$VCODE" = "$EXP_CODE" ] || { echo "FAIL: versionCode $VCODE != $EXP_CODE"; exit 1; }
if [ -n "$EXPECT_ABI" ]; then
  echo "$NC" | grep -q "'$EXPECT_ABI'\$" || { echo "FAIL: native-code is not exactly $EXPECT_ABI ($NC)"; exit 1; }
  echo "PASS: native-code is exactly $EXPECT_ABI"
fi

# 6. Same build as the reference APK: every entry outside lib/ and META-INF/ must be
#    byte-identical, so the code and resources in this APK are exactly the ones the
#    emulator smoke exercised on the full APK. Only the native library set may differ,
#    plus assets/flutter_assets/NativeAssetsManifest.json, which is per-ABI by design.
if [ -n "$REF_APK" ]; then
  [ -f "$REF_APK" ] || { echo "FAIL: reference APK $REF_APK not found"; exit 1; }
  python3 - "$APK" "$REF_APK" <<'PY'
import sys, zipfile
a, b = sys.argv[1], sys.argv[2]
def snap(path):
    z = zipfile.ZipFile(path)
    skip = ('lib/', 'META-INF/', 'assets/flutter_assets/NativeAssetsManifest.json')
    return {i.filename: (i.CRC, i.file_size) for i in z.infolist()
            if not i.filename.startswith(skip)}
sa, sb = snap(a), snap(b)
only_a = sorted(set(sa) - set(sb))
only_b = sorted(set(sb) - set(sa))
diff = sorted(k for k in set(sa) & set(sb) if sa[k] != sb[k])
if only_a or only_b or diff:
    print('FAIL: APK differs from the reference outside lib/:')
    for k in only_a[:10]:
        print('  only in target:', k)
    for k in only_b[:10]:
        print('  only in reference:', k)
    for k in diff[:10]:
        print('  content differs:', k)
    sys.exit(1)
print('PASS: identical to the reference outside lib/ (%d entries compared)' % len(sa))
PY
fi

echo "== check_apk OK: $APK"
