import Foundation

/// ホットペッパー API の表記ゆれを吸収するデコード処理をここに集める。
///
/// 同じ API でも項目によって数値が `"10"` のような文字列で返ったり、画像 URL が空文字で返ったりする。
/// モデルごとに個別対応すると同じ分岐が散らばるので、KeyedDecodingContainer の拡張として 1 か所にまとめる。
extension KeyedDecodingContainer {
    /// 数値・数値の文字列のどちらで来ても受け取る。
    nonisolated func decodeNumberOrNumericString<T: Decodable & LosslessStringConvertible>(
        _ type: T.Type,
        forKey key: Key
    ) throws -> T {
        if let value = try? decode(T.self, forKey: key) {
            return value
        }
        let string = try decode(String.self, forKey: key)
        guard let value = T(string) else {
            throw DecodingError.dataCorruptedError(
                forKey: key,
                in: self,
                debugDescription: "数値に変換できない文字列: \(string)"
            )
        }
        return value
    }

    /// URL の項目が無い・空文字・不正な文字列のときは nil にする。
    /// 画像が 1 枚取れないだけで店舗 1 件ごと（ひいては一覧全体が）表示できなくなるのを避けるため、失敗させない。
    nonisolated func decodeLenientURLIfPresent(forKey key: Key) throws -> URL? {
        guard let string = try decodeIfPresent(String.self, forKey: key), !string.isEmpty else {
            return nil
        }
        return URL(string: string)
    }
}
