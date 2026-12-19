import 'package:flutter/material.dart';

import '../../core/themes/lift_theme.dart';

/// The `TRAINING · GAME` row at the top of the shell.
///
/// It says which interface is on screen and that the other one exists. The
/// tint follows the swipe between them: each label is as tinted as its
/// interface is on screen, so halfway through a swipe both are halfway.
/// Tapping a label asks for that interface.
class InterfaceIndicator extends StatelessWidget {
  const InterfaceIndicator({
    required this.controller,
    required this.labels,
    required this.onSelected,
    super.key,
  });

  /// The interfaces' `PageView` controller; its page drives the tint.
  final PageController controller;

  /// One per interface, in page order. Rendered in upper case.
  final List<String> labels;

  final ValueChanged<int> onSelected;

  static const double height = 40;

  double get _page {
    if (!controller.hasClients || !controller.position.hasContentDimensions) {
      return controller.initialPage.toDouble();
    }
    return controller.page ?? controller.initialPage.toDouble();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (BuildContext context, Widget? _) {
        final double page = _page;
        final List<Widget> children = <Widget>[];
        for (int i = 0; i < labels.length; i++) {
          if (i > 0) {
            children.add(
              Text(
                '·',
                style: LiftText.labelLarge.copyWith(
                  color: LiftColors.textFaint,
                ),
              ),
            );
          }
          final double onScreen = 1 - (page - i).abs().clamp(0.0, 1.0);
          children.add(_label(i, onScreen));
        }
        return SizedBox(
          height: height,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: children,
          ),
        );
      },
    );
  }

  Widget _label(int index, double onScreen) {
    final bool active = onScreen > 0.5;
    return Semantics(
      button: true,
      selected: active,
      label: labels[index],
      // The node needs its own `onTap`: `excludeSemantics` drops the
      // GestureDetector's semantics with the rest of the subtree.
      onTap: () => onSelected(index),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onSelected(index),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Center(
            child: Text(
              labels[index].toUpperCase(),
              style: LiftText.labelLarge.copyWith(
                color: Color.lerp(
                  LiftColors.textDim,
                  LiftColors.actionTint,
                  onScreen,
                ),
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
