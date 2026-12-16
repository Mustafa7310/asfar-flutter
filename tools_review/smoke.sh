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
(adb logcat -v time '*:W' > "$ART/logcat.txt" 2>&1 &)
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null
home
# شاشة الترحيب تحجب كل الشاشات بعدها: تجاوزها بلا حساب قبل أي لقطة.
tap "متابعة بدون حساب" 6 || true
cap 00_welcome 2
cap 01_home 3
chk home_tile_compare "مقارنة الترجمات"
chk home_no_farouq_wording_tile "الاختلافات بين الترجمات"
# نزّل ترجمة واحدة أولًا: بلا نصّ منزّل لا تُثبت بطاقات المقارنة شيئًا.
home; tap "أسفار" 4; tap "التنزيلات" 6; tap "الترجمات" 5
tap "العربية" 3 || true
if tap "تنزيل الترجمة كاملة" 5; then
  for i in $(seq 1 24); do has "حذف" && break; sleep 10; done
fi
cap 05_download_done 2; labels download
# صوت القرآن سورة سورة: القائمة ثم تنزيل أول سورة
tap "الصوت" 5; cap 06_audio_quran 2; labels audio_quran
if tap "تنزيل السورة" 5; then for i in $(seq 1 12); do has "منزَّلة" && break; sleep 5; done; fi
cap 06b_audio_quran_dl 2; labels audio_quran_dl
home
# compare: open (retry), wait for real content, toolbar + highlight popup + differences
# البطاقة تُفتح بالنقر على مركزها من شجرة uiautomator، لا على نصّها فقط.
# المسار الأول: بطاقة الرئيسية. وإن لم تُفتح، فالشريط السفلي «مقارنة» (موجود في كل صفحة).
# تدفئة الفهرس من شاشة القراءة (نفس مصدر المقارنة) قبل فتحها.
home; tap "القراءة" 4; tap "الكتاب المقدس" 7 || true; sleep 2
open_page "مقارنة الترجمات" "مختارة" || { labels compare_tile; home; tap "مقارنة" 6 || true; sleep 4; }
has "مختارة" || { labels compare_after; tap "مقارنة" 6 || true; sleep 4; }
# مسار ثالث: الشريط السفلي يظهر في أي صفحة غير الرئيسية، وفيه زر «مقارنة».
has "مختارة" || { tap "المكتبة" 5; tap "مقارنة" 5; cap 10b_compare_bar 2; labels compare_bar; }
waitfor "التمييز" || waitfor "الاختلافات"; cap 10_compare 2
# بطاقات المقارنة تحتاج وقتًا لتحميل نص الترجمة المنزّلة قبل أن تُصوَّر
waitfor "الأخبار السارة" || sleep 15
cap 10c_compare_loaded 3
labels compare
chk compare_btn_differences "الاختلافات"; chk compare_btn_diacritics "التشكيل"; chk compare_btn_sort "الترتيب"; chk compare_btn_lex "الفحص اللغوي"; chk compare_btn_highlight "التمييز"; chk compare_btn_focus "وضع التركيز"
tap "التمييز" 3; cap 11_compare_colors 2; labels cmpopup
tap "الاختلافات" 3; cap 12_compare_diff 2
# reading hub + positions + highlight buttons on first open
home; tap "القراءة" 4; cap 20_read_hub 2
for S in "القرآن الكريم:quran" "السنة النبوية:sunna" "تفاسير القرآن الكريم:tafsir_quran" "الكتاب المقدس:bible" "التقليد الكنسي:church" "تفاسير الكتاب المقدس:tafsir_bible" "التقليد اليهودي:jewish"; do
  L=${S%%:*}; K=${S##*:}
  home; tap "القراءة" 4; tap "$L" 6; cap "30_${K}_open" 2
  if [ "$K" = quran ]; then
    # شريط لون التمييز في القرآن: نحدد آية ثم نلوّنها ثم نغلق اللوحة ونصوّر النص.
    tap "﴿١﴾" 3 && tap "تمييز بالأصفر" 3 && { tap "إغلاق" 2 || true; } && cap 33_quran_highlight 3
  fi
  case "$K" in sunna|church|tafsir_quran|tafsir_bible|jewish) tap "تمييز" 3 right && cap "33_${K}_highlight" 2;; esac
  case "$K" in tafsir_quran|tafsir_bible) if has "حجم نص القراءة"; then echo "FAIL hl_label_hidden_${K} (label still visible in highlight mode)" >> "$R"; else echo "PASS hl_label_hidden_${K}" >> "$R"; fi;; esac
  swipeup; swipeup; swipeup; sleep 2; cap "31_${K}_scrolled" 2
  adb shell am force-stop $PKG; sleep 1; adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 9
  tap "القراءة" 4; tap "$L" 7; cap "32_${K}_restored" 3
done
# library
home; tap "المكتبة" 5; cap 40_library 2
tap "+" 2; cap 41_library_plus_menu 2
back1
# بطاقات الكتب داخل مكتبة: نفس بطاقة كتاب الجهاز
tap "كتب متنوعة" 6; cap 42_library_books 3; labels libbooks
# كتاب epub يُفتح داخل التطبيق: عيّنة تُقدَّم من خدمة محلية على المضيف
mkdir -p /tmp/books
python3 - <<'PY'
import zipfile
with zipfile.ZipFile('/tmp/books/sample.epub','w') as z:
    z.writestr('mimetype','application/epub+zip')
    z.writestr('META-INF/container.xml','<?xml version="1.0"?><container><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>')
    z.writestr('OEBPS/content.opf','<?xml version="1.0"?><package><manifest><item id="c1" href="ch1.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="c1"/></spine></package>')
    z.writestr('OEBPS/ch1.xhtml','<html><body><h1>الفصل الأول</h1><p>نص تجريبي من ملف epub يُعرض داخل التطبيق بلا تطبيق خارجي.</p><p>الفقرة الثانية تبقى منفصلة.</p></body></html>')
PY
python3 -m http.server 8765 --directory /tmp/books >/dev/null 2>&1 &
SRV=$!
sleep 2
home; tap "المكتبة" 5; tap "على الجهاز" 4
if tap "رابط كتاب" 3; then
  adb shell input text "http://10.0.2.2:8765/sample.epub"
  tap "إضافة من رابط" 8
  cap 43_book_epub_added 2; labels lib_epub
  tap "فتح" 6 && cap 44_book_epub_open 3 && labels epub_open
  back1
fi
kill $SRV 2>/dev/null || true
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
# drawer: logo tap, then items; scroll inside the drawer for the guide
home; tap "أسفار" 4; cap 80_drawer 2; labels drawer
tap "التنزيلات" 5 && cap "81_drawer_downloads" 3
home; tap "أسفار" 4; tap "قاعدة البيانات" 5 && cap "81_drawer_db" 3
home; tap "أسفار" 4; swipeup $((W*2/3)); swipeup $((W*2/3)); sleep 1; cap 80_drawer_bottom 2; labels drawer2
tap "دليل الاستخدام" 5 && cap 82_guide 3 && labels guide
# quran verse chip -> verse actions -> note field -> @ menu
home; tap "القراءة" 4; tap "القرآن الكريم" 7
tap "﴿١﴾" 3; cap 90_quran_verse 2; labels verse
tapedit; sleep 2; adb shell input keyevent 77; sleep 2; cap 92_quran_at_menu 2; labels at
# notes: tabs
open_page "المكتبة" "اقتباساتي"; tap "ملاحظات" 5; tap "النوتة" 3; cap 96_notes_notebook 2; labels notebook
tap "+" 3; cap 97_notes_plus_menu 2; labels plusmenu
# home bottom last (scroll)
home
swipeup; swipeup; cap 02_home_bottom 2
adb shell input swipe $CX $((H*3/10)) $CX $((H*7/10)) 400
echo DONE >> "$R"; cat "$R"
