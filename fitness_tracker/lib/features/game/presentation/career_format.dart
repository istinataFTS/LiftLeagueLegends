import 'package:intl/intl.dart';

import '../../../core/utils/weight_unit_utils.dart';
import '../../../domain/entities/app_settings.dart';
import '../../../domain/entities/career_records.dart';
import '../../../domain/entities/personal_record.dart';
import 'game_strings.dart';

/// How Career shows weights and records.
class CareerFormat {
  const CareerFormat._();

  /// `100 kg × 5`, or `2 × 40 kg × 8` for a dumbbell press (logged per
  /// dumbbell).
  static String set(PersonalRecord record, WeightUnit unit) {
    final String weight = WeightUnitUtils.formatForDisplay(
      record.weightKg,
      unit,
    );
    final String load = CareerRecords.isDumbbellPress(record)
        ? '2 × $weight'
        : weight;
    return '$load × ${record.reps}';
  }

  /// Which chest lift the Chest card is showing.
  static String chestLift(PersonalRecord record) =>
      CareerRecords.isDumbbellPress(record)
      ? GameStrings.inclineDumbbellPress
      : GameStrings.benchPress;

  static String date(DateTime date) => DateFormat('d MMM yyyy').format(date);

  /// A body weight in [unit], e.g. `180 lbs`.
  static String weight(double kilograms, WeightUnit unit) =>
      '${weightNumber(kilograms, unit)} ${WeightUnitUtils.unitLabel(unit)}';

  /// A body weight in [unit] to one decimal, without the unit. Weights are
  /// stored in kilograms, so 180 lb comes back as 179.99999… lb; rounding
  /// first shows the number the user typed.
  static String weightNumber(double kilograms, WeightUnit unit) {
    final double inUnit = WeightUnitUtils.fromStoredKilograms(kilograms, unit);
    return WeightUnitUtils.formatNumber((inUnit * 10).roundToDouble() / 10);
  }
}
