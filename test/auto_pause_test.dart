import 'package:flutter_test/flutter_test.dart';
import 'package:hello_flutter/ride/auto_pause.dart';

import 'helpers.dart';

void main() {
  /// Feeds one speed (km/h) per second and returns when it was paused.
  List<bool> run(List<double> speeds) {
    final pause = AutoPause();
    return [
      for (final (s, kmh) in speeds.indexed)
        () {
          pause.add(t0.add(Duration(seconds: s)), kmh / 3.6);
          return pause.paused;
        }(),
    ];
  }

  test('pauses after 3 seconds and resumes on the second fast reading', () {
    expect(run([20, 0, 0, 0, 0, 0, 5, 5, 20]), [
      ...[false, false, false, false],
      ...[true, true, true],
      ...[false, false],
    ]);
  });

  test('keeps going on slow climbs and brief stops', () {
    expect(run(List.filled(30, 4)), everyElement(isFalse));
    expect(run([10, 0, 0, 3, 0, 0, 3, 10]), everyElement(isFalse));
  });

  test('stays paused through drift and single spikes', () {
    final paused = run([0, 0, 0, 0, 3, 3.5, 1, 6, 0, 3, 6, 1]);
    expect(paused.skip(3), everyElement(isTrue));
  });

  test('does not pause because the signal was lost', () {
    final pause = AutoPause()..add(t0, 0);
    pause.add(t0.add(const Duration(minutes: 1)), 0);
    expect(pause.paused, isFalse);
    // A sparse signal must still be able to end a pause.
    pause.add(t0.add(const Duration(seconds: 63)), 0);
    expect(pause.paused, isTrue);
    pause.add(t0.add(const Duration(seconds: 80)), 5);
    pause.add(t0.add(const Duration(seconds: 90)), 5);
    expect(pause.paused, isFalse);
  });
}
