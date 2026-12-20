set -x
ART=$GITHUB_WORKSPACE/shots; mkdir -p "$ART"
PKG=it.plus.asfar.asfar
SIZE=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1); W=${SIZE%x*}; H=${SIZE#*x}; CX=$((W/2))
cap() { sleep "${2:-2}"; timeout 40 adb exec-out screencap -p > "$ART/$1.png" || { sleep 4; timeout 40 adb exec-out screencap -p > "$ART/$1.png"; }; }
tap() { if python3 tools_review/tap.py "$1" "$3"; then sleep "${2:-3}"; return 0; else echo "TAP_MISSING $1"; return 1; fi; }
adb uninstall $PKG >/dev/null 2>&1 || true
adb install -r app-release.apk
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null
adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 10
tap "متابعة بدون حساب" 6 || true
adb shell am force-stop $PKG; sleep 2

# بذور بيانات: ثلاث قوائم تشغيل وفيديوهات، لتظهر القوائم في شريطها الأفقي
python3 - <<'PY'
import json, subprocess, html
vids = {
 "folders": [
   {"id": "pl1", "name": "الرد على الشبهات", "cat": "مناظرات"},
   {"id": "pl2", "name": "مقارنة الأديان", "cat": "محاضرات"},
   {"id": "pl3", "name": "تاريخ النص", "cat": "مخطوطات"},
 ],
 "items": [
   {"id": "v1", "url": "https://youtu.be/a", "src": "يوتيوب", "title": "مناظرة حول صحة الكتاب المقدس", "thumbUrl": "", "folder": "pl1", "cat": "", "at": 1},
   {"id": "v2", "url": "https://youtu.be/b", "src": "يوتيوب", "title": "هل حُرف الكتاب المقدس؟", "thumbUrl": "", "folder": "pl1", "cat": "", "at": 2},
   {"id": "v3", "url": "https://youtu.be/c", "src": "يوتيوب", "title": "مقدمة في مقارنة الأديان", "thumbUrl": "", "folder": "pl2", "cat": "", "at": 3},
   {"id": "v4", "url": "https://youtu.be/d", "src": "يوتيوب", "title": "أقدم مخطوطات العهد الجديد", "thumbUrl": "", "folder": "pl3", "cat": "", "at": 4},
 ],
}
xml = '<?xml version=\'1.0\' encoding=\'utf-8\' standalone=\'yes\' ?>\n<map>\n'
for k, v in {"flutter.asfar_videos_v1": json.dumps(vids, ensure_ascii=False)}.items():
    xml += '    <string name="%s">%s</string>\n' % (k, html.escape(v))
xml += '</map>\n'
open('/tmp/prefs.xml','w',encoding='utf-8').write(xml)
PY
adb push /tmp/prefs.xml /data/local/tmp/prefs.xml >/dev/null 2>&1
adb shell "run-as $PKG mkdir -p shared_prefs" 2>/dev/null
adb shell "run-as $PKG sh -c 'cat /data/local/tmp/prefs.xml > shared_prefs/FlutterSharedPreferences.xml'" 2>/dev/null
adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 9
tap "متابعة بدون حساب" 5 || true

# ١١) شريط قوائم التشغيل الأفقي
tap "المكتبة" 8 || true
adb shell input tap $((W*678/1000)) $((H*162/1000)); sleep 6
cap 82_playlists_strip 2

# ٤ و٥) بطاقات الكتب: اضغط بطاقة مكتبة (منتصف الشاشة)
adb shell am force-stop $PKG; adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 8
tap "المكتبة" 8 || true
adb shell input tap $CX $((H*500/1000)); sleep 7
cap 81_book_cards 2
