import SwiftUI

/// お店を人に送るときに、送るもの（お店の情報・お店のページ・地図・ジャンル）を選ぶシート。
///
/// 送る相手や場面によって欲しいものが違う（お店の様子を見せたい・場所だけ伝えたい）ので、送る前に選べるようにする。
/// 毎回選び直すのは手間なので、選んだものは端末に残し、次に開いたときも同じ選び方で始める。
/// 送る文を作るのは `ShopDetailContent.shareText(_:)` で、ここは選ぶ画面と保存だけを持つ。
struct ShopShareSheet: View {
    let content: ShopDetailContent
    @Environment(\.dismiss) private var dismiss
    @Environment(ShopImageLoader.self) private var imageLoader

    // 初めて開いたときは全部入れる（何も選ばれていない状態から始めるより、外したいものを外す方が手間が少ない）。
    @AppStorage("share.includesPage") private var includesPage = true
    @AppStorage("share.includesMap") private var includesMap = true
    @AppStorage("share.includesGenre") private var includesGenre = true
    @AppStorage("share.includesDetails") private var includesDetails = true
    /// 中身（上のバーと「送る」ボタンを含む）の高さ。シートをこの高さで開き、全部の行とボタンが見えるようにする。
    @State private var contentHeight: CGFloat = 0

    private var options: ShopDetailContent.ShareOptions {
        .init(
            includesPage: includesPage, includesMap: includesMap, includesGenre: includesGenre,
            includesDetails: includesDetails)
    }

    private var hasDetails: Bool {
        content.address != nil || content.access != nil || content.budget.contains { $0.value != nil }
    }

    /// 共有シートの上に出す見た目。文字だけを渡すと文字のアイコンが出て何を送るのか分からないので、お店の写真と
    /// 店名を出す。写真はこのシートの上のカードで読み込み済みのものを使い、ここで読み込み・デコードし直さない。
    private var sharePreview: SharePreview<Image, Never> {
        let photo = content.photoURL.flatMap { imageLoader.cachedImage(for: $0) }
        return SharePreview(content.name, image: photo.map { Image(uiImage: $0) } ?? Image(systemName: "fork.knife"))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    shopCard
                }
                Section {
                    // 値が無いものは、選んでも文に入らないので行ごと出さない。並びは、送る相手がまず見たいものから。
                    if hasDetails {
                        optionToggle("お店の情報", detail: "住所・アクセス・予算", isOn: $includesDetails)
                    }
                    if content.pageURL != nil {
                        optionToggle("お店のページ", detail: "ホットペッパーグルメ", isOn: $includesPage)
                    }
                    if content.location != nil {
                        optionToggle("地図", detail: "Google マップ", isOn: $includesMap)
                    }
                    if let genre = content.genre {
                        optionToggle("ジャンル", detail: genre, isOn: $includesGenre)
                    }
                } header: {
                    Text("送るものを選ぶ")
                } footer: {
                    Text("次も同じ選び方で始まります。")
                }
                Section {
                    ShareLink(item: content.shareText(options), preview: sharePreview) {
                        Text("送る")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            // 出すものは決まっていて、シートも中身の高さで開くので、中を動かす必要はない。文字をとても大きくして
            // 入りきらないときだけスクロールできるようにする（下の行やボタンに届かなくならないように）。
            .scrollBounceBehavior(.basedOnSize)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                // 上のバーと下の安全な範囲の分は、スクロールの上下の余白（contentInsets）に入っている。
                geometry.contentSize.height + geometry.contentInsets.top + geometry.contentInsets.bottom
            } action: { _, height in
                contentHeight = height
            }
            .navigationTitle("共有")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // 閉じるだけのシートなので、閉じるボタンは左上に置く（Apple HIG「Sheets」）。
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("閉じる")
                }
            }
        }
        // 半分の高さに決めると、機種や文字の大きさによって 3 つ目の行が下のボタンに隠れた。中身の高さで開く
        // （中身は数行なので、上まで引けるようにはしない）。
        .presentationDetents([contentHeight > 0 ? .height(contentHeight) : .medium])
    }

    /// どのお店を送るのかを確かめられるように、写真と名前を上に出す。
    private var shopCard: some View {
        HStack(spacing: 12) {
            ShopPhotoImage(url: content.photoURL, placeholderIconFont: .title3)
                .frame(width: 64, height: 64)
                .clipShape(.rect(cornerRadius: 10))
                // 店名を読み上げれば十分なので、写真は飾りとして読み上げない。
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(content.name)
                    .font(.headline)
                if let subtitle = content.subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func optionToggle(_ title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        // オンは選んだ印なので、ほかの選んだ印と同じキーカラーにする（アプリ全体の tint は黒）。
        .tint(Color.key)
    }
}
