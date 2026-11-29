import Observation

/// 検索条件画面の状態と処理。現在地の取得と、検索結果画面に渡す条件づくりを View から切り離す。
@Observable
final class SearchConditionViewModel {
    /// 現在地の取得の状態。「取得中なのに失敗の案内も出ている」のような組み合わせを作らないよう 1 つにまとめる。
    enum LocationState: Equatable {
        /// まだ取得を始めていない。
        case idle
        case locating
        case located(Coordinate)
        /// 許可が無い、または端末全体の位置情報サービスがオフ。設定アプリでしか直せない。
        case denied
        /// 許可はあるが、位置を特定できなかった。もう一度試せば取れることがある。
        case unavailable
    }

    private(set) var locationState: LocationState = .idle
    var range: SearchRange = .m1000
    /// 絞り込みは任意。何も選ばなければ、今までどおり現在地と半径だけで探す。
    var genre: ShopGenre?
    private(set) var features: Set<ShopFeature> = []

    @ObservationIgnored private let locationProvider: LocationProvider

    init(locationProvider: LocationProvider = LocationProvider()) {
        self.locationProvider = locationProvider
    }

    /// 位置情報の許可の状態。画面はこれが変わったときに `updateLocationIfNeeded()` を呼び、
    /// 設定アプリで許可して戻ってきたことに気づく。
    var locationAuthorization: LocationAuthorization {
        locationProvider.authorization
    }

    /// 検索結果画面に渡す条件。現在地が取れるまでは nil にして、検索ボタンを押せないようにする。
    var searchQuery: ShopSearchQuery? {
        guard case .located(let coordinate) = locationState else { return nil }
        return ShopSearchQuery(
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            range: range,
            genre: genre,
            features: features
        )
    }

    func isSelected(_ feature: ShopFeature) -> Bool {
        features.contains(feature)
    }

    /// 「もっと細かく」のスイッチを切り替えたときに呼ぶ。
    func setFeature(_ feature: ShopFeature, isSelected: Bool) {
        if isSelected {
            features.insert(feature)
        } else {
            features.remove(feature)
        }
    }

    /// 画面の表示時と、位置情報の許可が変わったときに呼ぶ。必要なときだけ現在地を取り直す。
    func updateLocationIfNeeded() async {
        switch locationState {
        case .idle:
            await fetchLocation()
        case .denied where locationProvider.authorization == .authorized:
            await fetchLocation()
        case .locating, .located, .denied, .unavailable:
            break
        }
    }

    /// 現在地を取得する。「もう一度取得」ボタンからも呼ぶ。
    func fetchLocation() async {
        // 許可ダイアログの回答で許可の状態が変わると、画面から再び呼ばれる。取得中の問い合わせを重ねない。
        guard locationState != .locating else { return }
        locationState = .locating
        do {
            locationState = .located(try await locationProvider.currentCoordinate())
        } catch LocationError.denied {
            locationState = .denied
        } catch {
            locationState = .unavailable
        }
    }
}

nonisolated extension SearchRange {
    /// 画面に出す半径の表記。横並びのボタン 5 つが iPhone の幅に収まるよう、1000m 以上は km で書く。
    var label: String {
        meters < 1000 ? "\(meters)m" : "\(meters / 1000)km"
    }
}
