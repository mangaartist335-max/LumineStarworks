// Which parts of a song have actually been played, as merged intervals.

import 'dart:convert';
import 'dart:math' as math;

/// Played content of one song as sorted, non-overlapping `[start, end)`
/// millisecond intervals. Replaying a part doesn't add to it, and parts
/// skipped by seeking are never in it.
class CoverageMap {
  CoverageMap([Iterable<(int, int)> intervals = const []]) {
    for (final (start, end) in intervals) {
      add(start, end);
    }
  }

  final List<(int, int)> _intervals = [];

  List<(int, int)> get intervals => List.unmodifiable(_intervals);

  /// Milliseconds of distinct content played.
  int get totalMs {
    var total = 0;
    for (final (start, end) in _intervals) {
      total += end - start;
    }
    return total;
  }

  bool get isEmpty => _intervals.isEmpty;

  /// Adds `[start, end)`, merging with anything it touches or overlaps.
  void add(int start, int end) {
    if (end <= start) return;
    var s = math.max(0, start);
    var e = end;
    final merged = <(int, int)>[];
    var placed = false;
    for (final (a, b) in _intervals) {
      if (b < s) {
        merged.add((a, b));
      } else if (a > e) {
        if (!placed) {
          merged.add((s, e));
          placed = true;
        }
        merged.add((a, b));
      } else {
        s = math.min(s, a);
        e = math.max(e, b);
      }
    }
    if (!placed) merged.add((s, e));
    _intervals
      ..clear()
      ..addAll(merged);
  }

  /// Share of a song of [durationMs] that has been played (0 to 1).
  double fractionOf(int durationMs) {
    if (durationMs <= 0) return 0;
    var covered = 0;
    for (final (start, end) in _intervals) {
      final a = math.min(start, durationMs);
      final b = math.min(end, durationMs);
      covered += b - a;
    }
    return math.min(1, covered / durationMs);
  }

  /// Distinct content within the first [durationMs] of the song.
  int coveredWithin(int durationMs) {
    if (durationMs <= 0) return totalMs;
    var covered = 0;
    for (final (start, end) in _intervals) {
      covered += math.min(end, durationMs) - math.min(start, durationMs);
    }
    return covered;
  }

  String toJsonString() => jsonEncode([
    for (final (start, end) in _intervals) [start, end],
  ]);

  static CoverageMap fromJsonString(String? text) {
    if (text == null || text.isEmpty) return CoverageMap();
    try {
      final list = jsonDecode(text) as List<dynamic>;
      return CoverageMap([
        for (final pair in list)
          ((pair as List<dynamic>)[0] as num, pair[1] as num).asInts,
      ]);
    } catch (_) {
      return CoverageMap();
    }
  }
}

extension on (num, num) {
  (int, int) get asInts => ($1.toInt(), $2.toInt());
}
