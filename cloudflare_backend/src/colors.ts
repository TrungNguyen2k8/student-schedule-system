export const EXAM_COLOR_HEX = "#D32F2F";

// Strictly non-red colors so red (#D32F2F) remains unmistakably reserved for exams.
export const SUBJECT_COLOR_PALETTE: readonly string[] = [
  "#3B82F6", // Blue
  "#10B981", // Emerald
  "#F59E0B", // Amber
  "#8B5CF6", // Violet
  "#06B6D4", // Cyan
  "#6366F1", // Indigo
  "#14B8A6", // Teal
  "#84CC16", // Lime
  "#0EA5E9", // Sky
  "#22C55E", // Green
  "#A855F7", // Purple
  "#EAB308", // Yellow/Gold
  "#1D4ED8", // Royal Blue
  "#059669", // Deep Emerald
  "#0891B2", // Deep Cyan
  "#4F46E5", // Deep Indigo
  "#65A30D", // Deep Lime
  "#7C3AED", // Deep Violet
  "#CA8A04", // Deep Gold
  "#475569", // Slate
] as const;

export function subjectColorHex(
  courseCode: string,
  subjectName: string,
  assigned: Map<string, string> | Record<string, string>
): string {
  const key = (courseCode || subjectName).trim().toUpperCase();
  if (assigned instanceof Map) {
    const existing = assigned.get(key);
    if (existing !== undefined) {
      return existing;
    }
    const color = SUBJECT_COLOR_PALETTE[assigned.size % SUBJECT_COLOR_PALETTE.length];
    assigned.set(key, color);
    return color;
  }
  if (!(key in assigned)) {
    const count = Object.keys(assigned).length;
    assigned[key] = SUBJECT_COLOR_PALETTE[count % SUBJECT_COLOR_PALETTE.length];
  }
  return assigned[key];
}
