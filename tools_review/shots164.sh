set -x
ART=$GITHUB_WORKSPACE/shots; mkdir -p "$ART"
PKG=it.plus.asfar.asfar
SIZE=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1); W=${SIZE%x*}; H=${SIZE#*x}; CX=$((W/2))
cap() { sleep "${2:-2}"; timeout 40 adb exec-out screencap -p > "$ART/$1.png" || { sleep 5; timeout 40 adb exec-out screencap -p > "$ART/$1.png"; }; }
tap() { if python3 tools_review/tap.py "$1" "$3"; then sleep "${2:-3}"; return 0; else echo "TAP_MISSING $1"; return 1; fi; }
home() { adb shell am force-stop $PKG; adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 8; }
adb install -r app-release.apk
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null
home
tap "متابعة بدون حساب" 5 || true
home; tap "المكتبة" 4
sleep 12; cap 40_library 2
# صفحة المكتبة: بطاقة المؤلف الأولى تحت البحث (Flutter لا يعرض نصوصًا لـuiautomator)
adb shell input tap $CX $((H*427/1000)); sleep 6; cap 43_entry 2
adb shell pidof $PKG > "$ART/pid_after_entry.txt" 2>/dev/null || true
