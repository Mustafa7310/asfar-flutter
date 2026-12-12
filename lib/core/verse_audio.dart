import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';

import '../data/audio_sources.dart';
import 'log.dart';

/// تشغيل الصوت في التطبيق: القرآن آية آية بالبث، والكتاب المقدس سفرًا كاملًا
/// مع الانتقال إلى موضع الآية من ملف التوقيتات، وTTS الجهاز لحديث والسنة والتقليدين.
/// البث أولًا: لا يُنزَّل شيء للتشغيل، والتنزيل للسفر كاملًا اختياري من التنزيلات.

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

  final _timings = <String, BibleTimings>{};
  StreamSubscription<Duration>? _pos;
  Timer? _ttsTimer;
  double? _stopAt;

  /// مجلد تخزين توقيتات السفر (والصوت لو نُزّل). توقيتات السفر صغيرة (كيلوبايتات)
  /// فتُحفظ مرة واحدة ويشتغل السفر بعدها بلا إنترنت في التوقيتات.
  Future<Directory> _dir() async {
    final d = await getApplicationDocumentsDirectory();
    final dir = Directory('${d.path}/asfar_audio');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<BibleTimings?> _timingsFor(String book) async {
    final cached = _timings[book];
    if (cached != null) return cached;
    try {
      final dir = await _dir();
      final f = File('${dir.path}/timings_$book.json');
      if (await f.exists()) {
        final t = BibleTimings.parse(await f.readAsString());
        if (t != null) return _timings[book] = t;
      }
      final got = await fetchBibleTimings(book);
      if (got.timings == null) {
        state.value = state.value.copy(loading: false, playing: false, error: got.error);
        return null;
      }
      final raw = got.raw;
      if (raw != null && raw.isNotEmpty) await f.writeAsString(raw);
      return _timings[book] = got.timings!;
    } catch (e) {
      quietCatch(e);
      state.value = state.value.copy(loading: false, playing: false, error: 'تعذر تجهيز توقيتات السفر.');
      return null;
    }
  }

  void _watch(double? stopAt) {
    _pos?.cancel();
    _stopAt = stopAt;
    _pos = _player.onPositionChanged.listen((p) {
      final s = _stopAt;
      if (s != null && p.inMilliseconds / 1000 >= s) {
        _player.pause();
        state.value = state.value.copy(playing: false);
      }
    });
  }

  Future<void> _play({required String label, required String credit, required VerseAudioKind kind, String? url, String? path, Duration? at, double? stopAt}) async {
    await stop();
    state.value = VerseAudioState(kind: kind, label: label, credit: credit, loading: true, playing: false);
    try {
      if (path != null) {
        await _player.setSourceDeviceFile(path);
      } else {
        await _player.setSourceUrl(url!);
      }
      if (at != null) await _player.seek(at);
      _watch(stopAt);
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

  /// آية من الكتاب المقدس: يبث ملف السفر من موضع الآية إلى نهايتها.
  Future<void> playBibleVerse(String book, int chapter, int verse) async {
    if (!bibleAudioReady) {
      state.value = const VerseAudioState(error: 'صوت الكتاب المقدس لسه مش منشور.');
      return;
    }
    state.value = state.value.copy(loading: true, error: null);
    final t = await _timingsFor(book);
    if (t == null) return;
    final sp = t.span(chapter, verse);
    if (sp == null) {
      state.value = state.value.copy(loading: false, playing: false, error: 'مفيش توقيت للآية دي في السفر.');
      return;
    }
    final local = await _downloaded(book);
    await _play(
      kind: VerseAudioKind.bible,
      label: '$book $chapter:$verse',
      credit: kBibleAudioCredit,
      url: local == null ? t.audioUrl : null,
      path: local,
      at: sp.startAt,
      stopAt: sp.end,
    );
  }

  /// صوت السفر كاملًا من أوله.
  Future<void> playBibleBook(String book) async {
    if (!bibleAudioReady) {
      state.value = const VerseAudioState(error: 'صوت الكتاب المقدس لسه مش منشور.');
      return;
    }
    final t = await _timingsFor(book);
    if (t == null) return;
    final local = await _downloaded(book);
    await _play(kind: VerseAudioKind.bible, label: '$book — السفر كاملًا', credit: kBibleAudioCredit, url: local == null ? t.audioUrl : null, path: local);
  }

  /// قراءة صوتية بجهاز المستخدم (حديث، سنة، تقليد يهودي/كنسي). تُوسم «تجريبي».
  Future<void> speak(String text, {String label = 'قراءة صوتية'}) async {
    await stop();
    state.value = VerseAudioState(kind: VerseAudioKind.tts, label: '$label — تجريبي', credit: 'قراءة بجهازك، بلا إنترنت وبلا تنزيل.', loading: true);
    try {
      await _tts.setLanguage('ar-SA');
      await _tts.setSpeechRate(.45);
      await _tts.awaitSpeakCompletion(true);
      state.value = state.value.copy(loading: false, playing: true);
      await _tts.speak(text);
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
    _pos?.cancel();
    _pos = null;
    _stopAt = null;
    try {
      await _player.stop();
      await _tts.stop();
    } catch (e) {
      quietCatch(e);
    }
    state.value = const VerseAudioState();
  }

  /// ملف السفر المنزَّل إن وُجد (التنزيل اختياري من تبويب التنزيلات).
  Future<String?> _downloaded(String book) async {
    try {
      final dir = await _dir();
      final f = File('${dir.path}/$book.mp3');
      return await f.exists() ? f.path : null;
    } catch (e) {
      quietCatch(e);
      return null;
    }
  }

  void dispose() {
    _pos?.cancel();
    _ttsTimer?.cancel();
    _player.dispose();
  }
}
