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
home; tap "المكتبة" 5; tap "ملاحظات" 6; cap 60_notes 3
# ai
home; tap "المكتبة" 5; tap "المساعد" 6; cap 70_ai 3
# helpers for the deep checks
labels() { adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb shell cat /sdcard/u.xml 2>/dev/null | grep -o 'content-desc="[^"]\+"\|text="[^"]\+"' | head -60 | sed "s/^/LBL[$1] /" >> "$R"; }
open_page() { home; for i in 1 2 3; do tap "$1" 8; has "$2" && return 0; done; return 1; }
# drawer: tap the logo (content-desc)
for L in "-" "التنزيلات" "قاعدة البيانات" "دليل الاستخدام"; do
  home; tap "أسفار" 4
  if [ "$L" = "-" ]; then cap 80_drawer 2; labels drawer; else tap "$L" 6 && cap "81_drawer_$L" 3; fi
done
# quran verse chip -> verse actions / note window / @ menu
home; tap "القراءة" 4; tap "القرآن الكريم" 7
tap "﴿١﴾" 3; cap 90_quran_verse 2; labels verse
tap "ملاحظة" 3 && { cap 91_quran_note_window 3; labels note; tap "اكتب ملاحظتك" 2; adb shell input text '@'; sleep 2; cap 92_quran_at_menu 3; labels at; }
# highlight colour dots: sunna (scroll once), church, tafsir
home; tap "القراءة" 4; tap "السنة النبوية" 7; swipeup; tap "تمييز" 3; cap 93_sunna_highlight 2
home; tap "القراءة" 4; tap "التقليد الكنسي" 7; tap "تمييز" 3; cap 93_church_highlight 2
home; tap "القراءة" 4; tap "تفاسير القرآن الكريم" 7; tap "تمييز" 3; cap 93_tafsir_highlight 2
home; tap "القراءة" 4; tap "التقليد اليهودي" 7; tap "تمييز" 3; cap 94_jewish_highlight 2
# compare: wait for content, then the colour popup
open_page "مقارنة الترجمات" "الاختلافات"; sleep 30; cap 95a_compare_loaded 2; tap "التمييز" 3; cap 95_compare_highlight_popup 3; labels compare
# notes: tabs
open_page "المكتبة" "اقتباساتي"; tap "ملاحظات" 5; tap "النوتة" 3; cap 96_notes_notebook 2; labels notebook
tap "+" 3; cap 97_notes_plus_menu 2; labels plusmenu
# home bottom last (scroll)
home
swipeup; swipeup; cap 02_home_bottom 2
adb shell input swipe $CX $((H*3/10)) $CX $((H*7/10)) 400
echo DONE >> "$R"; cat "$R"
