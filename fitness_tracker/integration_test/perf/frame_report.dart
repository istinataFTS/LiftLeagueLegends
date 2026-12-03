import 'dart:ui';

/// Frame-time numbers for one scripted interaction on a real device.
///
/// A frame counts as dropped when either its build (the UI thread) or its
/// raster (the GPU thread) runs over [budget]. The two run in parallel on
/// consecutive frames, so either one alone is enough to miss a vsync and
/// show the previous frame twice.
class FrameReport {
  const FrameReport._({
    required this.budget,
    required this.frameCount,
    required this.droppedFrames,
    required this.build,
    required this.raster,
  });

  factory FrameReport.fromTimings(
    List<FrameTiming> timings, {
    required Duration budget,
  }) {
    final int dropped = timings
        .where(
          (FrameTiming t) =>
              t.buildDuration > budget || t.rasterDuration > budget,
        )
        .length;
    return FrameReport._(
      budget: budget,
      frameCount: timings.length,
      droppedFrames: dropped,
      build: PhaseTimes._of(
        timings.map((FrameTiming t) => t.buildDuration).toList(),
      ),
      raster: PhaseTimes._of(
        timings.map((FrameTiming t) => t.rasterDuration).toList(),
      ),
    );
  }

  /// One display refresh: about 8.3 ms at 120 Hz, 16.7 ms at 60 Hz.
  final Duration budget;
  final int frameCount;
  final int droppedFrames;
  final PhaseTimes build;
  final PhaseTimes raster;

  double get droppedPercent =>
      frameCount == 0 ? 0 : droppedFrames * 100 / frameCount;

  Map<String, Object> toJson() => <String, Object>{
    'budget_ms': _ms(budget),
    'frames': frameCount,
    'dropped_frames': droppedFrames,
    'dropped_percent': (droppedPercent * 100).round() / 100,
    ...build._toJson('build'),
    ...raster._toJson('raster'),
  };
}

/// Percentiles of one thread's per-frame time.
class PhaseTimes {
  const PhaseTimes._({
    required this.p50,
    required this.p90,
    required this.p99,
    required this.worst,
  });

  factory PhaseTimes._of(List<Duration> durations) {
    final List<Duration> sorted = List<Duration>.of(durations)..sort();
    return PhaseTimes._(
      p50: _nearestRank(sorted, 50),
      p90: _nearestRank(sorted, 90),
      p99: _nearestRank(sorted, 99),
      worst: sorted.isEmpty ? Duration.zero : sorted.last,
    );
  }

  final Duration p50;
  final Duration p90;
  final Duration p99;
  final Duration worst;

  Map<String, Object> _toJson(String prefix) => <String, Object>{
    '${prefix}_p50_ms': _ms(p50),
    '${prefix}_p90_ms': _ms(p90),
    '${prefix}_p99_ms': _ms(p99),
    '${prefix}_worst_ms': _ms(worst),
  };

  static Duration _nearestRank(List<Duration> sorted, int percent) {
    if (sorted.isEmpty) return Duration.zero;
    final int rank = (percent * sorted.length + 99) ~/ 100;
    return sorted[rank.clamp(1, sorted.length) - 1];
  }
}

/// Milliseconds, rounded to two places.
double _ms(Duration d) => (d.inMicroseconds / 10).round() / 100;
