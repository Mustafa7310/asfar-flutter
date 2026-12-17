set -x
ART=$GITHUB_WORKSPACE/shots; mkdir -p "$ART"
PKG=it.plus.asfar.asfar
SIZE=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1); W=${SIZE%x*}; H=${SIZE#*x}; CX=$((W/2))
cap() { sleep "${2:-2}"; timeout 40 adb exec-out screencap -p > "$ART/$1.png" || { sleep 5; timeout 40 adb exec-out screencap -p > "$ART/$1.png"; }; }
tap() { if python3 tools_review/tap.py "$1" "$3"; then sleep "${2:-3}"; return 0; else echo "TAP_MISSING $1"; return 1; fi; }
home() { adb shell am force-stop $PKG; adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 8; }
adb uninstall $PKG >/dev/null 2>&1 || true
adb install -r app-release.apk
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null
home
tap "متابعة بدون حساب" 5 || true

# ١) المكتبة: القائمة ثم صفحة المكتبة (الأغلفة والأزرار)
home; tap "المكتبة" 4
sleep 12; cap 40_library 2
adb shell input tap $CX $((H*500/1000)); sleep 6; cap 43_entry 2
adb shell pidof $PKG > "$ART/pid_after_entry.txt" 2>/dev/null || true

# ٢) فيديوهاتي وقوائم التشغيل، ثم اقتباساتي (بعد الرجوع إلى جذر المكتبة)
adb shell input keyevent 4; sleep 3
adb shell input keyevent 4; sleep 2
adb shell input tap $((W*678/1000)) $((H*162/1000)); sleep 5; cap 60_videos 2
adb shell input tap $((W*450/1000)) $((H*162/1000)); sleep 5; cap 61_quotes 2

# ٣) المفاهيم: التبويبات الثلاثة ثم صفحة مفهوم
home; tap "المفاهيم" 5; cap 50_concepts 3
tap "المسيحية" 3; cap 51_concepts_christianity 2
adb shell input tap $CX $((H*320/1000)); sleep 6; cap 52_concept_page 2
