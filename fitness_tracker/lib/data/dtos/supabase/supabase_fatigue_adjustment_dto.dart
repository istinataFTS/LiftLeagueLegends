import '../../../domain/entities/fatigue_adjustment.dart';

class SupabaseFatigueAdjustmentDto {
  const SupabaseFatigueAdjustmentDto({
    required this.id,
    required this.userId,
    required this.muscle,
    required this.deltaPoints,
    required this.createdAt,
  });

  factory SupabaseFatigueAdjustmentDto.fromMap(Map<String, dynamic> map) {
    return SupabaseFatigueAdjustmentDto(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      muscle: map['muscle'] as String,
      deltaPoints: (map['delta_points'] as num).toInt(),
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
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
    createdAt: adjustment.createdAt.toUtc(),
  );

  final String id;
  final String userId;
  final String muscle;
  final int deltaPoints;
  final DateTime createdAt;

  Map<String, dynamic> toMap() => <String, dynamic>{
    'id': id,
    'user_id': userId,
    'muscle': muscle,
    'delta_points': deltaPoints,
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  FatigueAdjustment toEntity() => FatigueAdjustment(
    id: id,
    muscle: muscle,
    deltaPoints: deltaPoints,
    createdAt: createdAt,
  );
}
