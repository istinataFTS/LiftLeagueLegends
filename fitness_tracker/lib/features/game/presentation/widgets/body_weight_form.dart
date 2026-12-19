import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/themes/lift_theme.dart';
import '../../../../core/utils/weight_unit_utils.dart';
import '../../../../domain/entities/app_settings.dart';
import '../../../../domain/entities/body_weight.dart';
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
  static double? parseKg(String text, WeightUnit unit) {
    final double? value = double.tryParse(text.trim().replaceAll(',', '.'));
    if (value == null) return null;
    final double kg = WeightUnitUtils.toStoredKilograms(value, unit);
    // Round to the stored precision before checking the range, so "30.0"
    // in kg is not lost to floating point.
    final double rounded = (kg * 10).roundToDouble() / 10;
    return BodyWeight.isAllowedKg(rounded) ? rounded : null;
  }

  @override
  State<BodyWeightForm> createState() => _BodyWeightFormState();
}

class _BodyWeightFormState extends State<BodyWeightForm> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialKg == null
        ? ''
        : WeightUnitUtils.formatInputValueFromStoredKilograms(
            widget.initialKg!,
            widget.unit,
          ),
  );
  String? _error;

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
    String inUnit(double kg) => WeightUnitUtils.formatNumber(
      WeightUnitUtils.fromStoredKilograms(kg, widget.unit).roundToDouble(),
    );
    return GameStrings.weightRangeError(
      inUnit(BodyWeight.minKg),
      inUnit(BodyWeight.maxKg),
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
