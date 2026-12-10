import 'package:flutter/material.dart';

import '../data/bible_repo.dart';
import '../data/bolls_repo.dart';
import '../data/quran_repo.dart';
import '../data/refs.dart';
import 'personal.dart';
import 'theme.dart';

// Chapter counts of the 66 books in the page's order (same table as refs.dart).
const _chapters = [50, 40, 27, 36, 34, 24, 21, 4, 31, 24, 22, 25, 29, 36, 10, 13, 10, 42, 150, 31, 12, 8, 66, 52, 5, 48, 12, 14, 3, 9, 1, 4, 7, 3, 3, 3, 2, 14, 4, 28, 16, 24, 21, 28, 16, 16, 13, 6, 6, 4, 4, 5, 3, 6, 4, 3, 1, 13, 5, 5, 3, 5, 1, 1, 1, 22];
const _usfm = ['GEN', 'EXO', 'LEV', 'NUM', 'DEU', 'JOS', 'JDG', 'RUT', '1SA', '2SA', '1KI', '2KI', '1CH', '2CH', 'EZR', 'NEH', 'EST', 'JOB', 'PSA', 'PRO', 'ECC', 'SNG', 'ISA', 'JER', 'LAM', 'EZK', 'DAN', 'HOS', 'JOL', 'AMO', 'OBA', 'JON', 'MIC', 'NAM', 'HAB', 'ZEP', 'HAG', 'ZEC', 'MAL', 'MAT', 'MRK', 'LUK', 'JHN', 'ACT', 'ROM', '1CO', '2CO', 'GAL', 'EPH', 'PHP', 'COL', '1TH', '2TH', '1TI', '2TI', 'TIT', 'PHM', 'HEB', 'JAS', '1PE', '2PE', '1JN', '2JN', '3JN', 'JUD', 'REV'];

/// The site's note-witness modal (note-witness-modal): tabs القرآن الكريم / الكتاب المقدس,
/// version/book/chapter/verse or surah/ayah pickers with a live text preview, and
/// «إضافة الشاهد» which returns the token the note stores:
/// [[WITNESS|version|book|chapter|verse|shortName]] or [[QURAN|surah|ayah|surahName]].
class WitnessPicker extends StatefulWidget {
  final String initial; // 'bible' | 'quran'
  const WitnessPicker({super.key, this.initial = 'bible'});

  /// Opens the modal; resolves to the token to insert, or null when closed without insert.
  static Future<String?> show(BuildContext context, {String initial = 'bible'}) {
    return showDialog<String>(
      context: context,
      builder: (_) => Directionality(textDirection: TextDirection.rtl, child: WitnessPicker(initial: initial)),
    );
  }

  /// Resolves the verse/ayah text of a stored [[WITNESS|..]] or [[QURAN|..]] token
  /// (معاينة الرابط المدرج). Throws on network/parse failure.
  static Future<String> resolveTokenText(String token) async {
    final m = RegExp(r'^\[\[(WITNESS|QURAN)\|([^\]]*)\]\]$').firstMatch(token.trim());
    if (m == null) throw const FormatException('not a witness/quran token');
    final p = m[2]!.split('|');
    if (m[1] == 'QURAN') {
      if (p.length < 2) throw const FormatException('bad quran token');
      final ay = await QuranRepo().ayahs((int.tryParse(p[0]) ?? 0));
      final a = (int.tryParse(p[1]) ?? 0);
      return (a >= 1 && a <= ay.length) ? ay[a - 1] : '';
    }
    if (p.length < 4) throw const FormatException('bad witness token');
    final b = (int.tryParse(p[1]) ?? 0), ch = (int.tryParse(p[2]) ?? 0), v = (int.tryParse(p[3]) ?? 0);
    if (b < 1 || b > 66) throw const FormatException('bad book');
    final Map<int, String> verses = p[0].contains('_')
        ? await BibleRepo().chapter(p[0], _usfm[b - 1], ch)
        : await BollsRepo().chapter(p[0], b, ch);
    return verses[v] ?? '';
  }

  @override
  State<WitnessPicker> createState() => _WitnessPickerState();
}

class _WitnessPickerState extends State<WitnessPicker> {
  late String mode = widget.initial == 'quran' ? 'quran' : 'bible';
  String version = parallelsBibleApi;
  int book = 1, chapter = 1, verse = 1;
  int surah = 1, ayah = 1;
  Map<int, String> verses = {};
  List<String> ayahs = [];
  String? error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  String get _versionShort {
    for (final v in bibleVersions) {
      if (v.api == version) return (v.shortName.isNotEmpty ? v.shortName : v.api);
    }
    return version;
  }

  Future<void> _reload() async {
    error = null;
    try {
      if (mode == 'quran') {
        final ay = await QuranRepo().ayahs(surah);
        if (!mounted) return;
        setState(() {
          ayahs = ay;
          if (ayah < 1 || ayah > ay.length) ayah = 1;
        });
      } else {
        final map = version.contains('_')
            ? await BibleRepo().chapter(version, _usfm[book - 1], chapter)
            : await BollsRepo().chapter(version, book, chapter);
        if (!mounted) return;
        setState(() {
          verses = map;
          final nums = verses.keys.toList()..sort();
          if (!nums.contains(verse)) verse = nums.isEmpty ? 1 : nums.first;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        error = mode == 'quran' ? 'تعذر تحميل بيانات القرآن. تحقق من الاتصال بالإنترنت.' : 'تعذر تحميل الخيارات؛ جرّب موردًا محفوظًا.';
        if (mode == 'quran') {
          ayahs = [];
        } else {
          verses = {};
        }
      });
    }
  }

  String get _preview {
    if (error != null) return error!;
    if (mode == 'quran') {
      if (ayahs.isEmpty) return 'اختر السورة والآية لعرض النص قبل الإضافة.';
      final name = ParallelsData.instance.surahs[surah - 1];
      return '${ayahs[ayah - 1]}\n\n$name : ${Personal.arNum(ayah)}';
    }
    if (version.isEmpty) return 'يرجى تنزيل ترجمة واحدة على الأقل من قسم التنزيلات لعرض النص.';
    final txt = verses[verse];
    if (txt == null) return 'اختر السفر والإصحاح والعدد لعرض النص قبل الإضافة.';
    final b = ParallelsData.instance.bookNames[book - 1];
    return '$txt\n\n$b ${Personal.arNum(chapter)} : ${Personal.arNum(verse)} — $_versionShort';
  }

  void _insert() {
    if (mode == 'quran') {
      if (ayahs.isEmpty || ayah < 1 || ayah > ayahs.length) {
        setState(() => error = 'اختر سورة وآية صحيحتين أولًا.');
        return;
      }
      Navigator.pop(context, '[[QURAN|$surah|$ayah|${ParallelsData.instance.surahs[surah - 1]}]]');
      return;
    }
    if (version.isEmpty || verses.isEmpty || verses[verse] == null) {
      setState(() => error = 'يرجى تنزيل ترجمة واختيار شاهد أولًا.');
      return;
    }
    Navigator.pop(context, '[[WITNESS|$version|$book|$chapter|$verse|$_versionShort]]');
  }

  Widget _select(String label, String value, List<(String, String)> options, void Function(String) on) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        SizedBox(width: 64, child: Text(label, style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
        Expanded(
          child: DropdownButtonFormField<String>(
            initialValue: options.any((o) => o.$1 == value) ? value : null,
            hint: Text('اختر', style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
            dropdownColor: AsfarPalette.card,
            isExpanded: true,
            items: [for (final o in options) DropdownMenuItem(value: o.$1, child: Text(o.$2, style: TextStyle(fontSize: 13, color: AsfarPalette.text), overflow: TextOverflow.ellipsis))],
            onChanged: (v) {
              if (v == null) return;
              on(v);
              _reload();
            },
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = ParallelsData.instance;
    final verseNums = verses.keys.toList()..sort();
    return AlertDialog(
      backgroundColor: AsfarPalette.card,
      title: Row(children: [
        Expanded(child: Text('إضافة شاهد', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق')),
      ]),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            for (final (m, t) in [('quran', 'القرآن الكريم'), ('bible', 'الكتاب المقدس')]) ...[
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    if (mode != m) {
                      setState(() => mode = m);
                      _reload();
                    }
                  },
                  child: Container(
                    height: 36, alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: mode == m ? AsfarPalette.card : AsfarPalette.inset,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: mode == m ? AsfarPalette.accent : AsfarPalette.border),
                    ),
                    child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: mode == m ? AsfarPalette.accentText : AsfarPalette.muted)),
                  ),
                ),
              ),
              if (m == 'quran') const SizedBox(width: 8),
            ],
          ]),
          const SizedBox(height: 12),
          if (mode == 'bible') ...[
            _select('الترجمة', version, [for (final v in bibleVersions) (v.api, v.shortName.isNotEmpty ? v.shortName : v.api)], (v) {
              version = v;
              verse = 1;
            }),
            _select('السفر', '$book', [for (var b = 1; b <= 66; b++) ('$b', d.bookNames[b - 1])], (v) {
              book = (int.tryParse(v) ?? 0);
              chapter = 1;
              verse = 1;
            }),
            Row(children: [
              Expanded(child: _select('الإصحاح', '$chapter', [for (var c = 1; c <= _chapters[book - 1]; c++) ('$c', Personal.arNum(c))], (v) {
                chapter = (int.tryParse(v) ?? 0);
                verse = 1;
              })),
              const SizedBox(width: 8),
              Expanded(child: _select('العدد', '$verse', [for (final n in verseNums) ('$n', Personal.arNum(n))], (v) => verse = (int.tryParse(v) ?? 0))),
            ]),
          ] else ...[
            _select('السورة', '$surah', [for (var s = 1; s <= 114; s++) ('$s', d.surahs[s - 1])], (v) {
              surah = (int.tryParse(v) ?? 0);
              ayah = 1;
            }),
            _select('الآية', '$ayah', [for (var a = 1; a <= ayahs.length; a++) ('$a', Personal.arNum(a))], (v) => ayah = (int.tryParse(v) ?? 0)),
          ],
          Align(alignment: Alignment.centerRight, child: Text('معاينة النص قبل الإضافة', style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
            child: Text(_preview, style: TextStyle(fontSize: 14, height: 1.9, color: AsfarPalette.text)),
          ),
        ]),
      ),
      actions: [
        TextButton(
          onPressed: _insert,
          child: IntrinsicWidth(child: Container(
            height: 40, padding: const EdgeInsets.symmetric(horizontal: 18), alignment: Alignment.center,
            decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(14)),
            child: Text('إضافة الشاهد', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.onAccent)),
          )),
        ),
      ],
    );
  }
}
