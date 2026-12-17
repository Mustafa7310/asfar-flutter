set -x
ART=$GITHUB_WORKSPACE/shots; mkdir -p "$ART"
PKG=it.plus.asfar.asfar
SIZE=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1); W=${SIZE%x*}; H=${SIZE#*x}; CX=$((W/2))
cap() { sleep "${2:-2}"; timeout 40 adb exec-out screencap -p > "$ART/$1.png" || { sleep 5; timeout 40 adb exec-out screencap -p > "$ART/$1.png"; }; }
tap() { if python3 tools_review/tap.py "$1" "$3"; then sleep "${2:-3}"; return 0; else echo "TAP_MISSING $1"; return 1; fi; }
home() { adb shell am force-stop $PKG; adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 9; }
has() { adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb shell cat /sdcard/u.xml 2>/dev/null | grep -q "$1"; }
waitfor() { for i in $(seq 1 15); do has "$1" && { echo "WAIT_OK $1"; return 0; }; sleep 2; done; echo "WAIT_TIMEOUT $1"; return 1; }
dumpx() { adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb pull /sdcard/u.xml "$ART/$1.xml" >/dev/null 2>&1; }
# بطاقة أول مكتبة مؤلف في القائمة (نصها يبدأ بـ«مكتبة » وليس زر «+ مكتبة جديدة»)
tapcard() { python3 - <<'PY'
import re, subprocess
subprocess.run(['adb','shell','uiautomator','dump','/sdcard/u.xml'], capture_output=True)
xml = subprocess.run(['adb','shell','cat','/sdcard/u.xml'], capture_output=True, text=True).stdout
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    t = re.search(r'text="([^"]*)"', tag); b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if not t or not b: continue
    s = t.group(1)
    if s.startswith('مكتبة ') and 'جديدة' not in s:
        x1,y1,x2,y2 = map(int, b.groups())
        subprocess.run(['adb','shell','input','tap',str((x1+x2)//2), str((y1+y2)//2)])
        print('TAP_CARD', s); raise SystemExit(0)
print('NO_CARD')
PY
}
adb install -r app-release.apk
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null
home
tap "متابعة بدون حساب" 6 || true
home; tap "المكتبة" 5
waitfor "ابحث عن مؤلف" || true
sleep 3; cap 40_library 2; dumpx u_library
# صفحة المكتبة: نضغط البطاقة ونتحقق من ظهور «فتح» في شبكة الكتب
for i in 1 2 3; do tapcard; sleep 4; has "فتح" && break; done
cap 43_entry 2; dumpx u_entry
# ورقة النبذة واللينكات من زر «!»
tap "نبذة المؤلف" 5; cap 44_author_sheet 2; dumpx u_sheet
adb shell input keyevent 4; sleep 2
adb shell input keyevent 4; sleep 2
adb shell input swipe $CX $((H*8/10)) $CX $((H*3/10)) 500; sleep 2; cap 46_sections 2
adb shell input swipe $CX $((H*8/10)) $CX $((H*3/10)) 500; sleep 2; cap 47_sections2 2
# الإضافات: الدرج ← التنزيلات ← تبويب الإضافات
home; tap "أسفار" 4; tap "التنزيلات" 7; waitfor "الإضافات" || true; cap 81_downloads 2
tap "الإضافات" 6; cap 83_addons 3; dumpx u_addons
adb shell input swipe $CX $((H*7/10)) $CX $((H*4/10)) 500; sleep 2; cap 84_addons_scrolled 2
