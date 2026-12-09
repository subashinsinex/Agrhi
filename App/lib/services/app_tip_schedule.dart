import 'dart:math';

import 'package:timezone/timezone.dart' as tz;

class AppTipSchedule {
  static const count = 8;

  static List<tz.TZDateTime> build(tz.TZDateTime now, Random random) {
    var first = now.add(Duration(minutes: 20 + random.nextInt(41)));
    if (first.hour < 9 || first.hour >= 19) {
      first = tz.TZDateTime(
        now.location,
        first.year,
        first.month,
        first.day + (first.hour >= 19 ? 1 : 0),
        9,
        random.nextInt(60),
      );
    }

    final dates = [first];
    while (dates.length < count) {
      final previous = dates.last;
      dates.add(
        tz.TZDateTime(
          now.location,
          previous.year,
          previous.month,
          previous.day + 3 + random.nextInt(3),
          9 + random.nextInt(10),
          random.nextInt(60),
        ),
      );
    }
    return dates;
  }
}
