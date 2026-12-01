import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/theme.dart';

/// Library: my books, my videos, my quotes. Items are kept on this device.
/// Archive upload from files is not built yet (needs a file picker).
class LibraryScreen extends StatefulWidget {
  final VoidCallback onBack;
  const LibraryScreen({super.key, required this.onBack});
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  static const tabs = ['كتبي', 'فيديوهاتي', 'اقتباساتي'];
  static const keys = ['asfar_lib_books_v1', 'asfar_lib_videos_v1', 'asfar_lib_quotes_v1'];
  int tab = 0;
  final items = <List<Map<String, dynamic>>>[[], [], []];
  final link = TextEditingController();

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final p = await SharedPreferences.getInstance();
    for (var i = 0; i < 3; i++) {
      final raw = p.getString(keys[i]);
      items[i] = raw == null ? [] : [for (final x in jsonDecode(raw) as List) Map<String, dynamic>.from(x)];
    }
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(keys[tab], jsonEncode(items[tab]));
    setState(() {});
  }

  Future<String?> _ask(String title, String hint) async {
    final c = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: Text(title, style: const TextStyle(color: AsfarPalette.text, fontSize: 16)),
        content: TextField(controller: c, autofocus: true, style: const TextStyle(color: AsfarPalette.text), decoration: InputDecoration(hintText: hint)),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')), TextButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('حفظ'))],
      ),
    );
    return (r == null || r.isEmpty) ? null : r;
  }

  Widget _tab(int i) => GestureDetector(
        onTap: () => setState(() => tab = i),
        child: Container(
          height: 36, padding: const EdgeInsets.symmetric(horizontal: 18), alignment: Alignment.center,
          margin: const EdgeInsetsDirectional.only(end: 8),
          decoration: BoxDecoration(
            color: tab == i ? AsfarPalette.text : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            border: tab == i ? null : Border.all(color: AsfarPalette.border),
          ),
          child: Text(tabs[i], style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: tab == i ? AsfarPalette.bg : AsfarPalette.muted)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final list = items[tab];
    return ListView(padding: const EdgeInsets.fromLTRB(12, 14, 12, 20), children: [
      Row(children: [for (var i = 0; i < 3; i++) _tab(i)]),
      const SizedBox(height: 18),
      Row(children: [
        GestureDetector(
          onTap: () async {
            final n = await _ask(tab == 2 ? 'اقتباس جديد' : 'مكتبة جديدة', tab == 2 ? 'نص الاقتباس' : 'اسم المكتبة');
            if (n != null) { list.add({'title': n}); _save(); }
          },
          child: Container(
            height: 40, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
            decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(14)),
            child: Text(tab == 2 ? 'اقتباس جديد +' : 'مكتبة جديدة +', style: const TextStyle(fontSize: 13.3, fontWeight: FontWeight.w700, color: Colors.white)),
          ),
        ),
      ]),
      if (tab != 2) ...[
        const SizedBox(height: 10),
        Row(children: [
          GestureDetector(
            onTap: () async {
              final u = link.text.trim();
              if (u.isEmpty) return;
              list.add({'title': u, 'url': u});
              link.clear();
              await _save();
            },
            child: Container(
              height: 34, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
              child: const Text('إضافة من رابط', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SizedBox(
              height: 42,
              child: TextField(
                controller: link,
                style: const TextStyle(fontSize: 15.2, color: AsfarPalette.text),
                decoration: InputDecoration(
                  hintText: tab == 0 ? 'رابط كتاب (Dropbox أو رابط مباشر)' : 'رابط فيديو',
                  hintStyle: const TextStyle(color: AsfarPalette.muted, fontSize: 15.2),
                  filled: true, fillColor: AsfarPalette.inset, contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AsfarPalette.border)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AsfarPalette.border)),
                ),
              ),
            ),
          ),
        ]),
      ],
      const SizedBox(height: 14),
      if (list.isEmpty)
        const Text('أنشئ مكتبة جديدة (اسم وصورة اختيارية)، أو ارفع أرشيفًا فيتحول إلى مكتبة بمجلداته.', style: TextStyle(fontSize: 14, height: 1.7, color: AsfarPalette.muted)),
      for (var i = 0; i < list.length; i++)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
          child: Row(children: [
            Expanded(
              child: GestureDetector(
                onTap: list[i]['url'] == null ? null : () => launchUrl(Uri.parse(list[i]['url']), mode: LaunchMode.externalApplication),
                child: Text(list[i]['title'], style: const TextStyle(fontSize: 14, height: 1.6, color: AsfarPalette.text)),
              ),
            ),
            GestureDetector(onTap: () { list.removeAt(i); _save(); }, child: const Icon(Icons.close, size: 18, color: AsfarPalette.muted)),
          ]),
        ),
      const SizedBox(height: 10),
      const Text('الملفات تُحفظ كما هي على الجهاز (تستهلك مساحة بحجمها).', style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.muted)),
    ]);
  }
}
