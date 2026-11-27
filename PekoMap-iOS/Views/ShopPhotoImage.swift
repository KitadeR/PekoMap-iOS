import SwiftUI

/// お店の写真。一覧と詳細で同じ部品を使い、写真の読み込みと、読み込み中・失敗・写真が無いときの見た目を
/// ここ 1 か所で決める。大きさと角の丸めは、使う側で決める。
struct ShopPhotoImage: View {
    let url: URL?
    /// 写真の代わりに出すアイコンの大きさ。一覧と詳細で写真の大きさが違うため、使う側で決める。
    let placeholderIconFont: Font

    @Environment(ShopImageLoader.self) private var imageLoader
    @State private var loaded: LoadedImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                // 読み込み中・失敗・写真が無い店で同じ見た目にし、行や画面の高さが変わらないようにする。
                Image(systemName: "fork.knife")
                    .font(placeholderIconFont)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.fill.tertiary)
            }
        }
        .task(id: url) {
            guard let url, image == nil else { return }
            if let image = await imageLoader.image(for: url) {
                loaded = LoadedImage(url: url, image: image)
            }
        }
    }

    /// 出す写真。キャッシュにあれば最初の描画から出す（`.task` を待つと、画面に戻った行で一瞬アイコンが見えるため）。
    private var image: UIImage? {
        guard let url else { return nil }
        // 同じ部品が別のお店に使い回されたとき、前のお店の写真を出さないよう、URL が同じときだけ使う。
        if let loaded, loaded.url == url {
            return loaded.image
        }
        return imageLoader.cachedImage(for: url)
    }

    private struct LoadedImage {
        let url: URL
        let image: UIImage
    }
}
