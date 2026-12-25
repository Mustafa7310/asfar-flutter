import 'package:flutter/material.dart';

import '../core/model_errors.dart';
import '../core/theme.dart';
import '../data/guide_mentor.dart';

/// نافذة مُرشد الدليل: سؤال وجواب عن التطبيق، مبني على محتوى الدليل نفسه.
/// السجل يبقى في هذه النافذة فقط ولا يُحفظ في سجل العبد العبراني.
Future<void> showGuideMentor(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AsfarPalette.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => const _MentorSheet(),
    );

class _MentorSheet extends StatefulWidget {
  const _MentorSheet();
  @override
  State<_MentorSheet> createState() => _MentorSheetState();
}

class _MentorSheetState extends State<_MentorSheet> {
  final _ctl = TextEditingController();
  final _scroll = ScrollController();
  final _msgs = <Map<String, String>>[];
  bool _busy = false;
  String? _err;

  @override
  void dispose() {
    _ctl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final q = _ctl.text.trim();
    if (q.isEmpty || _busy) return;
    setState(() {
      _msgs.add({'role': 'user', 'content': q});
      _busy = true;
      _err = null;
    });
    _ctl.clear();
    _jump();
    try {
      final a = await GuideMentor.ask(q, [
        for (final m in _msgs.take(_msgs.length - 1)) {'role': m['role'], 'content': m['content']},
      ]);
      if (!mounted) return;
      // صورة الشاشة التي يشرحها الجواب: من رسم التطبيق نفسه، وتحت الخطوات.
      final sec = GuideMentor.sectionKeyFor(q);
      setState(() => _msgs.add({'role': 'assistant', 'content': a, if (sec != null) 'sec': sec}));
    } catch (e) {
      // لا نص مزوّد على الشاشة: رسالة عربية موحّدة، والتفاصيل في السجل.
      await ModelErrors.log('guide_sheet', e);
      if (!mounted) return;
      setState(() => _err = ModelErrors.message(e));
    }
    if (mounted) setState(() => _busy = false);
    _jump();
  }

  /// صورة الشاشة كاملة بالتكبير.
  void _openShot(String asset) {
    showDialog<void>(
      context: context,
      builder: (d) => Dialog(
        backgroundColor: AsfarPalette.card,
        insetPadding: const EdgeInsets.all(12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: IconButton(icon: Icon(Icons.close, size: 20, color: AsfarPalette.muted), onPressed: () => Navigator.pop(d)),
          ),
          Flexible(child: InteractiveViewer(minScale: 1, maxScale: 5, child: Image.asset(asset, fit: BoxFit.contain))),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  void _jump() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * .72,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('مُرشد الدليل', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
                  const SizedBox(height: 4),
                  Text('يجيب من دليل التطبيق فقط، ويقول «لا أعرف» لما ليس فيه.', style: TextStyle(fontSize: 11.5, height: 1.5, color: AsfarPalette.muted)),
                ]),
              ),
              GestureDetector(onTap: () => Navigator.pop(context), child: Icon(Icons.close, size: 20, color: AsfarPalette.muted)),
            ]),
          ),
          Divider(height: 1, color: AsfarPalette.border),
          Expanded(
            child: _msgs.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(18),
                    child: Text('اسأل عن أي شاشة أو زر، مثل: «كيف أصدّر بحثي؟» أو «من أين أنزّل ترجمة؟» أو «أين تمييز الكلمات؟»',
                        style: TextStyle(fontSize: 13, height: 1.8, color: AsfarPalette.muted)),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(14),
                    itemCount: _msgs.length,
                    itemBuilder: (_, i) {
                      final m = _msgs[i];
                      final mine = m['role'] == 'user';
                      return Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          constraints: BoxConstraints(maxWidth: 420),
                          decoration: BoxDecoration(
                            color: mine ? AsfarPalette.inset : AsfarPalette.accent.withValues(alpha: .12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(m['content'] ?? '', style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.text)),
                            if (!mine && m['sec'] != null) ...[
                              const SizedBox(height: 10),
                              GestureDetector(
                                onTap: () => _openShot(GuideMentor.shots[m['sec']]!),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Image.asset(GuideMentor.shots[m['sec']]!,
                                      width: 190,
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text('اضغط الصورة لتكبيرها', style: TextStyle(fontSize: 10.5, color: AsfarPalette.muted)),
                            ],
                          ]),
                        ),
                      );
                    },
                  ),
          ),
          if (_err != null)
            Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Text(_err!, style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _ctl,
                  style: TextStyle(fontSize: 13.5, color: AsfarPalette.text),
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: 'اكتب سؤالك عن التطبيق…',
                    hintStyle: TextStyle(fontSize: 13, color: AsfarPalette.muted),
                    filled: true, fillColor: AsfarPalette.inset, isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: _busy ? null : _send,
                child: Container(
                  width: 44, height: 44, alignment: Alignment.center,
                  decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(999)),
                  child: _busy
                      ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Icon(Icons.send, size: 18, color: AsfarPalette.onAccent),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
