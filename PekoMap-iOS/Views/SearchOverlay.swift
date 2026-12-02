import MapKit
import SwiftUI

/// 検索の条件を選ぶ画面。課題の「検索条件入力画面」にあたる（現在地からの範囲を指定する）。
///
/// ホームか地図の画面の上に重ねて、画面全体に出す（後ろの画面はぼかして残し、どこから開いたかが分かるようにする）。
/// ジャンルと範囲だけを選んですぐ探せるようにし、予算とこだわりは「絞り込み」のカードを開いたときだけ見せる
/// （よく使う条件を先に、細かい条件は使う人が開いたときだけ：Nielsen Norman Group「Progressive Disclosure」）。
/// カードは開いているものだけ中身を出し、閉じたカードには今の値を出す。
struct SearchOverlay: View {
    @Binding var conditions: SearchConditions
    let coordinate: Coordinate
    /// 最初に開くカード。範囲の表示を押して開いたときは範囲から始める。nil なら全部閉じた状態で始める
    /// （地図の画面から開いたときは、どの条件を直したいかが人によって違うため）。
    let initialCard: QuickCard?
    /// 検索バーと開いているカードを結びつける名前の空間。nil のときは結びつけない。
    let morph: Namespace.ID?
    let close: () -> Void
    let onSearch: (ShopSearchQuery) -> Void

    /// 検索バーと、開いているカードを結びつける名前。
    static let morphID = "searchCard"
    /// 開く・閉じる・カードの伸び縮みの動き。はずませない（はずむと、枠に戻りきる最後に箱がふわっと揺れて見えた）。
    static let spring = Animation.spring(duration: 0.4, bounce: 0)

    /// カードの中身・上下のボタン・閉じたカードを出しているか。開くときは、検索バーが箱に広がってから少し遅れて出し、
    /// 閉じるときは先に消す（中身が広がる途中の箱からはみ出して見えないように）。
    @State private var isRevealed = false
    /// 開いているカードを検索バーと結びつけているか。結ぶのは開く瞬間と閉じる瞬間だけにする（カードを切り替えるときまで
    /// 結んでいると、結びつけが次のカードに移り、白い箱が二重に動いて見えた）。
    @State private var isLinkedToSearchBar = true
    @State private var quickCard: QuickCard?
    /// 予算をランチと夜のどちらで選んでいるか（`SearchConditions.budgetMeal(at:)`）。
    @State private var budgetMeal: BudgetMeal
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        conditions: Binding<SearchConditions>,
        coordinate: Coordinate,
        initialCard: QuickCard?,
        morph: Namespace.ID?,
        close: @escaping () -> Void,
        onSearch: @escaping (ShopSearchQuery) -> Void
    ) {
        _conditions = conditions
        self.coordinate = coordinate
        self.initialCard = initialCard
        self.morph = morph
        self.close = close
        self.onSearch = onSearch
        _quickCard = State(initialValue: initialCard)
        _budgetMeal = State(initialValue: conditions.wrappedValue.budgetMeal(at: .now))
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
                .opacity(isRevealed ? 1 : 0)
            ScrollView {
                cards
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 16)
            }
            .scrollClipDisabled()
            .safeAreaBar(edge: .bottom) {
                bottomBar
                    .opacity(isRevealed ? 1 : 0)
                    .offset(y: isRevealed ? 0 : 24)
            }
        }
        // 読み上げでは、重ねたこの画面だけを操作できるようにし、「閉じる」の操作（2 本指でこする）でも閉じられるようにする。
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, dismiss)
        .task {
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .easeOut(duration: 0.22).delay(0.15)) {
                isRevealed = true
            }
            // 箱が広がり終わったら、検索バーとの結びつけを外す。全部閉じているときは 3 行をまとめた箱が消えるので、
            // ぱっと消えないように少しかけて消す。
            try? await Task.sleep(for: .milliseconds(500))
            withAnimation(.easeOut(duration: 0.2)) {
                isLinkedToSearchBar = false
            }
        }
    }

    /// 閉じる。先に中身を消し、開いているカードを検索バーと結び直してから閉じる（カードが検索バーの形に戻る）。
    private func dismiss() {
        isLinkedToSearchBar = true
        withAnimation(.easeIn(duration: 0.12)) { isRevealed = false }
        Task {
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 110))
            close()
        }
    }

    // MARK: - 上のボタン

    private var topBar: some View {
        HStack {
            // 閉じるだけの画面なので、閉じるボタンは左上に置く（Apple HIG「Sheets」）。
            // ホームから開いたときは、選んだ条件はホームが覚えているので、閉じても消えない。地図の画面から開いたときは、
            // 閉じると今の結果の条件のまま地図に戻るだけで、選び直しは次に開いたときにすぐできる。確認を出さないのはそのため。
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("閉じる")
            Spacer()
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
    }

    // MARK: - カード

    /// ジャンル・範囲・絞り込みを同じ並びのカードにし、どれも押したところでその場で開く（別の画面に移らないので、
    /// 今どこを選んでいるかを見失わない）。よく使うジャンルと範囲を上に、たまにしか使わない絞り込みを下に置く。
    private var cards: some View {
        VStack(spacing: 12) {
            ConditionCard(
                title: "ジャンル", subtitle: "複数選べます", value: conditions.genreSummary,
                isOpen: quickCard == .genre, isRevealed: isRevealed, morph: morphFor(.genre),
                toggle: { toggle(.genre) }
            ) {
                GenreGrid(conditions: $conditions)
            }
            ConditionCard(
                title: "範囲", subtitle: nil, value: rangeSummary,
                isOpen: quickCard == .range, isRevealed: isRevealed, morph: morphFor(.range),
                toggle: { toggle(.range) }
            ) {
                RangePicker(range: $conditions.range, coordinate: coordinate)
            }
            ConditionCard(
                title: "絞り込み", subtitle: "予算・こだわり", value: conditions.refinementSummary,
                isOpen: quickCard == .refine, isRevealed: isRevealed, morph: morphFor(.refine),
                toggle: { toggle(.refine) }
            ) {
                refineSections
            }
        }
        .background { groupMorphBackground }
    }

    /// 開いているカードだけを検索バーと結びつける（検索バーはジャンルのカードに変わり、閉じるときは開いている
    /// カードが検索バーに戻る）。全部閉じているときは、どの行とも結ばず、3 行をまとめた箱（`groupMorphBackground`）と結ぶ。
    private func morphFor(_ card: QuickCard) -> Namespace.ID? {
        quickCard == card && isLinkedToSearchBar ? morph : nil
    }

    /// 全部閉じているときに、検索バー（地図の画面では条件の枠）と結ぶ箱。3 行をまとめた大きさにする。
    /// 1 行だけと結ぶと、枠と行がほぼ同じ大きさなので広がって見えず、白い帯が少しずれるだけに見えたため。
    /// 箱が広がりきったら消し、3 行に分かれて見えるようにする（閉じるときは逆に、1 枚の箱に戻ってから縮む）。
    @ViewBuilder
    private var groupMorphBackground: some View {
        if quickCard == nil, isLinkedToSearchBar, let morph {
            RoundedRectangle(cornerRadius: 18)
                .fill(Color(.secondarySystemGroupedBackground))
                .shadow(color: .black.opacity(0.1), radius: 16, y: 6)
                .matchedGeometryEffect(id: SearchOverlay.morphID, in: morph)
        }
    }

    private var rangeSummary: String {
        "\(conditions.range.label) 以内 ・ 徒歩 約\(conditions.range.walkingMinutes)分〜"
    }

    private func open(_ card: QuickCard) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : Self.spring) { quickCard = card }
    }

    /// 見出しを押したときは、閉じていれば開き、開いていれば閉じる。どれか 1 つを開いておく必要はないので、
    /// 全部閉じて条件のまとめだけを見てから探すこともできる。
    private func toggle(_ card: QuickCard) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : Self.spring) {
            quickCard = quickCard == card ? nil : card
        }
    }

    // MARK: - 絞り込みの中身

    /// 予算と、場面ごとのこだわりを、小さな見出しで分けて全部並べる（見出しの中をさらに開け閉めすると、段が深くなって
    /// 迷いやすいため）。
    private var refineSections: some View {
        VStack(alignment: .leading, spacing: 18) {
            refineSection(title: "予算", note: budgetMeal == .lunch ? "いくらまで" : "2 つまで") {
                budgetSection
            }
            ForEach(ShopFeature.Group.allCases, id: \.self) { group in
                refineSection(title: group.title, note: nil) {
                    FlowLayout(spacing: 8) {
                        ForEach(ShopFeature.features(in: group), id: \.self) { feature in
                            ConditionChip(title: feature.label, isSelected: conditions.isSelected(feature)) {
                                conditions.toggle(feature)
                            }
                        }
                    }
                }
            }
        }
    }

    private func refineSection(title: String, note: String?, @ViewBuilder chips: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                if let note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            chips()
        }
    }

    /// 予算は、先に「ランチ」か「夜」かを選び、選んだ方の区切りだけを出す。探すのはお昼か夜のどちらか一方なので、
    /// 両方の区切りを並べず「いつ食べるか → いくらまで」の順に選べるようにする。切り替えたら、もう一方で選んでいた
    /// 予算は外す（画面に見えていない予算が効き続けないように）。
    private var budgetSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("いつ食べるか", selection: $budgetMeal) {
                ForEach(BudgetMeal.allCases, id: \.self) { meal in
                    Text(meal.title).tag(meal)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: budgetMeal) { _, meal in
                switch meal {
                case .lunch: conditions.clearBudgets()
                case .dinner: conditions.select(lunch: nil)
                }
            }
            switch budgetMeal {
            case .lunch: lunchBudgetChips
            case .dinner: budgetChips
            }
        }
    }

    /// ランチの予算は 1 つだけ選ぶ（「〜まで」なので、2 つ選んでも高い方を選んだのと同じになるため）。
    private var lunchBudgetChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            FlowLayout(spacing: 8) {
                ConditionChip(title: "指定しない", isSelected: conditions.lunchBudget == nil) {
                    conditions.select(lunch: nil)
                }
                ForEach(LunchBudget.allCases, id: \.self) { budget in
                    ConditionChip(title: budget.label, isSelected: conditions.lunchBudget == budget) {
                        conditions.select(lunch: conditions.lunchBudget == budget ? nil : budget)
                    }
                }
            }
            // 夜の予算と違って絞り込まないので、選んでもお店が消えないことを先に伝える（API にランチの値段で絞る条件が
            // 無く、値段を書いていないお店も多いため）。
            Text("値段が合うお店を上に並べます。値段の分からないお店も出ます")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var budgetChips: some View {
        FlowLayout(spacing: 8) {
            ConditionChip(title: "指定しない", isSelected: conditions.budgetSummary == nil) {
                conditions.clearBudgets()
            }
            ForEach(DinnerBudget.allCases, id: \.self) { budget in
                let isSelected = conditions.isSelected(budget)
                ConditionChip(title: budget.label, isSelected: isSelected) {
                    conditions.toggle(budget)
                }
                // API に渡せるコードの数を超える区切りは押せないようにする（3 つ目は API が黙って無視するため）。
                .disabled(!isSelected && !budget.canBeAdded(to: conditions.budgets))
            }
        }
    }

    // MARK: - 下のまとめとボタン

    /// 絞り込みを開いているときは、ジャンルと範囲を残して細かい条件だけを消せるようにする。
    private var bottomBar: some View {
        SearchBottomBar(
            conditions: $conditions,
            clearTitle: quickCard == .refine ? "細かい条件をクリア" : "すべてクリア",
            clear: {
                if quickCard == .refine {
                    conditions.clearRefinements()
                } else {
                    conditions.clearAll()
                }
            },
            primary: primaryAction
        )
    }

    /// メインのボタン。押すと何が起きるかを書く。範囲を開くまでは「次へ：範囲」、開いたら「この条件で探す」。
    private var primaryAction: SearchBottomBar.Primary {
        if quickCard == .genre {
            return .init(title: "次へ：範囲", isEnabled: conditions.hasChosenGenre, showsSummary: false) {
                open(.range)
            }
        }
        return .init(title: "この条件で探す", isEnabled: conditions.hasChosenGenre, showsSummary: true) {
            onSearch(conditions.query(at: coordinate))
        }
    }
}

/// 検索の画面で開けるカード。
enum QuickCard: Hashable {
    case genre
    case range
    case refine
}

// MARK: - 部品

/// 開いたカードと閉じたカード。開くと閉じるで別の部品に入れ替えず、同じ 1 つの箱の高さと角の丸みを伸び縮みさせる
/// （入れ替えると、ぱっと切り替わって見えた）。閉じたカードは 1 行で今の値を出し、押すと開く。開いたカードは
/// 見出しを押すと閉じる。
/// 中身は、開くときは箱が広がってから少し遅れて出し、閉じるときは先に消す。
private struct ConditionCard<Content: View>: View {
    let title: String
    let subtitle: String?
    let value: String?
    let isOpen: Bool
    /// 中身を出しているか（`SearchOverlay.isRevealed`）。検索バーと結んでいるカードは、箱だけ先に出す。
    let isRevealed: Bool
    let morph: Namespace.ID?
    let toggle: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
                .opacity(isRevealed ? 1 : 0)
            if isOpen {
                content()
                    .opacity(isRevealed ? 1 : 0)
                    .transition(
                        .asymmetric(
                            insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.12)),
                            removal: .opacity.animation(.easeIn(duration: 0.1))
                        )
                    )
            }
        }
        .padding(.horizontal, 20)
        // 見出しは押せる高さ（44pt）を取るので、上の余白はその分だけ詰める。
        .padding(.top, isOpen ? 14 : 0)
        .padding(.bottom, isOpen ? 20 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            let shape = RoundedRectangle(cornerRadius: isOpen ? 26 : 18)
            if let morph {
                shape
                    .fill(Color(.secondarySystemGroupedBackground))
                    .shadow(color: .black.opacity(0.1), radius: 16, y: 6)
                    .matchedGeometryEffect(id: SearchOverlay.morphID, in: morph)
            } else {
                shape
                    .fill(Color(.secondarySystemGroupedBackground))
                    .shadow(color: .black.opacity(isOpen ? 0.1 : 0.05), radius: isOpen ? 16 : 8, y: isOpen ? 6 : 3)
                    .opacity(isRevealed ? 1 : 0)
            }
        }
    }

    /// 閉じた行の小さな見出しと、開いたカードの大きな見出しを重ね、片方ずつ出して入れ替える。
    private var header: some View {
        ZStack(alignment: .leading) {
            Button(action: toggle) {
                HStack(spacing: 8) {
                    Text(title)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Text(value ?? "なし")
                        .fontWeight(.semibold)
                        .foregroundStyle(value == nil ? Color.secondary : Color.primary)
                        .lineLimit(1)
                    chevron
                }
                .font(.subheadline)
                .frame(minHeight: 56)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("開きます")
            .opacity(isOpen ? 0 : 1)
            .allowsHitTesting(!isOpen)
            .accessibilityHidden(isOpen)

            Button(action: toggle) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title)
                        .font(.title2.bold())
                    if let subtitle {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    chevron
                }
                .foregroundStyle(Color.primary)
                // 見出しの文字は小さいが、押せる高さは 44pt 以上にする。
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityHint("閉じます")
            .opacity(isOpen ? 1 : 0)
            .allowsHitTesting(isOpen)
            .accessibilityHidden(!isOpen)
        }
        // 開いたときは大きな見出しの高さだけにする（閉じた行の 56pt の高さを残すと、見出しの上下が空きすぎる）。
        .frame(height: isOpen ? 44 : nil, alignment: .leading)
    }

    /// 開け閉めできることを示す矢印。開くと上向きに回し、押すと閉じることが分かるようにする。
    private var chevron: some View {
        Image(systemName: "chevron.down")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .rotationEffect(.degrees(isOpen ? 180 : 0))
            .accessibilityHidden(true)
    }
}

/// ジャンルのイラストのタイル。先頭に「なんでも」を置き、ジャンルを決めたくない人も先に進めるようにする。
private struct GenreGrid: View {
    @Binding var conditions: SearchConditions

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4, alignment: .top), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("料理")
            LazyVGrid(columns: columns, spacing: 14) {
                GenreTile(name: "こだわらない", imageName: nil, isSelected: conditions.genreSummary == "なんでも") {
                    conditions.toggleAnyGenre()
                }
                ForEach(ShopGenre.genres(in: .food)) { genre in
                    tile(for: genre)
                }
            }
            sectionTitle("お店のタイプ")
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(ShopGenre.genres(in: .shopType)) { genre in
                    tile(for: genre)
                }
            }
        }
    }

    private func tile(for genre: ShopGenre) -> some View {
        GenreTile(name: genre.name, imageName: "genre-\(genre.code)", isSelected: conditions.isSelected(genre)) {
            conditions.toggle(genre)
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
    }
}

private struct GenreTile: View {
    let name: String
    /// nil のときは「なんでも（こだわらない）」のタイルで、絵の代わりに文字を出す。
    let imageName: String?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    picture
                        .frame(width: 68, height: 68)
                        .background(Color(.tertiarySystemFill), in: .circle)
                        .overlay {
                            Circle().strokeBorder(Color.primary, lineWidth: isSelected ? 2.5 : 0)
                        }
                    if isSelected {
                        // 選んだ印だけキーカラーにする。色だけで伝えないよう、黒い枠とチェックの形でも分かるようにしている。
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Color.white, Color.key)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                Text(name)
                    .font(.caption)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .foregroundStyle(Color.primary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // 選んだことを、✓ が弾む動きと軽い振動でも伝える（色だけで伝えない）。
        .symbolEffect(.bounce, value: isSelected)
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private var picture: some View {
        if let imageName {
            // イラストは飾りではなくジャンルを伝えるものだが、名前を読み上げるので、絵は読み上げない。
            Image(imageName)
                .resizable()
                .scaledToFit()
                .padding(4)
                .accessibilityHidden(true)
        } else {
            Text("なんでも")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.primary)
        }
    }
}

/// 範囲を地図の円と、5 か所で止まるスライダーで選ぶ。数字だけでは広さが想像しにくいので、
/// 今いる場所からどこまでかを地図で見せる。
private struct RangePicker: View {
    @Binding var range: SearchRange
    let coordinate: Coordinate
    @State private var position: MapCameraPosition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(range: Binding<SearchRange>, coordinate: Coordinate) {
        _range = range
        self.coordinate = coordinate
        _position = State(initialValue: .region(Self.region(for: range.wrappedValue, at: coordinate)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Map(position: $position, interactionModes: []) {
                MapCircle(center: center, radius: CLLocationDistance(range.meters))
                    .foregroundStyle(Color.key.opacity(0.16))
                    .stroke(Color.key, lineWidth: 2)
                Annotation("現在地", coordinate: center) {
                    Circle()
                        .fill(Color.blue)
                        .frame(width: 16, height: 16)
                        .overlay { Circle().stroke(.white, lineWidth: 3) }
                        .shadow(radius: 2)
                }
                .annotationTitles(.hidden)
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .frame(height: 180)
            .clipShape(.rect(cornerRadius: 18))
            // 地図は範囲の広さを見せるためのもので、読み上げは下の数字で伝える。
            .accessibilityHidden(true)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(range.label) 以内")
                    .font(.title.bold())
                    .contentTransition(.numericText())
                Text("徒歩 約\(range.walkingMinutes)分〜")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }

            VStack(spacing: 4) {
                Slider(value: sliderValue, in: 0...Double(SearchRange.allCases.count - 1), step: 1)
                    // アプリ全体の色は黒なので、範囲は地図の円と同じキーカラーにして、円とつながって見えるようにする。
                    .tint(Color.key)
                    .accessibilityLabel("範囲")
                    .accessibilityValue("\(range.label) 以内")
                HStack {
                    ForEach(SearchRange.allCases, id: \.self) { item in
                        Text(item.label)
                            .font(.caption)
                            .fontWeight(item == range ? .semibold : .regular)
                            .foregroundStyle(item == range ? Color.primary : Color.secondary)
                        if item != SearchRange.allCases.last { Spacer(minLength: 0) }
                    }
                }
                .accessibilityHidden(true)
            }
        }
        .sensoryFeedback(.selection, trigger: range)
        .onChange(of: range) { _, newRange in
            // 円の広がりに合わせて、地図も同じ速さで引く。
            withAnimation(reduceMotion ? nil : .smooth) {
                position = .region(Self.region(for: newRange, at: coordinate))
            }
        }
    }

    private var center: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    /// スライダーは 5 か所（API の範囲 1〜5）で止まるので、範囲の並びの番号とつなぐ。
    private var sliderValue: Binding<Double> {
        Binding(
            get: { Double(SearchRange.allCases.firstIndex(of: range) ?? 0) },
            set: { value in
                let index = min(max(Int(value.rounded()), 0), SearchRange.allCases.count - 1)
                withAnimation(reduceMotion ? nil : .smooth) { range = SearchRange.allCases[index] }
            }
        )
    }

    /// 円が地図に収まる広さ。直径に少し余白を足す。
    private static func region(for range: SearchRange, at coordinate: Coordinate) -> MKCoordinateRegion {
        let meters = Double(range.meters) * 2.4
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude),
            latitudinalMeters: meters,
            longitudinalMeters: meters
        )
    }
}

/// 条件のチップ。選んだものは枠を太くして ✓ を付ける（色だけで伝えない）。
private struct ConditionChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                }
                Text(title)
                    .font(.subheadline)
                    .fontWeight(isSelected ? .semibold : .regular)
            }
            .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .overlay {
                Capsule().strokeBorder(isSelected ? Color.primary : Color(.separator), lineWidth: isSelected ? 2 : 1)
            }
            // 見た目は 36pt、押せる高さは上下の透明な余白で 44pt にする。
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// 下のまとめ・クリア・メインのボタン。
private struct SearchBottomBar: View {
    struct Primary {
        let title: String
        let isEnabled: Bool
        /// 「この条件で探す」のときだけ、何で探すかのまとめを出す。
        let showsSummary: Bool
        let action: () -> Void
    }

    @Binding var conditions: SearchConditions
    let clearTitle: String
    let clear: () -> Void
    let primary: Primary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 12) {
            if primary.showsSummary && conditions.hasChosenGenre {
                VStack(alignment: .leading, spacing: 4) {
                    Text("検索条件")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("\(conditions.range.label) 以内 ・ \(conditions.genreSummary ?? "")")
                        .font(.subheadline.weight(.semibold))
                    Text("絞り込み：\(conditions.refinementSummary ?? "なし")")
                        .font(.subheadline)
                        .foregroundStyle(conditions.hasRefinements ? Color.primary : Color.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                // 後ろはぼかして白っぽくした画面なので、カードと同じ白い塗りだと枠が見えなくなる。まとめは押せない
                // 情報なので、押せる白いカードとは違う灰色の塗りにして、どちらのモードでも枠が見えるようにする。
                .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 14))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            HStack {
                Button(clearTitle, action: clear)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.primary)
                    .frame(minHeight: 44)
                Spacer()
                Button(action: primary.action) {
                    Text(primary.title)
                        .font(.headline)
                        .contentTransition(.interpolate)
                        .padding(.horizontal, 24)
                        .frame(minHeight: 52)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!primary.isEnabled)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .animation(reduceMotion ? nil : .snappy, value: primary.showsSummary)
        .animation(reduceMotion ? nil : .snappy, value: primary.title)
    }
}

/// メインのボタン。黒（ダークモードでは白）の塗りで、押せないときは灰色にする。色はシステムの色だけを使う。
/// 検索の画面・ホームの案内・共有のシートで、同じ見た目にするために共有する。
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isEnabled ? Color(.systemBackground) : Color.secondary)
            // 塗りは `Color.primary` ではなく `.label` にする。全体より低いシートの中では `Color.primary` の塗りが
            // 止まったあとに灰色に変わり、押せないボタンと見分けがつかなかった。`.label` は明るさに合わせて
            // 黒と白が切り替わるだけで、置かれた場所では変わらない。
            .background(isEnabled ? Color(.label) : Color(.systemGray5), in: .rect(cornerRadius: 14))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// チップを折り返して並べる。SwiftUI に標準の折り返しの並べ方が無いので、`Layout` で作る。
private struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews: subviews, width: proposal.width ?? .infinity)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(subviews: subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
        var y: CGFloat = 0
    }

    private func arrange(subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let nextWidth = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if nextWidth > width, !current.indices.isEmpty {
                rows.append(current)
                current = Row(y: current.y + current.height + spacing)
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
