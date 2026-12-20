import 'package:flutter/material.dart';

import '../../../../core/themes/lift_theme.dart';
import '../../../../domain/entities/career_records.dart';
import '../../../../domain/entities/personal_record.dart';
import '../../../settings/presentation/settings_scope.dart';
import '../career_format.dart';
import '../game_strings.dart';
import '../widgets/career_record_card.dart' show recordColumnShare;
import '../widgets/game_page_frame.dart';

/// Every exercise's PR, by name. On another player's Career [mine] adds the
/// signed-in player's best beside each.
class AllRecordsPage extends StatelessWidget {
  const AllRecordsPage({required this.records, this.mine, super.key});

  final CareerRecords records;
  final CareerRecords? mine;

  static Route<void> route({
    required CareerRecords records,
    CareerRecords? mine,
  }) {
    return MaterialPageRoute<void>(
      builder: (_) => AllRecordsPage(records: records, mine: mine),
    );
  }

  @override
  Widget build(BuildContext context) {
    final unit = SettingsScope.weightUnitOf(context);
    final List<PersonalRecord> all = records.all;
    final CareerRecords? own = mine;

    return Scaffold(
      appBar: AppBar(title: const Text(GameStrings.allPrs)),
      body: all.isEmpty
          ? Center(
              child: Text(
                GameStrings.noSetsYet,
                style: LiftText.bodyMedium.copyWith(
                  color: LiftColors.textSecondary,
                ),
              ),
            )
          : ListView.builder(
              padding: EdgeInsets.fromLTRB(
                gameGutter,
                8,
                gameGutter,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              itemCount: all.length,
              itemBuilder: (BuildContext context, int index) {
                final PersonalRecord record = all[index];
                final PersonalRecord? myRecord = own?.forExercise(
                  record.exerciseName,
                );
                return DecoratedBox(
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: LiftColors.rule)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: LayoutBuilder(
                      builder:
                          (
                            BuildContext context,
                            BoxConstraints constraints,
                          ) => Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  record.exerciseName,
                                  style: LiftText.titleSmall,
                                ),
                              ),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth:
                                      constraints.maxWidth * recordColumnShare,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: <Widget>[
                                    Text(
                                      CareerFormat.set(record, unit),
                                      textAlign: TextAlign.end,
                                      style: LiftText.dataMeta.copyWith(
                                        color: LiftColors.textStrong,
                                        fontFeatures: LiftText.dataFeatures,
                                      ),
                                    ),
                                    if (own != null)
                                      Text(
                                        '${GameStrings.you.toUpperCase()} · '
                                        '${myRecord == null ? GameStrings.noSetsYet : CareerFormat.set(myRecord, unit)}',
                                        textAlign: TextAlign.end,
                                        style: LiftText.dataMeta.copyWith(
                                          color: LiftColors.actionTint,
                                          fontFeatures: LiftText.dataFeatures,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
