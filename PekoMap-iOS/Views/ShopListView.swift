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
            ShopListPlaceholder()
        case .empty:
            ContentUnavailableView {
                // 3km（これ以上広げられない）のときは、場所を変える案内なので地図のピンにする。
                Label(
                    "近くにお店が見つかりません",
                    systemImage: viewModel.widerRange == nil ? "mappin.and.ellipse" : "magnifyingglass"
                )
            } description: {
                Text(viewModel.emptyMessage)
            } actions: {
                if let wider = viewModel.widerRange {
                    // 一番やりそうな次の一歩を、選ぶだけで済むようにする（Nielsen Norman Group「Error-Message Guidelines」）。
                    Button("\(wider.label) で探し直す") {
                        Task { await viewModel.searchWider() }
                    }
                    .buttonStyle(.borderedProminent)
                    // 範囲や絞り込みを自分で選び直したい人のために、検索条件画面へ戻る道も残す。
                    Button("条件を変える") { dismiss() }
                } else {
                    Button("条件を変える") { dismiss() }
                        .buttonStyle(.bordered)
                }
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
                #if DEBUG
                    // 使う人には出さない作る側の言葉なので、開発用のビルドでだけ出す。リポジトリから取って
                    // そのままビルドすると必ずこの画面になるので、何をすればいいかが分かるようにする。
                    if error == .missingAPIKey {
                        Text("開発用：Config/Secrets.xcconfig に HOTPEPPER_API_KEY を入れてください")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                #endif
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
        case .configuration, .missingAPIKey: "今はお店を検索できません"
        }
    }

    /// 「API キー」「IP アドレス」のような作る側の言葉は出さず、使う人ができることだけを書く（#32・Apple HIG「Writing」）。
    fileprivate var message: String {
        switch self {
        case .network: "通信状態のよい場所で、もう一度お試しください。"
        case .configuration, .missingAPIKey: "時間をおいて、もう一度開いてください。"
        case .server: "時間をおいて、もう一度お試しください。"
        }
    }

    fileprivate var systemImage: String {
        switch self {
        case .network: "wifi.exclamationmark"
        case .configuration, .missingAPIKey, .server: "exclamationmark.triangle"
        }
    }
}

/// 1 ページ目を読み込んでいる間に出す、一覧の行の形をした仮の枠。真ん中のくるくるだけより、何が出てくるかを
/// 先に見せられる（#32・Apple HIG「Loading」：できるだけ早く何かを表示する）。
private struct ShopListPlaceholder: View {
    /// 1 画面に収まるくらいの行数。数に意味は無い。
    private static let rowCount = 6

    var body: some View {
        List {
            Section {
                ForEach(0..<Self.rowCount, id: \.self) { _ in
                    row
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

#Preview {
    NavigationStack {
        ShopListView(query: ShopSearchQuery(latitude: 35.658, longitude: 139.7016))
    }
    .environment(ShopImageLoader())
}
