import { DateTime } from 'luxon';

/**
 * Server copy of lib/src/domain/slot_engine.dart. The server decides whether a
 * start time is bookable; the app only offers it. Both run the same cases from
 * test/fixtures/slots.json.
 */

/**
 * Minutes after local midnight, per ISO weekday (1 = Monday ... 7 = Sunday).
 * Ranges are objects, not [start, end] pairs: Firestore does not store arrays inside arrays.
 */
export type WeeklyHours = Record<string, { start: number; end: number }[]>;

export interface Interval {
  start: Date;
  end: Date;
}

export interface SlotRules {
  stepMinutes: number;
  minNoticeMinutes: number;
  horizonDays: number;
}

export const DEFAULT_RULES: SlotRules = { stepMinutes: 30, minNoticeMinutes: 120, horizonDays: 7 };

const overlaps = (a: Interval, b: Interval) => a.start < b.end && b.start < a.end;

export function availableSlots(args: {
  weeklyHours: WeeklyHours;
  timeZone: string;
  durationMinutes: number;
  now: Date;
  busy?: Interval[];
  rules?: SlotRules;
}): Date[] {
  const { weeklyHours, timeZone, durationMinutes, now, busy = [], rules = DEFAULT_RULES } = args;
  const earliest = now.getTime() + rules.minNoticeMinutes * 60_000;
  const latest = now.getTime() + rules.horizonDays * 86_400_000;
  const today = DateTime.fromJSDate(now, { zone: timeZone }).startOf('day');
  const slots: Date[] = [];

  for (let offset = -1; offset <= rules.horizonDays + 1; offset++) {
    const day = today.plus({ days: offset });
    for (const { start: rangeStart, end: rangeEnd } of weeklyHours[String(day.weekday)] ?? []) {
      for (let minute = rangeStart; minute + durationMinutes <= rangeEnd; minute += rules.stepMinutes) {
        const hour = Math.floor(minute / 60);
        const start = DateTime.fromObject(
          { year: day.year, month: day.month, day: day.day, hour, minute: minute % 60 },
          { zone: timeZone },
        );
        // A wall time skipped by a DST change is shifted by Luxon: drop it.
        if (start.hour !== hour || start.minute !== minute % 60 || start.day !== day.day) continue;

        const end = start.plus({ minutes: durationMinutes });
        const endDay = end.startOf('day');
        const endWall = endDay.hasSame(day, 'day')
          ? end.hour * 60 + end.minute
          : endDay.hasSame(day.plus({ days: 1 }), 'day') && end.hour === 0 && end.minute === 0
            ? 24 * 60
            : Number.MAX_SAFE_INTEGER;
        if (endWall > rangeEnd) continue;

        const startMs = start.toMillis();
        if (startMs < earliest || startMs >= latest) continue;
        const candidate = { start: new Date(startMs), end: new Date(end.toMillis()) };
        if (busy.some((b) => overlaps(candidate, b))) continue;
        slots.push(candidate.start);
      }
    }
  }
  return slots.sort((a, b) => a.getTime() - b.getTime());
}

export function isBookableStart(args: Parameters<typeof availableSlots>[0] & { start: Date }): boolean {
  return availableSlots(args).some((s) => s.getTime() === args.start.getTime());
}

/** 15-minute UTC cells a booking occupies. Overlapping bookings always share one. */
export function lockCells(start: Date, end: Date): number[] {
  const cell = 15;
  const first = Math.floor(start.getTime() / 60_000 / cell);
  const lastExclusive = Math.floor((end.getTime() / 60_000 + cell - 1) / cell);
  const cells: number[] = [];
  for (let c = first; c < lastExclusive; c++) cells.push(c);
  return cells;
}
