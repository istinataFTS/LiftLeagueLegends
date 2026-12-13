import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

/// Host side of `integration_test/perf/smoothness_test.dart`: prints the
/// phone's frame numbers as a table and saves them under `build/perf/`, so
/// runs before and after a change can be compared.
Future<void> main() => integrationDriver(
  responseDataCallback: (Map<String, dynamic>? data) async {
    if (data == null) return;
    final String stamp = DateTime.now()
        .toIso8601String()
        .split('.')
        .first
        .replaceAll(':', '-');
    final File file = File('build/perf/smoothness-$stamp.json');
    await file.create(recursive: true);
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(data));
    stdout
      ..writeln(_table(data))
      ..writeln('Saved ${file.path}');
  },
);

const List<String> _columns = <String>[
  'frames',
  'dropped_frames',
  'dropped_percent',
  'build_p90_ms',
  'build_worst_ms',
  'raster_p90_ms',
  'raster_worst_ms',
];

String _table(Map<String, dynamic> data) {
  final StringBuffer out = StringBuffer();
  final Object? device = data['device'];
  if (device is Map) {
    out.writeln('Display: ${device['refresh_hz']} Hz');
  }
  out.writeln(
    'scenario'.padRight(16) + _columns.map((String c) => c.padLeft(16)).join(),
  );
  for (final MapEntry<String, dynamic> entry in data.entries) {
    final Object? row = entry.value;
    if (row is! Map || !row.containsKey('frames')) continue;
    out.writeln(
      entry.key.padRight(16) +
          _columns.map((String c) => '${row[c]}'.padLeft(16)).join(),
    );
  }
  for (final MapEntry<String, dynamic> entry in data.entries) {
    if (entry.key.startsWith('diag_') || entry.key.startsWith('steps_')) {
      out.writeln(
        '${entry.key}: '
        '${const JsonEncoder.withIndent('  ').convert(entry.value)}',
      );
    }
  }
  return out.toString();
}
