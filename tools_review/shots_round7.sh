set -x
# لقطات الجولة السابعة: كتبي بعد إضافة كتب محاورة النصارى، اقتباساتي بالفولدرز الجديدة،
# وآخر التعديلات (بطاقة المقارنة في شات العبد، تمييز 0.17، نافذة الملاحظة الموحّدة، قائمة الضغط المطول).
ART=$GITHUB_WORKSPACE/shots; mkdir -p "$ART"
PKG=it.plus.asfar.asfar
SIZE=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1); W=${SIZE%x*}; H=${SIZE#*x}
cap() { sleep "${2:-2}"; timeout 40 adb exec-out screencap -p > "$ART/$1.png" || { sleep 4; timeout 40 adb exec-out screencap -p > "$ART/$1.png"; }; }
tap() { if python3 tools_review/tap.py "$1" "$3"; then sleep "${2:-3}"; return 0; else echo "TAP_MISSING $1"; return 1; fi; }
longpress() {
  local xy
  xy=$(python3 tools_review/xy.py "$1" 2>/dev/null) || { echo "LONG_MISSING $1"; return 1; }
  adb shell input swipe $xy $xy 900; sleep "${2:-2}"
}
back() { adb shell input keyevent 4; sleep "${1:-2}"; }

adb uninstall $PKG >/dev/null 2>&1 || true
adb install -r app-release.apk
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null
adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 10
tap "متابعة بدون حساب" 6 || true

# ١) تبويب كتبي: المكتبات ثم محاورة النصارى وكروت كتبها
tap "المكتبة" 8 || true
cap 90_kotobi_libraries 2
tap "محاورة النصارى" 7 || true
cap 91_mahawarat_library 2
tap "افتح" 5 || true
cap 92_mahawarat_books 2
# كرت كتاب: ضغط مطوّل يعرض قائمة التسمية/النقل/الحذف
longpress "محاورة" 3 || true
cap 93_book_longpress 2
back 2

# ٢) تبويب اقتباساتي بالفولدرز
tap "اقتباساتي" 6 || true
cap 94_quotes_folders 2
tap "افتح" 4 || true
cap 95_quote_folder_open 2
back 2

# ٣) نافذة الملاحظة الموحّدة من القراءة
tap "القراءة" 6 || true
tap "الكتاب المقدس" 8 || true
tap "١" 4 || true
cap 96_verse_actions 2
tap "إضافة" 4 || true
cap 97_note_window 2
back 2
back 2

# ٤) تمييز 0.17 في صفحة المقارنة (شريط الكلمة)
tap "مقارنة الترجمات" 8 || true
cap 98_compare 2
tap "التمييز" 3 || true
tap "أصفر" 3 || true
cap 99_compare_highlight 2

# ٥) بطاقة المقارنة في شات العبد (مرفق لقطة المقارنة)
tap "إرسال إلى العبد" 6 || true
cap 100_abd_compare_card 3
tap "المقارنة" 4 || true
cap 101_abd_compare_dialog 2

adb shell am force-stop $PKG || true
ls -la "$ART"
