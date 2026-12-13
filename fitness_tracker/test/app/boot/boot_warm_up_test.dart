import 'package:fitness_tracker/app/boot/boot_warm_up.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('decodes the body images into the image cache', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const SizedBox());
    final BuildContext context = tester.element(find.byType(SizedBox));

    await tester.runAsync(() => precacheFirstScreenImages(context));

    for (final String side in <String>['front_chest', 'back_lats']) {
      expect(
        imageCache.containsKey(
          AssetBundleImageKey(
            bundle: rootBundle,
            name: 'assets/images/body/$side.png',
            scale: 1,
          ),
        ),
        isTrue,
        reason: side,
      );
    }
  });
}
