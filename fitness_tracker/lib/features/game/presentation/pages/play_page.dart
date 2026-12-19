import 'package:flutter/material.dart';

import '../../../../core/themes/lift_theme.dart';
import '../game_strings.dart';
import '../widgets/game_page_frame.dart';

/// Where a player goes for a match: solo, or with a party.
///
/// Static for now — both buttons say "Coming soon".
class PlayPage extends StatelessWidget {
  const PlayPage({super.key});

  @override
  Widget build(BuildContext context) {
    return GamePageFrame(
      title: GameStrings.playTitle,
      children: <Widget>[
        const SizedBox(height: 24),
        ElevatedButton(
          onPressed: () => showComingSoon(context),
          child: Text(GameStrings.soloMatch.toUpperCase()),
        ),
        const _Caption(GameStrings.soloMatchCaption),
        const SizedBox(height: 20),
        OutlinedButton(
          onPressed: () => showComingSoon(context),
          child: Text(GameStrings.createParty.toUpperCase()),
        ),
        const _Caption(GameStrings.createPartyCaption),
        const GameSectionLabel(GameStrings.currentCompetition, top: 36),
        GamePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                GameStrings.noCompetition,
                style: LiftText.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                GameStrings.competitionLength,
                style: LiftText.bodyMedium.copyWith(
                  color: LiftColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        text,
        style: LiftText.bodySmall.copyWith(color: LiftColors.textDim),
      ),
    );
  }
}
