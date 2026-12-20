import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/themes/lift_theme.dart';
import '../../../../core/utils/weight_unit_utils.dart';
import '../../../../domain/entities/app_settings.dart';
import '../../../../domain/entities/body_weight.dart';
import '../career_format.dart';
import '../game_strings.dart';

class BodyWeightFormKeys {
  const BodyWeightFormKeys._();

  static const Key field = ValueKey<String>('body_weight_field');
  static const Key save = ValueKey<String>('body_weight_save');
}

/// One field for the body weight in the user's unit, checked against the
/// 30–300 kg range, and a Save button. Hands back kilograms.
class BodyWeightForm extends StatefulWidget {
  const BodyWeightForm({
    required this.unit,
    required this.onSubmit,
    this.initialKg,
    this.isSaving = false,
    this.autofocus = false,
    super.key,
  });

  final WeightUnit unit;
  final ValueChanged<double> onSubmit;
  final double? initialKg;
  final bool isSaving;
  final bool autofocus;

  /// The entered text in [unit] as kilograms, or null when it isn't a weight
  /// the game accepts.
  ///
  /// The entry keeps one decimal in the unit it was typed in. Rounding the
  /// kilograms instead turned 180 lb into 81.6 kg, shown back as 179.9 lb.
  static double? parseKg(String text, WeightUnit unit) {
    final double? value = double.tryParse(text.trim().replaceAll(',', '.'));
    if (value == null) return null;
    final double entered = (value * 10).roundToDouble() / 10;
    final double kg = WeightUnitUtils.toStoredKilograms(entered, unit);
    return BodyWeight.isAllowedKg(kg) ? kg : null;
  }

  /// The allowed range in [unit] as whole numbers, rounded inwards so both
  /// ends are accepted: 30–300 kg, 67–661 lb (66 lb is 29.9 kg).
  static (int, int) rangeIn(WeightUnit unit) {
    final double min = WeightUnitUtils.fromStoredKilograms(
      BodyWeight.minKg,
      unit,
    );
    final double max = WeightUnitUtils.fromStoredKilograms(
      BodyWeight.maxKg,
      unit,
    );
    // Guard the floor and ceiling against a conversion that lands a hair
    // off a whole number.
    return ((min - 1e-9).ceil(), (max + 1e-9).floor());
  }

  @override
  State<BodyWeightForm> createState() => _BodyWeightFormState();
}

class _BodyWeightFormState extends State<BodyWeightForm> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialKg == null
        ? ''
        : CareerFormat.weightNumber(widget.initialKg!, widget.unit),
  );
  String? _error;

  @override
  void didUpdateWidget(BodyWeightForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The gate stays mounted while the user changes kg/lb on the Training
    // side; a number typed in the old unit must not be saved in the new one.
    if (oldWidget.unit == widget.unit) return;
    final double? value = double.tryParse(
      _controller.text.trim().replaceAll(',', '.'),
    );
    _controller.text = value == null
        ? ''
        : CareerFormat.weightNumber(
            WeightUnitUtils.toStoredKilograms(value, oldWidget.unit),
            widget.unit,
          );
    _error = null;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final double? kg = BodyWeightForm.parseKg(_controller.text, widget.unit);
    if (kg == null) {
      setState(() => _error = _rangeError());
      return;
    }
    setState(() => _error = null);
    widget.onSubmit(kg);
  }

  String _rangeError() {
    final (int min, int max) = BodyWeightForm.rangeIn(widget.unit);
    return GameStrings.weightRangeError(
      '$min',
      '$max',
      WeightUnitUtils.unitLabel(widget.unit),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextField(
          key: BodyWeightFormKeys.field,
          controller: _controller,
          autofocus: widget.autofocus,
          enabled: !widget.isSaving,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
          ],
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          style: LiftText.titleMedium.copyWith(
            color: LiftColors.textPrimary,
            fontFeatures: LiftText.dataFeatures,
          ),
          decoration: InputDecoration(
            labelText: WeightUnitUtils.inputLabel(widget.unit),
            errorText: _error,
            suffixText: WeightUnitUtils.unitLabel(widget.unit),
          ),
        ),
        const SizedBox(height: 16),
        ElevatedButton(
          key: BodyWeightFormKeys.save,
          onPressed: widget.isSaving ? null : _submit,
          child: widget.isSaving
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(GameStrings.save.toUpperCase()),
        ),
      ],
    );
  }
}

/// Asks for a new body weight. Returns kilograms, or null when cancelled.
Future<double?> showBodyWeightDialog(
  BuildContext context, {
  required WeightUnit unit,
  double? initialKg,
}) {
  return showDialog<double>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: const Text(GameStrings.weightTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              GameStrings.weightDialogBody,
              style: LiftText.bodySmall.copyWith(color: LiftColors.textDim),
            ),
            const SizedBox(height: 12),
            BodyWeightForm(
              unit: unit,
              initialKg: initialKg,
              autofocus: true,
              onSubmit: (double kg) => Navigator.of(dialogContext).pop(kg),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text(GameStrings.cancel),
        ),
      ],
    ),
  );
}
