// Pearlite 2：資料模型。範本規格（Spec）由 Python 引擎提供，App 照它生成介面。
import Foundation

/// 任意 JSON 值（設定項目的值可能是字串、數字、布林、範圍陣列或 null）
enum JSONValue: Codable, Equatable {
    case string(String), number(Double), bool(Bool), array([JSONValue]), object([String: JSONValue]), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let d = try? c.decode(Double.self) { self = .number(d) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let d): try c.encode(d)
        case .bool(let b): try c.encode(b)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        case .null: try c.encodeNil()
        }
    }

    var string: String? { if case .string(let s) = self { return s }; return nil }
    var number: Double? {
        if case .number(let d) = self { return d }
        if case .string(let s) = self { return Double(s) }
        return nil
    }
    var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
    var range: (Double, Double)? {
        if case .array(let a) = self, a.count == 2, let lo = a[0].number, let hi = a[1].number { return (lo, hi) }
        return nil
    }
}

/// 一張表格：欄名＋每列的字串（照使用者打的樣子存）
struct TableData: Codable, Equatable {
    var columns: [String]
    var rows: [[String]]
}

/// 一張圖庫
struct Doc: Codable, Equatable {
    var id: String? = nil         // 固定編號（改名也不變；拼版、專案用它連到這張圖）
    var template: String
    var name: String
    var mode: String
    var tables: [String: TableData]
    var options: [String: JSONValue]

    func tableKey(_ key: String) -> String { "\(mode):\(key)" }
}

// ── 範本規格 ──────────────────────────────────────────────────────────
/// 表格的一欄：key＝內部名稱（存檔用），title＝顯示的欄名
struct ColumnSpec: Codable {
    let key: String?; let title: String; let kind: String
    var width: Double? = nil      // 欄寬（沒給就照種類）
    var key2: String? = nil       // 「範圍」欄：最大值存在哪一欄
    var help: String? = nil
    var format: String? = nil     // rich 欄可以用的格式："sub"＝只有下標、"sub,italic"＝下標＋斜體；nil＝全部
    var source: String? = nil     // kind "pick"：選項是哪張表的標籤頁（例如差熱的箭頭標在哪條曲線）
}
/// 可以自己選符號（平常自動）：by＝"group" 右鍵標籤頁，或欄名＝右鍵那一列；option＝存在哪個設定（{名稱: 符號}）
struct MarkerSpec: Codable { let by: String; let option: String }
struct ExtraSpec: Codable { let kind: String; let prefix: String; let addTitle: String; let editableHeader: Bool }
/// 標籤頁分組（例如每種材料一頁）：key＝分組那一欄，新增一頁時名稱＝prefix＋下一個字母或數字
struct GroupSpec: Codable { let key: String; let title: String; let prefix: String; let next: String; let copy: [String] }
struct TableSpec: Codable {
    let key: String; let title: String; let columns: [ColumnSpec]; let extra: ExtraSpec?; let group: GroupSpec?
    let hidden: [String]?           // 存在表格裡、但在別的區塊編輯的欄（雷達圖的顯示名稱、範圍…）
    let bulk: Bool?                 // 數據點很多（光譜）：只顯示前幾列和摘要，整批用匯入／貼上換
    let toggle: String?             // 這張表有開關（設定項目的 key）：開了才有表格、圖上才畫（標準卡片、內插小圖）
    let markers: MarkerSpec?        // 右鍵可以自己選符號
    let hideIf: [String: [String]]? // 這些設定都符合時整張表不顯示（例如線掃疊在照片上就不用區域）
    let auto: Bool?                 // 不匯入／貼上／識圖，而是照別的數據「自動判斷」（線掃的區域）
    let options: [String]?          // 跟著這張表的設定（放在表格下面，例如區域的「交界虛線」）
    let hideOption: String?         // 表格下面一排小膠囊：哪些欄不畫（線掃的元素），存在這個設定
}
/// 每一列自己的設定（雷達圖的每個維度：顯示名稱、範圍、越小越好）
struct RowsSectionSpec: Codable { let table: String; let title: String; let columns: [ColumnSpec] }
/// 輸入方式；store＝數據存在哪張表（「無誤差棒」和「輸入誤差值」共用 mean）
struct ModeSpec: Codable, Identifiable { let id: String; let name: String; let store: String?; let tables: [TableSpec] }
struct OptionSpec: Codable, Identifiable {
    let key: String; let title: String; let kind: String; let section: String
    let choices: [[String]]?; let help: String?; let modes: [String]?
    let requires: String?           // 要另一個開關打開才顯示（例如曲線類型要先勾「擬合曲線」）
    let groups: String?             // "single"＝只有一組時才顯示、"multi"＝多組時才顯示（柱狀圖）
    var placeholder: String? = nil  // 空白時顯示的灰字（例如高寬比「自動」）
    var showIf: [String: [String]]? = nil   // 只有別的設定是這些值時才顯示（例如線掃「疊加」才有圖例）
    var hideIf: [String: [String]]? = nil   // 這些設定都符合時不顯示（"@set"＝有值，例如疊在照片上就不用 Y 軸）
    var sep: String? = nil          // 一排按鈕中間的分隔字（對數刻度「X 軸 / Y 軸」）
    var colorModes: [String]? = nil // 「顏色」有哪幾種：palette 配色、black 黑色、cmap 色帶（沒寫＝三種都有）
    var id: String { key }
}
struct Spec: Codable, Identifiable {
    let id: String; let file: String; let name: String; let icon: String; let desc: String
    let modes: [ModeSpec]; let options: [OptionSpec]; let defaults: Doc
    let examples: [ExampleSpec]?
    let rowsSection: RowsSectionSpec?
    let figures: String?            // 拼版：這張表是「每一格放哪張圖」，用子圖清單編輯
    let modeSwitch: String?         // 放在「數據」最上面當分段切換鈕的設定（例如線掃的排列）
    let photo: PhotoSpec?           // 可以加一張照片（線掃：照片條、疊在照片上），和可以加入的表格並列
}
/// 照片：存在哪個設定（相對路徑）；掃描線存在 scan／strip_h／curve_h
struct PhotoSpec: Codable {
    let key: String; let title: String
    let stripRatio: Double?         // 照片條在圖上的高÷掃描範圍的寬（固定）；鎖定比例時框選也用這個比例
    let role: String?               // "micrograph"＝照片＋比例尺範本（裁切、量比例尺）；沒有＝線掃的照片
    let refMM: Double?              // 放大倍率換算：1× 時的視野寬（mm），SEM 傳統上 127 mm
}
/// 範例數據：「換回範例」時用（表格＋和數據有關的軸設定）
struct ExampleSpec: Codable { let name: String; let tables: [String: TableData]; let options: [String: JSONValue] }
struct PaletteSpec: Codable, Identifiable { let id: String; let name: String; let colors: [String] }
struct SpecsReply: Codable { let specs: [Spec]; let palettes: [PaletteSpec]; var cmaps: [PaletteSpec]? = nil }

/// 圖上一個可以點的東西（引擎畫圖時一起回報）。rect＝[左, 上, 右, 下]，是圖片寬高的比例。
/// kind：panel＝點了出現設定卡片（keys 是要顯示的設定）、text＝直接改那段字、cell＝直接改表格裡的一格、
///       sub＝拼版的一格（row＝第幾格：換圖、打開來改）
struct Hit: Codable, Equatable, Identifiable {
    let id: String; let kind: String; let keys: [String]; let title: String; let rect: [Double]
    let data: Bool?; let table: String?; let row: Int?; let col: Int?
    let value: Double?              // boundary：這條交界的 X 值
    let xmap: [Double]?             // boundary：[圖寬比例, X 值, 圖寬比例, X 值]（拖的時候換算）
    let drag: String?               // 可以拖的文字：位置存在哪個設定（[dx, dy] pt）
    let base: [Double]?             // 可以拖的文字：現在離錨點幾 pt
    let figpt: [Double]?            // 整張圖幾 pt（拖的距離換算用）
    let strip: [Double]?            // 照片條：[X 軸起, X 軸訖, 掃描起, 掃描訖]（微調時 App 自己先畫）
    let rot: [Double]?              // 立體圖的繪圖區：[仰角, 方位角]（拖動旋轉）
    func contains(_ x: Double, _ y: Double) -> Bool {
        rect.count == 4 && x >= rect[0] && x <= rect[2] && y >= rect[1] && y <= rect[3]
    }
}

/// 視窗底部的提示（取代跳出來的對話框）
struct Toast: Equatable {
    let id = UUID()
    var text: String
    var actionTitle: String? = nil
    var files: [URL] = []
}

/// 選單、快捷鍵送給表格的指令
struct TableCommand: Equatable {
    enum Action { case importFile, paste, snap }
    let id = UUID()
    let action: Action
    var url: URL? = nil             // 匯入：直接用這個檔案（拖進來的、資料夾裡的），不跳選檔視窗
}

// ── 專案：一篇論文、或一份彙整（畢業論文、申報書、綜述）要用的圖 ─────────────────
/// 存在 專案/名稱.json。圖只是參照（id:固定編號），同一張圖可以在好幾個專案裡；樣式在匯出時統一套用，原圖不改
struct Project: Codable, Equatable {
    var id: String
    var name: String
    var kind: String                      // paper＝論文（Figure 1…、補充資料 Figure S1…）；collection＝彙整（可以放整篇論文當一章）
    var numbering: String?                // 彙整：flat＝Figure 1, 2…；chapter＝Figure 2.1（照章節標題分）
    var label: String?                    // 編號寫法：Figure（預設）、Fig.、圖（中文學位論文：圖 3-2）
    var folder: String?                   // 連結的資料夾（照片、數據放的地方；Pearlite 只讀，不搬不改）
    var style: [String: JSONValue]?       // 統一樣式：journal、typeface、font、panel_style（沒設＝照每張圖自己的）
    var items: [ProjectItem]
    var formats: [String]? = nil          // 匯出的格式（沒設＝PDF＋PNG）
    var autoExport: Bool? = nil           // 存檔時自動更新 output 裡的 Figure 檔（Word「連結至檔案」會跟著換）
    var ignore: [String]? = nil           // 投稿前檢查：標成「沒問題」的項目
    var exportDir: String? = nil          // 匯出到指定資料夾（沒設＝資料夾的 Exports／專案名稱）
}

struct ProjectItem: Codable, Equatable, Hashable {
    var t: String                         // fig＝一張圖、si＝補充資料從這裡開始、head＝章節標題、proj＝整篇論文（彙整用）
    var ref: String?                      // fig：id:…；proj：proj:…
    var s: String?                        // head：標題文字
}
