import '../../../domain/entities/body_weight.dart';

/// A `player_body_weights` row. Also the shape of the phone copy
/// (`session.body_weight`), so the copy carries whose weight it is.
class SupabaseBodyWeightDto {
  const SupabaseBodyWeightDto({
    required this.userId,
    required this.weightKg,
    required this.weighedAt,
    required this.isVisible,
  });

  final String userId;
  final double weightKg;
  final DateTime weighedAt;
  final bool isVisible;

  factory SupabaseBodyWeightDto.fromMap(Map<String, dynamic> map) {
    return SupabaseBodyWeightDto(
      userId: map['user_id'] as String,
      // Postgres sends a whole number without a decimal point.
      weightKg: (map['weight_kg'] as num).toDouble(),
      weighedAt: DateTime.parse(map['weighed_at'] as String).toUtc(),
      isVisible: map['is_visible'] as bool? ?? true,
    );
  }

  factory SupabaseBodyWeightDto.fromEntity(String userId, BodyWeight entity) {
    return SupabaseBodyWeightDto(
      userId: userId,
      weightKg: entity.weightKg,
      weighedAt: entity.weighedAt.toUtc(),
      isVisible: entity.isVisible,
    );
  }

  BodyWeight toEntity() {
    return BodyWeight(
      weightKg: weightKg,
      weighedAt: weighedAt,
      isVisible: isVisible,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'user_id': userId,
      'weight_kg': weightKg,
      'weighed_at': weighedAt.toIso8601String(),
      'is_visible': isVisible,
    };
  }
}
