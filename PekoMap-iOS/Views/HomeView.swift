import SwiftUI

/// ホーム。開いてすぐ、今の時間に合うカードと近くのお店が見られ、少ない手間で地図の画面（検索結果）へ進む。
///
/// 課題の「検索条件入力画面」の役割（GPS の現在地・範囲の指定・任意の条件）は、ここと検索の画面で持つ。
struct HomeView: View {
    @State private var viewModel = HomeViewModel()
    /// 画面の移動の履歴。地図の画面だけを積む。店舗詳細は地図の画面の上のシートで出す。
    @State private var path: [MapRoute] = []
    /// 検索の画面を開いているか。開いているときは、ホームをぼかして、その上に重ねる。
    @State private var search: SearchRequest?
    /// 検索バーがジャンルのカードに変わる動き（と、閉じるときにカードが検索バーに戻る動き）を結びつける。
    @Namespace private var searchMorph
    /// 検索バーとカードを結びつけるか。検索バーから開いたときと、閉じるときだけ結ぶ（カードから開いたときは、
    /// 写真のカードが白いカードに変わると不自然なので、ふわっと出すだけにする）。
    @State private var isMorphingWithSearchBar = false
    /// 案内の「続ける」で OS の位置情報の確認を出しているか。答えるまでは、案内の文を消した白い画面だけにする。
    @State private var isAskingPermission = false
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                home
                    // 検索の画面の後ろでは、ホームをぼかして白っぽくする（ホームは消さずに残す）。
                    .blur(radius: search == nil ? 0 : 18)
                    .overlay {
                        Color(.systemBackground)
                            .opacity(search == nil ? 0 : 0.5)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                    }
                    .allowsHitTesting(search == nil)
                    .accessibilityHidden(search != nil || permissionKind != nil)
                if let search, let coordinate = viewModel.coordinate {
                    SearchOverlay(
                        conditions: $viewModel.conditions,
                        coordinate: coordinate,
                        initialCard: search.initialCard,
                        morph: isMorphingWithSearchBar ? searchMorph : nil,
                        close: closeSearch
                    ) { query in
                        closeSearch(animated: false)
                        path.append(MapRoute(query: query))
                    }
                    .id(search.id)
                    .zIndex(1)
                }
                // 位置情報が使えないうちは、ホームの代わりに全画面の案内を出す（ホームは中身が空になるため）。
                if let permissionKind {
                    LocationPermissionView(
                        kind: permissionKind,
                        onContinue: askPermission,
                        onOpenSettings: openSettings
                    )
                    .transition(.opacity)
                    .zIndex(2)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: MapRoute.self) { route in
                // 地図の画面で変えた条件をホームの条件に戻し、次に検索の画面を開いたときに続きから選べるようにする。
                ShopMapView(query: route.query, initialShopID: route.initialShopID) { change in
                    viewModel.conditions.apply(change)
                }
            }
            // 表示時に加えて、許可の状態が変わったとき（ダイアログの回答・設定アプリから戻った）にも呼ばれる。
            .task(id: viewModel.locationAuthorization) {
                await viewModel.updateLocationIfNeeded()
            }
            // 設定アプリから戻ってきたとき、許可が変わった通知を待たずに読み直す（待つと古い案内が少し残るため）。
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    viewModel.refreshLocationAuthorization()
                }
            }
            // 現在地が取れたときと、範囲を変えたときにカードを読み直す。スライダーを続けて動かしたときに
            // 何度も検索しないよう、少し待ってから読む（待つ間に範囲が変わると、SwiftUI が前の読み込みを止める）。
            .task(id: CardsKey(coordinate: viewModel.coordinate, range: viewModel.conditions.range)) {
                guard viewModel.coordinate != nil else { return }
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                await viewModel.loadCards()
            }
        }
    }

    private var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                content
            }
            .padding(.bottom, 24)
        }
    }

    /// 開くときと閉じるときの動き。カードが伸び縮みする動きと同じばねにそろえる。
    private var searchAnimation: Animation? {
        reduceMotion ? .easeInOut(duration: 0.2) : SearchOverlay.spring
    }

    private func openSearch(initialCard: QuickCard, morphsFromSearchBar: Bool) {
        isMorphingWithSearchBar = morphsFromSearchBar && !reduceMotion
        withAnimation(searchAnimation) {
            search = SearchRequest(initialCard: initialCard)
        }
    }

    /// 閉じるときは、開いているカードが検索バーの形に戻る。カードから開いたときも検索バーに戻すので、先に結びつけてから
    /// 次の描画で閉じる（結びつけと閉じるを同時にすると、閉じる前の形が検索バーと結ばれていないため）。
    private func closeSearch() {
        closeSearch(animated: true)
    }

    private func closeSearch(animated: Bool) {
        guard animated else {
            search = nil
            return
        }
        isMorphingWithSearchBar = !reduceMotion
        Task { @MainActor in
            await Task.yield()
            withAnimation(searchAnimation) {
                search = nil
            }
        }
    }

    // MARK: - 上の部分

    private var header: some View {
        VStack(alignment: .leading, spacing: 20) {
            Button {
                openSearch(initialCard: .range, morphsFromSearchBar: false)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "location.fill")
                        .font(.subheadline)
                        .accessibilityHidden(true)
                    Text("現在地周辺")
                        .font(.headline)
                    Text("\(viewModel.conditions.range.label) 以内")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(Color.primary)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(viewModel.coordinate == nil)
            .accessibilityHint("範囲を変えます")

            searchBar
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .background(alignment: .top) {
            // 上の部分の色。キーカラーをうすく敷く（写真が主役なので、濃くしない）。下の端を検索バーの高さの半分だけ
            // 上げ、検索バーが色の境目にまたがるようにする。
            // スクロールの中身は上の余白（ステータスバーの下）から始まるので、色だけ上に長く伸ばして、ステータスバーの後ろと
            // 下に引っぱったときの上まで同じ色にする。
            Color.key.opacity(0.18)
                .padding(.bottom, Self.searchBarHeight / 2)
                .padding(.top, -400)
        }
    }

    private static let searchBarHeight: CGFloat = 54

    private var searchBar: some View {
        Button {
            openSearch(initialCard: .genre, morphsFromSearchBar: true)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("ジャンルや範囲で探す")
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .font(.body)
            .padding(.horizontal, 20)
            .frame(minHeight: Self.searchBarHeight)
            // 検索の画面を開いている間は、検索バーの文字を消す（バーはカードに変わって上に出ている）。
            .opacity(search == nil ? 1 : 0)
            .background {
                // 白い丸の部分が、検索の画面のジャンルのカードに変わる。どちらか一方だけが画面にあるときに結びつくよう、
                // 開いている間はここから外す。
                if search == nil {
                    // 検索の画面のカード・地図の画面の条件の枠と同じ色にする。ライトでは白、ダークでは背景より一段明るい
                    // 灰色になり、ダークで背景の黒と同じ色になって見えなくなることがない。変わる先のカードとも色がそろう。
                    RoundedRectangle(cornerRadius: Self.searchBarHeight / 2)
                        .fill(Color(.secondarySystemGroupedBackground))
                        .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
                        .matchedGeometryEffect(id: SearchOverlay.morphID, in: searchMorph)
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(viewModel.coordinate == nil)
    }

    // MARK: - 位置情報の案内

    /// 全画面の案内のどれを出すか。位置情報が使えるときは nil（ホームを出す）。
    private var permissionKind: LocationPermissionView.Kind? {
        if isAskingPermission { return .asking }
        switch viewModel.locationState {
        case .needsPermission: return .intro
        case .denied: return .denied
        case .idle, .locating, .located, .unavailable: return nil
        }
    }

    private func askPermission() {
        isAskingPermission = true
        Task {
            await viewModel.requestPermission()
            withAnimation { isAskingPermission = false }
        }
    }

    private func openSettings() {
        // Apple が公開している、設定アプリの中のこのアプリの画面を開くための URL。
        if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
        }
    }

    // MARK: - 現在地の状態ごとの中身

    @ViewBuilder
    private var content: some View {
        switch viewModel.locationState {
        case .idle, .locating:
            // 現在地を取っている間も、出来上がりと同じ形の仮の枠を出す（Apple HIG「Loading」：くるくるより、
            // 何が出てくるかが分かる形の方が待ち時間を短く感じる）。取れたらそのまま中身に入れ替わり、形は変わらない。
            timeCards
            nearby
            HotPepperCreditView()
                .frame(maxWidth: .infinity)
        case .located:
            if viewModel.showsAccuracyNotice {
                accuracyNotice
            }
            timeCards
            nearby
            HotPepperCreditView()
                .frame(maxWidth: .infinity)
        case .needsPermission, .denied:
            // 全画面の案内（`LocationPermissionView`）で覆うので、ホームには何も出さない。
            EmptyView()
        case .unavailable:
            guidance(
                message: "現在地を取得できませんでした。屋外や窓の近くなど、電波の届きやすい場所でもう一度お試しください。",
                buttonTitle: "もう一度取得"
            ) {
                Task { await viewModel.fetchLocation() }
            }
        }
    }

    /// おおよその位置のときの案内。探すことはできるので画面いっぱいでは止めず、ホームの中に小さく出す。
    /// 何が困るか（お店がずれる）と、何が良くなるか（今いる場所の近くで探せる）を短く書き、その場で正確な位置を頼める
    /// ボタンを 1 つ置く。地図を広く見たい人のために ✕ で閉じられる。
    private var accuracyNotice: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "location.circle")
                    .accessibilityHidden(true)
                Text("おおよその位置で探しています")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    withAnimation(reduceMotion ? nil : .snappy) { viewModel.dismissAccuracyNotice() }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.vertical, -14)
                .padding(.trailing, -12)
                .accessibilityLabel("案内を閉じる")
            }
            Text("近くのお店が数 km ずれて出ることがあります。正確な位置を使うと、今いる場所の近くで探せます。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button {
                Task { await viewModel.requestPreciseLocation() }
            } label: {
                Text("正確な位置を使う")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 20))
        .padding(.horizontal, 20)
        .transition(.opacity)
    }

    private func guidance(message: String, buttonTitle: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(message)
            Button(buttonTitle, action: action)
                .buttonStyle(.bordered)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 20))
        .padding(.horizontal, 20)
    }

    // MARK: - いまの時間におすすめ

    private var timeCards: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("いまの時間におすすめ")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(viewModel.timeCaption)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(Array(viewModel.cards.enumerated()), id: \.element) { index, card in
                        Button {
                            viewModel.choose(card)
                            openSearch(initialCard: card == .meal ? .genre : .range, morphsFromSearchBar: false)
                        } label: {
                            TimeCardView(card: card, state: viewModel.state(of: card))
                                // 先頭のカードを大きくし、今の時間に一番合うものだと分かるようにする。
                                .frame(width: index == 0 ? 226 : 146, height: 132)
                        }
                        .buttonStyle(.plain)
                        // 検索の画面は現在地を使うので、現在地が取れるまでは押せない（仮の枠のあいだ）。
                        .disabled(viewModel.coordinate == nil)
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
        }
    }

    // MARK: - 近くの〇〇

    /// 先頭のカードを読み込んでいる間（現在地を取っている間も含む）は、お店のカードの形の仮の枠を出す。
    /// 読み終わってから見出しごと出すと、その分だけ下のクレジットが急に押し下げられるため。
    @ViewBuilder
    private var nearby: some View {
        if let lead = viewModel.leadCard {
            let query = viewModel.nearbyMapQuery
            if viewModel.state(of: lead) == .loading {
                nearbySection(title: lead.nearbyTitle, mapQuery: nil) {
                    ForEach(0..<3, id: \.self) { index in
                        HomeShopCardPlaceholder()
                            // VoiceOver で同じ「探しています」を 3 回読まないよう、1 枚目だけ読む。
                            .accessibilityHidden(index > 0)
                    }
                }
            } else if let query, !viewModel.nearbyShops.isEmpty {
                nearbySection(title: lead.nearbyTitle, mapQuery: query) {
                    ForEach(viewModel.nearbyShops) { shop in
                        Button {
                            // 押したお店のカードを出した地図の画面に進む。
                            path.append(MapRoute(query: query, initialShopID: shop.id))
                        } label: {
                            HomeShopCard(shop: shop)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// 「近くの〇〇」の見出しと、横に並ぶカード。`mapQuery` が nil のあいだ（読み込み中）は「地図で見る」を押せなくする。
    private func nearbySection(
        title: String,
        mapQuery: ShopSearchQuery?,
        @ViewBuilder cards: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    if let mapQuery {
                        path.append(MapRoute(query: mapQuery))
                    }
                } label: {
                    // 文字は色を付けず黒なので、押せることを「›」の形でも伝える。
                    HStack(spacing: 2) {
                        Text("地図で見る")
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
                .disabled(mapQuery == nil)
            }
            .padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    cards()
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// 地図の画面へ進むときに積む値。
struct MapRoute: Hashable {
    let query: ShopSearchQuery
    var initialShopID: String? = nil
}

/// 検索の画面を開くときの指定。
private struct SearchRequest {
    /// 開くたびに別の値にし、検索の画面を作り直すために使う（閉じる途中で開き直したとき、消えかけの画面を使い直して
    /// 中身が隠れたまま止まらないように）。
    let id = UUID()
    let initialCard: QuickCard
}

private struct CardsKey: Equatable {
    let coordinate: Coordinate?
    let range: SearchRange
}

/// 時間帯のカード。カードの条件で探した近くのお店の写真を使う。写真が読めないときは文字だけにする。
private struct TimeCardView: View {
    let card: HomeCard
    let state: HomeViewModel.CardState

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            switch state {
            case .loaded(let shops) where shops.first?.photo.largeURL != nil:
                ShopPhotoImage(url: shops.first?.photo.largeURL, placeholderIconFont: .title)
                    .accessibilityHidden(true)
                // 写真の上でも文字が読めるよう、下だけ暗くする。
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            case .loading:
                Color(.secondarySystemFill)
                    .shimmering()
            default:
                Color(.secondarySystemFill)
            }
            Text(card.title)
                .font(.title3.bold())
                .foregroundStyle(hasPhoto ? Color.white : Color.primary)
                .padding(14)
        }
        .clipShape(.rect(cornerRadius: 18))
        .contentShape(.rect(cornerRadius: 18))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.title)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("条件を選んで探します")
    }

    private var hasPhoto: Bool {
        if case .loaded(let shops) = state { return shops.first?.photo.largeURL != nil }
        return false
    }
}

/// 「近くの〇〇」のお店のカード。
private struct HomeShopCard: View {
    let shop: Shop

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ShopPhotoImage(url: shop.photo.largeURL, placeholderIconFont: .largeTitle)
                .frame(width: 220, height: 140)
                .clipShape(.rect(cornerRadius: 16))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(shop.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                // 分からない情報は出さないが、カードの高さはそろえる（横に並べたときに下がでこぼこしないように）。
                let lunch = ShopText.lunchPrice(shop.budget.average)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("ランチ")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(lunch ?? "¥0")
                        .font(.subheadline.weight(.semibold))
                }
                .opacity(lunch == nil ? 0 : 1)
                .accessibilityHidden(lunch == nil)
            }
            .padding(.horizontal, 4)
        }
        .frame(width: 220, alignment: .leading)
        .contentShape(.rect)
    }

    private var subtitle: String {
        [ShopText.nonEmpty(shop.genre.name), ShopText.nonEmpty(shop.stationName).map { "\($0)駅" }]
            .compactMap { $0 }
            .joined(separator: " ・ ")
    }
}

/// 「近くの〇〇」を読み込んでいる間に出す、お店のカードの形をした仮の枠（Apple HIG「Loading」）。
///
/// 読み終わったときに高さが変わらないよう、`HomeShopCard` と同じ大きさ・同じ文字の大きさで組み、文字は灰色の帯
/// （`redacted`）にする。文字の大きさの設定を変えても、本物のカードと同じだけ高くなる。
private struct HomeShopCardPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 上の時間帯のカードの仮の枠と同じ灰色にする（薄いと、流れる光も見えないため）。
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.secondarySystemFill))
                .frame(width: 220, height: 140)
            VStack(alignment: .leading, spacing: 2) {
                Text("お店の名前を読み込み中")
                    .font(.headline)
                    .lineLimit(1)
                Text("ジャンル ・ 最寄りの駅")
                    .font(.footnote)
                    .lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("ランチ").font(.caption)
                    Text("¥0").font(.subheadline.weight(.semibold))
                }
                .hidden()
            }
            .padding(.horizontal, 4)
            .redacted(reason: .placeholder)
        }
        .shimmering()
        .frame(width: 220, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("近くのお店を探しています")
    }
}
