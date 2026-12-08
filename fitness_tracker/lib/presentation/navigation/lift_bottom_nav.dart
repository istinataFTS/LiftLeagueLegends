import 'package:flutter/material.dart';

import '../../core/constants/app_strings.dart';
import '../../core/themes/lift_theme.dart';
import '../shared/widgets/lift_tab_selector.dart';

/// The app's tab bar, in the same language as `LiftTabSelector` — the strip
/// that carries `EXERCISE / MEAL / MACROS` at the top of the Log page (see
/// [LiftTabSelector]).
///
/// It was the last Material control left in the shell: a stock
/// [BottomNavigationBar] still painted in the pre-restyle `AppTheme` greys,
/// with sentence-case proportional labels, sitting under five Deep Mist pages.
/// Everything that made it read as a different app is gone — the label is now
/// mono caps at [LiftText.labelMedium].
///
/// ### The bar draws nothing but the ground
///
/// No slab, no bounding rule, no marker. It is a row of five labels standing
/// on [LiftGround], the same way the Log page's tab strip stands on it, and
/// the only thing that separates the active destination from the other four
/// is [LiftColors.actionTint] on its icon and label. A
/// [LiftColors.panelBottom] slab under a [LiftColors.rule] hairline read as a
/// docked chrome bar bolted to the bottom of the app rather than as part of
/// the page — and the hairline in particular drew a second horizontal line
/// under pages that already end in one.
///
/// The bar floats over the page (the shell's `Scaffold.extendBody`), so it
/// does paint one thing: the slice of [LiftGround] that lies under it, lined
/// up with the screen, which hides the content scrolling behind it and reads
/// as the same ground.
///
/// Icons stay: five destinations at this width leave too little room for the
/// label to carry the tab alone, and unlike the three-way Log selector these
/// are places, not modes of one page.
class LiftBottomNav extends StatelessWidget {
  const LiftBottomNav({
    required this.selectedIndex,
    required this.onTap,
    this.visibility,
    super.key,
  });

  final int selectedIndex;
  final ValueChanged<int> onTap;

  /// Drives hide-on-scroll: 1 shows the row, 0 slides it out of view.
  ///
  /// The row slides down inside its own 58dp slot, and the bar's size never
  /// changes. The page lies under the bar and is padded by its full height,
  /// so the bar moving never lays the page out again: when it changed size,
  /// the page grew and shrank with it, which pulled the content back under
  /// the finger when it hid near the end of a page and cost a layout of the
  /// whole page on every frame of the animation.
  ///
  /// Only the row slides. The strip under it, the system gesture/3-button
  /// inset, keeps its ground at all times: content running underneath
  /// Android's navigation bar read as one overlapping mess.
  ///
  /// Null (the dev preview) means always shown.
  final Animation<double>? visibility;

  /// The row's height: the slot the row slides out of.
  static const double rowHeight = 58;

  static final Animatable<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, 1),
    end: Offset.zero,
  );

  static const List<_NavDestination> _destinations = <_NavDestination>[
    _NavDestination(
      label: AppStrings.navHome,
      icon: Icons.home_outlined,
      activeIcon: Icons.home,
    ),
    _NavDestination(
      label: AppStrings.navLog,
      icon: Icons.add_circle_outline,
      activeIcon: Icons.add_circle,
    ),
    _NavDestination(
      label: AppStrings.navHistory,
      icon: Icons.history_outlined,
      activeIcon: Icons.history,
    ),
    _NavDestination(
      label: AppStrings.navLibrary,
      icon: Icons.library_books_outlined,
      activeIcon: Icons.library_books,
    ),
    _NavDestination(
      label: AppStrings.navProfile,
      icon: Icons.person_outline,
      activeIcon: Icons.person,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final Widget row = SizedBox(
      height: rowHeight,
      child: Row(
        children: List<Widget>.generate(_destinations.length, (int i) {
          return Expanded(child: _buildItem(i));
        }),
      ),
    );

    final Animation<double>? visibility = this.visibility;
    final double inset = MediaQuery.paddingOf(context).bottom;

    final Widget shownRow = _ScreenGround(
      bottomGap: inset,
      child: SafeArea(top: false, bottom: false, child: row),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (visibility == null)
          shownRow
        else
          ClipRect(
            child: SlideTransition(
              position: visibility.drive(_slide),
              child: shownRow,
            ),
          ),
        if (inset > 0)
          _ScreenGround(
            bottomGap: 0,
            child: SizedBox(height: inset, width: double.infinity),
          ),
      ],
    );
  }

  Widget _buildItem(int index) {
    final _NavDestination destination = _destinations[index];
    final bool active = index == selectedIndex;
    final Color foreground = active
        ? LiftColors.actionTint
        : LiftColors.textDim;

    return Semantics(
      button: true,
      selected: active,
      label: destination.label,
      // The node needs its own `onTap`: `excludeSemantics` drops the
      // GestureDetector's semantics with the rest of the subtree, so without
      // this the tab announces as a button assistive technology cannot press.
      onTap: () => onTap(index),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onTap(index),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Spacer(),
            Icon(
              active ? destination.activeIcon : destination.icon,
              size: 22,
              color: foreground,
            ),
            const SizedBox(height: 5),
            Text(
              destination.label.toUpperCase(),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: LiftText.labelMedium.copyWith(
                color: foreground,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            const Spacer(),
          ],
        ),
      ),
    );
  }
}

/// Paints the part of [LiftGround] that lies under [child], for a box whose
/// bottom edge sits [bottomGap] above the bottom of the screen.
///
/// The ground is a screen-sized gradient, so a flat fill — even
/// [LiftColors.background] — read as a slab against it. This lays a
/// screen-sized [LiftGround] under the box, lined up with the screen's
/// bottom edge, and the [Stack] clips it to the box. While the row slides the
/// fill moves with it; over 58dp the gradient changes by about one level of
/// one colour channel, which does not show.
class _ScreenGround extends StatelessWidget {
  const _ScreenGround({required this.bottomGap, required this.child});

  final double bottomGap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        Positioned(
          left: 0,
          right: 0,
          bottom: -bottomGap,
          height: MediaQuery.sizeOf(context).height,
          child: const LiftGround(child: SizedBox.expand()),
        ),
        child,
      ],
    );
  }
}

class _NavDestination {
  const _NavDestination({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
}
