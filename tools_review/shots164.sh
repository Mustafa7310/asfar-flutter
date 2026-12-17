set -x
ART=$GITHUB_WORKSPACE/shots; mkdir -p "$ART"
PKG=it.plus.asfar.asfar
SIZE=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1); W=${SIZE%x*}; H=${SIZE#*x}; CX=$((W/2))
cap() { sleep "${2:-2}"; timeout 40 adb exec-out screencap -p > "$ART/$1.png" || { sleep 5; timeout 40 adb exec-out screencap -p > "$ART/$1.png"; }; }
tap() { if python3 tools_review/tap.py "$1" "$3"; then sleep "${2:-3}"; return 0; else echo "TAP_MISSING $1"; return 1; fi; }
home() { adb shell am force-stop $PKG; adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 9; }
taps() { python3 - "$1" <<'PY'
import re, subprocess, sys
pre = sys.argv[1]
subprocess.run(['adb','shell','uiautomator','dump','/sdcard/u.xml'], capture_output=True)
xml = subprocess.run(['adb','shell','cat','/sdcard/u.xml'], capture_output=True, text=True).stdout
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    t = re.search(r'text="([^"]*)"', tag); b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if not t or not b: continue
    s = t.group(1)
    if s.startswith(pre) and 'جديدة' not in s:
        x1,y1,x2,y2 = map(int, b.groups())
        subprocess.run(['adb','shell','input','tap',str((x1+x2)//2), str((y1+y2)//2)])
        print('TAP_CARD', s); break
PY
}
adb install -r app-release.apk
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null
home
tap "متابعة بدون حساب" 6 || true
cap 00_welcome 2
home; tap "المكتبة" 6; cap 40_library 3
sleep 6; cap 40b_library_loaded 2
adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb pull /sdcard/u.xml "$ART/u_library.xml" >/dev/null 2>&1
taps "مكتبة "; sleep 5; cap 43_entry 3
tap "نبذة المؤلف" 5; cap 44_author_sheet 3
adb shell input keyevent 4; sleep 2
tap "تحميل" 3; cap 45_download 6
adb shell input keyevent 4; sleep 2
adb shell input swipe $CX $((H*8/10)) $CX $((H*3/10)) 400; sleep 2; cap 46_scrolled 2
adb shell input swipe $CX $((H*8/10)) $CX $((H*3/10)) 400; sleep 2; cap 47_sections 2
home; tap "أسفار" 4; tap "التنزيلات" 6; cap 81_downloads 2
tap "الإضافات" 6; cap 83_addons 3
adb shell input swipe $CX $((H*7/10)) $CX $((H*4/10)) 400; sleep 2; cap 84_addons_scrolled 2
adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb pull /sdcard/u.xml "$ART/u_addons.xml" >/dev/null 2>&1
