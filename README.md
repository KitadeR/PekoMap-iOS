# PekoMap

「今から何か食べたい」の瞬間に、現在地付近から歩いて行けるお店を地図と写真ですぐに探せる iOS アプリです（ホットペッパー グルメサーチ API 利用）。

機能・設計の理由・AI の活用・既知の不具合は **[簡易仕様書（docs/SPEC.md）](docs/SPEC.md)** にまとめています。

<p align="center">
  <img src="docs/images/01-home.png" width="190" alt="ホーム画面">
  <img src="docs/images/02-search.png" width="190" alt="検索条件画面">
  <img src="docs/images/03-map.png" width="190" alt="地図検索画面">
  <img src="docs/images/04-detail.png" width="190" alt="店舗詳細シート">
</p>

## セットアップ・動作確認

### 1. API キーの取得

[リクルート WEB サービス](https://webservice.recruit.co.jp/) で、ホットペッパー グルメサーチ API の API キーを発行します。

### 2. リポジトリの取得と API キー設定

```bash
git clone https://github.com/KitadeR/PekoMap-iOS.git
cd PekoMap-iOS
cp Config/Secrets.xcconfig.example Config/Secrets.xcconfig
```

`Config/Secrets.xcconfig` を開き、`HOTPEPPER_API_KEY = your_api_key_here` の値を発行した API キーに置き換えてください。

> `Config/Secrets.xcconfig` は `.gitignore` 済みのため、Git には含まれません。キーを設定しない状態でもビルド自体は通り、Debug ビルドでは画面上に設定手順の案内を表示します。

### 3. Xcode でビルド・実行

`PekoMap-iOS.xcodeproj` を Xcode で開き、スキーム `PekoMap-iOS` を選択して実行（`⌘R`）します。

### 4. シミュレータでの位置情報設定

ホットペッパー グルメサーチ API は日本国内の店舗のみ対応しています。シミュレータで実行する場合は、Xcode または Simulator の `Features > Location > Custom Location...` から日本国内の座標（例：渋谷駅 `35.6580, 139.7016`）を設定してください。

## 動作環境・技術構成

- **対象 OS：** iOS 26.0 以降（iPhone 専用・縦向き固定）
- **動作確認環境：** iPhone 17 Pro Simulator（iOS 26.0）／ iPhone 17 Pro Max Simulator（iOS 27.2）
- **開発環境：** macOS 27.2.1 ／ Xcode 27.2（Build 27B52、`project.xcproj` 形式）
- **言語・フレームワーク：** Swift（コンパイラ 6.4.2／プロジェクト言語モード 5.0、`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`）・SwiftUI 中心
  - 外部ライブラリ（SPM / CocoaPods 等）は使用せず、Apple 標準フレームワーク（SwiftUI・CoreLocation・MapKit・Observation・Foundation・Swift Testing）のみで実装しています。
  - 事前デコード済み画像のメモリキャッシュ（`UIImage.byPreparingForDisplay()`）、端末の「設定」アプリを開く URL 取得（`UIApplication.openSettingsURLString`）、SwiftUI の `Color` だけでは選べないシステムカラー（`Color(.systemBackground)` など）のみ、UIKit を限定的に使用しています。

## 主な機能

- **位置情報の案内：** 初回起動時の位置情報利用案内と、「おおよその位置」利用時にその場で正確な位置を許可できる案内
- **ホームと検索条件入力：** 時間帯に合わせたカード表示と、検索バーから展開する検索条件画面（複数ジャンル・地図円付きの検索範囲・ランチ／ディナー切替予算・こだわり 19 項目）
- **地図検索と一覧：** 周囲の空き距離に応じてサイズが変わる写真ピン地図、下部スワイプカード、先読みページング対応の一覧シート、0 件時の 1 タップ範囲拡大再検索
- **店舗詳細と共有：** 地図カードから広がる店舗詳細シート、Apple マップ／Google マップのお店概要を開くメニュー、送る項目（お店の情報〈住所・アクセス・予算〉・店舗ページ・地図・ジャンル）を選んで保存でき、お店の写真をプレビューに出す共有シート

## テストとコード整形

Xcode で `⌘U`、またはコマンドからテストを実行できます。

```bash
xcodebuild test -project PekoMap-iOS.xcodeproj -scheme PekoMap-iOS -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.0'
```

```bash
xcodebuild test -project PekoMap-iOS.xcodeproj -scheme PekoMap-iOS -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max,OS=27.2'
```

- **単体テスト（Swift Testing）：** 158 テスト関数。API 通信・位置情報・画像取得はプロトコル経由でモック化しているため、オフライン環境でも実行できます。
- **実 API 疎通テスト：** `liveSearchAroundShibuyaReturnsShops` は `Config/Secrets.xcconfig` に API キーがあるときのみ実行され、未設定時は自動でスキップされます。

コード整形には Xcode 同梱の `swift-format`（設定ファイル：`.swift-format`）を使用しています。

```bash
xcrun swift-format format --in-place --recursive PekoMap-iOS PekoMap-iOSTests
```

## フォルダ構成・開発ルール

```text
Config/                  ビルド設定（xcconfig・Info.plist の追加キー）
PekoMap-iOS/
  App/                   エントリポイント・設定値読み出し
  Models/                API レスポンス・検索条件・文字整形モデル
  Services/              API 通信・位置情報・画像キャッシュ
  Views/                 SwiftUI の画面・ViewModel・UI 部品
PekoMap-iOSTests/        単体テスト（Swift Testing）
docs/SPEC.md             簡易仕様書
docs/images/             README 掲載用スクリーンショット
```

設計方針・並行処理・コーディング規約・Git 運用の詳細は [AGENTS.md](AGENTS.md) を参照してください。

## クレジット

Powered by [ホットペッパーグルメ Webサービス](http://webservice.recruit.co.jp/)  
【画像提供：ホットペッパー グルメ】
