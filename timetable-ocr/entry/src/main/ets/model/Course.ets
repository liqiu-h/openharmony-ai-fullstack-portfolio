/**
 * 课程数据模型与通用算法。
 * 这一份文件只放“数据”和“规则”，不涉及界面，
 * 后面的识别、校正、冲突检测、持久化都复用这里。
 */
export interface Course {
  id: string;
  name: string;
  weekday: number;      // 1~7，1 表示周一；0 表示未识别
  startSection: number; // 起始节次
  endSection: number;   // 结束节次
  startWeek: number;    // 起始周
  endWeek: number;      // 结束周
  room: string;
  teacher: string;
  rawText: string;
}

export const WEEK_LABELS: string[] = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
export const MAX_SECTION: number = 12;
export const MAX_WEEK: number = 30;

export function cloneCourse(c: Course): Course {
  return {
    id: c.id,
    name: c.name,
    weekday: c.weekday,
    startSection: c.startSection,
    endSection: c.endSection,
    startWeek: c.startWeek,
    endWeek: c.endWeek,
    room: c.room,
    teacher: c.teacher,
    rawText: c.rawText
  };
}

/** 判断一门课的关键字段是否齐全。教室、教师允许为空，但会在界面上标出。 */
export function isCourseComplete(c: Course): boolean {
  return c.name.trim().length > 0
    && c.weekday >= 1 && c.weekday <= 7
    && c.startSection >= 1 && c.endSection <= MAX_SECTION
    && c.startSection <= c.endSection
    && c.startWeek >= 1 && c.endWeek <= MAX_WEEK
    && c.startWeek <= c.endWeek;
}

/** 返回缺失/异常字段的中文说明，空数组表示全部正常。 */
export function courseProblems(c: Course): string[] {
  const problems: string[] = [];
  if (c.name.trim().length === 0) {
    problems.push('课程名未填写');
  }
  if (c.weekday < 1 || c.weekday > 7) {
    problems.push('星期未识别');
  }
  if (c.startSection < 1 || c.startSection > MAX_SECTION) {
    problems.push('开始节次无效');
  }
  if (c.endSection < 1 || c.endSection > MAX_SECTION) {
    problems.push('结束节次无效');
  } else if (c.startSection > c.endSection) {
    problems.push('节次起止顺序错误');
  }
  if (c.startWeek < 1 || c.startWeek > MAX_WEEK) {
    problems.push('开始周无效');
  }
  if (c.endWeek < 1 || c.endWeek > MAX_WEEK) {
    problems.push('结束周无效');
  } else if (c.startWeek > c.endWeek) {
    problems.push('周次起止顺序错误');
  }
  if (c.room.trim().length === 0) {
    problems.push('教室未识别');
  }
  if (c.teacher.trim().length === 0) {
    problems.push('教师未识别');
  }
  return problems;
}

/** 反馈给用户的简明课程时间描述。 */
export function courseTimeText(c: Course): string {
  const week = c.weekday >= 1 && c.weekday <= 7 ? WEEK_LABELS[c.weekday - 1] : '星期?';
  const sections = c.startSection >= 1 && c.endSection >= 1
    ? `第${c.startSection}-${c.endSection}节` : '节次?';
  const weeks = c.startWeek >= 1 && c.endWeek >= 1
    ? `${c.startWeek}-${c.endWeek}周` : '周次?';
  return `${week} ${sections} ${weeks}`;
}

/** 合并导入时用来判断“是不是同一门课”的组合键。 */
export function courseKey(c: Course): string {
  return `${c.name.trim()}|${c.weekday}|${c.startSection}|${c.endSection}|${c.startWeek}|${c.endWeek}`;
}

/** 两门课是否冲突：同一天 + 节次区间重叠 + 周次区间重叠。 */
export function hasConflict(a: Course, b: Course): boolean {
  if (a.weekday < 1 || b.weekday < 1) {
    return false;
  }
  return a.weekday === b.weekday
    && a.startWeek <= b.endWeek && b.startWeek <= a.endWeek
    && a.startSection <= b.endSection && b.startSection <= a.endSection;
}

/** 返回与 newCourse 冲突的已有课程。 */
export function findConflicts(newCourse: Course, existing: Course[]): Course[] {
  return existing.filter((c: Course) => hasConflict(newCourse, c));
}

/** 用中文描述冲突原因，方便直接展示在弹窗里。 */
export function conflictReason(a: Course, b: Course): string {
  if (!hasConflict(a, b)) {
    return '';
  }
  const sameDay = courseTimeText(a).split(' ')[0];
  return `《${a.name}》与《${b.name}》冲突：${sameDay}，` +
    `节次 ${a.startSection}-${a.endSection} 与 ${b.startSection}-${b.endSection} 重叠，` +
    `周次 ${a.startWeek}-${a.endWeek} 与 ${b.startWeek}-${b.endWeek} 重叠。`;
}
