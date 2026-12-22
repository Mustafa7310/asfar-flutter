set -x
# لقطات: كتاب EPUB واحد في القارئ (التحفة المقدسية) + كتبي + اقتباساتي.
ART=$GITHUB_WORKSPACE/shots; mkdir -p "$ART"
PKG=it.plus.asfar.asfar
SIZE=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1); W=${SIZE%x*}; H=${SIZE#*x}
cap() { sleep "${2:-2}"; timeout 40 adb exec-out screencap -p > "$ART/$1.png" || { sleep 4; timeout 40 adb exec-out screencap -p > "$ART/$1.png"; }; }
# يبحث عن نص، ينتظر استقرار القائمة، يعيد قراءة الإحداثيات ثم ينقر
find_tap() {
  local t="$1" tries="${2:-8}" slp="${3:-4}" xy x y
  for i in $(seq 1 "$tries"); do
    if xy=$(python3 tools_review/xy.py "$t" 2>/dev/null); then
      sleep 2
      if xy=$(python3 tools_review/xy.py "$t" 2>/dev/null); then
        x=${xy% *}; y=${xy#* }
        echo "FOUND $t at $x,$y"
        adb shell input tap "$x" "$y"; sleep "$slp"; return 0
      fi
    fi
    adb shell input swipe $((W/2)) $((H*800/1000)) $((W/2)) $((H*450/1000)) 300; sleep 2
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

# كتبي → مكتبة محاورة النصارى
tap "المكتبة" 8 || true
cap 90_kotobi_libraries 2
find_tap "محاورة النصارى" 8 6 || true
cap 91_mahawara_library 3

# كتاب التحفة المقدسية (EPUB) في القارئ
find_tap "التحفة المقدسية" 10 18 || true
cap 92_epub_reader_top 3
adb shell input swipe $((W/2)) $((H*800/1000)) $((W/2)) $((H*300/1000)) 400; sleep 2
cap 93_epub_reader_scroll 2
adb shell input swipe $((W/2)) $((H*800/1000)) $((W/2)) $((H*300/1000)) 400; sleep 2
cap 94_epub_reader_scroll2 2
back 3
cap 95_book_card 3

# اقتباساتي
back 2
find_tap "اقتباساتي" 6 6 || true
cap 96_quotes_folders 2

adb shell am force-stop $PKG || true
ls -la "$ART"
