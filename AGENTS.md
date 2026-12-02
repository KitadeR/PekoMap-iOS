# PekoMap-iOS 開発ルール

ホットペッパー グルメサーチ API を使い、現在地付近のレストランを探す iOS アプリ。
人間・AI エージェントを問わず、このリポジトリで作業するときはこのファイルを正とする（`CLAUDE.md` などのツール別ファイルはここを読み込むだけにする）。

## 技術選定

- Swift / SwiftUI（UIKit を使う場合は理由を PR と仕様書に書く）
- 外部ライブラリは使わず、標準フレームワーク（SwiftUI・CoreLocation・Foundation など）で作る。入れる場合は理由を PR に書く
- 対象 OS は Build Settings の `IPHONEOS_DEPLOYMENT_TARGET` を正とする
- 単体テストは Swift Testing（`PekoMap-iOSTests` ターゲット）

## ビルドとテスト

- スキームは `PekoMap-iOS`。テストも同じスキームで実行する（Xcode なら ⌘U）
- コマンドで実行する場合（動作確認に使う 2 台。シミュレータが無ければ手元にあるものに変える）：

```bash
xcodebuild test -project PekoMap-iOS.xcodeproj -scheme PekoMap-iOS -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.0'
```

```bash
xcodebuild test -project PekoMap-iOS.xcodeproj -scheme PekoMap-iOS -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max,OS=27.2'
```

- 実 API への疎通テスト（`liveSearchAroundShibuyaReturnsShops`）は、`Secrets.xcconfig` にキーがあるときだけ動き、無ければスキップされる
- PR を出す前に、ビルド・テスト・`swift-format` がすべて通っていること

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

### プロジェクトファイルについて

- プロジェクトは Xcode 27 のテキスト形式 `PekoMap-iOS.xcodeproj/project.xcproj`（JSON に近い書式）で、旧形式の `project.pbxproj` は無い
- 手で編集したら、Xcode で開けることを次のコマンドで確かめる（書式の整形も兼ねる）

```bash
xcrun xcprojformatter --update PekoMap-iOS.xcodeproj
```

- ターゲットごとの xcconfig は `specialized-configurations`、テストのホストアプリは `test-host-target` で指定している

## 設計方針

- View にロジック・API 通信・位置情報の取得を書かない。専用の型に切り出し、単体テストを書く
- API 通信・位置情報など外部とやり取りする型はプロトコル越しに使い、テストでは通信や GPS を使わない偽物に差し替える
- 非公開 API や OS の内部構造（内部クラス名の文字列検索など）に依存しない
- 似た処理・共通の処理は 1 か所にまとめる（例：設定値の読み出しは `AppConfiguration` だけで行う）
- コメントには「何をしているか」より「なぜそうしているか」を書く
- 画像は表示のたびにデコードし直さない（キャッシュや状態の保持を使う）
- PR を出す前に `swift-format` をかける（設定は `.swift-format`：インデント 4・行長 120）

```bash
xcrun swift-format format --in-place --recursive PekoMap-iOS PekoMap-iOSTests
```

### 並行処理

- このプロジェクトは既定のアクター分離が `MainActor`（`SWIFT_DEFAULT_ACTOR_ISOLATION`）。何も書かなければメインスレッドで動く
- モデルや API クライアントのように画面と関係ない型は `nonisolated` を付ける
- JSON のデコードなど重い処理は `@concurrent` を付けて、メインスレッドで走らせない

### 画面（SwiftUI）の書き方

理由と出典（Apple の公式資料・Human Interface Guidelines）は #23 のコメントにある。

- ViewModel は `@Observable` にし、画面が `@State private var` で持つ（画面が作り直されても同じインスタンスにつながるため）。複数の画面で共有するときは `@Environment`
- 読み込みは `.task` で始める（画面が消えたら SwiftUI が自動で止めるため）。止めた（キャンセルした）ことは、エラーとして画面に出さない
- 読み込み中・成功・0 件・エラーは 1 つの `enum` で持つ（「読み込み中なのにエラーも出ている」のような、ありえない組み合わせを作らないため）
- 文字は `.body`・`.headline` などのテキストスタイルを使い、大きさを数字で固定しない（文字の大きさの設定に合わせて変わるようにするため）
- 色はシステムの色を使い、色の値を直接書かない（ダークモードやコントラストの設定に合わせて変わるため）。色だけで情報を伝えない
- 押せる部分は 44×44 pt 以上にする。画像だけのボタンには `accessibilityLabel` を付け、飾りの画像は VoiceOver で読み上げない
- 大きさを機種や向きで決めつけない。iOS 26.0 の iPhone 17 Pro と iOS 27.2 の iPhone 17 Pro Max で確かめる（#21）
- 外のページ（店舗ページ・クレジットのリンク）は `Link` か `openURL` で開く。自前の WebView は作らない

### Swift の書き方

理由と出典（Swift API Design Guidelines・Google と Airbnb のスタイルガイド）は #23 のコメントにある。

- 名前は Swift API Design Guidelines に合わせる：略さない／`Bool` は `isLoading`・`hasMore` のように「〜である」と読める形／副作用のある関数は動詞（`loadNextPage()`）、ない関数は名詞／`ID`・`URL` などの頭字語は大文字
- 強制アンラップ（`!`）・`try!`・`as!` は原則使わない。どうしても使うときは、安全である理由をコメントに書く。テストでは `try #require` を使う
- アクセス制御はできるだけ厳しくする（外から使わないものは `private`）。継承しないクラスは `final` にする
- ドキュメントコメント（`///`）は、型と、ほかのファイルから呼ぶ関数に付ける。それ以外のコメントは「なぜ」を書くときだけ

## Git / GitHub 運用

- GitHub Flow：`main` は常にビルドが通る状態に保ち、作業ごとにブランチを切る
  - ブランチ名：`feat/<issue番号>-<内容>`、`fix/…`、`refactor/…`、`docs/…`、`chore/…`
- コミットは Conventional Commits（`feat:` `fix:` `refactor:` `docs:` `test:` `chore:`）。種類は英語のまま、説明は日本語で書く（例：`feat: ホットペッパー API のクライアントを追加`）。PR のタイトルも同じ書き方にする
- 1 Issue = 1 ブランチ = 1 PR。PR は `.github/pull_request_template.md` に沿って書く
  - 本文に `Closes #<番号>` を入れる
  - 「設計の理由・工夫」と「AI 活用」を必ず埋める（後で仕様書の材料にする）
  - 画面を変えたらスクリーンショットを貼る
- マージの前に、PR の Files changed で差分を読み直し、工夫した行には「なぜこうしたか」をコメントで残す（セルフレビュー）
- 前の PR の上に積み重ねたブランチは、前の PR から順にマージする。マージはマージコミット方式

### Issue・ラベル・マイルストーン

- Issue には「目的」「やること（または調べること）」「完了条件」を書く。前の Issue が終わっている必要があるときは「前提」に番号を書く
- ラベル：`feat`（新機能）・`bug`（不具合）・`refactor`（コード整理・テスト）・`docs`（文書）・`chore`（環境・設定）に加えて、
  - `design`：画面構成など、作る前に決めるための調査
  - `ui`：見た目・使い心地の改善
- 調べもの・設計の調査にも Issue を使う。コードを変えない調査は、結論・理由・参考にしたものをコメントに書いてから閉じる（結論が出たら completed、やらないと決めたら not planned）。調べた結果、実装が必要になったら別の Issue に分け、本文で調査の Issue につなぐ
- マイルストーンごとに目的を分ける。M2 は課題の最低限が通しで動くこと（MVP）を優先し、標準の部品で作る。見た目や「あったら嬉しい」機能は M3 で磨く
- 実装の途中で見た目の改善を思いついたら、その場では作らず、`ui` ラベルの Issue にタイトルだけでも残して今の作業に戻る。M3 で取り組むときに「なぜその UI にしたか」を書く
- 他社のアプリの画面のスクリーンショットは Issue・PR に貼らない。参考にしたときは、どのアプリのどこを参考にしたかと理由を文章で書く

## 秘密情報の扱い

- API キーは `Config/Secrets.xcconfig` に書く。このファイルは `.gitignore` 済みで、**絶対にコミットしない**
- 初回は `Config/Secrets.xcconfig.example` をコピーして値を入れる（example の方にはキーを書かない）

```bash
cp Config/Secrets.xcconfig.example Config/Secrets.xcconfig
```

- 値は `Secrets.xcconfig` → `Config/Info.plist`（`$(HOTPEPPER_API_KEY)`）→ `AppConfiguration.hotPepperAPIKey()` の順に渡る。Swift からはこの関数だけを使う
- キーをソースコード・テスト・PR・Issue・ログに書かない
- 企業から提供された資料（課題 PDF・メール本文など）はリポジトリに入れない
