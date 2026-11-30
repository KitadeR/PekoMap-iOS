import SwiftUI

/// 検索条件画面。現在地を取得し、検索半径を選んで地図の画面（検索結果）へ進む。
struct SearchConditionView: View {
    @State private var viewModel = SearchConditionViewModel()
    /// 画面の移動の履歴。検索条件 → 検索結果（`ShopSearchQuery`）→ 店舗詳細（`Shop`）の順に積む。
    /// 検索結果への移動を `navigationDestination(item:)`、詳細への移動を `NavigationLink(value:)` と
    /// 別々の仕組みで行うと、詳細に進んだときに検索条件画面まで戻ってしまった（シミュレータで確認）。
    /// そのため、どちらも値を積む同じ仕組みにそろえる。
    @State private var path = NavigationPath()
    /// 「もっと細かく」を開いているか。毎回は使わない条件なので、最初は閉じておき画面をすっきりさせる（#37 で決めた）。
    @State private var isShowingMoreFilters = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Section("現在地") {
                    locationContent
                }
                Section("検索範囲") {
                    Picker("検索範囲", selection: $viewModel.range) {
                        ForEach(SearchRange.allCases, id: \.self) { range in
                            Text(range.label).tag(range)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                filterSections
            }
            // 「もっと細かく」を開くとボタンが画面の下に隠れ、スクロールしないと押せなかった（#37 で気づいた）。
            // 店舗詳細の「ホットペッパーグルメで見る」と同じく、画面の下に固定する（#32）。
            .safeAreaInset(edge: .bottom) {
                searchButton
            }
            .navigationTitle("お店を探す")
            .navigationDestination(for: ShopSearchQuery.self) { query in
                ShopMapView(query: query)
            }
            // 地図の画面のカードの「詳しく」を押したときの移動先。SwiftUI は NavigationStack の根元に近い宣言を
            // 使うので、地図の画面の中ではなくここで宣言する。
            .navigationDestination(for: Shop.self) { shop in
                ShopDetailView(shop: shop)
            }
            .navigationDestination(for: SearchConditionRoute.self) { route in
                switch route {
                case .genrePicker:
                    ShopGenrePickerView(selection: $viewModel.genre)
                }
            }
            // 表示時に加えて、許可の状態が変わったとき（ダイアログの回答・設定アプリから戻った）にも呼ばれる。
            .task(id: viewModel.locationAuthorization) {
                await viewModel.updateLocationIfNeeded()
            }
        }
    }

    /// 絞り込みは 2 段にする。「何を食べたいか」はその場で決まっていることが多いのでジャンルはいつも見せ、
    /// 毎回は使わない特徴は「もっと細かく」の中に入れる（#37 で Figma の案を見比べて決めた）。
    @ViewBuilder
    private var filterSections: some View {
        Section("絞り込み（任意）") {
            // 押すと別の画面に進んで 1 つ選ぶ。17 種類あり、横に並べると全部見えないため。
            // 移動はほかの画面と同じく値を積む仕組みにそろえる（`path` のコメントを参照）。
            NavigationLink(value: SearchConditionRoute.genrePicker) {
                LabeledContent("ジャンル", value: viewModel.genre?.name ?? "指定しない")
            }
            Button {
                withAnimation { isShowingMoreFilters.toggle() }
            } label: {
                moreFiltersLabel
            }
        }
        if isShowingMoreFilters {
            ForEach(ShopFeature.Group.allCases, id: \.self) { group in
                Section(group.title) {
                    ForEach(ShopFeature.features(in: group), id: \.self) { feature in
                        Toggle(feature.label, isOn: featureBinding(feature))
                    }
                }
            }
        }
    }

    private var searchButton: some View {
        Button {
            if let query = viewModel.searchQuery {
                path.append(query)
            }
        } label: {
            Text("この条件で探す")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(viewModel.searchQuery == nil)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var moreFiltersLabel: some View {
        HStack {
            // ボタンの中では `.primary`・`.secondary` もボタンの色（青）を元にした色になったので、
            // 上の「ジャンル」の行とそろえるため、文字の色はシステムの色をそのまま指定する（シミュレータで確認）。
            Text("もっと細かく")
                .foregroundStyle(Color.primary)
            Spacer()
            // 閉じていると選んだ条件が見えず、かかっていることを忘れやすいので、選んだ数を出しておく。
            if !viewModel.features.isEmpty {
                Text("\(viewModel.features.count) 件")
                    .foregroundStyle(Color.secondary)
            }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .rotationEffect(.degrees(isShowingMoreFilters ? 90 : 0))
                .accessibilityHidden(true)
        }
        .accessibilityValue(isShowingMoreFilters ? "開いています" : "閉じています")
    }

    private func featureBinding(_ feature: ShopFeature) -> Binding<Bool> {
        Binding(
            get: { viewModel.isSelected(feature) },
            set: { viewModel.setFeature(feature, isSelected: $0) }
        )
    }

    @ViewBuilder
    private var locationContent: some View {
        switch viewModel.locationState {
        case .idle, .locating:
            HStack(spacing: 12) {
                ProgressView()
                Text("現在地を取得しています…")
            }
        case .located:
            Label("現在地を取得しました", systemImage: "location.fill")
        case .denied:
            VStack(alignment: .leading, spacing: 12) {
                // 端末全体の位置情報サービスがオフの場合も「拒否」になるので、両方の確認先を書く。
                Text("位置情報を使えないため、近くのお店を探せません。設定アプリで、位置情報サービスがオンになっているか、PekoMap の位置情報の許可を確認してください。")
                Button("設定を開く") {
                    // Apple が公開している、このアプリの設定画面を開くための URL。
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
                .buttonStyle(.bordered)
            }
            .padding(.vertical, 4)
        case .unavailable:
            VStack(alignment: .leading, spacing: 12) {
                Text("現在地を取得できませんでした。屋外や窓の近くなど、電波の届きやすい場所でもう一度お試しください。")
                Button("もう一度取得") {
                    Task { await viewModel.fetchLocation() }
                }
                .buttonStyle(.bordered)
            }
            .padding(.vertical, 4)
        }
    }
}

/// 検索条件画面から進む、検索結果と店舗詳細以外の画面。
private enum SearchConditionRoute: Hashable {
    case genrePicker
}

#Preview {
    SearchConditionView()
        .environment(ShopImageLoader())
}
