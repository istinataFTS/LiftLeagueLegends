import 'package:flutter/material.dart';

import '../../../../core/themes/lift_theme.dart';
import '../game_strings.dart';
import '../widgets/game_page_frame.dart';

/// The player's trainer and training style.
///
/// The pick lives in memory only for now: nothing scores yet, so nothing
/// reads it.
class LoadoutPage extends StatefulWidget {
  const LoadoutPage({super.key});

  @override
  State<LoadoutPage> createState() => _LoadoutPageState();
}

class _LoadoutPageState extends State<LoadoutPage> {
  String? _trainer;
  String? _style;

  @override
  Widget build(BuildContext context) {
    return GamePageFrame(
      title: GameStrings.loadoutTitle,
      children: <Widget>[
        const GameSectionLabel(GameStrings.trainerSection),
        for (final String trainer in GameStrings.trainers)
          _OptionRow(
            name: trainer,
            detail: GameStrings.bonusSoon,
            selected: trainer == _trainer,
            onTap: () => setState(() => _trainer = trainer),
          ),
        const GameSectionLabel(GameStrings.styleSection),
        for (final (String name, String reps) in GameStrings.styles)
          _OptionRow(
            name: name,
            detail: reps,
            selected: name == _style,
            onTap: () => setState(() => _style = name),
          ),
        const SizedBox(height: 16),
        Text(
          GameStrings.loadoutNotSaved,
          style: LiftText.bodySmall.copyWith(color: LiftColors.textFaint),
        ),
      ],
    );
  }
}

/// One pickable trainer or style: name over detail, a rule beneath, and a
/// tinted name with a check when picked.
class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.name,
    required this.detail,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final String detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        key: ValueKey<String>('loadout-$name'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: LiftColors.rule)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 13),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        name,
                        style: LiftText.titleMedium.copyWith(
                          color: selected
                              ? LiftColors.actionTint
                              : LiftColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        detail,
                        style: LiftText.bodySmall.copyWith(
                          color: LiftColors.textDim,
                        ),
                      ),
                    ],
                  ),
                ),
                if (selected)
                  const Icon(
                    Icons.check,
                    size: 20,
                    color: LiftColors.actionTint,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
