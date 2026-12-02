import 'dart:async';
import 'dart:convert';
import 'dart:io';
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

enum UpdateState { current, available, offline, error }

class UpdateResult {
  final UpdateState state;
  final String tag, url;
  const UpdateResult(this.state, [this.tag = '', this.url = '']);
}

/// Texts of the page's update messages (asfarUpdateText).
const updateTexts = {
  UpdateState.current: 'أنت على آخر نسخة.',
  UpdateState.available: 'توجد نسخة أحدث.',
  UpdateState.offline: 'لا يوجد اتصال بالإنترنت الآن.',
  UpdateState.error: 'تعذر التحقق من التحديث. حاول لاحقًا.',
};

/// Reads the latest public release of Mustafa7310/asfar-android (no account, free GitHub API).
Future<UpdateResult> fetchLatestRelease() async {
  try {
    final r = await http.get(Uri.parse('https://api.github.com/repos/Mustafa7310/asfar-android/releases/latest'),
        headers: {'Accept': 'application/vnd.github+json'}).timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) return const UpdateResult(UpdateState.error);
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    final tag = '${j['tag_name'] ?? ''}';
    if (!isNewer(tag, appVersion)) return UpdateResult(UpdateState.current, tag);
    String url = '${j['html_url'] ?? ''}';
    String? arm;
    String? any;
    for (final a in (j['assets'] as List? ?? [])) {
      final n = '${a['name']}';
      if (!n.endsWith('.apk')) continue;
      any ??= '${a['browser_download_url']}';
      if (n.contains('arm64')) arm ??= '${a['browser_download_url']}';
    }
    url = arm ?? any ?? url;
    return UpdateResult(UpdateState.available, tag, url);
  } on SocketException {
    return const UpdateResult(UpdateState.offline);
  } on http.ClientException {
    return const UpdateResult(UpdateState.offline);
  } on TimeoutException {
    return const UpdateResult(UpdateState.offline);
  } catch (_) {
    return const UpdateResult(UpdateState.error);
  }
}

void _notice(BuildContext context, String text) {
  final m = ScaffoldMessenger.maybeOf(context);
  m?.hideCurrentSnackBar();
  m?.showSnackBar(SnackBar(
    behavior: SnackBarBehavior.floating,
    backgroundColor: AsfarPalette.card,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: AsfarPalette.border)),
    duration: const Duration(seconds: 3),
    content: Text(text, textDirection: TextDirection.rtl, style: TextStyle(color: AsfarPalette.text, fontSize: 13.5)),
  ));
}

Future<void> _showUpdateDialog(BuildContext context, UpdateResult r) async {
  await showDialog<void>(
    context: context,
    builder: (d) => Dialog(
      backgroundColor: AsfarPalette.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: AsfarPalette.border)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('توجد نسخة أحدث', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          const SizedBox(height: 10),
          Text('أحدث نسخة منشورة هي ${r.tag}. اضغط عليها لتنزيل ملف التثبيت (APK) من GitHub، ثم ثبّته فوق النسخة الحالية.',
              style: TextStyle(fontSize: 13.5, height: 1.7, color: AsfarPalette.muted)),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: () { launchUrl(Uri.parse(r.url), mode: LaunchMode.externalApplication); Navigator.pop(d); },
            child: Container(
              height: 46, alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(14)),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Text(r.tag, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.onAccent)),
              ),
            ),
          ),
          const SizedBox(height: 8),
          GestureDetector(
            onTap: () => Navigator.pop(d),
            child: Container(
              height: 42, alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
              child: Text('لاحقًا', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            ),
          ),
        ]),
      ),
    ),
  );
}

/// On open ([manual] false): offers the download only when a newer release exists, silent otherwise.
/// From the menu button ([manual] true): always reports the state (notice), and opens the dialog when newer.
/// Returns the state text so the menu can also show it under the button.
Future<String> checkForUpdate(BuildContext context, {bool manual = false}) async {
  if (manual) _notice(context, 'جارٍ التحقق...');
  final r = await fetchLatestRelease();
  if (!context.mounted) return updateTexts[r.state]!;
  if (r.state == UpdateState.available && r.url.isNotEmpty) {
    if (manual) _notice(context, updateTexts[UpdateState.available]!);
    await _showUpdateDialog(context, r);
  } else if (manual) {
    _notice(context, updateTexts[r.state]!);
  }
  return updateTexts[r.state]!;
}
