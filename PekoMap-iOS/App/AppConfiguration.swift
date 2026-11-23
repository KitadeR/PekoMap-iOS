import Foundation

/// ビルド設定から注入される値の読み出しを 1 か所にまとめる。
///
/// キーの値は Secrets.xcconfig → Info.plist（`$(HOTPEPPER_API_KEY)`）→ Bundle の順に渡ってくる。
/// 呼び出し側で `Bundle.main.object(forInfoDictionaryKey:)` を直接書くと、キー名の打ち間違いや
/// 「未設定」の判定方法が散らばるので、ここ以外からは読まない。
nonisolated enum AppConfiguration {
    /// Info.plist 上のキー名。xcconfig の変数名とは別物なので定数で持つ。
    static let hotPepperAPIKeyInfoKey = "HotPepperAPIKey"

    /// ホットペッパー API キー。未設定（空文字・展開されなかった変数のまま）の場合は nil。
    static func hotPepperAPIKey(in bundle: Bundle = .main) -> String? {
        guard let raw = bundle.object(forInfoDictionaryKey: hotPepperAPIKeyInfoKey) as? String else {
            return nil
        }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // xcconfig 側で変数が定義されていないと "$(HOTPEPPER_API_KEY)" がそのまま残ることがあるため、
        // 空文字と合わせて「未設定」として扱う。
        if value.isEmpty || value.hasPrefix("$(") {
            return nil
        }
        return value
    }
}
