import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/constants/app_strings.dart';
import '../../../../core/themes/lift_theme.dart';
import '../../../../core/time/clock.dart';
import '../../../../core/time/system_clock.dart';
import '../../../../core/utils/macro_calculator.dart';
import '../../../../core/utils/week_date_utils.dart';
import '../../../../domain/entities/nutrition_log.dart';
import '../../../../presentation/widgets/macro_composition_bar.dart';
import '../../application/nutrition_log_bloc.dart';
import 'shared/log_action_bar.dart';
import 'shared/log_numeric_keypad.dart';
import 'shared/log_stepper_field.dart';
import 'shared/log_today_so_far_card.dart';
import '../../../../presentation/shared/widgets/macro_label.dart';

/// Which macro the in-layout keypad is currently editing.
enum _MacroField { protein, carbs, fats }

class LogMacrosTab extends StatefulWidget {
  const LogMacrosTab({
    super.key,
    this.initialDate,
    this.showSuccessFeedback = true,
    this.onLoggedSuccess,
    this.clock = const SystemClock(),
  });

  /// The day to log to. When null, entries go to the current day.
  final DateTime? initialDate;
  final bool showSuccessFeedback;
  final ValueChanged<DateTime>? onLoggedSuccess;
  final Clock clock;

  @override
  State<LogMacrosTab> createState() => _LogMacrosTabState();
}

class _LogMacrosTabState extends State<LogMacrosTab> {
  static const num _macroStep = 5;
  static const int _maxIntegerDigits = 4;

  final Uuid _uuid = const Uuid();

  double _protein = 0;
  double _carbs = 0;
  double _fats = 0;
  bool _logCooldownActive = false;
  _MacroField? _editingField;
  Timer? _logCooldownTimer;

  StreamSubscription<NutritionLogUiEffect>? _nutritionEffectsSub;

  /// Read on every use rather than stored at `initState`: the shell keeps
  /// this page alive and builds it ahead of time, so a stored "today" would
  /// still be yesterday after midnight and new entries would land on it.
  DateTime get _selectedDate => widget.initialDate ?? widget.clock.now();

  @override
  void initState() {
    super.initState();

    final NutritionLogBloc nutritionBloc = context.read<NutritionLogBloc>();

    // D7: One-shot load of the selected date so "Today so far" can populate
    // when the standalone Log page opens this tab first. Guard against double
    // load — if the bloc already holds this date, skip.
    final NutritionLogState current = nutritionBloc.state;
    final bool alreadyLoadedForDate =
        current is DailyLogsLoaded &&
        WeekDateUtils.isSameDay(current.date, _selectedDate);
    if (!alreadyLoadedForDate) {
      nutritionBloc.add(LoadDailyLogsEvent(_selectedDate));
    }

    _nutritionEffectsSub = nutritionBloc.effects.listen((
      NutritionLogUiEffect effect,
    ) {
      if (!mounted) return;

      if (effect is NutritionLogSuccessEffect) {
        if (widget.showSuccessFeedback) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(effect.message),
              backgroundColor: LiftColors.success,
              behavior: SnackBarBehavior.floating,
              margin: const EdgeInsets.all(20),
            ),
          );
        }

        widget.onLoggedSuccess?.call(_selectedDate);

        // Retain entered macros — short cooldown prevents accidental double-log.
        setState(() => _logCooldownActive = true);
        _logCooldownTimer?.cancel();
        _logCooldownTimer = Timer(const Duration(milliseconds: 1200), () {
          if (mounted) setState(() => _logCooldownActive = false);
        });
      }
    });
  }

  @override
  void didUpdateWidget(covariant LogMacrosTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Rebuilt by its page (a segment tap, say): a tab kept alive across
    // midnight catches up to the new day without waiting for a sync.
    if (widget.initialDate == null) {
      context.read<NutritionLogBloc>().add(const CatchUpToTodayEvent());
    }
  }

  @override
  void dispose() {
    _nutritionEffectsSub?.cancel();
    _logCooldownTimer?.cancel();
    super.dispose();
  }

  void _setEditingField(_MacroField? field) {
    setState(() => _editingField = field);
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<NutritionLogBloc, NutritionLogState>(
      listener: (BuildContext context, NutritionLogState state) {
        if (state is NutritionLogError) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.message),
              backgroundColor: LiftColors.error,
              behavior: SnackBarBehavior.floating,
              margin: const EdgeInsets.all(20),
            ),
          );
        }
      },
      builder: (BuildContext context, NutritionLogState nutritionState) {
        final bool isLoading = nutritionState is NutritionLogLoading;
        final bool canLog =
            (_protein > 0 || _carbs > 0 || _fats > 0) && !_logCooldownActive;

        return Column(
          children: <Widget>[
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _buildMacroRow(
                      kind: MacroKind.protein,
                      value: _protein,
                      onChanged: (num v) =>
                          setState(() => _protein = v.toDouble()),
                      onTapValue: () => _setEditingField(_MacroField.protein),
                    ),
                    const Divider(color: LiftColors.rule),
                    _buildMacroRow(
                      kind: MacroKind.carbs,
                      value: _carbs,
                      onChanged: (num v) =>
                          setState(() => _carbs = v.toDouble()),
                      onTapValue: () => _setEditingField(_MacroField.carbs),
                    ),
                    const Divider(color: LiftColors.rule),
                    _buildMacroRow(
                      kind: MacroKind.fats,
                      value: _fats,
                      onChanged: (num v) =>
                          setState(() => _fats = v.toDouble()),
                      onTapValue: () => _setEditingField(_MacroField.fats),
                    ),
                    const SizedBox(height: 8),
                    LogTodaySoFarCard(
                      state: nutritionState,
                      selectedDate: _selectedDate,
                    ),
                  ],
                ),
              ),
            ),
            _editingField != null
                ? _buildKeypadDock(_editingField!)
                : _buildDock(canLog: canLog, isLoading: isLoading),
          ],
        );
      },
    );
  }

  // ─── Macro row (swatch + name + stepper) (spec §5.4) ──────────────────────

  Widget _buildMacroRow({
    required MacroKind kind,
    required double value,
    required ValueChanged<num> onChanged,
    required VoidCallback onTapValue,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          // Fixed width — matches the swatch(10) + gap(10) + old label(64)
          // this replaces, so the stepper stays aligned regardless of label
          // length (PROTEIN/CARBS/FATS render at different widths).
          SizedBox(
            width: 84,
            child: MacroLabel(kind: kind, variant: MacroLabelVariant.header),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: LogStepperField(
              key: Key('macrosStepper-${kind.label}'),
              label: 'grams',
              value: value,
              step: _macroStep,
              allowDecimal: true,
              accentColor: kind.color,
              onChanged: onChanged,
              onTapValue: onTapValue,
              dense: true,
            ),
          ),
        ],
      ),
    );
  }

  // ─── Dock (normal + keypad) ───────────────────────────────────────────────

  Widget _buildDock({required bool canLog, required bool isLoading}) {
    return LogActionBar(
      ctaLabel: AppStrings.logMacrosButton,
      ctaIcon: Icons.local_fire_department,
      canSubmit: canLog,
      isLoading: isLoading,
      onSubmit: _handleLogMacros,
      previewSlot: _buildDockPreview(),
    );
  }

  Widget _buildDockPreview() {
    final double calories = MacroCalculator.calculateCalories(
      protein: _protein,
      carbs: _carbs,
      fat: _fats,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: <Widget>[
            Text(
              '${calories.round()}',
              style: LiftText.dataHero.copyWith(
                color: LiftColors.textPrimary,
                fontFeatures: LiftText.dataFeatures,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'KCAL THIS ENTRY',
              style: LiftText.labelLarge.copyWith(color: LiftColors.textDim),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Semantics(
          label: 'This entry macro composition',
          child: MacroCompositionBar(
            proteinGrams: _protein,
            carbsGrams: _carbs,
            fatsGrams: _fats,
          ),
        ),
      ],
    );
  }

  Widget _buildKeypadDock(_MacroField field) {
    final double seed = switch (field) {
      _MacroField.protein => _protein,
      _MacroField.carbs => _carbs,
      _MacroField.fats => _fats,
    };
    final String label = switch (field) {
      _MacroField.protein => 'protein',
      _MacroField.carbs => 'carbs',
      _MacroField.fats => 'fats',
    };

    // No border here — LogNumericKeypad already paints its own top-only
    // seam; drawing a second one here doubled the hairline.
    return Container(
      decoration: const BoxDecoration(color: LiftColors.background),
      child: SafeArea(
        top: false,
        child: LogNumericKeypad(
          initialValue: seed,
          label: label,
          unitSuffix: 'g',
          allowDecimal: true,
          maxIntegerDigits: _maxIntegerDigits,
          onChanged: (num value) {
            setState(() {
              final double v = value.toDouble();
              switch (field) {
                case _MacroField.protein:
                  _protein = v;
                  break;
                case _MacroField.carbs:
                  _carbs = v;
                  break;
                case _MacroField.fats:
                  _fats = v;
                  break;
              }
            });
          },
          onDone: () => _setEditingField(null),
        ),
      ),
    );
  }

  // ─── Log handler ──────────────────────────────────────────────────────────

  void _handleLogMacros() {
    final double calories = MacroCalculator.calculateCalories(
      protein: _protein,
      carbs: _carbs,
      fat: _fats,
    );

    final NutritionLog nutritionLog = NutritionLog(
      id: _uuid.v4(),
      mealId: null,
      mealName: 'Direct Macro Entry',
      gramsConsumed: null,
      proteinGrams: _protein,
      carbsGrams: _carbs,
      fatGrams: _fats,
      calories: calories,
      loggedAt: _combineDateWithCurrentTime(_selectedDate),
      createdAt: widget.clock.now(),
    );

    context.read<NutritionLogBloc>().add(AddNutritionLogEvent(nutritionLog));
  }

  DateTime _combineDateWithCurrentTime(DateTime date) {
    final DateTime now = widget.clock.now();
    return DateTime(
      date.year,
      date.month,
      date.day,
      now.hour,
      now.minute,
      now.second,
      now.millisecond,
      now.microsecond,
    );
  }
}
