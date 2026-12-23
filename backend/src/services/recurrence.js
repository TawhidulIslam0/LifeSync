function parseIsoDate(dateStr) {
  const [y, m, d] = dateStr.split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, d));
}

function formatIsoDate(dateObj) {
  return dateObj.toISOString().slice(0, 10);
}

function addDaysUtc(dateObj, days) {
  const copy = new Date(dateObj.getTime());
  copy.setUTCDate(copy.getUTCDate() + days);
  return copy;
}

function addMonthsClampedUtc(dateObj, months) {
  const year = dateObj.getUTCFullYear();
  const month = dateObj.getUTCMonth() + months;
  const day = dateObj.getUTCDate();
  const lastDay = new Date(Date.UTC(year, month + 1, 0)).getUTCDate();
  return new Date(Date.UTC(year, month, Math.min(day, lastDay)));
}

function computeNextDueDate(currentDueDateStr, rule) {
  if (!rule || rule.enabled === false) return null;

  const baseStr =
    currentDueDateStr || rule.start_date || formatIsoDate(new Date());
  const base = parseIsoDate(baseStr);
  const freq = rule.frequency;
  let nextDate = null;

  switch (freq) {
    case 'daily':
      nextDate = addDaysUtc(base, 1);
      break;
    case 'weekdays': {
      nextDate = addDaysUtc(base, 1);
      while (nextDate.getUTCDay() === 0 || nextDate.getUTCDay() === 6) {
        nextDate = addDaysUtc(nextDate, 1);
      }
      break;
    }
    case 'weekly':
      nextDate = addDaysUtc(base, 7);
      break;
    case 'biweekly':
      nextDate = addDaysUtc(base, 14);
      break;
    case 'monthly':
      nextDate = addMonthsClampedUtc(base, 1);
      break;
    case 'yearly':
      nextDate = addMonthsClampedUtc(base, 12);
      break;
    case 'custom': {
      const interval = Math.max(1, Number(rule.interval || 1));
      const unit = rule.unit || 'days';
      if (
        unit === 'weeks' &&
        Array.isArray(rule.days_of_week) &&
        rule.days_of_week.length > 0
      ) {
        const allowed = new Set(rule.days_of_week.map(Number));
        const baseDow = base.getUTCDay();
        for (let offset = 1; offset <= 7 * interval + 6; offset++) {
          const candidate = addDaysUtc(base, offset);
          if (!allowed.has(candidate.getUTCDay())) continue;
          const candidateDow = candidate.getUTCDay();
          if (offset < 7 && candidateDow > baseDow) {
            nextDate = candidate;
            break;
          }
          if (offset >= 7 * interval - baseDow) {
            nextDate = candidate;
            break;
          }
        }
      } else if (unit === 'months') {
        nextDate = addMonthsClampedUtc(base, interval);
      } else if (unit === 'years') {
        nextDate = addMonthsClampedUtc(base, interval * 12);
      } else {
        const mult = unit === 'weeks' ? 7 : 1;
        nextDate = addDaysUtc(base, interval * mult);
      }
      break;
    }
    default:
      return null;
  }

  if (!nextDate) return null;
  const nextIso = formatIsoDate(nextDate);
  if (rule.end_date && nextIso > rule.end_date) return null;
  return nextIso;
}

function computeNextReminderAt(
  nextDueDateStr,
  reminderMinutesBefore,
  existingReminderAt
) {
  if (!nextDueDateStr) return null;
  const baseMs = Date.parse(`${nextDueDateStr}T09:00:00.000Z`);
  if (Number.isFinite(reminderMinutesBefore)) {
    return new Date(baseMs - reminderMinutesBefore * 60 * 1000).toISOString();
  }
  if (existingReminderAt) {
    const existing = new Date(existingReminderAt);
    if (!Number.isNaN(existing.getTime())) {
      const utcTime = existing.toISOString().slice(11, 19);
      return `${nextDueDateStr}T${utcTime}.000Z`;
    }
  }
  return null;
}

module.exports = {
  computeNextDueDate,
  computeNextReminderAt,
  formatIsoDate,
};