set -x
ART=$GITHUB_WORKSPACE/shots; mkdir -p "$ART"
SIZE=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+'); W=${SIZE%x*}; H=${SIZE#*x}; CX=$((W/2))
echo "SCREEN $W x $H"
cap() { sleep "${2:-3}"; adb exec-out screencap -p > "$ART/$1.png"; adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb pull /sdcard/u.xml "$ART/$1.xml" >/dev/null 2>&1; }
back1() { adb shell input keyevent 4; sleep 2; }
adb install -r app-release.apk
adb shell am start -n it.plus.asfar.asfar/.MainActivity
sleep 16
# gear/menu button top-left
adb shell input tap 30 52; sleep 3
adb shell uiautomator dump /sdcard/u.xml; adb shell cat /sdcard/u.xml | grep -o "التنزيلات" | head -1
cap 20_drawer 1
for L in "التنزيلات" "قاعدة البيانات" "دليل الاستخدام" "التراخيص والمصادر" "العبد العبراني" "إعدادات العبد"; do
  if python3 tools_review/tap.py "$L"; then sleep 4; cap "drawer_$L" 1; fi
  back1
  adb shell input tap 30 52; sleep 3
done
# home scrolled lower tiles
adb shell input keyevent 4; sleep 1
adb shell am start -n it.plus.asfar.asfar/.MainActivity; sleep 8
adb shell input swipe $CX $((H*4/5)) $CX $((H/5)); sleep 2
adb shell input swipe $CX $((H*4/5)) $CX $((H/5)); sleep 2
cap 30_home_bottom 1
python3 tools_review/tap.py "المحفوظات" && { sleep 5; cap 31_saved 1; back1; }
ls -la "$ART"
