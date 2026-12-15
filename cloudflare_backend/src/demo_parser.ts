import { subjectColorHex } from "./colors";

export interface ExcelDateCell {
  __excelDate: string;
}

export interface DemoParsedEntry {
  semester: string;
  course_code: string;
  subject_name: string;
  room: string;
  campus: string;
  group_section: string;
  instructor: string;
  credits: number;
  iso_weekday: number;
  period_range: string;
  start_time: string;
  end_time: string;
  specific_weeks: number[];
  color_hex: string;
  source: "demo";
  event_type: "class";
}

export interface DemoParseResult {
  entries: DemoParsedEntry[];
  warnings: string[];
  weeks: number[];
  semester: string;
  raw_row_count: number;
}

const WHITESPACE_RE = /\s+/g;
const TIME_RANGE_RE =
  /^\s*(\d{1,2}):(\d{2})(?::\d{2})?\s*[-–—~]\s*(\d{1,2}):(\d{2})(?::\d{2})?\s*$/;
const WEEKDAY_TOKEN_RE = /^(?:thu\s*|t)?([2-8])$/;
const WEEK_RANGE_RE = /^(\d+)\s*[-–—~]\s*(\d+)$/;
const SUBJECT_SPLIT_RE = /\s+[-–—]\s+/;
const ISO_DATE_RE = /^(\d{4})-(\d{2})-(\d{2})(?:[T\s].*)?$/;

function isExcelDateCell(value: unknown): value is ExcelDateCell {
  return (
    typeof value === "object" &&
    value !== null &&
    "__excelDate" in value &&
    typeof (value as ExcelDateCell).__excelDate === "string"
  );
}

export function cellToStr(value: unknown): string {
  if (value === null || value === undefined) {
    return "";
  }
  if (value instanceof Date && !Number.isNaN(value.getTime())) {
    const hh = String(value.getHours()).padStart(2, "0");
    const mm = String(value.getMinutes()).padStart(2, "0");
    return `${hh}:${mm}`;
  }
  if (isExcelDateCell(value)) {
    return value.__excelDate.trim();
  }
  if (typeof value === "number") {
    if (!Number.isFinite(value)) return "";
    return Number.isInteger(value) ? String(value) : String(value);
  }
  return String(value).replace(WHITESPACE_RE, " ").trim();
}

function stripAccentsLower(text: string): string {
  const replaced = text.replace(/đ/g, "d").replace(/Đ/g, "D");
  const normalized = replaced.normalize("NFD");
  const stripped = normalized.replace(/[\u0300-\u036f]/g, "");
  return stripped.replace(WHITESPACE_RE, " ").trim().toLowerCase();
}

function matchHeaderKey(rawCell: unknown): string | null {
  const h = stripAccentsLower(cellToStr(rawCell));
  if (!h) return null;

  if (
    h === "thu" ||
    h === "day" ||
    h === "day of week" ||
    h === "weekday" ||
    h.startsWith("thu ") ||
    h.startsWith("thu/")
  ) {
    return "weekday";
  }
  if (h === "buoi" || h === "session" || h.startsWith("buoi ")) {
    return "session";
  }
  if (
    h === "tiet" ||
    h === "tiet hoc" ||
    h === "period" ||
    h === "periods" ||
    h.startsWith("tiet ")
  ) {
    return "period";
  }
  if (
    h === "khung gio" ||
    h === "gio hoc" ||
    h === "gio" ||
    h === "time" ||
    h === "time range" ||
    h.includes("khung gio") ||
    h.includes("gio hoc")
  ) {
    return "time";
  }
  if (
    h === "ma mon" ||
    h === "ma mh" ||
    h === "ma mon hoc" ||
    h === "course code" ||
    h === "code" ||
    h.startsWith("ma mon") ||
    h.startsWith("ma mh")
  ) {
    return "course_code";
  }
  if (
    h === "so tin chi" ||
    h === "tin chi" ||
    h === "tc" ||
    h === "credits" ||
    h === "credit" ||
    h.includes("tin chi")
  ) {
    return "credits";
  }
  if (
    h === "mon hoc" ||
    h === "mon" ||
    h === "ten mon" ||
    h === "ten mon hoc" ||
    h === "subject" ||
    h === "subject name" ||
    h.includes("mon hoc")
  ) {
    return "subject";
  }
  if (
    h === "nhom" ||
    h === "nhom lop" ||
    h === "group" ||
    h === "group section" ||
    h.startsWith("nhom ")
  ) {
    return "group";
  }
  if (
    h === "phong" ||
    h === "phong hoc" ||
    h === "room" ||
    h.startsWith("phong ")
  ) {
    return "room";
  }
  if (
    h === "tuan hoc" ||
    h === "tuan" ||
    h === "weeks" ||
    h === "week" ||
    h === "specific weeks" ||
    h.includes("tuan hoc")
  ) {
    return "weeks";
  }
  return null;
}

function detectHeaderRow(rows: unknown[][]): {
  headerIdx: number;
  colMap: Record<string, number>;
} {
  const limit = Math.min(rows.length, 10);
  for (let idx = 0; idx < limit; idx++) {
    const row = Array.isArray(rows[idx]) ? rows[idx] : [];
    const colMap: Record<string, number> = {};
    for (let colIdx = 0; colIdx < row.length; colIdx++) {
      const key = matchHeaderKey(row[colIdx]);
      if (key && !(key in colMap)) {
        colMap[key] = colIdx;
      }
    }
    if ("subject" in colMap && Object.keys(colMap).length >= 3) {
      return { headerIdx: idx, colMap };
    }
  }
  throw new Error(
    "Could not detect schedule header row in the first 10 rows. " +
      "Expected Vietnamese or English columns such as Thứ, Tiết/Khung giờ, Môn học, Phòng, Tuần học."
  );
}

/**
 * Convert MyBK Vietnamese weekday token ('2'..'8', 'CN', 'Chủ nhật') to ISO weekday 1..7.
 */
export function parseWeekdayToIso(value: string): number | null {
  const token = (value || "").trim();
  if (!token || token === "--") return null;
  if (token === "2" || token === "3" || token === "4" || token === "5" || token === "6" || token === "7") {
    return Number(token) - 1;
  }
  const lower = token.toLowerCase();
  if (lower === "8" || lower === "cn" || lower === "chủ nhật") {
    return 7;
  }
  return null;
}

function parseSingleWeekdayToken(token: string): number | null {
  const norm = stripAccentsLower(token);
  if (!norm || norm === "--") return null;
  if (norm === "cn" || norm === "chu nhat" || norm === "sun" || norm === "sunday") {
    return 7;
  }
  const match = WEEKDAY_TOKEN_RE.exec(norm);
  if (match) {
    const dayNum = parseInt(match[1], 10);
    return dayNum === 8 ? 7 : dayNum - 1;
  }
  const englishMap: Record<string, number> = {
    mon: 1,
    monday: 1,
    tue: 2,
    tuesday: 2,
    wed: 3,
    wednesday: 3,
    thu: 4,
    thursday: 4,
    fri: 5,
    friday: 5,
    sat: 6,
    saturday: 6,
  };
  return englishMap[norm] ?? null;
}

function parseWeekdayCell(rawText: string): number[] {
  const cleaned = rawText.trim();
  if (!cleaned || cleaned === "--") return [];

  if (/[-–—~]/.test(cleaned)) {
    const match = /^(.*?)([-–—~])(.*)$/.exec(cleaned);
    if (match) {
      const start = parseSingleWeekdayToken(match[1].trim());
      const end = parseSingleWeekdayToken(match[3].trim());
      if (start !== null && end !== null && 1 <= start && start <= end && end <= 7) {
        const range: number[] = [];
        for (let d = start; d <= end; d++) {
          range.push(d);
        }
        return range;
      }
    }
    return [];
  }

  if (/[,;|]/.test(cleaned)) {
    const days: number[] = [];
    for (const tok of cleaned.split(/[,;|]/)) {
      const day = parseSingleWeekdayToken(tok);
      if (day === null) return [];
      if (!days.includes(day)) {
        days.push(day);
      }
    }
    return days;
  }

  const single = parseSingleWeekdayToken(cleaned);
  return single !== null ? [single] : [];
}

function parseTimeRange(rawText: string): [string, string] | null {
  const match = TIME_RANGE_RE.exec(rawText.trim());
  if (!match) return null;
  const sh = parseInt(match[1], 10);
  const sm = parseInt(match[2], 10);
  const eh = parseInt(match[3], 10);
  const em = parseInt(match[4], 10);
  if (
    sh < 0 ||
    sh > 23 ||
    sm < 0 ||
    sm > 59 ||
    eh < 0 ||
    eh > 23 ||
    em < 0 ||
    em > 59
  ) {
    return null;
  }
  if (sh > eh || (sh === eh && sm > em)) {
    return null;
  }
  return [
    `${String(sh).padStart(2, "0")}:${String(sm).padStart(2, "0")}`,
    `${String(eh).padStart(2, "0")}:${String(em).padStart(2, "0")}`,
  ];
}

function parsePeriodFallback(periodText: string): [string, string] | null {
  const matches = periodText.match(/\d+/g);
  if (!matches || matches.length === 0) return null;
  const nums = matches.map((n) => parseInt(n, 10));
  let startP = Math.max(1, Math.min(16, nums[0]));
  let endP = Math.max(1, Math.min(16, nums[nums.length - 1]));
  if (startP > endP) {
    [startP, endP] = [endP, startP];
  }
  return [
    `${String(5 + startP).padStart(2, "0")}:00`,
    `${String(5 + endP).padStart(2, "0")}:50`,
  ];
}

function recoverPeriodFromYmd(
  year: number,
  month: number,
  day: number
): { periodRange: string; times: [string, string]; note: string } {
  let startP = Math.max(1, Math.min(16, month));
  let endP = Math.max(1, Math.min(16, day));
  if (startP > endP) {
    [startP, endP] = [endP, startP];
  }
  const periodRange = `${startP} - ${endP}`;
  const times: [string, string] = [
    `${String(5 + startP).padStart(2, "0")}:00`,
    `${String(5 + endP).padStart(2, "0")}:50`,
  ];
  const dateLabel = `${String(year).padStart(4, "0")}-${String(month).padStart(
    2,
    "0"
  )}-${String(day).padStart(2, "0")}`;
  const note = `auto-converted Excel date cell (${dateLabel}) to period '${periodRange}'`;
  return { periodRange, times, note };
}

function parsePeriodCellRaw(
  rawCell: unknown,
  periodRaw: string
): { periodRange: string; times: [string, string] | null; note: string | null } {
  if (rawCell instanceof Date && !Number.isNaN(rawCell.getTime())) {
    const year = rawCell.getFullYear();
    if (year >= 1990) {
      return recoverPeriodFromYmd(
        year,
        rawCell.getMonth() + 1,
        rawCell.getDate()
      );
    }
  }
  if (isExcelDateCell(rawCell)) {
    const match = ISO_DATE_RE.exec(rawCell.__excelDate.trim());
    if (match) {
      const year = parseInt(match[1], 10);
      if (year >= 1990) {
        return recoverPeriodFromYmd(
          year,
          parseInt(match[2], 10),
          parseInt(match[3], 10)
        );
      }
    }
  }
  if (typeof rawCell === "string") {
    const match = ISO_DATE_RE.exec(rawCell.trim());
    if (match) {
      const year = parseInt(match[1], 10);
      if (year >= 1990) {
        return recoverPeriodFromYmd(
          year,
          parseInt(match[2], 10),
          parseInt(match[3], 10)
        );
      }
    }
  }
  return {
    periodRange: periodRaw,
    times: periodRaw ? parsePeriodFallback(periodRaw) : null,
    note: null,
  };
}

function parseSubjectCell(rawSubject: string): [string, string] {
  const trimmed = rawSubject.trim();
  const match = SUBJECT_SPLIT_RE.exec(trimmed);
  if (match && match.index !== undefined) {
    const code = trimmed.slice(0, match.index).trim();
    const name = trimmed.slice(match.index + match[0].length).trim();
    return [code, name];
  }
  return ["", trimmed];
}

function parseWeeksCell(rawWeeks: string): {
  weeks: number[];
  invalidTokens: string[];
} {
  const text = rawWeeks.trim();
  if (!text) return { weeks: [], invalidTokens: [] };

  const weeks = new Set<number>();
  const invalidTokens: string[] = [];

  for (const rawTok of text.split(/[,;|]/)) {
    const tok = rawTok.trim();
    if (!tok) continue;
    const rangeMatch = WEEK_RANGE_RE.exec(tok);
    if (rangeMatch) {
      let startW = parseInt(rangeMatch[1], 10);
      let endW = parseInt(rangeMatch[2], 10);
      if (startW > endW) {
        [startW, endW] = [endW, startW];
      }
      let added = false;
      for (let w = startW; w <= endW; w++) {
        if (w >= 1 && w <= 53) {
          weeks.add(w);
          added = true;
        }
      }
      if (!added) {
        invalidTokens.push(tok);
      }
    } else if (/^\d+$/.test(tok)) {
      const w = parseInt(tok, 10);
      if (w >= 1 && w <= 53) {
        weeks.add(w);
      } else {
        invalidTokens.push(tok);
      }
    } else {
      invalidTokens.push(tok);
    }
  }

  return {
    weeks: Array.from(weeks).sort((a, b) => a - b),
    invalidTokens,
  };
}

function recoverWeeksFromYmd(
  year: number,
  month: number,
  day: number
): { weeks: number[]; invalidTokens: string[]; note: string } {
  const candidates = [month, day];
  const yearSuffix = year % 100;
  if (yearSuffix >= 1 && yearSuffix <= 53) {
    candidates.push(yearSuffix);
  }
  const weeks = Array.from(
    new Set(candidates.filter((w) => Number.isInteger(w) && w >= 1 && w <= 53))
  ).sort((a, b) => a - b);
  const dateLabel = `${String(year).padStart(4, "0")}-${String(month).padStart(
    2,
    "0"
  )}-${String(day).padStart(2, "0")}`;
  const note = `auto-converted Excel date cell (${dateLabel}) to weeks [${weeks.join(
    ", "
  )}]`;
  return { weeks, invalidTokens: [], note };
}

function parseWeeksCellRaw(rawCell: unknown): {
  weeks: number[];
  invalidTokens: string[];
  note: string | null;
} {
  if (rawCell instanceof Date && !Number.isNaN(rawCell.getTime())) {
    return recoverWeeksFromYmd(
      rawCell.getFullYear(),
      rawCell.getMonth() + 1,
      rawCell.getDate()
    );
  }
  if (isExcelDateCell(rawCell)) {
    const match = ISO_DATE_RE.exec(rawCell.__excelDate.trim());
    if (match) {
      return recoverWeeksFromYmd(
        parseInt(match[1], 10),
        parseInt(match[2], 10),
        parseInt(match[3], 10)
      );
    }
  }
  if (typeof rawCell === "string") {
    const match = ISO_DATE_RE.exec(rawCell.trim());
    if (match) {
      return recoverWeeksFromYmd(
        parseInt(match[1], 10),
        parseInt(match[2], 10),
        parseInt(match[3], 10)
      );
    }
  }
  if (
    typeof rawCell === "number" &&
    Number.isFinite(rawCell) &&
    Number.isInteger(rawCell) &&
    rawCell >= 1 &&
    rawCell <= 53
  ) {
    return { weeks: [rawCell], invalidTokens: [], note: null };
  }
  const { weeks, invalidTokens } = parseWeeksCell(cellToStr(rawCell));
  return { weeks, invalidTokens, note: null };
}

/**
 * Parse a 2D cell array from an unofficial Excel demo timetable into normalized entries.
 */
export function parseDemoRows(rows: unknown[][], semester: string): DemoParseResult {
  if (!Array.isArray(rows) || rows.length === 0) {
    throw new Error("Workbook has no rows.");
  }

  const { headerIdx, colMap } = detectHeaderRow(rows);
  const cleanSemester = (semester || "").trim();

  const getCell = (row: unknown[], key: string): string => {
    const idx = colMap[key];
    if (idx === undefined || idx >= row.length) return "";
    return cellToStr(row[idx]);
  };

  const entries: DemoParsedEntry[] = [];
  const warnings: string[] = [];
  const assignedColors: Record<string, string> = {};
  let lastWeekdays: number[] | null = null;
  let rawRowCount = 0;

  for (let i = headerIdx + 1; i < rows.length; i++) {
    const row = Array.isArray(rows[i]) ? rows[i] : [];
    const excelRowNum = i + 1;

    const weekdayRaw = getCell(row, "weekday");
    const periodIdx = colMap["period"];
    const rawPeriodCell =
      periodIdx !== undefined && periodIdx < row.length ? row[periodIdx] : null;
    const periodRaw = cellToStr(rawPeriodCell);
    const timeRaw = getCell(row, "time");
    const courseCodeRaw = getCell(row, "course_code");
    const subjectRaw = getCell(row, "subject");
    const creditsRaw = getCell(row, "credits");
    const groupRaw = getCell(row, "group");
    const roomRaw = getCell(row, "room");
    const weeksIdx = colMap["weeks"];
    const rawWeeksCell =
      weeksIdx !== undefined && weeksIdx < row.length ? row[weeksIdx] : null;
    const weeksRaw = cellToStr(rawWeeksCell);

    if (
      !weekdayRaw &&
      !periodRaw &&
      !timeRaw &&
      !courseCodeRaw &&
      !subjectRaw &&
      !creditsRaw &&
      !groupRaw &&
      !roomRaw &&
      !weeksRaw
    ) {
      continue;
    }

    rawRowCount += 1;

    if (!subjectRaw) {
      warnings.push(`Row ${excelRowNum}: missing subject name; skipped.`);
      continue;
    }

    let weekdays: number[];
    if (weekdayRaw) {
      weekdays = parseWeekdayCell(weekdayRaw);
      if (weekdays.length === 0) {
        warnings.push(
          `Row ${excelRowNum}: unrecognized weekday '${weekdayRaw}'; skipped.`
        );
        continue;
      }
      lastWeekdays = weekdays;
    } else {
      if (!lastWeekdays || lastWeekdays.length === 0) {
        warnings.push(
          `Row ${excelRowNum}: blank weekday with no preceding row to carry forward; skipped.`
        );
        continue;
      }
      weekdays = [...lastWeekdays];
    }

    const { periodRange, times: periodTimes, note: periodNote } =
      parsePeriodCellRaw(rawPeriodCell, periodRaw);
    if (periodNote) {
      warnings.push(`Row ${excelRowNum}: ${periodNote}.`);
    }

    let times = timeRaw ? parseTimeRange(timeRaw) : null;
    if (times === null) {
      if (timeRaw) {
        warnings.push(
          `Row ${excelRowNum}: invalid time range '${timeRaw}', falling back to period '${periodRange}'.`
        );
      }
      times = periodTimes;
    }

    if (times === null) {
      warnings.push(
        `Row ${excelRowNum}: missing valid Khung giờ or Tiết for '${subjectRaw}'; skipped.`
      );
      continue;
    }

    const [startTime, endTime] = times;
    let courseCode = "";
    let subjectName = "";
    if ("course_code" in colMap) {
      if (courseCodeRaw) {
        courseCode = courseCodeRaw.trim();
        subjectName = subjectRaw.trim();
      } else {
        const splitMatch = /^([A-Za-z]{2,6}\d{3,5})\s*[-–—]\s+(.+)$/.exec(
          subjectRaw.trim()
        );
        if (splitMatch) {
          courseCode = splitMatch[1].trim();
          subjectName = splitMatch[2].trim();
        } else {
          courseCode = "";
          subjectName = subjectRaw.trim();
        }
      }
    } else {
      [courseCode, subjectName] = parseSubjectCell(subjectRaw);
    }
    if (!subjectName) {
      warnings.push(`Row ${excelRowNum}: empty subject name after parsing; skipped.`);
      continue;
    }

    let credits = 0.0;
    if (creditsRaw) {
      const parsedCredits = Number(creditsRaw.replace(/,/g, "."));
      if (
        Number.isFinite(parsedCredits) &&
        parsedCredits >= 0 &&
        parsedCredits <= 30
      ) {
        credits = parsedCredits;
      } else {
        warnings.push(
          `Row ${excelRowNum}: invalid credits '${creditsRaw}'; defaulting to 0.`
        );
      }
    }

    const { weeks: specificWeeks, invalidTokens: invalidWeekTokens, note: weeksNote } =
      parseWeeksCellRaw(rawWeeksCell);
    if (weeksNote) {
      warnings.push(`Row ${excelRowNum}: ${weeksNote}.`);
    }
    if (invalidWeekTokens.length > 0) {
      warnings.push(
        `Row ${excelRowNum}: ignored invalid week token(s) ${invalidWeekTokens.join(
          ", "
        )}.`
      );
    } else if (specificWeeks.length === 0) {
      warnings.push(
        `Row ${excelRowNum}: no weeks specified for '${subjectName}'.`
      );
    }

    const colorHex = subjectColorHex(courseCode, subjectName, assignedColors);

    for (const isoWeekday of weekdays) {
      entries.push({
        semester: cleanSemester,
        course_code: courseCode,
        subject_name: subjectName,
        room: roomRaw,
        campus: "",
        group_section: groupRaw,
        instructor: "",
        credits,
        iso_weekday: isoWeekday,
        period_range: periodRange,
        start_time: startTime,
        end_time: endTime,
        specific_weeks: specificWeeks,
        color_hex: colorHex,
        source: "demo",
        event_type: "class",
      });
    }
  }

  const allWeeksSet = new Set<number>();
  for (const entry of entries) {
    for (const w of entry.specific_weeks) {
      allWeeksSet.add(w);
    }
  }
  const weeks = Array.from(allWeeksSet).sort((a, b) => a - b);

  return {
    entries,
    warnings,
    weeks,
    semester: cleanSemester,
    raw_row_count: rawRowCount,
  };
}
