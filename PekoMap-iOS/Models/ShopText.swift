import Foundation

/// API が返す文字を、画面に出す形に整える。一覧と詳細で同じ処理を使うため、ここ 1 か所にまとめる。
///
/// どの直し方も、実際の API の値（渋谷・新宿・梅田の 600 件）で確かめた表記ゆれに合わせている（#8 のコメント）。
nonisolated enum ShopText {
    /// 空文字や空白だけの値を nil にそろえる。API は値が無い項目を空文字で返すため。
    static func nonEmpty(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// アクセスの文。半角カナを全角に直し、空なら nil にする。
    static func access(_ text: String) -> String? {
        nonEmpty(fullWidthKatakana(text))
    }

    /// 半角カナ（と半角の「｢｣､｡」）の並びだけを全角に直す。
    ///
    /// `mobile_access` は半角カナで返ることが多い（600 件中 227 件）。文字全体を NFKC で変換すると、
    /// 全角の「～」や「（）」まで半角になって見た目が変わるので、半角カナの並びだけを NFKC で変換する。
    /// 並びごと変換するのは、「ﾌﾞ」のように濁点が別の文字になっているものを 1 文字の「ブ」にまとめるため。
    static func fullWidthKatakana(_ text: String) -> String {
        // Swift の正規表現は、ふだん見た目の 1 文字（Character）ごとに比べる。「ﾌﾞ」は 2 つのコード（ﾌ と ﾞ）で
        // 1 文字になるので、そのままだと半角カナの範囲に当てはまらず変換されない（単体テストで見つけた）。
        // そのため、コード（Unicode スカラー）ごとに比べるようにする。
        let halfWidthKatakana = /[\u{FF61}-\u{FF9F}]+/.matchingSemantics(.unicodeScalar)
        return text.replacing(halfWidthKatakana) { match in
            String(match.output).precomposedStringWithCompatibilityMapping
        }
    }

    /// 営業時間の文。時間帯の切れ目と、曜日のまとまりの前で改行し、空なら nil にする。
    ///
    /// API の営業時間はお店が書く 1 つの文で、改行が入っていない。そのため「11:00～16:3017:00～23:00」のように
    /// 2 つの時間帯がつながって見える店がある（600 件中 22 件）。曜日のまとまりが複数ある店も 1 つの長い文になって
    /// 読みにくいので、次の 3 か所で改行する。
    static func openingHours(_ text: String) -> String? {
        guard var result = nonEmpty(text) else { return nil }
        // 1. 時刻のすぐあとに次の時刻が続くところ（「16:3017:00」）。分は必ず 2 桁なので、ここで区切れる。
        result = result.replacing(/(\d{1,2}[:：]\d{2})(?=\d{1,2}[:：]\d{2})/) { match in
            "\(match.output.1)\n"
        }
        // 2. ラストオーダーのカッコのあとに次の時間帯が続くところ（「）17:00～」）。1 と見た目をそろえる。
        result = result.replacing(/([）)])\s*(?=\d{1,2}[:：]\d{2})/) { match in
            "\(match.output.1)\n"
        }
        // 3. 時刻やカッコのあとに、次の曜日のまとまりが続くところ（「23:00土、日、祝日:」「）土、日:」）。
        result = result.replacing(/([\d）)])\s*(?=(?:[月火水木金土日]|祝前日|祝日)[^:：\n]{0,20}[:：])/) { match in
            "\(match.output.1)\n"
        }
        return result
    }
}
