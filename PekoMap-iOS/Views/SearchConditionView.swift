import SwiftUI

/// 検索条件画面。現在地を取得し、検索半径を選んで検索結果画面へ進む。
struct SearchConditionView: View {
    @State private var viewModel = SearchConditionViewModel()
    /// 検索ボタンで決まった条件。値が入ると検索結果画面へ移る。
    @State private var submittedQuery: ShopSearchQuery?
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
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
                Section {
                    Button {
                        submittedQuery = viewModel.searchQuery
                    } label: {
                        Text("この条件で探す")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(viewModel.searchQuery == nil)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            .navigationTitle("お店を探す")
            .navigationDestination(item: $submittedQuery) { query in
                ShopListPlaceholderView(query: query)
            }
            // 表示時に加えて、許可の状態が変わったとき（ダイアログの回答・設定アプリから戻った）にも呼ばれる。
            .task(id: viewModel.locationAuthorization) {
                await viewModel.updateLocationIfNeeded()
            }
        }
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

#Preview {
    SearchConditionView()
}
