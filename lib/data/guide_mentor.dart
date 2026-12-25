import '../screens/abd.dart' show AbdClient, AbdConfig;
import '../screens/home_tiles.g.dart' show homeTiles;
import 'ar_normalize.dart' show arNorm;
import 'guide_data.dart';
import '../core/model_errors.dart';
import 'audio_sources.dart';

/// مُرشد الدليل: يجيب عن أسئلة التطبيق من محتوى التطبيق نفسه فقط.
///
/// لا يعرف شيئًا من ذاكرة النموذج: كل إجابة تُبنى من خريطة الشاشات، ونصوص الدليل
/// المسترجَعة للسؤال، وقوائم الإضافات والتراخيص وتغطية الصوت. وما ليس فيها يقول
/// فيه «لا أعرف» صراحةً بدل اختراع زر أو شاشة.
class GuideMentor {
  GuideMentor._();

  /// أقصى عدد مقاطع دليل تُرسل مع السؤال.
  static const maxExcerpts = 8;

  /// خريطة التطبيق: أقسام الدليل وشاشاته، بأسمائها كما تظهر للمستخدم.
  static String appMap() {
    final b = StringBuffer();
    b.writeln('أقسام دليل التطبيق (اسم الشاشة — ما فيها):');
    for (final t in guideTiles) {
      b.writeln('- ${t.title} — ${t.sub}');
    }
    b.writeln('بلاطات الشاشة الرئيسية:');
    for (final t in homeTiles) {
      b.writeln('- ${t.title} — ${t.sub}');
    }
    b.writeln('صوت الكتاب المقدس: ${kBibleAudioTranslation}. ${kBibleAudioCredit}');
    b.writeln('صفحة التراخيص والمصادر تعرض ترخيص كل مورد باسمه (${sourceRows.length} صفًّا).');
    return b.toString();
  }

  /// ترتيب مقاطع الدليل بصلتها بالسؤال: جذوع الكلمات بعد التطبيع العربي،
  /// ونيّة السؤال (كلماته كما يقولها المستخدم) ترجّح قسمه.
  static List<({String key, String section, GuideBlock block, int score})> search(String question, {int limit = maxExcerpts}) {
    final stemmed = <String>{for (final t in _terms(question)) ..._stems(t)};
    final intents = _intentSections(question);
    final out = <({String key, String section, GuideBlock block, int score})>[];
    void scan(String section, String key, List<GuideBlock> blocks) {
      // الترجيح للقسم الأول في النيّة وحده، لا لكل قسم وردت كلماته،
      // وإلا تساوى قسمان فحسمت الكلمات الحرفية بينهما.
      final byIntent = key.isNotEmpty && intents.isNotEmpty && intents.first == key;
      for (final blk in blocks) {
        final hay = arNorm('$section ${blk.t}');
        var s = byIntent ? 4 : 0;
        for (final t in stemmed) {
          if (hay.contains(t)) s += t.length >= 5 ? 3 : 2;
        }
        // عتبة دنيا: مقطع متطابق بكلمة عامة واحدة لا يكفي لبناء إجابة،
        // إلا أن تكون النيّة نفسها تدل على هذا القسم.
        if (s >= 2) out.add((key: key, section: section, block: blk, score: s));
      }
    }

    scan('ابدأ من هنا', '', guideHome);
    for (final e in guidePanels.entries) {
      final title = guideTiles.where((t) => t.key == e.key).map((t) => t.title).firstOrNull ?? e.key;
      scan(title, e.key, e.value);
    }
    out.sort((a, b) => b.score.compareTo(a.score));
    final hits = out.take(limit).toList();
    if (hits.isNotEmpty) return hits;
    // لا مطابقة حرفية: يُرسل قسم النيّة كاملًا، فلا يبقى الاسترجاع فارغًا
    // فيُضطر المرشد إلى «لا أعرف» عن شيء مذكور في الدليل.
    for (final key in intents) {
      final blocks = guidePanels[key];
      if (blocks == null || blocks.isEmpty) continue;
      final title = guideTiles.where((t) => t.key == key).map((t) => t.title).firstOrNull ?? key;
      return [for (final b in blocks.take(limit)) (key: key, section: title, block: b, score: 1)];
    }
    return const [];
  }

  /// كلمات وظيفية لا تدل على موضوع، فلا تُستخدم في الاسترجاع.
  static const _stop = {
    'كيف', 'طريقه', 'طريقة', 'اين', 'هل', 'ماذا', 'لماذا', 'متي', 'ابدا', 'اعمل',
    'اعرف', 'اريد', 'عايز', 'اقدر', 'يمكن', 'التطبيق', 'تطبيق', 'شاشه', 'شاشة',
    'زر', 'ازرار', 'من', 'علي', 'على', 'في', 'عن', 'الى', 'الي', 'مع', 'هذا', 'هذه',
    'ازاي', 'إزاي', 'ينفع', 'بتاع', 'بتاعت', 'عشان', 'علشان', 'هو', 'هي', 'انا',
  };

  /// حروف تُلصق بأول الكلمة فتُخفي أصلها: «أقارن» و«وقارن» و«بالمقارنة».
  static const _prefixes = ['وال', 'بال', 'كال', 'فال', 'ال', 'و', 'ف', 'ب', 'ك', 'ل', 'أ', 'إ', 'ا', 'ي', 'ت', 'ن', 'س'];

  /// جذوع الكلمة: الكلمة نفسها، وبلا حرف لاصق من أولها، وبلا حرف من آخرها.
  /// العربية تُصرّف الكلمة الواحدة على أوجه كثيرة («قارن، أقارن، المقارنة، مقارنة،
  /// ترجمة، ترجمتين، الترجمات»)، فالمطابقة الحرفية تفشل بلا هذا التجريد.
  static Set<String> _stems(String word) {
    final out = <String>{word};
    for (final p in _prefixes) {
      if (word.length - p.length >= 3 && word.startsWith(p)) out.add(word.substring(p.length));
    }
    for (final w in out.toList()) {
      if (w.length >= 5) {
        out.add(w.substring(0, w.length - 1));
        out.add(w.substring(0, w.length - 2));
      }
    }
    out.removeWhere((w) => w.length < 3);
    return out;
  }

  static Set<String> _terms(String q) => {
        for (final w in arNorm(q).split(RegExp(r'[^a-z0-9\u0621-\u064A]+')))
          if (w.trim().length >= 3 && !_stop.contains(w.trim())) w.trim(),
      };

  /// نيّة السؤال ← قسم الدليل: عبارات المستخدم الشائعة كما يقولها، لا كما في الدليل.
  static const _intents = <String, String>{
    'compare': 'اقارن قارن مقارنه مقارنة ترجمتين ترجمات الترجمات فرق فروق اختلاف نسخه نسخة اصدار',
    'read': 'اقرا قراءة اقرا افتح سفر اصحاح سوره تلاوة',
    'notes': 'ملاحظه ملاحظات نوتة نوتات فقاعه فقاعة نافذه نافذة اكتب دون',
    'saved': 'محفوظات محفوظه محفوظة حفظت علامه علامات',
    'downloads': 'تنزيل تحميل انزل احمل منزله اوفلاين',
    'library': 'مكتبه مكتبة كتاب كتب ملف pdf تحميل كتاب',
    'search': 'بحث ابحث دور لاقي',
    'ai': 'عبد العبراني مساعد ذكاء اسأل سؤال',
    'concepts': 'مفاهيم مفهوم خط زمني خريطه خريطة',
    'database': 'قاعده قاعدة بيانات نسخه احتياطيه احتياطية',
    'sources': 'تراخيص مصادر رخصه رخصة',
    'tools': 'اعدادات إعدادات خط مظهر لغه لغة فحص',
  };

  /// الأقسام التي تطابق نيّة السؤال، بترتيب ورود كلماتها فيه.
  static List<String> _intentSections(String q) {
    final n = arNorm(q);
    final hits = <({String key, int score})>[];
    for (final e in _intents.entries) {
      var s = 0;
      for (final w in e.value.split(' ')) {
        if (w.isEmpty) continue;
        for (final st in _stems(w)) {
          if (st.length >= 3 && n.contains(st)) {
            s += st.length >= 5 ? 3 : 2;
            break;
          }
        }
      }
      // «أنزّل كتاب» و«أبحث في الكتب»: كلمة الكتاب تُرجّح قسم المكتبة،
      // لأن التنزيل والبحث في الكتب يجريان فيها لا في تبويب التنزيلات.
      if (e.key == 'library' && RegExp(r'(كتاب|كتب|ملف|pdf)').hasMatch(n)) s += 2;
      if (s > 0) hits.add((key: e.key, score: s));
    }
    hits.sort((a, b) => b.score.compareTo(a.score));
    return [for (final h in hits) h.key];
  }

  /// مفتاح قسم الدليل الذي يطابق السؤال، لتعرض صورته مع الجواب. null = لا صورة.
  static String? sectionKeyFor(String question) {
    final hits = search(question, limit: 1);
    if (hits.isEmpty) return null;
    final k = hits.first.key;
    return shots.containsKey(k) ? k : null;
  }

  /// صور شاشات الأقسام: رسم حقيقي من التطبيق نفسه (اختبار ويدجت في CI)، لا
  /// تصميم ولا صورة جاهزة. مفتاحها مفتاح قسم الدليل.
  static const shots = <String, String>{
    'ai': 'assets/guide/shots/ai.webp',
    'bible': 'assets/guide/shots/bible.webp',
    'quran': 'assets/guide/shots/quran.webp',
    'jewish': 'assets/guide/shots/jewish.webp',
    'church': 'assets/guide/shots/church.webp',
    'notes': 'assets/guide/shots/notes.webp',
    'saved': 'assets/guide/shots/saved.webp',
    'downloads': 'assets/guide/shots/downloads.webp',
    'database': 'assets/guide/shots/database.webp',
    'concepts': 'assets/guide/shots/concepts.webp',
    'sources': 'assets/guide/shots/sources.webp',
  };

  /// نص التعليمات: قواعد صارمة + خريطة التطبيق + ما استُخرج من الدليل لهذا السؤال.
  static String systemPrompt(String question) {
    final hits = search(question);
    final excerpts = StringBuffer();
    for (final h in hits) {
      excerpts.writeln('[${
          h.block.k == 'h2' || h.block.k == 'h1' ? 'عنوان' : 'نص'
      } من قسم «${h.section}»] ${h.block.t}');
    }
    return '''
أنت مُرشد دليل تطبيق «أسفار». مهمتك أن تشرح للمستخدم كيف يستعمل التطبيق كما هو مكتوب في دليله.

قواعد لا تُخالف:
1. أجب فقط من «خريطة التطبيق» و«مقتطفات الدليل» أدناه. لا تعتمد على معرفتك العامة عن التطبيقات ولا تخمّن.
2. افهم قصد السؤال أولًا: قد يقول المستخدم الكلمة بغير لفظ الدليل («أقارن بين ترجمتين» تعني قسم مقارنة الترجمات). اربط قصده بالقسم المناسب في خريطة التطبيق، وأجب بخطواته من مقتطفاته.
3. إن لم يكن للسؤال قسم في الخريطة ولا ذكر في المقتطفات فقل بصراحة: «هذا غير مذكور في دليل التطبيق، ولا أعرف.» ثم اقترح أقرب قسم مذكور إن وُجد.
4. لا تذكر زرًّا أو شاشة أو إعدادًا لم يرد باسمه في النصوص أدناه.
5. اذكر اسم الشاشة والزر بالحرف كما وردا، وابدأ بالخطوة العملية.
6. الإجابة بالفصحى، قصيرة: من سطر إلى أربعة أسطر، بلا مقدمات ولا اعتذار.
7. لا تدّع أنك جرّبت شيئًا، ولا تعرض إجراءات على حساب المستخدم.
8. إن كان السؤال خارج التطبيق (فتوى أو تفسير نص أو رأي) فقل إن هذا خارج دليل التطبيق.

خريطة التطبيق:
${appMap()}

مقتطفات الدليل المتصلة بالسؤال:
${excerpts.isEmpty ? 'لا مقتطف مطابق.' : excerpts.toString()}
''';
  }

  /// سؤال واحد مع سجل المحادثة القصير (يبقى في الذاكرة، ولا يدخل سجل العبد).
  static Future<String> ask(String question, List<Map<String, dynamic>> history) async {
    final cfg = await AbdConfig.load();
    final err = AbdClient.configError(cfg);
    // بلا مفتاح مضبوط: لا نحاول نداءً يفشل أصلًا؛ الجواب من الفهرس المحلي.
    if (err != null) return '${ModelErrors.offlineLine(null)}\n\n${localAnswer(question)}';
    final wire = <Map<String, dynamic>>[
      for (final m in history) {'role': m['role'], 'content': m['content']},
      {'role': 'user', 'content': question},
    ];
    try {
      return await AbdClient.complete(cfg, systemPrompt(question), wire);
    } catch (e) {
      // التفاصيل التقنية في السجل وحده، والمستخدم يرى ملخصًا من الدليل.
      await ModelErrors.log('guide', e, key: cfg.key);
      return '${ModelErrors.offlineLine(e)}\n\n${localAnswer(question)}';
    }
  }

  /// جواب من فهرس الدليل المحلي وحده: عنوان القسم ثم مقاطعه، بلا نموذج.
  static String localAnswer(String question, {int limit = 5}) {
    final hits = search(question, limit: limit);
    if (hits.isEmpty) {
      return 'لم أجد في دليل التطبيق مقطعًا مطابقًا لسؤالك. جرّب كلمات أخرى، أو افتح صفحة القسم من قائمة الدليل.';
    }
    final subs = {for (final t in guideTiles) t.sub};
    final b = StringBuffer();
    String? last;
    for (final h in hits) {
      final t = h.block.t.trim();
      // العناوين وعناوين الأقسام ليست خطوات: تُطبع كاسم قسم مرة واحدة فقط.
      if (t.isEmpty || h.block.k.startsWith('h') || (h.block.k == 'p' && subs.contains(t))) continue;
      final title = guideTiles.where((x) => x.key == h.key).map((x) => x.title).firstOrNull ?? h.key;
      if (title != last) {
        if (last != null) b.writeln();
        b.writeln('$title:');
        last = title;
      }
      b.writeln(h.block.k == 'li' ? '• $t' : t);
    }
    if (b.isEmpty) {
      return 'لم أجد في دليل التطبيق مقطعًا مطابقًا لسؤالك. جرّب كلمات أخرى، أو افتح صفحة القسم من قائمة الدليل.';
    }
    return b.toString().trimRight();
  }
}
