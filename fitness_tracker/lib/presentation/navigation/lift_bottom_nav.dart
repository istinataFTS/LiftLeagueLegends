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
/// ### The bar draws nothing
///
/// No fill, no bounding rule, no marker. It is a row of five labels standing
/// directly on [LiftGround], the same way the Log page's tab strip stands on
/// it, and the only thing that separates the active destination from the
/// other four is [LiftColors.actionTint] on its icon and label. A
/// [LiftColors.panelBottom] slab under a [LiftColors.rule] hairline read as a
/// docked chrome bar bolted to the bottom of the app rather than as part of
/// the page — and the hairline in particular drew a second horizontal line
/// under pages that already end in one.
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

  /// Drives hide-on-scroll: 1 shows the row, 0 collapses it to nothing.
  ///
  /// In between, the row slides down out of a slot that keeps its full
  /// height; the slot only collapses once the row is fully gone, and comes
  /// back as soon as the row starts to return. The page under the bar is
  /// therefore resized twice per hide-and-show, not on every frame: shrinking
  /// the slot frame by frame re-laid out the page, and the pages kept alive
  /// beside it, for the whole animation, which made long pages like History
  /// stutter while the bar moved.
  ///
  /// The collapse deliberately happens **inside** the [SafeArea], not around
  /// it. Wrapping the whole bar — inset included — in the transition handed
  /// the system gesture/3-button strip's height back to the page as the bar
  /// left, so a scrolled list ran its last rows underneath Android's
  /// navigation bar and the two read as one overlapping mess. Collapsing only
  /// the 58dp row keeps `viewPadding.bottom` reserved for the whole
  /// animation: the page gains the bar's height and never the system inset.
  ///
  /// Null (the dev preview) means always shown.
  final Animation<double>? visibility;

  /// The row's height, which is what the page gains while the bar is hidden.
  static const double rowHeight = 58;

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

    return SafeArea(
      top: false,
      child: visibility == null
          ? row
          : _SlidingRow(visibility: visibility, child: row),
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

/// The row inside a slot that is either full height or nothing — see
/// [LiftBottomNav.visibility]. Only a fully hidden row (0) collapses the
/// slot; every value in between keeps it and moves the row with a
/// translation, which repaints the bar without laying out the page.
class _SlidingRow extends AnimatedWidget {
  const _SlidingRow({
    required Animation<double> visibility,
    required this.child,
  }) : super(listenable: visibility);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final double shown = (listenable as Animation<double>).value;

    return ClipRect(
      child: SizedBox(
        height: shown == 0 ? 0 : LiftBottomNav.rowHeight,
        // The row keeps its own height while the slot collapses, so it is
        // clipped away rather than squeezed.
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: LiftBottomNav.rowHeight,
          maxHeight: LiftBottomNav.rowHeight,
          child: Transform.translate(
            offset: Offset(0, (1 - shown) * LiftBottomNav.rowHeight),
            child: child,
          ),
        ),
      ),
    );
  }
}
