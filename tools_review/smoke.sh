set -x
ART=$GITHUB_WORKSPACE/shots; mkdir -p "$ART"
PKG=it.plus.asfar.asfar
SIZE=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1); W=${SIZE%x*}; H=${SIZE#*x}; CX=$((W/2))
R="$ART/report.txt"; : > "$R"
cap() { sleep "${2:-2}"; timeout 40 adb exec-out screencap -p > "$ART/$1.png" || { sleep 5; timeout 40 adb exec-out screencap -p > "$ART/$1.png"; }; adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb pull /sdcard/u.xml "$ART/$1.xml" >/dev/null 2>&1; }
tap() { if python3 tools_review/tap.py "$1"; then echo "TAP_OK $1" >> "$R"; sleep "${2:-3}"; return 0; else echo "TAP_MISSING $1" >> "$R"; return 1; fi; }
has() { adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb shell cat /sdcard/u.xml 2>/dev/null | grep -q "$1"; }
chk() { if has "$2"; then echo "PASS $1 (found: $2)" >> "$R"; else echo "FAIL $1 (missing: $2)" >> "$R"; fi; }
back1() { adb shell input keyevent 4; sleep 2; }
home() { adb shell am force-stop $PKG; adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 9; }
swipeup() { adb shell input swipe $CX $((H*7/10)) $CX $((H*3/10)) 400; sleep 1; }
adb install -r app-release.apk
(adb logcat -v time '*:W' > "$ART/logcat.txt" 2>&1 &)
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null
home
cap 01_home 3
chk home_tile_compare "مقارنة الترجمات"
chk home_no_farouq_wording_tile "الاختلافات بين الترجمات"
# compare
home; tap "مقارنة الترجمات" 6; sleep 8; cap 10_compare 4
chk compare_btn_differences "الاختلافات"; chk compare_btn_diacritics "التشكيل"; chk compare_btn_sort "الترتيب"; chk compare_btn_lex "الفحص اللغوي"; chk compare_btn_highlight "التمييز"; chk compare_btn_focus "وضع التركيز"
tap "التمييز" 2; cap 11_compare_colors 2
tap "الاختلافات" 3; cap 12_compare_diff 2
# reading hub + positions
home; tap "القراءة" 4; cap 20_read_hub 2
for S in "القرآن الكريم:quran" "السنة النبوية:sunna" "تفاسير القرآن الكريم:tafsir_quran" "الكتاب المقدس:bible" "التقليد الكنسي:church" "تفاسير الكتاب المقدس:tafsir_bible" "التقليد اليهودي:jewish"; do
  L=${S%%:*}; K=${S##*:}
  home; tap "القراءة" 4; tap "$L" 6; cap "30_${K}_open" 2
  swipeup; swipeup; swipeup; sleep 2; cap "31_${K}_scrolled" 2
  adb shell am force-stop $PKG; sleep 1; adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 9
  tap "القراءة" 4; tap "$L" 7; cap "32_${K}_restored" 3
done
# library
home; tap "المكتبة" 5; cap 40_library 2
tap "+" 2; cap 41_library_plus_menu 2
back1
# concepts
home; tap "المفاهيم" 5; cap 50_concepts 2
tap "الخط الزمني" 5; cap 51_timeline 3
chk timeline_underdev "تحت التطوير"
tap "الخريطة" 6; cap 52_map 3
chk map_underdev "تحت التطوير"
# notes
home; swipeup; tap "الملاحظات" 6; cap 60_notes 3
# ai
home; tap "العبد العبراني" 6; cap 70_ai 3
# drawer (logo top right)
open_drawer() { home; tap "أسفار" 3 || adb shell input tap $((W-53)) 143; sleep 2; }
open_drawer; cap 80_drawer 2
for L in "التنزيلات" "قاعدة البيانات" "دليل الاستخدام"; do
  open_drawer; tap "$L" 5 && cap "81_drawer_$L" 3
done
# quran verse long-press -> note window / @ menu
home; tap "القراءة" 4; tap "القرآن الكريم" 7
adb shell input tap 364 830; sleep 2; cap 90_quran_tap 2; adb shell input swipe 364 830 364 830 1200; sleep 3; cap 90_quran_longpress 2
tap "ملاحظة" 3 && { cap 91_quran_note_window 2; adb shell input text '@'; sleep 2; cap 92_quran_at_menu 2; }
# sunna highlight colour dots
home; tap "القراءة" 4; tap "التقليد الكنسي" 7; tap "تمييز" 3; cap 93_church_highlight 2
home; tap "القراءة" 4; tap "تفاسير القرآن الكريم" 7; tap "تمييز" 3; cap 93_tafsir_highlight 2
# jewish highlight
home; tap "القراءة" 4; tap "التقليد اليهودي" 7; tap "تمييز" 3; cap 94_jewish_highlight 2
# compare highlight colour popup after load
home; tap "مقارنة الترجمات" 6; sleep 25; tap "التمييز" 3; cap 95_compare_highlight_popup 3
# home bottom last (scroll)
home
swipeup; swipeup; cap 02_home_bottom 2
adb shell input swipe $CX $((H*3/10)) $CX $((H*7/10)) 400
echo DONE >> "$R"; cat "$R"
