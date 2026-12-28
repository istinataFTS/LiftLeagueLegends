import '../../../domain/entities/fatigue_adjustment.dart';

class SupabaseFatigueAdjustmentDto {
  const SupabaseFatigueAdjustmentDto({
    required this.id,
    required this.userId,
    required this.muscle,
    required this.deltaPoints,
    required this.madeAt,
  });

  factory SupabaseFatigueAdjustmentDto.fromMap(Map<String, dynamic> map) {
    return SupabaseFatigueAdjustmentDto(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      muscle: map['muscle'] as String,
      deltaPoints: (map['delta_points'] as num).toInt(),
      madeAt: DateTime.parse(map['made_at'] as String).toUtc(),
    );
  }

  factory SupabaseFatigueAdjustmentDto.fromEntity(
    String userId,
    FatigueAdjustment adjustment,
  ) => SupabaseFatigueAdjustmentDto(
    id: adjustment.id,
    userId: userId,
    muscle: adjustment.muscle,
    deltaPoints: adjustment.deltaPoints,
    madeAt: adjustment.madeAt.toUtc(),
  );

  final String id;
  final String userId;
  final String muscle;
  final int deltaPoints;
  final DateTime madeAt;

  Map<String, dynamic> toMap() => <String, dynamic>{
    'id': id,
    'user_id': userId,
    'muscle': muscle,
    'delta_points': deltaPoints,
    'made_at': madeAt.toUtc().toIso8601String(),
  };

  FatigueAdjustment toEntity() => FatigueAdjustment(
    id: id,
    muscle: muscle,
    deltaPoints: deltaPoints,
    madeAt: madeAt,
  );
}
