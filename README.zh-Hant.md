<p align="center">
  <img src="Apps/DynamicGlyph/Media.xcassets/AppIconPreview-Default.imageset/AppIconPreview-Default.png" alt="Dynamic Glyph" width="120">
</p>

<h1 align="center">Dynamic Glyph</h1>

<p align="center">
  <a href="https://apps.apple.com/app/id6814911908"><img src="https://toolbox.marketingtools.apple.com/api/badges/download-on-the-app-store/black/zh-tw?size=250x83" alt="在 App Store 下載" height="44" align="middle"></a>
  <a href="https://t.me/Dynamic_Glyph/6"><img src="https://gist.githubusercontent.com/lexrus/eadc04582835d9f16ea4d4448d0e8b2c/raw/9abc042b355058beccb1105221d3fd5df336a76c/available-on-testflight.svg" alt="可在 TestFlight 取得" height="57" align="middle"></a>
</p>

<p align="center"><a href="README.md">English</a> · <a href="README.ja.md">日本語</a> · <a href="README.zh-Hans.md">简体中文</a> · <b>繁體中文</b></p>

> [!CAUTION]
> Dynamic Glyph 是非官方軟體。
> Ingress 的玩家準則把「使用經修改的或非官方的軟體」列為作弊，違規可能讓你失去帳號，有時不會事先通知。
> 風險由你自己承擔。
> 請先閱讀[安裝前請先閱讀](#安裝前請先閱讀)。

面向手機遊戲 Ingress 的 iOS 輔助 App。
它在你的裝置上本機讀取你的螢幕，記錄 Hack 結果、掉落物品、能量塔等級、指令與冷卻倒數計時；在你加入自己的 Glyph 清單後，還能追蹤 Glyph Hack 並在浮動視窗和動態島中顯示序列。
程式碼依 [PolyForm Noncommercial License 1.0.0](#你可以用這份程式碼做什麼) 提供。

<p align="center">
  <a href="https://t.me/Dynamic_Glyph"><img src="https://img.shields.io/badge/Telegram-Dynamic__Glyph-26A5E4?style=for-the-badge&logo=telegram&logoColor=white" alt="Telegram 頻道" height="28"></a>
  <a href="https://t.me/Dynamic_Glyph?direct"><img src="https://img.shields.io/badge/Support-Direct_message-26A5E4?style=for-the-badge&logo=telegram&logoColor=white" alt="在 Telegram 上私訊我們" height="28"></a>
  <a href="mailto:dynamic-glyph@szres.org"><img src="https://img.shields.io/badge/Support-Email-555555?style=for-the-badge" alt="透過電子郵件回饋" height="28"></a>
</p>

## 功能介紹

需要 **iOS 18 或以上版本**。

- **掉落物品與結果：** 每次 Hack 後讀取物品、獎勵、每個 Glyph 的結果、指令提示與能量塔等級。不需要 Glyph 清單。
- **Glyph 輔助（選用）：** 匯入你自己的 Glyph 清單後，在浮動視窗、動態島和鎖定畫面上顯示序列，並檢查你畫的 Glyph。清單不隨 App 提供，來源見 [PROVENANCE.md](Packages/GlyphRecognition/Tests/GlyphRecognitionTests/Fixtures/PROVENANCE.md)。
- **倒數與提醒：** 為能量塔冷卻、過熱和無人機移動倒數計時，並在結束時提醒你。
- **統計與匯出：** 附圖表的本機歷史記錄、主畫面小工具、控制中心開關、捷徑動作與 CSV 匯出。
- **語言：** 介面支援英文、日文、簡體中文和繁體中文；可讀取這些語言與韓文的遊戲畫面。

## 隱私與裝置本機處理

- **全程裝置本機處理：** 螢幕擷取、影像辨識、OCR 與統計全都在你的 iPhone 本機執行。App 不含任何追蹤、分析或第三方伺服器，也不會發起直接網路請求。
- **選用的 iCloud 同步：** 已儲存的 Hack 結果與裝備讀取結果預設只留在你的 iPhone 上。「與 iCloud 同步」預設關閉；開啟後，摘要資料僅會同步到你自己的私人 iCloud 資料庫，物品面板圖片仍留在拍攝它的 iPhone 上。
- **選用的記錄與錄影：** 診斷記錄、截圖與螢幕錄影預設關閉。不會自動上傳任何內容，是否分享錯誤回報或匯出 CSV 全由你決定。
- **外部連結：** 通往 Ingress、App Store、Telegram、Glyph Drop Stats 網站、本存放區或支援電子郵件的連結，只在你點一下時才於 App 外開啟。

## 安裝前請先閱讀

> [!CAUTION]
> **請先讀完這一節。這關乎你的帳號，而不是我們。**
>
> 本 App 會在你遊玩時觀看螢幕並告訴你它看到了什麼。
> Ingress 現由 Niantic Spatial 營運。
> 該公司的[玩家準則](https://www.nianticspatial.com/en/guidelines)把「使用經修改的或非官方的軟體」列為作弊，而本 App 屬於非官方軟體。
> 本 App 不修改遊戲，也從不與遊戲通訊，但準則並未區分「改變遊戲的軟體」和「幫助你遊玩的軟體」。
>
> Niantic Spatial 會透過自動化系統和玩家檢舉發現違規行為。
> 違規可能導致警告、遊戲體驗受限、暫時停權或永久停權，「有時不會事先通知」。
> 處分可能波及 Niantic Spatial 的所有產品，你也可能被禁止建立新帳號。
> 該風險由玩家帳號自行承擔，與本程式碼存放區無關。
> 安裝前請自行閱讀玩家準則與[服務條款](https://nianticspatial.com/terms)。
>
> 這裡沒有任何隱藏行為：擷取螢幕時系統錄影指示器全程可見；當你開啟錯誤回報記錄時，所留下的證據也會儲存在你可以自行檢視的檔案中。
> 請在充分了解自己所做選擇的前提下安裝。
>
> *本節以英文原文（[README.md](README.md#before-you-install-this)）為準。*

## 你可以用這份程式碼做什麼

本程式碼依 [PolyForm Noncommercial License 1.0.0](LICENSE) 發布（原始碼可用，非開源）。
以白話來說：

- 出於任何非商業目的，你**可以**閱讀、建置、使用、修改並分享本程式碼（包含你的修改版本）。
- 你**不可以**使用本程式碼或基於它製作的任何內容來營利，包含販售或對 App 及其功能收費。
- 你分享的任何複本都必須附上本授權條款與 `LICENSE` 中的 `Required Notice:` 行。
- 其他用途請聯絡：<dynamic-glyph@szres.org>。

具法律約束力的條款為 [LICENSE](LICENSE) 檔案，以上列表僅為摘要。
如有歧義，以英文原文（[README.md](README.md#what-you-may-do-with-this-code)）及 [LICENSE](LICENSE) 為準。

「Dynamic Glyph」名稱與其圖示不在授權範圍內：你分享的複本或修改版本必須使用自己的名稱與圖示。
遊戲畫面與商標歸各自權利人所有，詳見 [NOTICE.md](NOTICE.md)。
歡迎依 [CONTRIBUTING.md](CONTRIBUTING.md) 中的條款提交建議與拉取請求。

有兩類測試輸入未隨程式碼散布：辨識測試讀取的遊戲截圖，以及第三方參考資料表。
依賴它們的測試會回報為略過，詳見 [PROVENANCE.md](Packages/GlyphRecognition/Tests/GlyphRecognitionTests/Fixtures/PROVENANCE.md)。

## 自行建置

你需要一台裝有 **Xcode 27** 與 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 的 Mac。
App 執行於 iOS 18 以上版本（iOS 27 使用 ScreenCaptureKit，iOS 18–26 使用 ReplayKit 廣播延伸功能）。
由於 App 匯入了 ScreenCaptureKit，無法在模擬器中執行，因此執行 App 需要實體 iPhone 與 Apple Developer 帳號。

```sh
brew install xcodegen
cd Apps/DynamicGlyph && xcodegen generate
open DynamicGlyph.xcworkspace
```

這樣就足以在 iOS 27 模擬器中執行測試（見[測試](#測試)）。
若要安裝到你自己的 iPhone，請在 `Config/Local.xcconfig` 中填寫你的 `DEVELOPMENT_TEAM`，將 `org.szres` 相關的 Bundle Identifier、App Group 與 iCloud 容器換成你自己的識別碼，再次執行 `xcodegen generate`，然後建置 `DynamicGlyph` scheme。
所有需要修改的識別碼與 CloudKit 設定步驟皆列於 [CONTRIBUTING.md](CONTRIBUTING.md#signing)。

## 目錄結構

| 路徑 | 說明 |
|---|---|
| `Apps/DynamicGlyph` | iOS App 原始碼（`Sources/`）、WidgetKit 延伸功能（`Widget/`：動態島、鎖定畫面、概覽小工具、控制中心開關）、ReplayKit 廣播延伸功能（`Broadcast/`）、共用記憶體影格環形緩衝（`FrameTransport/`）、共用模型（`Shared/`）、測試（`Tests/`）、圖示與 `project.yml`。 |
| `Packages/GlyphRecognition` | 核心辨識 SwiftPM 套件：純 Swift（`GlyphRecognition`）與 C++17（`GlyphCoreCxx` / `GlyphRecognitionCxx`）雙辨識引擎、Apple 影像與 OCR 轉接層（`GlyphRecognitionImages`），以及 `glyph-recognize` 和 `glyph-replay` 命令列工具。 |
| `Docs/` | 辨識規則、影格傳輸協定、匯出格式、語言與測試文件（見下文列表）。 |
| `Tools/` | 離線重播、節點偵測與消融分析腳本，詳見 [Tools/README.md](Tools/README.md)。 |
| `Config/` | 共用的 `Build.xcconfig` 與本機簽署範本 `Local.xcconfig.example`。 |
| `scripts/` | 建置、iOS 18 相容性檢查、參考資料取得與輔助腳本，以及 `scripts/tests/` 中的離線測試。 |

## 測試

```sh
cd Packages/GlyphRecognition && make test           # 僅執行核心套件測試（Mac）
xcodebuild test -workspace Apps/DynamicGlyph/DynamicGlyph.xcworkspace \
  -scheme DynamicGlyph -destination 'platform=iOS Simulator,name=<an iOS 27 iPhone>'
sh scripts/check-ios18-build.sh                     # iOS 18 相容性編譯檢查
python3 -m unittest discover -s scripts/tests -v    # 存放區維護腳本測試
```

關於 macOS 27 上為何使用 `make test` 而非直接執行 `swift test`，以及 `DynamicGlyphTests` 如何在模擬器中編譯，請見 [CONTRIBUTING.md](CONTRIBUTING.md#tests)。

參考資料表與遊戲截圖未隨原始碼散布，依賴它們的測試會回報為略過，其餘獨立測試仍會執行。
若你本機備有參考表並希望進行完整驗證，請在 `Packages/GlyphRecognition` 下執行 `make test-full`，或設定 `GLYPH_REQUIRE_REFERENCE_DATA=1`，詳見 [PROVENANCE.md](Packages/GlyphRecognition/Tests/GlyphRecognitionTests/Fixtures/PROVENANCE.md)。
包含略過的通過結果不代表完整語料庫皆已通過。

## 文件與參與貢獻

- **辨識與畫面擷取：**
  [像素辨識](Packages/GlyphRecognition/RECOGNITION.md) ·
  [擷取原型驗證結果](Docs/CAPTURE_SPIKE_RESULT.md) ·
  [影格傳輸協定（iOS 18–26）](Docs/FRAME_TRANSPORT.md) ·
  [被遮擋指示器與子母畫面](Docs/COVERED_INDICATORS_AND_PIP.md) ·
  [輸入驗證](Docs/INPUT_VALIDATION.md) ·
  [結果辨識與統計](Docs/RESULT_RECOGNITION.md) ·
  [指令辨識](Docs/COMMAND_RECOGNITION.md)
- **裝備、能量塔與倒數計時：**
  [掉落物品詞表與稀有度](Docs/GEAR_DROP_ITEMS.md) ·
  [能量塔等級](Docs/PORTAL_LEVEL.md) ·
  [冷卻倒數與提醒](Docs/HACK_COUNTDOWNS.md) ·
  [裝備 CSV 匯出格式](Docs/GEAR_EXPORT_FORMAT.md)
- **語言與測試：**
  [遊戲語言](Docs/GAME_LANGUAGES.md) ·
  [翻譯指南](Docs/TRANSLATION.md) ·
  [子母畫面與音訊測試](Docs/PIP_AND_AUDIO_TESTING.md) ·
  [錄影上限提醒](Docs/RECORDING_LIMIT_WARNINGS.md) ·
  [實機測試說明](Docs/FIELD_TESTING.md) ·
  [重播與分析工具](Tools/README.md)

歡迎提交拉取請求與錯誤回報，開發規範與貢獻條款請見 [CONTRIBUTING.md](CONTRIBUTING.md)。
尤其歡迎日文、簡體中文與繁體中文母語玩家協助審校與改進 App 翻譯，術語表與流程請見 [Docs/TRANSLATION.md](Docs/TRANSLATION.md)。

## 致謝

感謝所有為本專案測試並提供意見回饋的特務。

「Available on TestFlight」徽章由 [lexrus](https://gist.github.com/lexrus/eadc04582835d9f16ea4d4448d0e8b2c) 基於 [Nob Nukui](https://x.com/nobtaka/status/2084928872152539163) 的創意製作。
