import 'package:flutter/material.dart';
import '../core/neu.dart';
import '../core/sections.dart';
import '../core/theme.dart';
import 'home.dart';

class Shell extends StatefulWidget {
  final VoidCallback onToggleTheme;
  const Shell({super.key, required this.onToggleTheme});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  String page = 'home';
  void open(String id) => setState(() => page = id);

  @override
  Widget build(BuildContext context) {
    final p = AsfarTheme.of(context);
    final all = [...sections, ...menuOnly];
    final current = page == 'home' ? null : all.firstWhere((s) => s.id == page);
    // Bottom bar: hidden on home, shown in every section except Abd.
    final showBar = page != 'home' && page != 'ai';
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: p.bgMain,
        appBar: AppBar(
          backgroundColor: p.bgSurface,
          leading: page == 'home'
              ? null
              : IconButton(icon: Icon(Icons.home, color: p.textMain), onPressed: () => open('home')),
          title: Text(current?.title ?? 'أسفار', style: TextStyle(color: p.textMain)),
          actions: [
            IconButton(icon: Icon(Icons.brightness_6, color: p.textMain), onPressed: widget.onToggleTheme),
          ],
        ),
        drawer: Drawer(
          backgroundColor: p.bgSurface,
          child: SafeArea(
            child: ListView(children: [
              for (final s in all)
                ListTile(
                  leading: Text(s.icon, style: TextStyle(fontSize: 20, color: p.accent)),
                  title: Text(s.title, style: TextStyle(color: p.textMain)),
                  onTap: () {
                    Navigator.pop(context);
                    open(s.id);
                  },
                ),
            ]),
          ),
        ),
        body: page == 'home'
            ? HomeScreen(onOpen: open)
            : Center(child: NeuCard(child: Text('${current!.title} (قيد البناء)', style: TextStyle(color: p.textMain)))),
        bottomNavigationBar: showBar
            ? Container(
                color: p.bgSurface,
                height: 62,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final s in sections)
                    InkWell(
                      onTap: () => open(s.id),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Text(s.icon, style: TextStyle(fontSize: 20, color: s.id == page ? p.accent : p.textMuted)),
                          Text(s.title, style: TextStyle(fontSize: 10, color: s.id == page ? p.accent : p.textMuted)),
                        ]),
                      ),
                    ),
                ]),
              )
            : null,
      ),
    );
  }
}
