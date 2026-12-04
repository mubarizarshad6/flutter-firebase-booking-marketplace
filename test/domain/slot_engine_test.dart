import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:handy/src/domain/models.dart';
import 'package:handy/src/domain/slot_engine.dart';
import 'package:timezone/data/latest_10y.dart' as tzdata;

void main() {
  setUpAll(tzdata.initializeTimeZones);

  group('availableSlots, shared fixtures', () {
    final fixture = jsonDecode(File('test/fixtures/slots.json').readAsStringSync()) as Map<String, Object?>;
    final r = fixture['rules']! as Map<String, Object?>;
    final rules = SlotRules(
      stepMinutes: r['stepMinutes']! as int,
      minNotice: Duration(minutes: r['minNoticeMinutes']! as int),
      horizonDays: r['horizonDays']! as int,
    );

    for (final c in (fixture['cases']! as List).cast<Map<String, Object?>>()) {
      test(c['name']! as String, () {
        final slots = availableSlots(
          weeklyHours: weeklyHoursFromJson(c['weeklyHours']! as Map<String, Object?>),
          timeZone: c['timeZone']! as String,
          durationMinutes: c['durationMinutes']! as int,
          now: DateTime.parse(c['now']! as String),
          busy: [
            for (final b in (c['busy']! as List).cast<List>()) Interval(DateTime.parse(b[0] as String), DateTime.parse(b[1] as String)),
          ],
          rules: rules,
        );
        expect(slots.map((s) => s.toUtc().toIso8601String().replaceFirst('.000', '')), c['expected']);
      });
    }
  });

  group('lockCells', () {
    test('covers every 15-minute cell a booking touches', () {
      final cells = lockCells(DateTime.utc(2026, 12, 7, 15), DateTime.utc(2026, 12, 7, 16));
      expect(cells, hasLength(4));
      expect(cells.last - cells.first, 3);
    });

    test('overlapping bookings always share a cell, adjacent ones never do', () {
      final a = lockCells(DateTime.utc(2026, 12, 7, 15), DateTime.utc(2026, 12, 7, 16)).toSet();
      final overlapping = lockCells(DateTime.utc(2026, 12, 7, 15, 59), DateTime.utc(2026, 12, 7, 17)).toSet();
      final adjacent = lockCells(DateTime.utc(2026, 12, 7, 16), DateTime.utc(2026, 12, 7, 17)).toSet();
      expect(a.intersection(overlapping), isNotEmpty);
      expect(a.intersection(adjacent), isEmpty);
    });

    test('rounds partial cells outward', () {
      expect(lockCells(DateTime.utc(2026, 12, 7, 15, 10), DateTime.utc(2026, 12, 7, 15, 20)), hasLength(2));
    });
  });
}
