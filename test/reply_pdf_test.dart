import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/data/compare_export.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('pdfFromImages writes a valid multi-page PDF with correct page count', () async {
    Future<ui.Image> img(int w, int h) async {
      final rec = ui.PictureRecorder();
      ui.Canvas(rec).drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), ui.Paint()..color = const Color(0xFF336699));
      return rec.endRecording().toImage(w, h);
    }

    final bytes = await CompareExport.pdfFromImages([await img(1190, 1684), await img(1190, 1684), await img(1190, 600)]);
    final s = String.fromCharCodes(bytes.sublist(0, 8));
    expect(s, '%PDF-1.4');
    final body = String.fromCharCodes(bytes);
    expect(body.contains('/Count 3'), true, reason: 'three images -> three pages');
    // short last page keeps its aspect (height < 842) instead of stretching
    expect(body.contains('300.00 0 542.00 cm'), true);
  });
}
