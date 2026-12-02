import SwiftUI

/// 検索結果の一覧。地図の画面の「一覧」から、下のシートで出す。
///
/// お店の読み込みは地図の画面と同じ `ShopListViewModel` を使う。別に読み込むと、地図と一覧で違うお店が
/// 並んだり、同じ検索を 2 回したりするため。お店を押すと、地図の画面でそのお店のカードを出す。
struct ShopListView: View {
    let viewModel: ShopListViewModel
    /// 開いたときに見えるところまでスクロールしておくお店（地図の画面で今見ているお店）。
    let selectedShopID: String?
    /// お店を押したとき。地図の画面で、そのお店を選んでシートを閉じる。
    let onSelect: (Shop) -> Void

    var body: some View {
        content
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading:
            ShopListPlaceholder()
        case .empty, .failed:
            // 地図の画面の下に同じ案内が出ているので、一覧では短く出す。
            ContentUnavailableView("お店がありません", systemImage: "fork.knife")
        case .loaded(let shops, _, let more):
            ScrollViewReader { proxy in
                list(shops: shops, more: more)
                    // お店を押すとシートを閉じるので、一覧は作り直されて毎回一番上から始まってしまう。
                    // 地図の画面で見ているお店（一覧で押したお店や、カードをスワイプして移ったお店）の行を
                    // 真ん中に出して開き、見ていたところの続きから選べるようにする。
                    .onAppear {
                        if let selectedShopID {
                            proxy.scrollTo(selectedShopID, anchor: .center)
                        }
                    }
            }
        }
    }

    private func list(shops: [Shop], more: ShopListViewModel.MoreState) -> some View {
        List {
            // 地図の画面のチップの下と同じ案内。一覧を開いたときにも、並びが変わらない理由が分かるようにする。
            if let message = viewModel.lunchNoticeMessage {
                Button {
                    viewModel.dismissLunchNotice()
                } label: {
                    Label(message, systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("案内を閉じます")
                .listRowSeparator(.hidden)
            }
            ForEach(shops) { shop in
                Button {
                    onSelect(shop)
                } label: {
                    ShopRow(shop: shop)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("地図でこのお店を表示します")
            }
            moreFooter(more)
            // ご利用案内で表示が義務づけられているクレジット。一覧の一番下に出す（置き場所の決まりは無く、
            // 店を探す邪魔にならない場所にした）。
            // 次のページがあるときも出しておき、読み込みに失敗しても表示の義務を満たせるようにする。
            HotPepperCreditView()
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
    }

    @ViewBuilder
    private func moreFooter(_ more: ShopListViewModel.MoreState) -> some View {
        switch more {
        case .available, .loading:
            // List は見える行だけを作るので、この行が作られた＝一番下までスクロールした、になる。
            // そのときに次のページを読む。読み込み中に何度呼ばれても ViewModel が重ねて読まない。
            ProgressView()
                .frame(maxWidth: .infinity)
                .listRowSeparator(.hidden)
                .task { await viewModel.loadNextPage() }
        case .failed(let error):
            VStack(spacing: 12) {
                Text("続きを読み込めませんでした。\(error.message)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if error.isRetryable {
                    Button("もう一度読み込む") {
                        Task { await viewModel.loadNextPage() }
                    }
                    .buttonStyle(.bordered)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .listRowSeparator(.hidden)
        case .finished:
            EmptyView()
        }
    }
}

/// 検索結果の 1 行。
private struct ShopRow: View {
    let shop: Shop

    /// 写真の一辺。API の写真は最大でも 238px で、iPhone は 1pt を 3px で描くため、
    /// これより大きくすると引き伸ばされてぼやける（写真の大きさより画質を優先した）。
    /// 読み込み中の仮の枠（`ShopListPlaceholder`）も同じ大きさにするので、このファイルの中から使えるようにしている。
    static let thumbnailSize: CGFloat = 80

    var body: some View {
        HStack(spacing: 12) {
            thumbnail
            VStack(alignment: .leading, spacing: 2) {
                Text(shop.name)
                    .font(.headline)
                    .lineLimit(2)
                // ジャンル名が空の店もあるので、空なら行ごと出さない（空の行で高さがずれないように）。
                if !shop.genre.name.isEmpty {
                    Text(shop.genre.name)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                // アクセスは課題で一覧に必ず出す項目なので、空でも行を消さず「無い」と分かるようにする。
                Text(ShopText.access(shop.mobileAccess) ?? "アクセス情報なし")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                // その場で決めるときに一番気になるのが値段なので、分かるときだけ足す（分からない店は行ごと出さない）。
                // 地図の「予算」で選んだ条件が効いているかも、ここで確かめられる。
                if let budget = ShopText.budgetLine(of: shop) {
                    Text(budget)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var thumbnail: some View {
        ShopPhotoImage(url: shop.photo.thumbnailURL, placeholderIconFont: .title2)
            .frame(width: Self.thumbnailSize, height: Self.thumbnailSize)
            .clipShape(.rect(cornerRadius: 10))
            // 店名を読み上げれば十分なので、写真は飾りとして読み上げない。
            .accessibilityHidden(true)
    }
}

extension ShopListViewModel.LoadError {
    var title: String {
        switch self {
        case .network, .server: "お店を読み込めませんでした"
        case .configuration, .missingAPIKey: "今はお店を検索できません"
        }
    }

    /// 「API キー」「IP アドレス」のような作る側の言葉は出さず、使う人ができることだけを書く（Apple HIG「Writing」）。
    var message: String {
        switch self {
        case .network: "通信状態のよい場所で、もう一度お試しください。"
        case .configuration, .missingAPIKey: "時間をおいて、もう一度開いてください。"
        case .server: "時間をおいて、もう一度お試しください。"
        }
    }

    var systemImage: String {
        switch self {
        case .network: "wifi.exclamationmark"
        case .configuration, .missingAPIKey, .server: "exclamationmark.triangle"
        }
    }
}

/// 1 ページ目を読み込んでいる間に出す、一覧の行の形をした仮の枠。真ん中のくるくるだけより、何が出てくるかを
/// 先に見せられる（Apple HIG「Loading」：できるだけ早く何かを表示する）。
private struct ShopListPlaceholder: View {
    /// 1 画面に収まるくらいの行数。数に意味は無い。
    private static let rowCount = 6

    var body: some View {
        List {
            Section {
                ForEach(0..<Self.rowCount, id: \.self) { _ in
                    row
                        .shimmering()
                }
            } header: {
                Capsule()
                    .fill(.quaternary)
                    .frame(width: 140, height: 12)
            }
        }
        .listStyle(.plain)
        .scrollDisabled(true)
        // 灰色の枠そのものに意味は無いので、ひとまとめにして「お店を探しています」と読み上げる。
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("お店を探しています")
    }

    private var row: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 10)
                .fill(.quaternary)
                .frame(width: ShopRow.thumbnailSize, height: ShopRow.thumbnailSize)
            // 店名・ジャンル・アクセスの 3 行に見立てる。幅は画面の幅に合わせて伸び縮みさせる。
            VStack(alignment: .leading, spacing: 8) {
                Capsule().fill(.quaternary).frame(maxWidth: .infinity).frame(height: 14)
                Capsule().fill(.quaternary).frame(maxWidth: 120).frame(height: 12)
                Capsule().fill(.quaternary).frame(maxWidth: 180).frame(height: 10)
            }
        }
        .padding(.vertical, 4)
    }
}
