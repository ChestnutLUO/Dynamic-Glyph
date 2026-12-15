<p align="center">
  <img src="Apps/DynamicGlyph/Media.xcassets/AppIconPreview-Default.imageset/AppIconPreview-Default.png" alt="Dynamic Glyph" width="120">
</p>

<h1 align="center">Dynamic Glyph</h1>

<p align="center">
  <a href="https://apps.apple.com/app/id6814911908"><img src="https://toolbox.marketingtools.apple.com/api/badges/download-on-the-app-store/black/zh-cn?size=250x83" alt="在 App Store 下载" height="44" align="middle"></a>
  <a href="https://t.me/Dynamic_Glyph/6"><img src="https://gist.githubusercontent.com/lexrus/eadc04582835d9f16ea4d4448d0e8b2c/raw/9abc042b355058beccb1105221d3fd5df336a76c/available-on-testflight.svg" alt="可在 TestFlight 获取" height="57" align="middle"></a>
</p>

<p align="center"><a href="README.md">English</a> · <a href="README.ja.md">日本語</a> · <b>简体中文</b> · <a href="README.zh-Hant.md">繁體中文</a></p>

> [!CAUTION]
> Dynamic Glyph 是非官方软件。
> Ingress 的玩家准则把“使用经修改的或非官方的软件”列为作弊，违规可能让你失去账号，有时不会事先通知。
> 风险由你自己承担。
> 请先阅读[安装前请先阅读](#安装前请先阅读)。

面向手机游戏 Ingress 的 iOS 辅助应用。
它在你的设备上本地读取你的屏幕，记录 Hack 结果、掉落物品、能量塔等级、指令和冷却倒计时；在你添加自己的 Glyph 列表后，还能跟踪 Glyph Hack 并在悬浮窗和灵动岛中显示序列。
代码遵循 [PolyForm Noncommercial License 1.0.0](#你可以用这份代码做什么)。

<p align="center">
  <a href="https://t.me/Dynamic_Glyph"><img src="https://img.shields.io/badge/Telegram-Dynamic__Glyph-26A5E4?style=for-the-badge&logo=telegram&logoColor=white" alt="Telegram 频道" height="28"></a>
  <a href="https://t.me/Dynamic_Glyph?direct"><img src="https://img.shields.io/badge/Support-Direct_message-26A5E4?style=for-the-badge&logo=telegram&logoColor=white" alt="在 Telegram 上私信我们" height="28"></a>
  <a href="mailto:dynamic-glyph@szres.org"><img src="https://img.shields.io/badge/Support-Email-555555?style=for-the-badge" alt="通过邮件反馈" height="28"></a>
</p>

## 功能介绍

需要 **iOS 18 或更高版本**。

- **掉落物品与结果：** 每次 Hack 后读取物品、奖励、每个 Glyph 的结果、指令提示和能量塔等级。不需要 Glyph 列表。
- **Glyph 辅助（可选）：** 导入你自己的 Glyph 列表后，在悬浮窗、灵动岛和锁定屏幕上显示序列，并检查你画的 Glyph。列表不随应用提供，来源见 [PROVENANCE.md](Packages/GlyphRecognition/Tests/GlyphRecognitionTests/Fixtures/PROVENANCE.md)。
- **倒计时与提醒：** 为能量塔冷却、过热故障和无人机移动倒计时，并在结束时提醒你。
- **统计与导出：** 带图表的本地历史记录、主屏幕小组件、控制中心开关、快捷指令操作和 CSV 导出。
- **语言：** 界面支持英文、日文、简体中文和繁体中文；可读取这些语言和韩文的游戏画面。

## 隐私与设备本地处理

- **全程设备本地处理：** 屏幕捕获、图像识别、OCR 与统计均在你的 iPhone 本地运行。应用不含任何追踪、分析或第三方服务器，也不发起直接网络请求。
- **可选的 iCloud 同步：** 已保存的 Hack 结果和装备读取结果默认只保存在你的 iPhone 上。“与 iCloud 同步”默认关闭；开启后，摘要数据仅同步到你自己的私人 iCloud 数据库，物品面板图片仍留在拍摄它的 iPhone 上。
- **可选的日志与录屏：** 诊断日志、截图和录屏默认关闭。不会自动上传任何内容，是否分享错误报告或导出 CSV 完全由你决定。
- **外部链接：** 通往 Ingress、App Store、Telegram、Glyph Drop Stats 网站、本仓库或支持邮箱的链接，只在你轻点时才在应用外打开。

## 安装前请先阅读

> [!CAUTION]
> **请先读完这一节。这关乎你的账号，而不是我们。**
>
> 本应用会在你游玩时观看屏幕并告诉你它看到了什么。
> Ingress 现由 Niantic Spatial 运营。
> 该公司的[玩家准则](https://www.nianticspatial.com/en/guidelines)把“使用经修改的或非官方的软件”列为作弊，而本应用属于非官方软件。
> 本应用不修改游戏，也从不与游戏通信，但准则并未区分“改变游戏的软件”和“帮助你游玩的软件”。
>
> Niantic Spatial 会通过自动化系统和玩家举报发现违规行为。
> 违规可能导致警告、游戏体验受限、暂时封禁或永久封禁，“有时不会事先通知”。
> 处罚可能波及 Niantic Spatial 的所有产品，你也可能被禁止创建新账号。
> 该风险由玩家账号自行承担，与本代码仓库无关。
> 安装前请自行阅读玩家准则与[服务条款](https://nianticspatial.com/terms)。
>
> 这里没有任何隐藏行为：捕获屏幕时系统录屏指示器全程可见；当你开启错误报告日志时，所记录的证据也会保存在你可以自行查看的文件中。
> 请在充分了解自己所作选择的前提下安装。
>
> *本节以英文原文（[README.md](README.md#before-you-install-this)）为准。*

## 你可以用这份代码做什么

本代码依据 [PolyForm Noncommercial License 1.0.0](LICENSE) 发布（源码可用，非开源）。
用直白的话来说：

- 出于任何非商业目的，你**可以**阅读、构建、使用、修改并分享本代码（包括你的修改版本）。
- 你**不可以**使用本代码或基于它制作的任何内容来牟利，包括出售或对应用及其功能收费。
- 你分享的任何副本都必须附带本许可条款以及 `LICENSE` 中的 `Required Notice:` 行。
- 其他用途请联系：<dynamic-glyph@szres.org>。

具有法律约束力的文本为 [LICENSE](LICENSE) 文件，以上列表仅为摘要。
如有歧义，以英文原文（[README.md](README.md#what-you-may-do-with-this-code)）及 [LICENSE](LICENSE) 为准。

“Dynamic Glyph”名称及其图标不在授权范围内：你分享的副本或修改版本必须使用自己的名称和图标。
游戏画面与商标归各自权利人所有，详见 [NOTICE.md](NOTICE.md)。
欢迎按 [CONTRIBUTING.md](CONTRIBUTING.md) 中的条款提交建议与拉取请求。

有两类测试输入未随代码分发：识别测试读取的游戏截图，以及第三方参考数据表。
依赖它们的测试会被报告为跳过，详见 [PROVENANCE.md](Packages/GlyphRecognition/Tests/GlyphRecognitionTests/Fixtures/PROVENANCE.md)。

## 自行构建

你需要一台装有 **Xcode 27** 和 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 的 Mac。
应用运行在 iOS 18 及更高版本上（iOS 27 使用 ScreenCaptureKit，iOS 18–26 使用 ReplayKit 直播扩展）。
由于应用导入了 ScreenCaptureKit，无法在模拟器中运行，因此运行应用需要真机 iPhone 和 Apple Developer 账号。

```sh
brew install xcodegen
cd Apps/DynamicGlyph && xcodegen generate
open DynamicGlyph.xcworkspace
```

这样就足够在 iOS 27 模拟器中运行测试（见[测试](#测试)）。
如需安装到你自己的 iPhone，请在 `Config/Local.xcconfig` 中填写你的 `DEVELOPMENT_TEAM`，将 `org.szres` 相关的 Bundle Identifier、App Group 和 iCloud 容器替换为你自己的标识符，再次运行 `xcodegen generate`，然后构建 `DynamicGlyph` scheme。
需要修改的所有标识符以及 CloudKit 配置步骤均列在 [CONTRIBUTING.md](CONTRIBUTING.md#signing) 中。

## 目录结构

| 路径 | 说明 |
|---|---|
| `Apps/DynamicGlyph` | iOS 应用源码（`Sources/`）、WidgetKit 扩展（`Widget/`：灵动岛、锁定屏幕、概览小组件、控制中心开关）、ReplayKit 直播扩展（`Broadcast/`）、共享内存帧环形缓冲（`FrameTransport/`）、共享模型（`Shared/`）、测试（`Tests/`）、图标以及 `project.yml`。 |
| `Packages/GlyphRecognition` | 核心识别 SwiftPM 包：纯 Swift（`GlyphRecognition`）与 C++17（`GlyphCoreCxx` / `GlyphRecognitionCxx`）双识别引擎、Apple 图像与 OCR 适配层（`GlyphRecognitionImages`），以及 `glyph-recognize` 和 `glyph-replay` 命令行工具。 |
| `Docs/` | 识别规则、帧传输协议、导出格式、语言与测试文档（见下文列表）。 |
| `Tools/` | 离线回放、节点检测与消融分析脚本，详见 [Tools/README.md](Tools/README.md)。 |
| `Config/` | 共享的 `Build.xcconfig` 与本地签名模板 `Local.xcconfig.example`。 |
| `scripts/` | 构建、iOS 18 兼容检查、参考数据获取与辅助脚本，以及 `scripts/tests/` 中的离线测试。 |

## 测试

```sh
cd Packages/GlyphRecognition && make test           # 仅运行核心包测试（Mac）
xcodebuild test -workspace Apps/DynamicGlyph/DynamicGlyph.xcworkspace \
  -scheme DynamicGlyph -destination 'platform=iOS Simulator,name=<an iOS 27 iPhone>'
sh scripts/check-ios18-build.sh                     # iOS 18 兼容性编译检查
python3 -m unittest discover -s scripts/tests -v    # 仓库维护脚本测试
```

关于 macOS 27 上为何使用 `make test` 而非直接运行 `swift test`，以及 `DynamicGlyphTests` 如何在模拟器中编译，请见 [CONTRIBUTING.md](CONTRIBUTING.md#tests)。

参考数据表和游戏截图未随源码分发，依赖它们的测试会显示为跳过，其余独立测试仍会运行。
如果你本地备有参考表并希望进行完整校验，请在 `Packages/GlyphRecognition` 下运行 `make test-full`，或设置 `GLYPH_REQUIRE_REFERENCE_DATA=1`，详见 [PROVENANCE.md](Packages/GlyphRecognition/Tests/GlyphRecognitionTests/Fixtures/PROVENANCE.md)。
包含跳过的绿灯结果不代表完整语料库均已通过。

## 文档与参与贡献

- **识别与画面捕获：**
  [像素识别](Packages/GlyphRecognition/RECOGNITION.md) ·
  [捕获原型验证结果](Docs/CAPTURE_SPIKE_RESULT.md) ·
  [帧传输协议（iOS 18–26）](Docs/FRAME_TRANSPORT.md) ·
  [被遮挡指示器与画中画](Docs/COVERED_INDICATORS_AND_PIP.md) ·
  [输入验证](Docs/INPUT_VALIDATION.md) ·
  [结果识别与统计](Docs/RESULT_RECOGNITION.md) ·
  [指令识别](Docs/COMMAND_RECOGNITION.md)
- **装备、能量塔与倒计时：**
  [掉落物品词表与稀有度](Docs/GEAR_DROP_ITEMS.md) ·
  [能量塔等级](Docs/PORTAL_LEVEL.md) ·
  [冷却倒计时与提醒](Docs/HACK_COUNTDOWNS.md) ·
  [装备 CSV 导出格式](Docs/GEAR_EXPORT_FORMAT.md)
- **语言与测试：**
  [游戏语言](Docs/GAME_LANGUAGES.md) ·
  [翻译指南](Docs/TRANSLATION.md) ·
  [画中画与音频测试](Docs/PIP_AND_AUDIO_TESTING.md) ·
  [录屏上限提醒](Docs/RECORDING_LIMIT_WARNINGS.md) ·
  [实机测试说明](Docs/FIELD_TESTING.md) ·
  [回放与分析工具](Tools/README.md)

欢迎提交拉取请求与错误报告，开发规范与贡献条款请见 [CONTRIBUTING.md](CONTRIBUTING.md)。
尤其欢迎日文、简体中文与繁体中文母语玩家协助审校与改进应用翻译，术语表与流程请见 [Docs/TRANSLATION.md](Docs/TRANSLATION.md)。

## 致谢

感谢所有为本项目测试并提供反馈意见的特工。

“Available on TestFlight”徽章由 [lexrus](https://gist.github.com/lexrus/eadc04582835d9f16ea4d4448d0e8b2c) 基于 [Nob Nukui](https://x.com/nobtaka/status/2084928872152539163) 的创意制作。
