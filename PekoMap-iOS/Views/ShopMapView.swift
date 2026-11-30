import MapKit
import SwiftUI

/// 地図の画面（検索結果）。お店の写真のピンを地図に出し、下のカードで 1 件ずつ見る（#45）。
///
/// 画面の形は Figma「PekoMap 画面の作り直し（M3）」の「📌 地図の画面（まとめ）」で決めた。地図を主役にし、
/// 店名・アクセス・写真（課題の検索結果画面で必ず出す項目）は下のカードと一覧に出す。
struct ShopMapView: View {
    @State private var viewModel: ShopMapViewModel
    @State private var position: MapCameraPosition
    /// 今見えている地図の範囲。カードを替えたときに、縮尺を変えずに真ん中だけ動かすために持つ。
    @State private var visibleRegion: MKCoordinateRegion
    @State private var isShowingList = false
    /// 地図の縦の大きさ（pt）。お店どうしが画面の上でどれだけ離れているかを測るのに使う。
    @State private var mapHeight: Double = 0
    /// 地図・上の部品・下の部品・クレジットの、画面の上での位置（pt）。地図の安全な範囲（Apple のロゴの置き場所と
    /// 真ん中）と、カードで隠れない真ん中を決めるのに使う。どれも下の名前の座標で測る。
    @State private var mapFrame: CGRect = .zero
    @State private var topBarBottomY: Double = 0
    @State private var bottomAreaTopY: Double = 0
    @State private var attributionAnchorTopY: Double = 0
    private static let screenSpace = "ShopMapView.screen"
    @Environment(\.dismiss) private var dismiss
    @Environment(ShopImageLoader.self) private var imageLoader
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(query: ShopSearchQuery) {
        let viewModel = ShopMapViewModel(query: query)
        let region = Self.region(for: query)
        _viewModel = State(initialValue: viewModel)
        _position = State(initialValue: .region(region))
        _visibleRegion = State(initialValue: region)
    }

    var body: some View {
        // 地図を下に敷き、上の条件と下のカードをその上に重ねる。地図の中に部品を入れる（safeAreaInset）と、部品の
        // 位置を測って地図の範囲を変えるたびに部品の位置も動き、測り直しが止まらなくなった（CPU 100%）。
        // 重ねる形なら部品の位置は地図に左右されないので、測った位置から地図の範囲を一度で決められる。
        ZStack {
            map
            VStack(spacing: 0) {
                topBar
                    .onGeometryChange(for: Double.self) {
                        $0.frame(in: .named(Self.screenSpace)).maxY
                    } action: {
                        topBarBottomY = $0
                    }
                Spacer(minLength: 0)
                bottomArea
                    .onGeometryChange(for: Double.self) {
                        $0.frame(in: .named(Self.screenSpace)).minY
                    } action: {
                        bottomAreaTopY = $0
                    }
            }
        }
        // 画面の安全な範囲の大きさを測る。地図そのものを測ると、地図の範囲を変えるたびに地図の大きさも
        // 変わって測り直しが止まらなかったので、地図に左右されない透明な背景で測る。
        .background {
            Color.clear
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .named(Self.screenSpace))
                } action: {
                    mapFrame = $0
                }
        }
        .coordinateSpace(.named(Self.screenSpace))
        // 地図を画面いっぱいに出し、戻るボタンは自分で置く（Figma で決めた B1）。
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $isShowingList) { listSheet }
        // 画面が消えたら SwiftUI が自動で止める。止めたことはエラーとして出さない（ViewModel 側で扱う）。
        .task { await viewModel.loadIfNeeded() }
        .onChange(of: viewModel.selectedShopID) { _, _ in
            moveCameraToSelectedShop()
            // 近い 2 軒では見ているお店のピンを優先して大きくするので、選び直したら見せ方も決め直す。
            withAnimation(motion) { updatePinStyles() }
            Task { await viewModel.selectionDidChange() }
        }
        .onChange(of: viewModel.shops.count) { _, _ in
            // 読み込み直したときにも、ピンの見せ方を決め直す（地図を動かさなくてもピンの大きさが決まるように）。
            updatePinStyles()
        }
    }

    // MARK: - 地図とピン

    private var map: some View {
        // 地図の選択（selection）につなぐ。選んだピンは MapKit が一番手前に描くので、重なっていても隠れない
        // （ForEach の順番では手前・奥が決まらなかった）。
        // 傾けて 3D にすると、ピンの重なりの判定（画面の上の距離）とずれ、地図も読みにくくなるので、傾ける操作は
        // 入れない（11/30 るわさん）。移動・拡大縮小・回転だけにする。
        Map(position: $position, interactionModes: [.pan, .zoom, .rotate], selection: mapSelection) {
            UserAnnotation()
            ForEach(viewModel.shops) { shop in
                Annotation(shop.name, coordinate: shop.coordinate, anchor: .bottom) {
                    // 段階・大きさ・選択はピンの中で ViewModel から読む。ここで値を渡すと、MapKit が一度描いたピンを
                    // 描き直さず、拡大してもピンの形が変わらなかったため（ピン自身が変化を見張るようにする）。
                    ShopMapPin(shop: shop, viewModel: viewModel)
                        // ピンの中身は MapKit が画面とは別に描くので、上から渡した environment が届かないことがある
                        // （拡大してピンを描き直したときに、画像の読み込み役が見つからずに落ちた）。ここで渡し直す。
                        .environment(imageLoader)
                }
                // 店名はピンの中で出し分けるので、地図が付ける名前は隠す（読み上げには残る）。
                .annotationTitles(.hidden)
                .tag(shop.id)
            }
        }
        .mapControls {}
        // 地図にもとからあるお店や施設の印は、お店のピンとまぎらわしく邪魔になるので出さない（11/30 るわさん）。
        // 駅などの場所の手がかりは、地図の文字（地名・駅名）で分かる。
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        // 動かしている間も呼ばれる。ピンの大きさを指の動きに合わせてなめらかに変えるため（Rhyme の動きを参考）。
        .onMapCameraChange(frequency: .continuous) { context in
            visibleRegion = context.region
            withAnimation(motion) { updatePinStyles() }
        }
        .onGeometryChange(for: Double.self) { proxy in
            proxy.size.height
        } action: { height in
            mapHeight = height
            updatePinStyles()
        }
        // Apple のロゴ・「リーガル」は、地図の安全な範囲（safe area）のいちばん下に出る。お店が出ているときは、下は
        // 画面の安全な範囲のまま（ロゴは左下のすみ、クレジットの 2 行目の横）にする。カードの上までを範囲にすると、
        // ロゴがカードの上の地図に出て邪魔になったため（11/30 るわさん）。読み込み中・0 件・エラーのときは、その枠の上に出す。
        // safeAreaPadding ではロゴが動かなかった（11/30 シミュレータで確かめた）ので、透明な部品で安全な範囲を狭める。
        // 地図は安全な範囲の外まで自分で広がって描くので、ignoresSafeArea は付けない（付けると、ロゴが端末の
        // ホームインジケーターの上に戻ってしまった）。
        .safeAreaInset(edge: .top, spacing: 0) {
            Color.clear.frame(height: max(topBarBottomY, 0)).allowsHitTesting(false)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: max(mapFrame.height - attributionAnchorTopY, 0)).allowsHitTesting(false)
        }
    }

    private func updatePinStyles() {
        viewModel.cameraDidChange(latitudeDelta: visibleRegion.span.latitudeDelta, mapHeight: mapHeight)
    }

    /// ピンを押したときに下のカードもそのお店にする。地図の何もないところを押すと地図は選択を外そうとするが、
    /// カードは常に 1 枚見せておきたいので、外す操作は無視する。
    private var mapSelection: Binding<String?> {
        Binding(
            get: { viewModel.selectedShopID },
            set: { id in
                guard let id else { return }
                withAnimation(motion) { viewModel.selectedShopID = id }
            }
        )
    }

    private func moveCameraToSelectedShop() {
        guard let shop = viewModel.selectedShop else { return }
        // 縮尺は今のまま、真ん中だけをお店に合わせる。地図は画面の下までを「見えている範囲」として真ん中に
        // 合わせるので、カードで隠れないよう、カードの高さの半分だけお店を上に寄せる。
        var center = shop.coordinate
        if mapHeight > 0 {
            let hiddenByCards = max(min(attributionAnchorTopY, mapFrame.height) - bottomAreaTopY, 0)
            center.latitude -= hiddenByCards / 2 * visibleRegion.span.latitudeDelta / mapHeight
        }
        withAnimation(motion) {
            position = .region(MKCoordinateRegion(center: center, span: visibleRegion.span))
        }
    }

    // MARK: - 上の条件

    private var topBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.backward")
                        .font(.title3.weight(.semibold))
                        .frame(width: 50, height: 50)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel("戻る")

                conditionSummary
            }
            chips
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var conditionSummary: some View {
        Button {
            // 細かい条件は前の画面で選び直す（ホームの作り直し #47 までの間）。
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("現在地周辺・\(viewModel.query.range.label) 以内")
                        .font(.headline)
                    Text(conditionSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "pencil")
                    .font(.body.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 18)
            .frame(minHeight: 50)
            .frame(maxWidth: .infinity)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityHint("条件を変えます")
    }

    private var conditionSubtitle: String {
        let query = viewModel.query
        var parts: [String] = []
        if let genre = query.genre { parts.append(genre.name) }
        parts += ShopFeature.allCases.filter { query.features.contains($0) }.map(\.label)
        parts += DinnerBudget.allCases.filter { query.budgets.contains($0) }.map(\.label)
        return parts.isEmpty ? "条件なし" : parts.joined(separator: "・")
    }

    /// よく使う範囲・ジャンル・予算は、地図を見ながらすぐ変えられるようにチップで出す（Figma の T1）。
    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                Menu {
                    Picker("範囲", selection: rangeBinding) {
                        ForEach(SearchRange.allCases, id: \.self) { range in
                            Text(range.label).tag(range)
                        }
                    }
                } label: {
                    chipLabel("範囲 \(viewModel.query.range.label)", systemImage: "scope")
                }
                Menu {
                    Picker("ジャンル", selection: genreBinding) {
                        Text("指定しない").tag(ShopGenre?.none)
                        ForEach(ShopGenre.all) { genre in
                            Text(genre.name).tag(ShopGenre?.some(genre))
                        }
                    }
                } label: {
                    chipLabel(viewModel.query.genre?.name ?? "ジャンル", systemImage: "fork.knife")
                }
                Menu {
                    budgetMenu
                } label: {
                    chipLabel(budgetChipTitle, systemImage: "yensign")
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private var budgetMenu: some View {
        Section("夜の予算（2 つまで）") {
            ForEach(DinnerBudget.allCases, id: \.self) { budget in
                let isSelected = viewModel.query.budgets.contains(budget)
                Button {
                    Task { await viewModel.toggle(budget: budget) }
                } label: {
                    if isSelected {
                        Label(budget.label, systemImage: "checkmark")
                    } else {
                        Text(budget.label)
                    }
                }
                // API に渡せるコードの数を超える区切りは押せないようにする（3 つ目は API が黙って無視するため）。
                .disabled(!isSelected && !budget.canBeAdded(to: viewModel.query.budgets))
            }
        }
        if !viewModel.query.budgets.isEmpty {
            Button("予算を指定しない") {
                Task { await viewModel.clearBudgets() }
            }
        }
    }

    private var budgetChipTitle: String {
        let selected = DinnerBudget.allCases.filter { viewModel.query.budgets.contains($0) }
        switch selected.count {
        case 0: return "予算"
        case 1: return selected[0].label
        default: return "予算 \(selected.count) つ"
        }
    }

    private func chipLabel(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .glassEffect(.regular.interactive(), in: .capsule)
    }

    private var rangeBinding: Binding<SearchRange> {
        Binding(
            get: { viewModel.query.range },
            set: { range in Task { await viewModel.change(range: range) } }
        )
    }

    private var genreBinding: Binding<ShopGenre?> {
        Binding(
            get: { viewModel.query.genre },
            set: { genre in Task { await viewModel.change(genre: genre) } }
        )
    }

    // MARK: - 下のカード・一覧・案内

    @ViewBuilder
    private var bottomArea: some View {
        switch viewModel.list.state {
        case .loading:
            ShopMapCardPlaceholder()
                .padding(.horizontal, 36)
                .padding(.bottom, 8)
                // クレジットが無い間は、この枠のすぐ上に Apple のロゴを出す。
                .onGeometryChange(for: Double.self) {
                    $0.frame(in: .named(Self.screenSpace)).minY
                } action: {
                    attributionAnchorTopY = $0
                }
        case .empty, .failed:
            ShopSearchMessagePanel(viewModel: viewModel) { dismiss() }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .onGeometryChange(for: Double.self) {
                    $0.frame(in: .named(Self.screenSpace)).minY
                } action: {
                    attributionAnchorTopY = $0
                }
        case .loaded:
            VStack(alignment: .trailing, spacing: 10) {
                Button {
                    isShowingList = true
                } label: {
                    Label("一覧", systemImage: "list.bullet")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 6)
                        .frame(minHeight: 36)
                }
                .buttonStyle(.glass)
                .padding(.trailing, 16)
                cards
                // 地図の画面にもお店の写真と情報を出すので、クレジットを出す（#7・ご利用案内の表示の義務）。
                // 2 行目を、地図の Apple のロゴ（左下のすみ）と同じ高さにそろえる。ロゴは端末のホームインジケーターより
                // 下には出せない（MapKit が端末の余白で置く）ので、クレジットもそれより下げない。
                // 左下は Apple のロゴの場所なので、クレジットは右に寄せる。
                HotPepperCreditView(alignment: .trailing)
                    .padding(.horizontal, 16)
            }
            // お店が出ているときは、ロゴを地図の安全な範囲のいちばん下（左下のすみ）に出す。
            .onAppear { attributionAnchorTopY = .infinity }
        }
    }

    private var cards: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 12) {
                ForEach(viewModel.shops) { shop in
                    ShopMapCard(shop: shop)
                        .containerRelativeFrame(.horizontal) { width, _ in width - 48 }
                        .id(shop.id)
                }
            }
            .scrollTargetLayout()
        }
        // 横のスクロールは縦にも広がろうとするので、カードの高さに合わせる。
        .fixedSize(horizontal: false, vertical: true)
        .contentMargins(.horizontal, 24, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: selectionBinding)
        .scrollIndicators(.hidden)
        // 横のスクロールは、はみ出した部分（カードの影など）を切り取る。その切り口が、カードの下に横線のように
        // 見えていた（11/30 るわさん）。切り取らずに描く。
        .scrollClipDisabled()
        // カードを上に引くと一覧を出す（Figma の A：下のシートを引き上げると一覧）。横のスワイプとぶつからないよう、
        // 縦に大きく動かしたときだけにする。
        .simultaneousGesture(
            DragGesture(minimumDistance: 24).onEnded { value in
                let vertical = value.translation.height
                if vertical < -60, abs(vertical) > abs(value.translation.width) {
                    isShowingList = true
                }
            }
        )
    }

    private var selectionBinding: Binding<String?> {
        Binding(
            get: { viewModel.selectedShopID },
            set: { id in
                if let id { viewModel.selectedShopID = id }
            }
        )
    }

    private var listSheet: some View {
        ShopListView(viewModel: viewModel.list) { shop in
            viewModel.selectedShopID = shop.id
            isShowingList = false
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        // 半分の高さのときは、シートを開いたまま後ろの地図も動かせるようにする。
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }

    private var motion: Animation? {
        // 「動きを減らす」がオンのときは、大きさや位置を一瞬で切り替える。
        reduceMotion ? nil : .spring(duration: 0.35)
    }

    /// 最初に見せる地図の範囲。検索した範囲の円が収まるくらいにする。
    private static func region(for query: ShopSearchQuery) -> MKCoordinateRegion {
        let meters = Double(query.range.meters) * 2.6
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: query.latitude, longitude: query.longitude),
            latitudinalMeters: meters,
            longitudinalMeters: meters
        )
    }
}

extension Shop {
    /// 地図に置く位置。API の緯度経度は世界測地系で、MapKit と同じ（#19 で確かめた）。
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

// MARK: - ピン

/// 地図に置くお店のピン。拡大の度合いで、小さな写真・写真と名前・小さなカードに見せ方を変える。
/// 縁取りは付けず、見ているお店は少し大きくして前に出す（Figma の P4・Rhyme の形）。
private struct ShopMapPin: View {
    let shop: Shop
    let viewModel: ShopMapViewModel

    private var style: ShopMapViewModel.PinStyle { viewModel.pinStyle(for: shop) }
    private var isSelected: Bool { viewModel.selectedShopID == shop.id }

    var body: some View {
        if style.isHidden {
            // 大きいピンに場所を譲り、その下に入るお店。重なって大きいピンの上に出ないよう、何も描かない（一覧からは選べる）。
            Color.clear
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        } else {
            // 押したときの処理は地図の選択（Map の selection）に任せるので、ここはボタンにしない。
            Group {
                if style.showsCard {
                    cardPin
                } else {
                    photoPin
                }
            }
            .scaleEffect(isSelected ? 1.2 : 1, anchor: .bottom)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(shop.name)
            .accessibilityHint("このお店のカードを表示します")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        }
    }

    private var photoPin: some View {
        VStack(spacing: 4) {
            photo(size: style.size)
            if style.showsName || isSelected {
                Text(shop.name)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .frame(maxWidth: 110)
                    // 地図はピンを描き直すとき、前の小さい写真の幅を渡してくることがあり、名前が「…」だけになった。
                    // 名前は最大 110pt まで、地図が渡す幅に関わらず自分の幅で出す。
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .glassEffect(.regular, in: .capsule)
            }
        }
    }

    private var cardPin: some View {
        VStack(alignment: .leading, spacing: 4) {
            ShopPhotoImage(url: shop.photo.thumbnailURL, placeholderIconFont: .title3)
                .frame(width: 124, height: 76)
                .clipShape(.rect(cornerRadius: 12))
            Text(shop.name)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            Text(ShopText.lunchPrice(shop.budget.average).map { "ランチ \($0)" } ?? shop.genre.name)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: 124, alignment: .leading)
        .padding(8)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }

    private func photo(size: Double) -> some View {
        ShopPhotoImage(url: shop.photo.thumbnailURL, placeholderIconFont: .caption)
            .frame(width: size, height: size)
            // 角を大きく丸めた四角にする（Rhyme の形）。丸だと料理の写真の端が切れすぎるため。
            .clipShape(.rect(cornerRadius: size * 0.3))
            .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
    }
}

// MARK: - 下のカード

/// 下のカード。すりガラスの枠に、角の丸い写真とお店の情報を入れる（Figma の「中間」の形）。
private struct ShopMapCard: View {
    let shop: Shop

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ShopPhotoImage(url: shop.photo.largeURL, placeholderIconFont: .largeTitle)
                .frame(height: 130)
                .frame(maxWidth: .infinity)
                .clipShape(.rect(cornerRadius: 20))
                // 店名を読み上げれば十分なので、写真は飾りとして読み上げない。
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(shop.name)
                    .font(.headline)
                    .lineLimit(1)
                if let genre = ShopText.nonEmpty(shop.genre.name) {
                    Text(genre)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                // アクセスは「駅直結」だけで切れると場所が分からないので 2 行まで出す。2 行分の高さを取っておき、
                // スワイプしたときにカードの高さが変わらないようにする。
                Label(access, systemImage: "figure.walk")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
                // 分からない情報は出さない（「情報なし」は店舗詳細だけに書く、と決めた）。
                // 値段が分からないお店でも同じ高さを取っておく。カードの高さがお店ごとに違うと、横のスクロールの高さが
                // 最初に測ったカードで決まり、値段のあるカードの下が切れたため（11/30 るわさん）。
                let lunch = ShopText.lunchPrice(shop.budget.average)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("ランチ")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(lunch ?? "¥0")
                        .font(.headline)
                }
                .opacity(lunch == nil ? 0 : 1)
                .accessibilityHidden(lunch == nil)
            }
            .padding(.horizontal, 6)
            buttons
        }
        .padding(10)
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
    }

    /// 課題で一覧に必ず出す項目なので、アクセスが空でも「無い」と分かるようにする（#8）。
    private var access: String {
        ShopText.access(shop.mobileAccess) ?? "アクセス情報なし"
    }

    /// ボタンの文字の部分の高さ。ガラスのボタンは上下に余白を足すので、ボタン全体は 44pt 以上のまま
    /// 低くできる（押しやすさを保ったまま、お店の情報に場所を回すため）。
    private static let buttonLabelHeight: CGFloat = 32

    /// 「詳しく」と「ホットペッパーで見る」を 1 対 2 にする（Figma の V2）。開く先が分かるよう、記号ではなく文字にする。
    private var buttons: some View {
        HStack(spacing: 8) {
            NavigationLink(value: shop) {
                Text("詳しく")
                    .padding(.horizontal, 10)
                    .frame(minHeight: Self.buttonLabelHeight)
            }
            .buttonStyle(.glass)
            // 「ホットペッパーで見る」を省略せずに出すため、こちらは文字の幅だけにする。
            .fixedSize()
            if let url = shop.pageURL {
                // ロゴは使わず、文字で開く先を書く（リクルート WEB サービス利用規約：ロゴはクレジットとしてだけ使える）。
                Link(destination: url) {
                    Text("ホットペッパーで見る")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: Self.buttonLabelHeight)
                }
                .buttonStyle(.glassProminent)
                .tint(.red)
            }
        }
        .font(.subheadline.weight(.semibold))
    }
}

/// 1 ページ目を読み込んでいる間に出す、カードの形をした仮の枠（#32・Apple HIG「Loading」）。
private struct ShopMapCardPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RoundedRectangle(cornerRadius: 20).fill(.quaternary).frame(height: 130)
            Capsule().fill(.quaternary).frame(maxWidth: 200).frame(height: 14)
            Capsule().fill(.quaternary).frame(maxWidth: 140).frame(height: 12)
            Capsule().fill(.quaternary).frame(height: 44)
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("お店を探しています")
    }
}

// MARK: - 0 件・エラーの案内

/// 0 件・読み込めなかったときの案内。#32 で決めた中身を、地図の上のすりガラスの枠に出す。
private struct ShopSearchMessagePanel: View {
    let viewModel: ShopMapViewModel
    let onChangeConditions: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            switch viewModel.list.state {
            case .empty:
                Label(
                    "近くにお店が見つかりません",
                    systemImage: viewModel.list.widerRange == nil ? "mappin.and.ellipse" : "magnifyingglass"
                )
                .font(.headline)
                Text(viewModel.list.emptyMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let wider = viewModel.list.widerRange {
                    // 一番やりそうな次の一歩を、選ぶだけで済むようにする（Nielsen Norman Group「Error-Message Guidelines」）。
                    Button("\(wider.label) で探し直す") {
                        Task { await viewModel.searchWider() }
                    }
                    .buttonStyle(.glassProminent)
                }
                Button("条件を変える", action: onChangeConditions)
                    .buttonStyle(.glass)
            case .failed(let error):
                Label(error.title, systemImage: error.systemImage)
                    .font(.headline)
                Text(error.message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if error.isRetryable {
                    Button("もう一度読み込む") {
                        Task { await viewModel.retry() }
                    }
                    .buttonStyle(.glass)
                }
                #if DEBUG
                    // 使う人には出さない作る側の言葉なので、開発用のビルドでだけ出す。
                    if error == .missingAPIKey {
                        Text("開発用：Config/Secrets.xcconfig に HOTPEPPER_API_KEY を入れてください")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                #endif
            case .loading, .loaded:
                EmptyView()
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(20)
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
    }
}

#Preview {
    NavigationStack {
        ShopMapView(query: ShopSearchQuery(latitude: 35.658, longitude: 139.7016))
    }
    .environment(ShopImageLoader())
}
