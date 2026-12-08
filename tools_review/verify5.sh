set -x
ART=$GITHUB_WORKSPACE/shots; mkdir -p "$ART"
PKG=it.plus.asfar.asfar
SIZE=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1); W=${SIZE%x*}; H=${SIZE#*x}; CX=$((W/2))
R="$ART/report.txt"; : > "$R"
cap() { sleep "${2:-2}"; timeout 40 adb exec-out screencap -p > "$ART/$1.png" || { sleep 5; timeout 40 adb exec-out screencap -p > "$ART/$1.png"; }; adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb pull /sdcard/u.xml "$ART/$1.xml" >/dev/null 2>&1; }
tap() { if python3 tools_review/tap.py "$1" "$3"; then echo "TAP_OK $1" >> "$R"; sleep "${2:-3}"; return 0; else echo "TAP_MISSING $1" >> "$R"; return 1; fi; }
has() { adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb shell cat /sdcard/u.xml 2>/dev/null | grep -q "$1"; }
chk() { if has "$2"; then echo "PASS $1 (found: $2)" >> "$R"; else echo "FAIL $1 (missing: $2)" >> "$R"; fi; }
back1() { adb shell input keyevent 4; sleep 2; }
home() { adb shell am force-stop $PKG; adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 9; }
swipeup() { adb shell input swipe "${3:-$CX}" $((H*7/10)) "${3:-$CX}" $((H*3/10)) 400; sleep 1; }
labels() { adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb shell cat /sdcard/u.xml 2>/dev/null | grep -o 'content-desc="[^"]\+"\|text="[^"]\+"' | head -60 | sed "s/^/LBL[$1] /" >> "$R"; }
open_page() { home; for i in 1 2 3; do tap "$1" 8; has "$2" && return 0; done; return 1; }
waitfor() { for i in $(seq 1 18); do has "$1" && { echo "WAIT_OK $1" >> "$R"; return 0; }; sleep 5; done; echo "WAIT_TIMEOUT $1" >> "$R"; return 1; }
tapedit() { adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb pull /sdcard/u.xml /tmp/u.xml >/dev/null 2>&1; python3 - <<'PY'
import re, subprocess
x = open('/tmp/u.xml').read()
for m in re.finditer(r'<node[^>]*class="android\.widget\.EditText"[^>]*>', x):
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', m.group(0))
    if b:
        x1,y1,x2,y2 = map(int, b.groups())
        subprocess.run(['adb','shell','input','tap',str((x1+x2)//2),str((y1+y2)//2)])
        break
PY
}
cat > tools_review/tapx.py <<'PY'
import subprocess, sys, re, html
target = sys.argv[1]; mode = sys.argv[2] if len(sys.argv) > 2 else 'exact'
subprocess.run(['adb','shell','uiautomator','dump','/sdcard/u.xml'], capture_output=True)
xml = subprocess.run(['adb','shell','cat','/sdcard/u.xml'], capture_output=True, text=True).stdout
cands = []
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    d = re.search(r'content-desc="([^"]*)"', tag); t = re.search(r'text="([^"]*)"', tag)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if not b: continue
    vals = [html.unescape(v.group(1)) for v in (d, t) if v and v.group(1)]
    for v in vals:
        first = v.split('\n')[0].strip()
        ok = (first == target or v.strip() == target) if mode == 'exact' else (target in v)
        if ok:
            x1,y1,x2,y2 = map(int, b.groups()); cands.append(((x1+x2)//2, (y1+y2)//2, v[:40])); break
if not cands: print('NOTFOUND', target); sys.exit(1)
x, y, v = cands[-1] if mode == 'last' else cands[0]
print('TAPX', x, y, v); subprocess.run(['adb','shell','input','tap',str(x),str(y)])
PY
tx() { if python3 tools_review/tapx.py "$1" "${3:-exact}"; then echo "TX_OK $1" >> "$R"; sleep "${2:-3}"; return 0; else echo "TX_MISSING $1" >> "$R"; return 1; fi; }
adb install -r app-release.apk
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null
(adb logcat -v time '*:W' > "$ART/logcat.txt" 2>&1 &)
home
# --- 17 map / 16 timeline
tx "المفاهيم" 6 contains; tx "الخريطة" 10; cap 17_map 4; labels map
adb shell input tap $((W/2)) $((H/2)); sleep 1; adb shell input tap $((W/2)) $((H/2)); sleep 3; cap 17_map_dbltap 2
adb shell input swipe $((W/2)) $((H/2)) $((W/2-300)) $((H/2)) 300; sleep 2; cap 17_map_pan 2
tx "الخط الزمني" 6; cap 16_timeline 3; labels timeline
# --- 33/34/35 compare
home; tx "مقارنة" 6; waitfor "اختر"; cap 33_compare_open 3; labels compare
tx "التمييز" 3 contains; cap 19_cmp_hl 2; labels cmphl; back1
tx "الترتيب" 3 contains; cap 19_cmp_sort 2; labels cmpsort; back1
tx "الاختلافات" 4 contains; cap 34_cmp_diff 3; labels cmpdiff
chk n_a_hidden_check "غير متاح"
# --- reader Bible: 19 dropdown menu, 33 multi verse, 30 highlight
home; tx "قراءة" 5; tx "اختيار المصدر" 3 contains; cap 18_source_picker 2; labels srcpick; back1
home; tx "قراءة" 5; tx "الكتاب المقدس" 3 contains; sleep 4
tx "إصحاح ٤" 3 contains; cap 19_chapter_menu 2; labels chmenu; back1
tx "﴿١﴾" 2 contains; tx "﴿٢﴾" 2 contains; tx "﴿٣﴾" 4 contains; cap 33_bible_multi 3; labels multi
home; tx "قراءة" 5; tx "الكتاب المقدس" 3 contains; sleep 4
tx "﴿١﴾" 3 contains; cap 29_bible_verse_sheet 2; labels bsheet
tx "تمييز بالأصفر" 2; tx "إغلاق" 2; cap 30_bible_hl1 2
tx "﴿٢﴾" 3 contains; tx "تمييز بالأصفر" 2; tx "إغلاق" 2
tx "﴿٣﴾" 3 contains; tx "تمييز بالأصفر" 2; tx "إغلاق" 3; cap 32_bible_hl_merged 2
# --- Quran highlight merge + focus + exit
home; tx "قراءة" 5; tx "القرآن الكريم" 8
tx "﴿١﴾" 3; tx "تمييز بالأصفر" 2; tx "إغلاق" 2
tx "﴿٢﴾" 3; tx "تمييز بالأصفر" 2; tx "إغلاق" 2
tx "﴿٣﴾" 3; tx "تمييز بالأصفر" 2; tx "إغلاق" 3; cap 30_quran_hl_merged 2
# focus icon is the leftmost control in the toolbar row: use first button after 'فحص لغوي' row
python3 tools_review/tapx.py "فحص لغوي" >/dev/null 2>&1; sleep 1
adb shell input keyevent 4; sleep 2
adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1
adb shell input tap $((W*122/1000)) $((H*314/1000)); sleep 4; cap 36_quran_focus_mode 2; labels qfocus
adb shell input tap $((W/2)) $((H/2)); sleep 2; cap 37_focus_exit_visible 2
# --- notes (29), AI (25,27,28)
home; tx "ملاحظات" 6; cap 29_notes 3; labels notes
tx "النوتة" 4 contains; cap 29_notebook 2; labels notebook
home; tx "المساعد" 6; cap 25_ai 3
tx "＋" 3 last; cap 27_ai_plus 2; labels aiplus
echo DONE >> "$R"; cat "$R"
