import MapKit
import SwiftUI

/// 地図の画面（検索結果）。お店の写真のピンを地図に出し、下のカードで 1 件ずつ見る（#45）。
///
/// 近くのどこにお店があるかを一目で分かるよう、地図を主役にする。店名・アクセス・写真（課題の検索結果画面で
/// 必ず出す項目）は、下のカードと一覧に出す。
struct ShopMapView: View {
    @State private var viewModel: ShopMapViewModel
    @State private var position: MapCameraPosition
    /// 今見えている地図の範囲。縮尺からピンの大きさを決めるのに使う。
    @State private var visibleRegion: MKCoordinateRegion
    @State private var isShowingList = false
    /// 上の条件の枠の高さ。戻るボタンの丸の大きさに使う。
    @State private var conditionSummaryHeight = CircleGlassButtonStyle.minimumDiameter
    /// 地図の上の点と緯度経度を変換する。ピンを画面のどの高さに置くかから、地図の真ん中を決めるのに使う。
    @State private var mapProxy: MapProxy?
    /// 今のカメラ。地図を動かすときに、高さ（縮尺）と向きを変えないために持つ。
    @State private var currentCamera: MapCamera?
    /// カメラの真ん中が画面に出ている高さ（画面全体の座標）と、緯度 1 度あたりの pt（`measureMapScale`）。
    @State private var cameraCenterGlobalY: Double?
    @State private var pointsPerLatitudeDegree: Double?
    /// 詳細のシートで見ているお店。nil ならシートを閉じている。
    @State private var detailShop: Shop?
    /// カードから詳細のシートへ広がる動き（zoom）で、どのカードから広げるかを結びつける。
    @Namespace private var detailTransition
    /// 地図の縦の大きさ（pt）。お店どうしが画面の上でどれだけ離れているかを測るのに使う。
    @State private var mapHeight: Double = 0
    /// 地図・上の部品・下の部品・クレジットの、画面の上での位置（pt）。地図の安全な範囲（Apple のロゴの置き場所と
    /// 真ん中）と、カードで隠れない真ん中を決めるのに使う。どれも下の名前の座標で測る。
    @State private var mapFrame: CGRect = .zero
    /// 同じ範囲を画面全体の座標で測ったもの。地図の点の変換（global）と合わせるのに使う。
    @State private var mapFrameInGlobal: CGRect = .zero
    @State private var topBarBottomY: Double = 0
    @State private var bottomAreaTopY: Double = 0
    @State private var attributionAnchorTopY: Double = 0
    private static let screenSpace = "ShopMapView.screen"
    /// 詳細の半分の高さのシートの上の端が、画面のどのあたりに来るか（上からの割合）。Apple HIG「Sheets」では
    /// 半分の高さ（medium）は「上まで広げた高さのおよそ半分」なので、画面の半分とみなす。
    private static let detailSheetTopRatio = 0.5
    /// 地図の画面の上で開いた検索の画面で選んでいる条件。nil なら閉じている。開くたびに今の地図の条件から作り、
    /// 「この条件で探す」を押すまでは地図の結果もホームの条件も変えない（× で閉じたら、今の結果のまま地図に戻る）。
    @State private var searchDraft: SearchConditions?
    /// 検索の画面を開いた回数。開くたびに検索の画面を作り直すために使う。
    @State private var searchSessionID = 0
    /// 上の条件の枠が、検索の画面のカードに広がる動き（と、閉じるときに枠に戻る動き）を結びつける。
    @Namespace private var searchMorph
    @Environment(\.dismiss) private var dismiss
    @Environment(ShopImageLoader.self) private var imageLoader
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - initialShopID: 最初に下のカードで見せるお店。ホームの「近くの〇〇」で押したお店を出すのに使う。
    ///   - onConditionChange: 上のチップや「〇km で探し直す」で条件を変えたときに呼ぶ（ホームの条件に戻すため）。
    init(
        query: ShopSearchQuery, initialShopID: String? = nil,
        onConditionChange: ((MapConditionChange) -> Void)? = nil
    ) {
        let viewModel = ShopMapViewModel(
            query: query, initialShopID: initialShopID, onConditionChange: onConditionChange)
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
            ZStack {
                MapReader { proxy in
                    map
                        .onAppear { mapProxy = proxy }
                }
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
            // 検索の画面の後ろでは、ホームから開いたときと同じように地図をぼかして白っぽくする。地図は消さずに残し、
            // 閉じたらどこに戻るかが分かるようにする。
            .blur(radius: searchDraft == nil ? 0 : 18)
            .overlay {
                Color(.systemBackground)
                    .opacity(searchDraft == nil ? 0 : 0.5)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
            .allowsHitTesting(searchDraft == nil)
            .accessibilityHidden(searchDraft != nil)
            if searchDraft != nil {
                searchOverlay
                    // 開くたびに別の画面として作る。閉じる動きの途中で開き直すと、SwiftUI は消えかけの画面をそのまま
                    // 使い直し、中身を隠したまま（`isRevealed` が false）で止まって、白い箱しか出なくなったため。
                    .id(searchSessionID)
                    .zIndex(1)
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
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .global)
                } action: {
                    mapFrameInGlobal = $0
                }
        }
        .coordinateSpace(.named(Self.screenSpace))
        // 地図を画面いっぱいに出すため、ナビゲーションバーは隠し、戻るボタンは自分で置く。
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $isShowingList) { listSheet }
        // 閉じたら、お店のピンをカードの上に戻す。閉じる動きの途中で地図を動かしても効かなかったので、閉じ終わってから動かす。
        .sheet(item: $detailShop, onDismiss: moveCameraToSelectedShop) { shop in detailSheet(shop) }
        // 画面が消えたら SwiftUI が自動で止める。止めたことはエラーとして出さない（ViewModel 側で扱う）。
        .task { await viewModel.loadIfNeeded() }
        .onChange(of: viewModel.selectedShopID) { _, _ in
            moveCameraToSelectedShop()
            // 近い 2 軒では見ているお店のピンを優先して大きくするので、選び直したら見せ方も決め直す。
            withAnimation(motion) { updatePinStyles() }
            Task { await viewModel.selectionDidChange() }
        }
        // 詳細を開いたら、お店のピンがシートの上の見える範囲に来るように動かす。半分の高さのシートで、お店の場所を
        // 地図で見たまま情報を読めるようにするため。
        .onChange(of: detailShop?.id) { _, id in
            if id != nil { moveCameraToSelectedShop() }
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
        // 入れない。移動・拡大縮小・回転だけにする。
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
        // 地図にもとからあるお店や施設の印は、お店のピンとまぎらわしいので出さない。
        // 駅などの場所の手がかりは、地図の文字（地名・駅名）で分かる。
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        // 動かしている間も呼ばれる。ピンの大きさを指の動きに合わせてなめらかに変えるため。
        .onMapCameraChange(frequency: .continuous) { context in
            visibleRegion = context.region
            currentCamera = context.camera
            measureMapScale(camera: context.camera)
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
        // ロゴがカードの上の地図に出て、お店のピンを見る邪魔になるため。読み込み中・0 件・エラーのときは、その枠の上に出す。
        // safeAreaPadding ではロゴの位置が変わらなかったので、透明な部品で安全な範囲を狭める。
        // 地図は安全な範囲の外まで自分で広がって描くので、ignoresSafeArea は付けない（付けると、ロゴが端末の
        // ホームインジケーターの上に戻ってしまった）。
        .safeAreaInset(edge: .top, spacing: 0) {
            Color.clear.frame(height: max(topBarBottomY, 0)).allowsHitTesting(false)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: max(mapFrame.height - attributionAnchorTopY, 0)).allowsHitTesting(false)
        }
    }

    /// カメラの真ん中が画面に出ている高さと、緯度 1 度が何 pt か を測っておく。詳細のシートを出している間は地図の点の
    /// 変換ができなかったので、地図が動くたびに測っておき、地図を動かすときはこの値を使う。
    /// 緯度の向きを画面の縦とみなすので、地図を回しているときは少しずれる（回転は使う人がしたときだけ）。
    private func measureMapScale(camera: MapCamera) {
        guard let proxy = mapProxy else { return }
        let center = camera.centerCoordinate
        let north = CLLocationCoordinate2D(latitude: center.latitude + 0.001, longitude: center.longitude)
        guard let centerPoint = proxy.convert(center, to: .global), let northPoint = proxy.convert(north, to: .global)
        else { return }
        cameraCenterGlobalY = centerPoint.y
        pointsPerLatitudeDegree = (centerPoint.y - northPoint.y) / 0.001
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
        // 縮尺は今のまま、お店のピンが「上の条件」と「下で隠れるところ」の間の真ん中に来るように地図を動かす。
        // 隠すのは、ふだんは下のカード、詳細を開いているときは半分の高さのシート（シートは地図の安全な範囲を
        // 変えないので、ここで高さを見積もる）。
        let coveredTopY = detailShop == nil ? bottomAreaTopY : mapFrame.height * Self.detailSheetTopRatio
        let targetY = (topBarBottomY + coveredTopY) / 2
        // 緯度経度の範囲（region）で渡すと、MapKit がその範囲を画面の安全な範囲に合わせ直して縮尺と真ん中が変わり、
        // ピンがカードの後ろに隠れることがあった。そこで、今のカメラの高さ・向きのまま、真ん中の座標だけを動かす。
        // カメラの真ん中が画面に出ている高さと縮尺（`measureMapScale`）から、お店が targetY に来る真ん中を決める。
        // 地図の点は画面全体の座標（global）で測っているので、ピンを置きたい高さも画面全体の座標に直す。
        let targetGlobalY = targetY + mapFrameInGlobal.minY
        guard let camera = currentCamera, let centerY = cameraCenterGlobalY, let scale = pointsPerLatitudeDegree,
            scale > 0
        else {
            // 地図がまだ描かれていないときは、お店を真ん中にするだけにする。
            withAnimation(motion) {
                position = .region(MKCoordinateRegion(center: shop.coordinate, span: visibleRegion.span))
            }
            return
        }
        // 画面の下ほど緯度が小さい。お店を真ん中より (targetY - 真ん中) だけ下に出すには、真ん中をその分北にする。
        var center = shop.coordinate
        center.latitude += (targetGlobalY - centerY) / scale
        withAnimation(motion) {
            position = .camera(
                MapCamera(centerCoordinate: center, distance: camera.distance, heading: camera.heading, pitch: 0))
        }
    }

    // MARK: - 上の条件

    /// 上の部品の高さ。戻るボタンと条件の枠を同じ高さにそろえる（押せる大きさの 44pt 以上は保つ）。
    private static let topControlHeight: CGFloat = 44

    private var topBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.backward")
                }
                .buttonStyle(CircleGlassButtonStyle(diameter: conditionSummaryHeight))
                .accessibilityLabel("戻る")

                conditionSummary
                    // 戻るボタンを、この枠と同じ高さの丸にするために測る。
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        conditionSummaryHeight = $0
                    }
            }
            chips
            if let message = viewModel.list.lunchNoticeMessage {
                lunchNotice(message)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .animation(motion, value: viewModel.list.lunchNoticeMessage)
    }

    /// ランチの予算に合うと分かるお店が 1 軒も無いときの案内。並びが選ぶ前と同じになり、チップが効いていないように
    /// 見えるのを防ぐ。ふだんは一覧を開かずに地図を見るので、チップのすぐ下に出す。状態の説明なので出したままにし
    /// （一瞬で消えると見落とし、あとで理由が分からないため）、地図を広く見たい人はタップで閉じられる。
    private func lunchNotice(_ message: String) -> some View {
        Button {
            withAnimation(motion) { viewModel.list.dismissLunchNotice() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                    .accessibilityHidden(true)
                Text(message)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .font(.caption)
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .glassEffect(.regular, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityHint("案内を閉じます")
        .transition(.opacity)
    }

    private var conditionSummary: some View {
        Button {
            openSearch()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text("現在地周辺・\(viewModel.query.range.label) 以内")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(conditionSubtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "pencil")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .frame(minHeight: Self.topControlHeight)
            .frame(maxWidth: .infinity)
            // 検索の画面を開いている間は、枠はカードに変わって出ているので、文字だけ隠す。
            .opacity(searchDraft == nil ? 1 : 0)
            .background {
                // この枠が、検索の画面のカードに変わる。ホームの検索バーと同じく、枠はカードと同じ色の不透明な白にする。
                // 透けるガラスの枠だと、開くときは「ガラスが消えて白い箱が出る」、閉じるときは「白い箱がガラスに変わる」と
                // 色の違う 2 つが入れ替わって見え、同じ箱が広がる・縮むようには見えなかったため。
                // どちらか一方だけが画面にあるときに結びつくよう、開いている間は外す。
                if searchDraft == nil {
                    Capsule()
                        .fill(Color(.secondarySystemGroupedBackground))
                        .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
                        .matchedGeometryEffect(id: SearchOverlay.morphID, in: searchMorph)
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityHint("条件を変えます")
    }

    // MARK: - 検索の画面（地図の上に重ねる）

    /// 条件を直すときは、ホームに戻らずにこの画面の上で検索の画面を開く。地図で結果を見ながら条件を変えたい人が、
    /// 画面を行き来せずに済むようにするため。部品はホームの検索の画面と同じものを使う。
    private var searchOverlay: some View {
        SearchOverlay(
            conditions: Binding(
                get: { searchDraft ?? SearchConditions(viewModel.query) },
                set: { searchDraft = $0 }
            ),
            coordinate: Coordinate(latitude: viewModel.query.latitude, longitude: viewModel.query.longitude),
            // どの条件を直したいかは人によって違うので、全部閉じた状態で開き、今の条件を一覧で見せる。
            initialCard: nil,
            morph: reduceMotion ? nil : searchMorph,
            close: closeSearch
        ) { _ in
            guard let conditions = searchDraft else { return }
            // 探すときは、地図の結果がすぐ入れ替わるので、カードを枠に戻す動きは見せずに閉じる（ホームと同じ）。
            searchDraft = nil
            Task { await viewModel.search(with: conditions) }
        }
    }

    private var searchAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : SearchOverlay.spring
    }

    private func openSearch() {
        searchSessionID += 1
        withAnimation(searchAnimation) {
            searchDraft = SearchConditions(viewModel.query)
        }
    }

    private func closeSearch() {
        withAnimation(searchAnimation) {
            searchDraft = nil
        }
    }

    private var conditionSubtitle: String {
        let query = viewModel.query
        var parts: [String] = []
        parts += ShopGenre.all.filter { query.genres.contains($0) }.map(\.name)
        parts += ShopFeature.allCases.filter { query.features.contains($0) }.map(\.label)
        if let lunch = query.lunchBudget {
            parts.append(lunch.summaryLabel)
        }
        parts += DinnerBudget.allCases.filter { query.budgets.contains($0) }.map(\.summaryLabel)
        return parts.isEmpty ? "条件なし" : parts.joined(separator: "・")
    }

    /// よく使う範囲・ジャンル・予算は、地図を見ながらすぐ変えられるようにチップで出す。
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
                    genreMenu
                } label: {
                    chipLabel(genreChipTitle, systemImage: "fork.knife")
                }
                // 予算はランチか夜のどちらか一方なので、チップは 1 つにして、メニューの中で選ぶ（`SearchConditions.select(lunch:)`）。
                Menu {
                    budgetMenu
                } label: {
                    chipLabel(budgetChipTitle, systemImage: "yensign")
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        // iOS 26 の横のスクロールは、端にぼかしの帯（スクロールの端の効果）を描く。地図の上では、チップの後ろに四角い
        // 背景があるように見えたので出さない。チップのガラスの影が切れないよう、はみ出した部分も切り取らない。
        .scrollEdgeEffectHidden(true, for: .all)
        .scrollClipDisabled()
    }

    @ViewBuilder
    private var budgetMenu: some View {
        Section("ランチ（いくらまで）") {
            ForEach(LunchBudget.allCases, id: \.self) { budget in
                Button {
                    Task { await viewModel.select(lunchBudget: budget) }
                } label: {
                    if viewModel.query.lunchBudget == budget {
                        Label(budget.label, systemImage: "checkmark")
                    } else {
                        Text(budget.label)
                    }
                }
            }
        }
        Section("ディナー（2 つまで）") {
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
        if viewModel.query.lunchBudget != nil {
            Button("予算を指定しない") {
                Task { await viewModel.select(lunchBudget: nil) }
            }
        } else if !viewModel.query.budgets.isEmpty {
            Button("予算を指定しない") {
                Task { await viewModel.clearBudgets() }
            }
        }
    }

    private var budgetChipTitle: String {
        if let lunch = viewModel.query.lunchBudget {
            return lunch.chipLabel
        }
        let selected = DinnerBudget.allCases.filter { viewModel.query.budgets.contains($0) }
        switch selected.count {
        case 0: return "予算"
        case 1: return selected[0].summaryLabel
        default: return "ディナー \(selected.count) つ"
        }
    }

    private func chipLabel(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 12)
            // 見た目は地図を隠しすぎないよう低くし、押せる高さは上下の透明な余白で 44pt にする。
            .frame(minHeight: 34)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.vertical, 5)
            .contentShape(.rect)
    }

    private var rangeBinding: Binding<SearchRange> {
        Binding(
            get: { viewModel.query.range },
            set: { range in Task { await viewModel.change(range: range) } }
        )
    }

    /// ジャンルはホームの検索のシートと同じく、いくつでも選べる（選んだどれかに当てはまるお店が出る）。
    @ViewBuilder
    private var genreMenu: some View {
        ForEach(ShopGenre.Category.allCases, id: \.self) { category in
            Section(category.title) {
                ForEach(ShopGenre.genres(in: category)) { genre in
                    Button {
                        Task { await viewModel.toggle(genre: genre) }
                    } label: {
                        if viewModel.query.genres.contains(genre) {
                            Label(genre.name, systemImage: "checkmark")
                        } else {
                            Text(genre.name)
                        }
                    }
                }
            }
        }
        if !viewModel.query.genres.isEmpty {
            Button("ジャンルを指定しない") {
                Task { await viewModel.clearGenres() }
            }
        }
    }

    private var genreChipTitle: String {
        let selected = ShopGenre.all.filter { viewModel.query.genres.contains($0) }
        switch selected.count {
        case 0: return "ジャンル"
        case 1: return selected[0].name
        default: return "ジャンル \(selected.count) つ"
        }
    }

    // MARK: - 下のカード・一覧・案内

    @ViewBuilder
    private var bottomArea: some View {
        switch viewModel.list.state {
        case .loading:
            // 読み込んだあとのカードと同じ場所・同じ大きさに出す（形が違うと、読み込み終わったときにカードが跳ねて見えた）。
            // 「一覧」とクレジットは、お店が出るまで押せないので隠すが、場所は同じだけ取っておく。
            VStack(alignment: .trailing, spacing: 10) {
                listButton
                    .hidden()
                ShopMapCardPlaceholder()
                    // 横のスクロールのカードと同じ幅にする（左右に 24pt ずつ空ける）。
                    .padding(.horizontal, 24)
                HotPepperCreditView(alignment: .trailing)
                    .padding(.horizontal, 16)
                    .hidden()
            }
            // Apple のロゴは、お店が出たあとと同じ左下のすみ（クレジットの場所の横）に出す。読み込み中だけロゴの場所を
            // 変えると、お店が出た瞬間に地図の安全な範囲が変わって地図の真ん中がずれ、合わせたピンが下に落ちたため。
            .onAppear { attributionAnchorTopY = .infinity }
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
                listButton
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

    private var listButton: some View {
        Button {
            isShowingList = true
        } label: {
            // 上のチップと同じ形・同じ高さにそろえる（`.buttonStyle(.glass)` は外に余白を足して一回り大きくなるため）。
            chipLabel("一覧", systemImage: "list.bullet")
        }
        .buttonStyle(.plain)
        .padding(.trailing, 16)
    }

    private var cards: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 12) {
                ForEach(viewModel.shops) { shop in
                    ShopMapCard(shop: shop) {
                        // 端に見えている次のカードを押したときも、地図とカードをそのお店に合わせてから開く。
                        viewModel.selectedShopID = shop.id
                        detailShop = shop
                    }
                    // 広がる途中もカードの角の形のままにする（指定しないと途中で丸い形になった）。
                    .matchedTransitionSource(id: shop.id, in: detailTransition) { source in
                        source.clipShape(.rect(cornerRadius: ShopMapCard.cornerRadius))
                    }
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
        // 見えていたので、切り取らずに描く。
        .scrollClipDisabled()
        // カードを上に引くと、見ているお店の詳細をシートで出す（カードがそのままシートに広がる形・#46）。一覧は
        // 「一覧」ボタンからだけ出す（上に引く操作が 2 つの意味を持たないように）。横のスワイプとぶつからないよう、
        // 縦に大きく動かしたときだけにする。
        .simultaneousGesture(
            DragGesture(minimumDistance: 24).onEnded { value in
                let vertical = value.translation.height
                if vertical < -60, abs(vertical) > abs(value.translation.width) {
                    detailShop = viewModel.selectedShop
                }
            }
        )
    }

    /// 詳細は地図の上の標準のシートで出す。半分の高さなら、お店の場所を地図で見たまま情報が読める。
    /// 高さを変える・下に引いて閉じる・つまみ（VoiceOver でも高さを変えられる）は OS に任せる（Apple HIG「Sheets」）。
    @ViewBuilder
    private func detailSheet(_ shop: Shop) -> some View {
        let sheet = ShopDetailView(shop: shop)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            // 半分の高さのまま中をスクロールすると、狭いところで少しずつしか読めない。上に動かしたらまずシートを上まで
            // 広げ、上まで広がってから中をスクロールする（半分の高さは、名前と要約だけ見る段階にする）。
            .presentationContentInteraction(.resizes)
        if reduceMotion {
            // 「動きを減らす」がオンのときは、カードから広がる動きを付けず、標準の出し方にする。
            sheet
        } else {
            // 押したカードからシートに広がって見えるようにする（iOS 18 からの zoom の動き。シートにも使える）。
            sheet.navigationTransition(.zoom(sourceID: shop.id, in: detailTransition))
        }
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
        ShopListView(viewModel: viewModel.list, selectedShopID: viewModel.selectedShopID) { shop in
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
/// 写真を地図の上で見やすくするため縁取りは付けず、見ているお店は少し大きくして前に出す。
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
            // 角を大きく丸めた四角にする。丸だと料理の写真の端が切れすぎるため。
            .clipShape(.rect(cornerRadius: size * 0.3))
            // 見ているお店のピンは、たくさんの写真の中で見つけやすいようにキーカラーの枠を付ける
            // （大きさと店名でも分かるので、色だけで伝えていない）。
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.3)
                    .strokeBorder(Color.key, lineWidth: isSelected ? 3 : 0)
            }
            .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
    }
}

// MARK: - 下のカード

/// 下のカード。すりガラスの枠に、角の丸い写真とお店の情報を入れる。
private struct ShopMapCard: View {
    let shop: Shop
    /// 「詳しく」を押したとき。詳細はシートで出すので、開く処理は地図の画面が持つ。
    let showDetail: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 写真と文字のところを押しても、「詳しく」と同じく詳細を開く。カードのどこを押せばよいか迷わないようにするため
            // （ボタンだけだと、目立つ写真を押しても何も起きなかった）。
            Button(action: showDetail) {
                info
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            // 読み上げでは、店名などを読んだあとに押すと詳細が開くことを伝える。
            .accessibilityHint("詳細を開きます")
            buttons
        }
        .padding(10)
        .glassEffect(.regular, in: .rect(cornerRadius: Self.cornerRadius))
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 10) {
            ShopPhotoImage(url: shop.photo.largeURL, placeholderIconFont: .largeTitle)
                .frame(height: ShopMapCardMetrics.photoHeight)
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
                // 最初に測ったカードで決まり、値段のあるカードの下が切れるため。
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
        }
    }

    /// カードの角の丸み。詳細のシートに広がる動きでも同じ形を使う。
    static let cornerRadius: CGFloat = ShopMapCardMetrics.cornerRadius

    /// 課題で一覧に必ず出す項目なので、アクセスが空でも「無い」と分かるようにする（#8）。
    private var access: String {
        ShopText.access(shop.mobileAccess) ?? "アクセス情報なし"
    }

    private static let buttonLabelHeight = ShopMapCardMetrics.buttonLabelHeight

    /// 「詳しく」と「ホットペッパーで見る」を 1 対 2 にし、ホットペッパーで見るほうを目立たせる。開く先が分かるよう、記号ではなく文字にする。
    private var buttons: some View {
        HStack(spacing: 8) {
            Button(action: showDetail) {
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

/// カードと仮の枠で同じにする大きさ。値を 1 か所にまとめ、読み込み終わったときに形が変わらないようにする。
private enum ShopMapCardMetrics {
    static let photoHeight: CGFloat = 130
    static let cornerRadius: CGFloat = 30
    /// ボタンの文字の部分の高さ。ガラスのボタンは上下に余白を足すので、ボタン全体は 44pt 以上のまま
    /// 低くできる（押しやすさを保ったまま、お店の情報に場所を回すため）。
    static let buttonLabelHeight: CGFloat = 32
}

/// 1 ページ目を読み込んでいる間に出す、カードの形をした仮の枠（#32・Apple HIG「Loading」）。
///
/// 読み込み終わったときにカードが跳ねないよう、カードと同じ部品・同じ文字の大きさで組み、文字を灰色の帯
/// （`redacted`）にする。文字の大きさの設定を変えても、カードと同じだけ高くなる。
private struct ShopMapCardPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RoundedRectangle(cornerRadius: 20)
                .fill(.quaternary)
                .frame(height: ShopMapCardMetrics.photoHeight)
                .shimmering()
            VStack(alignment: .leading, spacing: 2) {
                Text("お店の名前を読み込み中")
                    .font(.headline)
                    .lineLimit(1)
                Text("ジャンル")
                    .font(.subheadline)
                    .lineLimit(1)
                Label("駅から徒歩数分のところにあるお店", systemImage: "figure.walk")
                    .font(.subheadline)
                    .lineLimit(2, reservesSpace: true)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("ランチ").font(.caption)
                    Text("¥0").font(.headline)
                }
                .hidden()
            }
            .padding(.horizontal, 6)
            .redacted(reason: .placeholder)
            .shimmering()
            // ボタンも同じガラスのボタンにして高さをそろえる（押せないようにし、文字は帯にする）。
            HStack(spacing: 8) {
                Button {
                } label: {
                    Text("詳しく")
                        .padding(.horizontal, 10)
                        .frame(minHeight: ShopMapCardMetrics.buttonLabelHeight)
                }
                .buttonStyle(.glass)
                .fixedSize()
                Button {
                } label: {
                    Text("ホットペッパーで見る")
                        .frame(maxWidth: .infinity, minHeight: ShopMapCardMetrics.buttonLabelHeight)
                }
                .buttonStyle(.glass)
            }
            .font(.subheadline.weight(.semibold))
            .redacted(reason: .placeholder)
            .disabled(true)
        }
        .padding(10)
        .glassEffect(.regular, in: .rect(cornerRadius: ShopMapCardMetrics.cornerRadius))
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
