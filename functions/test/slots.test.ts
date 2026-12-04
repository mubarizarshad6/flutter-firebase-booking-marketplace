import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';

import { availableSlots, lockCells, type SlotRules } from '../src/domain/slots.js';
import { percent, platformFee, quoteCancellation, TRANSITIONS } from '../src/domain/rules.js';

interface Fixture {
  rules: SlotRules;
  cases: { name: string; timeZone: string; weeklyHours: Record<string, { start: number; end: number }[]>; durationMinutes: number; now: string; busy: [string, string][]; expected: string[] }[];
}

const fixture = JSON.parse(readFileSync(new URL('../../test/fixtures/slots.json', import.meta.url), 'utf8')) as Fixture;

describe('availableSlots matches the Dart engine on the shared fixtures', () => {
  for (const c of fixture.cases) {
    it(c.name, () => {
      const slots = availableSlots({
        weeklyHours: c.weeklyHours,
        timeZone: c.timeZone,
        durationMinutes: c.durationMinutes,
        now: new Date(c.now),
        busy: c.busy.map(([s, e]) => ({ start: new Date(s), end: new Date(e) })),
        rules: fixture.rules,
      });
      expect(slots.map((s) => s.toISOString().replace('.000', ''))).toEqual(c.expected);
    });
  }
});

describe('lockCells', () => {
  it('overlapping intervals share a cell, adjacent ones do not', () => {
    const a = new Set(lockCells(new Date('2026-12-07T15:00Z'), new Date('2026-12-07T16:00Z')));
    expect(a.size).toBe(4);
    expect(lockCells(new Date('2026-12-07T15:59Z'), new Date('2026-12-07T17:00Z')).some((c) => a.has(c))).toBe(true);
    expect(lockCells(new Date('2026-12-07T16:00Z'), new Date('2026-12-07T17:00Z')).some((c) => a.has(c))).toBe(false);
  });
});

describe('money and policy (same numbers as the Dart tests)', () => {
  it('rounds fees half up to the cent', () => {
    expect(platformFee(12345)).toBe(1235);
    expect(percent(12000, 25)).toBe(3000);
  });

  it('charges a late fee only when the customer cancels an accepted job within 24 hours', () => {
    const start = new Date('2026-12-10T15:00Z');
    const at = (h: number) => new Date(start.getTime() - h * 3_600_000);
    expect(quoteCancellation({ status: 'accepted', start, price: 12000, by: 'customer', now: at(24) })).toEqual({ kind: 'releaseHold', fee: 0 });
    expect(quoteCancellation({ status: 'accepted', start, price: 12000, by: 'customer', now: at(23) })).toEqual({ kind: 'chargeLateFee', fee: 3000 });
    expect(quoteCancellation({ status: 'accepted', start, price: 12000, by: 'pro', now: at(1) }).kind).toBe('releaseHold');
    expect(quoteCancellation({ status: 'requested', start, price: 12000, by: 'customer', now: at(1) }).kind).toBe('releaseHold');
  });

  it('final states have no way out', () => {
    for (const s of ['declined', 'cancelled', 'completed', 'paymentFailed'] as const) expect(TRANSITIONS[s]).toEqual([]);
  });
});
