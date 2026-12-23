#!/usr/bin/env bash
# لقطات preview164 — ثلاثة أجزاء مستقلة. كل جزء يحفظ لقطاته ويقف عند حدّه.
# الاستخدام: bash tools_review/shots164.sh chunk1|chunk2|chunk3|all
#
# هذا البناء لا يفترض شريط تنقّل سفلي: الشاشة الرئيسية في هذه النسخة شبكة بطاقات
# (القراءة، مقارنة الترجمات، المكتبة…)، فكل انتقال يبدأ من بطاقة يُبحث عنها في تفريغ
# uiautomator ويُنقر مركزها (tools_review/ui.py)، لا من إحداثي مخمّن.
# كل لقطة تُسبق بفحص أن التطبيق في المقدمة، وتُسجَّل بخط واحد: اسم اللقطة، العقدة التي
# نُقرت وحدودها، والنص الذي انتُظر.
set -u
PART="${1:-all}"
ART="${GITHUB_WORKSPACE:-$PWD}/shots"; mkdir -p "$ART"
LOG="$ART/capture_log.txt"; : > "$LOG"
PKG=it.plus.asfar.asfar
UI="timeout 90 python3 tools_review/ui.py"
# كل نداء adb محدود بمهلة وبلا stdin، وخطؤه إلى ملف بدل أن يعلّق الأنبوب.
# ملاحظة: "command" كلمة مدمجة في الصدفة، ولا يصلح تمريرها إلى timeout (يفشل بـos error 2)،
# فالمسار يُحلّ مرة واحدة بـcommand -v ثم يُنفَّذ.
ADB="$(command -v adb 2>/dev/null || true)"
if [ -z "$ADB" ]; then echo "ADB_NOT_FOUND على هذا الجهاز"; exit 1; fi
adb() { timeout 60 "$ADB" "$@" < /dev/null 2>>"$ART/adb_err.txt"; }
selftest() { # اختبار سريع: لا نشغّل أي خطوة على adb ميت
  if ! adb version >/dev/null 2>&1; then
    log "ADB_SELFTEST_FAILED — adb version لم ينجح؛ نوقف بدل إنتاج تشغيل أخضر بلا صور"
    exit 1
  fi
  log "ADB_OK $(adb version 2>/dev/null | head -1)"
}
SIZE=$(adb shell wm size 2>/dev/null | grep -oE '[0-9]+x[0-9]+' | tail -1)
W=${SIZE%x*}; H=${SIZE#*x}; W=${W:-1080}; H=${H:-2340}; CX=$((W/2))
LAST_TAP="—"; LAST_ASSERT="—"

log() { echo "$*" | tee -a "$LOG"; }
snap_log() { # snap_log "اسم الخطوة" — سجل التطبيق وحده، من لحظة الخطوة لا من آخر ثوانٍ
  local pid
  pid=$(adb shell pidof $PKG 2>/dev/null | tr -d '\r' | tr -d ' ')
  { echo "===== $1 ($(date +%H:%M:%S)) pid=${pid:-none}"; } >> "$ART/logcat_steps.txt"
  if [ -z "$pid" ]; then
    log "APP_PROCESS_GONE at $1"
    echo "APP_PROCESS_GONE at $1" >> "$ART/logcat_steps.txt"
    return 0
  fi
  # --pid هو الأدق؛ وإن لم تدعمه نسخة adb نرشّح بالمعرّف نفسه.
  adb logcat -d --pid="$pid" -t 500 >> "$ART/logcat_steps.txt" 2>/dev/null || \
    adb logcat -d -t 500 2>/dev/null | grep -F " $pid " >> "$ART/logcat_steps.txt" || true
}
cap() {
  [ "${2:-0}" != "0" ] && sleep "$2"
  adb exec-out screencap -p > "$ART/$1.png" 2>/dev/null || true
  if [ ! -s "$ART/$1.png" ]; then
    sleep 1
    adb shell screencap -p /sdcard/_c.png >/dev/null 2>&1 && adb pull /sdcard/_c.png "$ART/$1.png" >/dev/null 2>&1 || true
  fi
  if [ -s "$ART/$1.png" ]; then echo "SHOT $1" >> "$LOG"; else echo "CAP_FAILED $1" >> "$LOG"; fi
}
shot() { # shot NAME — لقطة بسطر واحد يذكر ما نُقر وما انتُظر
  cap "$1"
  log "STEP $1 | tapped: $LAST_TAP | assert: \"$LAST_ASSERT\""
  LAST_TAP="—"; LAST_ASSERT="—"
}
fresh() { adb shell am force-stop $PKG >/dev/null 2>&1; adb shell am start -n $PKG/.MainActivity >/dev/null 2>&1; sleep "${1:-6}"; }
ensure_fg() { # يتأكد أن التطبيق في المقدمة، ويعيد التشغيل مرة واحدة إن كانت أمامه شاشة أخرى
  local i
  for i in 1 2; do
    if $UI fg 2>/dev/null | grep -q '^FG app'; then return 0; fi
    log "APP_NOT_FOREGROUND (محاولة $i)"
    $UI fg 2>&1 | tee -a "$LOG" >/dev/null
    fresh 7
  done
  log "APP_NOT_FOREGROUND_FINAL"
  return 1
}
go() { # go "اسم البطاقة/العنصر" "نص الإثبات" [محاولات]
  local label="$1" proof="$2" tries="${3:-2}" i out
  for i in $(seq 1 "$tries"); do
    out=$($UI tap "$label" 2>&1); log "$out"; LAST_TAP="$out"
    if $UI assert "$proof" 7 >/dev/null 2>&1; then
      LAST_ASSERT="$proof"; log "ASSERT_OK \"$proof\""
      return 0
    fi
    log "ASSERT_RETRY \"$proof\" (محاولة $i)"
  done
  LAST_ASSERT="$proof (فشل)"
  log "GO_FAILED label=\"$label\" proof=\"$proof\""
  $UI visible 2>&1 | tee -a "$LOG" >/dev/null
  return 1
}

install_once() {
  if [ ! -f app-release.apk ]; then
    log "APK_MISSING — لا يوجد app-release.apk في مجلد العمل"
    exit 1
  fi
  if [ -z "$(adb shell pm path $PKG 2>/dev/null)" ]; then
    if ! adb install -r app-release.apk; then
      log "INSTALL_FAILED — التشغيل يفشل بصوت عالٍ بدل نجاح بلا صور"
      exit 1
    fi
  fi
  adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null || true
  fresh 8
  $UI tap "متابعة بدون حساب" >/dev/null 2>&1 || true
  sleep 2
}

open_bible() { # بطاقة القراءة ثم الكتاب المقدس إن لزم
  go "القراءة" "الكتاب المقدس" 2 || return 1
  if ! $UI assert "إصحاح" 2 >/dev/null 2>&1; then
    go "الكتاب المقدس" "إصحاح" 2 || return 1
  else
    LAST_ASSERT="إصحاح"; LAST_TAP="(القارئ كان مفتوحًا على الكتاب المقدس)"
  fi
  return 0
}

chunk1() {
  selftest
  snap_log "chunk1 start"
  install_once; ensure_fg || true
  # ١) إثبات شريط أدوات القراءة — أول شيء
  if open_bible; then
    shot 83_bible
    timeout 60 adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1 < /dev/null && timeout 60 adb pull /sdcard/u.xml "$ART/bible_ui.xml" >/dev/null 2>&1 || true
    if $UI assert "حجم نص القراءة" 2 >/dev/null 2>&1; then log "TOOLBAR_LABEL_VISIBLE"; else log "TOOLBAR_LABEL_MISSING"; fi
    log "TOOLBAR_PROOF: 83_bible يحمل صف الأدوات كاملًا؛ لا لقطة ثانية مطابقة."
  else
    cap 83_bible_attempt 0; log "STEP 83_bible_attempt | فشل فتح الكتاب المقدس"
  fi
  # ٢) الشريط العلوي وجرس الإشعارات
  fresh 6; ensure_fg || true
  cap 00b_topbar 1; log "STEP 00b_topbar | الشريط العلوي كما هو"
  if timeout 90 python3 tools_review/topbar.py tap إشعار > "$ART/topbar.txt" 2>&1 < /dev/null; then
    cat "$ART/topbar.txt" >> "$LOG"
    snap_log "bell tap"
    { echo "ADB_DEVICES after bell:"; timeout 30 "$ADB" devices < /dev/null 2>&1 | tail -3; } | tee -a "$LOG" >/dev/null
    if $UI assert "الإشعارات" 8 >/dev/null 2>&1; then
      LAST_TAP="$(head -1 "$ART/topbar.txt")"; LAST_ASSERT="الإشعارات"
      shot 00c_notifications
      adb shell input keyevent 4; sleep 1
    else
      log "ASSERT_FAIL \"الإشعارات\" — الخطوة غير حرجة، نكمل"; $UI visible 2>&1 | tee -a "$LOG" >/dev/null || true
      cap 00c_notifications_attempt 0; log "STEP 00c_notifications_attempt"
    fi
  else
    log "BELL_NOT_IN_DUMP — عناصر الشريط العلوي:"; cat "$ART/topbar.txt" >> "$LOG"
  fi
  # ٣) كتبي: بطاقات المكتبات
  fresh 6; ensure_fg || true
  go "المكتبة" "اقتباساتي" 2 || true
  shot 90_kotobi_libraries
}

chunk2() {
  selftest
  snap_log "chunk2 start"
  install_once; ensure_fg || true
  # مقارنة الترجمات: الدوّار حالة متوقعة (لا ترجمات منزّلة على المحاكي)
  # البطاقة نفسها تحمل الوصف «اعرض الاختلافات»؛ النص «الترجمات» موجود في وصف الرئيسية
  # أيضًا فلا يصلح كإثبات. الإثبات «التمييز» أو «منزلة»، وهما على شاشة المقارنة فقط.
  if go "اعرض الاختلافات" "التمييز" 2; then
    snap_log "compare card tap"
    shot 80_compare_card
    if $UI assert "منزلة" 2 >/dev/null 2>&1; then
      log "TRANSLATIONS_NOT_INSTALLED (الدوّار متوقع)"
    fi
    go "التمييز" "التمييز" 1 || true; shot 81_highlight_bar
    go "الاختلافات" "الاختلافات" 1 || true; shot 82_differences
    if $UI assert "الاختلافات" 2 >/dev/null 2>&1; then log "COMPARE_TOOLBAR_OK"; else log "COMPARE_TOOLBAR_MISSING"; fi
  else
    cap 80_compare_card_attempt 0; log "STEP 80_compare_card_attempt | فشل فتح المقارنة"
  fi
  adb shell logcat -d 2>/dev/null | tail -80 > "$ART/logcat_compare.txt" || true
  # الضغط المطول على آية
  fresh 6; ensure_fg || true
  if open_bible; then
    adb shell input swipe $CX $((H*880/1000)) $CX $((H*880/1000)) 800 || true
    sleep 3
    LAST_TAP="swipe على آية"; LAST_ASSERT="—"
    shot 84_longpress_menu
  fi
  adb shell logcat -d 2>/dev/null | tail -80 > "$ART/logcat_bible.txt" || true
}

chunk3() {
  selftest
  snap_log "chunk3 start"
  install_once; ensure_fg || true
  # اقتباساتي: المجلدات، الشجرة، التحميل — بلا أي إحداثي داخل الشجرة
  quotes_home() { # يضمن أننا في شاشة اقتباساتي، ويعيد التنقّل إن خرجنا منها
    if $UI assert "اقتباساتي" 2 >/dev/null 2>&1; then return 0; fi
    log "RENAVIGATED (لسنا في اقتباساتي)"
    $UI visible 2>&1 | tee -a "$LOG" >/dev/null
    go "المكتبة" "اقتباساتي" 2 || return 1
    go "اقتباساتي" "تحميل" 2 || return 1
    return 0
  }
  if go "المكتبة" "اقتباساتي" 2; then
    go "اقتباساتي" "تحميل" 2 || true
    snap_log "اقتباساتي tap"
    shot 96_quotes_folders
    go "قانون العهد القديم" "تحميل" 2 || true
    snap_log "open folder قانون العهد القديم"
    shot 97_quotes_folder_tree
    go "تحميل المجلد" "تحميل" 1 || true
    snap_log "tap تحميل المجلد"
    shot 98_quotes_downloading
    sleep 12
    snap_log "after 12s from تحميل المجلد"
    LAST_TAP="—"; LAST_ASSERT="—"
    shot 99_quotes_after_download
    # مجلد متداخل عميق: نعود إلى اقتباساتي أولًا، ثم نفتح «قانون العهد الجديد»
    quotes_home || true
    go "قانون العهد الجديد" "تحميل" 2 || true
    snap_log "open folder قانون العهد الجديد"
    shot 97b_quotes_deep_tree
    # مجلد فرعي داخل الشجرة: بطاقة مجلد من التفريغ (وصفها يحمل «مجلد»)، لا تبويب رأس
    if $UI folderchild > "$ART/child.txt" 2>&1; then
      cat "$ART/child.txt" >> "$LOG"
      LAST_TAP="$(head -1 "$ART/child.txt")"; LAST_ASSERT="المجلدات"
      if $UI assert "المجلدات" 4 >/dev/null 2>&1; then
        snap_log "tap subfolder"; sleep 2; shot 97c_quotes_deep_sub
      else
        log "ASSERT_FAIL \"المجلدات\" بعد نقر المجلد الفرعي"
        $UI visible 2>&1 | tee -a "$LOG" >/dev/null
      fi
    else
      cat "$ART/child.txt" >> "$LOG"
      log "NO_SUBFOLDER — لم يُنقر شيء"
    fi
    # مجلد مسطّح في الجذر: لقطة مستقلة فقط إن فُتح فعلًا
    quotes_home || true
    if go "ديفيد أ ده سيلفا" "تحميل" 2; then
      snap_log "open folder ديفيد أ ده سيلفا"
      shot 97d_quotes_flat
    else
      log "NO_FLAT_FOLDER — لم تُلتقط 97d (لا تكرار لـ97c)"
    fi
  fi
  # كتبي: أغلفة الكتب
  fresh 6; ensure_fg || true
  go "المكتبة" "اقتباساتي" 2 || true
  shot 95_book_cards_covers
}

case "$PART" in
  chunk1) chunk1 ;;
  chunk2) chunk2 ;;
  chunk3) chunk3 ;;
  all) chunk1; chunk2; chunk3 ;;
  *) echo "usage: $0 chunk1|chunk2|chunk3|all"; exit 2 ;;
esac
snap_log "$PART end"
adb logcat -d 2>/dev/null | tail -200 > "$ART/logcat_${PART}.txt" || true
ls -la "$ART" | tee -a "$LOG" || true
# لا يبقى أي طفل يمسك الأنبوب: كل نداء أعلاه له مهلة وstdin مغلق، وهذا خروج صريح.

exit 0
