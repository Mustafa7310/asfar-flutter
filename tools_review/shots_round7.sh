set -x
# لقطات: كتاب EPUB واحد في القارئ (التحفة المقدسية) + كتبي + اقتباساتي.
ART=$GITHUB_WORKSPACE/shots; mkdir -p "$ART"
PKG=it.plus.asfar.asfar
SIZE=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1); W=${SIZE%x*}; H=${SIZE#*x}; CX=$((W/2))
cap() {
  sleep "${2:-2}"
  local i
  for i in 1 2 3; do
    adb wait-for-device >/dev/null 2>&1 || true
    if adb shell screencap -p /sdcard/_cap.png >/dev/null 2>&1 && adb pull /sdcard/_cap.png "$ART/$1.png" >/dev/null 2>&1 && [ -s "$ART/$1.png" ]; then
      return 0
    fi
    sleep 5
  done
  echo "CAP_FAILED $1"
  return 1
}
has() { python3 tools_review/xy.py "$1" >/dev/null 2>&1; }
# ينتظر سكون القائمة (إحداثيات ثابتة مرتين) ثم ينقر على العنصر
settle_tap() {
  local t="$1" tries="${2:-10}" xy1 xy2 x y i
  for i in $(seq 1 "$tries"); do
    if ! xy1=$(python3 tools_review/xy.py "$t" 2>/dev/null); then
      adb shell input swipe $((W/2)) $((H*800/1000)) $((W/2)) $((H*500/1000)) 300; sleep 2; continue
    fi
    sleep 1
    if xy2=$(python3 tools_review/xy.py "$t" 2>/dev/null); then
      if [ "$xy1" = "$xy2" ]; then
        x=${xy1% *}; y=${xy1#* }
        echo "SETTLED $t at $x,$y"
        adb shell input tap "$x" "$y"; sleep 4
        return 0
      fi
    fi
    sleep 1
  done
  echo "MISSING $t"; return 1
}
tap() { if python3 tools_review/tap.py "$1" "$3"; then sleep "${2:-3}"; return 0; else echo "TAP_MISSING $1"; return 1; fi; }
back() { adb shell input keyevent 4; sleep "${1:-2}"; }

adb uninstall $PKG >/dev/null 2>&1 || true
adb install -r app-release.apk
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null
adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 10
tap "متابعة بدون حساب" 6 || true
# الشريط العلوي: أيقونة القائمة وجرس الإشعارات، ثم شاشة الإشعارات
sleep 3; cap 00b_topbar 2 || true
adb shell input tap $((W*150/1000)) $((H*143/1000)); sleep 4
cap 00c_notifications 3 || true
back 2

# مقارنة الترجمات: كارت المقارنة وشريط التمييز والاختلافات (أولًا، والمحاكي بذاكرة نظيفة)
home7() { adb shell am force-stop $PKG; adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 10; }
open7() {
  local i
  for i in $(seq 1 "${3:-4}"); do
    settle_tap "$1" 8 || true
    sleep 8
    if has "$2"; then echo "OPENED $1"; return 0; fi
  done
  echo "NOT_OPENED $1"; return 1
}
home7
if open7 "مقارنة الترجمات" "الترجمات"; then
  sleep 6; cap 80_compare_card 3 || true
  settle_tap "التمييز" 8 || true; cap 81_highlight_bar 3 || true
  settle_tap "الاختلافات" 8 || true; sleep 3; cap 82_differences 3 || true
fi
adb shell logcat -d 2>/dev/null | tail -120 > "$ART/logcat_compare.txt" || true
back 2
# الضغط المطول على آية في الكتاب المقدس: القائمة ثم نافذة الملاحظة
home7
if open7 "القراءة" "المصدر"; then
  if open7 "الكتاب المقدس" "إصحاح"; then
    sleep 6; cap 83_bible 3 || true
    adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1 || true
    adb pull /sdcard/u.xml "$ART/bible_ui.xml" >/dev/null 2>&1 || true
    adb shell input swipe $CX $((H*880/1000)) $CX $((H*880/1000)) 900 || true
    sleep 4; cap 84_longpress_menu 3 || true
  fi
fi
adb shell logcat -d 2>/dev/null | tail -120 > "$ART/logcat_bible.txt" || true
back 2


tap "المكتبة" 8 || true
cap 90_kotobi_libraries 2

# مكتبة محاورة النصارى: نقر بعد سكون القائمة، والتحقق من فتحها بظهور كتاب
settle_tap "محاورة النصارى" 10 || true
if ! has "الوهية"; then
  echo "RETRY_OPEN"
  settle_tap "محاورة النصارى" 6 || true
fi
cap 91_mahawara_library 3

# كتاب التحفة المقدسية (EPUB) في القارئ
settle_tap "التحفة المقدسية" 12 || true
cap 92_epub_reader_top 3
adb shell input swipe $((W/2)) $((H*800/1000)) $((W/2)) $((H*300/1000)) 400; sleep 2
cap 93_epub_reader_scroll 2
adb shell input swipe $((W/2)) $((H*800/1000)) $((W/2)) $((H*300/1000)) 400; sleep 2
cap 94_epub_reader_scroll2 2
back 3
cap 95_book_card 3

# اقتباساتي
back 2
settle_tap "اقتباساتي" 8 || true
cap 96_quotes_folders 3
# داخل مجلد اقتباسات من الكتالوج: الشجرة الفرعية ثم تنزيل المجلد كاملًا
settle_tap "قانون العهد القديم" 10 || true
sleep 6; cap 97_quotes_folder_tree 3 || true
settle_tap "تحميل المجلد" 8 || true
sleep 6; cap 98_quotes_downloading 3 || true
sleep 40; cap 99_quotes_offline 3 || true
# مجلد متداخل عميق: «قانون العهد الجديد» ثم أول مجلد فرعي فيه
back 3
settle_tap "قانون العهد الجديد" 10 || true
sleep 5; cap 97b_quotes_deep_tree 3 || true
adb shell input tap $((W*260/1000)) $((H*560/1000)); sleep 5
cap 97c_quotes_deep_sub 3 || true
back 3
# مجلد مسطّح في الجذر
settle_tap "ديفيد أ ده سيلفا" 10 || true
sleep 5; cap 97d_quotes_flat 3 || true
back 3

adb shell am force-stop $PKG || true
ls -la "$ART"

adb shell logcat -d 2>/dev/null | tail -150 > "$ART/logcat_end.txt" || true
adb shell am force-stop $PKG || true
ls -la "$ART" || true
exit 0
