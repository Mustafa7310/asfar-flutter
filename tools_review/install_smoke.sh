#!/usr/bin/env bash
# Install a release APK on the running emulator, prove it installs and opens,
# and record what actually got installed. Used for assets already published on a
# release (workflow apk-install-test) where the full UI smoke is not needed.
set -x

ART="$GITHUB_WORKSPACE/shots"; mkdir -p "$ART"
PKG=it.plus.asfar.asfar
R="$ART/install_report.txt"; : > "$R"

ABI_IN_APK=$(unzip -l app-release.apk | grep -oE 'lib/[^/]+/' | cut -d/ -f2 | sort -u | tr '\n' ' ')
echo "apk_abis=$ABI_IN_APK" >> "$R"
echo "emulator_abis=$(adb shell getprop ro.product.cpu.abilist | tr -d '\r')" >> "$R"

if ! adb install -r app-release.apk > "$ART/install_log.txt" 2>&1; then
  echo "FAIL install" >> "$R"
  cat "$ART/install_log.txt"
  exit 1
fi
echo "PASS install" >> "$R"

adb shell dumpsys package "$PKG" | grep -E "versionName|versionCode|primaryCpuAbi" >> "$R" || true

adb shell am start -n "$PKG/.MainActivity" >/dev/null 2>&1
sleep 12
timeout 40 adb exec-out screencap -p > "$ART/installed_home.png" || true
adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1
adb pull /sdcard/u.xml "$ART/installed_home.xml" >/dev/null 2>&1

if adb shell pidof "$PKG" >/dev/null 2>&1; then
  echo "PASS app_process_running" >> "$R"
else
  echo "FAIL app_process_running" >> "$R"
fi

if adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1 && adb shell cat /sdcard/u.xml | grep -q "مقارنة الترجمات"; then
  echo "PASS home_rendered" >> "$R"
else
  echo "FAIL home_rendered" >> "$R"
fi

cat "$R"
grep -q "^FAIL" "$R" && exit 1
exit 0
