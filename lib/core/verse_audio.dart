import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';

import '../data/audio_sources.dart';
import 'log.dart';

/// تشغيل الصوت في التطبيق:
/// - القرآن: تلاوة الآية بالبث.
/// - الكتاب المقدس: صوت الإصحاح كاملًا من أوله بالبث (أو من الملف المنزَّل)،
///   وقراءة الآية نفسها بجهاز المستخدم موسومة «تجريبي». لا قفز إلى حدّ آية محسوب.
/// - الحديث والسنة والتقليدان: قراءة بجهاز المستخدم، «تجريبي».

enum VerseAudioKind { none, quran, bible, tts }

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
  final _tts = FlutterTts();
  final state = ValueNotifier<VerseAudioState>(const VerseAudioState());

  BibleAudioIndex? _index;
  Timer? _ttsTimer;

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

  Future<String?> _localChapter(String book, int chapter) async {
    try {
      final dir = await _dir();
      final f = File('${dir.path}/${book}_$chapter.mp3');
      return await f.exists() ? f.path : null;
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
      state.value = const VerseAudioState(error: 'صوت الكتاب المقدس لسه مش منشور.');
      return;
    }
    state.value = state.value.copy(loading: true, error: null);
    final idx = await _ensureIndex();
    if (idx == null) return;
    final c = idx.chapter(book, chapter);
    if (c == null) {
      state.value = state.value.copy(loading: false, playing: false, error: 'مفيش صوت للإصحاح ده.');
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

  /// قراءة نص بجهاز المستخدم (آية من الكتاب المقدس، حديث، سنة، تقليد).
  /// موسومة «تجريبي» لأنها صوت الجهاز لا تسجيلًا.
  Future<void> speak(String text, {String label = 'قراءة صوتية'}) async {
    final t = text.trim();
    if (t.isEmpty) {
      state.value = const VerseAudioState(error: 'مفيش نص للقراءة.');
      return;
    }
    await stop();
    state.value = VerseAudioState(kind: VerseAudioKind.tts, label: '$label — تجريبي', credit: 'قراءة بجهازك، بلا إنترنت وبلا تنزيل.', loading: true);
    try {
      await _tts.setLanguage('ar-SA');
      await _tts.setSpeechRate(.45);
      await _tts.awaitSpeakCompletion(true);
      state.value = state.value.copy(loading: false, playing: true);
      await _tts.speak(t);
      state.value = state.value.copy(playing: false);
    } catch (e) {
      quietCatch(e);
      state.value = state.value.copy(loading: false, playing: false, error: 'القراءة الصوتية غير متاحة على هذا الجهاز.');
    }
  }

  Future<void> toggle() async {
    if (state.value.kind == VerseAudioKind.tts) {
      await stop();
      return;
    }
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
      await _tts.stop();
    } catch (e) {
      quietCatch(e);
    }
    state.value = const VerseAudioState();
  }

  void dispose() {
    _ttsTimer?.cancel();
    _player.dispose();
  }
}
