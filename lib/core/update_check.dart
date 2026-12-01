import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'theme.dart';

const appVersion = '0.11.0';

List<int> _v(String s) => RegExp(r'\d+').allMatches(s).map((m) => int.parse(m.group(0)!)).toList();

bool isNewer(String tag, String cur) {
  final a = _v(tag), b = _v(cur);
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

/// On open: looks at the latest public release of Mustafa7310/asfar-android and offers a download when it is newer.
Future<void> checkForUpdate(BuildContext context) async {
  try {
    final r = await http.get(Uri.parse('https://api.github.com/repos/Mustafa7310/asfar-android/releases/latest'),
        headers: {'Accept': 'application/vnd.github+json'}).timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) return;
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    final tag = '${j['tag_name'] ?? ''}';
    if (!isNewer(tag, appVersion)) return;
    String url = '${j['html_url'] ?? ''}';
    for (final a in (j['assets'] as List? ?? [])) {
      if ('${a['name']}'.endsWith('.apk')) { url = '${a['browser_download_url']}'; break; }
    }
    if (!context.mounted || url.isEmpty) return;
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: const Text('في تحديث جديد', style: TextStyle(color: AsfarPalette.text, fontSize: 17)),
        content: Text('صدر الإصدار $tag. نزّله وثبّته فوق النسخة الحالية.', style: const TextStyle(color: AsfarPalette.muted, height: 1.7)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('لاحقًا')),
          TextButton(
            onPressed: () { launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication); Navigator.pop(d); },
            child: const Text('تنزيل', style: TextStyle(color: AsfarPalette.accent)),
          ),
        ],
      ),
    );
  } catch (_) {}
}
