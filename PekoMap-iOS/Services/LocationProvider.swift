import CoreLocation
import Observation

/// 緯度経度。CoreLocation の型を画面や API クライアントに持ち込まないための値型。
nonisolated struct Coordinate: Equatable, Hashable, Sendable {
    let latitude: Double
    let longitude: Double
}

/// 位置情報の利用許可の状態を、画面で出し分けたい 3 つに絞ったもの。
enum LocationAuthorization: Equatable {
    case notDetermined
    case authorized
    /// 拒否された、または機能制限で使えない。どちらも「設定アプリで許可してもらう」案内になるため区別しない。
    case denied
}

nonisolated enum LocationError: Error, Equatable {
    /// 位置情報を使えない。このアプリの許可が無い場合と、端末全体の位置情報サービスがオフの場合の
    /// どちらでも CoreLocation は「拒否」を返すので、両方をここで表す。
    case denied
    /// 許可はあるが現在地を特定できなかった（屋内・機内モードなど）。
    case unavailable
}

/// `CLLocationManager` のうち、このアプリが使う操作だけを抜き出したもの。
/// テストで実機の権限ダイアログや GPS に頼らず、許可・拒否・取得失敗を再現するために差し替える。
protocol LocationManaging: AnyObject {
    var authorizationStatus: CLAuthorizationStatus { get }
    var accuracyAuthorization: CLAccuracyAuthorization { get }
    func requestWhenInUseAuthorization()
    func requestLocation()
    func requestTemporaryFullAccuracyAuthorization(
        withPurposeKey purposeKey: String, completion: (@Sendable ((any Error)?) -> Void)?)
}

extension CLLocationManager: LocationManaging {}

/// 現在地の取得を View から切り離した窓口。
///
/// 一覧画面は「現在地をください」と `currentCoordinate()` を呼ぶだけでよく、
/// 権限の確認・ダイアログ表示・1 回だけの位置取得という CoreLocation の手順はこのクラスに閉じ込める。
@Observable
final class LocationProvider: NSObject {
    private(set) var authorization: LocationAuthorization
    private(set) var lastCoordinate: Coordinate?
    /// 「正確な位置」がオフで、おおよその位置しか使えないか。
    /// この状態では取れる位置が数 km ずれることがあり、半径 300m などの検索では近くの店が出ない。
    /// どう案内するか（注意を出す・範囲を広げるなど）は画面側で決められるよう、状態として公開する。
    private(set) var isAccuracyReduced: Bool

    @ObservationIgnored private let manager: any LocationManaging
    /// 位置取得の完了を待っている呼び出し。画面の再表示などで同時に複数回呼ばれても、
    /// CoreLocation への問い合わせは 1 回にまとめ、結果を全員に返す。
    @ObservationIgnored private var waiters: [CheckedContinuation<Coordinate, any Error>] = []

    override convenience init() {
        let manager = CLLocationManager()
        // 店舗検索の起点にするだけなので、電池消費の大きい最高精度は要らない。
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        self.init(manager: manager)
        manager.delegate = self
    }

    init(manager: any LocationManaging) {
        self.manager = manager
        self.authorization = Self.map(manager.authorizationStatus)
        self.isAccuracyReduced = manager.accuracyAuthorization == .reducedAccuracy
        super.init()
    }

    /// 現在地を 1 回取得する。未確認なら許可ダイアログを出し、拒否されていれば `LocationError.denied` を投げる。
    func currentCoordinate() async throws -> Coordinate {
        switch Self.map(manager.authorizationStatus) {
        case .denied:
            authorization = .denied
            throw LocationError.denied
        case .notDetermined, .authorized:
            break
        }
        return try await withCheckedThrowingContinuation { continuation in
            waiters.append(continuation)
            // 2 件目以降は 1 件目の問い合わせ結果をそのまま待つ。
            guard waiters.count == 1 else { return }
            startRequest()
        }
    }

    /// Info.plist の `NSLocationTemporaryUsageDescriptionDictionary` に書いた、正確な位置を頼む理由の名前。
    static let fullAccuracyPurposeKey = "NearbyShops"

    /// 「正確な位置」がオフのときに、今回だけ正確な位置を使ってよいかを OS に頼む（OS の確認が出る）。
    /// 設定アプリで「正確な位置」を探してオンにしてもらうより、その場で 1 回押すだけで済む。許可されると、アプリを
    /// 閉じるまで正確な位置になる。結果は `isAccuracyReduced` に入る。
    func requestFullAccuracy() async {
        guard isAccuracyReduced else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            // 完了はどのスレッドで呼ばれるかが決まっていないので、continuation を戻すことだけをする。
            manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: Self.fullAccuracyPurposeKey) { _ in
                continuation.resume()
            }
        }
        // 許可しなかったときもエラーにはならないので、結果は精度の許可を読み直して決める。
        isAccuracyReduced = manager.accuracyAuthorization == .reducedAccuracy
    }

    private func startRequest() {
        switch Self.map(manager.authorizationStatus) {
        case .authorized:
            manager.requestLocation()
        case .notDetermined:
            // 結果は handleAuthorizationChange で受け取り、許可されたらそこで位置取得に進む。
            manager.requestWhenInUseAuthorization()
        case .denied:
            finish(.failure(LocationError.denied))
        }
    }

    /// 許可の状態を CoreLocation から読み直す。アプリに戻ってきたときに呼ぶ。
    /// 設定アプリで許可を変えて戻ると、変わったという通知が届くまでに 1〜2 秒かかることがあり、その間は古い状態の
    /// 画面（「位置情報がオフ」の案内）が残ってしまう。通知を待たずに自分から読み直して、すぐ画面に反映する。
    func refreshAuthorization() {
        handleAuthorizationChange(manager.authorizationStatus)
    }

    // MARK: - CoreLocation からの通知（テストからも直接呼ぶ）

    /// 許可の状態が変わったときの処理。精度の許可（正確な位置のオン・オフ）が変わったときも、
    /// CoreLocation は同じ通知を送るので、ここでまとめて読み直す。
    func handleAuthorizationChange(_ status: CLAuthorizationStatus) {
        authorization = Self.map(status)
        isAccuracyReduced = manager.accuracyAuthorization == .reducedAccuracy
        guard !waiters.isEmpty else { return }
        switch authorization {
        case .authorized:
            manager.requestLocation()
        case .denied:
            finish(.failure(LocationError.denied))
        case .notDetermined:
            // ダイアログの回答待ち。何もしない。
            break
        }
    }

    func handleLocations(_ locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let coordinate = Coordinate(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude
        )
        lastCoordinate = coordinate
        // アプリを開いたまま設定で「正確な位置」を変えると、精度の知らせより先に位置が届くことがある。届いた位置が
        // どちらの精度かを案内と食い違わせないよう、位置を受け取るたびに読み直す。
        isAccuracyReduced = manager.accuracyAuthorization == .reducedAccuracy
        finish(.success(coordinate))
    }

    func handleFailure(_ error: any Error) {
        if (error as? CLError)?.code == .denied {
            authorization = .denied
            finish(.failure(LocationError.denied))
        } else {
            finish(.failure(LocationError.unavailable))
        }
    }

    private func finish(_ result: Result<Coordinate, any Error>) {
        let pending = waiters
        waiters.removeAll()
        for waiter in pending {
            waiter.resume(with: result)
        }
    }

    private static func map(_ status: CLAuthorizationStatus) -> LocationAuthorization {
        switch status {
        case .authorizedWhenInUse, .authorizedAlways: .authorized
        case .denied, .restricted: .denied
        case .notDetermined: .notDetermined
        @unknown default: .notDetermined
        }
    }
}

// CLLocationManager は生成したスレッド（ここではメインスレッド）の RunLoop で delegate を呼ぶ。
// delegate のメソッドは nonisolated として宣言する必要があるが、実際には必ずメインスレッドで
// 呼ばれるので、assumeIsolated でメインアクター上の処理に渡す。
extension LocationProvider: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated { handleAuthorizationChange(status) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated { handleLocations(locations) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        MainActor.assumeIsolated { handleFailure(error) }
    }
}
