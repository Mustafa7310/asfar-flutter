import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:koni_archive/io.dart';
import 'package:path_provider/path_provider.dart';

import '../core/log.dart';
import '../core/theme.dart';
import '../data/audio_catalog.dart';
import '../data/downloader.dart';

/// تسجيلات الكتاب المقدس بلغات أخرى: تُنزَّل من مصدرها المرخِّص مباشرة، ولا تُستضاف عندنا.
/// الأصل يُنزَّل ملفًا على القرص ثم يُستخرج منه مقطعًا مقطعًا بلا تحميله كله في الذاكرة،
/// فيُشغَّل أول مقطع بمجرد خروجه بينما يكمل استخراج الباقي. فلا حدّ لحجم الكتاب.
class AudioLanguagesScreen extends StatefulWidget {
  const AudioLanguagesScreen({super.key});
  @override
  State<AudioLanguagesScreen> createState() => _AudioLanguagesScreenState();
}

class _AudioLanguagesScreenState extends State<AudioLanguagesScreen> {
  AudioCatalog? cat;
  String q = '';
  String? err;
  final prog = <String, double>{};
  final tracks = <String, List<File>>{};
  final player = AudioPlayer();
  String? playing;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final c = await AudioCatalog.load();
      if (!mounted) return;
      setState(() => cat = c);
    } catch (e) {
      quietCatch(e);
      if (mounted) setState(() => err = 'تعذر تحميل كتالوج التسجيلات.');
    }
  }

  Future<Directory> _dir(String slug) async {
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}/audio_cat/$slug');
    await d.create(recursive: true);
    return d;
  }

  Future<void> _download(AudioBible b, AudioArtifact a) async {
    final key = '${b.slug}|${a.id}';
    if (prog.containsKey(key)) return;
    setState(() => prog[key] = 0);
    try {
      final f = await Downloader().fetch(AudioCatalog.artifactUrl(a.id), 'cat_${a.id}.zip', onProgress: (p) {
        if (mounted) setState(() => prog[key] = p);
      });
      final dir = await _dir(b.slug);
      final audio = RegExp(r'\.(mp3|m4a|ogg|opus|aac)$', caseSensitive: false);
      final out = <File>[];
      final archive = await openArchiveFile(f.path);
      try {
        final entries = [for (final e in archive.entries) if (e.isFile && audio.hasMatch(e.path)) e]
          ..sort((x, y) => x.path.compareTo(y.path));
        for (final e in entries) {
          final file = File('${dir.path}/${e.path.split('/').last}');
          final sink = file.openWrite();
          try {
            await for (final chunk in archive.openRead(e)) {
              sink.add(chunk);
            }
          } finally {
            await sink.close();
          }
          out.add(file);
          if (out.length == 1 && mounted) {
            // أول مقطع جاهز: يُشغَّل الآن، والباقي يُستخرج في الخلفية.
            setState(() => tracks[b.slug] = [...(tracks[b.slug] ?? const []), file]);
            await _play(file);
          }
        }
      } finally {
        await archive.close();
      }
      if (!mounted) return;
      setState(() {
        prog.remove(key);
        tracks[b.slug] = out;
      });
    } catch (e) {
      quietCatch(e);
      if (!mounted) return;
      setState(() {
        prog.remove(key);
        err = 'تعذر تنزيل «${a.file}»: قد يكون المصدر رفض الطلب أو انقطع الاتصال.';
      });
    }
  }

  Future<void> _play(File f) async {
    try {
      await player.stop();
      await player.play(DeviceFileSource(f.path));
      if (mounted) setState(() => playing = f.path);
    } catch (e) {
      quietCatch(e);
      if (mounted) setState(() => err = 'تعذر تشغيل: ${f.path.split('/').last}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = cat;
    final list = c == null
        ? const <AudioBible>[]
        : [
            for (final e in c.usable)
              if (q.isEmpty || e.language.contains(q) || e.slug.contains(q) || e.languageCode.contains(q)) e
          ];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AsfarPalette.bg,
        appBar: AppBar(
          backgroundColor: AsfarPalette.bg,
          elevation: 0,
          automaticallyImplyLeading: true,
          title: Text('تسجيلات بلغات أخرى',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
          iconTheme: IconThemeData(color: AsfarPalette.text),
        ),
        body: c == null
            ? Center(
                child: err != null
                    ? Text(err!, style: TextStyle(fontSize: 13, color: AsfarPalette.muted))
                    : const CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
                TextField(
                  style: TextStyle(fontSize: 13.5, color: AsfarPalette.text),
                  decoration: InputDecoration(
                    hintText: 'ابحث باللغة…',
                    hintStyle: TextStyle(fontSize: 13, color: AsfarPalette.muted),
                    isDense: true,
                    filled: true,
                    fillColor: AsfarPalette.inset,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none),
                  ),
                  onChanged: (t) => setState(() => q = t.trim()),
                ),
                const SizedBox(height: 10),
                Text(
                    '${list.length} تسجيلًا مرخّصًا. استُبعد من الكتالوج كل ما لا رخصة له أو لا مزوّد له. '
                    'يُنزَّل كل تسجيل من مصدره مباشرة، ولا يُستضاف عندنا، ويُذكر إسناده ورخصته.',
                    style: TextStyle(fontSize: 11.5, height: 1.7, color: AsfarPalette.muted)),
                const SizedBox(height: 6),
                Text(
                    'التسجيلات من مزوّدين مختلفين: Davar وHosanna/Faith Comes By Hearing وBiblica وSeed وSpoken، وكلها منشورة على Open.Bible. '
                    'الرخصة المعتمد عليها هي الرخصة المنشورة مع التسجيل نفسه على صفحة Open.Bible، لا نسختنا منها؛ '
                    'فإن تغيّرت الرخصة على الصفحة اتبعنا الصفحة وحدّثنا الكتالوج. ولا نستضيف أي ملف عندنا: التنزيل من مصدره.',
                    style: TextStyle(fontSize: 11, height: 1.75, color: AsfarPalette.muted)),
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(err!, style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                  ),
                const SizedBox(height: 8),
                for (final b in list) _card(b),
              ]),
      ),
    );
  }

  Widget _card(AudioBible b) {
    final have = tracks[b.slug] ?? const <File>[];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AsfarPalette.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AsfarPalette.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(b.language.isEmpty ? b.slug : b.language,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
            child: Text(b.scope, style: TextStyle(fontSize: 10.5, color: AsfarPalette.muted)),
          ),
        ]),
        const SizedBox(height: 4),
        Text('${b.provider} · ${b.licenseLabel} · ${b.artifacts.length} ملفًا · ${b.sizeLabel}',
            style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted)),
        const SizedBox(height: 6),
        Text(b.attribution, style: TextStyle(fontSize: 10.5, height: 1.6, color: AsfarPalette.muted)),
        const SizedBox(height: 8),
        for (final a in b.artifacts.take(3))
          Row(children: [
            Expanded(
                child: Text(a.file, maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: AsfarPalette.text))),
            Text('${(a.bytes / 1048576).round()} م.ب',
                style: TextStyle(fontSize: 10.5, color: AsfarPalette.muted)),
            const SizedBox(width: 8),
            if (a.bytes > 250 * 1024 * 1024 && !prog.containsKey('${b.slug}|${a.id}'))
              Text('كبير: يُنزَّل على مراحل', style: TextStyle(fontSize: 10.5, color: AsfarPalette.muted))
            else if (prog.containsKey('${b.slug}|${a.id}'))
              SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(value: prog['${b.slug}|${a.id}'], strokeWidth: 2))
            else
              TextButton(
                onPressed: () => _download(b, a),
                style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 30)),
                child: Text('تنزيل',
                    style: TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w800, color: AsfarPalette.accentText)),
              ),
          ]),
        if (b.artifacts.length > 3)
          Text('و${b.artifacts.length - 3} ملفًا آخر في هذا التسجيل.',
              style: TextStyle(fontSize: 10.5, color: AsfarPalette.muted)),
        if (have.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('${have.length} مقطعًا منزَّلًا',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
          for (final f in have.take(6))
            Row(children: [
              Expanded(
                  child: Text(f.path.split('/').last, maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: AsfarPalette.text))),
              IconButton(
                icon: Icon(playing == f.path ? Icons.stop_circle : Icons.play_circle_outline,
                    size: 18, color: playing == f.path ? AsfarPalette.accent : AsfarPalette.muted),
                onPressed: () => playing == f.path ? player.stop() : _play(f),
              ),
            ]),
        ],
      ]),
    );
  }
}
