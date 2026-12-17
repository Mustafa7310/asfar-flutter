set -x
ART=$GITHUB_WORKSPACE/shots; mkdir -p "$ART"
PKG=it.plus.asfar.asfar
SIZE=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1); W=${SIZE%x*}; H=${SIZE#*x}; CX=$((W/2))
R="$ART/report.txt"; : > "$R"
cap() { sleep "${2:-2}"; timeout 40 adb exec-out screencap -p > "$ART/$1.png" || { sleep 5; timeout 40 adb exec-out screencap -p > "$ART/$1.png"; }; adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb pull /sdcard/u.xml "$ART/$1.xml" >/dev/null 2>&1; }
tap() { if python3 tools_review/tap.py "$1" "$3"; then echo "TAP_OK $1" >> "$R"; sleep "${2:-3}"; return 0; else echo "TAP_MISSING $1" >> "$R"; return 1; fi; }
has() { adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb shell cat /sdcard/u.xml 2>/dev/null | grep -q "$1"; }
home() { adb shell am force-stop $PKG; adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 9; }
swipeup() { adb shell input swipe "${3:-$CX}" $((H*7/10)) "${3:-$CX}" $((H*3/10)) 400; sleep 1; }
waitfor() { for i in $(seq 1 18); do has "$1" && { echo "WAIT_OK $1" >> "$R"; return 0; }; sleep 5; done; echo "WAIT_TIMEOUT $1" >> "$R"; return 1; }
hexact() { adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb shell cat /sdcard/u.xml 2>/dev/null | grep -q "content-desc=\"$1\""; }
htab() { if python3 tools_review/htap.py "$1" $W $H "القراءات"; then echo "HTAP_OK $1" >> "$R"; sleep "${2:-5}"; return 0; else echo "HTAP_MISSING $1" >> "$R"; return 1; fi; }
after() { adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb pull /sdcard/u.xml /tmp/u.xml >/dev/null 2>&1; python3 - "$1" <<'PY'
import re,sys
x=open('/tmp/u.xml').read(); want=sys.argv[1]; seen=False
for m in re.finditer(r'<node[^>]*>',x):
    t=m.group(0); d=re.search(r'content-desc="([^"]*)"',t)
    v=(d.group(1) if d else '').replace('&#10;',' ').strip()
    if not v: continue
    if seen:
        print(v.split('  ')[0].strip()); break
    if want in v: seen=True
PY
}
adb install -r app-release.apk
(adb logcat -c; adb logcat -v time > "$ART/logcat.txt" 2>&1 &)
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null
home
tap "متابعة بدون حساب" 6 || true
cap 00_welcome 2
home; tap "أسفار" 4; tap "التنزيلات" 6; htab "الترجمات" 5 || true
cap 06_translations_tab 2
tap "العربية" 5 || true
tap "تنزيل الترجمة كاملة" 6 || true
for i in $(seq 1 50); do has "محفوظة على هذا الجهاز" && break; sleep 6; done
cap 07_translations_done 2
home; tap "المكتبة" 5; cap 40_library 2
for i in $(seq 1 30); do hexact "المؤلفون" && break; swipeup; done
cap 43_library_authors 2
AUTH=$(after "المؤلفون"); echo "AUTHOR=$AUTH" >> "$R"
if [ -n "$AUTH" ]; then tap "$AUTH" 8 && cap 44_author_page 3; fi
home; tap "مقارنة" 8 || true
for i in $(seq 1 20); do has "التمييز" && break; sleep 5; done
sleep 20; cap 10a_compare_wait 3
tap "الترجمات (" 6 || true; cap 10b_compare_picker 2
tap "الأخبار السارة" 6 || true; tap "تم" 4 || true
for i in $(seq 1 24); do has "عدد ١" && sleep 10 && break; sleep 5; done
sleep 20; cap 10_compare_text 3
tap "الاختلافات" 4 || true; cap 12_compare_diff_text 3
home; tap "أسفار" 4; tap "التنزيلات" 6; htab "الإضافات" 6 || true; cap 83_addons 3
echo DONE >> "$R"
