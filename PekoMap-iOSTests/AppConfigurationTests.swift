import Foundation
import Testing

@testable import PekoMap_iOS

struct AppConfigurationTests {
    /// Secrets.xcconfig の値が Info.plist 経由で Swift から読めることを確認する。
    /// キーが未設定の環境（clone 直後など）でも落ちないよう、値の中身ではなく「読めた結果の形」を見る。
    @Test func apiKeyIsReadableOrExplicitlyMissing() {
        let raw = Bundle.main.object(forInfoDictionaryKey: AppConfiguration.hotPepperAPIKeyInfoKey)
        #expect(raw is String, "Info.plist に HotPepperAPIKey が埋め込まれていない")

        if let key = AppConfiguration.hotPepperAPIKey() {
            #expect(!key.isEmpty)
            #expect(!key.hasPrefix("$("))
        }
    }
}
