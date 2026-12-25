import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/notices_notify.dart';
import 'core/at_insert.dart';
import 'core/theme.dart';
import 'screens/home.dart';
import 'core/light_menu.dart';
import 'screens/drawer.dart';
import 'screens/read_hub.dart';
import 'screens/nav.dart';
import 'screens/quran.dart';
import 'screens/bible.dart';
import 'screens/compare.dart';
import 'screens/library.dart';
import 'screens/notes.dart';
import 'screens/sunna.dart';
import 'screens/abd.dart';
import 'dart:convert';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'data/disk_cache.dart';
import 'data/search_engine.dart';
import 'data/library_store.dart';
import 'package:url_launcher/url_launcher.dart';
import 'core/nav_target.dart';
import 'data/original_lang.dart' show bookCodes;
import 'core/update_check.dart';
import 'screens/church.dart';
import 'screens/jewish.dart';
import 'screens/btafsir.dart';
import 'screens/parallels.dart';
import 'screens/concepts.dart';
import 'core/bubbles.dart';
import 'screens/database.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/qtafsir.dart';
import 'core/reminders.dart';
import 'screens/downloads.dart';
import 'core/account_sync.dart';
import 'core/drive_account.dart';
import 'data/drive_sync.dart';
import 'screens/drive_screen.dart';
import 'core/personal.dart';
import 'data/refs.dart';
import 'data/sync_client.dart';
import 'screens/account.dart';
import 'screens/welcome.dart';
import 'screens/guide.dart';
import 'core/log.dart';
import 'core/temp_clean.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await pdfrxFlutterInitialize();
  } catch (e) { quietCatch(e); }
  runApp(const AsfarApp());
  // بعد أول إطار: نقل كاش المصادر القديم من SharedPreferences إلى ملفات
  // (asfar_cache) مرة واحدة، فلا يبقى في التفضيلات ما يُبطئ الإقلاع والنسخ.
  Future.microtask(() async {
    try {
      await DiskCache.migrateLegacyPrefs();
      await cleanTempExports();
    } catch (e) { quietCatch(e); }
  });
}

class AsfarApp extends StatefulWidget {
  const AsfarApp({super.key});
  @override
  State<AsfarApp> createState() => _AsfarAppState();
}

class _AsfarAppState extends State<AsfarApp> {
  @override
  void initState() {
    super.initState();
    ThemeController.instance.load();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ThemeController.instance,
      builder: (_, __) => MaterialApp(
      title: 'أسفار',
      scaffoldMessengerKey: Bubbles.messengerKey,
      debugShowCheckedModeBanner: false,
      theme: asfarTheme(),
      locale: const Locale('ar'),
      supportedLocales:  [Locale('ar')],
      localizationsDelegates:  [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // حجم خط الواجهة (asfar_ui_font_size_v1): يكبّر نصوص الواجهة كلها مثل
      // html{font-size:var(--asfar-ui-font-size)} في الموقع؛ القرّاء أصحاب
      // أحجام الخط الخاصة معزولون عبر asfarFixedTextScale.
      // حدود التطبيق تنتهي عند أعلى شريط التنقل السفلي للهاتف بدل أن تمتد تحته
      // (طلبه، هذه الدفعة). على أندرويد ١٥+ صار edge-to-edge إجباريًا، فنحسب
      // ارتفاع الشريط من viewPadding ونتركه للـScaffold وحده. مع فتح لوحة
      // المفاتيح يُلغى هذا الهامش لأن اللوحة تغطي الشريط، والـScaffold يقصّ
      // بمقدار viewInsets بنفسه.
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        final bar = mq.viewInsets.bottom > 0 ? 0.0 : mq.viewPadding.bottom;
        return MediaQuery(
          data: mq.copyWith(
            textScaler: TextScaler.linear(ThemeController.instance.uiFontSize / 16),
            padding: mq.padding.copyWith(bottom: 0),
            viewPadding: mq.viewPadding.copyWith(bottom: 0),
          ),
          child: Padding(padding: EdgeInsets.only(bottom: bar), child: lastTapRecorder(child!)),
        );
      },
      home:  HomePage(),
      ),
    );
  }
}

void _headerSearchImpl(BuildContext context, String text, String scope, bool topic, void Function(String page) go, {void Function(SearchHit hit)? onOpenHit}) {
  final r = parseRef(text);
  if (r == null) {
    // نطاقا التقليد اليهودي والكنسي: لا فهرس نصي كامل لهما في التطبيق بعد.
    // لا نُهدر ما كتبه المستخدم: نعرض عليه البحث الشامل في الكتاب والقرآن.
    final section = scope == 'jewish' ? 'التقليد اليهودي' : (scope == 'church' ? 'التقليد الكنسي' : '');
    showDialog(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: Text('البحث', style: TextStyle(color: AsfarPalette.text)),
        content: Text(
          (section.isEmpty
                  ? 'لم أتعرّف على إحالة في ما كتبت.'
                  : 'البحث النصي الكامل داخل $section غير متاح في التطبيق بعد.') +
              ' البحث النصي الكامل متاح في الكتاب المقدس والقرآن. '
              'ويمكنك كتابة إحالة مثل «تكوين 1:1» أو «ق 2:255» للانتقال إليها.',
          style: TextStyle(color: AsfarPalette.muted, height: 1.7),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(d);
              showSearchResults(context, query: text, scope: 'all', topical: topic, onOpenHit: onOpenHit);
            },
            child: Text('بحث شامل في الكتاب والقرآن', style: TextStyle(color: AsfarPalette.accentText, fontWeight: FontWeight.w800)),
          ),
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق')),
        ],
      ),
    );
    return;
  }
  switch (r.c) {
    case 'bible':
      NavTarget.compareBook = r.b - 1;
      NavTarget.compareChapter = r.ch;
      NavTarget.compareVerse = r.v1;
      go('compare');
    case 'quran':
      NavTarget.quranSurah = r.s;
      go('quran');
    case 'hadith':
      go('sunna');
    default:
      go('compare');
  }
}

class HomePage extends StatefulWidget {
   HomePage({super.key});
  @override
  State<HomePage> createState() => HomePageState();
}

const readPages = {'quran', 'bible', 'sunna', 'tafsir_quran', 'church', 'jewish', 'tafsir_bible'};

class HomePageState extends State<HomePage> with WidgetsBindingObserver {
  void _onOpenHit(SearchHit hit) {
    final t = hit.target;
    if (t == null) return;
    switch (t.kind) {
      case 'bible':
        if (HitOpen.read) {
          HitOpen.read = false;
          NavTarget.bibleBook = t.a;
          NavTarget.bibleChapter = t.b;
          go('bible');
          break;
        }
        NavTarget.compareBook = t.a - 1;
        NavTarget.compareChapter = t.b;
        NavTarget.compareVerse = t.c;
        go('compare');
        break;
      case 'quran':
        NavTarget.quranSurah = t.a;
        go('quran');
        break;
      case 'hadith':
        go('sunna');
        break;
      case 'note':
        go('notes');
        break;
      case 'concept':
        go('concepts');
        break;
      case 'video':
        _openVideoHit(t.id, t.a);
        break;
      case 'quote':
        _openQuoteHit(t.id, hit.where);
        break;
    }
  }

  /// فيديو من نتيجة البحث: يفتح على الزمن نفسه (يوتيوب يقبل t بالثواني).
  Future<void> _openVideoHit(String videoId, int seconds) async {
    final url = seconds > 0
        ? 'https://www.youtube.com/watch?v=$videoId&t=${seconds}s'
        : 'https://www.youtube.com/watch?v=$videoId';
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      quietCatch(e);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذّر فتح الفيديو.')));
    }
  }

  /// صورة اقتباس من نتيجة البحث: تُعرض في نافذة من ملفها المحفوظ.
  Future<void> _openQuoteHit(String imageId, String label) async {
    if (!mounted) return;
    final f = await LibraryStore.blobFile('img', imageId);
    if (!mounted) return;
    if (!await f.exists()) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('الصورة غير موجودة على هذا الجهاز.')));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          backgroundColor: AsfarPalette.card,
          insetPadding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              child: Row(children: [
                Expanded(
                  child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                ),
                IconButton(icon: const Icon(Icons.close, size: 20), onPressed: () => Navigator.pop(c)),
              ]),
            ),
            Flexible(child: InteractiveViewer(child: Image.file(f, fit: BoxFit.contain))),
            const SizedBox(height: 10),
          ]),
        ),
      ),
    );
  }

  void _wireAbdAttachments() {
    AbdAttachments.picker = (kind) async {
      final out = <AbdAttachment>[];
      if (kind == 'image' || kind == 'camera') {
        final picker = ImagePicker();
        final files = kind == 'camera'
            ? [await picker.pickImage(source: ImageSource.camera, maxWidth: 1600)]
            : await picker.pickMultiImage(maxWidth: 1600);
        for (final f in files) {
          if (f == null) continue;
          final bytes = await f.readAsBytes();
          if (bytes.length > 5 * 1024 * 1024) throw 'الصورة أكبر من 5 ميغابايت.';
          final mime = f.name.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';
          out.add(AbdAttachment(name: f.name, type: 'image', dataUrl: 'data:$mime;base64,${base64Encode(bytes)}'));
        }
      } else {
        final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['txt', 'md'], withData: true);
        for (final f in res?.files ?? const <PlatformFile>[]) {
          final bytes = f.bytes;
          if (bytes == null) continue;
          out.add(AbdAttachment(name: f.name, type: 'text', text: utf8.decode(bytes, allowMalformed: true)));
        }
      }
      return out;
    };
    // مكتبة الشواهد: منتقي @ بكل أقسام القراءة؛ المرفق يحمل اسم المصدر وعنوان الشاهد.
    AbdAttachments.witnessLibrary = (ctx) async {
      final token = await AtInsert.pick(ctx);
      if (token == null) return null;
      return AbdAttachment(name: AtInsert.tokenLabel(token), type: 'text', text: token, witness: true, source: AtInsert.sourceName(token));
    };
  }

  void _onHeaderSearch(String text, String scope, bool topic) => _headerSearchImpl(context, text, scope, topic, go, onOpenHit: _onOpenHit);

  AsfarSync? _sync;
  DriveSync? _drive;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Reminders.markOpened();
    scheduleBackgroundUpdateCheck();
    NoticesNotify.check();
    // نافذة أول تشغيل تأخذ الأولوية على عرض التحديث، فلا تتراكم نافذتان.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final p = await SharedPreferences.getInstance();
        if (p.getBool(kFirstRunKey) != true) return;
      } catch (_) {}
      if (mounted) await offerUpdateOnLaunch(context);
    });
    Bubbles.init(onOpenNotebook: () => go('notes'), onOpenAbd: () => go('ai'));
    _wireAbdAttachments();
    DriveAccount.open().then((d) {
      if (!mounted) return;
      setState(() => _drive = d);
      d.dataChanged.listen((_) {
        Personal.bump();
        Bubbles.reloadFlags();
      });
    });
    AccountSync.open().then((s) {
      if (mounted) setState(() => _sync = s);
      // نافذة أول تشغيل: حساب أو دخول أو متابعة كضيف (مرة واحدة فقط).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showWelcomeIfFirstRun(context, s);
      });
      s.dataChanged.listen((_) {
        Personal.bump();
        Bubbles.reloadFlags();
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) Reminders.plan();
    if (state == AppLifecycleState.resumed) { Reminders.markOpened(); Bubbles.onAppResumed(); _sync?.syncNow(); _drive?.syncNow(); NoticesNotify.check(); }
  }

  final _key = GlobalKey<ScaffoldState>();
  String page = 'home';
  String? subId;

  void openRef(Ref r) {
    NavTarget.clear();
    if (r.c == 'bible') { NavTarget.bibleBook = r.b; NavTarget.bibleChapter = r.ch == 0 ? 1 : r.ch; go('bible'); }
    else if (r.c == 'quran') { NavTarget.quranSurah = r.s; go('quran'); }
    else if (r.c == 'hadith') { go('sunna'); }
  }

  static final _titles = {
    'compare': 'مقارنة الترجمات', 'read': 'القراءة', 'library': 'المكتبة', 'ai': 'العبد العبراني', 'database': 'قاعدة البيانات',
    'quran': 'القرآن الكريم', 'bible': 'الكتاب المقدس', 'sunna': 'السنة النبوية', 'tafsir_quran': 'تفاسير القرآن الكريم', 'church': 'التقليد الكنسي', 'jewish': 'التقليد اليهودي', 'tafsir_bible': 'تفاسير الكتاب المقدس', 'downloads': 'التنزيلات', 'parallels': 'المواضع المتوازية', 'concepts': 'المفاهيم', 'notes': 'الملاحظات', 'saved': 'المحفوظات', 'account': 'الملف الشخصي', 'drive': 'المزامنة عبر Google Drive', 'guide': 'دليل الاستخدام', 'sources': 'التراخيص والمصادر',
  };

  void go(String p) => setState(() { page = p; });

  Widget body() {
    switch (page) {
      case 'home':
        return HomeScreen(onOpen: go);
      case 'read':
        return ReadHub(onOpen: (id) { if ( {'quran', 'bible', 'sunna', 'tafsir_quran', 'church', 'jewish', 'tafsir_bible'}.contains(id)) go(id); });
      case 'downloads':
        return DownloadsScreen(onGo: go);
      case 'quran':
        return QuranScreen(onSourceBack: () => go('read'));
      case 'library':
        return LibraryScreen(onBack: () => go('home'), onSendToAbd: () => go('ai'));
      case 'notes':
        return  NotesScreen();
      case 'saved':
        return  SavedScreen(onOpenCompare: () => go('compare'));
      case 'account':
        final s = _sync;
        return s == null
            ? const Center(child: CircularProgressIndicator())
            : AccountScreen(sync: s, onGuest: () => go('home'), onOpenDrive: () => go('drive'));
      case 'drive':
        final d = _drive;
        return d == null
            ? const Center(child: CircularProgressIndicator())
            : DriveScreen(drive: d, workerSignedIn: _sync?.signedIn ?? false);
      case 'guide':
        return const GuideScreen();
      case 'sources':
        return const SourcesScreen();
      case 'compare':
        return CompareScreen(
          onSendToAbd: () => go('ai'),
          onOpenBibleVerse: (code, ch, v) {
            final i = bookCodes.indexOf(code);
            if (i < 0) return;
            NavTarget.clear();
            NavTarget.bibleBook = i + 1;
            NavTarget.bibleChapter = ch;
            NavTarget.bibleVerse = v;
            go('bible');
          },
        );
      case 'sunna':
        return SunnaScreen(onSourceBack: () => go('read'), onDownloads: () => go('downloads'));
      case 'jewish':
        return JewishScreen(onSourceBack: () => go('read'), onDownloads: () => go('downloads'));
      case 'tafsir_bible':
        return BTafsirScreen(onSourceBack: () => go('read'), onDownloads: () => go('downloads'));
      case 'church':
        return ChurchScreen(onSourceBack: () => go('read'), onDownloads: () => go('downloads'));
      case 'parallels':
        return ParallelsScreen(openId: subId, onOpenRef: openRef, onOpenConcept: (t) { subId = t; go('concepts'); });
      case 'concepts':
        return ConceptsScreen(openTopic: subId, onOpenRef: openRef, onOpenParallel: (id) { subId = id; go('parallels'); }, onOpenNotes: (t) => go('notes'));
      case 'database':
        return DatabaseScreen(sync: _sync);
      case 'ai':
        return SafeArea(bottom: false, child: AbdScreen(onBack: () => go('home')));
      case 'tafsir_quran':
        return QTafsirScreen(onSourceBack: () => go('read'));
      case 'bible':
        return BibleScreen(onSourceBack: () => go('read'), onDownloads: () { NavTarget.downloadsTab = 5; go('downloads'); }, onCompare: () => go('compare'));
      default:
        return const SizedBox();
    }
  }

  @override
  Widget build(BuildContext context) {
    final home = page == 'home';
    // System back: close the open sheet/page first (Navigator local history),
    // then go back one section (read sources → القراءة, others → الرئيسية);
    // the app exits only from the home page.
    return PopScope(
      canPop: home,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        go(readPages.contains(page) ? 'read' : 'home');
      },
      child: Scaffold(
      key: _key,
      endDrawer: AsfarDrawer(onSelect: (id) { Navigator.of(context).pop(); if (id == 'bubble') Bubbles.setNotebook(!Bubbles.notebookOn.value);
        if (id == 'aibubble') Bubbles.setAbd(!Bubbles.abdOn.value);
        if (id == 'ai-prefs') { NavTarget.abdSettings = true; go('ai'); }
        if (id == 'notebook') { NavTarget.notesTab = 0; go('notes'); }
        if (const {'downloads', 'notes', 'saved', 'library', 'compare', 'ai', 'database', 'parallels', 'concepts', 'account', 'guide', 'sources'}.contains(id)) go(id); }),
      body: Stack(children: [Column(children: [
        home
            ? AsfarHeader(onSearch: _onHeaderSearch, onOpenHit: _onOpenHit, onLogo: () => _key.currentState?.openEndDrawer())
            : page == 'ai'
            ? const SizedBox.shrink()
            : AnimatedBuilder(
                animation: Listenable.merge([CompareScreenState.focusMode, asfarFocusMode]),
                builder: (_, __) => ((CompareScreenState.focusMode.value && page == 'compare') || (asfarFocusMode.value && (page == 'church' || page == 'jewish')))
                    ? const SizedBox.shrink()
                    : ScreenHeader(title: readPages.contains(page) ? 'القراءة' : (_titles[page] ?? ''), onBack: () => go(const {'quran', 'bible', 'sunna', 'tafsir_quran', 'church', 'jewish', 'tafsir_bible'}.contains(page) ? 'read' : 'home'), onMenu: () => _key.currentState?.openEndDrawer())),
        Expanded(child: body()),
      ]),
        // Abd bubble is off by default (the page ships it off); the bubbles piece will drive this setting.
        ValueListenableBuilder<bool>(valueListenable: Bubbles.abdOn, builder: (_, on, __) => ValueListenableBuilder<bool>(valueListenable: Bubbles.nativeActive, builder: (_, native, __) => ValueListenableBuilder<BubbleProblem?>(valueListenable: Bubbles.problem, builder: (_, prob, __) => AbdInAppBubble(onOpen: () => go('ai'), hidden: !on || page == 'ai' || native || prob == null)))),
      ]),
      bottomNavigationBar: (home || page == 'ai')
          ? null
          : AnimatedBuilder(
              animation: Listenable.merge([CompareScreenState.focusMode, asfarFocusMode]),
              builder: (_, __) => ((CompareScreenState.focusMode.value && page == 'compare') || (asfarFocusMode.value && (page == 'church' || page == 'jewish'))) ? const SizedBox.shrink() : AsfarBottomBar(current: const {'quran', 'bible', 'sunna', 'tafsir_quran', 'church', 'jewish', 'tafsir_bible'}.contains(page) ? 'read' : page, onTap: go)),
      ),
    );
  }
}
