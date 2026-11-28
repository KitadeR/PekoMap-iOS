import SwiftUI

/// 検索結果画面。検索条件画面で決めた現在地と半径で検索し、お店を一覧で出す。
struct ShopListView: View {
    @State private var viewModel: ShopListViewModel
    @Environment(\.dismiss) private var dismiss

    init(query: ShopSearchQuery) {
        _viewModel = State(initialValue: ShopListViewModel(query: query))
    }

    var body: some View {
        content
            .navigationTitle("検索結果")
            // 店舗詳細への移動先（`navigationDestination(for: Shop.self)`）は、検索条件画面の NavigationStack の
            // 根元で宣言している。押して進んだ先の画面で宣言すると、SwiftUI が「もっと根元の宣言だけを使う」と
            // 警告し、行を押しても詳細画面に進まなかった（シミュレータで確認）。
            // 画面が消えたら SwiftUI が自動で止める。止めたことはエラーとして出さない（ViewModel 側で扱う）。
            .task { await viewModel.loadIfNeeded() }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading:
            ProgressView("お店を探しています…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .empty:
            ContentUnavailableView {
                Label("近くにお店が見つかりません", systemImage: "fork.knife")
            } description: {
                // 絞り込んでいるときは、条件を減らすことも案内する（範囲を広げるだけでは見つからないことがあるため）。
                Text(
                    viewModel.query.hasFilters
                        ? "検索範囲を広げるか、絞り込みの条件を減らして、もう一度探してみてください。"
                        : "検索範囲を広げて、もう一度探してみてください。"
                )
            } actions: {
                // 検索範囲と絞り込みは検索条件画面で選ぶので、そこへ戻る。
                Button(viewModel.query.hasFilters ? "条件を変える" : "検索範囲を変える") { dismiss() }
                    .buttonStyle(.bordered)
            }
        case .failed(let error):
            ContentUnavailableView {
                Label(error.title, systemImage: error.systemImage)
            } description: {
                Text(error.message)
            } actions: {
                if error.isRetryable {
                    Button("もう一度読み込む") {
                        Task { await viewModel.retry() }
                    }
                    .buttonStyle(.bordered)
                }
            }
        case .loaded(let shops, let totalCount, let more):
            List {
                Section {
                    ForEach(shops) { shop in
                        NavigationLink(value: shop) {
                            ShopRow(shop: shop)
                        }
                    }
                    moreFooter(more)
                    // 一覧の一番下に出す（#7。置き場所の決まりは無く、店を探す邪魔にならない場所にした）。
                    // 次のページがあるときも出しておき、読み込みに失敗しても表示の義務を満たせるようにする。
                    HotPepperCreditView()
                        .listRowSeparator(.hidden)
                } header: {
                    Text("\(viewModel.query.range.label) 以内に \(totalCount) 件")
                }
            }
            .listStyle(.plain)
        }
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
    /// これより大きくすると引き伸ばされてぼやける（#12 で画質を優先して決めた）。
    private static let thumbnailSize: CGFloat = 80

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
                // アクセスは課題で一覧に必ず出す項目なので、空でも行を消さず「無い」と分かるようにする（#8）。
                Text(ShopText.access(shop.mobileAccess) ?? "アクセス情報なし")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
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
    fileprivate var title: String {
        switch self {
        case .network, .server: "お店を読み込めませんでした"
        case .configuration: "お店を検索できません"
        }
    }

    fileprivate var message: String {
        switch self {
        case .network: "通信状態のよい場所で、もう一度お試しください。"
        case .configuration: "アプリの設定（API キー）に問題があります。"
        case .server: "時間をおいて、もう一度お試しください。"
        }
    }

    fileprivate var systemImage: String {
        switch self {
        case .network: "wifi.exclamationmark"
        case .configuration, .server: "exclamationmark.triangle"
        }
    }
}

#Preview {
    NavigationStack {
        ShopListView(query: ShopSearchQuery(latitude: 35.658, longitude: 139.7016))
    }
    .environment(ShopImageLoader())
}
