set -x
ART=$GITHUB_WORKSPACE/shots; mkdir -p "$ART"
PKG=it.plus.asfar.asfar
SIZE=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1); W=${SIZE%x*}; H=${SIZE#*x}; CX=$((W/2))
cap() { sleep "${2:-2}"; timeout 40 adb exec-out screencap -p > "$ART/$1.png" || { sleep 4; timeout 40 adb exec-out screencap -p > "$ART/$1.png"; }; }
tap() { if python3 tools_review/tap.py "$1" "$3"; then sleep "${2:-3}"; return 0; else echo "TAP_MISSING $1"; return 1; fi; }
drawer() { adb shell input tap $((W-60)) $((H*36/1000)); sleep 3; }
adb uninstall $PKG >/dev/null 2>&1 || true
adb install -r app-release.apk
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null
adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 10
tap "متابعة بدون حساب" 6 || true

# ١) التنزيلات ← تبويب الإضافات (من درج القائمة)
drawer; tap "التنزيلات" 7 || true
for i in 1 2 3 4 5 6; do
  if tap "الإضافات" 6; then break; fi
  Y=$(python3 tools_review/findy.py "القراءات" || echo $((H*11/100)))
  adb shell input swipe $((W*85/100)) $Y $((W*12/100)) $Y 250; sleep 2
done
sleep 5; cap 70_addons_tab 2
adb shell input swipe $CX $((H*75/100)) $CX $((H*25/100)) 300; sleep 3; cap 71_addons_scrolled 2
adb shell input swipe $CX $((H*75/100)) $CX $((H*25/100)) 300; sleep 3; cap 72_addons_more 2

# ٢) شاشة العبد: شريط الإضافات
drawer; tap "العبد العبراني" 8 || true
cap 75_abd 2
