# 课程表端侧 OCR 智能录入（TimetableOCR）

基于 HarmonyOS / ArkTS / ArkUI 的离线课程表识别与整理应用：从相册选择课表图片，调用端侧 OCR 识别文字，解析为结构化课程，支持人工校正、冲突检测、合并/覆盖导入与本地持久化。

> **验证状态**：已完成 HarmonyOS 真机端侧 OCR 实测。当前无 OCR 服务的模拟器会返回错误码并进入演示降级路径；真机走 `textRecognition` 识别流程。

## 功能

1. **图片选择与端侧识别**
   - 使用 `@kit.MediaLibraryKit` 从相册选择课程表图片，经 `@kit.ImageKit` 解码为 `PixelMap`；
   - 调用 `@kit.CoreVisionKit` 的 `textRecognition` 在端侧完成文字识别，不上传图片；
   - `ocrRequestId` 标记每次识别请求，连续选图时丢弃过期结果，避免异步覆盖。

2. **结构化解析与人工校正**
   - `CourseParser` 将 OCR 文本解析为课程名称、星期、起止节次、起止周、教室与教师；
   - 对缺失或异常字段进行标红提示，支持逐字段编辑补全后再保存；
   - 内置示例文字入口，仅用于无 OCR 服务环境下的流程演示。

3. **冲突检测与导入**
   - 对同一时间槽的已有课程进行冲突检测，给出冲突原因；
   - 支持“保留旧课表并追加不重复课程”与“覆盖旧课表”两种导入策略。

4. **课表展示与持久化**
   - 提供周视图（7 天 × 12 节）与列表视图；
   - 课程数据通过 Preferences 保存在应用沙箱，退出 App 后仍可恢复；
   - 图片与解析文本仅在本机处理，不上传服务器。

## 运行

1. 用 DevEco Studio 打开项目根目录，等待 Sync 完成；
2. 配置签名（File → Project Structure → Signing Configs），连接 HarmonyOS 真机；
3. 在真机运行 `entry`；
4. 在识别页选择课程表图片，点击开始识别 → 校正 → 保存。

> 若在缺少 OCR 服务的模拟器上运行，会显示错误码 `1001400001`，可点击“使用内置示例文字继续”体验校正、冲突检测与课表展示；该降级入口不代表真机识别流程。

## 目录结构

```text
entry/src/main/ets/
├── entryability/EntryAbility.ets     入口 Ability
├── model/Course.ets                  课程数据模型、校验、冲突检测
├── service/CourseParser.ets          课表 OCR 文本解析
└── pages/Index.ets                   识别页 / 校正页 / 课表页

entry/src/main/resources/base/        应用资源与页面注册
```

## 实现要点

- **异步竞态**：为每次识别分配递增的 `ocrRequestId`，回调只有与当前编号一致时才更新状态，避免前一次识别结果覆盖后一次选图。
- **离线处理**：OCR 在设备侧运行，图片不会离开本机。
- **解析与纠错**：`CourseParser` 按多组正则规则拆解课程行；无法完整解析的字段留空，由校正页引导用户补全。
- **数据一致性**：保存前检查必填字段与时间冲突；导入时按课程唯一键去重。
