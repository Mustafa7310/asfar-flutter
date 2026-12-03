import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/screens/notebook.dart';

void main() {
  test('bold/italic markers round-trip through html', () {
    final h = NotebookStore.textToHtml('a **b** __c__');
    expect(h, '<p>a <b>b</b> <i>c</i></p>');
    expect(NotebookStore.htmlToEditText(h), 'a **b** __c__');
    expect(NotebookStore.htmlToText(h), 'a b c');
  });
}
