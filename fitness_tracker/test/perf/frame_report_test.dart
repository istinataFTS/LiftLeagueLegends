import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/perf/frame_report.dart';

/// A frame whose build took [buildUs] and whose raster took [rasterUs]
/// microseconds, starting at [startUs].
FrameTiming _frame({
  required int buildUs,
  required int rasterUs,
  int startUs = 0,
}) {
  final int buildFinish = startUs + buildUs;
  final int rasterFinish = buildFinish + rasterUs;
  return FrameTiming(
    vsyncStart: startUs,
    buildStart: startUs,
    buildFinish: buildFinish,
    rasterStart: buildFinish,
    rasterFinish: rasterFinish,
    rasterFinishWallTime: rasterFinish,
  );
}

void main() {
  const Duration budget = Duration(microseconds: 8333);

  group('FrameReport.fromTimings', () {
    test('counts a frame whose build runs over the budget as dropped', () {
      final FrameReport report = FrameReport.fromTimings(<FrameTiming>[
        _frame(buildUs: 9000, rasterUs: 1000),
        _frame(buildUs: 2000, rasterUs: 1000),
      ], budget: budget);

      expect(report.frameCount, 2);
      expect(report.droppedFrames, 1);
    });

    test('counts a frame whose raster runs over the budget as dropped', () {
      final FrameReport report = FrameReport.fromTimings(<FrameTiming>[
        _frame(buildUs: 1000, rasterUs: 12000),
      ], budget: budget);

      expect(report.droppedFrames, 1);
    });

    test('does not count a frame that lands exactly on the budget', () {
      final FrameReport report = FrameReport.fromTimings(<FrameTiming>[
        _frame(buildUs: 8333, rasterUs: 8333),
      ], budget: budget);

      expect(report.droppedFrames, 0);
    });

    test('reports the dropped share as a percentage', () {
      final FrameReport report = FrameReport.fromTimings(<FrameTiming>[
        _frame(buildUs: 20000, rasterUs: 1000),
        _frame(buildUs: 1000, rasterUs: 1000),
        _frame(buildUs: 1000, rasterUs: 1000),
        _frame(buildUs: 1000, rasterUs: 1000),
      ], budget: budget);

      expect(report.droppedPercent, 25);
    });

    test('takes nearest-rank percentiles and the worst frame', () {
      final FrameReport report = FrameReport.fromTimings(<FrameTiming>[
        for (int ms = 1; ms <= 10; ms++)
          _frame(buildUs: ms * 1000, rasterUs: ms * 500),
      ], budget: budget);

      expect(report.build.p50, const Duration(milliseconds: 5));
      expect(report.build.p90, const Duration(milliseconds: 9));
      expect(report.build.p99, const Duration(milliseconds: 10));
      expect(report.build.worst, const Duration(milliseconds: 10));
      expect(report.raster.p50, const Duration(microseconds: 2500));
      expect(report.raster.worst, const Duration(milliseconds: 5));
    });

    test('reports zeros when no frames were drawn', () {
      final FrameReport report = FrameReport.fromTimings(
        const <FrameTiming>[],
        budget: budget,
      );

      expect(report.frameCount, 0);
      expect(report.droppedFrames, 0);
      expect(report.droppedPercent, 0);
      expect(report.build.worst, Duration.zero);
    });
  });

  group('FrameReport.toJson', () {
    test('writes durations as milliseconds rounded to two places', () {
      final FrameReport report = FrameReport.fromTimings(<FrameTiming>[
        _frame(buildUs: 9876, rasterUs: 1234),
      ], budget: budget);

      final Map<String, Object> json = report.toJson();

      expect(json['budget_ms'], 8.33);
      expect(json['frames'], 1);
      expect(json['dropped_frames'], 1);
      expect(json['dropped_percent'], 100.0);
      expect(json['build_worst_ms'], 9.88);
      expect(json['raster_p50_ms'], 1.23);
    });
  });
}
