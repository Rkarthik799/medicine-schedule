'use strict';

const crypto = require('node:crypto');
const moment = require('moment-timezone');

const DEFAULT_TIMEZONE = 'Etc/UTC';

function validTimezone(value) {
  return typeof value === 'string' && moment.tz.zone(value) !== null;
}

function resolveTimezone(medicine, user) {
  const candidates = [
    medicine && medicine.timezone,
    medicine && medicine.timeZone,
    user && user.timezone,
    user && user.timeZone,
  ];
  return candidates.find(validTimezone) || DEFAULT_TIMEZONE;
}

function normalizeWeekDays(value) {
  if (!Array.isArray(value)) {return [];}
  return [...new Set(value
    .map(Number)
    .filter((day) => Number.isInteger(day) && day >= 1 && day <= 7))]
    .sort((a, b) => a - b);
}

function normalizeTimes(value) {
  if (!Array.isArray(value)) {return [];}
  const unique = new Map();
  value.forEach((item) => {
    if (
      !item ||
      item.hour === null ||
      item.hour === undefined ||
      item.minute === null ||
      item.minute === undefined
    ) {
      return;
    }
    const hour = Number(item.hour);
    const minute = Number(item.minute);
    if (
      Number.isInteger(hour) && hour >= 0 && hour <= 23 &&
      Number.isInteger(minute) && minute >= 0 && minute <= 59
    ) {
      unique.set(`${hour}:${minute}`, {hour, minute});
    }
  });
  return [...unique.values()].sort(
    (left, right) => left.hour - right.hour || left.minute - right.minute,
  );
}

function stablePositiveInt(value) {
  const digest = crypto.createHash('sha256').update(value).digest();
  return digest.readUInt32BE(0) & 0x7fffffff;
}

function stableSlotId(uid, medicineId, hour, minute, weekDay) {
  return crypto
    .createHash('sha256')
    .update(`${uid}\0${medicineId}\0${hour}:${minute}\0${weekDay || 'daily'}`)
    .digest('hex')
    .slice(0, 40);
}

function buildScheduleSlots(uid, medicineId, medicine, timezone) {
  const times = normalizeTimes(medicine && medicine.times);
  const isDaily = !medicine || medicine.isDaily !== false;
  const weekDays = isDaily ? [] : normalizeWeekDays(medicine.weekDays);
  if (!isDaily && weekDays.length === 0) {return [];}

  const clientSlots = Array.isArray(medicine && medicine.notificationSlots) ?
    medicine.notificationSlots :
    [];
  const notificationIdFor = (hour, minute, weekDay) => {
    const supplied = clientSlots.find((slot) =>
      Number(slot.hour) === hour &&
      Number(slot.minute) === minute &&
      (weekDay === null || weekDay === undefined ?
        slot.weekDay === null || slot.weekDay === undefined :
        Number(slot.weekDay) === weekDay),
    );
    const suppliedId = Number(supplied && supplied.notificationId);
    if (
      Number.isInteger(suppliedId) &&
      suppliedId >= 0 &&
      suppliedId <= 0x7fffffff
    ) {
      return suppliedId;
    }
    return stablePositiveInt(
      `${uid}\0${medicineId}\0${hour}:${minute}\0${weekDay || 'daily'}`,
    );
  };
  const createSlot = ({hour, minute}, weekDay) => ({
      id: stableSlotId(uid, medicineId, hour, minute, weekDay),
      uid,
      medicineId,
      timezone,
      time: {hour, minute},
      recurrence: weekDay === null || weekDay === undefined ?
        {type: 'daily'} :
        {type: 'weekly', weekDays: [weekDay]},
      notificationId: notificationIdFor(hour, minute, weekDay),
  });
  if (isDaily) {return times.map((time) => createSlot(time, null));}
  return times.flatMap((time) =>
    weekDays.map((weekDay) => createSlot(time, weekDay)),
  );
}

function nextRunAfter(slot, after) {
  if (!slot || !validTimezone(slot.timezone)) {
    throw new Error('A valid IANA timezone is required');
  }
  const afterDate = after instanceof Date ? after : new Date(after);
  if (Number.isNaN(afterDate.getTime())) {throw new Error('Invalid after date');}

  const hour = Number(slot.time && slot.time.hour);
  const minute = Number(slot.time && slot.time.minute);
  const start = moment.tz(afterDate, slot.timezone).startOf('day');
  const weekly = slot.recurrence && slot.recurrence.type === 'weekly';
  const weekDays = normalizeWeekDays(slot.recurrence && slot.recurrence.weekDays);
  if (weekly && weekDays.length === 0) {return null;}

  for (let offset = 0; offset <= 14; offset += 1) {
    const day = start.clone().add(offset, 'days');
    if (weekly && !weekDays.includes(day.isoWeekday())) {continue;}
    // Construct from local calendar fields so timezone offset changes are
    // applied on DST boundaries. Moment shifts nonexistent wall times forward.
    const candidate = moment.tz({
      year: day.year(),
      month: day.month(),
      day: day.date(),
      hour,
      minute,
      second: 0,
      millisecond: 0,
    }, slot.timezone);
    if (candidate.valueOf() > afterDate.getTime()) {return candidate.toDate();}
  }
  return null;
}

function advanceRun(slot, previousRun, now) {
  const previous = previousRun instanceof Date ?
    previousRun :
    new Date(previousRun);
  const current = now instanceof Date ? now : new Date(now);
  const boundary = new Date(Math.max(previous.getTime(), current.getTime()));
  return nextRunAfter(slot, boundary);
}

function occurrenceKey(scheduleId, runAt) {
  const date = runAt instanceof Date ? runAt : new Date(runAt);
  return `${scheduleId}:${date.getTime()}`;
}

module.exports = {
  DEFAULT_TIMEZONE,
  advanceRun,
  buildScheduleSlots,
  nextRunAfter,
  normalizeTimes,
  normalizeWeekDays,
  occurrenceKey,
  resolveTimezone,
  stablePositiveInt,
  stableSlotId,
  validTimezone,
};
