import { Course } from '../model/Course';

/**
 * 把 OCR 返回的一整段文字解析成 Course 数组。
 *
 * 支持的典型格式：
 *   高等数学 周一 第3-4节 3-16周 A302 张老师
 *   大学英语 星期三 5-6节 1-16周 博学楼B201 李老师
 *   体育 周五 第7节 1-8周 操场 王老师
 *
 * 解析失败的“半条数据”不会直接丢掉，而是生成带 0/空字符串的草稿，
 * 让用户在“预览与校正”页面补全。只有完全不像课程的行才会被跳过。
 */
const WEEKDAY_MAP: Record<string, number> = {
  '一': 1, '二': 2, '三': 3, '四': 4, '五': 5, '六': 6, '日': 7, '天': 7
};

const WEEKDAY_RE: RegExp = /(?:星期|周)([一二三四五六日天])/;
const SECTION_RANGE_RE: RegExp = /第?\s*(\d{1,2})\s*[-~—–至]\s*(\d{1,2})\s*节/;
const SECTION_SINGLE_RE: RegExp = /第\s*(\d{1,2})\s*节/;
const WEEK_RANGE_RE: RegExp = /(\d{1,2})\s*[-~—–至]\s*(\d{1,2})\s*周/;
const WEEK_SINGLE_RE: RegExp = /(\d{1,2})\s*周/;
const TEACHER_RE: RegExp = /([\u4e00-\u9fa5]{1,4}(?:老师|教授|讲师))/;
const ROOM_LABEL_RE: RegExp = /(?:教室|地点)[:：]?\s*([^\s，,。;；]+)/;

function cleanLine(raw: string): string {
  return raw
    .replace(/\u00a0/g, ' ')
    .replace(/[|｜]/g, ' ')
    .replace(/[，,；;]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function looksLikeHeader(line: string): boolean {
  if (WEEKDAY_RE.test(line) || SECTION_RANGE_RE.test(line) || SECTION_SINGLE_RE.test(line)) {
    return false;
  }
  return /课程表|节次|时间|星期|上午|下午|午休|备注|学分|教师|教室|班级|制表|教务处|学期/.test(line);
}

function isTimeToken(token: string): boolean {
  return WEEKDAY_RE.test(token)
    || SECTION_RANGE_RE.test(token)
    || SECTION_SINGLE_RE.test(token)
    || WEEK_RANGE_RE.test(token)
    || WEEK_SINGLE_RE.test(token);
}

function findName(line: string, weekdayIndex: number): string {
  const tokens: string[] = line.split(' ').filter((t: string) => t.length > 0);

  // 优先取“周X”之前的部分，例如“高等数学 周一 第3-4节...”里的“高等数学”
  if (weekdayIndex > 0) {
    let prefix: string = line.substring(0, weekdayIndex).trim();
    prefix = prefix.replace(/^[\d.、\-—\s]+/, '').replace(/[：:]\s*$/, '').trim();
    if (prefix.length >= 2 && prefix.length <= 20 && !isTimeToken(prefix)) {
      return prefix;
    }
  }

  // 兼容“周一 高等数学 第3-4节...”这种星期在前的格式
  for (let i = 0; i < tokens.length; i++) {
    const t: string = tokens[i];
    if (isTimeToken(t)) {
      continue;
    }
    if (/^(第?\d|教室|地点|备注|课程表|星期|上午|下午|午休)/.test(t)) {
      continue;
    }
    if (t.length >= 2 && t.length <= 20 && !TEACHER_RE.test(t)) {
      return t;
    }
  }
  return '';
}

function findRoom(line: string): string {
  const label = line.match(ROOM_LABEL_RE);
  if (label && label[1]) {
    return label[1];
  }

  const tokens: string[] = line.split(' ').filter((t: string) => t.length > 0);
  for (let i = 0; i < tokens.length; i++) {
    const t: string = tokens[i];
    // A302、B201、教1-101 这类教室编号
    if (/^[A-Za-z]{1,4}\d{2,4}[A-Za-z]?$/.test(t)) {
      return t;
    }
    if (/^(教|实验|实训|综合|博学|明理|致远|操场|体育馆)[\u4e00-\u9fa5A-Za-z0-9\-]{1,16}$/.test(t)) {
      return t;
    }
  }
  return '';
}

function findTeacher(line: string): string {
  const m = line.match(TEACHER_RE);
  return m && m[1] ? m[1] : '';
}

function parseLine(rawLine: string, idx: number): Course | null {
  const line: string = cleanLine(rawLine);
  if (line.length < 4 || looksLikeHeader(line)) {
    return null;
  }

  const wdMatch = line.match(WEEKDAY_RE);
  const wdIndex: number = wdMatch ? line.search(WEEKDAY_RE) : -1;
  const weekday: number = wdMatch && wdMatch[1] ? WEEKDAY_MAP[wdMatch[1]] : 0;

  let startSection: number = 0;
  let endSection: number = 0;
  const secRange = line.match(SECTION_RANGE_RE);
  if (secRange) {
    startSection = Number.parseInt(secRange[1], 10);
    endSection = Number.parseInt(secRange[2], 10);
  } else {
    const secSingle = line.match(SECTION_SINGLE_RE);
    if (secSingle) {
      startSection = Number.parseInt(secSingle[1], 10);
      endSection = startSection;
    }
  }

  let startWeek: number = 0;
  let endWeek: number = 0;
  const wkRange = line.match(WEEK_RANGE_RE);
  if (wkRange) {
    startWeek = Number.parseInt(wkRange[1], 10);
    endWeek = Number.parseInt(wkRange[2], 10);
  } else {
    const wkSingle = line.match(WEEK_SINGLE_RE);
    if (wkSingle) {
      startWeek = Number.parseInt(wkSingle[1], 10);
      endWeek = startWeek;
    }
  }

  const name: string = findName(line, wdIndex);
  const hasTimeInfo: boolean = weekday > 0 || startSection > 0 || startWeek > 0;
  if (name.length === 0 && !hasTimeInfo) {
    return null;
  }

  return {
    id: `c${idx}`,
    name: name,
    weekday: weekday,
    startSection: startSection,
    endSection: endSection,
    startWeek: startWeek,
    endWeek: endWeek,
    room: findRoom(line),
    teacher: findTeacher(line),
    rawText: rawLine.trim()
  };
}

export function parseScheduleText(raw: string): Course[] {
  const lines: string[] = raw.split(/\r?\n/);
  const courses: Course[] = [];
  let index: number = 0;

  for (let i = 0; i < lines.length; i++) {
    const c: Course | null = parseLine(lines[i], index);
    if (c !== null) {
      courses.push(c);
      index++;
    }
  }
  return courses;
}
