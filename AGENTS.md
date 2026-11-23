# PekoMap-iOS 開発ルール

ホットペッパー グルメサーチ API を使い、現在地付近のレストランを探す iOS アプリ。
人間・AI エージェントを問わず、このリポジトリで作業するときはこのファイルを正とする（`CLAUDE.md` などのツール別ファイルはここを読み込むだけにする）。

## 技術選定

- Swift / SwiftUI（UIKit を使う場合は理由を PR と仕様書に書く）
- 対象 OS は Build Settings の `IPHONEOS_DEPLOYMENT_TARGET` を正とする
- 単体テストは Swift Testing（`PekoMap-iOSTests` ターゲット）

## フォルダ構成

```
Config/              ビルド設定（xcconfig・Info.plist の追加キー）
PekoMap-iOS/
  App/               エントリポイントとアプリ全体の設定値の読み出し
  Models/            API レスポンスなどのデータ型（View に依存しない）
  Services/          API 通信・位置情報など、外部とやり取りするクラス
  Views/             SwiftUI の画面と部品
PekoMap-iOSTests/    単体テスト
```

`PekoMap-iOS/` と `PekoMap-iOSTests/` は Xcode の同期フォルダなので、ファイルを置くだけでターゲットに入る。

## 設計方針

- View にロジック・API 通信・位置情報の取得を書かない。専用の型に切り出し、単体テストを書く
- 非公開 API や OS の内部構造（内部クラス名の文字列検索など）に依存しない
- 似た処理・共通の処理は 1 か所にまとめる（例：設定値の読み出しは `AppConfiguration` だけで行う）
- コメントには「何をしているか」より「なぜそうしているか」を書く
- 画像は表示のたびにデコードし直さない（キャッシュや状態の保持を使う）
- PR を出す前に `swift-format` をかける

```bash
xcrun swift-format format --in-place --recursive PekoMap-iOS PekoMap-iOSTests
```

## Git / GitHub 運用

- GitHub Flow：`main` は常にビルドが通る状態に保ち、作業ごとにブランチを切る
  - ブランチ名：`feat/<issue番号>-<内容>`、`fix/…`、`refactor/…`、`docs/…`、`chore/…`
- コミットは Conventional Commits（`feat:` `fix:` `refactor:` `docs:` `test:` `chore:`）
- 1 Issue = 1 ブランチ = 1 PR。PR は `.github/pull_request_template.md` に沿って書く
  - 本文に `Closes #<番号>` を入れる
  - 「設計の理由・工夫」と「AI 活用」を必ず埋める（後で仕様書の材料にする）

## 秘密情報の扱い

- API キーは `Config/Secrets.xcconfig` に書く。このファイルは `.gitignore` 済みで、**絶対にコミットしない**
- 初回は `Config/Secrets.xcconfig.example` をコピーして値を入れる

```bash
cp Config/Secrets.xcconfig.example Config/Secrets.xcconfig
```

- 値は `Secrets.xcconfig` → `Config/Info.plist`（`$(HOTPEPPER_API_KEY)`）→ `AppConfiguration.hotPepperAPIKey()` の順に渡る。Swift からはこの関数だけを使う
- キーをソースコード・テスト・PR・Issue・ログに書かない
- 企業から提供された資料（課題 PDF・メール本文など）はリポジトリに入れない
