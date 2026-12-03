import 'package:flutter/widgets.dart';

import 'app/app.dart';
import 'app/boot/boot_host.dart';
import 'app/bootstrap/app_bootstrapper.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // The boot logo draws from the first frame while the app starts behind it,
  // rather than the launch screen sitting blank until start-up finishes.
  runApp(
    BootHost(
      bootstrap: const AppBootstrapper().bootstrap,
      app: (_) => const AppHost(),
    ),
  );
}
