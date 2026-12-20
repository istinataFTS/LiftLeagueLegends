import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/themes/lift_theme.dart';
import '../../../../domain/entities/app_settings.dart';
import '../../../../domain/entities/body_weight.dart';
import '../../../../domain/entities/user_profile.dart';
import '../../../../domain/entities/user_profile_summary.dart';
import '../../../settings/presentation/settings_scope.dart';
import '../../application/body_weight_cubit.dart';
import '../../application/career_cubit.dart';
import '../../application/player_search_cubit.dart';
import '../career_format.dart';
import '../game_strings.dart';
import '../widgets/body_weight_form.dart';
import '../widgets/career_player_card.dart';
import '../widgets/career_sections.dart';
import '../widgets/game_page_frame.dart';
import '../widgets/photo_source_sheet.dart';
import '../widgets/player_search_results.dart';
import 'all_records_page.dart';
import 'player_career_page.dart';

/// The player's own record — photo, weight, points, PRs, honors — and the
/// search for other players. Typing in the search replaces the record with
/// the results until the field is cleared.
class CareerPage extends StatelessWidget {
  const CareerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: <BlocListener<dynamic, dynamic>>[
        BlocListener<CareerCubit, CareerState>(
          listenWhen: (CareerState a, CareerState b) =>
              b.errorMessage != null && a.errorMessage != b.errorMessage,
          listener: (BuildContext context, CareerState state) {
            _showMessage(context, state.errorMessage!);
            context.read<CareerCubit>().clearError();
          },
        ),
        BlocListener<BodyWeightCubit, BodyWeightState>(
          listenWhen: (BodyWeightState a, BodyWeightState b) =>
              b.errorMessage != null && a.errorMessage != b.errorMessage,
          listener: (BuildContext context, BodyWeightState state) {
            _showMessage(context, state.errorMessage!);
            context.read<BodyWeightCubit>().clearError();
          },
        ),
      ],
      child: GamePageFrame(
        title: GameStrings.careerTitle,
        children: <Widget>[
          const SizedBox(height: 16),
          const _SearchField(),
          const SizedBox(height: 20),
          BlocBuilder<PlayerSearchCubit, PlayerSearchState>(
            builder: (BuildContext context, PlayerSearchState search) {
              if (search.status != PlayerSearchStatus.idle) {
                return PlayerSearchResults(
                  state: search,
                  onOpen: (UserProfileSummary player) => Navigator.of(
                    context,
                  ).push(PlayerCareerPage.route(player)),
                );
              }
              return const _OwnCareer();
            },
          ),
        ],
      ),
    );
  }

  static void _showMessage(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _SearchField extends StatefulWidget {
  const _SearchField();

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  // The search outlives this page: the weight gate can take the Game pages
  // down and bring them back mid-search, so the field starts from it.
  late final TextEditingController _controller = TextEditingController(
    text: context.read<PlayerSearchCubit>().state.query,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: CareerKeys.searchField,
      controller: _controller,
      style: LiftText.bodyMedium.copyWith(color: LiftColors.textPrimary),
      textInputAction: TextInputAction.search,
      onChanged: context.read<PlayerSearchCubit>().queryChanged,
      decoration: InputDecoration(
        hintText: GameStrings.searchHint,
        hintStyle: LiftText.bodyMedium.copyWith(color: LiftColors.textFaint),
        isDense: true,
        prefixIcon: const Icon(
          Icons.search,
          size: 16,
          color: LiftColors.textDim,
        ),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _controller,
          builder: (BuildContext context, TextEditingValue value, _) =>
              value.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  icon: const Icon(Icons.close, size: 16),
                  color: LiftColors.textDim,
                  onPressed: () {
                    _controller.clear();
                    context.read<PlayerSearchCubit>().clear();
                  },
                ),
        ),
      ),
    );
  }
}

class _OwnCareer extends StatelessWidget {
  const _OwnCareer();

  @override
  Widget build(BuildContext context) {
    final WeightUnit unit = SettingsScope.weightUnitOf(context);
    final CareerState career = context.watch<CareerCubit>().state;
    final BodyWeightState weight = context.watch<BodyWeightCubit>().state;
    final UserProfile? profile = career.profile;
    final BodyWeight? bodyWeight = weight.weight;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        CareerPlayerCard(
          username: profile?.username ?? '',
          photoUrl: profile?.avatarUrl,
          isUpdatingPhoto: career.isUpdatingPhoto,
          onPhotoTap: () => _changePhoto(context, profile),
          weightText: bodyWeight == null
              ? GameStrings.weightNotSet
              : CareerFormat.weight(bodyWeight.weightKg, unit),
          onWeightTap: weight.isSaving
              ? null
              : () => _editWeight(context, unit, bodyWeight),
          isWeightVisible: bodyWeight?.isVisible,
          onToggleWeightVisibility: bodyWeight == null || weight.isSaving
              ? null
              : () => context.read<BodyWeightCubit>().setVisible(
                  !bodyWeight.isVisible,
                ),
        ),
        CareerSections(
          records: career.records,
          unit: unit,
          onOpenAllRecords: () => Navigator.of(
            context,
          ).push(AllRecordsPage.route(records: career.records)),
        ),
      ],
    );
  }

  Future<void> _changePhoto(BuildContext context, UserProfile? profile) async {
    final CareerCubit cubit = context.read<CareerCubit>();
    final PhotoSheetAction? action = await showPhotoSourceSheet(
      context,
      hasPhoto: profile?.avatarUrl != null,
    );
    switch (action) {
      case PhotoSheetAction.gallery:
        await cubit.changePhoto(PhotoSource.gallery);
      case PhotoSheetAction.camera:
        await cubit.changePhoto(PhotoSource.camera);
      case PhotoSheetAction.remove:
        await cubit.removePhoto();
      case null:
        break;
    }
  }

  Future<void> _editWeight(
    BuildContext context,
    WeightUnit unit,
    BodyWeight? current,
  ) async {
    final BodyWeightCubit cubit = context.read<BodyWeightCubit>();
    final double? kg = await showBodyWeightDialog(
      context,
      unit: unit,
      initialKg: current?.weightKg,
    );
    if (kg != null) await cubit.save(kg);
  }
}
