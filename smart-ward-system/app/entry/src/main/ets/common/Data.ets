// 数据结构 + 正常范围判断

// 一个病人的数据（和 health_data 表的一行对应）
export interface Patient {
  bed: number;      // 床号
  name: string;     // 姓名
  gender: string;   // 性别
  age: number;      // 年龄
  sbp: number;      // 高压（收缩压）
  dbp: number;      // 低压（舒张压）
  glu: number;      // 血糖
  spo2: number;     // 血氧
  time: string;     // 测量时间
}

// 跳转详情页时带的参数
export interface RecordParams {
  bed: number;
}

// 血压异常：高压 90~139，低压 60~89
export function bpError(sbp: number, dbp: number): boolean {
  if (sbp < 90 || sbp > 139) {
    return true;
  }
  if (dbp < 60 || dbp > 89) {
    return true;
  }
  return false;
}

// 血糖异常：4.4~7.1
export function gluError(glu: number): boolean {
  if (glu < 4.4 || glu > 7.1) {
    return true;
  }
  return false;
}

// 血氧异常：95~100
export function spo2Error(spo2: number): boolean {
  if (spo2 < 95 || spo2 > 100) {
    return true;
  }
  return false;
}

// 任意一项超标就算异常
export function isAbnormal(p: Patient): boolean {
  if (bpError(p.sbp, p.dbp)) {
    return true;
  }
  if (gluError(p.glu)) {
    return true;
  }
  if (spo2Error(p.spo2)) {
    return true;
  }
  return false;
}

// 异常原因，比如 "血压偏高 血糖偏高 "
export function reasonText(p: Patient): string {
  let text: string = '';
  if (p.sbp > 139 || p.dbp > 89) {
    text = text + '血压偏高 ';
  }
  if (p.sbp < 90 || p.dbp < 60) {
    text = text + '血压偏低 ';
  }
  if (p.glu > 7.1) {
    text = text + '血糖偏高 ';
  }
  if (p.glu < 4.4) {
    text = text + '血糖偏低 ';
  }
  if (p.spo2 < 95) {
    text = text + '血氧偏低 ';
  }
  if (p.spo2 > 100) {
    text = text + '血氧偏高 ';
  }
  return text;
}
