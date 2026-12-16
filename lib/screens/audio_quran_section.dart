import 'dart:io';

import 'package:flutter/material.dart';

import '../core/log.dart';
import '../core/theme.dart';
import '../core/verse_audio.dart';
import '../data/audio_sources.dart';
import '../data/downloader.dart';
import '../data/quran_surahs.dart';
import 'dl_ui.dart';

/// قسم صوت القرآن في التنزيلات: سورة سورة، كما أن صوت الكتاب المقدس سفر سفر.
///
/// التشغيل بثّ افتراضيًا من مضيف المصدر، والتنزيل اختياري لكل سورة على حدة،
/// وبنفس ماكينة التنزيل (استكمال من حيث توقف، وحذف، وحجم معروف بعد التنزيل).
class QuranAudioSection extends StatefulWidget {
  const QuranAudioSection({super.key});
  @override
  State<QuranAudioSection> createState() => _QuranAudioSectionState();
}

class _QuranAudioSectionState extends State<QuranAudioSection> {
  final _dl = Downloader();
  final done = <int, int>{}; // رقم السورة -> حجمها المنزَّل
  final prog = <int, double>{};
  String? msg;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final have = <int, int>{};
    for (final s in quranSurahs) {
      try {
        final f = File(await _dl.pathOf(quranSurahFileName(s.$1)));
        if (await f.exists()) have[s.$1] = await f.length();
      } catch (e) {
        quietCatch(e);
      }
    }
    if (!mounted) return;
    setState(() {
      done
        ..clear()
        ..addAll(have);
      loading = false;
    });
  }

  Future<void> _download((int, String, int) s) async {
    if (prog.containsKey(s.number)) return;
    setState(() {
      prog[s.number] = 0;
      msg = null;
    });
    try {
      await _dl.fetch(quranSurahUrl(s.number), quranSurahFileName(s.number), onProgress: (f) {
        if (mounted) setState(() => prog[s.number] = f);
      });
      final len = await File(await _dl.pathOf(quranSurahFileName(s.number))).length();
      if (!mounted) return;
      setState(() {
        prog.remove(s.number);
        done[s.number] = len;
      });
    } catch (e) {
      quietCatch(e);
      if (!mounted) return;
      setState(() {
        prog.remove(s.number);
        msg = 'تعذر تنزيل سورة ${s.$2}. حاول مرة أخرى، والتنزيل يكمل من حيث توقف.';
      });
    }
  }

  Future<void> _delete((int, String, int) s) async {
    try {
      await _dl.delete(quranSurahFileName(s.number));
      if (!mounted) return;
      setState(() => done.remove(s.number));
    } catch (e) {
      quietCatch(e);
    }
  }

  String _mb(int bytes) => bytes >= 1048576 ? '${(bytes / 1048576).toStringAsFixed(1)} م.ب' : '${(bytes / 1024).round()} ك.ب';

  @override
  Widget build(BuildContext context) {
    if (loading) return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
    final total = done.values.fold<int>(0, (a, b) => a + b);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DlIntro('صوت القرآن سورة سورة', [
        dlPara('لكل سورة ملف واحد كامل يُبَث من المصدر بلا تنزيل، والتنزيل اختياري ليعمل بلا إنترنت.'),
        dlPara(kQuranAudioCredit),
        dlPara('المصدر: ${kQuranSurahBase.replaceFirst('https://', '')} — التلاوة: عبد الباسط عبد الصمد (مرتل).', size: 11.5),
        const SizedBox(height: 6),
        dlBadges([
          dlBadge('١١٤ سورة'),
          dlBadge('${done.length} منزَّلة', accent: true),
          if (done.isNotEmpty) dlBadge('${_mb(total)} على الجهاز'),
        ]),
      ]),
      if (msg != null) ...[
        const SizedBox(height: 10),
        DlCard(title: const [TextSpan(text: 'الحالة')], lines: [dlLine(msg!)]),
      ],
      const SizedBox(height: 10),
      for (final s in quranSurahs) _row(s),
      const SizedBox(height: 24),
    ]);
  }

  Widget _row((int, String, int) s) {
    final p = prog[s.number];
    final bytes = done[s.number];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
      child: Row(children: [
        SizedBox(width: 32, child: Text('${s.$1}', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted))),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.$2, style: TextStyle(fontSize: 14, color: AsfarPalette.text)),
            Text(
              p != null
                  ? 'جارٍ التنزيل… ${(p * 100).round()}٪'
                  : bytes != null
                      ? 'منزَّلة · ${_mb(bytes)} · تعمل بلا إنترنت'
                      : 'بثّ من الإنترنت · ${s.$3} آية',
              style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted),
            ),
          ]),
        ),
        const SizedBox(width: 6),
        if (p != null)
          SizedBox(
            width: 64,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: p, minHeight: 6, backgroundColor: AsfarPalette.inset, color: AsfarPalette.accent),
            ),
          )
        else if (bytes != null)
          IconButton(
            tooltip: 'حذف التنزيل',
            onPressed: () => _delete(s),
            icon: Icon(Icons.delete_outline, size: 18, color: AsfarPalette.muted),
          )
        else
          IconButton(
            tooltip: 'تنزيل السورة',
            onPressed: () => _download(s),
            icon: Icon(Icons.download_outlined, size: 18, color: AsfarPalette.text),
          ),
        IconButton(
          tooltip: 'تشغيل السورة',
          onPressed: p != null ? null : () => VerseAudio.instance.playQuranSurah(s.$1, name: s.$2),
          icon: Icon(Icons.play_circle_outline, size: 20, color: AsfarPalette.accentText),
        ),
      ]),
    );
  }
}
