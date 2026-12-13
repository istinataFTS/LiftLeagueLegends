import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

const String _bodyImages = 'assets/images/body/';

/// Decodes the body figure's images while the boot logo still covers the
/// screen. Home stacks up to 14 of them per side of the figure; decoding
/// them on first sight held up Home's first frames and the first flip.
Future<void> precacheFirstScreenImages(BuildContext context) async {
  final AssetManifest manifest = await AssetManifest.loadFromAssetBundle(
    rootBundle,
  );
  if (!context.mounted) return;
  await Future.wait(<Future<void>>[
    for (final String asset in manifest.listAssets())
      if (asset.startsWith(_bodyImages))
        precacheImage(AssetImage(asset), context),
  ]);
}
