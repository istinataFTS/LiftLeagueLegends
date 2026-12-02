import 'package:flutter/painting.dart' show Color;

import '../../../../core/constants/app_strings.dart';
import '../../../../core/constants/muscle_stimulus_constants.dart'
    show MuscleStimulus;
import '../../../../core/themes/lift_theme.dart';
import '../../../../core/utils/week_range_label_formatter.dart';
import '../../../../domain/entities/app_settings.dart';
import '../../../../domain/entities/muscle_visual_data.dart';
import '../../../../domain/entities/time_period.dart';
import '../../application/models/home_dashboard_data.dart';
import '../../application/muscle_visual_bloc.dart';
import '../models/home_view_data.dart';

class HomeViewDataMapper {
  const HomeViewDataMapper._();

  /// Maps the 18 canonical muscle-group keys (from [MuscleStimulus] constants)
  /// to the front-side body overlay assets.  Keys are typed constants — any key
  /// mismatch (slug changed, typo) fails at compile-time, not silently at
  /// runtime.  Merged regions (shoulders, traps) list every PNG they tint so a
  /// single canonical value colours the whole region uniformly.
  static const Map<String, List<String>>
  _frontBodyAssetMap = <String, List<String>>{
    // Shoulders = anterior + lateral deltoid heads (there is no front rear
    // delt; front_sidedelt.png is the lateral head viewed from the front).
    MuscleStimulus.shoulders: <String>[
      'assets/images/body/front_delts.png',
      'assets/images/body/front_sidedelt.png',
    ],
    MuscleStimulus.upperTraps: <String>[
      'assets/images/body/front_uppertraps.png',
    ],
    MuscleStimulus.chest: <String>['assets/images/body/front_chest.png'],
    MuscleStimulus.biceps: <String>['assets/images/body/front_biceps.png'],
    MuscleStimulus.forearms: <String>['assets/images/body/front_forearms.png'],
    MuscleStimulus.abs: <String>['assets/images/body/front_abs.png'],
    MuscleStimulus.obliques: <String>['assets/images/body/front_obliques.png'],
    MuscleStimulus.lovehandles: <String>[
      'assets/images/body/front_lovehandles.png',
    ],
    MuscleStimulus.hipadductors: <String>[
      'assets/images/body/front_hipadductors.png',
    ],
    MuscleStimulus.quads: <String>['assets/images/body/front_quads.png'],
    MuscleStimulus.calves: <String>['assets/images/body/front_calves.png'],
  };

  /// Maps the 18 canonical muscle-group keys to the back-side body overlay
  /// assets.
  static const Map<String, List<String>>
  _backBodyAssetMap = <String, List<String>>{
    // Rear delts are the only deltoid head shown on the back face.
    MuscleStimulus.rearDelts: <String>['assets/images/body/back_reardelt.png'],
    MuscleStimulus.upperTraps: <String>[
      'assets/images/body/back_uppertraps.png',
    ],
    // Lower traps = former middle + lower trap regions.
    MuscleStimulus.lowerTraps: <String>[
      'assets/images/body/back_middletraps.png',
      'assets/images/body/back_lowertraps.png',
    ],
    MuscleStimulus.lats: <String>[
      'assets/images/body/back_lats.png',
      'assets/images/body/back_smalllats.png',
    ],
    MuscleStimulus.triceps: <String>['assets/images/body/back_triceps.png'],
    MuscleStimulus.forearms: <String>['assets/images/body/back_forearms.png'],
    MuscleStimulus.lowerBack: <String>['assets/images/body/back_lowerback.png'],
    MuscleStimulus.glutes: <String>['assets/images/body/back_glutes.png'],
    MuscleStimulus.hipadductors: <String>[
      'assets/images/body/back_hipadductors.png',
    ],
    MuscleStimulus.quads: <String>['assets/images/body/back_quads.png'],
    MuscleStimulus.hamstrings: <String>[
      'assets/images/body/back_hamstring.png',
    ],
    MuscleStimulus.calves: <String>['assets/images/body/back_calves.png'],
  };

  static HomePageViewData map({
    required HomeDashboardData homeData,
    required MuscleVisualState muscleVisualState,
    required AppSettings settings,
    required String userName,
  }) {
    final TimePeriod currentPeriod = _resolveCurrentPeriod(muscleVisualState);
    final MuscleMapMode currentMode = _resolveCurrentMode(muscleVisualState);

    return HomePageViewData(
      greeting: '${AppStrings.hello}, $userName!',
      weekRangeLabel: WeekRangeLabelFormatter.formatForDate(
        DateTime.now(),
        weekStartDay: settings.weekStartDay,
        pattern: 'MMM dd',
        separator: ' — ',
      ),
      nutrition: _mapNutrition(dailyMacros: homeData.dailyMacros),
      progress: _mapProgress(
        weeklySetCount: homeData.weeklySetCount,
        muscleVisualState: muscleVisualState,
        currentPeriod: currentPeriod,
        currentMode: currentMode,
      ),
    );
  }

  static TimePeriod _resolveCurrentPeriod(MuscleVisualState muscleVisualState) {
    if (muscleVisualState is MuscleVisualLoaded) {
      return muscleVisualState.currentPeriod;
    }

    if (muscleVisualState is MuscleVisualLoading) {
      return muscleVisualState.period;
    }

    if (muscleVisualState is MuscleVisualError) {
      return muscleVisualState.period;
    }

    return TimePeriod.month;
  }

  static MuscleMapMode _resolveCurrentMode(
    MuscleVisualState muscleVisualState,
  ) {
    if (muscleVisualState is MuscleVisualLoaded) return muscleVisualState.mode;
    if (muscleVisualState is MuscleVisualLoading) return muscleVisualState.mode;
    if (muscleVisualState is MuscleVisualError) return muscleVisualState.mode;
    return MuscleMapMode.volume;
  }

  /// Passes the day's totals through untouched. An empty day is a real zero
  /// row (`0`, `0g`, `0g`, `0g`) rather than four em-dashes — a mono data row
  /// reads zeros correctly, and the composition bar beneath it needs the
  /// grams to have a coherent all-zero state.
  static HomeMacroStripViewData _mapNutrition({
    required Map<String, double> dailyMacros,
  }) {
    return HomeMacroStripViewData(
      calories: dailyMacros['calories'] ?? 0,
      proteinGrams: dailyMacros['protein'] ?? 0,
      carbsGrams: dailyMacros['carbs'] ?? 0,
      fatsGrams: dailyMacros['fats'] ?? 0,
    );
  }

  /// Collapses any non-user-facing [TimePeriod] to a value the period
  /// dropdown can render. The enum still carries [TimePeriod.today] (used
  /// by the use case for the daily-stimulus read path) and [TimePeriod.week]
  /// (used by the bloc to source Fatigue data), but neither is one of the
  /// dropdown's items — passing them through to [DropdownButton.value]
  /// would crash the build.
  ///
  /// Anything outside the visible set falls back to [TimePeriod.month], the
  /// dropdown's default landing option.
  static TimePeriod _coerceToVisiblePeriod(TimePeriod period) {
    switch (period) {
      case TimePeriod.month:
      case TimePeriod.allTime:
        return period;
      case TimePeriod.today:
      case TimePeriod.week:
        return TimePeriod.month;
    }
  }

  static HomeProgressCardViewData _mapProgress({
    required int weeklySetCount,
    required MuscleVisualState muscleVisualState,
    required TimePeriod currentPeriod,
    required MuscleMapMode currentMode,
  }) {
    final TimePeriod displayPeriod = _coerceToVisiblePeriod(currentPeriod);
    final bool selectorEnabled = muscleVisualState is! MuscleVisualLoading;
    final bool showPeriodSelector = currentMode == MuscleMapMode.volume;

    // In volume mode the period selector now sits on the same row as this
    // title, spelling the period out two centimetres to the right, so the
    // title no longer repeats it — and the row has no width to spare for a
    // repeat at 360dp.
    final String cardTitle = currentMode == MuscleMapMode.fatigue
        ? 'Muscle Fatigue'
        : AppStrings.progress;

    final HomeBodyVisualViewData emptyVisual = HomeBodyVisualViewData(
      frontLayers: const <HomeBodyOverlayViewData>[],
      backLayers: const <HomeBodyOverlayViewData>[],
      subtitle: _bodySubtitle(hasHighlights: false, mode: currentMode),
    );

    if (muscleVisualState is MuscleVisualError) {
      return HomeProgressCardViewData(
        title: cardTitle,
        selectedPeriod: displayPeriod,
        selectorEnabled: selectorEnabled,
        showPeriodSelector: showPeriodSelector,
        muscleMapMode: currentMode,
        bodyVisual: emptyVisual,
        muscleSummary: const <HomeMuscleSummaryItemViewData>[],
        isLoading: false,
        errorMessage: muscleVisualState.message,
      );
    }

    // A reload keeps drawing the figure that was already on screen; the
    // spinner is only for the very first load, when there is nothing yet.
    final Map<String, MuscleVisualData>? muscleData =
        switch (muscleVisualState) {
          MuscleVisualLoaded(:final muscleData) => muscleData,
          MuscleVisualLoading(:final previousMuscleData) => previousMuscleData,
          _ => null,
        };

    if (muscleData == null) {
      return HomeProgressCardViewData(
        title: cardTitle,
        selectedPeriod: displayPeriod,
        selectorEnabled: selectorEnabled,
        showPeriodSelector: showPeriodSelector,
        muscleMapMode: currentMode,
        bodyVisual: emptyVisual,
        muscleSummary: const <HomeMuscleSummaryItemViewData>[],
        isLoading: true,
        errorMessage: null,
      );
    }

    final List<MuscleVisualData> trained =
        muscleData.values
            .where(
              (MuscleVisualData item) =>
                  item.hasTrained && item.totalStimulus > 0,
            )
            .toList()
          ..sort(
            (MuscleVisualData a, MuscleVisualData b) =>
                b.totalStimulus.compareTo(a.totalStimulus),
          );

    final HomeBodyVisualViewData bodyVisual = _mapBodyVisual(
      muscleData,
      mode: currentMode,
    );

    return HomeProgressCardViewData(
      title: cardTitle,
      selectedPeriod: displayPeriod,
      selectorEnabled: selectorEnabled,
      showPeriodSelector: showPeriodSelector,
      muscleMapMode: currentMode,
      bodyVisual: bodyVisual,
      muscleSummary: trained
          .take(6)
          .map(
            (MuscleVisualData item) => HomeMuscleSummaryItemViewData(
              displayName: item.displayName,
              stimulusLabel: item.totalStimulus.toStringAsFixed(0),
              intensityLabel: item.intensityLevel,
              color: Color.alphaBlend(
                LiftColors.fatigue[item.bucket.index],
                LiftColors.bodyBase,
              ),
            ),
          )
          .toList(growable: false),
      isLoading: false,
      errorMessage: null,
    );
  }

  static HomeBodyVisualViewData _mapBodyVisual(
    Map<String, MuscleVisualData> muscleData, {
    required MuscleMapMode mode,
  }) {
    final Map<String, HomeBodyOverlayViewData> frontLayers =
        <String, HomeBodyOverlayViewData>{};
    final Map<String, HomeBodyOverlayViewData> backLayers =
        <String, HomeBodyOverlayViewData>{};

    for (final MuscleVisualData item in muscleData.values) {
      if (!item.hasTrained || item.overlayOpacity <= 0) {
        continue;
      }

      for (final String assetPath
          in _frontBodyAssetMap[item.muscleGroup] ?? const <String>[]) {
        _mergeOverlay(frontLayers, assetPath: assetPath, item: item);
      }

      for (final String assetPath
          in _backBodyAssetMap[item.muscleGroup] ?? const <String>[]) {
        _mergeOverlay(backLayers, assetPath: assetPath, item: item);
      }
    }

    final bool hasHighlights = frontLayers.isNotEmpty || backLayers.isNotEmpty;

    return HomeBodyVisualViewData(
      frontLayers: frontLayers.values.toList(growable: false),
      backLayers: backLayers.values.toList(growable: false),
      subtitle: _bodySubtitle(hasHighlights: hasHighlights, mode: mode),
    );
  }

  static String _bodySubtitle({
    required bool hasHighlights,
    required MuscleMapMode mode,
  }) {
    if (mode == MuscleMapMode.fatigue) {
      return hasHighlights
          ? 'Current fatigue level'
          : 'Muscles fully recovered';
    }
    return hasHighlights ? 'Front and back load' : 'No training load yet';
  }

  /// Tints the overlay from the Deep Mist fatigue ramp
  /// ([LiftColors.fatigue], five stops) indexed by the muscle's
  /// [MuscleVisualBucket] (five members, `empty` → dimmest, `maximum` →
  /// brightest) — **not** from [MuscleVisualData.color], the legacy
  /// green→yellow→orange→red heatmap this PR retires.
  ///
  /// The ramp stop is composited onto [LiftColors.bodyBase] before it leaves
  /// here, so the widget receives an **opaque** colour. That is not cosmetic:
  /// `BodyVisualWidget` paints overlays with `BlendMode.srcATop`, and the
  /// ramp's stops are low-alpha whites, so handing the raw stop over would
  /// veil the body art (uniform grey 195) rather than replace it — the whole
  /// five-stop range would land inside about twenty grey levels.
  ///
  /// What Home shares with `ExerciseFatigueChips` is the **bucket index** and
  /// the five-stop ramp it indexes, so the two surfaces rank the same datum
  /// the same way. They do not produce the same pixel: the chip paints the
  /// stop flat over the dark ground, while Home composites it onto
  /// [LiftColors.bodyBase] and then blends the result through
  /// [MuscleVisualData.overlayOpacity] over the darkened figure.
  ///
  /// Nor is the quantity always fatigue. In [MuscleMapMode.volume] the bucket
  /// comes from `MuscleVisualContract.classify` — training stimulus against a
  /// threshold — so Home renders *volume* through a ramp whose token is named
  /// for fatigue. That is deliberate: the spec allows exactly one ramp.
  static void _mergeOverlay(
    Map<String, HomeBodyOverlayViewData> target, {
    required String assetPath,
    required MuscleVisualData item,
  }) {
    final HomeBodyOverlayViewData candidate = HomeBodyOverlayViewData(
      assetPath: assetPath,
      color: Color.alphaBlend(
        LiftColors.fatigue[item.bucket.index],
        LiftColors.bodyBase,
      ),
      opacity: item.overlayOpacity,
      label: item.displayName,
    );

    final HomeBodyOverlayViewData? existing = target[assetPath];
    if (existing == null || candidate.opacity >= existing.opacity) {
      target[assetPath] = candidate;
    }
  }
}
