import 'package:fitness_tracker/domain/entities/body_weight.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final DateTime weighedAt = DateTime.utc(2026, 10, 1, 12);

  BodyWeight weight() => BodyWeight(weightKg: 82.5, weighedAt: weighedAt);

  group('BodyWeight.isStaleAt', () {
    test('is fresh 59 days after weighing', () {
      expect(
        weight().isStaleAt(weighedAt.add(const Duration(days: 59))),
        isFalse,
      );
    });

    test('is still fresh at exactly 60 days', () {
      expect(
        weight().isStaleAt(weighedAt.add(const Duration(days: 60))),
        isFalse,
      );
    });

    test('is stale one minute past 60 days', () {
      expect(
        weight().isStaleAt(weighedAt.add(const Duration(days: 60, minutes: 1))),
        isTrue,
      );
    });
  });

  test('is shown to other players unless hidden', () {
    expect(weight().isVisible, isTrue);
    expect(weight().copyWith(isVisible: false).isVisible, isFalse);
  });

  test('accepts 30 to 300 kg', () {
    expect(BodyWeight.isAllowedKg(30), isTrue);
    expect(BodyWeight.isAllowedKg(300), isTrue);
    expect(BodyWeight.isAllowedKg(29.9), isFalse);
    expect(BodyWeight.isAllowedKg(300.1), isFalse);
  });
}
