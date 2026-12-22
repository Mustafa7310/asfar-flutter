import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/theme.dart';
import '../data/notifications_feed.dart';
import 'library.dart';
import 'nav.dart';

/// شاشة الإشعارات: تعديلات المكتبة (ما أُضيف وما عُدّل) وتحديثات التطبيق ومستجدّاته.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<AppNotice> items = const [];
  Set<String> read = {};
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // أي فشل في التخزين أو الشبكة يجب أن ينتهي بشاشة «لا إشعارات بعد» لا باستثناء
    // غير ملتقط: الاستثناء داخل Future لم يُنتظر من initState لا يُصلح الواجهة،
    // ويظهر في بناء التصحيح كخطأ أحمر بدل شاشة.
    List<AppNotice> list = const [];
    try {
      read = await NotificationsFeed.readIds();
      list = await NotificationsFeed.load();
    } catch (_) {
      list = const [];
    }
    if (!mounted) return;
    setState(() {
      items = list;
      loading = false;
    });
    // فتح الشاشة يعني أنها رُئيت: تُعلَّم كلها مقروءة، ويختفي شعار العدّاد.
    final ids = [for (final i in list) i.id];
    if (ids.isNotEmpty) {
      try {
        await NotificationsFeed.markRead(ids);
        if (mounted) setState(() => read = {...read, ...ids});
      } catch (_) {
        // تعذّر الحفظ: تبقى النقطة ظاهرة، والشاشة تعمل.
      }
    }
  }

  void _open(AppNotice n) {
    // «اقتباساتي» له تبويبه، وبقية المكتبات تُفتح في الكتالوج. معرّف فارغ أو
    // غير معروف يفتح جذر المكتبة كما هو، بلا خطأ.
    final quotes = n.libraryId == 'section-اقتباساتي';
    final entry = quotes ? '' : (n.libraryId.startsWith('section-') ? n.libraryId : '');
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(
        backgroundColor: AsfarPalette.bg,
        body: SafeArea(
          child: LibraryScreen(
            onBack: () => Navigator.of(context).pop(),
            initialTab: quotes ? 2 : 0,
            initialEntry: entry,
          ),
        ),
      ),
    ));
  }

  /// أيقونة كل نوع إشعار.
  IconData _iconOf(AppNotice n) {
    switch (n.kind) {
      case 'library_added':
        return Icons.library_add_outlined;
      case 'library_updated':
        return Icons.library_books_outlined;
      case 'book_added':
        return Icons.note_add_outlined;
      case 'book_updated':
        return Icons.auto_stories_outlined;
      case 'app':
      case 'version':
      case 'update':
        return Icons.system_update_alt;
      default:
        return Icons.info_outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AsfarPalette.bg,
      body: SafeArea(
        child: Column(children: [
          ScreenHeader(title: 'الإشعارات', onBack: () => Navigator.of(context).pop(), onMenu: () {}),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : items.isEmpty
                    ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('لا إشعارات بعد.', style: TextStyle(color: AsfarPalette.muted))))
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                        itemCount: items.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, i) => _tile(items[i]),
                      ),
          ),
        ]),
      ),
    );
  }

  Widget _tile(AppNotice n) {
    final unread = !read.contains(n.id);
    return GestureDetector(
      onTap: () => _open(n),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AsfarPalette.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AsfarPalette.border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(_iconOf(n), size: 17, color: AsfarPalette.accentText),
            const SizedBox(width: 8),
            Expanded(child: Text(n.title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
            if (unread) Container(width: 8, height: 8, decoration: BoxDecoration(color: AsfarPalette.accent, shape: BoxShape.circle)),
          ]),
          if (n.body.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(n.body, style: TextStyle(fontSize: 12.5, height: 1.7, color: AsfarPalette.muted)),
          ],
          if (n.date.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(n.date, style: TextStyle(fontSize: 11, color: AsfarPalette.muted)),
          ],
        ]),
      ),
    );
  }
}

/// جرس الإشعارات في الشريط العلوي، وعليه نقطة ما دام فيه غير مقروء.
class NotifBell extends StatefulWidget {
  const NotifBell({super.key, this.size = 22});
  final double size;
  @override
  State<NotifBell> createState() => _NotifBellState();
}

class _NotifBellState extends State<NotifBell> {
  bool unread = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    // الجرس يبقى صامتًا إن تعذّر التخزين أو الشبكة، بدل استثناء غير ملتقط في initState.
    try {
      final read = await NotificationsFeed.readIds();
      final items = await NotificationsFeed.load();
      if (!mounted) return;
      setState(() => unread = items.any((i) => !read.contains(i.id)));
    } catch (_) {
      // لا شيء: بلا نقطة.
    }
  }

  Future<void> _open() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NotificationsScreen()));
    if (mounted) _check();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _open,
      child: SizedBox(
        width: 40,
        height: 40,
        child: Stack(alignment: Alignment.center, children: [
          SvgPicture.asset('assets/icons/notif_bell.svg', width: widget.size, height: widget.size,
              colorFilter: ColorFilter.mode(AsfarPalette.text, BlendMode.srcIn)),
          if (unread)
            PositionedDirectional(
              top: 8,
              end: 9,
              child: Container(width: 7, height: 7, decoration: BoxDecoration(color: AsfarPalette.accent, shape: BoxShape.circle)),
            ),
        ]),
      ),
    );
  }
}
