import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/theme.dart';
import 'screens/shell.dart';

void main() => runApp(const AsfarApp());

class AsfarApp extends StatefulWidget {
  const AsfarApp({super.key});
  @override
  State<AsfarApp> createState() => _AsfarAppState();
}

class _AsfarAppState extends State<AsfarApp> {
  AsfarPalette palette = AsfarPalette.dark;
  @override
  Widget build(BuildContext context) {
    return AsfarTheme(
      palette: palette,
      child: MaterialApp(
        title: 'أسفار',
        debugShowCheckedModeBanner: false,
        theme: palette.toTheme(),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Shell(onToggleTheme: () => setState(() => palette =
            palette == AsfarPalette.dark ? AsfarPalette.light : AsfarPalette.dark)),
      ),
    );
  }
}
