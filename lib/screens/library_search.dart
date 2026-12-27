import 'package:flutter/material.dart';

import '../core/log.dart';
import '../core/theme.dart';
import '../data/library_index.dart';
import '../data/library_search.dart';
import '../data/search_index/book_text.dart';
import '../data/search_index/index_manifest.dart';
import '../data/search_index/index_store.dart';

/// خانة البحث داخل الكتب في صفحة «كتبي» الرئيسية: شريط يُضغط فيفتح شاشة النتائج.
class LibrarySearchBar extends StatelessWidget {
  final VoidCallback onTap;
  const LibrarySearchBar({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'البحث داخل الكتب',
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: AsfarPalette.inset,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AsfarPalette.border),
            ),
            child: Row(children: [
              Icon(Icons.search, size: 20, color: AsfarPalette.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Text('ابحث داخل كتب المكتبة',
                    style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
              ),
            ]),
          ),
        ),
      );
}

/// شاشة نتائج البحث داخل الكتب.
class LibrarySearchScreen extends StatefulWidget {
  final LibrarySearchService? service;
  final void Function(LibrarySearchHit hit) onOpen;
  final String initialQuery;
  const LibrarySearchScreen({super.key, this.service, required this.onOpen, this.initialQuery = ''});

  @override
  State<LibrarySearchScreen> createState() => _LibrarySearchScreenState();
}

class _LibrarySearchScreenState extends State<LibrarySearchScreen> {
  LibrarySearchService? svc;
  late final TextEditingController ctrl = TextEditingController(text: widget.initialQuery);

  /// حالات فهرس البحث: غير منزّل / جارٍ التنزيل / جاهز.
  IndexManifest? manifest;
  IndexProgress? prog;
  bool preparing = false;
  bool cancelling = false;
  String? prepError;

  LibrarySearchFilter filter = const LibrarySearchFilter();
  List<String> libs = const [], authors = const [];
  List<LibrarySearchHit> hits = const [];

  bool loading = false;
  String? error;
  String submitted = '';
  int seq = 0;

  @override
  void initState() {
    super.initState();
    // البحث يعمل من أول لحظة: الفهرس المنزَّل إن وُجد، وإلا الفهرس الأونلاين.
    svc = widget.service ?? LibrarySearch.current;
    if (widget.initialQuery.trim().length >= 2) _run(widget.initialQuery);
    _boot();
  }

  /// يفتح الفهرس إن كان منزّلًا، وإلا يجهّز بطاقة التنزيل بحجمها.
  Future<void> _boot() async {
    IndexManifest? m;
    try {
      m = await IndexStore.manifest();
    } catch (e) {
      quietCatch(e);
      m = null;
    }
    if (!mounted) return;
    var complete = false;
    if (m != null) {
      try {
        complete = await IndexStore.isComplete(m);
      } catch (e) {
        quietCatch(e);
      }
    }
    if (m != null && complete) {
      final ready = m;
      setState(() {
        manifest = ready;
        svc = LibraryIndexService(manifest: ready);
        LibrarySearch.service = svc;
      });
      _loadFilters();
      return;
    }
    setState(() => manifest = m);
    _loadFilters();
  }

  /// تنزيل الفهرس: يبدأ بضغطة المستخدم، ويستمر في الخلفية، وقابل للاستئناف.
  Future<void> _download() async {
    if (preparing) return;
    setState(() {
      preparing = true;
      prepError = null;
      cancelling = false;
    });
    var m = manifest ?? await IndexStore.manifest(refresh: manifest == null);
    if (m == null) {
      if (mounted) setState(() { preparing = false; prepError = 'تعذّر جلب قائمة ملفات الفهرس. تحقق من الاتصال.'; });
      return;
    }
    manifest = m;
    // «يفضّل الواي فاي»: على بيانات الجوال نسأل قبل أن نبدأ.
    final onWifi = await IndexStore.onWifi();
    if (onWifi == false && mounted) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AsfarPalette.bg,
          title: Text('أنت على بيانات الجوال',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
          content: Text('فهرس البحث ${sizeText(m.downloadBytes)}. يُفضَّل الواي فاي. أتريد التنزيل الآن؟',
              style: TextStyle(fontSize: 13, height: 1.8, color: AsfarPalette.muted)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ليس الآن')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('نزّل على بياناتي')),
          ],
        ),
      );
      if (go != true) {
        if (mounted) setState(() => preparing = false);
        return;
      }
    }
    final ok = await IndexStore.downloadAll(
      m,
      onProgress: (p) {
        if (mounted) setState(() => prog = p);
      },
      cancelled: () => cancelling,
    );
    if (!mounted) return;
    if (ok) {
      final idx = LibraryIndexService(manifest: m);
      setState(() {
        preparing = false;
        svc = idx;
        prog = null;
      });
      LibrarySearch.service = idx;
      _loadFilters();
      if (ctrl.text.trim().length >= 2) _run(ctrl.text);
    } else {
      setState(() {
        preparing = false;
        prepError = cancelling ? 'توقف التنزيل. اضغط «متابعة التنزيل» ليُكمل من حيث وقف.' : 'انقطع التنزيل. اضغط «متابعة التنزيل» ليُكمل من حيث وقف.';
      });
    }
  }

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  Future<void> _loadFilters() async {
    final s0 = svc;
    if (s0 == null) return;
    try {
      final l = await s0.libraries();
      final a = await s0.authors();
      if (mounted) setState(() { libs = l; authors = a; });
    } catch (e) {
      // الفلتر اختياري: فشله لا يُفشل البحث.
      quietCatch(e);
    }
  }

  Future<void> _run(String raw) async {
    final q = raw.trim();
    if (q.length < 2) return;
    final my = ++seq;
    final s0 = svc;
    if (s0 == null) {
      setState(() { error = 'فهرس البحث غير منزّل بعد.'; hits = const []; submitted = q; });
      return;
    }
    setState(() { loading = true; error = null; submitted = q; });
    try {
      final r = await s0.search(q, filter: filter);
      if (!mounted || my != seq) return;
      setState(() { hits = r; loading = false; });
    } on LibrarySearchException catch (e) {
      if (!mounted || my != seq) return;
      setState(() { error = e.message; hits = const []; loading = false; });
    } catch (e) {
      quietCatch(e);
      if (!mounted || my != seq) return;
      setState(() { error = 'تعذّر إتمام البحث. تحقق من الاتصال ثم أعد المحاولة.'; hits = const []; loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AsfarPalette.bg,
      appBar: AppBar(
        backgroundColor: AsfarPalette.bg,
        elevation: 0,
        iconTheme: IconThemeData(color: AsfarPalette.text),
        title: Text('البحث داخل الكتب',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        actions: [
          if (svc != null && widget.service == null)
            IconButton(
              tooltip: 'حذف فهرس البحث',
              icon: Icon(Icons.delete_outline, size: 20, color: AsfarPalette.muted),
              onPressed: _deleteIndex,
            ),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: _field(),
        ),
        _filters(),
        Expanded(child: _body()),
      ]),
    );
  }

  Widget _field() => TextField(
        controller: ctrl,
        autofocus: widget.initialQuery.isEmpty,
        textInputAction: TextInputAction.search,
        onSubmitted: _run,
        style: TextStyle(fontSize: 13.5, color: AsfarPalette.text),
        decoration: InputDecoration(
          hintText: 'كلمة أو عبارة داخل الكتب',
          hintStyle: TextStyle(fontSize: 13, color: AsfarPalette.muted),
          prefixIcon: Icon(Icons.search, size: 20, color: AsfarPalette.muted),
          suffixIcon: IconButton(
            icon: Icon(Icons.arrow_back, size: 20, color: AsfarPalette.muted),
            tooltip: 'بحث',
            onPressed: () => _run(ctrl.text),
          ),
          isDense: true,
          filled: true,
          fillColor: AsfarPalette.inset,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide(color: AsfarPalette.border)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide(color: AsfarPalette.border)),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(999), borderSide: BorderSide(color: AsfarPalette.accent.withValues(alpha: .7))),
        ),
      );

  Widget _filters() {
    if (libs.isEmpty && authors.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          _chip('كل المكتبات', filter.isEmpty, () {
            setState(() => filter = const LibrarySearchFilter());
            if (submitted.isNotEmpty) _run(submitted);
          }),
          for (final l in libs)
            _chip(l, filter.library == l, () {
              setState(() => filter = LibrarySearchFilter(library: l, author: filter.author));
              if (submitted.isNotEmpty) _run(submitted);
            }),
          for (final a in authors)
            _chip('بقلم $a', filter.author == a, () {
              setState(() => filter = LibrarySearchFilter(library: filter.library, author: a));
              if (submitted.isNotEmpty) _run(submitted);
            }),
        ],
      ),
    );
  }

  Widget _chip(String label, bool on, VoidCallback tap) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: GestureDetector(
          onTap: tap,
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: on ? AsfarPalette.accent : AsfarPalette.inset,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: on ? AsfarPalette.accent : AsfarPalette.border),
            ),
            child: Text(label,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: on ? AsfarPalette.onAccent : AsfarPalette.text)),
          ),
        ),
      );

  Widget _body() {
    if (preparing) return _progressCard();
    // بطاقة التنزيل تظهر قبل أول بحث (فرصة للأوفلاين) ولا تحجب البحث نفسه.
    if (!LibrarySearch.offlineReady && submitted.isEmpty && !loading) return _downloadCard();
    if (loading) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2)),
          const SizedBox(height: 12),
          Text('جارٍ البحث في الكتب…', style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
        ]),
      );
    }
    if (error != null) return _error(error!);
    if (submitted.isEmpty) return _hint();
    if (hits.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('لا نتائج لـ«$submitted» في الكتب المتاحة.\nجرّب كلمة أخرى أو أزل الفلتر.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, height: 1.9, color: AsfarPalette.muted)),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: hits.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) => _card(hits[i]),
    );
  }

  Widget _error(String msg) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.wifi_off_rounded, size: 34, color: AsfarPalette.muted),
            const SizedBox(height: 12),
            Text(msg, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, height: 1.9, color: AsfarPalette.text)),
            const SizedBox(height: 14),
            GestureDetector(
              onTap: () => _run(submitted.isEmpty ? ctrl.text : submitted),
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(999)),
                child: Text('إعادة المحاولة',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AsfarPalette.onAccent)),
              ),
            ),
          ]),
        ),
      );

  Widget _hint() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('اكتب كلمة ثم اضغط «بحث» لعرض الصفحات التي وردت فيها داخل كتب المكتبة.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, height: 1.9, color: AsfarPalette.muted)),
        ),
      );

  /// حذف فهرس البحث: يمسح الملفات (≈٧٢ م.ب) ويعيد الشاشة لحالة «غير منزّل».
  Future<void> _deleteIndex() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AsfarPalette.bg,
        title: Text('حذف فهرس البحث؟',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        content: Text('يُمسح ${sizeText(manifest?.downloadBytes ?? 0)} من ملفات الفهرس. '
            'البحث داخل الكتب يتوقف حتى تنزّله من جديد. كتبك وتعليقاتك لا تتأثر.',
            style: TextStyle(fontSize: 13, height: 1.8, color: AsfarPalette.muted)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('احذف')),
        ],
      ),
    );
    if (ok != true) return;
    await IndexStore.deleteAll();
    LibrarySearch.service = null;
    if (!mounted) return;
    setState(() {
      svc = null;
      hits = const [];
      submitted = '';
      error = null;
      prog = null;
      prepError = null;
    });
  }

  /// بطاقة تنزيل الفهرس: الحجم صريح، والبدء بضغطة.
  Widget _downloadCard() {
    final size = manifest == null ? '≈ ٧٥ م.ب' : sizeText(manifest!.downloadBytes);
    final books = manifest?.books ?? 1020;
    final partial = prog != null && prog!.doneBytes > 0;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.manage_search_rounded, size: 38, color: AsfarPalette.muted),
          const SizedBox(height: 12),
          Text('البحث جاهز أونلاين',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
          const SizedBox(height: 10),
          Text(
            'اكتب كلمتك وابحث الآن داخل نصوص $books كتابًا بلا أي تنزيل. '
            'ولو أردت البحث بلا إنترنت، نزّل الفهرس مرة واحدة: $size '
            '(${manifest?.aggregates.length ?? 11} ملفًا)، ويُفضَّل الواي فاي.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.9, color: AsfarPalette.muted),
          ),
          if (prepError != null) ...[
            const SizedBox(height: 10),
            Text(prepError!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, color: Color(0xFFB91C1C))),
          ],
          const SizedBox(height: 16),
          GestureDetector(
            onTap: _download,
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(999)),
              child: Text(partial ? 'متابعة التنزيل ($size)' : 'نزّل فهرس البحث ($size)',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AsfarPalette.onAccent)),
            ),
          ),
        ]),
      ),
    );
  }

  /// تقدّم التنزيل: نسبة، حجم منقول من الإجمالي، والملف الحالي، وزر إيقاف.
  Widget _progressCard() {
    final p = prog;
    final frac = p?.fraction ?? 0;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: 46,
            height: 46,
            child: CircularProgressIndicator(value: p == null || frac == 0 ? null : frac, strokeWidth: 3),
          ),
          const SizedBox(height: 14),
          Text('جارٍ تنزيل فهرس البحث',
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
          const SizedBox(height: 8),
          Text(
            p == null
                ? 'يبدأ التنزيل…'
                : '${(frac * 100).round()}% · ${sizeText(p.doneBytes)} من ${sizeText(p.totalBytes)} · '
                    'ملف ${p.filesDone + 1} من ${p.filesTotal}',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted),
          ),
          const SizedBox(height: 6),
          Text('يستمر في الخلفية، ولو انقطع يكمل من حيث وقف.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted)),
          const SizedBox(height: 14),
          GestureDetector(
            onTap: () => setState(() => cancelling = true),
            child: Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Text('إيقاف مؤقت',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            ),
          ),
        ]),
      ),
    );
  }

  /// نص الصفحة كاملًا في ورقة سفلية: «افتح الكتاب على الصفحة» حين لا يكون
  /// ملف الكتاب موجودًا على الجهاز.
  Future<void> _showPage(LibrarySearchHit h) async {
    final pages = await BookTextStore.load(h.bookId);
    if (!mounted) return;
    final page = pages?.where((p) => p.page == h.page).toList() ?? const [];
    final text = page.isEmpty ? 'نص هذه الصفحة غير متاح على الجهاز الآن.' : page.first.text;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AsfarPalette.bg,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .7,
        maxChildSize: .95,
        builder: (_, sc) => ListView(
          controller: sc,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
          children: [
            Text('${h.bookTitle} · صفحة ${h.page}',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
            const SizedBox(height: 4),
            Text('${h.library} · نص مستخرج آليًا (OCR)',
                style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted)),
            const SizedBox(height: 14),
            SelectableText(text, style: TextStyle(fontSize: 14, height: 2.0, color: AsfarPalette.text)),
          ],
        ),
      ),
    );
  }

  Widget _card(LibrarySearchHit h) => GestureDetector(
        onTap: () => widget.onOpen(h),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AsfarPalette.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AsfarPalette.border),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(h.bookTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                child: Text('صفحة ${h.page}',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
              ),
            ]),
            const SizedBox(height: 4),
            Text('${h.author} · ${h.library}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted)),
            if (h.reason.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(h.reason,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, height: 1.5, color: AsfarPalette.accentText)),
            ],
            const SizedBox(height: 8),
            _snippet(h),
            const SizedBox(height: 10),
            Row(children: [
              GestureDetector(
                onTap: () => widget.onOpen(h),
                child: Text('افتح في المكتبة',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AsfarPalette.accentText)),
              ),
              const SizedBox(width: 16),
              GestureDetector(
                onTap: () => _showPage(h),
                child: Text('نص الصفحة',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
              ),
            ]),
          ]),
        ),
      );

  /// المقتطف مع تمييز الكلمة: خلفية بلون السمة على موضع المطابقة وحده.
  Widget _snippet(LibrarySearchHit h) {
    final base = TextStyle(fontSize: 13, height: 1.85, color: AsfarPalette.text);
    final s = h.snippet;
    if (h.matchEnd <= h.matchStart || h.matchStart >= s.length) {
      return Text(s, style: base);
    }
    final a = s.substring(0, h.matchStart);
    final b = s.substring(h.matchStart, h.matchEnd.clamp(0, s.length));
    final c = s.substring(h.matchEnd.clamp(0, s.length));
    return Text.rich(TextSpan(children: [
      TextSpan(text: a),
      TextSpan(
        text: b,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          color: AsfarPalette.text,
          backgroundColor: AsfarPalette.accent.withValues(alpha: .28),
        ),
      ),
      TextSpan(text: c),
    ]), style: base);
  }
}
