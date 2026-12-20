set -x
ART=$GITHUB_WORKSPACE/shots; mkdir -p "$ART"
PKG=it.plus.asfar.asfar
SIZE=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1); W=${SIZE%x*}; H=${SIZE#*x}; CX=$((W/2))
cap() { sleep "${2:-2}"; timeout 40 adb exec-out screencap -p > "$ART/$1.png" || { sleep 4; timeout 40 adb exec-out screencap -p > "$ART/$1.png"; }; }
tap() { if python3 tools_review/tap.py "$1" "$3"; then sleep "${2:-3}"; return 0; else echo "TAP_MISSING $1"; return 1; fi; }
adb uninstall $PKG >/dev/null 2>&1 || true
adb install -r app-release.apk
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null
adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 10
tap "متابعة بدون حساب" 6 || true

# ١٩) الدليل: الأيقونات الخطية والمساعد أولًا
adb shell input tap $((W*40/1000)) $((H*104/1000)); sleep 4
cap 83_guide_menu 2
tap "دليل الاستخدام" 7 || true
cap 84_guide_tiles 2

# ١٨) البحث في الكتب: لاتيني لأن لوحة adb لا تكتب عربيًا
adb shell am force-stop $PKG; adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 8
tap "المكتبة" 8 || true
tap "ابحث عن مؤلف أو قسم أو كتاب" 2 || true
adb shell input text "God"; sleep 5
cap 85_search_books 2
