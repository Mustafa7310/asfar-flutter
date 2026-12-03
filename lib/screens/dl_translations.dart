import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/dl_catalog.dart';
import '../data/dl_service.dart';
import '../data/downloader.dart' show dlErrorText;
import '../data/quran_repo.dart' show arabicDigits;
import '../data/translation_store.dart';
import 'dl_ui.dart';

/// Downloads tab "الترجمات": the page's grouped accordion of all Bible translations
/// (static catalog + live HelloAO editions), with download/stop/delete per card.
class TranslationsDownloadsTab extends StatefulWidget {
  const TranslationsDownloadsTab({super.key});
  @override
  State<TranslationsDownloadsTab> createState() => _TranslationsDownloadsTabState();
}

class _TranslationsDownloadsTabState extends State<TranslationsDownloadsTab> {
  /// Cards shown per group before the page's «عرض المزيد» button (measured on the live page).
  static const limit = 24;

  List<DlVersion>? versions;
  Set<String> downloaded = {};
  Set<String> completeIds = {};
  Map<String, int> sizes = {};
  final open = <String>{};
  final more = <String>{};
  String q = '';
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
    TranslationDownloader.progress.addListener(_onProgress);
    TranslationDownloader.errors.addListener(_onProgress);
  }

  @override
  void dispose() {
    TranslationDownloader.progress.removeListener(_onProgress);
    TranslationDownloader.errors.removeListener(_onProgress);
    super.dispose();
  }

  void _onProgress() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    try {
      final v = await DlCatalogService.all();
      final ids = await TranslationStore.downloadedIds();
      final comp = <String>{};
      final sz = <String, int>{};
      for (final id in ids) {
        if (await TranslationStore.isComplete(id)) comp.add(id);
        final rec = await TranslationStore.record(id);
        if (rec != null) sz[id] = rec.toString().length;
      }
      if (mounted) setState(() { versions = v; downloaded = ids; completeIds = comp; sizes = sz; });
    } catch (e) {
      if (mounted) setState(() => error = 'تعذر تحميل قائمة الترجمات: ${dlErrorText(e)}');
    }
  }

  /// The page's formatAsfarBytes: Arabic digits, ٫ separator, ك.ب under a megabyte.
  static String fmtBytes(int n) {
    final mb = n >= 1048576;
    const en = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
    const ar = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
    var v = (mb ? n / 1048576 : n / 1024).toStringAsFixed(1).replaceAll('.', '٫');
    for (var i = 0; i < 10; i++) { v = v.replaceAll(en[i], ar[i]); }
    return '$v ${mb ? 'م.ب' : 'ك.ب'}';
  }

  String _coverage(DlVersion v) {
    if (v.ntOnly) return 'العهد الجديد فقط';
    if (v.bundle != null && v.bundle!.books > 0 && v.bundle!.books < 66) return '٤٤ سفرًا منشورًا';
    if (v.bundle != null || v.source == 'beblia') return 'الكتاب كاملًا';
    return 'التغطية حسب الكتالوج';
  }

  String _size(DlVersion v) {
    if (v.bundle != null && v.bundle!.bytes > 0) return 'تنزيل المصدر: ${fmtBytes(v.bundle!.bytes)} · الحجم المحفوظ يختلف بعد التحويل';
    if (v.source == 'beblia') return 'الحجم المتوقع: ≈٢٫٥ م.ب';
    return 'حجم تقديري غير متاح قبل أخذ عينة من الفصول.';
  }

  Future<void> _download(DlVersion v) async {
    try {
      await TranslationDownloader.download(v);
    } catch (e) {
      // The reason is stored by TranslationDownloader.errors and shown on the card.
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('تعذر التنزيل: ${dlErrorText(e)}', textDirection: TextDirection.rtl)));
      }
    }
    _load();
  }

  Future<void> _delete(DlVersion v) async {
    await TranslationStore.delete(v.id);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (error != null) return Padding(padding: EdgeInsets.all(24), child: Text(error!, style: TextStyle(color: AsfarPalette.muted)));
    final vs = versions;
    if (vs == null) return Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: AsfarPalette.accent)));
    // The page's VERSION_GROUPS order: fixed language groups first, then any
    // extra group (e.g. الهندية/الصينية/الإيطالية/الروسية) appended in catalog order.
    const fixedOrder = ['العربية', 'اللهجات العربية', 'الإنجليزية', 'الفرنسية', 'الألمانية', 'اليونانية', 'العبرية', 'اللاتينية', 'السريانية', 'المخطوطات'];
    final found = <String>[];
    for (final v in vs) {
      if (!found.contains(v.group)) found.add(v.group);
    }
    for (final p in dlPlaceholders) {
      if (!found.contains(p.group)) found.add(p.group);
    }
    final groups = [for (final g in fixedOrder) if (found.contains(g)) g, for (final g in found) if (!fixedOrder.contains(g)) g];
    final prog = TranslationDownloader.progress.value;
    var anyVisible = false;
    final groupWidgets = <Widget>[
      for (final g in groups)
        Builder(builder: (context) {
          final items = vs.where((v) => v.group == g && (q.isEmpty || '${v.name} ${v.group} ${v.id} ${dlKindLabels[v.kind] ?? ''}'.toLowerCase().contains(q))).toList()
            ..sort((a, b) => a.name.compareTo(b.name));
          final phs = dlPlaceholders.where((p) => p.group == g && (q.isEmpty || '${p.name} ${dlKindLabels[p.kind] ?? p.kind} ${p.reason}'.toLowerCase().contains(q))).toList();
          if (items.isEmpty && phs.isEmpty) return const SizedBox.shrink();
          anyVisible = true;
          final isOpen = open.contains(g) || q.isNotEmpty;
          final showAll = more.contains(g) || q.isNotEmpty;
          final shownItems = showAll ? items : items.take(limit).toList();
          final shownPhs = showAll ? phs : phs.take(shownItems.length >= limit ? 0 : limit - shownItems.length).toList();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DlGroupHead(
              title: g,
              count: '${arabicDigits(items.length + phs.length)} ترجمة',
              open: isOpen,
              onToggle: () => setState(() => open.contains(g) ? open.remove(g) : open.add(g)),
            ),
            if (isOpen)
              DlGroupBody([
                for (final v in shownItems) _card(v, prog[v.id]),
                for (final p in shownPhs) _ph(p),
                if (!showAll && items.length + phs.length > limit)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: DlBtn('عرض المزيد', onTap: () => setState(() => more.add(g))),
                    ),
                  ),
              ]),
          ]);
        }),
    ];
    return DlColumn([
      DlIntro('تنزيلات الترجمات', [
        dlPara('نزّل الترجمة كاملة مرة واحدة. بعد اكتمال التنزيل ستظهر في المقارنة والقراءة وإعدادات البحث، وستُقرأ النصوص من ذاكرة الجهاز بدل طلبها من الإنترنت مع كل تغيير.', size: 14, lh: 22.4),
        dlBadges([
          dlBadge('كل الترجمات: ${arabicDigits(vs.length)}'),
          dlBadge('تم تنزيلها: ${arabicDigits(downloaded.length)}', accent: true),
        ]),
        if (DlCatalogService.liveError != null) dlLine('${DlCatalogService.liveError} — تُعرض الترجمات المدمجة فقط.'),
        DlInput('ابحث عن ترجمة أو لغة...', (v) => setState(() => q = v.trim().toLowerCase())),
      ], titleWeight: 700),
      ...groupWidgets,
      if (!anyVisible)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: dlCardDeco(),
          child: Text('لا توجد نتائج.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AsfarPalette.muted)),
        ),
    ]);
  }

  Widget _card(DlVersion v, DlProgress? p) {
    final isDl = downloaded.contains(v.id);
    final isComplete = completeIds.contains(v.id);
    final busy = p != null;
    final err = TranslationDownloader.errors.value[v.id];
    final incomplete = isDl && !isComplete;
    final note = '${v.note ?? ''}${v.id == 'BEBLIA_2018' ? ' • النص الرقمي يتضمن الأسفار القانونية الثانية، وتطبيق أسفار يعرض الأسفار الـ 66 حاليًا' : ''}${const {'eng_nna', 'eng_our', 'eng_nmv', 'eng_ojb'}.contains(v.id) ? ' • تحتوي شروحًا مدمجة' : ''}';
    return DlCard(
      pad: const EdgeInsets.all(12),
      lineGap: 4,
      actionsAlign: AlignmentDirectional.centerStart,
      title: [
        TextSpan(text: v.name),
        dlTagSpan(dlKindLabels[v.kind] ?? 'ترجمة'),
        WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: const EdgeInsetsDirectional.only(start: 4), child: dlBadge(_coverage(v)))),
      ],
      lines: [
        dlLine(note),
        if (err != null && !busy)
          Text('تعذر التنزيل: $err', style: TextStyle(fontSize: 12.5, height: 1.65, color: Colors.red.shade400)),
        if (busy) ...[
          dlProgress(p.total > 0 ? p.done / p.total : null),
          dlLine(p.total > 0 ? '${arabicDigits((p.done * 100 / p.total).floor())}٪ · ${arabicDigits(p.done)} / ${arabicDigits(p.total)} إصحاح — ${p.message.isEmpty ? 'جارٍ التنزيل' : p.message}' : (p.message.isEmpty ? 'جارٍ التنزيل' : p.message)),
        ] else if (isComplete) ...[
          Text('✓ محفوظة على هذا الجهاز', style: TextStyle(fontSize: 12.5, height: 1.65, color: AsfarPalette.accentText)),
          dlLine(sizes.containsKey(v.id) ? 'الحجم الفعلي: ${fmtBytes(sizes[v.id]!)}' : 'الحجم الفعلي يُحسب…'),
        ] else if (incomplete) ...[
          dlLine('غير مكتملة — يمكن استكمال التنزيل من حيث توقف.'),
          dlLine(sizes.containsKey(v.id) ? 'المحفوظ حتى الآن: ${fmtBytes(sizes[v.id]!)} · الإجمالي المتوقع يتحدد أثناء التنزيل' : 'الحجم المحفوظ يُحسب…'),
        ] else
          dlLine(_size(v)),
      ],
      actions: [
        if (busy)
          DlBtn('إيقاف', fontSize: 12.5, onTap: () => TranslationDownloader.cancel(v.id))
        else if (isComplete)
          DlBtn('حذف', fontSize: 12.5, onTap: () => _delete(v))
        else
          DlBtn(incomplete ? 'استكمال التنزيل' : 'تنزيل الترجمة كاملة', accent: true, icon: !incomplete, fontSize: 12.5, onTap: () => _download(v)),
      ],
    );
  }

  /// The page's .asfar-card-unavailable: one row, text on one side, the badge on the other.
  Widget _ph(DlPlaceholder p) => Opacity(
        opacity: .55,
        child: Container(
          padding: const EdgeInsets.all(12.8),
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AsfarPalette.border)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(TextSpan(children: [TextSpan(text: p.name), dlTagSpan(dlKindLabels[p.kind] ?? 'ترجمة')]),
                    style: TextStyle(fontSize: 15, height: 1.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                const SizedBox(height: 4),
                dlLine(p.reason),
              ]),
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Text('غير متوفرة حالياً', style: TextStyle(fontSize: 12.5, height: 1.65, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
            ),
          ]),
        ),
      );
}
