import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { image } from '@kit.ImageKit';
import { textRecognition } from '@kit.CoreVisionKit';
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  Course, WEEK_LABELS, MAX_SECTION, MAX_WEEK,
  cloneCourse, courseProblems, courseTimeText, isCourseComplete,
  courseKey, hasConflict, conflictReason
} from '../model/Course';
import { parseScheduleText } from '../service/CourseParser';

const PRIMARY: string = '#0B57D0';
const BG: string = '#F2F3F5';
const TEXT_MAIN: string = '#111111';
const TEXT_SUB: string = '#444444';
const DANGER: string = '#B3261E';
const BORDER: string = '#D0D5DD';
const GRID_ROW: number = 40;

@Entry
@Component
struct Index {
  @State currentTab: number = 0;
  @State isLandscape: boolean = false;
  @State imageUri: string = '';
  @State isDemoImage: boolean = false;
  @State pixelMap: image.PixelMap | null = null;
  @State recognizing: boolean = false;
  @State rawText: string = '';
  @State showRaw: boolean = false;
  @State errorMsg: string = '';
  @State infoMsg: string = '';
  @State ocrUnavailable: boolean = false;
  @State ocrRequestId: number = 0;
  @State courses: Course[] = [];
  @State savedCourses: Course[] = [];
  @State listRevision: number = 0;
  @State loadingSaved: boolean = false;
  @State viewMode: string = 'grid';

  @State showEditor: boolean = false;
  @State editIndex: number = -1;
  @State editName: string = '';
  @State editWeekday: number = 1;
  @State editStartSection: number = 1;
  @State editEndSection: number = 2;
  @State editStartWeek: number = 1;
  @State editEndWeek: number = 16;
  @State editRoom: string = '';
  @State editTeacher: string = '';

  @State showImportChoice: boolean = false;
  @State showConflict: boolean = false;
  @State conflictText: string = '';
  @State pendingCourses: Course[] = [];

  private tabsController: TabsController = new TabsController();
  private sectionNumbers: number[] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12];

  aboutToAppear(): void {
    this.loadSavedCourses();
  }

  // ---------------------------------------------------------------------------
  // 数据：本地存储
  // ---------------------------------------------------------------------------
  async loadSavedCourses(): Promise<void> {
    this.loadingSaved = true;
    try {
      const context = getContext(this) as common.UIAbilityContext;
      const pref = await preferences.getPreferences(context, 'timetable');
      const raw = await pref.get('courses', '[]') as string;
      this.savedCourses = JSON.parse(raw) as Course[];
    } catch (err) {
      const e = err as BusinessError;
      this.errorMsg = `读取本地课表失败：${e.message}`;
    } finally {
      this.loadingSaved = false;
    }
  }

  async persistCourses(list: Course[]): Promise<void> {
    const context = getContext(this) as common.UIAbilityContext;
    const pref = await preferences.getPreferences(context, 'timetable');
    await pref.put('courses', JSON.stringify(list));
    await pref.flush();
  }

  // ---------------------------------------------------------------------------
  // 图片选择与 OCR
  // ---------------------------------------------------------------------------
  async pickImage(): Promise<void> {
    if (this.recognizing) {
      return;
    }
    try {
      const picker = new photoAccessHelper.PhotoViewPicker();
      const result = await picker.select({
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
        maxSelectNumber: 1
      });
      if (result.photoUris.length === 0) {
        return;
      }
      const uri: string = result.photoUris[0];
      await this.loadPixelMap(uri);
      this.imageUri = uri;
      this.isDemoImage = false;
      this.rawText = '';
      this.courses = [];
      this.errorMsg = '';
      this.ocrUnavailable = false;
      this.infoMsg = '图片已选择。点击“开始识别”，识别结果会进入预览校正页。';
    } catch (err) {
      const e = err as BusinessError;
      this.errorMsg = `选择图片失败：${e.message}`;
    }
  }

  async loadPixelMap(uri: string): Promise<void> {
    let file: fs.File | null = null;
    let source: image.ImageSource | null = null;
    try {
      file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
      source = image.createImageSource(file.fd);
      const options: image.DecodingOptions = {
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      };
      const pm: image.PixelMap = await source.createPixelMap(options);
      if (this.pixelMap !== null) {
        await this.pixelMap.release();
      }
      this.pixelMap = pm;
    } finally {
      if (source !== null) {
        await source.release();
      }
      if (file !== null) {
        fs.closeSync(file);
      }
    }
  }

  async loadDemoImage(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext;
      const data: Uint8Array = context.resourceManager.getRawFileContentSync('timetable_demo.png');
      const source: image.ImageSource = image.createImageSource(data.buffer as ArrayBuffer);
      const pm: image.PixelMap = await source.createPixelMap({
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      });
      await source.release();
      if (this.pixelMap !== null) {
        await this.pixelMap.release();
      }
      this.pixelMap = pm;
      this.imageUri = '';
      this.isDemoImage = true;
      this.rawText = '';
      this.courses = [];
      this.errorMsg = '';
      this.ocrUnavailable = false;
      this.infoMsg = '已载入内置测试图。点击“开始识别”体验 OCR。';
    } catch (err) {
      const e = err as BusinessError;
      this.errorMsg = `载入内置测试图失败：${e.message}`;
    }
  }

  async recognize(): Promise<void> {
    if (this.pixelMap === null) {
      this.errorMsg = '请先从相册选择一张课程表图片。';
      return;
    }
    if (this.recognizing) {
      return;
    }
    this.recognizing = true;
    this.errorMsg = '';
    this.infoMsg = '';
    const reqId: number = ++this.ocrRequestId;
    try {
      const pm: image.PixelMap = this.pixelMap;
      const visionInfo: textRecognition.VisionInfo = { pixelMap: pm };
      const result = await textRecognition.recognizeText(visionInfo);
      if (reqId !== this.ocrRequestId) {
        return;
      }
      const value: string = result.value ? result.value : '';
      if (value.trim().length === 0) {
        this.errorMsg = '没有识别到文字。请换一张清晰、正对镜头的课程表，或返回后手动添加。';
        return;
      }
      this.rawText = value;
      const parsed: Course[] = parseScheduleText(value);
      this.courses = parsed;
      this.listRevision++;
      this.ocrUnavailable = false;
      this.switchTab(1);
      if (parsed.length === 0) {
        this.errorMsg = '识别到了文字，但没有解析出课程。请检查原文，或在预览页手动添加课程。';
      } else {
        this.infoMsg = `识别完成，解析出 ${parsed.length} 条课程。请逐条核对红色字段。`;
      }
    } catch (err) {
      if (reqId !== this.ocrRequestId) {
        return;
      }
      const e = err as BusinessError;
      const code: number = e.code ? e.code : 0;
      if (code === 1001400001 || code === 1001400002) {
        this.ocrUnavailable = true;
        this.errorMsg = `当前模拟器没有可用的端侧 OCR 服务（错误码 ${code}）。可以点击下方按钮，用内置示例文字继续体验校正和课表流程。`;
      } else {
        this.errorMsg = `OCR 识别失败（错误码 ${code}）：${e.message}`;
      }
    } finally {
      this.recognizing = false;
    }
  }

  cancelRecognize(): void {
    this.ocrRequestId++;
    this.recognizing = false;
    this.errorMsg = '已取消本次识别。';
    this.infoMsg = '';
  }

  loadDemoText(): void {
    const text: string =
      '高等数学 周一 第1-2节 1-16周 A302 张老师\n' +
      '大学英语 周三 第3-4节 1-16周 B201 李老师\n' +
      '程序设计 周二 第7-8节 3-18周 实验楼C401 陈老师\n' +
      '大学物理 周四 第5-6节 1-16周 C105 刘老师\n' +
      '体育 周五 第5-6节 1-8周 操场 王老师\n' +
      '线性代数 周二 第5-6节 2-17周 D204 赵老师';
    const parsed: Course[] = parseScheduleText(text);
    this.rawText = text;
    this.courses = parsed;
    this.listRevision++;
    this.ocrUnavailable = false;
    this.errorMsg = '';
    this.infoMsg = '已使用内置示例文字（未调用 OCR）。请核对字段后保存。';
    this.switchTab(1);
  }

  // ---------------------------------------------------------------------------
  // 预览与编辑
  // ---------------------------------------------------------------------------
  switchTab(index: number): void {
    this.currentTab = index;
    this.tabsController.changeIndex(index);
  }

  showToast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }

  parseNumber(value: string): number {
    const n: number = Number.parseInt(value, 10);
    return Number.isNaN(n) ? 0 : n;
  }

  addManualCourse(): void {
    const c: Course = {
      id: `manual_${Date.now()}`,
      name: '',
      weekday: 1,
      startSection: 1,
      endSection: 2,
      startWeek: 1,
      endWeek: 16,
      room: '',
      teacher: '',
      rawText: '手动添加'
    };
    this.courses = this.courses.concat([c]);
    this.listRevision++;
    this.editorFor(this.courses.length - 1);
    this.switchTab(1);
  }

  loadDemoData(): void {
    const demo: Course[] = [
      {
        id: 'demo_1', name: '高等数学', weekday: 1, startSection: 1, endSection: 2,
        startWeek: 1, endWeek: 16, room: 'A302', teacher: '张老师',
        rawText: '演示数据：高等数学 周一 第1-2节 1-16周 A302 张老师'
      },
      {
        id: 'demo_2', name: '大学英语', weekday: 3, startSection: 3, endSection: 4,
        startWeek: 1, endWeek: 16, room: 'B201', teacher: '李老师',
        rawText: '演示数据：大学英语 周三 第3-4节 1-16周 B201 李老师'
      },
      {
        id: 'demo_3', name: '体育', weekday: 5, startSection: 5, endSection: 6,
        startWeek: 1, endWeek: 8, room: '', teacher: '王老师',
        rawText: '演示数据：体育 周五 第5-6节 1-8周 操场 王老师'
      },
      {
        id: 'demo_4', name: '程序设计', weekday: 2, startSection: 7, endSection: 8,
        startWeek: 3, endWeek: 18, room: '实验楼C401', teacher: '陈老师',
        rawText: '演示数据：程序设计 周二 第7-8节 3-18周 实验楼C401 陈老师'
      }
    ];
    this.courses = demo;
    this.listRevision++;
    this.rawText = demo.map((c: Course) => c.rawText).join('\n');
    this.switchTab(1);
    this.showToast('已载入演示数据，可体验校正、冲突检测和保存流程');
  }

  editorFor(index: number): void {
    const c: Course = this.courses[index];
    this.editIndex = index;
    this.editName = c.name;
    this.editWeekday = c.weekday >= 1 && c.weekday <= 7 ? c.weekday : 1;
    this.editStartSection = c.startSection >= 1 ? c.startSection : 1;
    this.editEndSection = c.endSection >= 1 ? c.endSection : this.editStartSection;
    this.editStartWeek = c.startWeek >= 1 ? c.startWeek : 1;
    this.editEndWeek = c.endWeek >= 1 ? c.endWeek : 16;
    this.editRoom = c.room;
    this.editTeacher = c.teacher;
    this.showEditor = true;
  }

  saveEditor(): void {
    if (this.editIndex < 0 || this.editIndex >= this.courses.length) {
      this.showEditor = false;
      return;
    }
    if (this.editName.trim().length === 0) {
      this.showToast('课程名称不能为空');
      return;
    }
    if (this.editStartSection < 1 || this.editEndSection > MAX_SECTION
      || this.editStartSection > this.editEndSection) {
      this.showToast(`节次需在 1-${MAX_SECTION} 之间，且起始节次不能大于结束节次`);
      return;
    }
    if (this.editStartWeek < 1 || this.editEndWeek > MAX_WEEK
      || this.editStartWeek > this.editEndWeek) {
      this.showToast(`周次需在 1-${MAX_WEEK} 之间，且起始周不能大于结束周`);
      return;
    }
    const updated: Course[] = this.courses.slice();
    const old: Course = updated[this.editIndex];
    const newCourse: Course = {
      id: old.id,
      name: this.editName.trim(),
      weekday: this.editWeekday,
      startSection: this.editStartSection,
      endSection: this.editEndSection,
      startWeek: this.editStartWeek,
      endWeek: this.editEndWeek,
      room: this.editRoom.trim(),
      teacher: this.editTeacher.trim(),
      rawText: old.rawText
    };
    updated[this.editIndex] = newCourse;
    this.courses = updated;
    this.listRevision++;
    this.showEditor = false;
  }

  removeCourse(index: number): void {
    const updated: Course[] = this.courses.slice();
    updated.splice(index, 1);
    this.courses = updated;
    this.listRevision++;
  }

  // ---------------------------------------------------------------------------
  // 冲突检测与保存
  // ---------------------------------------------------------------------------
  requestSave(): void {
    if (this.courses.length === 0) {
      this.showToast('当前没有可保存的课程');
      return;
    }
    for (let i = 0; i < this.courses.length; i++) {
      if (!isCourseComplete(this.courses[i])) {
        this.showToast(`第 ${i + 1} 条课程还有关键字段未填写，请点击卡片补全`);
        this.switchTab(1);
        return;
      }
    }

    const newOnes: Course[] = [];
    for (let i = 0; i < this.courses.length; i++) {
      const c: Course = cloneCourse(this.courses[i]);
      c.id = `n_${Date.now()}_${i}`;
      newOnes.push(c);
    }
    this.pendingCourses = newOnes;

    const conflicts: string[] = this.collectConflicts(newOnes);
    if (conflicts.length > 0) {
      this.conflictText = conflicts.join('\n');
      this.showConflict = true;
      return;
    }
    this.continueAfterConflict();
  }

  collectConflicts(newOnes: Course[]): string[] {
    const messages: string[] = [];
    for (let i = 0; i < newOnes.length; i++) {
      for (let j = i + 1; j < newOnes.length; j++) {
        if (courseKey(newOnes[i]) !== courseKey(newOnes[j]) && hasConflict(newOnes[i], newOnes[j])) {
          messages.push(conflictReason(newOnes[i], newOnes[j]));
        }
      }
    }
    for (let i = 0; i < newOnes.length; i++) {
      for (let j = 0; j < this.savedCourses.length; j++) {
        if (courseKey(newOnes[i]) !== courseKey(this.savedCourses[j])
          && hasConflict(newOnes[i], this.savedCourses[j])) {
          messages.push(conflictReason(newOnes[i], this.savedCourses[j]));
        }
      }
    }
    return messages;
  }

  continueAfterConflict(): void {
    this.showConflict = false;
    if (this.savedCourses.length > 0) {
      this.showImportChoice = true;
      return;
    }
    this.applyImport('overwrite');
  }

  applyImport(mode: string): void {
    this.showImportChoice = false;
    let finalList: Course[] = [];
    let skipped: number = 0;

    if (mode === 'merge') {
      finalList = this.savedCourses.slice();
      const existingKeys: string[] = finalList.map((c: Course) => courseKey(c));
      for (let i = 0; i < this.pendingCourses.length; i++) {
        const c: Course = this.pendingCourses[i];
        if (existingKeys.indexOf(courseKey(c)) >= 0) {
          skipped++;
        } else {
          finalList.push(c);
          existingKeys.push(courseKey(c));
        }
      }
    } else {
      finalList = this.pendingCourses.slice();
    }

    this.persistCourses(finalList).then(() => {
      this.savedCourses = finalList;
      this.pendingCourses = [];
      this.courses = [];
      this.listRevision++;
      this.rawText = '';
      this.imageUri = '';
      this.isDemoImage = false;
      this.pixelMap = null;
      this.switchTab(2);
      if (skipped > 0) {
        this.showToast(`保存成功，已跳过 ${skipped} 条完全重复的课程`);
      } else {
        this.showToast('课表已保存到本机');
      }
    }).catch((err: BusinessError) => {
      this.errorMsg = `保存失败：${err.message}`;
      this.showToast('保存失败，请检查日志后重试');
    });
  }

  sortedCourses(): Course[] {
    return this.savedCourses.slice().sort((a: Course, b: Course) => {
      if (a.weekday !== b.weekday) {
        return a.weekday - b.weekday;
      }
      return a.startSection - b.startSection;
    });
  }

  // ---------------------------------------------------------------------------
  // 页面
  // ---------------------------------------------------------------------------
  build() {
    Stack({ alignContent: Alignment.Center }) {
      Tabs({ barPosition: BarPosition.End, controller: this.tabsController }) {
        TabContent() {
          this.RecognizePage()
        }.tabBar(this.TabBuilder('识别', 0))

        TabContent() {
          this.ReviewPage()
        }.tabBar(this.TabBuilder('校正', 1))

        TabContent() {
          this.TimetablePage()
        }.tabBar(this.TabBuilder('课表', 2))
      }
      .barMode(BarMode.Fixed)
      .barHeight(this.isLandscape ? 50 : 62)
      .onChange((index: number) => {
        this.currentTab = index;
      })
      .onAreaChange((oldValue: Area, newValue: Area) => {
        const w: number = Number(newValue.width);
        const h: number = Number(newValue.height);
        if (!Number.isNaN(w) && !Number.isNaN(h)) {
          this.isLandscape = w > h;
        }
      })
      .width('100%')
      .height('100%')

      if (this.showEditor) {
        this.EditorOverlay()
      }
      if (this.showImportChoice) {
        this.ImportOverlay()
      }
      if (this.showConflict) {
        this.ConflictOverlay()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(BG)
  }

  @Builder
  TabBuilder(label: string, index: number) {
    Column({ space: 3 }) {
      Text(label)
        .fontSize(13)
        .fontWeight(this.currentTab === index ? FontWeight.Bold : FontWeight.Normal)
        .fontColor(this.currentTab === index ? PRIMARY : TEXT_SUB)
      Row()
        .width(18)
        .height(3)
        .borderRadius(2)
        .backgroundColor(this.currentTab === index ? PRIMARY : '#00000000')
    }
    .width('100%')
    .height(this.isLandscape ? 46 : 56)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  RecognizePage() {
    Scroll() {
      Column({ space: this.isLandscape ? 10 : 14 }) {
        Column({ space: 6 }) {
          Text('课程表 OCR 智能录入')
            .fontSize(this.isLandscape ? 20 : 24)
            .fontWeight(FontWeight.Bold)
            .fontColor(TEXT_MAIN)
            .width('100%')

          Text('从相册选一张课程表图片，识别后的文字只在本机处理。')
            .fontSize(14)
            .fontColor(TEXT_SUB)
            .width('100%')
            .lineHeight(20)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        Column() {
          if (this.imageUri.length > 0) {
            Image(this.imageUri)
              .width('100%')
              .height(this.isLandscape ? 150 : 220)
              .objectFit(ImageFit.Contain)
              .borderRadius(10)
          } else if (this.isDemoImage) {
            Image($rawfile('timetable_demo.png'))
              .width('100%')
              .height(this.isLandscape ? 150 : 220)
              .objectFit(ImageFit.Contain)
              .borderRadius(10)
          } else {
            Column({ space: 8 }) {
              Text('＋')
                .fontSize(42)
                .fontColor('#555555')
              Text('还没有选择课程表图片')
                .fontSize(15)
                .fontColor(TEXT_MAIN)
              Text('支持相册中的 JPG / PNG 图片')
                .fontSize(13)
                .fontColor(TEXT_SUB)
            }
            .width('100%')
            .height(this.isLandscape ? 150 : 220)
            .justifyContent(FlexAlign.Center)
            .borderRadius(10)
            .border({ width: 1, color: '#999999', style: BorderStyle.Dashed })
            .backgroundColor(Color.White)
          }
        }
        .width('100%')
        .padding(10)
        .backgroundColor(Color.White)
        .borderRadius(12)
        .border({ width: 1, color: BORDER })

        Row({ space: 10 }) {
          Button('从相册选择')
            .layoutWeight(1)
            .height(44)
            .fontSize(15)
            .backgroundColor('#E4E7EC')
            .fontColor(TEXT_MAIN)
            .onClick(() => {
              this.pickImage();
            })
          Button(this.recognizing ? '正在识别…' : '开始识别')
            .layoutWeight(1)
            .height(44)
            .fontSize(15)
            .backgroundColor(!this.recognizing && this.pixelMap !== null ? PRIMARY : '#8C8C8C')
            .fontColor(Color.White)
            .enabled(!this.recognizing && this.pixelMap !== null)
            .onClick(() => {
              this.recognize();
            })
        }
        .width('100%')

        if (!this.recognizing && this.pixelMap === null) {
          Text('没有现成图片？点这里使用内置测试图')
            .width('100%')
            .fontSize(13)
            .fontColor(PRIMARY)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.loadDemoImage();
            })
        }

        if (this.recognizing) {
          Row({ space: 10 }) {
            LoadingProgress().width(26).height(26).color(PRIMARY)
            Column({ space: 2 }) {
              Text('正在识别文字…').fontSize(15).fontColor(TEXT_MAIN)
              Text('端侧 OCR 需要几秒钟，请耐心等待').fontSize(13).fontColor(TEXT_SUB)
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Button('取消')
              .height(34)
              .fontSize(13)
              .backgroundColor('#E4E7EC')
              .fontColor(TEXT_MAIN)
              .onClick(() => {
                this.cancelRecognize();
              })
          }
          .width('100%')
          .padding(14)
          .backgroundColor(Color.White)
          .borderRadius(10)
          .border({ width: 1, color: BORDER })
        }

        if (this.errorMsg.length > 0) {
          Column({ space: 8 }) {
            Text('遇到问题').fontSize(14).fontWeight(FontWeight.Bold).fontColor(DANGER)
            Text(this.errorMsg).fontSize(13).fontColor(DANGER).lineHeight(19)
            if (this.ocrUnavailable) {
              Button('使用内置示例文字继续（演示）')
                .height(40)
                .fontSize(14)
                .backgroundColor(PRIMARY)
                .fontColor(Color.White)
                .onClick(() => {
                  this.loadDemoText();
                })
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(14)
          .backgroundColor('#FFF0EE')
          .borderRadius(10)
          .border({ width: 1, color: '#E6A29B' })
        }

        if (this.infoMsg.length > 0) {
          Text(this.infoMsg)
            .width('100%')
            .fontSize(13)
            .fontColor('#0B5A2B')
            .lineHeight(19)
            .padding(14)
            .backgroundColor('#EAF6EE')
            .borderRadius(10)
            .border({ width: 1, color: '#A7D5B5' })
        }

        if (this.rawText.length > 0) {
          Column({ space: 8 }) {
            Row() {
              Text('OCR 识别原文').fontSize(15).fontWeight(FontWeight.Bold).fontColor(TEXT_MAIN)
              Blank()
              Text(this.showRaw ? '收起' : '展开')
                .fontSize(13)
                .fontColor(PRIMARY)
                .onClick(() => {
                  this.showRaw = !this.showRaw;
                })
            }.width('100%')

            if (this.showRaw) {
              Text(this.rawText)
                .width('100%')
                .fontSize(13)
                .fontColor(TEXT_MAIN)
                .lineHeight(20)
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(14)
          .backgroundColor(Color.White)
          .borderRadius(10)
          .border({ width: 1, color: BORDER })
        }

        Row() {
          Text('设备不支持 OCR？先载入演示数据体验流程。')
            .fontSize(13)
            .fontColor(TEXT_SUB)
            .layoutWeight(1)
          Button('载入演示')
            .height(34)
            .fontSize(13)
            .backgroundColor('#E4E7EC')
            .fontColor(TEXT_MAIN)
            .onClick(() => {
              this.loadDemoData();
            })
        }
        .width('100%')
        .padding(14)
        .backgroundColor(Color.White)
        .borderRadius(10)
        .border({ width: 1, color: BORDER })

        Text('隐私说明：图片和课程数据只保存在应用沙箱，不会上传。')
          .width('100%')
          .fontSize(12)
          .fontColor(TEXT_SUB)
          .lineHeight(18)
          .padding({ bottom: 12 })
      }
      .width('100%')
      .padding(this.isLandscape ? 12 : 16)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
  }

  @Builder
  ReviewPage() {
    Column({ space: 10 }) {
      Row() {
        Column({ space: 2 }) {
          Text('预览与校正').fontSize(22).fontWeight(FontWeight.Bold).fontColor(TEXT_MAIN)
          Text(`共 ${this.courses.length} 条课程，红色表示需要补全或确认`)
            .fontSize(13)
            .fontColor(TEXT_SUB)
        }.alignItems(HorizontalAlign.Start)
        Blank()
        Button('手动添加')
          .height(36)
          .fontSize(13)
          .backgroundColor('#E4E7EC')
          .fontColor(TEXT_MAIN)
          .onClick(() => {
            this.addManualCourse();
          })
      }
      .width('100%')

      if (this.courses.length === 0) {
        Column({ space: 12 }) {
          Text('还没有可校正的课程')
            .fontSize(17)
            .fontColor(TEXT_MAIN)
          Text('请先回到“识别”页选择图片并识别，或手动添加一条课程。')
            .fontSize(13)
            .fontColor(TEXT_SUB)
            .textAlign(TextAlign.Center)
            .lineHeight(20)
          Button('返回识别页')
            .height(40)
            .fontSize(14)
            .backgroundColor(PRIMARY)
            .fontColor(Color.White)
            .onClick(() => {
              this.switchTab(0);
            })
          Button('载入演示数据')
            .height(36)
            .fontSize(13)
            .backgroundColor('#E4E7EC')
            .fontColor(TEXT_MAIN)
            .onClick(() => {
              this.loadDemoData();
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .padding(24)
      } else {
        List({ space: 10 }) {
          ForEach(this.courses, (item: Course, index: number) => {
            ListItem() {
              this.CourseCard(item, index)
            }
          }, (item: Course) => `${item.id}_${this.listRevision}`)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)

        Row({ space: 10 }) {
          Button('重新识别')
            .layoutWeight(1)
            .height(44)
            .fontSize(14)
            .backgroundColor('#E4E7EC')
            .fontColor(TEXT_MAIN)
            .onClick(() => {
              this.switchTab(0);
            })
          Button('确认并保存')
            .layoutWeight(2)
            .height(44)
            .fontSize(15)
            .backgroundColor(PRIMARY)
            .fontColor(Color.White)
            .onClick(() => {
              this.requestSave();
            })
        }
        .width('100%')
        .padding({ bottom: 8 })
      }
    }
    .width('100%')
    .height('100%')
    .padding(this.isLandscape ? 12 : 16)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  CourseCard(item: Course, index: number) {
    Column({ space: 7 }) {
      Row() {
        Text(item.name.trim().length > 0 ? item.name : '未命名课程')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(TEXT_MAIN)
          .layoutWeight(1)
        Text('编辑')
          .fontSize(13)
          .fontColor(PRIMARY)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .backgroundColor('#E4E7EC')
          .borderRadius(6)
          .onClick(() => {
            this.editorFor(index);
          })
      }
      .width('100%')

      Text(courseTimeText(item))
        .fontSize(14)
        .fontColor(TEXT_MAIN)

      Row({ space: 8 }) {
        Text(item.room.trim().length > 0 ? `教室 ${item.room}` : '教室未识别')
          .fontSize(13)
          .fontColor(item.room.trim().length > 0 ? TEXT_MAIN : DANGER)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor(item.room.trim().length > 0 ? '#F0F1F3' : '#FFE9E6')
          .borderRadius(5)
        Text(item.teacher.trim().length > 0 ? item.teacher : '教师未识别')
          .fontSize(13)
          .fontColor(item.teacher.trim().length > 0 ? TEXT_MAIN : DANGER)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor(item.teacher.trim().length > 0 ? '#F0F1F3' : '#FFE9E6')
          .borderRadius(5)
      }

      if (!isCourseComplete(item) || courseProblems(item).length > 0) {
        Text(courseProblems(item).join(' · '))
          .fontSize(12)
          .fontColor(DANGER)
          .lineHeight(18)
      }

      Row() {
        Text(`原文：${item.rawText}`)
          .fontSize(12)
          .fontColor(TEXT_SUB)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text('删除')
          .fontSize(12)
          .fontColor(DANGER)
          .onClick(() => {
            this.removeCourse(index);
          })
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor(isCourseComplete(item) && courseProblems(item).length === 0 ? Color.White : '#FFF5F3')
    .borderRadius(10)
    .border({ width: 1, color: isCourseComplete(item) && courseProblems(item).length === 0 ? BORDER : '#D99A92' })
  }

  @Builder
  TimetablePage() {
    Column({ space: 10 }) {
      Row() {
        Column({ space: 2 }) {
          Text('我的课表').fontSize(22).fontWeight(FontWeight.Bold).fontColor(TEXT_MAIN)
          Text(`已保存 ${this.savedCourses.length} 条课程`)
            .fontSize(13)
            .fontColor(TEXT_SUB)
        }.alignItems(HorizontalAlign.Start)
        Blank()
        Row({ space: 4 }) {
          Button('周视图')
            .height(34)
            .fontSize(13)
            .padding({ left: 10, right: 10 })
            .backgroundColor(this.viewMode === 'grid' ? PRIMARY : '#E4E7EC')
            .fontColor(this.viewMode === 'grid' ? Color.White : TEXT_MAIN)
            .onClick(() => {
              this.viewMode = 'grid';
            })
          Button('列表')
            .height(34)
            .fontSize(13)
            .padding({ left: 10, right: 10 })
            .backgroundColor(this.viewMode === 'list' ? PRIMARY : '#E4E7EC')
            .fontColor(this.viewMode === 'list' ? Color.White : TEXT_MAIN)
            .onClick(() => {
              this.viewMode = 'list';
            })
        }
      }
      .width('100%')

      if (this.loadingSaved) {
        Column({ space: 8 }) {
          LoadingProgress().width(28).height(28).color(PRIMARY)
          Text('正在读取本地课表…').fontSize(13).fontColor(TEXT_SUB)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.savedCourses.length === 0) {
        Column({ space: 12 }) {
          Text('课表还是空的')
            .fontSize(17)
            .fontColor(TEXT_MAIN)
          Text('先到“识别”页选择课程表图片，完成识别和校正后保存。')
            .fontSize(13)
            .fontColor(TEXT_SUB)
            .textAlign(TextAlign.Center)
            .lineHeight(20)
          Button('去识别')
            .height(40)
            .fontSize(14)
            .backgroundColor(PRIMARY)
            .fontColor(Color.White)
            .onClick(() => {
              this.switchTab(0);
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.viewMode === 'grid') {
        this.WeekGrid()
      } else {
        List({ space: 10 }) {
          ForEach(this.sortedCourses(), (item: Course) => {
            ListItem() {
              this.SavedCard(item)
            }
          }, (item: Course) => `${item.id}_${this.listRevision}`)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .padding(this.isLandscape ? 12 : 16)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  WeekGrid() {
    Scroll() {
      Column({ space: 6 }) {
      Text('左右滑动查看完整课表')
        .fontSize(12)
        .fontColor(TEXT_SUB)
        .width('100%')
      Scroll() {
        Column() {
          Row() {
            Text('节次')
              .width(38)
              .fontSize(12)
              .fontColor(TEXT_MAIN)
              .textAlign(TextAlign.Center)
            ForEach(WEEK_LABELS, (label: string) => {
              Text(label)
                .width(84)
                .fontSize(12)
                .fontColor(TEXT_MAIN)
                .textAlign(TextAlign.Center)
            }, (label: string) => label)
          }
          .width(626)
          .height(32)

          Stack({ alignContent: Alignment.TopStart }) {
            ForEach(this.sectionNumbers, (row: number) => {
              ForEach(WEEK_LABELS, (label: string, col: number) => {
                Row()
                  .width(84)
                  .height(GRID_ROW)
                  .backgroundColor(Color.White)
                  .border({ width: 0.5, color: '#D9D9D9' })
                  .position({ x: 38 + col * 84, y: (row - 1) * GRID_ROW })
              }, (label: string) => label)
            }, (row: number) => `row_${row}`)

            ForEach(this.sectionNumbers, (n: number) => {
              Row() {
                Text(n.toString())
                  .fontSize(12)
                  .fontColor(TEXT_MAIN)
              }
              .width(38)
              .height(GRID_ROW)
              .justifyContent(FlexAlign.Center)
              .backgroundColor('#F2F2F2')
              .border({ width: 0.5, color: '#D9D9D9' })
              .position({ x: 0, y: (n - 1) * GRID_ROW })
            }, (n: number) => `section_${n}`)

            ForEach(this.savedCourses, (c: Course) => {
              Column({ space: 2 }) {
                Text(c.name)
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#0B2E66')
                  .maxLines(3)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .textAlign(TextAlign.Center)
                if (c.room.length > 0) {
                  Text(c.room)
                    .fontSize(11)
                    .fontColor('#1F3A5F')
                    .maxLines(1)
                }
              }
              .width(82)
              .height((c.endSection - c.startSection + 1) * GRID_ROW - 2)
              .padding(3)
              .justifyContent(FlexAlign.Center)
              .backgroundColor('#DCE7FF')
              .borderRadius(4)
              .position({
                x: 39 + (c.weekday - 1) * 84,
                y: (c.startSection - 1) * GRID_ROW + 1
              })
            }, (c: Course) => c.id)
          }
          .width(626)
          .height(GRID_ROW * 12)
          .clip(true)
          .backgroundColor(Color.White)
          .border({ width: 1, color: BORDER })
        }
        .width(626)
      }
      .width('100%')
      .height(32 + GRID_ROW * 12)
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)

      Text('每一列对应星期，每一行对应节次；跨 2 节的课会纵向占 2 行。')
        .fontSize(12)
        .fontColor(TEXT_SUB)
        .lineHeight(18)
      }
      .width('100%')
    }
    .width('100%')
    .layoutWeight(1)
    .scrollable(ScrollDirection.Vertical)
    .scrollBar(BarState.Off)
  }

  @Builder
  SavedCard(item: Course) {
    Column({ space: 5 }) {
      Row() {
        Text(item.name).fontSize(17).fontWeight(FontWeight.Bold).fontColor(TEXT_MAIN)
        Blank()
        Text(courseTimeText(item)).fontSize(13).fontColor(PRIMARY)
      }.width('100%')
      Row({ space: 8 }) {
        Text(item.room.length > 0 ? item.room : '教室未填')
          .fontSize(13)
          .fontColor(TEXT_SUB)
        Text(item.teacher.length > 0 ? item.teacher : '教师未填')
          .fontSize(13)
          .fontColor(TEXT_SUB)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor(Color.White)
    .borderRadius(10)
    .border({ width: 1, color: BORDER })
  }

  // ---------------------------------------------------------------------------
  // 编辑弹层
  // ---------------------------------------------------------------------------
  @Builder
  EditorOverlay() {
    Column() {
      Column({ space: 10 }) {
        Row() {
          Text('编辑课程').fontSize(21).fontWeight(FontWeight.Bold).fontColor(TEXT_MAIN)
          Blank()
          Text('关闭')
            .fontSize(14)
            .fontColor(TEXT_SUB)
            .onClick(() => {
              this.showEditor = false;
            })
        }.width('100%')

        Scroll() {
          Column({ space: 10 }) {
            Text('课程名称').fontSize(13).fontColor(TEXT_SUB).width('100%')
            TextInput({ text: this.editName, placeholder: '例如：高等数学' })
              .width('100%')
              .height(42)
              .fontSize(15)
              .onChange((value: string) => {
                this.editName = value;
              })

            Text('星期').fontSize(13).fontColor(TEXT_SUB).width('100%')
            Row({ space: 4 }) {
              ForEach(WEEK_LABELS, (label: string, index: number) => {
                Button(label)
                  .layoutWeight(1)
                  .height(34)
                  .fontSize(12)
                  .padding(0)
                  .backgroundColor(this.editWeekday === index + 1 ? PRIMARY : '#E4E7EC')
                  .fontColor(this.editWeekday === index + 1 ? Color.White : TEXT_MAIN)
                  .onClick(() => {
                    this.editWeekday = index + 1;
                  })
              }, (label: string) => label)
            }.width('100%')

            Row({ space: 8 }) {
              Column({ space: 4 }) {
                Text('开始节次').fontSize(13).fontColor(TEXT_SUB)
                TextInput({ text: this.editStartSection.toString() })
                  .type(InputType.Number)
                  .height(42)
                  .onChange((value: string) => {
                    this.editStartSection = this.parseNumber(value);
                  })
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              Column({ space: 4 }) {
                Text('结束节次').fontSize(13).fontColor(TEXT_SUB)
                TextInput({ text: this.editEndSection.toString() })
                  .type(InputType.Number)
                  .height(42)
                  .onChange((value: string) => {
                    this.editEndSection = this.parseNumber(value);
                  })
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            }.width('100%')

            Row({ space: 8 }) {
              Column({ space: 4 }) {
                Text('开始周').fontSize(13).fontColor(TEXT_SUB)
                TextInput({ text: this.editStartWeek.toString() })
                  .type(InputType.Number)
                  .height(42)
                  .onChange((value: string) => {
                    this.editStartWeek = this.parseNumber(value);
                  })
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              Column({ space: 4 }) {
                Text('结束周').fontSize(13).fontColor(TEXT_SUB)
                TextInput({ text: this.editEndWeek.toString() })
                  .type(InputType.Number)
                  .height(42)
                  .onChange((value: string) => {
                    this.editEndWeek = this.parseNumber(value);
                  })
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            }.width('100%')

            Text('教室').fontSize(13).fontColor(TEXT_SUB).width('100%')
            TextInput({ text: this.editRoom, placeholder: '例如：A302' })
              .width('100%')
              .height(42)
              .onChange((value: string) => {
                this.editRoom = value;
              })

            Text('教师').fontSize(13).fontColor(TEXT_SUB).width('100%')
            TextInput({ text: this.editTeacher, placeholder: '例如：张老师' })
              .width('100%')
              .height(42)
              .onChange((value: string) => {
                this.editTeacher = value;
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)

        Row({ space: 10 }) {
          Button('取消')
            .layoutWeight(1)
            .height(44)
            .fontSize(14)
            .backgroundColor('#E4E7EC')
            .fontColor(TEXT_MAIN)
            .onClick(() => {
              this.showEditor = false;
            })
          Button('保存修改')
            .layoutWeight(2)
            .height(44)
            .fontSize(15)
            .backgroundColor(PRIMARY)
            .fontColor(Color.White)
            .onClick(() => {
              this.saveEditor();
            })
        }.width('100%')
      }
      .width('92%')
      .height('86%')
      .padding(18)
      .backgroundColor(Color.White)
      .borderRadius(14)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#66000000')
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  ImportOverlay() {
    Column() {
      Column({ space: 10 }) {
        Text('已有课表，如何导入？')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(TEXT_MAIN)
        Text('本次识别结果已经通过校验和冲突检测。')
          .fontSize(13)
          .fontColor(TEXT_SUB)
          .lineHeight(19)
        Button('合并导入')
          .width('100%')
          .height(44)
          .fontSize(15)
          .backgroundColor(PRIMARY)
          .fontColor(Color.White)
          .onClick(() => {
            this.applyImport('merge');
          })
        Text('保留旧课程，只追加不重复的新课程。')
          .fontSize(12)
          .fontColor(TEXT_SUB)
          .width('100%')
        Button('覆盖导入')
          .width('100%')
          .height(44)
          .fontSize(15)
          .backgroundColor('#E4E7EC')
          .fontColor(TEXT_MAIN)
          .onClick(() => {
            this.applyImport('overwrite');
          })
        Text('清空旧课表，只保留本次识别的课程。')
          .fontSize(12)
          .fontColor(TEXT_SUB)
          .width('100%')
        Button('取消')
          .width('100%')
          .height(40)
          .fontSize(14)
          .backgroundColor('#F0F1F3')
          .fontColor(TEXT_MAIN)
          .onClick(() => {
            this.showImportChoice = false;
            this.pendingCourses = [];
          })
      }
      .width('88%')
      .padding(20)
      .backgroundColor(Color.White)
      .borderRadius(14)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#66000000')
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  ConflictOverlay() {
    Column() {
      Column({ space: 10 }) {
        Text('检测到时间冲突').fontSize(20).fontWeight(FontWeight.Bold).fontColor(DANGER)
        Text('下面这些课程的上课时间有重叠，请确认是否仍然保存：')
          .fontSize(13)
          .fontColor(TEXT_SUB)
          .lineHeight(19)
        Scroll() {
          Text(this.conflictText)
            .fontSize(13)
            .fontColor(TEXT_MAIN)
            .lineHeight(20)
            .width('100%')
        }
        .width('100%')
        .constraintSize({ maxHeight: 190 })

        Row({ space: 10 }) {
          Button('返回修改')
            .layoutWeight(1)
            .height(42)
            .fontSize(14)
            .backgroundColor('#E4E7EC')
            .fontColor(TEXT_MAIN)
            .onClick(() => {
              this.showConflict = false;
              this.pendingCourses = [];
            })
          Button('仍然保存')
            .layoutWeight(1)
            .height(42)
            .fontSize(14)
            .backgroundColor(DANGER)
            .fontColor(Color.White)
            .onClick(() => {
              this.continueAfterConflict();
            })
        }.width('100%')
      }
      .width('90%')
      .padding(20)
      .backgroundColor(Color.White)
      .borderRadius(14)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#66000000')
    .justifyContent(FlexAlign.Center)
  }
}
