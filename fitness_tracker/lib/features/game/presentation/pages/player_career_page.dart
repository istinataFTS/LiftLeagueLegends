import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/themes/lift_theme.dart';
import '../../../../domain/entities/app_settings.dart';
import '../../../../domain/entities/user_profile_summary.dart';
import '../../../../injection/injection_container.dart' as di;
import '../../../settings/presentation/settings_scope.dart';
import '../../application/player_career_cubit.dart';
import '../career_format.dart';
import '../game_strings.dart';
import '../widgets/career_player_card.dart';
import '../widgets/career_sections.dart';
import '../widgets/game_page_frame.dart';
import 'all_records_page.dart';

/// Another player's Career, read-only, with the signed-in player's PRs
/// beside theirs.
class PlayerCareerPage extends StatelessWidget {
  const PlayerCareerPage({required this.player, super.key});

  final UserProfileSummary player;

  static Route<void> route(UserProfileSummary player) {
    return MaterialPageRoute<void>(
      builder: (_) => BlocProvider<PlayerCareerCubit>(
        create: (_) => di.sl<PlayerCareerCubit>()..load(player.id),
        child: PlayerCareerPage(player: player),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final WeightUnit unit = SettingsScope.weightUnitOf(context);

    return Scaffold(
      appBar: AppBar(title: Text(player.username)),
      body: BlocBuilder<PlayerCareerCubit, PlayerCareerState>(
        builder: (BuildContext context, PlayerCareerState state) {
          switch (state.status) {
            case PlayerCareerStatus.loading:
              return const Center(child: CircularProgressIndicator());
            case PlayerCareerStatus.error:
              return _Failed(
                message: state.errorMessage ?? GameStrings.searchFailed,
                onRetry: () =>
                    context.read<PlayerCareerCubit>().load(player.id),
              );
            case PlayerCareerStatus.ready:
              final double? weightKg = state.visibleWeightKg;
              return ListView(
                padding: EdgeInsets.fromLTRB(
                  gameGutter,
                  16,
                  gameGutter,
                  24 + MediaQuery.paddingOf(context).bottom,
                ),
                children: <Widget>[
                  CareerPlayerCard(
                    username: state.profile?.username ?? player.username,
                    // The fetched profile is newer than the search result:
                    // a photo removed since must stay removed.
                    photoUrl: state.profile == null
                        ? player.avatarUrl
                        : state.profile!.avatarUrl,
                    weightText: weightKg == null
                        ? GameStrings.weightHidden
                        : CareerFormat.weight(weightKg, unit),
                  ),
                  CareerSections(
                    records: state.theirs,
                    mine: state.mine,
                    unit: unit,
                    onOpenAllRecords: () => Navigator.of(context).push(
                      AllRecordsPage.route(
                        records: state.theirs,
                        mine: state.mine,
                      ),
                    ),
                  ),
                ],
              );
          }
        },
      ),
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(gameGutter),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              message,
              textAlign: TextAlign.center,
              style: LiftText.bodyMedium.copyWith(
                color: LiftColors.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: onRetry,
              child: Text(GameStrings.retry.toUpperCase()),
            ),
          ],
        ),
      ),
    );
  }
}
