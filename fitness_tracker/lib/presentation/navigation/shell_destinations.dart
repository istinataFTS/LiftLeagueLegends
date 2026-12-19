import 'package:flutter/material.dart';

import '../../core/constants/app_strings.dart';
import 'lift_bottom_nav.dart';

/// The bar destinations of the app's two interfaces.
class ShellDestinations {
  const ShellDestinations._();

  /// Training: the tracking app, in the order its pages are built.
  static const List<LiftNavDestination> training = <LiftNavDestination>[
    LiftNavDestination(
      label: AppStrings.navHome,
      icon: Icons.home_outlined,
      activeIcon: Icons.home,
    ),
    LiftNavDestination(
      label: AppStrings.navLog,
      icon: Icons.add_circle_outline,
      activeIcon: Icons.add_circle,
    ),
    LiftNavDestination(
      label: AppStrings.navHistory,
      icon: Icons.history_outlined,
      activeIcon: Icons.history,
    ),
    LiftNavDestination(
      label: AppStrings.navLibrary,
      icon: Icons.library_books_outlined,
      activeIcon: Icons.library_books,
    ),
    LiftNavDestination(
      label: AppStrings.navProfile,
      icon: Icons.person_outline,
      activeIcon: Icons.person,
    ),
  ];

  /// Game: competitions, loadout, leaderboards and the player's career.
  static const List<LiftNavDestination> game = <LiftNavDestination>[
    LiftNavDestination(
      label: AppStrings.navPlay,
      icon: Icons.sports_esports_outlined,
      activeIcon: Icons.sports_esports,
    ),
    LiftNavDestination(
      label: AppStrings.navLoadout,
      icon: Icons.tune_outlined,
      activeIcon: Icons.tune,
    ),
    LiftNavDestination(
      label: AppStrings.navLeaderboards,
      icon: Icons.leaderboard_outlined,
      activeIcon: Icons.leaderboard,
    ),
    LiftNavDestination(
      label: AppStrings.navCareer,
      icon: Icons.emoji_events_outlined,
      activeIcon: Icons.emoji_events,
    ),
  ];
}
