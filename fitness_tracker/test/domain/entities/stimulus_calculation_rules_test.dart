import 'package:fitness_tracker/domain/entities/stimulus_calculation_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StimulusCalculationRules.effectiveLoad', () {
    test('adds the bodyweight per-rep floor (25 kg) to external weight', () {
      expect(StimulusCalculationRules.effectiveLoad(0.0), closeTo(25.0, 1e-9));
      expect(
        StimulusCalculationRules.effectiveLoad(100.0),
        closeTo(125.0, 1e-9),
      );
    });
  });
}
