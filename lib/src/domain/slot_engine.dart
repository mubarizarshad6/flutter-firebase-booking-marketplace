import 'package:timezone/timezone.dart' as tz;

import 'models.dart';

/// Rules shared with functions/src/domain/slots.ts. Both implementations run
/// the same cases from test/fixtures/slots.json, so they cannot drift apart.
class SlotRules {
  const SlotRules({this.stepMinutes = 30, this.minNotice = const Duration(hours: 2), this.horizonDays = 7});

  /// Start times are offered on this local-time grid (9:00, 9:30, ...).
  final int stepMinutes;

  /// No bookings that start sooner than this.
  final Duration minNotice;

  /// Card authorisations hold for 7 days at most, so bookings are limited to
  /// the next 7 days. A longer window would save the card and authorise later.
  final int horizonDays;
}

/// Available start times (UTC) for a service of [durationMinutes], based on the
/// pro's weekly hours in their own time zone, their time off and existing bookings.
///
/// Handles daylight-saving changes: a 9:00 slot is 9:00 local on both sides of
/// the change, a start time that does not exist (spring forward) is skipped, and
/// a slot must end within the working range in local time.
List<DateTime> availableSlots({
  required WeeklyHours weeklyHours,
  required String timeZone,
  required int durationMinutes,
  required DateTime now,
  List<Interval> busy = const [],
  SlotRules rules = const SlotRules(),
}) {
  final location = tz.getLocation(timeZone);
  final nowUtc = now.toUtc();
  final earliest = nowUtc.add(rules.minNotice);
  final latest = nowUtc.add(Duration(days: rules.horizonDays));
  final localToday = tz.TZDateTime.from(nowUtc, location);
  final duration = Duration(minutes: durationMinutes);
  final slots = <DateTime>[];

  // One extra day each side covers zones far from UTC.
  for (var dayOffset = -1; dayOffset <= rules.horizonDays + 1; dayOffset++) {
    final day = DateTime.utc(localToday.year, localToday.month, localToday.day + dayOffset);
    final ranges = weeklyHours[day.weekday] ?? const [];
    for (final range in ranges) {
      for (var minute = range.startMinute; minute + durationMinutes <= range.endMinute; minute += rules.stepMinutes) {
        final start = tz.TZDateTime(location, day.year, day.month, day.day, minute ~/ 60, minute % 60);
        // A wall time skipped by a DST change normalises to another hour: drop it.
        if (start.hour != minute ~/ 60 || start.minute != minute % 60 || start.day != day.day) continue;

        final startUtc = start.toUtc();
        final endUtc = startUtc.add(duration);
        // The slot must end inside the working range in local time. Across a
        // DST change, a 2-hour job can end at a different wall time than 2 hours later.
        final endLocal = tz.TZDateTime.from(endUtc, location);
        final endDay = DateTime.utc(endLocal.year, endLocal.month, endLocal.day);
        final endWallMinute = endDay == day
            ? endLocal.hour * 60 + endLocal.minute
            : (endDay == day.add(const Duration(days: 1)) && endLocal.hour == 0 && endLocal.minute == 0)
                ? 24 * 60
                : 1 << 30;
        if (endWallMinute > range.endMinute) continue;

        if (startUtc.isBefore(earliest) || !startUtc.isBefore(latest)) continue;
        final candidate = Interval(startUtc, endUtc);
        if (busy.any(candidate.overlaps)) continue;
        slots.add(startUtc);
      }
    }
  }
  slots.sort();
  return slots;
}

/// Lock cells a booking occupies: 15-minute UTC buckets. Two bookings that
/// overlap by even one minute share a cell, so a Firestore transaction that
/// creates every cell document fails for the second one. 15 minutes also works
/// for zones offset by 30 or 45 minutes.
List<int> lockCells(DateTime start, DateTime end) {
  const cell = 15;
  final first = start.toUtc().millisecondsSinceEpoch ~/ 60000 ~/ cell;
  final lastExclusive = (end.toUtc().millisecondsSinceEpoch ~/ 60000 + cell - 1) ~/ cell;
  return [for (var c = first; c < lastExclusive; c++) c];
}
