import 'package:flutter/material.dart';

import '../../../../core/themes/lift_theme.dart';
import '../game_strings.dart';

/// Page gutter, the same 20dp Home, History and Library use.
const double gameGutter = 20;

/// The frame every game page shares: a title over a scrolling column,
/// clear of the bar that floats over its bottom.
class GamePageFrame extends StatelessWidget {
  const GamePageFrame({required this.title, required this.children, super.key});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          // Plus room for the shell's bottom bar, which floats over the page.
          padding: EdgeInsets.fromLTRB(
            gameGutter,
            12,
            gameGutter,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          children: <Widget>[
            Text(title, style: LiftText.headlineMedium),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// A section heading: mono caps, dim.
class GameSectionLabel extends StatelessWidget {
  const GameSectionLabel(this.text, {this.top = 28, super.key});

  final String text;
  final double top;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: 10),
      child: Text(
        text.toUpperCase(),
        style: LiftText.labelLarge.copyWith(color: LiftColors.textDim),
      ),
    );
  }
}

/// A bordered panel on the ground — Deep Mist separates by border, not
/// shadow.
class GamePanel extends StatelessWidget {
  const GamePanel({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: LiftColors.surfaceSunken,
        border: Border.all(
          color: LiftColors.hairline,
          width: LiftShape.borderWidth,
        ),
      ),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }
}

/// Tells the user an action is not built yet.
void showComingSoon(BuildContext context) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(content: Text(GameStrings.comingSoon)));
}
