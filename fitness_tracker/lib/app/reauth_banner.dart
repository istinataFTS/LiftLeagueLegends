import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../core/themes/lift_theme.dart';
import '../domain/entities/app_session.dart';
import '../features/profile/application/profile_cubit.dart';
import 'routes/app_routes.dart';

/// Shows a slim "Sign in again to sync" row above [child] while the server
/// login is lost ([AppSession.needsReauthentication]).
///
/// The user stays in the app on the phone's data; only sync waits. The
/// "Sign in" button opens [AppRoutes.signIn] with the account email, which
/// locks the email field so the re-sign-in can't switch accounts. The row
/// goes away when [ProfileCubit] re-reads the session after the sign-in.
///
/// [child] keeps its state while the row comes and goes: it always sits in
/// the same keyed slot, and only its top inset changes.
class ReauthBanner extends StatelessWidget {
  const ReauthBanner({required this.child, super.key});

  final Widget child;

  static const Key bannerKey = ValueKey<String>('reauth_banner');
  static const Key signInButtonKey = ValueKey<String>(
    'reauth_banner_sign_in_button',
  );

  @override
  Widget build(BuildContext context) {
    return BlocSelector<ProfileCubit, ProfileState, AppSession?>(
      selector: (ProfileState state) => state.session,
      builder: (BuildContext context, AppSession? session) {
        final AppSession? lostLogin =
            (session != null && session.needsReauthentication) ? session : null;

        return Column(
          children: <Widget>[
            if (lostLogin != null) _ReauthNotice(email: lostLogin.user.email),
            Expanded(
              key: const ValueKey<String>('reauth_banner_content'),
              // The notice already pads for the status bar; the app below
              // must not pad for it a second time.
              child: MediaQuery.removePadding(
                context: context,
                removeTop: lostLogin != null,
                child: child,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ReauthNotice extends StatelessWidget {
  const _ReauthNotice({required this.email});

  final String email;

  @override
  Widget build(BuildContext context) {
    // Deep Mist: translucent raised surface over LiftGround, hairline rule.
    return Material(
      key: ReauthBanner.bannerKey,
      type: MaterialType.transparency,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: LiftColors.surfaceRaised,
          border: Border(bottom: BorderSide(color: LiftColors.hairline)),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 8, 2),
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.cloud_off_outlined,
                  size: 18,
                  color: LiftColors.warning,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Sign in again to sync',
                    style: LiftText.bodyMedium.copyWith(
                      color: LiftColors.textSecondary,
                    ),
                  ),
                ),
                TextButton(
                  key: ReauthBanner.signInButtonKey,
                  onPressed: () => Navigator.pushNamed(
                    context,
                    AppRoutes.signIn,
                    arguments: email,
                  ),
                  child: const Text('Sign in'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
