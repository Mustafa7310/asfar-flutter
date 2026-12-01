import 'package:flutter/material.dart';
import 'theme.dart';

class NeuCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  const NeuCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap});
  @override
  Widget build(BuildContext context) {
    final p = AsfarTheme.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: p.bgSurface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: p.borderSoft),
          boxShadow: p.raised,
        ),
        child: child,
      ),
    );
  }
}
