import MapKit
import SwiftUI

/// 店舗詳細画面。検索結果で選んだお店の情報を出し、店舗ページ・地図・経路を開いたり、お店を共有したりできるようにする。
struct ShopDetailView: View {
    private let content: ShopDetailContent

    init(shop: Shop) {
        content = ShopDetailContent(shop: shop)
    }

    var body: some View {
        List {
            Section {
                header
            }
            .listRowBackground(Color.clear)
            // 写真を下の枠と同じ幅いっぱいに出すため、この行だけ左右の余白をなくす。
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 12, trailing: 0))

            ForEach(content.sections, id: \.title) { section in
                Section {
                    if let location = section.location {
                        ShopLocationMap(name: content.name, location: location)
                            .listRowInsets(EdgeInsets())
                    }
                    ForEach(section.items, id: \.label) { item in
                        ItemRow(item: item)
                    }
                    if let location = section.location {
                        // アプリの中に経路は描かず、「マップ」アプリに任せる（#19 で決めた）。
                        Link(destination: location.walkingDirectionsURL) {
                            Label("徒歩の経路を「マップ」で見る", systemImage: "figure.walk")
                        }
                    }
                } header: {
                    Text(section.title)
                } footer: {
                    // 「情報なし」だけだと、どうすれば分かるかが伝わらない。画面の下の「ホットペッパーグルメで見る」で
                    // 確かめられることがあるので、その枠に空の項目があるときだけ 1 行添える（#32・#13 の「情報なし」）。
                    if section.hasMissingValue, content.pageURL != nil {
                        Text("情報なしの項目は、お店のページ（ホットペッパーグルメ）で確かめられることがあります。")
                    }
                }
            }

            // 内容の最後（予算の枠の下）に出す（#7）。白い枠に入れず、内容と区別する。
            Section {
                HotPepperCreditView()
            }
            .listRowBackground(Color.clear)
        }
        .navigationTitle(content.name)
        // 店名は長いことが多く、大きい見出しだと何行にも折り返すので、上の小さい見出しにする。
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let pageURL = content.pageURL {
                // 共有は、iOS でよく置かれる右上に置く（#19 で決めた）。
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: pageURL, subject: Text(content.shareMessage), message: Text(content.shareMessage)) {
                        Label("共有", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        // 毎回一番下までスクロールしなくても押せるように、画面の下に固定する（#13 で決めた）。
        .safeAreaInset(edge: .bottom) {
            if let pageURL = content.pageURL {
                pageButton(pageURL)
            }
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            ShopPhoto(url: content.photoURL)
                .padding(.bottom, 6)
            VStack(spacing: 6) {
                Text(content.name)
                    .font(.title2.bold())
                if let genre = content.genre {
                    Text(genre)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let catchCopy = content.catchCopy {
                    Text(catchCopy)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            // 写真は幅いっぱいだが、文字は画面の端につかないように余白を残す。
            .padding(.horizontal)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private func pageButton(_ url: URL) -> some View {
        // 自前の WebView は作らず、Link で Safari に任せる（AGENTS.md の決まり）。
        Link(destination: url) {
            Label("ホットペッパーグルメで見る", systemImage: "arrow.up.forward.square")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

/// 情報の 1 行。値が無いときも行を残して「情報なし」と出す。
private struct ItemRow: View {
    let item: ShopDetailContent.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(item.value ?? "情報なし")
                .foregroundStyle(item.value == nil ? .secondary : .primary)
        }
        .padding(.vertical, 2)
        // 「営業時間、17:00～23:00」のように、ラベルと値を続けて読み上げる。
        .accessibilityElement(children: .combine)
    }
}

/// お店の場所を示す小さな地図。押すと「マップ」アプリでお店の場所を開く。
private struct ShopLocationMap: View {
    let name: String
    let location: ShopDetailContent.Location

    /// 地図に映す範囲（縦横のメートル）。お店のまわりの通りや駅との位置関係が分かる程度にした。
    private static let span: CLLocationDistance = 500

    var body: some View {
        let coordinate = CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude)
        Link(destination: location.placeURL) {
            // 高さを数字で決めず、幅に合わせた横長にする（機種ごとに幅が違うため）。
            Color.clear
                .aspectRatio(2, contentMode: .fit)
                .overlay {
                    Map(
                        initialPosition: .region(
                            MKCoordinateRegion(
                                center: coordinate, latitudinalMeters: Self.span, longitudinalMeters: Self.span)
                        ),
                        interactionModes: []
                    ) {
                        Marker(name, coordinate: coordinate)
                    }
                    // 地図が押した操作を受け取ると Link が反応しないので、地図には操作させない。
                    .allowsHitTesting(false)
                }
        }
        .accessibilityLabel("\(name)の地図。「マップ」で開く")
    }
}

/// 店舗の写真。幅いっぱいの正方形で出す。
private struct ShopPhoto: View {
    let url: URL?

    var body: some View {
        // API の写真は最大 238px なので、幅いっぱい（iPhone 17 Pro で 370pt）だと約 4.7 倍に引き伸ばし、
        // 近くで見るとぼやける。それでも詳細画面では、どんな料理かが伝わることを優先した（#13。130pt と見比べて決めた）。
        // 幅を数字で決めず、画面の幅に合わせた正方形にする（機種ごとに幅が違うため）。
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                ShopPhotoImage(url: url, placeholderIconFont: .largeTitle)
            }
            .clipShape(.rect(cornerRadius: 20))
            // 店名を読み上げれば十分なので、写真は飾りとして読み上げない。
            .accessibilityHidden(true)
    }
}
