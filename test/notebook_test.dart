import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/screens/notebook.dart';
import 'package:asfar/data/sync_merge.dart';

void main() {
  test('html/text round trip keeps untouched pages and wraps edited ones', () {
    expect(NotebookStore.htmlToText('<p>a &amp; b</p><p><br></p><p>c</p>'), 'a & b\n\nc');
    expect(NotebookStore.textToHtml('x<y\n\nz'), '<p>x&lt;y</p><p><br></p><p>z</p>');
  });
  test('store saves in the web map format and merges with a remote edit', () async {
    SharedPreferences.setMockInitialValues({});
    await NotebookStore.save({'n1': {'id': 'n1', 'title': 'T', 'mode': 'note', 'pages': ['<p>hello world of notes here and more</p>'], 'updated': NotebookStore.nowIso()}});
    final m = await NotebookStore.load();
    expect(m['n1']!['title'], 'T');
    final base = {kNotebookKey: {'n1': {'pages': ['<p>base text long enough to count as real body text</p>']}}};
    final l = {kNotebookKey: {'n1': {'pages': ['<p>base text long enough to count as real body text</p><p>L</p>']}}};
    final r = {kNotebookKey: {'n1': {'pages': ['<p>base text long enough to count as real body text</p><p>R</p>']}}};
    final cf = <String>[];
    final out = jsonEncode(mergeSync(base, l, r, cf, ''));
    expect(cf, isEmpty);
    expect(out.contains('<p>L</p>') && out.contains('<p>R</p>'), true);
  });
}
