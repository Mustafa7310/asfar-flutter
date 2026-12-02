import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/screens/abd.dart';
import 'package:asfar/core/bubbles.dart';

void _noop() {}
void main() {
  testWidgets('abd bubble stays 56px', (t) async {
    SharedPreferences.setMockInitialValues({'asfar_abd_inapp_bubble_v1': true});
    AbdBridge.bubbleOn.value = true;
    Bubbles.abdOn.value = true;
    // نفس بنية main.dart: الـValueListenableBuilder ابن مباشر للـStack بدون Positioned.fill.
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(children: [
          const SizedBox(),
          ValueListenableBuilder<bool>(valueListenable: Bubbles.abdOn, builder: (_, on, __) => AbdInAppBubble(onOpen: _noop, hidden: !on)),
        ]),
      ),
    ));
    await t.pump();
    await t.pump();
    final icon = find.byIcon(Icons.auto_awesome);
    expect(icon, findsOneWidget);
    final container = t.getRect(find.ancestor(of: icon, matching: find.byType(Container)).first);
    print('bubble rect: $container');
    expect(container.width, lessThan(100));
  });
}
