import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/themes/lift_theme.dart';
import '../../../settings/presentation/settings_scope.dart';
import '../../application/body_weight_cubit.dart';
import '../game_strings.dart';
import '../widgets/body_weight_form.dart';
import '../widgets/game_page_frame.dart';

/// Shown in place of the Game pages while the body weight is missing or
/// older than two months. Training stays a swipe away.
class BodyWeightGatePage extends StatelessWidget {
  const BodyWeightGatePage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<BodyWeightCubit, BodyWeightState>(
      listenWhen: (BodyWeightState a, BodyWeightState b) =>
          b.errorMessage != null && a.errorMessage != b.errorMessage,
      listener: (BuildContext context, BodyWeightState state) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(state.errorMessage!)));
        context.read<BodyWeightCubit>().clearError();
      },
      builder: (BuildContext context, BodyWeightState state) {
        return GamePageFrame(
          title: GameStrings.weightTitle,
          children: <Widget>[
            const SizedBox(height: 12),
            Text(
              GameStrings.weightGateBody,
              style: LiftText.bodyMedium.copyWith(
                color: LiftColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              // Shown to others from the first save unless hidden before.
              state.weight?.isVisible ?? true
                  ? GameStrings.weightGateVisible
                  : GameStrings.weightGateHidden,
              style: LiftText.bodyMedium.copyWith(
                color: LiftColors.textSecondary,
              ),
            ),
            const SizedBox(height: 24),
            BodyWeightForm(
              unit: SettingsScope.weightUnitOf(context),
              initialKg: state.weight?.weightKg,
              isSaving: state.isSaving,
              onSubmit: context.read<BodyWeightCubit>().save,
            ),
          ],
        );
      },
    );
  }
}
