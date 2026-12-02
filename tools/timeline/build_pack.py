# -*- coding: utf-8 -*-
"""Builds assets/timeline/timeline_pack.json (Bible part) from:
  /tmp/tg_raw_events.json  Theographic events (CC BY-SA 4.0)
  /tmp/tg_raw_people.json  Theographic people (CC BY-SA 4.0)
  /tmp/mb_places.json      MEGA.Bible/OpenBible places (CC BY 4.0)
  /tmp/wd_ar_labels.json   Wikidata Arabic labels for place QIDs (CC0)
Item schema matches TlItem in lib/data/timeline_data.dart.
"""
import json, re, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from names_ar import NAMES
from overrides_ar import EVENT_OVERRIDES, PLACE_OVERRIDES
from curated_quran import QURAN_EVENTS, QURAN_PEOPLE, QURAN_PLACES
from curated_sunnah import SUNNAH_EVENTS, SUNNAH_PEOPLE, SUNNAH_PLACES
from curated_jewish import JEWISH_EVENTS, JEWISH_PEOPLE, JEWISH_PLACES
from curated_church import CHURCH_EVENTS, CHURCH_PEOPLE, CHURCH_PLACES
from curated_extra import (EXTRA_QURAN_EVENTS, EXTRA_QURAN_PEOPLE, EXTRA_QURAN_PLACES, EXTRA_SUNNAH_EVENTS, EXTRA_SUNNAH_PEOPLE, EXTRA_SUNNAH_PLACES, EXTRA_JEWISH_EVENTS, EXTRA_JEWISH_PEOPLE, EXTRA_JEWISH_PLACES, EXTRA_CHURCH_EVENTS, EXTRA_CHURCH_PEOPLE, EXTRA_CHURCH_PLACES)

BN = ["التكوين","الخروج","اللاويين","العدد","التثنية","يشوع","القضاة","راعوث","صموئيل الأول","صموئيل الثاني","الملوك الأول","الملوك الثاني","أخبار الأيام الأول","أخبار الأيام الثاني","عزرا","نحميا","أستير","أيوب","المزامير","الأمثال","الجامعة","نشيد الأنشاد","إشعياء","إرميا","مراثي إرميا","حزقيال","دانيال","هوشع","يوئيل","عاموس","عوبديا","يونان","ميخا","ناحوم","حبقوق","صفنيا","حجي","زكريا","ملاخي","متى","مرقس","لوقا","يوحنا","أعمال الرسل","رومية","كورنثوس الأولى","كورنثوس الثانية","غلاطية","أفسس","فيليبي","كولوسي","تسالونيكي الأولى","تسالونيكي الثانية","تيموثاوس الأولى","تيموثاوس الثانية","تيطس","فليمون","العبرانيين","يعقوب","بطرس الأولى","بطرس الثانية","يوحنا الأولى","يوحنا الثانية","يوحنا الثالثة","يهوذا","رؤيا يوحنا"]

def ref_of(vs):
    try:
        b, c, v = int(vs[0:2]), int(vs[2:5]), int(vs[5:8])
        return f"{BN[b-1]} {c}:{v}"
    except Exception:
        return None

def yr(s):
    try: return int(str(s))
    except Exception: return None

def y2_of(y1, dur):
    m = re.match(r'^(\d+)([YMD])$', str(dur or ''))
    if not m or y1 is None: return y1
    n, u = int(m.group(1)), m.group(2)
    return y1 + (n if u == 'Y' else 0)

def tr_name(tok):
    return NAMES.get(tok, tok)

def tr_title(t, eid):
    if eid in EVENT_OVERRIDES: return EVENT_OVERRIDES[eid]
    m = re.match(r'^Birth of (.+)$', t)
    if m: return 'ميلاد ' + ' و'.join(tr_name(x.strip()) for x in m.group(1).split(' and '))
    m = re.match(r'^Death of (.+)$', t)
    if m: return 'وفاة ' + ' و'.join(tr_name(x.strip()) for x in m.group(1).split(' and '))
    m = re.match(r'^Lifetime of (.+)$', t)
    if m: return 'حياة ' + ' و'.join(tr_name(x.strip()) for x in m.group(1).split(' and '))
    m = re.match(r'^Reign of (.+)$', t)
    if m: return 'ملك ' + tr_name(m.group(1).strip())
    m = re.match(r'^Prophecies of (.+)$', t)
    if m: return 'نبوءات ' + tr_name(m.group(1).strip())
    m = re.match(r'^Judgeship of (.+)$', t)
    if m: return 'قضاء ' + tr_name(m.group(1).strip())
    m = re.match(r'^Subjugation by (.+)$', t)
    if m: return 'إسرائيل تحت سيطرة ' + tr_name(m.group(1).strip())
    m = re.match(r'^Deliverance by (.+)$', t)
    if m: return 'النجاة على يد ' + tr_name(m.group(1).replace(' And ', ' and ').replace(' and ', ' و').strip())
    m = re.match(r'^Oppression by (.+)$', t)
    if m: return 'ضغط ' + tr_name(m.group(1).strip()) + ' على إسرائيل'
    return None

def main():
    events = json.load(open('/tmp/tg_raw_events.json'))
    people = json.load(open('/tmp/tg_raw_people.json'))
    places = json.load(open('/tmp/mb_places.json'))['data']['places']
    ar = json.load(open('/tmp/wd_ar_labels.json'))
    items, missing = [], {}
    # أحداث الكتاب المقدس
    for x in events:
        f = x['fields']
        eid = f.get('eventID')
        title = f.get('title', '')
        y1 = yr(f.get('startDate'))
        if y1 is None: continue
        ar_t = tr_title(title, eid)
        if ar_t is None:
            missing[eid] = title
            ar_t = title  # مؤقت: يبقى إنجليزيًا حتى تكتمل الترجمات
        ref = ref_of(f.get('verseSort', ''))
        items.append({'s': 'bible', 't': 'event', 'n': ar_t, 'y1': y1, 'y2': y2_of(y1, f.get('duration')), 'r': [ref] if ref else []})
    # شخصيات الكتاب المؤرخة
    for x in people:
        f = x['fields']
        b, d = yr(f.get('birthYear')), yr(f.get('deathYear'))
        if b is None and d is None: continue
        items.append({'s': 'bible', 't': 'person', 'n': tr_name(f.get('name', '')), 'y1': b if b is not None else d, 'y2': d if d is not None else b, 'r': []})
    # أماكن الكتاب المقدس
    for p in places:
        ids = p.get('identifications') or []
        if not ids or not ids[0].get('lonlat'): continue
        lon, lat = ids[0]['lonlat']
        name = PLACE_OVERRIDES.get(p['slug']) or ar.get(p.get('wikidata', '')) or p['name']
        items.append({'s': 'bible', 't': 'place', 'n': name, 'la': round(lat, 5), 'lo': round(lon, 5), 'y1': 0, 'y2': 0})
    # المصادر المنسقة يدويًا (القرآن، السنة، اليهودي، الكنسي)
    for src, ev, pp, pl in [('quran', QURAN_EVENTS + EXTRA_QURAN_EVENTS, QURAN_PEOPLE + EXTRA_QURAN_PEOPLE, QURAN_PLACES + EXTRA_QURAN_PLACES), ('sunnah', SUNNAH_EVENTS + EXTRA_SUNNAH_EVENTS, SUNNAH_PEOPLE + EXTRA_SUNNAH_PEOPLE, SUNNAH_PLACES + EXTRA_SUNNAH_PLACES), ('jewish', JEWISH_EVENTS + EXTRA_JEWISH_EVENTS, JEWISH_PEOPLE + EXTRA_JEWISH_PEOPLE, JEWISH_PLACES + EXTRA_JEWISH_PLACES), ('church', CHURCH_EVENTS + EXTRA_CHURCH_EVENTS, CHURCH_PEOPLE + EXTRA_CHURCH_PEOPLE, CHURCH_PLACES + EXTRA_CHURCH_PLACES)]:
        for n, y1, y2, r, note in ev:
            items.append({'s': src, 't': 'event', 'n': n, 'y1': y1, 'y2': y2, 'r': r, **({'d': note} if note else {})})
        for n, y1, y2, r in pp:
            items.append({'s': src, 't': 'person', 'n': n, 'y1': y1, 'y2': y2, 'r': r})
        for n, la, lo in pl:
            items.append({'s': src, 't': 'place', 'n': n, 'la': la, 'lo': lo, 'y1': 0, 'y2': 0})
    out = '/tmp/pack_bible.json'
    json.dump(items, open(out, 'w'), ensure_ascii=False, separators=(',', ':'))
    print('items:', len(items), 'events:', sum(1 for i in items if i['t']=='event'), 'people:', sum(1 for i in items if i['t']=='person'), 'places:', sum(1 for i in items if i['t']=='place'))
    print('bytes:', os.path.getsize(out))
    json.dump(missing, open('/tmp/missing_titles.json','w'), ensure_ascii=False, indent=0)
    print('untranslated titles:', len(missing))

if __name__ == '__main__':
    main()
