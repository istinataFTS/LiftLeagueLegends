import 'package:flutter/material.dart';

import '../../../../core/themes/lift_theme.dart';
import '../../../../domain/entities/app_settings.dart';
import '../../../../domain/entities/career_records.dart';
import '../../../../domain/entities/personal_record.dart';
import '../career_format.dart';
import '../game_strings.dart';
import 'career_record_card.dart';
import 'game_page_frame.dart';

/// The Points, PRs and Honors sections every Career shows, below the
/// player card. With [mine] set (another player's Career) each PR shows the
/// signed-in player's best beside it.
class CareerSections extends StatelessWidget {
  const CareerSections({
    required this.records,
    required this.unit,
    required this.onOpenAllRecords,
    this.mine,
    super.key,
  });

  final CareerRecords records;
  final WeightUnit unit;
  final VoidCallback onOpenAllRecords;
  final CareerRecords? mine;

  @override
  Widget build(BuildContext context) {
    final PersonalRecord? chest = records.forLift(CareerLift.chest);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const GameSectionLabel(GameStrings.pointsSection),
        GamePanel(
          child: Row(
            children: <Widget>[
              Text(
                GameStrings.pointsNone,
                style: LiftText.dataLarge.copyWith(
                  color: LiftColors.textStrong,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  GameStrings.pointsSoon,
                  style: LiftText.bodySmall.copyWith(color: LiftColors.textDim),
                ),
              ),
            ],
          ),
        ),
        const GameSectionLabel(GameStrings.prsSection),
        CareerRecordCard(
          label: GameStrings.chest,
          liftName: chest == null ? null : CareerFormat.chestLift(chest),
          record: chest,
          unit: unit,
          showMine: mine != null,
          mine: mine?.forLift(CareerLift.chest),
        ),
        CareerRecordCard(
          label: GameStrings.squat,
          record: records.forLift(CareerLift.squat),
          unit: unit,
          showMine: mine != null,
          mine: mine?.forLift(CareerLift.squat),
        ),
        CareerRecordCard(
          label: GameStrings.deadlift,
          record: records.forLift(CareerLift.deadlift),
          unit: unit,
          showMine: mine != null,
          mine: mine?.forLift(CareerLift.deadlift),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: onOpenAllRecords,
            child: Text(GameStrings.allPrs.toUpperCase()),
          ),
        ),
        const GameSectionLabel(GameStrings.honorsSection, top: 20),
        GamePanel(
          child: Row(
            children: <Widget>[
              const Icon(
                Icons.emoji_events_outlined,
                size: 20,
                color: LiftColors.textFaint,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  GameStrings.honorsEmpty,
                  style: LiftText.bodyMedium.copyWith(
                    color: LiftColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
