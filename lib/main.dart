import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/theme.dart';
import 'screens/home.dart';
import 'screens/drawer.dart';

void main() => runApp(const AsfarApp());

class AsfarApp extends StatelessWidget {
  const AsfarApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'أسفار',
      debugShowCheckedModeBanner: false,
      theme: asfarTheme(),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const HomePage(),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      endDrawer: AsfarDrawer(onSelect: (_) {}),
      body: Column(children: [
        const AsfarHeader(),
        Expanded(child: HomeScreen(onOpen: (_) {})),
      ]),
    );
  }
}
