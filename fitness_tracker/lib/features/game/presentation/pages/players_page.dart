import 'package:flutter/material.dart';

import '../../../../core/themes/lift_theme.dart';
import '../game_strings.dart';
import '../widgets/game_page_frame.dart';

/// Finding other players by username, to invite them to a party.
///
/// The search field takes text but searches nothing yet.
class PlayersPage extends StatelessWidget {
  const PlayersPage({super.key});

  @override
  Widget build(BuildContext context) {
    return GamePageFrame(
      title: GameStrings.playersTitle,
      children: <Widget>[
        const SizedBox(height: 20),
        TextField(
          style: LiftText.bodyMedium.copyWith(color: LiftColors.textPrimary),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: GameStrings.searchHint,
            hintStyle: LiftText.bodyMedium.copyWith(
              color: LiftColors.textFaint,
            ),
            isDense: true,
            prefixIcon: const Icon(
              Icons.search,
              size: 16,
              color: LiftColors.textDim,
            ),
          ),
        ),
        const SizedBox(height: 48),
        const Icon(Icons.group_outlined, size: 40, color: LiftColors.textFaint),
        const SizedBox(height: 12),
        Text(
          GameStrings.playersEmpty,
          textAlign: TextAlign.center,
          style: LiftText.bodyMedium.copyWith(color: LiftColors.textSecondary),
        ),
        const SizedBox(height: 8),
        Text(
          GameStrings.comingSoon.toUpperCase(),
          textAlign: TextAlign.center,
          style: LiftText.labelMedium.copyWith(color: LiftColors.textDim),
        ),
      ],
    );
  }
}
