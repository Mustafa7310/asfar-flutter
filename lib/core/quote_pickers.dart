import 'dart:convert';

import 'package:flutter/material.dart';

import '../data/btafsir.g.dart';
import '../data/btafsir_parse.dart' show BChapter, BBook, canonBooks;
import '../data/btafsir_repo.dart';
import '../data/church_store.dart';
import '../data/hadith_store.dart';
import '../data/jewish.g.dart';
import '../data/jewish_parse.dart' show JLeaf, JVersion, JSeg;
import '../data/jewish_repo.dart';
import '../data/qtafsir.g.dart';
import '../data/qtafsir_repo.dart';
import '../data/refs.dart';
import 'theme.dart';

/// Online @-quote pickers for sunna, tafsirs and the two traditions (Mustafa's rule:
/// insertion works online without download; the picked text is saved inside the token
/// itself — the QUOTE28 {source,label,text,license} payload — so the note keeps the
/// evidence even if the source is never downloaded. Books with no free full online
/// source stay download-only and simply are not offered here.)
class QuotePickers {
  QuotePickers._();

  static String _token(String source, String label, String text, String license) =>
      '[[QUOTE28|${Uri.encodeComponent(jsonEncode({'source': source, 'label': label, 'text': text, 'license': license}))}]]';

  static Text _t(String s, {double size = 13, Color? c, bool bold = false, int? maxLines}) => Text(
        s,
        maxLines: maxLines,
        overflow: maxLines != null ? TextOverflow.ellipsis : null,
        style: TextStyle(color: c ?? AsfarPalette.text, fontSize: size, height: 1.7, fontWeight: bold ? FontWeight.w700 : FontWeight.normal),
      );

  static Widget _shell({
    required String title,
    required Widget child,
    String? backLabel,
    VoidCallback? onBack,
  }) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Expanded(child: _t(title, size: 15, bold: true)),
        if (onBack != null) TextButton(onPressed: onBack, child: Text(backLabel ?? 'رجوع')),
      ]),
      const SizedBox(height: 6),
      SizedBox(width: double.maxFinite, height: 340, child: child),
    ]);
  }

  static Widget _loading([String msg = 'جارٍ التحميل…']) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.5)),
          const SizedBox(height: 10),
          _t(msg, size: 12, c: AsfarPalette.muted),
        ]),
      );

  static Widget _error(String msg, VoidCallback retry) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _t(msg, size: 12, c: Colors.redAccent),
          TextButton(onPressed: retry, child: const Text('إعادة المحاولة')),
        ]),
      );

  static Widget _searchField(TextEditingController ctl, String hint, ValueChanged<String> onChanged) => TextField(
        controller: ctl,
        onChanged: onChanged,
        style: TextStyle(color: AsfarPalette.text, fontSize: 13),
        decoration: InputDecoration(hintText: hint, hintStyle: TextStyle(color: AsfarPalette.muted, fontSize: 12)),
      );

  // ---------------------------------------------------------------- السنة
  /// Books list: downloaded or online. Loading a book tries the local copy first,
  /// then the online source (HadithStore.loadOnline).
  static Future<String?> sunna(BuildContext context) {
    int? bookIx;
    var q = '';
    List<dynamic>? rows;
    var loading = false;
    String? err;
    final ctl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, ss) {
        Future<void> loadBook(int i) async {
          ss(() {
            loading = true;
            err = null;
            bookIx = i;
            rows = null;
          });
          try {
            HadithData b;
            try {
              b = await HadithStore.load(hadithBooks[i]);
            } catch (_) {
              b = await HadithStore.loadOnline(hadithBooks[i]);
            }
            ss(() {
              loading = false;
              rows = [for (final h in b.h) h];
            });
          } catch (_) {
            ss(() {
              loading = false;
              err = 'تعذر جلب الكتاب محليًا أو عبر الإنترنت. تحقق من الاتصال أو نزّل الكتاب من التنزيلات.';
            });
          }
        }

        Widget body;
        if (bookIx == null) {
          body = ListView(shrinkWrap: true, children: [
            _t('اختر الكتاب؛ يُقرأ من جهازك إن كان منزّلًا وإلا عبر الإنترنت مباشرة.', size: 11.5, c: AsfarPalette.muted),
            const SizedBox(height: 6),
            for (var i = 0; i < hadithBooks.length; i++)
              ListTile(
                dense: true,
                title: _t(hadithBooks[i].name, size: 14),
                subtitle: _t(hadithGroup(hadithBooks[i]), size: 11, c: AsfarPalette.muted),
                onTap: () => loadBook(i),
              ),
          ]);
        } else if (loading) {
          body = _loading('جارٍ جلب ${hadithBooks[bookIx!].name}…');
        } else if (err != null) {
          body = _error(err!, () => loadBook(bookIx!));
        } else {
          final list = rows ?? const [];
          body = Column(children: [
            Row(children: [
              Expanded(child: _t(hadithBooks[bookIx!].name, size: 13, c: AsfarPalette.accent, bold: true)),
              TextButton(onPressed: () => ss(() => bookIx = null), child: const Text('تغيير الكتاب')),
            ]),
            _searchField(ctl, 'بحث في نصوص هذه الطبعة أو مراجعها', (v) => ss(() => q = v.trim())),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(shrinkWrap: true, children: [
                for (final h in list)
                  if (q.isEmpty || '${h.text}'.contains(q) || '${h.n}'.contains(q))
                    ListTile(
                      dense: true,
                      title: _t('${hadithBooks[bookIx!].name}، حديث ${h.n}', size: 12, bold: true),
                      subtitle: _t('${h.text}', size: 12, c: AsfarPalette.muted, maxLines: 2),
                      onTap: () => Navigator.pop(
                        d,
                        _token('sunna', '${hadithBooks[bookIx!].name}، حديث ${h.n}', '${h.text}', 'السنة النبوية'),
                      ),
                    ),
              ]),
            ),
          ]);
        }
        return AlertDialog(
          backgroundColor: AsfarPalette.card,
          content: _shell(title: 'اقتباس من السنة النبوية', child: body),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق'))],
        );
      }),
    );
  }

  // ---------------------------------------------------------- تفسير القرآن
  static Future<String?> qtafsir(BuildContext context) {
    (String, String, String, int?, int, String)? book;
    int? surah;
    Map<int, String>? ayahs;
    var loading = false;
    String? err;
    var q = '';
    final ctl = TextEditingController();
    final surahNames = ParallelsData.instance.surahs;
    return showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, ss) {
        Future<void> loadSurah(int s) async {
          ss(() {
            loading = true;
            err = null;
            surah = s;
            ayahs = null;
          });
          try {
            final m = await QTafsirRepo().surah(book!.$1, s);
            ss(() {
              loading = false;
              ayahs = m;
            });
          } catch (_) {
            ss(() {
              loading = false;
              err = 'تعذر جلب التفسير عبر الإنترنت. تحقق من الاتصال.';
            });
          }
        }

        Widget body;
        if (book == null) {
          final l = q;
          body = Column(children: [
            _searchField(ctl, 'بحث باسم التفسير أو المؤلف', (v) => ss(() => q = v.trim())),
            const SizedBox(height: 6),
            Expanded(
              child: ListView(shrinkWrap: true, children: [
                for (final b in qTafsirBooks)
                  if (l.isEmpty || b.$2.contains(l) || b.$3.contains(l))
                    ListTile(
                      dense: true,
                      title: _t(b.$2, size: 14),
                      subtitle: _t(b.$3, size: 11, c: AsfarPalette.muted),
                      onTap: () => ss(() => book = b),
                    ),
              ]),
            ),
          ]);
        } else if (surah == null) {
          body = Column(children: [
            Row(children: [
              Expanded(child: _t(book!.$2, size: 13, c: AsfarPalette.accent, bold: true)),
              TextButton(onPressed: () => ss(() => book = null), child: const Text('تغيير')),
            ]),
            Expanded(
              child: ListView(shrinkWrap: true, children: [
                for (var i = 0; i < surahNames.length; i++)
                  ListTile(
                    dense: true,
                    title: _t('${i + 1}. ${surahNames[i]}', size: 13),
                    onTap: () => loadSurah(i + 1),
                  ),
              ]),
            ),
          ]);
        } else if (loading) {
          body = _loading('جارٍ جلب تفسير سورة ${surahNames[surah! - 1]}…');
        } else if (err != null) {
          body = _error(err!, () => loadSurah(surah!));
        } else {
          final m = ayahs ?? const <int, String>{};
          final nums = m.keys.toList()..sort();
          body = Column(children: [
            Row(children: [
              Expanded(child: _t('${book!.$2} · ${surahNames[surah! - 1]}', size: 13, c: AsfarPalette.accent, bold: true)),
              TextButton(onPressed: () => ss(() => surah = null), child: const Text('السور')),
            ]),
            Expanded(
              child: ListView(shrinkWrap: true, children: [
                for (final n in nums)
                  ListTile(
                    dense: true,
                    title: _t('آية $n', size: 12, bold: true),
                    subtitle: _t(m[n] ?? '', size: 12, c: AsfarPalette.muted, maxLines: 3),
                    onTap: () => Navigator.pop(
                      d,
                      _token('qtafsir', '${book!.$2}، ${surahNames[surah! - 1]}:$n', m[n] ?? '', '${book!.$3} — ${book!.$6}'),
                    ),
                  ),
              ]),
            ),
          ]);
        }
        return AlertDialog(
          backgroundColor: AsfarPalette.card,
          content: _shell(title: 'اقتباس من تفسير القرآن', child: body),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق'))],
        );
      }),
    );
  }

  // -------------------------------------------------------- تفسير الكتاب
  static Future<String?> btafsir(BuildContext context) {
    BTafsirBook? com;
    List<BBook>? books;
    BBook? book;
    int? chapter;
    BChapter? content;
    var loading = false;
    String? err;
    var q = '';
    final ctl = TextEditingController();
    final names = ParallelsData.instance.bookNames;
    String bookName(BBook b) {
      final ix = canonBooks.indexOf(b.code);
      return ix >= 0 && ix < names.length ? names[ix] : b.code;
    }

    return showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, ss) {
        Future<void> loadBooks() async {
          ss(() {
            loading = true;
            err = null;
          });
          try {
            final bs = await BTafsirRepo().books(com!.id);
            ss(() {
              loading = false;
              books = bs;
            });
          } catch (_) {
            ss(() {
              loading = false;
              err = 'تعذر جلب قائمة الأسفار عبر الإنترنت.';
            });
          }
        }

        Future<void> loadChapter(int ch) async {
          ss(() {
            loading = true;
            err = null;
            chapter = ch;
            content = null;
          });
          try {
            final c = await BTafsirRepo().chapter(com!.id, book!.code, ch);
            ss(() {
              loading = false;
              content = c;
            });
          } catch (_) {
            ss(() {
              loading = false;
              err = 'تعذر جلب الإصحاح عبر الإنترنت.';
            });
          }
        }

        Widget body;
        if (com == null) {
          final l = q;
          body = Column(children: [
            _searchField(ctl, 'بحث باسم التفسير أو المؤلف', (v) => ss(() => q = v.trim())),
            const SizedBox(height: 6),
            Expanded(
              child: ListView(shrinkWrap: true, children: [
                for (final b in btafsirBooks)
                  if (l.isEmpty || b.nameAr.contains(l) || b.author.contains(l))
                    ListTile(
                      dense: true,
                      title: _t(b.nameAr, size: 14),
                      subtitle: _t('${b.author.isEmpty ? btafsirSchools[b.school] ?? b.school : b.author} · ${btafsirLangNames[b.lang] ?? b.lang}', size: 11, c: AsfarPalette.muted),
                      onTap: () {
                        ss(() => com = b);
                        loadBooks();
                      },
                    ),
              ]),
            ),
          ]);
        } else if (loading && books == null) {
          body = _loading('جارٍ جلب ${com!.nameAr}…');
        } else if (err != null && books == null) {
          body = _error(err!, loadBooks);
        } else if (book == null) {
          body = Column(children: [
            Row(children: [
              Expanded(child: _t(com!.nameAr, size: 13, c: AsfarPalette.accent, bold: true)),
              TextButton(onPressed: () => ss(() { com = null; books = null; }), child: const Text('تغيير')),
            ]),
            Expanded(
              child: ListView(shrinkWrap: true, children: [
                for (final b in books ?? const <BBook>[])
                  ListTile(
                    dense: true,
                    title: _t(bookName(b), size: 13),
                    onTap: () => ss(() => book = b),
                  ),
              ]),
            ),
          ]);
        } else if (chapter == null) {
          body = Column(children: [
            Row(children: [
              Expanded(child: _t('${com!.nameAr} · ${bookName(book!)}', size: 13, c: AsfarPalette.accent, bold: true)),
              TextButton(onPressed: () => ss(() => book = null), child: const Text('الأسفار')),
            ]),
            Expanded(
              child: GridView.count(
                crossAxisCount: 6,
                childAspectRatio: 1.6,
                children: [
                  for (var c = book!.first; c <= book!.last; c++)
                    InkWell(
                      onTap: () => loadChapter(c),
                      child: Center(child: _t('$c', size: 13)),
                    ),
                ],
              ),
            ),
          ]);
        } else if (loading) {
          body = _loading('جارٍ جلب الإصحاح $chapter…');
        } else if (err != null) {
          body = _error(err!, () => loadChapter(chapter!));
        } else {
          final vs = content?.verses ?? const <int, String>{};
          final nums = vs.keys.toList()..sort();
          body = Column(children: [
            Row(children: [
              Expanded(child: _t('${com!.nameAr} · ${bookName(book!)} $chapter', size: 13, c: AsfarPalette.accent, bold: true)),
              TextButton(onPressed: () => ss(() => chapter = null), child: const Text('الإصحاحات')),
            ]),
            Expanded(
              child: ListView(shrinkWrap: true, children: [
                for (final n in nums)
                  ListTile(
                    dense: true,
                    title: _t('${bookName(book!)} $chapter:$n', size: 12, bold: true),
                    subtitle: _t(vs[n] ?? '', size: 12, c: AsfarPalette.muted, maxLines: 3),
                    onTap: () => Navigator.pop(
                      d,
                      _token('btafsir', '${com!.nameAr}، ${bookName(book!)} $chapter:$n', vs[n] ?? '', 'bible.helloao.org'),
                    ),
                  ),
              ]),
            ),
          ]);
        }
        return AlertDialog(
          backgroundColor: AsfarPalette.card,
          content: _shell(title: 'اقتباس من تفسير الكتاب المقدس', child: body),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق'))],
        );
      }),
    );
  }

  // ------------------------------------------------------- التقليد اليهودي
  static Future<String?> jewish(BuildContext context) {
    JewishWork? work;
    List<JLeaf>? leaves;
    JLeaf? leaf;
    List<JVersion>? versions;
    JVersion? version;
    var secIx = 0;
    List<JSeg>? segs;
    var loading = false;
    String? err;
    var q = '';
    final ctl = TextEditingController();
    final repo = JewishRepo();
    return showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, ss) {
        Future<void> loadWork() async {
          ss(() {
            loading = true;
            err = null;
          });
          try {
            final ls = await repo.leaves(work!.title);
            final vs = ls.isEmpty ? <JVersion>[] : await repo.versions(work!.title);
            ss(() {
              loading = false;
              leaves = ls;
              versions = vs;
            });
          } catch (_) {
            ss(() {
              loading = false;
              err = 'تعذر جلب بيانات العمل من Sefaria. تحقق من الاتصال.';
            });
          }
        }

        Future<void> loadSection(int i) async {
          ss(() {
            loading = true;
            err = null;
            secIx = i;
            segs = null;
          });
          try {
            final s = await repo.section(leaf!, i, version!, workTitle: work!.title);
            ss(() {
              loading = false;
              segs = s;
            });
          } catch (_) {
            ss(() {
              loading = false;
              err = 'تعذر جلب المقطع عبر الإنترنت.';
            });
          }
        }

        Widget body;
        if (work == null) {
          final l = q;
          body = Column(children: [
            _searchField(ctl, 'بحث باسم العمل', (v) => ss(() => q = v.trim())),
            const SizedBox(height: 6),
            Expanded(
              child: ListView(shrinkWrap: true, children: [
                for (final w in jewishWorks)
                  if (l.isEmpty || w.nameAr.contains(l) || w.title.toLowerCase().contains(l.toLowerCase()))
                    ListTile(
                      dense: true,
                      title: _t(w.nameAr, size: 14),
                      subtitle: _t(w.group, size: 11, c: AsfarPalette.muted),
                      onTap: () {
                        ss(() => work = w);
                        loadWork();
                      },
                    ),
              ]),
            ),
          ]);
        } else if (loading && leaves == null) {
          body = _loading('جارٍ جلب ${work!.nameAr}…');
        } else if (err != null && leaves == null) {
          body = _error(err!, loadWork);
        } else if (leaf == null) {
          body = Column(children: [
            Row(children: [
              Expanded(child: _t(work!.nameAr, size: 13, c: AsfarPalette.accent, bold: true)),
              TextButton(onPressed: () => ss(() { work = null; leaves = null; versions = null; }), child: const Text('تغيير')),
            ]),
            Expanded(
              child: ListView(shrinkWrap: true, children: [
                for (final lf in leaves ?? const <JLeaf>[])
                  ListTile(dense: true, title: _t(lf.label, size: 13), onTap: () => ss(() => leaf = lf)),
              ]),
            ),
          ]);
        } else if (version == null) {
          body = Column(children: [
            Row(children: [
              Expanded(child: _t('${work!.nameAr} · ${leaf!.label}', size: 13, c: AsfarPalette.accent, bold: true)),
              TextButton(onPressed: () => ss(() => leaf = null), child: const Text('الأجزاء')),
            ]),
            Expanded(
              child: ListView(shrinkWrap: true, children: [
                for (final v in versions ?? const <JVersion>[])
                  ListTile(
                    dense: true,
                    title: _t(v.title, size: 13),
                    subtitle: _t('${v.lang == 'he' ? 'العبرية' : v.lang == 'en' ? 'الإنجليزية' : v.lang} · ${v.license}', size: 11, c: AsfarPalette.muted),
                    onTap: () {
                      ss(() => version = v);
                      loadSection(leaf!.firstIndex);
                    },
                  ),
              ]),
            ),
          ]);
        } else if (loading) {
          body = _loading('جارٍ جلب ${leaf!.sectionLabel(secIx)}…');
        } else if (err != null) {
          body = _error(err!, () => loadSection(secIx));
        } else {
          final list = segs ?? const <JSeg>[];
          body = Column(children: [
            Row(children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: secIx > leaf!.firstIndex ? () => loadSection(secIx - 1) : null,
                icon: const Icon(Icons.chevron_right),
              ),
              Expanded(child: Center(child: _t('${leaf!.label} ${leaf!.sectionLabel(secIx)}', size: 13, c: AsfarPalette.accent, bold: true))),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: (leaf!.count == null || secIx < leaf!.firstIndex + leaf!.count! - 1) ? () => loadSection(secIx + 1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
            ]),
            Expanded(
              child: list.isEmpty
                  ? Center(child: _t('لا نصوص في هذا المقطع.', size: 12, c: AsfarPalette.muted))
                  : ListView(shrinkWrap: true, children: [
                      for (final s in list)
                        ListTile(
                          dense: true,
                          title: _t('${leaf!.sectionLabel(secIx)}:${s.n}', size: 12, bold: true),
                          subtitle: _t(s.text, size: 12, c: AsfarPalette.muted, maxLines: 3),
                          onTap: () => Navigator.pop(
                            d,
                            _token('jewish', '${work!.nameAr}، ${leaf!.label} ${leaf!.sectionLabel(secIx)}:${s.n}', s.text, 'Sefaria — ${version!.license}'),
                          ),
                        ),
                    ]),
            ),
          ]);
        }
        return AlertDialog(
          backgroundColor: AsfarPalette.card,
          content: _shell(title: 'اقتباس من التقليد اليهودي', child: body),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق'))],
        );
      }),
    );
  }

  // ------------------------------------------------------- التقليد الكنسي
  static Future<String?> church(BuildContext context) {
    ChEdition? ed;
    List<ChPart>? parts;
    ChPart? part;
    var loading = false;
    String? err;
    var q = '';
    final ctl = TextEditingController();
    List<ChEdition>? eds;
    var requested = false;
    return showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, ss) {
        Future<void> ensureCatalog() async {
          if (eds != null) return;
          requested = true;
          ss(() {
            loading = true;
            err = null;
          });
          try {
            final c = await ChCatalog.load();
            ss(() {
              loading = false;
              eds = c.items;
            });
          } catch (_) {
            ss(() {
              loading = false;
              err = 'تعذر تحميل فهرس التقليد الكنسي.';
            });
          }
        }

        Future<void> loadParts() async {
          ss(() {
            loading = true;
            err = null;
          });
          try {
            final ps = await ChurchStore.fetchParts(ed!);
            ss(() {
              loading = false;
              parts = ps;
            });
          } catch (_) {
            ss(() {
              loading = false;
              err = 'تعذر جلب هذه الطبعة عبر الإنترنت. بعض الطبعات متاحة بالتنزيل فقط من قسم التنزيلات.';
            });
          }
        }

        if (!requested && eds == null) {
          requested = true;
          Future.microtask(ensureCatalog);
        }
        Widget body;
        if (ed == null) {
          if (loading && eds == null) {
            body = _loading();
          } else if (err != null && eds == null) {
            body = _error(err!, ensureCatalog);
          } else {
            final l = q;
            body = Column(children: [
              _searchField(ctl, 'بحث باسم العمل أو المؤلف', (v) => ss(() => q = v.trim())),
              const SizedBox(height: 6),
              Expanded(
                child: ListView(shrinkWrap: true, children: [
                  for (final e in eds ?? const <ChEdition>[])
                    if (l.isEmpty || e.title.contains(l) || e.author.contains(l))
                      ListTile(
                        dense: true,
                        title: _t(e.title, size: 14),
                        subtitle: _t('${e.author} · ${chLangNames[e.lang] ?? e.lang}', size: 11, c: AsfarPalette.muted),
                        onTap: () {
                          ss(() => ed = e);
                          loadParts();
                        },
                      ),
                ]),
              ),
            ]);
          }
        } else if (loading) {
          body = _loading('جارٍ جلب ${ed!.title}…');
        } else if (err != null && parts == null) {
          body = _error(err!, loadParts);
        } else if (part == null) {
          body = Column(children: [
            Row(children: [
              Expanded(child: _t(ed!.title, size: 13, c: AsfarPalette.accent, bold: true)),
              TextButton(onPressed: () => ss(() { ed = null; parts = null; }), child: const Text('تغيير')),
            ]),
            Expanded(
              child: ListView(shrinkWrap: true, children: [
                for (final p in parts ?? const <ChPart>[])
                  ListTile(dense: true, title: _t(p.title, size: 13), onTap: () => ss(() => part = p)),
              ]),
            ),
          ]);
        } else {
          body = Column(children: [
            Row(children: [
              Expanded(child: _t('${ed!.title} · ${part!.title}', size: 13, c: AsfarPalette.accent, bold: true)),
              TextButton(onPressed: () => ss(() => part = null), child: const Text('الأجزاء')),
            ]),
            Expanded(
              child: ListView(shrinkWrap: true, children: [
                for (final p in part!.paras)
                  if (p.type != 'footnote' && p.text.trim().isNotEmpty)
                    ListTile(
                      dense: true,
                      title: p.type == 'heading' ? _t(p.text, size: 12.5, bold: true) : _t(p.text, size: 12, maxLines: 3, c: AsfarPalette.muted),
                      onTap: () => Navigator.pop(
                        d,
                        _token('church', '${ed!.title}، ${part!.title}', p.text, '${ed!.license} — ${ed!.sourceUrl}'),
                      ),
                    ),
              ]),
            ),
          ]);
        }
        return AlertDialog(
          backgroundColor: AsfarPalette.card,
          content: _shell(title: 'اقتباس من التقليد الكنسي', child: body),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق'))],
        );
      }),
    );
  }
}
