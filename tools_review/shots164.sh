#!/usr/bin/env bash
# لقطات preview164 — ثلاثة أجزاء مستقلة، كل جزء يحفظ لقطاته ويقف عند حدّه.
# الاستخدام: bash tools_review/shots164.sh chunk1|chunk2|chunk3|all
#
# قواعد هذا السكربت:
#  - كل نقرة تتبعها انتظار لنص يخص الشاشة المطلوبة (proof) قبل التصوير، ومحاولة
#    ثانية واحدة فقط عند الفشل، وسطر سجل يسمّي العنصر الناقص والنصوص الظاهرة بدلًا منه.
#  - أسماء الأزرار في الشريط السفلي قصيرة: «قراءة» و«مقارنة» و«المكتبة» — لا «القراءة»
#    ولا «مقارنة الترجمات»؛ المطابقة جزئية، فالاسم الطويل لا يطابق النص القصير.
#  - الانتظار بالظهور لا بالثواني، وcap بلا تأخير افتراضي، والتثبيت مرة واحدة.
set -u
PART="${1:-all}"
ART="${GITHUB_WORKSPACE:-$PWD}/shots"; mkdir -p "$ART"
PKG=it.plus.asfar.asfar
SIZE=$(adb shell wm size 2>/dev/null | grep -oE '[0-9]+x[0-9]+' | tail -1)
W=${SIZE%x*}; H=${SIZE#*x}; W=${W:-1080}; H=${H:-2340}; CX=$((W/2))

cap() { # cap NAME [تأخير ثانية]
  [ "${2:-0}" != "0" ] && sleep "$2"
  adb exec-out screencap -p > "$ART/$1.png" 2>/dev/null || true
  if [ ! -s "$ART/$1.png" ]; then
    sleep 1
    adb shell screencap -p /sdcard/_c.png >/dev/null 2>&1 && adb pull /sdcard/_c.png "$ART/$1.png" >/dev/null 2>&1 || true
  fi
  if [ -s "$ART/$1.png" ]; then echo "SHOT $1"; else echo "CAP_FAILED $1"; fi
}
has() { python3 tools_review/xy.py "$1" >/dev/null 2>&1; }
waitfor() { local i n="${2:-8}"; for i in $(seq 1 "$n"); do has "$1" && return 0; sleep 1; done; return 1; }
tapq() { if python3 tools_review/tap.py "$1" >/dev/null 2>&1; then sleep "${2:-2}"; return 0; fi; echo "TAP_MISSING $1"; return 1; }
visible() { # سطر تشخيص: النصوص الظاهرة الآن (يساعد على معرفة أين وقعنا)
  adb shell uiautomator dump /sdcard/d.xml >/dev/null 2>&1 || true
  adb shell cat /sdcard/d.xml 2>/dev/null | grep -oE 'text="[^"]+"' | head -14 | tr '\n' ' ' | sed 's/^/VISIBLE: /' || true
  echo
}
open_screen() { # open_screen "عنصر" "نص الإثبات" [محاولات]
  local i
  for i in $(seq 1 "${3:-2}"); do
    tapq "$1" 2 || true
    waitfor "$2" 6 && { echo "OPENED $1"; return 0; }
    echo "PROOF_MISSING $2 after tap $1 (try $i)"
  done
  visible
  echo "NOT_OPENED $1"
  return 1
}
fresh() { adb shell am force-stop $PKG >/dev/null 2>&1; adb shell am start -n $PKG/.MainActivity >/dev/null 2>&1; sleep "${1:-5}"; }

install_once() {
  if [ -z "$(adb shell pm path $PKG 2>/dev/null)" ]; then
    adb install -r app-release.apk || { echo "INSTALL_FAILED"; exit 0; }
  fi
  adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null || true
  fresh 6
  tapq "متابعة بدون حساب" 3 || true
}

chunk1() {
  install_once
  # ١) إثبات إصلاح شريط أدوات القراءة — أول شيء، كتلة صغيرة ومكتفية بذاتها
  waitfor "الرئيسية" 15 || { echo "APP_NOT_READY (لا شريط سفلي)"; visible; }
  if open_screen "قراءة" "الكتاب المقدس" 2; then
    # قد يفتح القارئ على آخر مصدر، أو على قائمة المصادر: في الحالتين «الكتاب المقدس» ظاهر.
    if ! has "إصحاح"; then tapq "الكتاب المقدس" 3 || true; fi
    if waitfor "إصحاح" 10; then
      cap 83_bible 2
      adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1 && adb pull /sdcard/u.xml "$ART/bible_ui.xml" >/dev/null 2>&1 || true
      if has "حجم نص القراءة"; then echo "TOOLBAR_LABEL_VISIBLE"; else echo "TOOLBAR_LABEL_MISSING"; fi
      cap 83b_bible_toolbar 0
    else
      echo "PROOF_MISSING إصحاح (صفحة الكتاب المقدس)"; visible; cap 83_bible_attempt 0
    fi
  fi
  # ٢) الشريط العلوي وجرس الإشعارات وشاشة الإشعارات
  fresh 4
  cap 00b_topbar 1
  # الجرس: من تفريغ الواجهة لا من إحداثي مخمّن. إن لم يجد الوصف، يطبع ما رآه ويمضي.
  if python3 tools_review/topbar.py tap إشعار > "$ART/topbar.txt" 2>&1; then
    if waitfor "الإشعارات" 8 || waitfor "تحديث" 4 || waitfor "جديد" 4; then
      cap 00c_notifications 1
      adb shell input keyevent 4; sleep 1
    else
      echo "PROOF_MISSING الإشعارات (شاشة)"; visible; cap 00c_notifications_attempt 0
    fi
  else
    echo "BELL_NOT_IN_DUMP — عناصر الشريط العلوي في topbar.txt"
    cat "$ART/topbar.txt" || true
  fi
  # ٣) كتبي: بطاقات المكتبات
  fresh 4
  tapq "المكتبة" 2 || true
  waitfor "اقتباساتي" 8 || { echo "PROOF_MISSING اقتباساتي (كتبي)"; visible; }
  cap 90_kotobi_libraries 1
  adb shell input tap $CX $((H*500/1000)); sleep 3
  cap 91_library_entry 1
}

chunk2() {
  install_once
  # مقارنة الترجمات: الكارت، ثم شريط التمييز، ثم الاختلافات
  fresh 5
  if open_screen "مقارنة" "الترجمات" 2; then
    # على المحاكي لا ترجمات منزّلة، فالدوّار حالة متوقعة لا انهيار: نصوّره ونقولها في السجل.
    cap 80_compare_card 2
    if has "٠ منزّلة" || has "0 منزّلة"; then echo "TRANSLATIONS_NOT_INSTALLED (الدوّار متوقع)"; fi
    tapq "التمييز" 2 || true; cap 81_highlight_bar 1
    tapq "الاختلافات" 2 || true; cap 82_differences 2
    has "الاختلافات" && echo "COMPARE_TOOLBAR_OK" || echo "COMPARE_TOOLBAR_MISSING"
  fi
  adb shell logcat -d 2>/dev/null | tail -80 > "$ART/logcat_compare.txt" || true
  # الضغط المطول على آية في الكتاب المقدس
  fresh 5
  if open_screen "قراءة" "اختيار المصدر" 2 && open_screen "الكتاب المقدس" "إصحاح" 2; then
    sleep 2
    adb shell input swipe $CX $((H*880/1000)) $CX $((H*880/1000)) 800 || true
    sleep 3; cap 84_longpress_menu 1
  fi
  adb shell logcat -d 2>/dev/null | tail -80 > "$ART/logcat_bible.txt" || true
}

chunk3() {
  install_once
  # اقتباساتي: المجلدات، الشجرة الفرعية، التحميل، والفتح بعد التنزيل
  fresh 5
  tapq "المكتبة" 2 || true
  waitfor "اقتباساتي" 8 || { echo "PROOF_MISSING اقتباساتي (كتبي)"; visible; }
  tapq "اقتباساتي" 3 || true
  waitfor "تحميل" 6 || echo "PROOF_MISSING تحميل (اقتباساتي)"
  cap 96_quotes_folders 1
  tapq "قانون العهد القديم" 3 || true
  cap 97_quotes_folder_tree 2
  tapq "تحميل المجلد" 2 || true
  cap 98_quotes_downloading 2
  sleep 12; cap 99_quotes_after_download 1
  adb shell input keyevent 4; sleep 1
  tapq "قانون العهد الجديد" 3 || true
  cap 97b_quotes_deep_tree 2
  adb shell input tap $((W*260/1000)) $((H*560/1000)); sleep 3
  cap 97c_quotes_deep_sub 1
  adb shell input keyevent 4; sleep 1
  tapq "ديفيد أ ده سيلفا" 3 || true
  cap 97d_quotes_flat 2
  # كتبي بعد التحميل: أغلفة EPUB على البطاقات
  adb shell input keyevent 4; sleep 1
  adb shell input keyevent 4; sleep 1
  tapq "المكتبة" 3 || true
  cap 95_book_cards_covers 2
}

case "$PART" in
  chunk1) chunk1 ;;
  chunk2) chunk2 ;;
  chunk3) chunk3 ;;
  all) chunk1; chunk2; chunk3 ;;
  *) echo "usage: $0 chunk1|chunk2|chunk3|all"; exit 2 ;;
esac
adb shell logcat -d 2>/dev/null | tail -100 > "$ART/logcat_${PART}.txt" || true
ls -la "$ART" || true
exit 0
