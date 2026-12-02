import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/data/library_store.dart';

void main() {
  Future<ArchiveResult> read(String f) => LibraryStore.readArchive(File('test/fixtures/arc/$f').readAsBytesSync(), f, RegExp(r'.'));

  test('zip with single root folder strips the root (no nested same-name folder)', () async {
    final a = await read('rooted.zip');
    expect(a.name, 'rooted');
    expect(a.files.map((f) => f.path), containsAll(<String>['one.txt', 'Sub/two.txt']));
    expect(a.files.any((f) => f.path.startsWith('MyBook/')), isFalse);
  });

  test('zip with multiple top-level folders keeps structure', () async {
    final a = await read('multi.zip');
    expect(a.files.map((f) => f.path), containsAll(<String>['a/x.txt', 'b/y.txt']));
  });

  test('tar.gz with single root folder strips the root', () async {
    final a = await read('rooted.tar.gz');
    expect(a.files.map((f) => f.path), containsAll(<String>['one.txt', 'Sub/two.txt']));
  });

  test('7z reads via koni_archive and strips the root', () async {
    final a = await read('rooted.7z');
    expect(a.files.map((f) => f.path), containsAll(<String>['one.txt', 'Sub/two.txt']));
    expect(a.files.firstWhere((f) => f.path == 'one.txt').bytes.length, greaterThan(0));
  });
}
