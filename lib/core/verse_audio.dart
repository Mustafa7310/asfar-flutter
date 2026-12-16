import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../data/audio_sources.dart';
import '../data/downloader.dart';
import 'log.dart';

/// تشغيل الصوت في التطبيق:
/// - القرآن: تلاوة الآية بالبث.
/// - الكتاب المقدس: صوت الإصحاح كاملًا من أوله بالبث (أو من الملف المنزَّل)،
///   لا قفز إلى حدّ آية محسوب ولا قصّ، ولا صوت جهاز في أي مكان.
/// - الحديث والسنة والتقليدان: لا صوت. لا تسجيل مرخّص لها، ولا صوت جهاز.

enum VerseAudioKind { none, quran, bible }

class VerseAudioState {
  final VerseAudioKind kind;
  final String label;
  final String credit;
  final bool loading, playing;
  final String? error;
  const VerseAudioState({
    this.kind = VerseAudioKind.none,
    this.label = '',
    this.credit = '',
    this.loading = false,
    this.playing = false,
    this.error,
  });
  VerseAudioState copy({VerseAudioKind? kind, String? label, String? credit, bool? loading, bool? playing, String? error}) => VerseAudioState(
        kind: kind ?? this.kind,
        label: label ?? this.label,
        credit: credit ?? this.credit,
        loading: loading ?? this.loading,
        playing: playing ?? this.playing,
        error: error,
      );
}

class VerseAudio {
  VerseAudio._();
  static final instance = VerseAudio._();

  final _player = AudioPlayer();
  final state = ValueNotifier<VerseAudioState>(const VerseAudioState());

  BibleAudioIndex? _index;

  Future<Directory> _dir() async {
    final d = await getApplicationDocumentsDirectory();
    final dir = Directory('${d.path}/asfar_audio');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// الفهرس العام صغير ويُحفظ مرة واحدة، فقسم التنزيلات وتشغيل الإصحاح يعملان بعده
  /// بلا إنترنت في الفهرس.
  Future<BibleAudioIndex?> _ensureIndex() async {
    if (_index != null) return _index;
    try {
      final dir = await _dir();
      final f = File('${dir.path}/bible_index.json');
      if (await f.exists()) {
        final idx = BibleAudioIndex.parse(await f.readAsString());
        if (idx != null) return _index = idx;
      }
      final got = await fetchBibleAudioIndex();
      if (got.index == null) {
        state.value = state.value.copy(loading: false, playing: false, error: got.error);
        return null;
      }
      final raw = got.raw;
      if (raw != null && raw.isNotEmpty) await f.writeAsString(raw);
      return _index = got.index;
    } catch (e) {
      quietCatch(e);
      state.value = state.value.copy(loading: false, playing: false, error: 'تعذر تجهيز فهرس الصوت.');
      return null;
    }
  }

  /// يعرض فهرس الصوت لقسم التنزيلات (بلا تشغيل).
  Future<BibleAudioIndex?> index() => _ensureIndex();

  /// ملف الإصحاح المنزَّل من قسم الصوت في التنزيلات (نفس ماكينة التنزيل).
  Future<String?> _localChapter(String book, int chapter) async {
    try {
      final path = await Downloader().pathOf(audioFileName(book, chapter));
      return await File(path).exists() ? path : null;
    } catch (e) {
      quietCatch(e);
      return null;
    }
  }

  Future<void> _play({required String label, required String credit, required VerseAudioKind kind, String? url, String? path}) async {
    await stop();
    state.value = VerseAudioState(kind: kind, label: label, credit: credit, loading: true, playing: false);
    try {
      if (path != null) {
        await _player.setSourceDeviceFile(path);
      } else {
        await _player.setSourceUrl(url!);
      }
      await _player.resume();
      state.value = state.value.copy(loading: false, playing: true);
    } catch (e) {
      quietCatch(e);
      state.value = state.value.copy(loading: false, playing: false, error: 'تعذر تشغيل الصوت. تأكد من الاتصال.');
    }
  }

  /// تلاوة آية قرآنية بالبث.
  Future<void> playQuranAyah(int surah, int ayah, {bool mujawwad = false}) => _play(
        kind: VerseAudioKind.quran,
        label: 'سورة $surah — الآية $ayah',
        credit: kQuranAudioCredit,
        url: quranAyahUrl(surah, ayah, mujawwad: mujawwad),
      );

  /// صوت الإصحاح كاملًا من أوله: من الملف المنزَّل إن وُجد، وإلا بالبث.
  Future<void> playBibleChapter(String book, int chapter) async {
    if (!bibleAudioReady) {
      state.value = const VerseAudioState(error: 'صوت الكتاب المقدس غير منشور بعد.');
      return;
    }
    state.value = state.value.copy(loading: true, error: null);
    final idx = await _ensureIndex();
    if (idx == null) return;
    final c = idx.chapter(book, chapter);
    if (c == null) {
      state.value = state.value.copy(loading: false, playing: false, error: 'لا يوجد صوت لهذا الإصحاح.');
      return;
    }
    final local = await _localChapter(book, chapter);
    await _play(
      kind: VerseAudioKind.bible,
      label: 'صوت الإصحاح $chapter من $book — من أوله',
      credit: kBibleAudioCredit,
      url: local == null ? c.url : null,
      path: local,
    );
  }

  /// ملف السورة المنزَّل من قسم الصوت في التنزيلات.
  Future<String?> _localSurah(int surah) async {
    try {
      final path = await Downloader().pathOf(quranSurahFileName(surah));
      return await File(path).exists() ? path : null;
    } catch (e) {
      quietCatch(e);
      return null;
    }
  }

  /// تلاوة سورة كاملة: من الملف المنزَّل إن وُجد، وإلا بالبث من المصدر.
  Future<void> playQuranSurah(int surah, {String name = ''}) async {
    final local = await _localSurah(surah);
    await _play(
      kind: VerseAudioKind.quran,
      label: 'سورة ${name.isEmpty ? surah : name} — كاملة',
      credit: kQuranAudioCredit,
      url: local == null ? quranSurahUrl(surah) : null,
      path: local,
    );
  }

  Future<void> toggle() async {
    if (state.value.playing) {
      await _player.pause();
      state.value = state.value.copy(playing: false);
    } else {
      await _player.resume();
      state.value = state.value.copy(playing: true);
    }
  }

  Future<void> stop() async {
    try {
      await _player.stop();
    } catch (e) {
      quietCatch(e);
    }
    state.value = const VerseAudioState();
  }

  void dispose() {
    _player.dispose();
  }
}
