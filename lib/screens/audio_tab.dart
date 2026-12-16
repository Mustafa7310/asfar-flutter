import 'package:flutter/material.dart';

import '../core/log.dart';
import '../core/theme.dart';
import '../core/verse_audio.dart';
import '../data/audio_sources.dart';
import '../data/downloader.dart';
import '../data/refs.dart' show ParallelsData;
import 'audio_languages.dart';
import 'audio_quran_section.dart';
import 'dl_ui.dart';

/// ترتيب أسفار الكتاب المقدس كاملًا (٦٦ سفرًا) برموز USFM، فقسم الصوت يعرض
/// العهد القديم والجديد بترتيبهما الصحيح وأسمائهما العربية من بيانات التطبيق.
const _usfm66 = [
  'GEN', 'EXO', 'LEV', 'NUM', 'DEU', 'JOS', 'JDG', 'RUT', '1SA', '2SA', '1KI', '2KI', '1CH', '2CH', 'EZR', 'NEH', 'EST', 'JOB', 'PSA', 'PRO', 'ECC', 'SNG', 'ISA', 'JER', 'LAM', 'EZK', 'DAN', 'HOS', 'JOL', 'AMO', 'OBA', 'JON', 'MIC', 'NAM', 'HAB', 'ZEP', 'HAG', 'ZEC', 'MAL',
  'MAT', 'MRK', 'LUK', 'JHN', 'ACT', 'ROM', '1CO', '2CO', 'GAL', 'EPH', 'PHP', 'COL', '1TH', '2TH', '1TI', '2TI', 'TIT', 'PHM', 'HEB', 'JAS', '1PE', '2PE', '1JN', '2JN', '3JN', 'JUD', 'REV',
];

/// أسفار زائدة تحملها بعض الترجمات والمخطوطات ولا تدخل في الستة والستين.
/// تُعرض باسمها ولا تُحذف، لأن قائمة الأسفار خاصية المصدر لا عدد ثابت.
const _extraNames = <String, String>{
  'TOB': 'طوبيا', 'JDT': 'يهوديت', 'ESG': 'تتمة أستير', 'WIS': 'الحكمة', 'SIR': 'يشوع بن سيراخ',
  'BAR': 'باروك', 'LJE': 'رسالة إرميا', 'S3Y': 'صلاة الأزريا', 'SUS': 'قصة سوسنة', 'BEL': 'بل والتنين',
  '1MA': 'المكابيون الأول', '2MA': 'المكابيون الثاني', '1ES': 'عزرا الأول', '2ES': 'عزرا الثاني',
  'MAN': 'صلاة منسى', 'PS2': 'المزمور ١٥١', 'DAG': 'دانيال (اليونانية)', 'ADE': 'تتمة دانيال',
};

/// ترتيب العرض: العهد القديم، ثم الأسفار الزائدة، ثم العهد الجديد.
const _audioOrder = [
  'GEN', 'EXO', 'LEV', 'NUM', 'DEU', 'JOS', 'JDG', 'RUT', '1SA', '2SA', '1KI', '2KI', '1CH', '2CH', 'EZR', 'NEH', 'EST', 'JOB', 'PSA', 'PRO', 'ECC', 'SNG', 'ISA', 'JER', 'LAM', 'EZK', 'DAN', 'HOS', 'JOL', 'AMO', 'OBA', 'JON', 'MIC', 'NAM', 'HAB', 'ZEP', 'HAG', 'ZEC', 'MAL',
  'TOB', 'JDT', 'ESG', 'WIS', 'SIR', 'BAR', 'LJE', 'S3Y', 'SUS', 'BEL', '1MA', '2MA', '1ES', '2ES', 'MAN', 'PS2', 'DAG', 'ADE',
  'MAT', 'MRK', 'LUK', 'JHN', 'ACT', 'ROM', '1CO', '2CO', 'GAL', 'EPH', 'PHP', 'COL', '1TH', '2TH', '1TI', '2TI', 'TIT', 'PHM', 'HEB', 'JAS', '1PE', '2PE', '1JN', '2JN', '3JN', 'JUD', 'REV',
];

/// اسم السفر بالعربية: الزائد باسمه، والمعروف من أسماء التطبيق، وإلا الرمز كما هو.
String _bookName(String code) {
  final extra = _extraNames[code];
  if (extra != null) return extra;
  final i = _usfm66.indexOf(code);
  if (i >= 0) {
    final names = ParallelsData.instance.bookNames;
    if (i < names.length) return names[i];
  }
  return _ntNames[code] ?? code;
}

/// أسماء أسفار العهد الجديد بالعربية (تبقى للتوافق مع ما قبل العهد القديم).
const _ntNames = <String, String>{
  'MAT': 'متى',
  'MRK': 'مرقس',
  'LUK': 'لوقا',
  'JHN': 'يوحنا',
  'ACT': 'أعمال الرسل',
  'ROM': 'رومية',
  '1CO': 'كورنثوس الأولى',
  '2CO': 'كورنثوس الثانية',
  'GAL': 'غلاطية',
  'EPH': 'أفسس',
  'PHP': 'فيلبي',
  'COL': 'كولوسي',
  '1TH': 'تسالونيكي الأولى',
  '2TH': 'تسالونيكي الثانية',
  '1TI': 'تيموثاوس الأولى',
  '2TI': 'تيموثاوس الثانية',
  'TIT': 'تيطس',
  'PHM': 'فليمون',
  'HEB': 'العبرانيين',
  'JAS': 'يعقوب',
  '1PE': 'بطرس الأولى',
  '2PE': 'بطرس الثانية',
  '1JN': 'يوحنا الأولى',
  '2JN': 'يوحنا الثانية',
  '3JN': 'يوحنا الثالثة',
  'JUD': 'يهوذا',
  'REV': 'الرؤيا',
};

String _mb(int bytes) => bytes <= 0 ? '—' : '${(bytes / 1048576).toStringAsFixed(1)} م.ب';

/// قسم الصوت في التنزيلات: صوت الكتاب المقدس إصحاحًا إصحاحًا.
/// التشغيل بثّ افتراضيًا، والتنزيل اختياري لسفر كامل أو لإصحاح واحد، بنفس ماكينة التنزيل.
class AudioTab extends StatefulWidget {
  const AudioTab({super.key});
  @override
  State<AudioTab> createState() => _AudioTabState();
}

class _AudioTabState extends State<AudioTab> {
  final _dl = Downloader();
  BibleAudioIndex? index;
  String? err;
  bool loading = true;
  final open = <String>{};
  final prog = <String, double>{}; // 'BOOK|CH' أثناء التنزيل
  final done = <String>{}; // 'BOOK|CH' منزَّل
  String? msg;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { loading = true; err = null; });
    final idx = await VerseAudio.instance.index();
    final have = <String>{};
    for (final b in idx?.byBook.values ?? const <List<BibleChapterAudio>>[]) {
      for (final c in b) {
        try {
          if (await _dl.exists(audioFileName(c.book, c.chapter))) have.add('${c.book}|${c.chapter}');
        } catch (e) {
          quietCatch(e);
        }
      }
    }
    if (!mounted) return;
    setState(() {
      index = idx;
      done
        ..clear()
        ..addAll(have);
      loading = false;
      if (idx == null) err = 'تعذر تنزيل فهرس الصوت. تأكد من الاتصال بالإنترنت.';
    });
  }

  Future<void> _download(BibleChapterAudio c) async {
    final key = '${c.book}|${c.chapter}';
    if (prog.containsKey(key)) return;
    setState(() { prog[key] = 0; msg = null; });
    try {
      await _dl.fetch(c.url, audioFileName(c.book, c.chapter), onProgress: (f) {
        if (mounted) setState(() => prog[key] = f);
      });
      if (!mounted) return;
      setState(() { prog.remove(key); done.add(key); });
    } catch (e) {
      quietCatch(e);
      if (!mounted) return;
      setState(() {
        prog.remove(key);
        msg = 'تعذر تنزيل «${_bookName(c.book)} $c.chapter». حاول مرة أخرى، والتنزيل يكمل من حيث توقف.';
      });
    }
  }

  Future<void> _downloadBook(String book) async {
    final chs = index?.chaptersOf(book) ?? const <BibleChapterAudio>[];
    for (final c in chs) {
      if (done.contains('${c.book}|${c.chapter}') || prog.containsKey('${c.book}|${c.chapter}')) continue;
      await _download(c);
      if (!mounted) return;
    }
    if (mounted) setState(() => msg = 'نزل السفر كاملًا ويعمل بلا إنترنت.');
  }

  Future<void> _delete(BibleChapterAudio c) async {
    try {
      await _dl.delete(audioFileName(c.book, c.chapter));
      if (!mounted) return;
      setState(() => done.remove('${c.book}|${c.chapter}'));
    } catch (e) {
      quietCatch(e);
    }
  }

  int seg = 0; // ٠ = القرآن، ١ = الكتاب المقدس

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(2, 4, 2, 10),
        child: Row(children: [
          _segBtn('القرآن', 0),
          const SizedBox(width: 8),
          _segBtn('الكتاب المقدس', 1),
        ]),
      ),
      if (seg == 0) const QuranAudioSection() else _bible(context),
    ]);
  }

  Widget _segBtn(String t, int i) => GestureDetector(
        onTap: () => setState(() => seg = i),
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: seg == i ? AsfarPalette.text : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            border: seg == i ? null : Border.all(color: AsfarPalette.border),
          ),
          child: Text(t,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: seg == i ? AsfarPalette.bg : AsfarPalette.muted)),
        ),
      );

  Widget _bible(BuildContext context) {
    if (loading) return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
    final idx = index;
    final books = (idx?.byBook.keys.toList() ?? <String>[])..sort((a, b) => _order(a).compareTo(_order(b)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DlIntro('صوت الكتاب المقدس', [
        dlPara('صوت الإصحاح كاملًا، لا الآية: التطبيق يشغّله بالبث من أوله بدون تنزيل. تنزيل السفر اختياري ليعمل بلا إنترنت.'),
        dlPara(kBibleAudioCredit),
        dlPara('الترخيص CC BY-SA 4.0، والمصدر: Open.Bible — ${kBibleAudioSourceUrl}', size: 11.5),
        if (idx != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'القائمة تعرض ما في فهرس الصوت فعلًا: ${idx.byBook.length} سفرًا و${idx.byBook.values.expand((e) => e).length} إصحاحًا. '
              'السفر الذي لا تسجيل له في الفهرس لا يظهر ولا يُعرض له زر تشغيل أو تنزيل، ولا يفترض التطبيق عددًا ثابتًا للأسفار.',
              style: TextStyle(fontSize: 11.5, height: 1.5, color: AsfarPalette.muted),
            ),
          ),
        if (idx != null)
          Wrap(spacing: 8, runSpacing: 8, children: [
            dlBadge('${idx.byBook.length} سفرًا'),
            dlBadge('${idx.byBook.values.expand((e) => e).length} إصحاحًا'),
            dlBadge('${_mb(idx.totalBytes)} لكل الأسفار'),
            dlBadge('${done.length} منزَّل', accent: true),
          ]),
      ]),
      const SizedBox(height: 10),
      DlCard(
        title: const [TextSpan(text: 'لغات أخرى')],
        lines: [dlLine('تسجيلات الكتاب المقدس المرخّصة بلغات أخرى، تُنزَّل من مصدرها مباشرة برخصتها وإسنادها.')],
        actions: [
          DlBtn('قائمة اللغات', onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const AudioLanguagesScreen()))),
        ],
      ),
      if (msg != null) ...[const SizedBox(height: 10), DlCard(title: const [TextSpan(text: 'الحالة')], lines: [dlLine(msg!)])],
      if (err != null) ...[
        const SizedBox(height: 10),
        DlCard(title: const [TextSpan(text: 'الصوت غير متاح')], lines: [dlLine(err!)], actions: [DlBtn('أعد المحاولة', onTap: _load)]),
      ],
      const SizedBox(height: 12),
      for (final book in books) _bookCard(book, idx!.chaptersOf(book)),
      const SizedBox(height: 24),
    ]);
  }

  int _order(String code) {
    final i = _audioOrder.indexOf(code);
    return i < 0 ? 999 : i;
  }

  Widget _bookCard(String book, List<BibleChapterAudio> chs) {
    final bytes = chs.fold<int>(0, (s, c) => s + c.bytes);
    final have = chs.where((c) => done.contains('${c.book}|${c.chapter}')).length;
    final isOpen = open.contains(book);
    final busyBook = chs.any((c) => prog.containsKey('${c.book}|${c.chapter}'));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DlCard(
        title: [
          TextSpan(text: '${_bookName(book)} · $book'),
          dlTagSpan('${chs.length} إصحاحًا'),
          if (have == chs.length) dlTagSpan('منزَّل') else if (have > 0) dlTagSpan('$have منزَّل'),
        ],
        lines: [dlLine('${_mb(bytes)} · ${have == chs.length ? 'يعمل بلا إنترنت' : 'بثّ من الإنترنت، والتنزيل اختياري'}')],
        extra: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (isOpen)
              for (final c in chs) _chapterRow(c),
          ]),
        ),
        actions: [
          DlBtn(isOpen ? 'إخفاء الإصحاحات' : 'الإصحاحات', onTap: () => setState(() { if (isOpen) { open.remove(book); } else { open.add(book); } })),
          if (have < chs.length)
            DlBtn(busyBook ? 'جارٍ التنزيل…' : 'تنزيل السفر (${_mb(bytes)})', accent: true, onTap: busyBook ? null : () => _downloadBook(book))
          else
            DlBtn('حذف تنزيل السفر', onTap: () async {
              for (final c in chs) {
                await _delete(c);
              }
            }),
        ],
      ),
    );
  }

  Widget _chapterRow(BibleChapterAudio c) {
    final key = '${c.book}|${c.chapter}';
    final p = prog[key];
    final isDone = done.contains(key);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        SizedBox(width: 34, child: Text('${c.chapter}', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted))),
        Expanded(
          child: p != null
              ? ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: p, minHeight: 6, backgroundColor: AsfarPalette.inset, color: AsfarPalette.accent))
              : Text(_mb(c.bytes), style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        ),
        const SizedBox(width: 8),
        if (isDone)
          IconButton(tooltip: 'حذف التنزيل', onPressed: () => _delete(c), icon: Icon(Icons.delete_outline, size: 18, color: AsfarPalette.muted))
        else
          IconButton(
            tooltip: 'تنزيل الإصحاح',
            onPressed: p != null ? null : () => _download(c),
            icon: Icon(Icons.download_outlined, size: 18, color: p != null ? AsfarPalette.muted : AsfarPalette.text),
          ),
        IconButton(
          tooltip: 'تشغيل الإصحاح',
          onPressed: () => VerseAudio.instance.playBibleChapter(c.book, c.chapter),
          icon: Icon(Icons.play_circle_outline, size: 20, color: AsfarPalette.accentText),
        ),
      ]),
    );
  }
}
