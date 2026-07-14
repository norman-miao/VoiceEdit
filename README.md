# 声修 VoiceEdit for macOS

> 当前版本：**1.0** · 首个可运行的 macOS 原生语音修图版本

原生 macOS 语音修图应用。当前仓库实现首版可运行闭环：

- 三栏工作台：版本栏、图片画布、编辑计划
- 底部语音控制条、真实 Apple Speech 转写与 Mock 演示入口
- 图片导入、前后对比、缩放与画布拖动
- 中文修图意图拆解与可调整编辑计划
- Core Image 曝光、对比度、饱和度、色温、锐化与比例裁切
- Vision 人物分割、人物保护与画布蒙版预览
- 非破坏式版本历史
- `.voiceedit` 文档包读写
- JPEG / PNG、尺寸、质量与元数据导出选项

## 本机运行

项目同时支持 Apple Silicon 与 Intel Mac；首次打开、导入图片或使用语音时，macOS 会按需请求相应权限。仓库不提交本地构建产物，请使用 Xcode 构建运行。

命令行构建与核心检查：

```bash
swift build
swift run VoiceEditChecks
swift test
swift run VoiceEdit
```

正式桌面 App 请用 Xcode 打开 `VoiceEdit.xcodeproj`。App Target 已配置麦克风、语音识别、沙盒与用户选择文件权限；首次使用语音时由 macOS 弹窗授权。

生成新的通用架构 Release App：

```bash
xcodebuild -project VoiceEdit.xcodeproj \
  -scheme VoiceEdit \
  -configuration Release \
  -derivedDataPath /tmp/VoiceEditRelease \
  ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO clean build
```

仓库同时保留 `VoiceEditChecks` 可执行检查程序，便于在没有 UI 的环境中验证意图规划、版本图、项目包读写和 Core Image 输出。

## 当前开发阶段

详见 `Docs/VoiceEdit_macOS_Development_Spec.html`。已确认的视觉原型位于 `Design/approved-prototype.png`。

当前生成式替换由确定性的 Mock Provider 演示，用来验证完整交互与版本链路；接入线上生成式模型时只需替换 `GenerativeEditProvider`，不会影响本地 Core Image 编辑、文档或导出结构。

## 1.0 已完成

- 原生 SwiftUI 三栏工作台与 macOS 文稿式项目入口
- JPG、PNG、HEIC 与 TIFF 单图导入
- Apple Speech 普通话语音转写、文本修改与模拟语音入口
- 中文修图意图拆解，可启用、禁用并调整单项操作强度
- Core Image 曝光、对比度、饱和度、色温、锐化和比例裁切
- Vision 人物分割、人物保护与半透明蒙版预览
- 前后对比滑块、缩放、平移与适配画布
- 非破坏式版本历史、撤销、重做和 `.voiceedit` 项目恢复
- 本地操作与生成式操作统一执行管线，以及可替换的 Mock Provider
- JPEG/PNG 格式、最长边、质量和元数据策略导出
- App Sandbox、麦克风、语音识别和文件访问权限配置
- SwiftPM 与 Xcode 自动测试；当前核心测试 10 项全部通过

## 仍待开发

- 接入真实生成式图像服务，实现去物体、背景补全和天空生成
- 远程任务的上传进度、取消、重试、超时、限流和断网恢复
- 严格 JSON Schema 意图计划解码与未知操作拦截
- 前景、背景、天空和主体的完整自动分区及手工蒙版修整
- 连续语音上下文，例如“再轻一点”“只改背景”“恢复人物”
- 平台导出预设、透明背景、目标文件大小和 GPS 元数据单独控制
- 版本资产内容寻址与确定性参数存储，减少项目体积
- 主流程 UI 自动化、性能/内存测试、辅助功能和正式发布签名
- P1 批量处理、任务队列以及逐张复核

## 参与开发

欢迎提交 Issue、功能建议和 Pull Request。开始开发前请先阅读 `Docs/VoiceEdit_macOS_Development_Spec.html`，尽量保持以下原则：原图只读、每次编辑可撤销、本地处理优先、生成式服务可替换，并且不要把 API Key 或其他生产密钥提交到仓库。
