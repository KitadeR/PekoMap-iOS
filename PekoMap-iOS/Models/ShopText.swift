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

    /// アクセスの文。半角カナを全角に直し、空か記号だけなら nil にする。
    ///
    /// アクセスは掲載に必須の項目らしく、書くことが無いお店は「-」「_」「＿」のような記号だけを入れている
    /// （本物の API の 2,101 件で 9 件）。そのまま出すと情報があるように見えて意味が分からないので、空と同じに扱い、
    /// 画面では「アクセス情報なし」と出す。文字や数字が 1 つでもあれば、短くてもお店が書いた情報として残す。
    static func access(_ text: String) -> String? {
        guard let result = nonEmpty(fullWidthKatakana(text)) else { return nil }
        let hasLetterOrDigit = result.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
        return hasLetterOrDigit ? result : nil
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

    /// 平均予算の文から、ランチの値段を「¥1,000〜1,500」の形で取り出す。読み取れなければ nil。
    ///
    /// ランチの値段は API の決まった項目に無く、お店が書く平均予算の文（`budget.average`）にだけある。書き方は
    /// お店ごとに違う（「ランチ2000円、ディナー4000円」「【ランチ】4000円～4999円」「1200円(ランチ平均）」など）。
    /// 本物の API の 600 件では、ランチをしているお店の 43% にだけ書いてあった（2026-11-30）。読み取れない店は
    /// 値段を出さない（一覧・カードには分かる情報だけを出す、と決めたため）。
    static func lunchPrice(_ average: String) -> String? {
        // 全角の数字・「～」を半角にそろえ、桁区切りのカンマを外してから読む。
        let text = average.precomposedStringWithCompatibilityMapping.replacingOccurrences(of: ",", with: "")
        let after = /ランチ[^0-9]{0,8}(\d{3,5})円?(?:\s*[~〜\-－]\s*(\d{3,5}))?(\s*円?\s*[~〜])?/
        let before = /(\d{3,5})円?(?:\s*[~〜\-－]\s*(\d{3,5}))?円?\s*[（(]?\s*ランチ/
        let low: Int
        var high: Int?
        var isOpenEnded = false
        if let match = text.firstMatch(of: after), let value = Int(match.output.1) {
            low = value
            high = match.output.2.flatMap { Int($0) }
            isOpenEnded = high == nil && match.output.3 != nil
        } else if let match = text.firstMatch(of: before), let value = Int(match.output.1) {
            low = value
            high = match.output.2.flatMap { Int($0) }
        } else {
            return nil
        }
        // 「ランチ営業 11 時から」のような、値段ではない数字を拾わないよう、ランチとしてありえる金額だけにする。
        guard (200...20_000).contains(low) else { return nil }
        if let high, high > low {
            return "¥\(yen(low))〜\(yen(high))"
        }
        return isOpenEnded ? "¥\(yen(low))〜" : "¥\(yen(low))"
    }

    /// 金額の桁区切り。端末の言語の設定で書き方が変わらないよう、日本の書き方に固定する。
    private static func yen(_ value: Int) -> String {
        value.formatted(.number.grouping(.automatic).locale(Locale(identifier: "ja_JP")))
    }
}
