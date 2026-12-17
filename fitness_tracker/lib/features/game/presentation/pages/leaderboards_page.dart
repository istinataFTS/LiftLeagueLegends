import 'package:flutter/material.dart';

import '../../../../core/themes/lift_theme.dart';
import '../../../../presentation/shared/widgets/lift_tab_selector.dart';
import '../game_strings.dart';
import '../widgets/game_page_frame.dart';

/// The season's global leaderboards: points, and heavy lifting by lift.
///
/// Shows sample rows, labelled as such, until real standings exist.
class LeaderboardsPage extends StatefulWidget {
  const LeaderboardsPage({super.key});

  @override
  State<LeaderboardsPage> createState() => _LeaderboardsPageState();
}

class _LeaderboardsPageState extends State<LeaderboardsPage> {
  static const int _pointsBoard = 0;

  int _board = _pointsBoard;
  int _lift = 0;

  static const List<(String, int)> _samplePoints = <(String, int)>[
    ('iron_maria', 12480),
    ('deadlift_dan', 11920),
    ('quadzilla', 10875),
    ('benchbeast', 9640),
    ('the_rep_guy', 9105),
  ];

  /// Bench, deadlift, squat — in the filter's order.
  static const List<List<(String, int)>> _sampleLifts = <List<(String, int)>>[
    <(String, int)>[
      ('benchbeast', 205),
      ('iron_maria', 190),
      ('the_rep_guy', 182),
      ('quadzilla', 175),
      ('deadlift_dan', 170),
    ],
    <(String, int)>[
      ('deadlift_dan', 330),
      ('quadzilla', 305),
      ('iron_maria', 290),
      ('benchbeast', 270),
      ('the_rep_guy', 255),
    ],
    <(String, int)>[
      ('quadzilla', 280),
      ('deadlift_dan', 262),
      ('iron_maria', 240),
      ('the_rep_guy', 225),
      ('benchbeast', 210),
    ],
  ];

  @override
  Widget build(BuildContext context) {
    final bool points = _board == _pointsBoard;
    final List<(String, int)> rows = points
        ? _samplePoints
        : _sampleLifts[_lift];
    final String unit = points
        ? GameStrings.pointsUnit
        : GameStrings.weightUnit;

    return GamePageFrame(
      title: GameStrings.leaderboardsTitle,
      children: <Widget>[
        const GameSectionLabel(GameStrings.season, top: 6),
        LiftTabSelector(
          labels: const <String>[
            GameStrings.pointsBoard,
            GameStrings.heavyBoard,
          ],
          keyPrefix: 'leaderboard-board',
          selectedIndex: _board,
          onChanged: (int index) => setState(() => _board = index),
        ),
        if (!points) ...<Widget>[
          const SizedBox(height: 8),
          LiftTabSelector(
            labels: const <String>[
              GameStrings.bench,
              GameStrings.deadlift,
              GameStrings.squat,
            ],
            keyPrefix: 'leaderboard-lift',
            selectedIndex: _lift,
            onChanged: (int index) => setState(() => _lift = index),
          ),
        ],
        const GameSectionLabel(GameStrings.sampleData, top: 20),
        for (int i = 0; i < rows.length; i++)
          _StandingRow(
            rank: i + 1,
            name: rows[i].$1,
            value: rows[i].$2,
            unit: unit,
          ),
      ],
    );
  }
}

class _StandingRow extends StatelessWidget {
  const _StandingRow({
    required this.rank,
    required this.name,
    required this.value,
    required this.unit,
  });

  final int rank;
  final String name;
  final int value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: LiftColors.rule)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 32,
              child: Text(
                '$rank',
                style: LiftText.dataMeta.copyWith(
                  color: rank == 1 ? LiftColors.actionTint : LiftColors.textDim,
                  fontFeatures: LiftText.dataFeatures,
                ),
              ),
            ),
            Expanded(child: Text(name, style: LiftText.titleSmall)),
            Text(
              '$value $unit',
              style: LiftText.dataMeta.copyWith(
                color: LiftColors.textStrong,
                fontFeatures: LiftText.dataFeatures,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
