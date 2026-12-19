import 'package:flutter/material.dart';

import '../../../../core/themes/lift_theme.dart';
import '../../../../domain/entities/app_settings.dart';
import '../../../../domain/entities/personal_record.dart';
import '../career_format.dart';
import '../game_strings.dart';
import 'game_page_frame.dart';

/// At most this share of a PR row goes to its numbers, so the name keeps
/// room and long numbers wrap rather than overflow.
const double recordColumnShare = 0.6;

/// One PR: the lift, its best set and when. On another player's Career
/// [showMine] adds the signed-in player's best for the same lift.
class CareerRecordCard extends StatelessWidget {
  const CareerRecordCard({
    required this.label,
    required this.record,
    required this.unit,
    this.liftName,
    this.showMine = false,
    this.mine,
    super.key,
  });

  final String label;
  final PersonalRecord? record;
  final WeightUnit unit;

  /// Which lift it is, when [label] alone doesn't say (Chest).
  final String? liftName;
  final bool showMine;
  final PersonalRecord? mine;

  @override
  Widget build(BuildContext context) {
    final PersonalRecord? best = record;
    final PersonalRecord? own = mine;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GamePanel(
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      label.toUpperCase(),
                      style: LiftText.labelLarge.copyWith(
                        color: LiftColors.textDim,
                      ),
                    ),
                    if (liftName != null) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        liftName!,
                        style: LiftText.bodySmall.copyWith(
                          color: LiftColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              ConstrainedBox(
                // With the largest system font the set and the "You" line
                // wrap here instead of pushing the row past the screen.
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * recordColumnShare,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Text(
                      best == null
                          ? GameStrings.noSetsYet
                          : CareerFormat.set(best, unit),
                      textAlign: TextAlign.end,
                      style:
                          (best == null
                                  ? LiftText.bodyMedium
                                  : LiftText.titleMedium)
                              .copyWith(
                                color: best == null
                                    ? LiftColors.textDim
                                    : LiftColors.textStrong,
                                fontFeatures: LiftText.dataFeatures,
                              ),
                    ),
                    if (best != null) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        CareerFormat.date(best.performedAt),
                        textAlign: TextAlign.end,
                        style: LiftText.dataMeta.copyWith(
                          color: LiftColors.textDim,
                        ),
                      ),
                    ],
                    if (showMine) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(
                        '${GameStrings.you.toUpperCase()} · '
                        '${own == null ? GameStrings.noSetsYet : CareerFormat.set(own, unit)}',
                        textAlign: TextAlign.end,
                        style: LiftText.dataMeta.copyWith(
                          color: LiftColors.actionTint,
                          fontFeatures: LiftText.dataFeatures,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
