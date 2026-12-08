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
adb install -r app-release.apk
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null
(adb logcat -v time '*:W' > "$ART/logcat.txt" 2>&1 &)
home
cap 01_home 3; labels home
echo "ADB $(adb get-state 2>&1) $(adb devices | tail -2 | tr '\n' ' ')" >> "$R"
home
# bottom bar order (20)
labels bottombar
# search bar (22-24)
tap "بحث شامل" 3; cap 22_search 2; labels search; back1
# timeline / map (15-17)
home; tap "المفاهيم" 5; cap 50_concepts 2; labels concepts
adb shell input tap $((W*865/1000)) $((H*300/1000)); sleep 6; tap "الخط الزمني" 6; cap 15_timeline 3; labels timeline; swipeup; cap 16_timeline_scroll 2; swipeup; swipeup; cap 16_timeline_scroll2 2
adb shell input tap $((W*671/1000)) $((H*436/1000)); sleep 8; cap 17_map 4; labels map
adb shell input swipe $CX $((H/2)) $((CX+200)) $((H/2)) 300; sleep 2; cap 17_map_pan 2
adb shell input keyevent 4
# drawer (21, 31)
home; tap "أسفار" 4; cap 21_drawer 2; labels drawer
swipeup $((W*2/3)); swipeup $((W*2/3)); cap 21_drawer_bottom 2; labels drawer2
tap "التراخيص" 5 && { cap 31_licenses 3; labels licenses; }
# compare (19,33,34,35)
home; adb shell input tap $((W*270/1440)) $((H*715/780)); sleep 20; cap 33_compare 3; labels compare
adb shell input tap $((W*540/1440)) $((H*715/780)); sleep 3
tap "التمييز" 3; cap 19_cmp_hl_popup 2; labels hlpopup; back1
tap "الترتيب" 3; cap 19_cmp_sort_popup 2; labels sortpopup; back1
tap "الاختلافات" 3; cap 34_cmp_diff 3; labels diff
# reader pages: highlight (30,32,36)
for S in "القرآن الكريم:quran" "الكتاب المقدس:bible" "السنة النبوية:sunna"; do
  L=${S%%:*}; K=${S##*:}
  home; tap "القراءة" 4; tap "$L" 8; cap "36_${K}_open" 2; labels "open_$K"
  tap "تمييز" 3 right; cap "30_${K}_hlmode" 2; labels "hl_$K"
  adb shell input swipe $((W/2)) $((H*6/10)) $((W/2+5)) $((H*6/10)) 800; sleep 2; cap "30_${K}_hl_drag" 2
  adb shell input swipe $((W/2)) $((H*7/10)) $((W/2+5)) $((H*7/10)) 800; sleep 2; cap "32_${K}_hl_merge" 2
  tap "ملء الشاشة" 3; cap "36_${K}_focus" 2; labels "focus_$K"
  tap "خروج" 3; cap "37_${K}_exit" 2
done
home; tap "القراءة" 4; tap "القرآن الكريم" 8; tap "﴿١﴾" 3; cap 26_quran_verse 2; labels verse
tapedit; sleep 2; adb shell input keyevent 77; sleep 2; cap 26_quran_at_menu 2; labels at
back1; back1
home; tap "القراءة" 4; tap "القرآن الكريم" 8; tap "اختيار المصدر" 3; cap 18_source_picker 2; labels srcpicker
# source picker (18), notes/at (26-29), AI (25,27,28)
home; tap "المكتبة" 5; cap 40_library 2; labels library
tap "ملاحظات" 6; cap 29_notes 3; labels notes
tap "+" 3; cap 29_notes_plus 2; labels notesplus; back1
tap "النوتة" 3; cap 29_notebook 2; labels notebook
home; tap "المكتبة" 5; tap "المساعد" 6; cap 25_ai 3; labels ai
tapedit; sleep 2; adb shell input keyevent 77; sleep 2; cap 26_at_menu 2; labels at
tap "عبد" 3; cap 28_abd 2; labels abd
echo DONE >> "$R"; cat "$R"
