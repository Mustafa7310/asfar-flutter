import '../screens/abd.dart' show AbdClient, AbdConfig;
import '../screens/home_tiles.g.dart' show homeTiles;
import 'ar_normalize.dart' show arNorm;
import 'guide_data.dart';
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

  /// ترتيب مقاطع الدليل بصلتها بالسؤال (تقاطع كلمات بعد التطبيع العربي).
  static List<({String section, GuideBlock block, int score})> search(String question, {int limit = maxExcerpts}) {
    final terms = _terms(question);
    if (terms.isEmpty) return const [];
    final out = <({String section, GuideBlock block, int score})>[];
    void scan(String section, List<GuideBlock> blocks) {
      for (final blk in blocks) {
        final hay = arNorm('$section ${blk.t}');
        var s = 0;
        for (final t in terms) {
          if (t.length < 3) continue;
          if (hay.contains(t)) s += t.length >= 5 ? 3 : 2;
        }
        // عتبة دنيا: مقطع متطابق بكلمة عامة واحدة لا يكفي لبناء إجابة.
        if (s >= 2) out.add((section: section, block: blk, score: s));
      }
    }

    scan('ابدأ من هنا', guideHome);
    for (final e in guidePanels.entries) {
      final title = guideTiles.where((t) => t.key == e.key).map((t) => t.title).firstOrNull ?? e.key;
      scan(title, e.value);
    }
    out.sort((a, b) => b.score.compareTo(a.score));
    return out.take(limit).toList();
  }

  /// كلمات وظيفية لا تدل على موضوع، فلا تُستخدم في الاسترجاع.
  static const _stop = {
    'كيف', 'طريقه', 'طريقة', 'اين', 'هل', 'ماذا', 'لماذا', 'متي', 'ابدا', 'اعمل',
    'اعرف', 'اريد', 'عايز', 'اقدر', 'يمكن', 'التطبيق', 'تطبيق', 'شاشه', 'شاشة',
    'زر', 'ازرار', 'من', 'علي', 'على', 'في', 'عن', 'الى', 'الي', 'مع', 'هذا', 'هذه',
  };

  static Set<String> _terms(String q) => {
        for (final w in arNorm(q).split(RegExp(r'[^a-z0-9\u0621-\u064A]+')))
          if (w.trim().length >= 4 && !_stop.contains(w.trim())) w.trim(),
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
2. إن لم يكن الجواب فيهما فقل بصراحة: «هذا غير مذكور في دليل التطبيق، ولا أعرف.» ثم اقترح أقرب قسم مذكور إن وُجد.
3. لا تذكر زرًّا أو شاشة أو إعدادًا لم يرد باسمه في النصوص أدناه.
4. اذكر اسم الشاشة والزر بالحرف كما وردا، وابدأ بالخطوة العملية.
5. الإجابة بالفصحى، قصيرة: من سطر إلى أربعة أسطر، بلا مقدمات ولا اعتذار.
6. لا تدّع أنك جرّبت شيئًا، ولا تعرض إجراءات على حساب المستخدم.
7. إن كان السؤال خارج التطبيق (فتوى أو تفسير نص أو رأي) فقل إن هذا خارج دليل التطبيق.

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
    if (err != null) return 'لا يمكن السؤال الآن: $err اضبط النموذج من إعدادات العبد العبراني.';
    final wire = <Map<String, dynamic>>[
      for (final m in history) {'role': m['role'], 'content': m['content']},
      {'role': 'user', 'content': question},
    ];
    return AbdClient.complete(cfg, systemPrompt(question), wire);
  }
}
