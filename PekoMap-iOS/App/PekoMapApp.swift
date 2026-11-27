import SwiftUI

@main
struct PekoMapApp: App {
    /// 一覧と詳細で同じ写真のキャッシュを使うため、アプリで 1 つだけ作って画面に渡す。
    @State private var imageLoader = ShopImageLoader()

    var body: some Scene {
        WindowGroup {
            SearchConditionView()
                .environment(imageLoader)
        }
    }
}
