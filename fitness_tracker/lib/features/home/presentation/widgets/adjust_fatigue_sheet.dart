import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../../core/constants/muscle_stimulus_constants.dart';
import '../../../../core/themes/lift_theme.dart';
import '../../../../domain/fatigue/adjustment_rules.dart';
import '../../../../domain/fatigue/fatigue_constants.dart';
import '../../../../domain/fatigue/muscle_fatigue.dart';
import '../../../../injection/injection_container.dart' as di;
import '../../application/fatigue_adjustment_cubit.dart';

/// Lists every muscle's fatigue and lets the player nudge one within the
/// rules (design rule 5).
class AdjustFatigueSheet extends StatelessWidget {
  const AdjustFatigueSheet._();

  static Key rowKey(String muscle) =>
      ValueKey<String>('adjust_fatigue_row_$muscle');
  static Key changeKey(String muscle) =>
      ValueKey<String>('adjust_fatigue_change_$muscle');
  static Key stepKey(int step) => ValueKey<String>('adjust_fatigue_step_$step');
  static const Key saveKey = ValueKey<String>('adjust_fatigue_save');

  /// Opens the sheet; true when the figure behind it needs a refresh. Waits
  /// for a change still being saved when the sheet closes.
  static Future<bool> show(BuildContext context) async {
    final FatigueAdjustmentCubit cubit = di.sl<FatigueAdjustmentCubit>();
    unawaited(cubit.load());
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => BlocProvider<FatigueAdjustmentCubit>.value(
        value: cubit,
        child: const AdjustFatigueSheet._(),
      ),
    );
    return cubit.finish();
  }

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      heightFactor: 0.85,
      child: BlocBuilder<FatigueAdjustmentCubit, FatigueAdjustmentState>(
        builder: (BuildContext context, FatigueAdjustmentState state) {
          final FatigueReport? report = state.report;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _Header(report: report, state: state),
              const Divider(height: 1, color: LiftColors.hairline),
              Expanded(
                child: report != null
                    ? _MuscleList(report: report, state: state)
                    : state.isLoading
                    ? const Center(
                        child: CircularProgressIndicator(
                          color: LiftColors.actionTint,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.report, required this.state});

  final FatigueReport? report;
  final FatigueAdjustmentState state;

  static String _speedLine(double speed) {
    final int percent = ((speed - 1).abs() * 100).round();
    if (percent == 0) return 'You recover at the average speed';
    return speed < 1
        ? 'You recover $percent% faster than average'
        : 'You recover $percent% slower than average';
  }

  @override
  Widget build(BuildContext context) {
    final TextStyle dim = LiftText.bodyMedium.copyWith(
      color: LiftColors.textDim,
    );
    final FatigueReport? report = this.report;
    // One line under the rules, always there so the list never jumps.
    final String note = state.isSaving ? 'Saving…' : state.errorMessage ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'ADJUST FATIGUE',
            style: LiftText.labelLarge.copyWith(color: LiftColors.textStrong),
          ),
          const SizedBox(height: 8),
          if (report != null)
            Text(_speedLine(report.personalSpeed), style: dim),
          Text(
            'Each muscle: −${FatigueConstants.maxRemovePoints} to '
            '+${FatigueConstants.maxAddPoints} points, once a week',
            style: dim,
          ),
          const SizedBox(height: 4),
          Text(
            note,
            style: LiftText.bodyMedium.copyWith(
              color: state.isSaving
                  ? LiftColors.textSecondary
                  : LiftColors.error,
            ),
          ),
        ],
      ),
    );
  }
}

class _MuscleList extends StatelessWidget {
  const _MuscleList({required this.report, required this.state});

  final FatigueReport report;
  final FatigueAdjustmentState state;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      children: <Widget>[
        for (final String muscle in MuscleStimulus.allMuscleGroups)
          _MuscleRow(
            fatigue: report.muscles[muscle]!,
            option: state.options[muscle]!,
            isSaving: state.isSaving,
          ),
      ],
    );
  }
}

class _MuscleRow extends StatelessWidget {
  const _MuscleRow({
    required this.fatigue,
    required this.option,
    required this.isSaving,
  });

  final MuscleFatigue fatigue;
  final AdjustmentOption option;
  final bool isSaving;

  String get _status {
    final String now = '${fatigue.shownPercent.round()}%';
    if (fatigue.isReady) return '$now · Ready';
    final String wait = 'ready in ${fatigue.hoursUntilReady.ceil()} h';
    return fatigue.isOverreached ? '$now · Overreached, $wait' : '$now · $wait';
  }

  String get _whyNot {
    switch (option.block) {
      case AdjustmentBlock.notTrainedRecently:
        return 'Not trained in 7 days';
      case AdjustmentBlock.usedRecently:
        final DateTime next = option.nextAllowedAt!.toLocal();
        return 'Used · again ${DateFormat('EEE, MMM d').format(next)}';
      case AdjustmentBlock.nothingToChange:
      case null:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextStyle dim = LiftText.bodyMedium.copyWith(
      color: LiftColors.textDim,
    );
    return Padding(
      key: AdjustFatigueSheet.rowKey(fatigue.muscle),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        // Side by side when both fit; at large text sizes the right side
        // drops under the name instead of squeezing it.
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: <Widget>[
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  MuscleStimulus.getDisplayName(fatigue.muscle),
                  style: LiftText.titleMedium.copyWith(
                    color: LiftColors.textPrimary,
                  ),
                ),
                Text(_status, style: dim),
              ],
            ),
            if (option.isAllowed)
              TextButton(
                key: AdjustFatigueSheet.changeKey(fatigue.muscle),
                onPressed: isSaving ? null : () => _change(context),
                child: const Text('CHANGE'),
              )
            else
              Text(_whyNot, style: dim),
          ],
        ),
      ),
    );
  }

  Future<void> _change(BuildContext context) async {
    final FatigueAdjustmentCubit cubit = context.read<FatigueAdjustmentCubit>();
    final int? delta = await showDialog<int>(
      context: context,
      builder: (_) => _AdjustDialog(fatigue: fatigue, option: option),
    );
    if (delta != null) await cubit.adjust(fatigue.muscle, delta);
  }
}

/// Picks the points for one muscle; pops them, or null when cancelled.
class _AdjustDialog extends StatefulWidget {
  const _AdjustDialog({required this.fatigue, required this.option});

  final MuscleFatigue fatigue;
  final AdjustmentOption option;

  @override
  State<_AdjustDialog> createState() => _AdjustDialogState();
}

class _AdjustDialogState extends State<_AdjustDialog> {
  static const List<int> _steps = <int>[-5, -1, 1, 5];

  int _delta = 0;

  bool _canStep(int step) {
    final int next = _delta + step;
    return next == 0 || widget.option.allows(next);
  }

  String get _preview {
    final String now = '${widget.fatigue.shownPercent.round()}%';
    if (_delta == 0) return now;
    final int after = AdjustmentRules.shownAfter(
      widget.fatigue,
      _delta,
    ).round();
    final bool ready = AdjustmentRules.isReadyAfter(widget.fatigue, _delta);
    return '$now → $after%${ready ? ' · Ready' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      // A phone held sideways is too short for it, more so with large text.
      scrollable: true,
      title: Text(MuscleStimulus.getDisplayName(widget.fatigue.muscle)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            _preview,
            style: LiftText.titleLarge.copyWith(color: LiftColors.textPrimary),
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              for (final int step in _steps) ...<Widget>[
                if (step != _steps.first) const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    key: AdjustFatigueSheet.stepKey(step),
                    style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: _canStep(step)
                        ? () => setState(() => _delta += step)
                        : null,
                    child: Text(step > 0 ? '+$step' : '−${-step}'),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Now allowed: −${widget.option.maxRemove} to '
            '+${widget.option.maxAdd}. After saving, this muscle can change '
            'again in 7 days.',
            style: LiftText.bodyMedium.copyWith(color: LiftColors.textDim),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          key: AdjustFatigueSheet.saveKey,
          onPressed: _delta == 0
              ? null
              : () => Navigator.of(context).pop(_delta),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
