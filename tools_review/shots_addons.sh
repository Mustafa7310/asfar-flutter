set -x
ART=$GITHUB_WORKSPACE/shots; mkdir -p "$ART"
PKG=it.plus.asfar.asfar
SIZE=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1); W=${SIZE%x*}; H=${SIZE#*x}; CX=$((W/2))
cap() { sleep "${2:-2}"; timeout 40 adb exec-out screencap -p > "$ART/$1.png" || { sleep 5; timeout 40 adb exec-out screencap -p > "$ART/$1.png"; }; }
tap() { if python3 tools_review/tap.py "$1" "$3"; then sleep "${2:-3}"; return 0; else echo "TAP_MISSING $1"; return 1; fi; }
home() { adb shell am force-stop $PKG; adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 8; }
up() { adb shell input swipe $CX $((H*78/100)) $CX $((H*28/100)) 300; sleep 2; }
down() { adb shell input swipe $CX $((H*28/100)) $CX $((H*78/100)) 300; sleep 2; }
strip() { Y=$(python3 tools_review/findy.py "القراءات" || echo $((H*11/100))); adb shell input swipe $((W*85/100)) $Y $((W*12/100)) $Y 250; sleep 2; }
adb uninstall $PKG >/dev/null 2>&1 || true
adb install -r app-release.apk
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null
home
tap "متابعة بدون حساب" 5 || true

# ١) التنزيلات ← تبويب «الإضافات» (القسمان)
home; tap "التنزيلات" 5
for i in 1 2 3 4 5 6 7 8; do
  if tap "الإضافات" 7; then break; fi
  strip
done
sleep 8; cap 70_addons_tab 2
up; cap 71_addons_app 2
up; cap 72_addons_assistants 2

# تثبيت إضافة لفتح محادثتها لاحقًا
tap "موضع النص" 5 || true
sleep 3; cap 73_addon_sheet 2
tap "ثبّت" 8 || true
sleep 4; cap 74_addon_installed 2

# ٢) شاشة العبد: شريط الإضافات فوق سجل المحادثات
home; tap "العبد العبراني" 7
cap 75_abd_addons_bar 2
up; cap 76_abd_bar_scrolled 2

# ٣) محادثة إضافة مفتوحة (بلون الثيم)
tap "موضع النص" 8 || true
sleep 5; cap 77_addon_chat 2
adb shell pidof $PKG > "$ART/pid_after_chat.txt" 2>/dev/null || true

# ٤) صفحة إنشاء إضافة
home; tap "التنزيلات" 5
for i in 1 2 3 4 5 6 7 8; do
  if tap "الإضافات" 7; then break; fi
  strip
done
sleep 6
for i in 1 2 3 4 5 6; do
  if tap "إضافة جديدة" 6; then break; fi
  up
done
sleep 4; cap 78_addon_new 2
up; cap 79_addon_new_more 2
