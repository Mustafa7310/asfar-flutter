import 'package:flutter/material.dart';
import '../core/account_sync.dart';
import '../core/bubbles.dart';
import '../core/personal.dart';
import '../core/theme.dart';
import 'home.dart' show svgIcon;
import '../data/quran_repo.dart' show arabicDigits;

class _Item {
  final String id, icon, label;
  final String? badge;
  const _Item(this.id, this.icon, this.label, [this.badge]);
}

const _sections = [
  _Item('notes', 'dr_notes', 'الملاحظات', '٠'),
  _Item('saved', 'dr_saved', 'المحفوظات', '٠'),
  _Item('downloads', 'dr_downloads', 'التنزيلات', '٠'),
  _Item('database', 'dr_database', 'قاعدة البيانات'),
  _Item('ai', 'dr_ai', 'العبد العبراني 2.2', 'AI'),
];

class AsfarDrawer extends StatefulWidget {
  final void Function(String id) onSelect;
  const AsfarDrawer({super.key, required this.onSelect});

  @override
  State<AsfarDrawer> createState() => _AsfarDrawerState();
}

class _AsfarDrawerState extends State<AsfarDrawer> {
  String _name = 'ضيف';
  int _notes = 0, _saved = 0;
  late final VoidCallback _reload;

  @override
  void initState() {
    super.initState();
    _reload = () => _load();
    Personal.changed.addListener(_reload);
    AccountSync.instance?.dataChanged.listen((_) => _load());
    _load();
  }

  @override
  void dispose() {
    Personal.changed.removeListener(_reload);
    super.dispose();
  }

  Future<void> _load() async {
    final name = await Personal.accountName();
    final notes = await Personal.notesCount();
    final saved = await Personal.savedCount();
    if (mounted) setState(() { _name = name; _notes = notes; _saved = saved; });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 320,
      decoration:  BoxDecoration(
        color: AsfarPalette.card,
        borderRadius: BorderRadius.horizontal(right: Radius.circular(24)),
      ),
      child: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(14, 18, 14, 16), children: [
          SizedBox(
            height: 50,
            child: Row(children: [
              svgIcon('logo', AsfarPalette.accent, 20),
              const SizedBox(width: 8),
              Text('قائمة أسفار', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
              const Spacer(),
              SizedBox(width: 40, height: 40, child: Center(child: svgIcon('dr_btn_close_menu', AsfarPalette.text, 22))),
            ]),
          ),
          const SizedBox(height: 6),
          GestureDetector(
            onTap: () => widget.onSelect('account'),
            child: Container(
            height: 124,
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(18)),
            child: Stack(children: [
              Positioned(
                left: 11, bottom: 11,
                child: SizedBox(width: 40, height: 40, child: Center(child: svgIcon('dr_profile_menu_edit', AsfarPalette.text, 22))),
              ),
              Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 64, height: 64,
                      decoration: BoxDecoration(color: AsfarPalette.accent, shape: BoxShape.circle),
                      child: Center(child: svgIcon('dr_profile_menu_avatar', Colors.white, 32)),
                    ),
                    const SizedBox(height: 8),
                    Text(_name, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                  ]),
                ),
              ),
            ]),
          ),
          ),
          const SizedBox(height: 24),
          const _Label('الأقسام'),
          _Group([
            _Row(_Item('notes', 'dr_notes', 'الملاحظات', Personal.arNum(_notes)), () => widget.onSelect('notes')),
            _Row(_Item('saved', 'dr_saved', 'المحفوظات', Personal.arNum(_saved)), () => widget.onSelect('saved')),
            _Row(_sections[2], () => widget.onSelect('downloads')),
            _Row(_sections[3], () => widget.onSelect('database')),
            _Row(_sections[4], () => widget.onSelect('ai')),
          ]),
          const SizedBox(height: 16),
          const _Label('المظهر والتفضيلات'),
          Container(
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(18)),
            padding: const EdgeInsets.all(4),
            child: Column(children: [
              _ThemeSwitch(),
              _Row(const _Item('ai-prefs', 'dr_ai_prefs', 'إعدادات العبد العبراني'), () => widget.onSelect('ai-prefs')),
              _Row(const _Item('tts', 'dr_tts', 'إعدادات الصوت'), () => widget.onSelect('tts')),
              ValueListenableBuilder<bool>(
                valueListenable: Bubbles.notebookOn,
                builder: (_, on, __) => _Row(_Item('bubble', 'dr_bubble', 'فقاعة النوتة العائمة', on ? 'تشغيل' : 'إيقاف'), () => widget.onSelect('bubble'), accent: on),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: Bubbles.abdOn,
                builder: (_, on, __) => _Row(_Item('aibubble', 'dr_aibubble', 'فقاعة العبد العبراني العائمة', on ? 'تشغيل' : 'إيقاف'), () => widget.onSelect('aibubble'), accent: on),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          const _Label('المساعدة والمعلومات'),
          _Group([
            _Row(const _Item('guide', 'dr_guide', 'دليل الاستخدام'), () => widget.onSelect('guide')),
            _Row(const _Item('sources', 'dr_sources', 'التراخيص والمصادر'), () => widget.onSelect('sources')),
          ]),
          const SizedBox(height: 16),
          // تغيير الوضع + ثيمات جاهزة (نفس كتلة القائمة الجانبية في الويب)
          AnimatedBuilder(
            animation: ThemeController.instance,
            builder: (_, __) {
              final t = ThemeController.instance;
              Widget modeBtn(String label, ThemeMode m) => Expanded(
                    child: GestureDetector(
                      onTap: () => t.setMode(m),
                      child: Container(
                        height: 34, alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: t.mode == m ? AsfarPalette.accent.withValues(alpha: .12) : AsfarPalette.inset,
                          borderRadius: BorderRadius.circular(999),
                          border: t.mode == m ? Border.all(color: AsfarPalette.accent) : null,
                        ),
                        child: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: t.mode == m ? AsfarPalette.accent : AsfarPalette.text)),
                      ),
                    ),
                  );
              const swatches = {
                'p2': [0xFF1C1C1C, 0xFFF5B700, 0xFFFFF8E6],
                'p3': [0xFF060607, 0xFFFF5100, 0xFFFAFAFA],
                'p4': [0xFF000000, 0xFF6D011A, 0xFFFFFFFF],
                'p5': [0xFF02110C, 0xFF1A422F, 0xFFF3EBD6],
              };
              return Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(18)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('تغيير الوضع', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                  const SizedBox(height: 8),
                  Row(children: [modeBtn('فاتح', ThemeMode.light), const SizedBox(width: 8), modeBtn('داكن', ThemeMode.dark), const SizedBox(width: 8), modeBtn('النظام', ThemeMode.system)]),
                  const SizedBox(height: 12),
                  Text('ثيمات جاهزة', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final id in AsfarPalettes.order)
                      GestureDetector(
                        onTap: () => t.setPalette(id),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: AsfarPalette.card,
                            borderRadius: BorderRadius.circular(999),
                            border: t.palette == id ? Border.all(color: AsfarPalette.accent, width: 2) : Border.all(color: AsfarPalette.border),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Container(
                              width: 22, height: 22,
                              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AsfarPalette.border)),
                              child: ClipOval(
                                child: Row(children: [for (final c in swatches[id]!) Expanded(child: Container(color: Color(c)))]),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(AsfarPalettes.names[id]!, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                          ]),
                        ),
                      ),
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                  Text('حجم خط الواجهة', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                    const Spacer(),
                    _uiFontBtn('−', t.uiFontSize > 13 ? () => t.stepUiFont(-1) : null),
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(arabicDigits(t.uiFontSize), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.accent))),
                    _uiFontBtn('＋', t.uiFontSize < 21 ? () => t.stepUiFont(1) : null),
                  ]),
                ]),
              );
            },
          ),
          const SizedBox(height: 16),
          Container(
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(18)),
            padding: const EdgeInsets.all(4),
            child: _Row(const _Item('check_update', '', 'التحقق من وجود تحديث'), () => widget.onSelect('check_update')),
          ),
          const SizedBox(height: 12),
          Center(child: Text('أسفار 0.11.0', style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
        ]),
      ),
    );
  }
}

Widget _uiFontBtn(String t, VoidCallback? f) => GestureDetector(
      onTap: f,
      child: Container(
        width: 30, height: 30, alignment: Alignment.center,
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(999), border: Border.all(color: AsfarPalette.border)),
        child: Text(t, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: f == null ? AsfarPalette.muted : AsfarPalette.text)),
      ),
    );

class _Label extends StatelessWidget {
  final String t;
  const _Label(this.t);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 0),
        child: SizedBox(height: 26, child: Text(t, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.muted))),
      );
}

class _Group extends StatelessWidget {
  final List<Widget> children;
  const _Group(this.children);
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(18)),
        padding: const EdgeInsets.all(4),
        child: Column(children: children),
      );
}

class _Row extends StatelessWidget {
  final _Item item;
  final VoidCallback onTap;
  final bool accent;
  const _Row(this.item, this.onTap, {this.accent = false});
  @override
  Widget build(BuildContext context) {
    final c = accent ? AsfarPalette.accent : AsfarPalette.text;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AsfarPalette.border))),
        child: Row(children: [
          if (item.icon.isNotEmpty) ...[
            svgIcon(item.icon, AsfarPalette.muted, 20),
            const SizedBox(width: 12),
          ],
          Text(item.label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c)),
          const Spacer(),
          if (item.badge != null)
            Container(
              height: 24, constraints: const BoxConstraints(minWidth: 23),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Text(item.badge!, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
            ),
        ]),
      ),
    );
  }
}

class _ThemeSwitch extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    Widget b(String t, bool on) => Expanded(
          child: Container(
            height: 34, alignment: Alignment.center,
            decoration: BoxDecoration(color: on ? AsfarPalette.card : null, borderRadius: BorderRadius.circular(10)),
            child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? AsfarPalette.text : AsfarPalette.muted)),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 15, 12, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('تغيير الوضع', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
        const SizedBox(height: 11),
        Container(
          height: 40, padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [b('فاتح', false), b('داكن', true), b('النظام', false)]),
        ),
      ]),
    );
  }
}
