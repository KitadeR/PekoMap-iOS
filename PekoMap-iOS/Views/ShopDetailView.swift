import SwiftUI

/// 店舗詳細。選んだお店の情報を出し、地図アプリ・共有・店舗ページを開けるようにする（#46・#63）。
///
/// 出し方（地図の上のシート）は地図の画面が決め、この画面は中身だけを持つ。シートの高さに合わせて写真が大きくなり、
/// スクロールして名前が隠れると、上に名前のバーを出す。
struct ShopDetailView: View {
    private let content: ShopDetailContent
    @Environment(\.dismiss) private var dismiss
    /// この画面の高さ（pt）。シートを上まで引くと高くなるので、写真の高さを決めるのに使う。
    @State private var height: Double = 0
    /// 名前が上に隠れたか。隠れたら、上のバーに名前を出す。
    @State private var isNameHidden = false
    /// 共有で送るものを選ぶシートを出しているか。
    @State private var isSharing = false

    init(shop: Shop) {
        content = ShopDetailContent(shop: shop)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 16) {
                    photo
                    header
                        .padding(.horizontal, 20)
                }
                if !content.summary.isEmpty {
                    summary
                        .padding(.horizontal, 20)
                }
                VStack(alignment: .leading, spacing: 28) {
                    placeSection
                    hoursSection
                    budgetSection
                    if !content.features.isEmpty {
                        featuresSection
                    }
                    if let message = content.shopMessage {
                        DetailSection(title: "お店から", systemImage: "text.bubble") {
                            Text(message)
                        }
                    }
                    if content.hasMissingValue, content.pageURL != nil {
                        // 「情報なし」だけだと、どうすれば分かるかが伝わらないので、確かめられる場所を添える（#32）。
                        Text("「情報なし」の項目は、ホットペッパーのお店のページで確かめられることがあります。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    // 内容の最後に出す（#7・ご利用案内の表示の義務）。
                    HotPepperCreditView()
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 16)
        }
        // 写真をシートの上の端まで出すため、上の安全な範囲には逃がさない。× と名前のバーは上に重ねる。
        .ignoresSafeArea(edges: .top)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            // 名前は写真のすぐ下にあるので、写真の高さぶんスクロールしたら隠れたとみなす。
            geometry.contentOffset.y + geometry.contentInsets.top > photoHeight
        } action: { _, isHidden in
            withAnimation(.easeInOut(duration: 0.2)) { isNameHidden = isHidden }
        }
        .onGeometryChange(for: Double.self) {
            $0.size.height
        } action: {
            height = $0
        }
        .overlay(alignment: .top) { topBar }
        // どの高さでも押せるように、ボタンは画面の下に固定する（カードのときも下にあったので、指の位置が変わらない）。
        // safeAreaBar（iOS 26）は、ボタンの後ろに流れる文字を、端に向かってぼかして消してくれる。色の帯を敷くと
        // シートとの境目が線に見え、何も敷かないとボタンの後ろに文字が透けて読みにくかったため。
        .safeAreaBar(edge: .bottom, spacing: 0) { actionBar }
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .sheet(isPresented: $isSharing) {
            ShopShareSheet(content: content)
        }
    }

    // MARK: - 写真と名前

    /// 写真の高さ。半分の高さのシートでは低く、上まで引くと 320pt まで、シートの高さに合わせてなめらかに変える。
    /// 指で引いている間もシートの高さが変わるので、高さから決めると写真も一緒に広がる。
    /// 半分の高さでも名前と要約（ランチ・ディナー・定休日）が下のボタンに隠れないよう、画面の小さい機種では 170pt まで下げる。
    private var photoHeight: Double {
        min(max(height * 0.38, 170), 320)
    }

    private var photo: some View {
        // API の写真は最大 238px なので、幅いっぱいだと引き伸ばして少しぼやける。それでも、どんな料理かが伝わることを
        // 優先した（#13 で幅いっぱいと見比べて決めた）。
        ShopPhotoImage(url: content.photoURL, placeholderIconFont: .largeTitle)
            .frame(height: photoHeight)
            .frame(maxWidth: .infinity)
            // 店名を読み上げれば十分なので、写真は飾りとして読み上げない。
            .accessibilityHidden(true)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(content.name)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            if let subtitle = content.subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let catchCopy = content.catchCopy {
                Text(catchCopy)
                    .font(.subheadline)
            }
        }
    }

    /// 半分の高さでも見える要約。読み取れたマスだけを並べる。
    private var summary: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(Array(content.summary.enumerated()), id: \.offset) { index, item in
                if index > 0 {
                    Divider()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(item.value ?? "")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 12)
        .overlay(alignment: .top) { Divider() }
        .overlay(alignment: .bottom) { Divider() }
    }

    // MARK: - 中身の枠

    private var placeSection: some View {
        DetailSection(title: "場所", systemImage: "mappin.and.ellipse") {
            ItemRow(label: "住所", value: content.address)
            ItemRow(label: "アクセス", value: content.access)
        }
    }

    private var hoursSection: some View {
        DetailSection(title: "営業時間", systemImage: "clock") {
            if content.hours.isEmpty {
                ItemRow(label: "営業時間", value: nil)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(content.hours.enumerated()), id: \.offset) { _, line in
                        HoursRow(line: line)
                    }
                }
            }
            ItemRow(label: "定休日", value: content.closedDays)
        }
    }

    private var budgetSection: some View {
        DetailSection(title: "予算", systemImage: "yensign.circle") {
            ForEach(content.budget, id: \.label) { item in
                ItemRow(label: item.label, value: item.value)
            }
            ForEach(content.budgetNotes, id: \.self) { note in
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var featuresSection: some View {
        DetailSection(title: "こだわり", systemImage: "checkmark.seal") {
            // 文字を大きくしても切れないよう、幅に合わせて 1 行に並ぶ数を変える。
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: 8
            ) {
                ForEach(content.features, id: \.self) { feature in
                    Label(feature, systemImage: "checkmark")
                        .font(.subheadline)
                        .labelStyle(FeatureLabelStyle())
                }
            }
        }
    }

    // MARK: - 上のバーと下のボタン

    private var topBar: some View {
        HStack(spacing: 12) {
            // 閉じるだけのシートなので、閉じるボタンは左上に置く（Apple HIG「Sheets」）。
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel("閉じる")
            if isNameHidden {
                Text(content.name)
                    .font(.headline)
                    .lineLimit(1)
                    .transition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background {
            if isNameHidden {
                Rectangle()
                    .fill(.bar)
                    .ignoresSafeArea(edges: .top)
                    .transition(.opacity)
            }
        }
    }

    private var actionBar: some View {
        HStack(spacing: 8) {
            if let location = content.location {
                // アプリの中に地図や経路は描かず、地図アプリに任せる（#19 で決めた）。普段使う地図アプリは人によって
                // 違うので、押したボタンから広がる標準のメニューで選んでもらう。ロゴやアプリのアイコンは、Apple・Google とも
                // 許可なしには使えないので、文字だけにする。
                Menu {
                    Link("Apple マップ", destination: location.appleMapsURL)
                    Link("Google マップ", destination: location.googleMapsURL)
                } label: {
                    ActionLabel(title: "マップ", systemImage: "map")
                }
                // 上に開くメニューは、標準では最初の項目をボタンの近く（下）に置き直す。書いた順に上から並べ、
                // 開くたびに並びが変わらないようにする。
                .menuOrder(.fixed)
                .buttonStyle(.glass)
                .buttonBorderShape(.roundedRectangle(radius: Self.actionCornerRadius))
            }
            Button {
                isSharing = true
            } label: {
                ActionLabel(title: "共有", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.roundedRectangle(radius: Self.actionCornerRadius))
            if let pageURL = content.pageURL {
                // ロゴは使わず、文字で開く先を書く（リクルート WEB サービス利用規約：ロゴはクレジットとしてだけ使える）。
                // 自前の WebView は作らず、Link で Safari に任せる（AGENTS.md の決まり）。
                Link(destination: pageURL) {
                    Text("ホットペッパーで見る")
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: ActionLabel.height)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.roundedRectangle(radius: Self.actionCornerRadius))
                .tint(.red)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    /// 下のボタンの角の丸み。3 つとも同じ形にし、押せる部分の大きさがそろって見えるようにする。
    private static let actionCornerRadius: CGFloat = 16
}

/// 見出しのアイコンと文字と、その下の中身。
private struct DetailSection<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                // アイコンは見出しの目印なので、文字より目立たせない。
                .labelStyle(SectionLabelStyle())
                .accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 情報の 1 行。必ず出す項目なので、値が無いときも行を残して「情報なし」と出す。
private struct ItemRow: View {
    let label: String
    let value: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(value ?? "情報なし")
                .foregroundStyle(value == nil ? .secondary : .primary)
        }
        // 「住所、東京都渋谷区…」のように、ラベルと値を続けて読み上げる。
        .accessibilityElement(children: .combine)
    }
}

/// 営業時間の 1 行。曜日・時間帯を出し、ラストオーダーは小さな灰色の行にする。
private struct HoursRow: View {
    let line: ShopDetailContent.HoursLine

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let days = line.days {
                Text(days)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if !line.hours.isEmpty {
                Text(line.hours)
            }
            if let lastOrder = line.lastOrder {
                Text(lastOrder)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// 「マップ」「共有」のボタンの中身。記号だけだと分からない人がいるので、アイコンの下に文字を付ける。
private struct ActionLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
            Text(title)
                .font(.caption2.weight(.semibold))
        }
        .frame(minWidth: 44, minHeight: Self.height)
    }

    /// ボタンの中身の高さ。「ホットペッパーで見る」も同じ高さにして、3 つのボタンの高さをそろえる。
    static let height: CGFloat = 40
}

private struct SectionLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
                .foregroundStyle(.secondary)
            configuration.title
        }
    }
}

private struct FeatureLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
            configuration.title
        }
    }
}
