import CoreLocation

@testable import PekoMap_iOS

/// 権限の状態と CoreLocation への要求を記録するだけの偽物。
/// `LocationProvider` と、それを使う ViewModel のテストで共有する。
final class FakeLocationManager: LocationManaging {
    var authorizationStatus: CLAuthorizationStatus
    var accuracyAuthorization: CLAccuracyAuthorization
    private(set) var authorizationRequestCount = 0
    private(set) var locationRequestCount = 0
    private(set) var fullAccuracyPurposeKeys: [String] = []
    /// 正確な位置を頼まれたときに、使う人が「1 回だけ許可」を押したことにするか。
    var grantsFullAccuracy = true

    init(status: CLAuthorizationStatus, accuracy: CLAccuracyAuthorization = .fullAccuracy) {
        authorizationStatus = status
        accuracyAuthorization = accuracy
    }

    func requestWhenInUseAuthorization() { authorizationRequestCount += 1 }
    func requestLocation() { locationRequestCount += 1 }

    func requestTemporaryFullAccuracyAuthorization(
        withPurposeKey purposeKey: String, completion: (@Sendable ((any Error)?) -> Void)?
    ) {
        fullAccuracyPurposeKeys.append(purposeKey)
        if grantsFullAccuracy {
            accuracyAuthorization = .fullAccuracy
        }
        completion?(nil)
    }
}

/// Task で始めた呼び出しが、continuation を登録するところまで進むのを待つ。
/// 子タスクの実行開始タイミングはスケジューラ次第なので、1 回の yield だけでは足りないことがある。
func settle() async {
    for _ in 0..<50 { await Task.yield() }
}
