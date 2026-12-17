// Pearlite 2：介面語言（繁體中文為原文；English、简体中文）。
// ・所有給人看的字都寫成 T("…")，插值照寫：T("已加入「\(name)」")。查對照表時插值變成 {0}、{1}…
// ・引擎送來的字：範本、設定的名稱在收到時用 tr() 翻；提示、錯誤由引擎自己翻（engine/i18n.py，同一份對照表）
// ・對照表在打包時產生（l10n/build.py）：English 是 l10n/en.json；简体是系統的繁→簡轉換＋大陸用語（zh-Hans-terms.json）
//   少翻了哪一句，打包時會列出來
import Foundation

/// 介面文字：記住原文（插值換成 {0}、{1}…）和插值的內容
struct UIText: ExpressibleByStringInterpolation {
    let key: String, args: [String]
    struct StringInterpolation: StringInterpolationProtocol {
        var key = "", args: [String] = []
        init(literalCapacity: Int, interpolationCount: Int) {}
        mutating func appendLiteral(_ s: String) { key += s }
        mutating func appendInterpolation<V>(_ v: V) { key += "{\(args.count)}"; args.append(String(describing: v)) }
    }
    init(stringLiteral s: String) { key = s; args = [] }
    init(stringInterpolation i: StringInterpolation) { key = i.key; args = i.args }
}

/// 照目前的介面語言翻一段字
func T(_ s: UIText) -> String { s.args.isEmpty ? L10n.tr(s.key) : L10n.fill(L10n.tr(s.key), s.args) }

enum L10n {
    /// 目前用的語言：zh-Hant／zh-Hans／en（照設定 › 一般 › 語言，或系統）
    static let lang: String = {
        let l = Bundle.main.preferredLocalizations.first ?? "zh-Hant"
        if l.hasPrefix("en") { return "en" }
        if l.hasPrefix("zh-Hans") || l == "zh-CN" { return "zh-Hans" }
        return "zh-Hant"
    }()

    private static let en: [String: String] = load("en") ?? [:]
    private static let hansTable: [String: String] = lang == "zh-Hans" ? load("zh-Hans") ?? [:] : [:]
    private static let terms: [[String]] = load("zh-Hans-terms") ?? []

    /// 列舉用的標點
    static var comma: String { lang == "en" ? ", " : "、" }
    static var semicolon: String { lang == "en" ? "; " : "；" }

    /// 把 {0}、{1}… 換成內容；英文單複數寫成 {0|figure|figures}（只印單字，照第 0 個數字選）
    static func fill(_ template: String, _ args: [String]) -> String {
        var out = "", rest = Substring(template)
        while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
            out += rest[..<open]
            let parts = rest[rest.index(after: open)..<close].split(separator: "|", omittingEmptySubsequences: false)
            if let i = parts.first.flatMap({ Int($0) }), args.indices.contains(i) {
                out += parts.count == 3 ? (args[i] == "1" ? String(parts[1]) : String(parts[2])) : args[i]
            } else { out += rest[open...close] }
            rest = rest[rest.index(after: close)...]
        }
        return out + rest
    }

    private static func load<T: Decodable>(_ name: String) -> T? {
        guard let u = Bundle.main.url(forResource: name, withExtension: "json"), let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }

    /// 繁體 → 简体（字＋用詞）
    static func hans(_ s: String) -> String {
        var t = s.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? s
        for p in terms where p.count == 2 { t = t.replacingOccurrences(of: p[0], with: p[1]) }
        return t
    }

    /// 翻一段字（沒有對照的維持原文）。「$ylabel|平均值」這種只翻「|」後面的備用字
    static func tr(_ s: String) -> String {
        if lang == "zh-Hant" || s.isEmpty { return s }
        if s.hasPrefix("$"), let bar = s.firstIndex(of: "|") {
            return String(s[...bar]) + tr(String(s[s.index(after: bar)...]))
        }
        if lang == "zh-Hans" { return hansTable[s] ?? hans(s) }
        return en[s] ?? en[s.trimmingCharacters(in: .whitespaces)].map { s.hasSuffix(" ") ? $0 + " " : $0 } ?? s
    }

    // ── 預設名稱（範本名、新論文、新彙整、未命名，後面可以接「 2」）：檔案裡存英文，畫面照目前語言；
    //    使用者自己取的名字照原樣存、照原樣顯示
    private static var defaultNames: [String: String] = [:]      // 任何語言的寫法 → 繁體原文

    static func registerDefaults(_ hant: [String]) {
        for h in hant {
            defaultNames[h] = h
            defaultNames[hans(h)] = h
            if let e = en[h] { defaultNames[e] = h }
        }
    }

    private static func split(_ s: String) -> (String, String) {
        if let r = s.range(of: #" \d+$"#, options: .regularExpression) { return (String(s[..<r.lowerBound]), String(s[r])) }
        return (s, "")
    }

    /// 畫面上的名字：預設名稱照目前語言，其他照原樣
    static func display(_ s: String) -> String {
        let (b, n) = split(s)
        guard let h = defaultNames[b] else { return s }
        return tr(h) + n
    }

    /// 存檔用的名字：預設名稱一律英文，其他照原樣
    static func canonical(_ s: String) -> String {
        let (b, n) = split(s)
        guard let h = defaultNames[b] else { return s }
        return (en[h] ?? h) + n
    }

    /// 引擎回覆（範本規格、點圖的區域）：只翻給人看的欄位，鍵、id、預設值、表格內容都不動
    static func translateReply(_ x: Any, key: String? = nil) -> Any {
        if lang == "zh-Hant" { return x }
        let textKeys: Set<String> = ["name", "desc", "title", "section", "help", "placeholder", "addTitle"]
        if let d = x as? [String: Any] {
            var out: [String: Any] = [:]
            for (k, v) in d {
                // 預設值、範例、圖裡的表格內容不翻（輸入方式底下的表格規格是陣列，照樣翻標題）
                if k == "defaults" || k == "examples" || k == "rows" || (k == "tables" && v is [String: Any]) || (k == "columns" && v is [String]) {
                    out[k] = v; continue
                }
                if let s = v as? String, textKeys.contains(k) { out[k] = tr(s); continue }
                if k == "choices", let cs = v as? [[Any]] {
                    out[k] = cs.map { c in c.enumerated().map { i, e in i == 1 ? (e as? String).map(tr) ?? e : e } }
                    continue
                }
                out[k] = translateReply(v, key: k)
            }
            return out
        }
        if let a = x as? [Any] { return a.map { translateReply($0, key: key) } }
        return x
    }
}

extension URL {
    /// 圖、專案在畫面上的名字（檔名；預設名稱照目前語言）
    var pearliteName: String { L10n.display(deletingPathExtension().lastPathComponent) }
}
