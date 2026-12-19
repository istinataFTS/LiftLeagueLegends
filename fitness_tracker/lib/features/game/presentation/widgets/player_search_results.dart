import 'package:flutter/material.dart';

import '../../../../core/themes/lift_theme.dart';
import '../../../../domain/entities/user_profile_summary.dart';
import '../../../../presentation/shared/widgets/player_avatar.dart';
import '../../application/player_search_cubit.dart';
import '../game_strings.dart';

/// What the search found, in place of the Career while the field has text.
class PlayerSearchResults extends StatelessWidget {
  const PlayerSearchResults({
    required this.state,
    required this.onOpen,
    super.key,
  });

  final PlayerSearchState state;
  final ValueChanged<UserProfileSummary> onOpen;

  @override
  Widget build(BuildContext context) {
    switch (state.status) {
      case PlayerSearchStatus.idle:
        return const SizedBox.shrink();
      case PlayerSearchStatus.searching:
        return const Padding(
          padding: EdgeInsets.only(top: 32),
          child: Center(
            child: SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        );
      case PlayerSearchStatus.tooShort:
        return const _Message(GameStrings.searchTooShort);
      case PlayerSearchStatus.empty:
        return const _Message(GameStrings.searchEmpty);
      case PlayerSearchStatus.offline:
        return const _Message(GameStrings.searchOffline);
      case PlayerSearchStatus.error:
        return const _Message(GameStrings.searchFailed);
      case PlayerSearchStatus.results:
        return Column(
          children: <Widget>[
            for (final UserProfileSummary player in state.results)
              _ResultRow(player: player, onTap: () => onOpen(player)),
          ],
        );
    }
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.player, required this.onTap});

  final UserProfileSummary player;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: LiftColors.rule)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: <Widget>[
              PlayerAvatar(
                photoUrl: player.avatarUrl,
                size: 40,
                backgroundColor: LiftColors.surfaceRaised,
                iconColor: LiftColors.textDim,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  player.username,
                  style: LiftText.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Icon(
                Icons.chevron_right,
                size: 18,
                color: LiftColors.textDim,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: LiftText.bodyMedium.copyWith(color: LiftColors.textSecondary),
      ),
    );
  }
}
