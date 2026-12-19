import 'package:flutter/material.dart';

import '../../../../core/themes/lift_theme.dart';
import '../../../../presentation/shared/widgets/player_avatar.dart';
import '../game_strings.dart';

/// Keys the Career tests find.
class CareerKeys {
  const CareerKeys._();

  static const Key photo = ValueKey<String>('career_photo');
  static const Key weight = ValueKey<String>('career_weight');
  static const Key weightVisibility = ValueKey<String>(
    'career_weight_visibility',
  );
  static const Key searchField = ValueKey<String>('career_search_field');
}

/// A player's photo, username and body weight. The signed-in player's own
/// card is editable: tap the photo or the weight, or the eye to show or
/// hide the weight.
class CareerPlayerCard extends StatelessWidget {
  const CareerPlayerCard({
    required this.username,
    required this.photoUrl,
    required this.weightText,
    this.isUpdatingPhoto = false,
    this.onPhotoTap,
    this.onWeightTap,
    this.isWeightVisible,
    this.onToggleWeightVisibility,
    super.key,
  });

  static const double photoSize = 72;

  final String username;
  final String? photoUrl;
  final String weightText;
  final bool isUpdatingPhoto;
  final VoidCallback? onPhotoTap;
  final VoidCallback? onWeightTap;

  /// Null on another player's card (no eye button).
  final bool? isWeightVisible;
  final VoidCallback? onToggleWeightVisibility;

  @override
  Widget build(BuildContext context) {
    final bool? visible = isWeightVisible;

    return Row(
      children: <Widget>[
        Semantics(
          button: onPhotoTap != null,
          label: onPhotoTap == null ? null : GameStrings.changePhoto,
          child: GestureDetector(
            key: CareerKeys.photo,
            onTap: isUpdatingPhoto ? null : onPhotoTap,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                PlayerAvatar(
                  photoUrl: photoUrl,
                  size: photoSize,
                  backgroundColor: LiftColors.surfaceRaised,
                  iconColor: LiftColors.textDim,
                ),
                if (isUpdatingPhoto)
                  const SizedBox.square(
                    dimension: 28,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                username,
                style: LiftText.titleLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Row(
                children: <Widget>[
                  Flexible(
                    child: InkWell(
                      key: CareerKeys.weight,
                      onTap: onWeightTap,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          weightText,
                          style: LiftText.dataMeta.copyWith(
                            color: LiftColors.textSecondary,
                            fontFeatures: LiftText.dataFeatures,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (visible != null)
                    IconButton(
                      key: CareerKeys.weightVisibility,
                      onPressed: onToggleWeightVisibility,
                      tooltip: visible
                          ? GameStrings.hideWeight
                          : GameStrings.showWeight,
                      iconSize: 18,
                      color: LiftColors.textDim,
                      icon: Icon(
                        visible
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
