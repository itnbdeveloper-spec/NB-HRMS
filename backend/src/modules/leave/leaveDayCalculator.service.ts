import { prisma } from '../../config/prisma';

const WEEKDAY_CODES = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'] as const;

function toUtcDateOnly(d: Date): Date {
  return new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()));
}

function addDaysUtc(dateOnly: Date, days: number): Date {
  const d = new Date(dateOnly);
  d.setUTCDate(d.getUTCDate() + days);
  return d;
}

type LeaveTypeConfig = {
  code: string;
  skipPublicHolidays: boolean;
  skipWeekends: boolean;
  allowHalfDay: boolean;
};

async function getLeaveTypeConfig(leaveTypeId: string): Promise<LeaveTypeConfig> {
  const lt = await prisma.leaveType.findUnique({
    where: { id: leaveTypeId },
    select: { code: true, skipPublicHolidays: true, skipWeekends: true, allowHalfDay: true },
  });
  if (!lt) throw new Error('Leave type not found');
  return lt;
}

async function getHolidaySet(year: number): Promise<Set<string>> {
  const rows = await prisma.publicHoliday.findMany({
    where: { year },
    select: { date: true },
  });
  const set = new Set<string>();
  for (const r of rows) {
    const d = toUtcDateOnly(r.date);
    set.add(d.toISOString().slice(0, 10));
  }
  return set;
}

function normalizeWeeklyOffDays(input: unknown): Set<string> {
  const raw = Array.isArray(input) ? input : [];
  const normalized = raw
    .map((d) => String(d).trim().toUpperCase())
    .filter((d): d is (typeof WEEKDAY_CODES)[number] =>
      (WEEKDAY_CODES as readonly string[]).includes(d),
    );
  return new Set(normalized.length ? normalized : ['SUN']);
}

async function getEmployeeWeeklyOffDays(employeeId?: number): Promise<Set<string>> {
  if (!employeeId) return new Set(['SUN']);
  const info = await prisma.employeeGeneralInfo.findUnique({
    where: { employeeId },
    select: { weeklyOffDays: true },
  });
  return normalizeWeeklyOffDays(info?.weeklyOffDays);
}

function weekdayCodeUtc(dateOnly: Date): string {
  return WEEKDAY_CODES[dateOnly.getUTCDay()] ?? 'SUN';
}

function isWeeklyOff(dateOnly: Date, weeklyOffDays: Set<string>): boolean {
  return weeklyOffDays.has(weekdayCodeUtc(dateOnly));
}

/**
 * Calculates leave days inclusive between two dates (UTC date-only).
 * Weekly offs come from the employee's General Settings weekly holidays.
 * Those off days are paid in salary and are not counted as leave days.
 *
 * Rules:
 * - Skip the employee's marked weekly off days.
 * - Optionally skip public holidays.
 * - If isHalfDay=true => fromDate and toDate must be same calendar day, returns 0.5.
 */
export async function calculateLeaveDays(params: {
  fromDate: Date;
  toDate: Date;
  isHalfDay: boolean;
  leaveTypeId: string;
  employeeId?: number;
}): Promise<number> {
  const { fromDate, toDate, isHalfDay, leaveTypeId, employeeId } = params;

  const cfg = await getLeaveTypeConfig(leaveTypeId);
  const isWfh = cfg.code.trim().toUpperCase() === 'WFH';
  const weeklyOffDays = isWfh ? new Set<string>() : await getEmployeeWeeklyOffDays(employeeId);

  const from = toUtcDateOnly(fromDate);
  const to = toUtcDateOnly(toDate);
  if (to.getTime() < from.getTime()) throw new Error('toDate must be on/after fromDate');

  if (isHalfDay) {
    if (!cfg.allowHalfDay) throw new Error('Half-day is not allowed for this leave type');
    if (from.getTime() !== to.getTime()) throw new Error('Half-day leave must be a single day');
    // WFH is allowed on company holidays and weekly offs
    if (!isWfh) {
      if (isWeeklyOff(from, weeklyOffDays)) return 0;
      if (cfg.skipPublicHolidays) {
        const hs = await getHolidaySet(from.getUTCFullYear());
        if (hs.has(from.toISOString().slice(0, 10))) return 0;
      }
    }
    return 0.5;
  }

  const years = new Set<number>();
  for (let d = new Date(from); d.getTime() <= to.getTime(); d = addDaysUtc(d, 1)) {
    years.add(d.getUTCFullYear());
  }
  const holidaySets: Record<number, Set<string>> = {};
  if (!isWfh && cfg.skipPublicHolidays) {
    for (const y of years) holidaySets[y] = await getHolidaySet(y);
  }

  let total = 0;
  for (let d = new Date(from); d.getTime() <= to.getTime(); d = addDaysUtc(d, 1)) {
    if (!isWfh) {
      if (isWeeklyOff(d, weeklyOffDays)) continue;
      if (cfg.skipPublicHolidays) {
        const key = d.toISOString().slice(0, 10);
        if (holidaySets[d.getUTCFullYear()]?.has(key)) continue;
      }
    }
    total += 1;
  }
  return total;
}
