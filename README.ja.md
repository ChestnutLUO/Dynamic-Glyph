<p align="center">
  <img src="Apps/DynamicGlyph/Media.xcassets/AppIconPreview-Default.imageset/AppIconPreview-Default.png" alt="Dynamic Glyph" width="120">
</p>

<h1 align="center">Dynamic Glyph</h1>

<p align="center">
  <a href="https://apps.apple.com/app/id6814911908"><img src="https://toolbox.marketingtools.apple.com/api/badges/download-on-the-app-store/black/ja-jp?size=250x83" alt="App Store からダウンロード" height="44" align="middle"></a>
  <a href="https://t.me/Dynamic_Glyph/6"><img src="https://gist.githubusercontent.com/lexrus/eadc04582835d9f16ea4d4448d0e8b2c/raw/9abc042b355058beccb1105221d3fd5df336a76c/available-on-testflight.svg" alt="TestFlight で配信中" height="57" align="middle"></a>
</p>

<p align="center"><a href="README.md">English</a> · <b>日本語</b> · <a href="README.zh-Hans.md">简体中文</a> · <a href="README.zh-Hant.md">繁體中文</a></p>

> [!CAUTION]
> Dynamic Glyph は非公式ソフトウェアです。
> Ingress のプレイヤーガイドラインは「改造ソフトウェアまたは非公式ソフトウェアの使用」をチートとして挙げており、違反するとアカウントを失うことがあります。予告なく行われることもあります。
> そのリスクを負うのはあなた自身です。
> まず[インストールする前に](#インストールする前に)を読んでください。

モバイルゲーム Ingress 向けの iOS コンパニオンアプリです。
お使いの iPhone 上で自分の画面を読み取り、ハック結果、ドロップアイテム、ポータルレベル、コマンド、クールダウンのカウントダウンを記録します。
自分のグリフリストを追加すると、グリフハックを追ってシーケンスをフローティングウインドウと Dynamic Island に表示できます。
ソースコードは [PolyForm Noncommercial License 1.0.0](#このコードでできること) の下で公開されています。

<p align="center">
  <a href="https://t.me/Dynamic_Glyph"><img src="https://img.shields.io/badge/Telegram-Dynamic__Glyph-26A5E4?style=for-the-badge&logo=telegram&logoColor=white" alt="Telegram チャンネル" height="28"></a>
  <a href="https://t.me/Dynamic_Glyph?direct"><img src="https://img.shields.io/badge/Support-Direct_message-26A5E4?style=for-the-badge&logo=telegram&logoColor=white" alt="Telegram でメッセージを送る" height="28"></a>
  <a href="mailto:dynamic-glyph@szres.org"><img src="https://img.shields.io/badge/Support-Email-555555?style=for-the-badge" alt="メールでサポートに連絡" height="28"></a>
</p>

## できること

**iOS 18 以降**が必要です。

- **アイテムと結果：** ハックのたびに、アイテム、ボーナス、グリフごとの結果、コマンドの通知、ポータルレベルを読み取ります。グリフリストは不要です。
- **グリフアシスト（任意）：** 自分のグリフリストを読み込むと、シーケンスをフローティングウインドウ、Dynamic Island、ロック画面に表示し、描いたグリフを確認します。リストは同梱されていません。[出典](Packages/GlyphRecognition/Tests/GlyphRecognitionTests/Fixtures/PROVENANCE.md)をご覧ください。
- **クールダウンとリマインダー：** ポータルのクールダウン、バーンアウト、ドローンの移動をカウントダウンし、終わるときに知らせます。
- **統計と書き出し：** グラフ付きの端末内履歴、ホーム画面ウィジェット、コントロールセンターのスイッチ、ショートカットのアクション、CSV 書き出し。
- **言語：** 表示は英語、日本語、簡体字中国語、繁体字中国語。ゲームはこれらと韓国語で読み取ります。

## プライバシーと端末内処理

- **端末内での処理：** 画面共有、画像認識、OCR、統計の計算はすべてお使いの iPhone の中だけで実行されます。トラッキング、解析、外部サーバーは含まれず、アプリから直接ネットワーク通信を行うことはありません。
- **任意の iCloud 同期：** 保存したハック結果とアイテムの読み取り結果は、「iCloud と同期」（初期設定ではオフ）をオンにしない限り、この iPhone に残ります。オンにすると、概要データのみがあなたのプライベート iCloud データベースと同期されます。アイテムパネルの画像はこの iPhone に残ります。
- **任意のログと録画：** ログ、スクリーンショット、画面録画は初期設定ではオフです。自動でアップロードされることはなく、不具合の報告や CSV ファイルを共有するかどうかは自分で選びます。
- **外部リンク：** Ingress、App Store、Telegram、Glyph Drop Stats のサイト、このリポジトリ、サポートメールへのリンクは、自分でタップしたときだけアプリ外で開きます。

## インストールする前に

> [!CAUTION]
> **ここは必ず読んでください。あなたのアカウントに関わることです。**
>
> このアプリはプレイ中の画面を見て、そこに映ったものを伝えます。
> Ingress は現在 Niantic Spatial によって運営されています。
> 同社の[プレイヤーガイドライン](https://www.nianticspatial.com/en/guidelines)は「改造ソフトウェアまたは非公式ソフトウェアの使用」をチートとして挙げており、このアプリは非公式ソフトウェアです。
> このアプリはゲームを改変せず、ゲームと通信することもありませんが、ガイドラインはゲームを変えるソフトウェアとプレイを助けるソフトウェアを区別していません。
>
> Niantic Spatial は自動システムおよびプレイヤーからの報告によって違反を検出します。
> 違反した場合、警告、ゲーム体験の制限、一時停止、または永久凍結に至ることがあり、「予告なく行われることもあります」。
> 影響は Niantic Spatial の全製品に及ぶ可能性があり、新しいアカウントの作成が禁じられることもあります。
> その責任は、このリポジトリではなくプレイヤー自身のアカウントに及びます。
> インストールする前に、ガイドラインと[利用規約](https://nianticspatial.com/terms)をご自身で確認してください。
>
> 隠しているものは何もありません。画面共有中は常にシステムの画面収録インジケータが表示され、不具合の報告用のログをオンにすれば、記録した内容を自分で読めるファイルとして確認できます。
> ご自身の選択を理解したうえでインストールしてください。
>
> *このセクションは英語原文（[README.md](README.md#before-you-install-this)）が優先されます。*

## このコードでできること

このコードは [PolyForm Noncommercial License 1.0.0](LICENSE) の下で公開されています（オープンソースではなく、ソース公開ライセンスです）。
平易な言葉でまとめると次のとおりです。

- 非商用目的であれば、閲覧、ビルド、使用、改変、および改変版を含む再配布を行って**構いません**。
- このコード、またはこれから作られたものを金銭的利益のために使用しては**いけません**。販売することや、アプリや機能に課金することも含まれます。
- 共有するものには、必ずこのライセンス条項と `LICENSE` 内の `Required Notice:` 行を添付しなければなりません。
- それ以外の利用については <dynamic-glyph@szres.org> までお問い合わせください。

法的拘束力を持つ原文は [LICENSE](LICENSE) ファイルであり、ここでの箇条書きは要約にすぎません。
解釈に相違がある場合は、英語原文（[README.md](README.md#what-you-may-do-with-this-code)）および [LICENSE](LICENSE) が優先されます。

「Dynamic Glyph」という名称とそのアイコンはライセンス対象外です。
複製または改変版を共有する場合は、独自の名称とアイコンを使用してください。
ゲームの画像や商標はそれぞれの権利者に帰属します。
詳しくは [NOTICE.md](NOTICE.md) をご覧ください。
提案やプルリクエストは [CONTRIBUTING.md](CONTRIBUTING.md) の条件の下で歓迎します。

認識テストが読み込むゲームのスクリーンショットと、サードパーティの参照テーブルの 2 種類のテスト入力は配布されていません。
これらを必要とするテストはスキップとして報告されます。
詳しくは [PROVENANCE.md](Packages/GlyphRecognition/Tests/GlyphRecognitionTests/Fixtures/PROVENANCE.md) をご覧ください。

## 自分でビルドする

**Xcode 27** と [XcodeGen](https://github.com/yonaskolb/XcodeGen) を入れた Mac が必要です。
アプリは iOS 18 以降で動作します（iOS 27 は ScreenCaptureKit、iOS 18〜26 は ReplayKit のブロードキャスト機能拡張）。
ScreenCaptureKit をインポートしているためシミュレータではアプリ本体を実行できず、実機で動かすには iPhone と Apple Developer アカウントが必要です。

```sh
brew install xcodegen
cd Apps/DynamicGlyph && xcodegen generate
open DynamicGlyph.xcworkspace
```

これだけで iOS 27 シミュレータ上でテストを実行できます（[テスト](#テスト)を参照）。
自分の iPhone にインストールするには、`Config/Local.xcconfig` に `DEVELOPMENT_TEAM` を設定し、`org.szres` のバンドル識別子・App Group・iCloud コンテナを自分のものに置き換えてから、再度 `xcodegen generate` を実行して `DynamicGlyph` スキームをビルドします。
変更が必要な識別子の一覧と CloudKit の設定手順は [CONTRIBUTING.md](CONTRIBUTING.md#signing) にまとめてあります。

## リポジトリ構成

| パス | 内容 |
|---|---|
| `Apps/DynamicGlyph` | iOS アプリ本体（`Sources/`）、WidgetKit 機能拡張（`Widget/`：Dynamic Island、ロック画面、概要ウィジェット、コントロールセンタースイッチ）、ReplayKit ブロードキャスト機能拡張（`Broadcast/`）、共有メモリフレームリング（`FrameTransport/`）、共有モデル（`Shared/`）、テスト（`Tests/`）、アイコン、`project.yml`。 |
| `Packages/GlyphRecognition` | 認識用 SwiftPM パッケージ。純粋な Swift（`GlyphRecognition`）と C++17（`GlyphCoreCxx` / `GlyphRecognitionCxx`）の 2 つの認識エンジン、Apple 画像・OCR アダプタ（`GlyphRecognitionImages`）、`glyph-recognize` および `glyph-replay` CLI を含みます。 |
| `Docs/` | 認識ルール、フレーム転送プロトコル、書き出し形式、言語、テストに関する技術ドキュメント（下の一覧を参照）。 |
| `Tools/` | オフラインのリプレイ、ノード検出、アブレーション用スクリプト。詳しくは [Tools/README.md](Tools/README.md) を参照。 |
| `Config/` | 共有の `Build.xcconfig` とローカル署名用の `Local.xcconfig.example`。 |
| `scripts/` | ビルド、iOS 18 互換チェック、参照データ取得などのスクリプトと、`scripts/tests/` のオフラインテスト。 |

## テスト

```sh
cd Packages/GlyphRecognition && make test           # パッケージのみ（Mac 上）
xcodebuild test -workspace Apps/DynamicGlyph/DynamicGlyph.xcworkspace \
  -scheme DynamicGlyph -destination 'platform=iOS Simulator,name=<an iOS 27 iPhone>'
sh scripts/check-ios18-build.sh                     # iOS 18 ビルド確認
python3 -m unittest discover -s scripts/tests -v    # リポジトリスクリプトのテスト
```

macOS 27 で `swift test` ではなく `make test` を使う理由と、`DynamicGlyphTests` がシミュレータ向けにビルドする仕組みは [CONTRIBUTING.md](CONTRIBUTING.md#tests) で説明しています。

参照テーブルとゲームのスクリーンショットは公開ソースに含まれないため、これらを必要とするテストはスキップとして報告されます（依存しないテストは通常どおり実行されます）。
手元に参照テーブルを置いたうえで全コーパスを検証するには、`Packages/GlyphRecognition` で `make test-full` を実行するか、`GLYPH_REQUIRE_REFERENCE_DATA=1` を設定してください。
詳しくは [PROVENANCE.md](Packages/GlyphRecognition/Tests/GlyphRecognitionTests/Fixtures/PROVENANCE.md) をご覧ください。
スキップのある成功は、全コーパスが通過した証拠にはなりません。

## ドキュメントと貢献

- **認識とキャプチャ：**
  [ピクセル認識](Packages/GlyphRecognition/RECOGNITION.md) ·
  [キャプチャ検証結果](Docs/CAPTURE_SPIKE_RESULT.md) ·
  [フレーム転送（iOS 18〜26）](Docs/FRAME_TRANSPORT.md) ·
  [隠れたインジケータと PiP](Docs/COVERED_INDICATORS_AND_PIP.md) ·
  [入力チェック](Docs/INPUT_VALIDATION.md) ·
  [結果認識と統計](Docs/RESULT_RECOGNITION.md) ·
  [コマンド認識](Docs/COMMAND_RECOGNITION.md)
- **アイテム、ポータル、カウントダウン：**
  [ドロップアイテム語彙とレアリティ](Docs/GEAR_DROP_ITEMS.md) ·
  [ポータルレベル](Docs/PORTAL_LEVEL.md) ·
  [クールダウンとリマインダー](Docs/HACK_COUNTDOWNS.md) ·
  [アイテム CSV 書き出し形式](Docs/GEAR_EXPORT_FORMAT.md)
- **言語とテスト：**
  [ゲームの言語](Docs/GAME_LANGUAGES.md) ·
  [翻訳ガイド](Docs/TRANSLATION.md) ·
  [PiP と音声のテスト](Docs/PIP_AND_AUDIO_TESTING.md) ·
  [録画上限の警告](Docs/RECORDING_LIMIT_WARNINGS.md) ·
  [実機テスト手順](Docs/FIELD_TESTING.md) ·
  [リプレイ・解析ツール](Tools/README.md)

プルリクエストや不具合の報告を歓迎します。
開発ガイドラインとコントリビューター規約は [CONTRIBUTING.md](CONTRIBUTING.md) をご覧ください。
アプリの日本語・中国語翻訳の確認や改善も特に歓迎しています。用語集と手順は [Docs/TRANSLATION.md](Docs/TRANSLATION.md) を参照してください。

## 謝辞

Dynamic Glyph をテストし、フィードバックを寄せてくださったエージェントの皆さんに感謝します。

「Available on TestFlight」バッジは、[Nob Nukui](https://x.com/nobtaka/status/2084928872152539163) さんのコンセプトをもとに [lexrus](https://gist.github.com/lexrus/eadc04582835d9f16ea4d4448d0e8b2c) さんが制作したものです。
