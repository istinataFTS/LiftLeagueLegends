import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/session/session_display_name.dart';
import '../../../core/session/session_sync_service.dart';
import '../../../core/themes/lift_theme.dart';
import '../../../domain/entities/app_session.dart';
import '../../../domain/entities/app_settings.dart';
// convention-checker:allow=cross-feature-presentation-import reason=home observes ProfileCubit (app-level singleton) for username display; data-observation pattern, not navigation
import '../../../features/profile/application/profile_cubit.dart';
import '../../../injection/injection_container.dart' as di;
import '../application/home_bloc.dart';
import '../application/muscle_visual_bloc.dart';
import 'home_page_keys.dart';
import 'mappers/home_view_data_mapper.dart';
import 'models/home_view_data.dart';
import 'widgets/adjust_fatigue_sheet.dart';
import 'widgets/home_content.dart';

class HomePage extends StatelessWidget {
  const HomePage({required this.settings, super.key});

  final AppSettings settings;

  static const Key pageLoadingIndicatorKey =
      HomePageKeys.pageLoadingIndicatorKey;
  static const Key refreshListKey = HomePageKeys.refreshListKey;
  static const Key progressCardKey = HomePageKeys.progressCardKey;
  static const Key progressLoadingIndicatorKey =
      HomePageKeys.progressLoadingIndicatorKey;
  static const Key progressRetryButtonKey = HomePageKeys.progressRetryButtonKey;
  static const Key homeRetryButtonKey = HomePageKeys.homeRetryButtonKey;
  static const Key macroStripKey = HomePageKeys.macroStripKey;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // The bottom is left to the content, which runs under the shell's
      // floating bottom bar and keeps clear of it itself.
      body: SafeArea(
        bottom: false,
        child: BlocBuilder<HomeBloc, HomeState>(
          builder: (BuildContext context, HomeState homeState) {
            if (homeState is HomeLoading || homeState is HomeInitial) {
              return const Center(
                child: CircularProgressIndicator(
                  key: HomePageKeys.pageLoadingIndicatorKey,
                  color: LiftColors.actionTint,
                ),
              );
            }

            if (homeState is HomeError) {
              // It can't scroll, so it keeps clear of the bar here.
              return Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(context).bottom,
                ),
                child: _HomeErrorState(
                  message: homeState.message,
                  onRetry: () {
                    context.read<HomeBloc>().add(const LoadHomeDataEvent());
                  },
                ),
              );
            }

            final HomeLoaded loadedState = homeState as HomeLoaded;

            return BlocBuilder<MuscleVisualBloc, MuscleVisualState>(
              builder: (BuildContext context, MuscleVisualState muscleState) {
                final ProfileState profileState = context
                    .watch<ProfileCubit>()
                    .state;
                final AppSession? session = profileState.session;
                final String userName = session == null
                    ? 'Signed-in User'
                    : SessionDisplayName.resolve(
                        session,
                        profileState.userProfile,
                      );
                final HomePageViewData viewData = HomeViewDataMapper.map(
                  homeData: loadedState.data,
                  muscleVisualState: muscleState,
                  settings: settings,
                  userName: userName,
                );

                return HomeContent(
                  viewData: viewData,
                  onRefresh: () async {
                    // Screens read only the phone's copy, so pull-to-refresh
                    // runs a real sync first. A skipped or failed sync still
                    // reloads what is on the phone.
                    await di.sl<SessionSyncService>().runManualRefresh();
                    if (!context.mounted) return;
                    context.read<HomeBloc>().add(const RefreshHomeDataEvent());
                    context.read<MuscleVisualBloc>().add(
                      const RefreshVisualsEvent(),
                    );
                  },
                  onPeriodChanged: (period) {
                    context.read<MuscleVisualBloc>().add(
                      ChangePeriodEvent(period),
                    );
                  },
                  onRetryVisuals: () {
                    context.read<MuscleVisualBloc>().add(
                      const RefreshVisualsEvent(),
                    );
                  },
                  onModeChanged: (mode) {
                    context.read<MuscleVisualBloc>().add(ChangeModeEvent(mode));
                  },
                  onAdjustFatigue: () async {
                    // Read before the wait: Home may be rebuilt behind the
                    // sheet, and the figure must still be refreshed.
                    final MuscleVisualBloc figure = context
                        .read<MuscleVisualBloc>();
                    final bool changed = await AdjustFatigueSheet.show(context);
                    if (changed && !figure.isClosed) {
                      figure.add(const RefreshVisualsEvent());
                    }
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _HomeErrorState extends StatelessWidget {
  const _HomeErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const Icon(Icons.error_outline, size: 64, color: LiftColors.error),
            const SizedBox(height: 16),
            Text(
              AppStrings.error,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: LiftColors.textSecondary),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              key: HomePageKeys.homeRetryButtonKey,
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text(AppStrings.retry),
            ),
          ],
        ),
      ),
    );
  }
}
