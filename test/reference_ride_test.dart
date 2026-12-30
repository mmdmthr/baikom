import 'dart:io';

import 'package:fit_sdk/fit_sdk.dart' hide File;
import 'package:flutter_test/flutter_test.dart';
import 'package:hello_flutter/ride/gps_fix.dart';
import 'package:hello_flutter/ride/track_engine.dart';

/// Replays the reference ride of the Phase 1 brief. That file holds personal
/// data and isn't in the repository, so run this with:
///
///     BAIKOM_REFERENCE_RIDE=/path/to/ride.fit flutter test test/reference_ride_test.dart
void main() {
  final path = Platform.environment['BAIKOM_REFERENCE_RIDE'];

  test(
    'matches the totals that Zepp reports',
    () {
      final engine = TrackEngine();
      Mesg? session;
      final decoder = Decode()
        ..onMesg = (message) {
          if (message.num == MesgNum.session) session = message;
          if (message.num != MesgNum.record) return;
          num? value(int field) => message.getFieldValue(field) as num?;
          final latitude = value(RecordMesg.fieldPositionLat);
          final longitude = value(RecordMesg.fieldPositionLong);
          if (latitude == null || longitude == null) return;
          engine.add(
            GpsFix(
              time: DateTime.fromMillisecondsSinceEpoch(
                (value(RecordMesg.fieldTimestamp)!.toInt() + 631065600) * 1000,
                isUtc: true,
              ),
              latitude: latitude * 180 / (1 << 31),
              longitude: longitude * 180 / (1 << 31),
              accuracy: 0, // not in the file
              speed:
                  (value(RecordMesg.fieldEnhancedSpeed) ??
                          value(RecordMesg.fieldSpeed))
                      ?.toDouble(),
            ),
          );
        };
      decoder.read(File(path!).readAsBytesSync());

      final summary = engine.summary(engine.lastTime!)!;
      double expected(int field) =>
          (session!.getFieldValue(field)! as num).toDouble();
      final distance = expected(SessionMesg.fieldTotalDistance);
      final moving = expected(SessionMesg.fieldTotalTimerTime);
      printOnFailure(
        'Baikom: ${summary.distance} m, ${summary.movingTime.inSeconds} s; '
        'Zepp: $distance m, $moving s',
      );
      expect(summary.distance, closeTo(distance, distance * 0.01));
      expect(summary.movingTime.inSeconds, closeTo(moving, moving * 0.02));
    },
    skip: path == null ? 'BAIKOM_REFERENCE_RIDE is not set' : false,
  );
}
