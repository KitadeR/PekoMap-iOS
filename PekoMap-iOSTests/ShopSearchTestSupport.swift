import Foundation
import Synchronization

@testable import PekoMap_iOS

/// 通信せずに決めた結果を返す `ShopSearching` の偽物。受け取った条件を記録し、
/// 「読み込み中」の状態を確かめられるよう、返すのを止めておくこともできる。
nonisolated final class FakeShopSearcher: ShopSearching {
    /// 1 回の検索で返すもの。`any Error` は Sendable ではないので、使う種類だけを列挙する。
    enum Outcome: Sendable {
        case success(ShopSearchResult)
        case apiError(HotPepperAPIError)
        case networkError
        case cancelled
    }

    private struct State {
        var outcomes: [Outcome]
        var queries: [ShopSearchQuery] = []
        var isPaused = false
        var waiting: CheckedContinuation<Void, Never>?
    }

    private let state: Mutex<State>

    init(_ outcomes: [Outcome]) {
        state = Mutex(State(outcomes: outcomes))
    }

    var queries: [ShopSearchQuery] { state.withLock { $0.queries } }

    /// 次の検索から、`resume()` を呼ぶまで結果を返さないようにする。
    func pause() { state.withLock { $0.isPaused = true } }

    func resume() {
        let waiting = state.withLock { state in
            state.isPaused = false
            defer { state.waiting = nil }
            return state.waiting
        }
        waiting?.resume()
    }

    func searchShops(_ query: ShopSearchQuery) async throws -> ShopSearchResult {
        let isPaused = state.withLock { state in
            state.queries.append(query)
            return state.isPaused
        }
        if isPaused {
            await withCheckedContinuation { continuation in
                state.withLock { $0.waiting = continuation }
            }
        }
        let outcome = state.withLock { $0.outcomes.removeFirst() }
        switch outcome {
        case .success(let result): return result
        case .apiError(let error): throw error
        case .networkError: throw URLError(.notConnectedToInternet)
        case .cancelled: throw CancellationError()
        }
    }
}

/// テスト用の店舗。`Shop` は API の JSON からしか作れないので、最小限の JSON をデコードして作る。
nonisolated func makeShop(
    id: String,
    latitude: Double = 35.658,
    longitude: Double = 139.7016,
    averageBudget: String = "",
    lunch: String = ""
) throws -> Shop {
    let json = """
        {
          "id": "\(id)", "name": "店 \(id)", "logo_image": "", "address": "東京都渋谷区", "lunch": "\(lunch)",
          "lat": \(latitude), "lng": \(longitude),
          "genre": { "name": "居酒屋", "catch": "" },
          "budget": { "name": "3001～4000円", "average": "\(averageBudget)" },
          "catch": "", "access": "渋谷駅から徒歩3分", "mobile_access": "渋谷駅徒歩3分",
          "urls": { "pc": "https://www.hotpepper.jp/str\(id)/" },
          "photo": { "pc": { "l": "" }, "mobile": { "l": "" } },
          "open": "17:00～23:00", "close": "日"
        }
        """
    return try JSONDecoder().decode(Shop.self, from: Data(json.utf8))
}

/// `start` 件目から `count` 件の店を持つ 1 ページ分の結果。
nonisolated func makePage(start: Int, count: Int, total: Int) throws -> ShopSearchResult {
    let shops = try (start..<(start + count)).map { try makeShop(id: "J\($0)") }
    return ShopSearchResult(totalCount: total, start: count == 0 ? 0 : start, shops: shops)
}
