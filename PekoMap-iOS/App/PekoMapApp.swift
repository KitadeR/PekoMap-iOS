import SwiftUI

@main
struct PekoMapApp: App {
    /// 一覧と詳細で同じ写真のキャッシュを使うため、アプリで 1 つだけ作って画面に渡す。
    @State private var imageLoader = ShopImageLoader()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(imageLoader)
                // ボタンやリンクの文字を、OS の既定の青ではなく黒（ダークモードでは白）にそろえる。
                // キーカラーのオレンジをここに入れると、ガラスのボタンの文字までオレンジになって薄く読みにくく、
                // 「ホットペッパーで見る」の赤とも紛らわしくなるため、オレンジは `Color.key` で塗りにだけ使う。
                .tint(.primary)
        }
    }
}
