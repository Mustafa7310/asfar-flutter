set -x
ART=$GITHUB_WORKSPACE/shots; mkdir -p "$ART"
cap() { sleep "${2:-3}"; adb exec-out screencap -p > "$ART/$1.png"; adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb pull /sdcard/u.xml "$ART/$1.xml" >/dev/null 2>&1; }
tt() { python3 tools_review/tap.py "$1" || true; sleep "${2:-4}"; }
adb install -r app-release.apk
adb shell am start -n it.plus.asfar.asfar/.MainActivity
sleep 16
cap 01_launch 2
# skip any first-run tour if present
tt "تخطي" 3; tt "ابدأ" 3; tt "إغلاق" 2
cap 02_home 2
# scroll home down to capture lower tiles
adb shell input swipe 540 1500 540 500; cap 03_home_scrolled 2
adb shell input swipe 540 500 540 1500; sleep 1
# home tiles
for L in "مقارنة الترجمات" "القراءة" "المكتبة" "العبد العبراني" "المواضع المتوازية" "المفاهيم" "الملاحظات" "المحفوظات"; do
  python3 tools_review/tap.py "$L" && sleep 5 && cap "tile_$L" 1
  adb shell input keyevent 4; sleep 2; adb shell input keyevent 4; sleep 2
done
# read hub deep dive
python3 tools_review/tap.py "القراءة" && sleep 5
cap 10_read_hub 2
tt "الكتاب المقدس" 5; cap 11_bible 2; adb shell input keyevent 4; sleep 2
tt "القرآن الكريم" 5; cap 12_quran 2; adb shell input keyevent 4; sleep 2
adb shell input keyevent 4; sleep 2
# drawer: swipe from right edge (RTL)
adb shell input swipe 1079 700 300 700 300; sleep 2; cap 20_drawer 1
for L in "التنزيلات" "قاعدة البيانات" "دليل الاستخدام" "التراخيص والمصادر"; do
  python3 tools_review/tap.py "$L" && sleep 4 && cap "drawer_$L" 1
  adb shell input keyevent 4; sleep 2
  adb shell input swipe 1079 700 300 700 300; sleep 2
done
cap 99_end 1
ls -la "$ART"
