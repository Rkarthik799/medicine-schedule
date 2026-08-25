'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  DEFAULT_TIMEZONE,
  advanceRun,
  buildScheduleSlots,
  nextRunAfter,
  normalizeTimes,
  occurrenceKey,
  resolveTimezone,
} = require('../scheduling');

test('normalizes, sorts, and deduplicates valid medicine times', () => {
  assert.deepEqual(normalizeTimes([
    {hour: 20, minute: 5},
    {hour: '8', minute: '30'},
    {hour: 8, minute: 30},
    {hour: 24, minute: 0},
    null,
  ]), [
    {hour: 8, minute: 30},
    {hour: 20, minute: 5},
  ]);
});

test('resolves a valid medicine or user timezone with a safe fallback', () => {
  assert.equal(
    resolveTimezone({timezone: 'Asia/Kolkata'}, {timezone: 'Europe/London'}),
    'Asia/Kolkata',
  );
  assert.equal(
    resolveTimezone({timezone: 'Not/AZone'}, {timezone: 'Europe/London'}),
    'Europe/London',
  );
  assert.equal(resolveTimezone({}, {}), DEFAULT_TIMEZONE);
});

test('builds stable daily slots and notification IDs', () => {
  const medicine = {
    times: [{hour: 18, minute: 0}, {hour: 8, minute: 30}],
    isDaily: true,
  };
  const first = buildScheduleSlots('user-1', 'medicine-1', medicine, 'Etc/UTC');
  const second = buildScheduleSlots('user-1', 'medicine-1', medicine, 'Etc/UTC');

  assert.equal(first.length, 2);
  assert.deepEqual(first, second);
  assert.equal(first[0].recurrence.type, 'daily');
  assert.ok(Number.isInteger(first[0].notificationId));
  assert.ok(first[0].notificationId >= 0);
});

test('rejects a weekly medicine without valid weekdays', () => {
  assert.deepEqual(buildScheduleSlots('u', 'm', {
    times: [{hour: 9, minute: 0}],
    isDaily: false,
    weekDays: [0, 8],
  }, 'Etc/UTC'), []);
});

test('splits weekly days and preserves client notification IDs', () => {
  const slots = buildScheduleSlots('u', 'm', {
    times: [{hour: 9, minute: 0}],
    isDaily: false,
    weekDays: [1, 5],
    notificationSlots: [
      {hour: 9, minute: 0, weekDay: 1, notificationId: 101},
      {hour: 9, minute: 0, weekDay: 5, notificationId: 105},
    ],
  }, 'Etc/UTC');

  assert.equal(slots.length, 2);
  assert.deepEqual(slots.map((slot) => slot.notificationId), [101, 105]);
  assert.deepEqual(
    slots.map((slot) => slot.recurrence.weekDays),
    [[1], [5]],
  );
});

test('finds the next selected ISO weekday in local time', () => {
  const slot = {
    timezone: 'Asia/Kolkata',
    time: {hour: 9, minute: 15},
    recurrence: {type: 'weekly', weekDays: [1, 5]},
  };
  // Tuesday, 4 August 2026.
  const next = nextRunAfter(slot, new Date('2026-08-04T00:00:00.000Z'));
  assert.equal(next.toISOString(), '2026-08-07T03:45:00.000Z');
});

test('keeps daily wall-clock time across spring DST transition', () => {
  const slot = {
    timezone: 'America/New_York',
    time: {hour: 8, minute: 0},
    recurrence: {type: 'daily'},
  };
  const beforeDst = nextRunAfter(slot, new Date('2026-03-07T13:01:00.000Z'));
  assert.equal(beforeDst.toISOString(), '2026-03-08T12:00:00.000Z');

  const afterDst = nextRunAfter(slot, beforeDst);
  assert.equal(afterDst.toISOString(), '2026-03-09T12:00:00.000Z');
});

test('keeps daily wall-clock time across autumn DST transition', () => {
  const slot = {
    timezone: 'Europe/London',
    time: {hour: 8, minute: 0},
    recurrence: {type: 'daily'},
  };
  const next = nextRunAfter(slot, new Date('2026-10-24T07:01:00.000Z'));
  assert.equal(next.toISOString(), '2026-10-25T08:00:00.000Z');
});

test('advances past missed occurrences and creates stable occurrence keys', () => {
  const slot = {
    timezone: 'Etc/UTC',
    time: {hour: 8, minute: 0},
    recurrence: {type: 'daily'},
  };
  const previous = new Date('2026-08-01T08:00:00.000Z');
  const now = new Date('2026-08-06T10:00:00.000Z');
  assert.equal(
    advanceRun(slot, previous, now).toISOString(),
    '2026-08-07T08:00:00.000Z',
  );
  assert.equal(
    occurrenceKey('schedule-a', previous),
    `schedule-a:${previous.getTime()}`,
  );
});
