import 'package:flutter_test/flutter_test.dart';

import 'package:asfar/data/lexical.dart';

/// دوال البطاقة اللغوية الصرفة: تسميات الصرف العربية، مفاتيح الحزم، وفهرس المفردات.
void main() {
  test('الصرف العربي: اسم معرفة مجرور بلا رموز إنجليزية ولا أسطر فارغة', () {
    final s = LexicalService.arabicMorphQuran(const {
      'pos': 'noun', 'prc3': '0', 'prc2': '0', 'prc1': 'bi_prep', 'prc0': 'Al_det',
      'per': 'na', 'asp': 'na', 'vox': 'na', 'mod': 'na', 'form_gen': 'm', 'gen': 'm',
      'form_num': 's', 'num': 's', 'stt': 'd', 'cas': 'g', 'enc0': '0', 'enc1': '0',
      'stem': 'بِسْمِ', 'rat': 'i', 'lex': 'ٱِسْم',
    });
    expect(s, contains('اسم'));
    expect(s, contains('معرفة'));
    expect(s, contains('مجرور'));
    expect(s, contains('باء الجر'));
    expect(s, contains('أداة التعريف'));
    expect(s, isNot(contains('na')));
    expect(s, isNot(contains('= 0')));
    expect(s, isNot(contains('per = ')));
  });

  test('الصرف العربي: فعل ماض معلوم غائب جمع', () {
    final s = LexicalService.arabicMorphQuran(const {
      'pos': 'verb', 'asp': 'p', 'vox': 'a', 'mod': 'i', 'per': '3', 'gen': 'm', 'num': 'p',
      'stt': 'na', 'cas': 'na', 'prc0': '0', 'prc1': '0', 'prc2': 'wa_conj', 'prc3': '0',
      'enc0': '3mp_dobj', 'enc1': '0', 'lex': 'خلق', 'stem': 'خَلَقَ',
    });
    expect(s, contains('فعل'));
    expect(s, contains('ماضٍ'));
    expect(s, contains('معلوم'));
    expect(s, contains('غائب مذكر جمع'));
    expect(s, contains('واو العطف'));
    expect(s, contains('مفعول به'));
    expect(s, isNot(contains('na')));
  });

  test('مفتاح TIPNR بأربع خانات', () {
    expect(LexicalService.tipnrKey('H175'), 'i:H0175');
    expect(LexicalService.tipnrKey('H0175'), 'i:H0175');
    expect(LexicalService.tipnrKey('G3056'), 'i:G3056');
  });

  test('مفتاح الجذر يجمع صور الجذر الواحد', () {
    expect(LexicalService.rootKey('س.م.ي'), LexicalService.rootKey('سما'));
    expect(LexicalService.rootKey('ب.ب.ل'), LexicalService.rootKey('بل'));
    expect(LexicalService.rootKey('ر.ح.م'), LexicalService.rootKey('رحم'));
    expect(LexicalService.rootKey('س.م.ي'), isNot(LexicalService.rootKey('ر.ح.م')));
  });

  test('فهرس المفردات: مطابقة الجذر ثم المادة', () {
    final pack = <String, dynamic>{
      'entries': [
        {'h': 'سما', 't': 'سماء كل شيء: أعلاه.'},
        {'h': 'رحم', 't': 'الرحم والرحمة.'},
      ],
      'keys': {
        LexicalService.rootKey('سما'): [0],
        LexicalService.rootKey('رحم'): [1],
      },
    };
    final a = LexicalService.mufradatPick(pack, 'س.م.ي');
    expect(a, isNotNull);
    expect(a!.$1, 'سما');
    expect(a.$3, isTrue);
    final b = LexicalService.mufradatPick(pack, 'ر.ح.م');
    expect(b!.$1, 'رحم');
    expect(b.$3, isTrue);
    expect(LexicalService.mufradatPick(pack, 'ع.ل.م'), isNull);
  });

  test('الترجمة العربية غير الموسومة تُعلن نفسها بدل مادة مخمّنة', () async {
    final e = await LexicalService.inspect(
      word: 'الكلمة',
      language: 'ar',
      label: 'التكوين ١ : ١',
      context: 'في البدء',
      section: 'bible',
      versionApi: 'arb_gna',
    );
    expect(e.untaggedTranslation, isTrue);
    expect(e.strongIds, isEmpty);
    expect(e.meaning, isNot(contains('جذر')));
  });
}
