set -x
ART=$GITHUB_WORKSPACE/shots; mkdir -p "$ART"
SIZE=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+'); W=${SIZE%x*}; H=${SIZE#*x}; CX=$((W/2))
echo "SCREEN $W x $H"
cap() { sleep "${2:-3}"; adb exec-out screencap -p > "$ART/$1.png"; adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb pull /sdcard/u.xml "$ART/$1.xml" >/dev/null 2>&1; }
onhome() { adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb shell cat /sdcard/u.xml 2>/dev/null | grep -q "مرحباً بك"; }
ensure_home() { if ! onhome; then adb shell am start -n it.plus.asfar.asfar/.MainActivity; sleep 8; fi }
back1() { adb shell input keyevent 4; sleep 2; }
adb install -r app-release.apk
adb shell am start -n it.plus.asfar.asfar/.MainActivity
sleep 16
cap 01_home 2
adb shell input swipe $CX $((H*3/4)) $CX $((H/4)); cap 02_home_scrolled 2
adb shell input swipe $CX $((H/4)) $CX $((H*3/4)); sleep 1
for L in "مقارنة الترجمات" "القراءة" "المكتبة" "العبد العبراني" "المواضع المتوازية" "المفاهيم" "الملاحظات" "المحفوظات"; do
  ensure_home
  if python3 tools_review/tap.py "$L"; then sleep 5; cap "tile_$L" 1; fi
  back1; ensure_home
done
# read hub deep dive
if python3 tools_review/tap.py "القراءة"; then
  sleep 5; cap 10_read_hub 1
  python3 tools_review/tap.py "الكتاب المقدس" && { sleep 6; cap 11_bible 1; back1; }
  python3 tools_review/tap.py "القرآن الكريم" && { sleep 6; cap 12_quran 1; back1; }
  back1; ensure_home
fi
# drawer: swipe from right edge (RTL)
adb shell input swipe $((W-2)) $((H/2)) $((W/3)) $((H/2)) 300; sleep 2
if adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1 && adb shell cat /sdcard/u.xml | grep -q "التنزيلات"; then
  cap 20_drawer 1
  for L in "التنزيلات" "قاعدة البيانات" "دليل الاستخدام" "التراخيص والمصادر"; do
    if python3 tools_review/tap.py "$L"; then sleep 4; cap "drawer_$L" 1; fi
    back1
    adb shell input swipe $((W-2)) $((H/2)) $((W/3)) $((H/2)) 300; sleep 2
  done
else
  cap 20_drawer_FAILED 1
fi
cap 99_end 1
ls -la "$ART"
