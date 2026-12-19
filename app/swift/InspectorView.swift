// Pearlite 2：右邊的設定面板。照範本規格自動生成：數據（表格）＋軸＋外觀。
import SwiftUI

struct InspectorView: View {
    @EnvironmentObject var store: Store
    /// 放在玻璃面板裡時，表單自己的底色拿掉
    var glass = false
    /// 收起來的區塊（記住，下次打開還是一樣）
    @State private var collapsed: Set<String> = Set((UserDefaults.standard.string(forKey: "collapsedSections") ?? "").split(separator: "|").map(String.init))

    var body: some View {
        if let spec = store.spec, store.doc != nil {
            groupedStyle(spec)
        } else {
            ContentUnavailableView(T("選一個範本"), systemImage: "chart.bar", description: Text(T("從左邊挑一個範本開始")))
        }
    }

    private func groupedStyle(_ spec: Spec) -> some View {
        Form {
            Section { DataSection() } header: { DataHeader() }
            if let rs = spec.rowsSection {
                Section(isExpanded: expanded(rs.title)) { DimensionTable(rs: rs) }
                header: { CollapsibleHeader(title: rs.title, collapsed: isCollapsed(rs.title)) { toggle(rs.title) } }
            }
            ForEach(sections(spec), id: \.self) { sec in
                Section(isExpanded: expanded(sec)) { ForEach(options(spec, sec)) { o in OptionRow(opt: o) } }
                header: { CollapsibleHeader(title: sec, collapsed: isCollapsed(sec)) { toggle(sec) } }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(glass ? .hidden : .automatic)
    }

    private func isCollapsed(_ s: String) -> Bool { collapsed.contains(s) }
    private func expanded(_ s: String) -> Binding<Bool> {
        Binding(get: { !isCollapsed(s) }, set: { v in if v == isCollapsed(s) { toggle(s) } })
    }
    private func toggle(_ s: String) {
        var c = collapsed
        if c.contains(s) { c.remove(s) } else { c.insert(s) }
        withAnimation(.easeInOut(duration: 0.3)) { collapsed = c }
        UserDefaults.standard.set(c.sorted().joined(separator: "|"), forKey: "collapsedSections")
    }

    /// 有開關的表格，開關放在「數據」裡（表格正上方），下面的區塊就不再重複
    private func visible(_ spec: Spec) -> [OptionSpec] {
        var toggles = Set(spec.modes.flatMap { $0.tables.compactMap(\.toggle) })
        if let m = spec.modeSwitch { toggles.insert(m) }      // 切換鈕放在「數據」最上面
        toggles.formUnion(spec.modes.flatMap { $0.tables.flatMap { $0.options ?? [] } })   // 跟著表格的設定放在表格下面
        return store.visibleOptions(spec.options).filter { !toggles.contains($0.key) }
    }
    private func sections(_ spec: Spec) -> [String] {
        var seen: [String] = []
        for o in visible(spec) where !seen.contains(o.section) { seen.append(o.section) }
        // 拼版的「對齊」：兩張以上圖表（座標軸對齊）或兩張以上照片（標註、比例尺、放大區域連線）才用得到，才顯示
        if spec.id == "multi", store.multiPhotoCount() < 2, store.multiChartCount() < 2 { seen.removeAll { $0 == T("對齊") } }
        return seen
    }
    private func options(_ spec: Spec, _ sec: String) -> [OptionSpec] {
        visible(spec).filter { $0.section == sec && !(spec.id == "multi" && $0.key == "zoom_lines" && store.multiPhotoCount() < 2) }
    }
}

// ── 可以收合的區塊標題（像 Xcode、Keynote 的檢閱器）：箭頭是系統的，整條標題也都可以點 ──
struct CollapsibleHeader: View {
    let title: String
    let collapsed: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(collapsed ? T("展開") : T("收合"))
    }
}

// ── 雷達圖：每個維度的設定排成一張橫向表格（和上面的數據表一樣，可以左右捲）─────────
// 維度｜單位｜範圍｜越小越好；和數據表是同一張表的同幾列，改名稱兩邊一起變
struct DimensionTable: View {
    let rs: RowsSectionSpec
    @EnvironmentObject var store: Store

    var body: some View {
        let t = store.table(rs.table)
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 4, verticalSpacing: 3) {
                GridRow {
                    ForEach(rs.columns, id: \.title) { c in
                        ColumnHeader(title: c.title, align: Self.align(c), width: Self.width(c), help: c.help)
                    }
                }
                ForEach(Array(t.rows.indices), id: \.self) { r in
                    GridRow { ForEach(rs.columns, id: \.title) { c in cell(r, c) } }
                }
            }
            .padding(.vertical, 2)
        }
    }

    static func align(_ c: ColumnSpec) -> Alignment {
        switch c.kind { case "number", "range": return .trailing; case "check": return .center; default: return .leading }
    }
    static func width(_ c: ColumnSpec) -> CGFloat {
        if let w = c.width { return w }
        switch c.kind { case "range": return 128; case "check": return 64; case "number": return 68; case "rich": return 140; default: return 100 }
    }

    @ViewBuilder private func cell(_ r: Int, _ c: ColumnSpec) -> some View {
        let key = c.key ?? ""
        switch c.kind {
        case "rich":
            RichBox(text: store.cell(rs.table, r, key), cell: true).frame(width: Self.width(c))
        case "range":
            HStack(spacing: 4) {
                numberField(store.cell(rs.table, r, key))
                Text("–").foregroundStyle(.secondary)
                numberField(store.cell(rs.table, r, c.key2 ?? ""))
            }
            .frame(width: Self.width(c), alignment: .trailing)
            .help(T("空白時自動"))
        case "check":
            let b = store.cell(rs.table, r, key)
            Toggle("", isOn: Binding(get: { Self.truthy(b.wrappedValue) }, set: { b.wrappedValue = $0 ? "是" : "" }))
                .labelsHidden().toggleStyle(.checkbox)
                .frame(width: Self.width(c))
        default:
            TextField("", text: store.cell(rs.table, r, key))
                .labelsHidden()
                .textFieldStyle(.roundedBorder).font(.callout)
                .frame(width: Self.width(c))
        }
    }

    private func numberField(_ b: Binding<String>) -> some View {
        TextField("", text: b, prompt: Text(T("自動")))
            .labelsHidden()
            .textFieldStyle(.roundedBorder).font(.callout.monospacedDigit())
            .multilineTextAlignment(.trailing)
            .frame(width: 56)
    }

    static func truthy(_ s: String) -> Bool {
        ["是", "y", "yes", "1", "true", "v", "✓"].contains(s.trimmingCharacters(in: .whitespaces).lowercased())
    }
}

/// 表格的欄名（數據表和雷達圖維度表共用）：對齊跟著內容走——文字欄靠左、數字欄靠右、勾選欄置中，
/// 縮排 6 點＝格子裡文字的內距，表頭邊緣和資料邊緣在同一條線上（試過全部置中、全部靠左，都比較亂）
struct ColumnHeader: View {
    let title: String
    let align: Alignment
    let width: CGFloat
    var help: String? = nil

    var body: some View {
        Text(RichCodec.display(title)).foregroundStyle(.secondary)
            .lineLimit(1).minimumScaleFactor(0.8)                    // 稍長的欄名（Background、Temperature）縮一點，不截斷
            .padding(.leading, align == .leading ? 6 : 0)
            .padding(.trailing, align == .trailing ? 6 : 0)
            .frame(width: width, alignment: align)
            .help(help ?? String(RichCodec.display(title).characters))
    }
}

// ── 「數據」標題列：換回範例數據、清空表格 ───────────────────────────────
struct DataHeader: View {
    @EnvironmentObject var store: Store
    var body: some View {
        HStack {
            Text(store.spec?.id == "multi" ? T("子圖") : T("數據"))      // 拼版放的是子圖，不是數據
            Spacer()
            Menu {
                ForEach(store.spec?.examples ?? [], id: \.name) { ex in
                    Button(ex.name) { store.askReset(.example(ex)) }
                }
                Divider()
                Button(T("清空表格"), role: .destructive) { store.askReset(.clear) }
            } label: { Label(T("範例"), systemImage: "arrow.counterclockwise") }
            .menuStyle(.borderlessButton).fixedSize()
        }
    }
}

// ── 數據：誤差棒＋表格 ─────────────────────────────────────────────────
struct DataSection: View {
    @EnvironmentObject var store: Store

    var body: some View {
        if let spec = store.spec, let doc = store.doc {
            if let r = store.pendingReset {
                HStack(spacing: 8) {
                    Text(r.message).font(.callout)
                    Spacer()
                    Button(T("取消")) { store.pendingReset = nil }
                    Button(r.button) { store.confirmReset() }.buttonStyle(.borderedProminent)
                }
                .controlSize(.small)
            }
            if let k = spec.modeSwitch, let opt = spec.options.first(where: { $0.key == k }) {
                // 排法切換（像誤差棒的「輸入」）：下面的設定跟著只留這種排法用得到的
                Picker(opt.title, selection: Binding(get: { store.currentChoice(k) }, set: { v in
                    withAnimation(.snappy(duration: 0.28)) { store.setOption(k, .string(v)) }
                })) {
                    ForEach(opt.choices ?? [], id: \.self) { c in Text(c.count > 1 ? c[1] : c[0]).tag(c[0]) }
                }
                .pickerStyle(.segmented)
                .help(opt.help ?? "")
            }
            if store.hasErrorBars {
                ErrorBarControl()
            } else if spec.modes.count > 1 {
                Picker(T("輸入方式"), selection: Binding(get: { doc.mode }, set: { store.setMode($0) })) {
                    ForEach(spec.modes) { Text($0.name).tag($0.id) }
                }
                .pickerStyle(.segmented)
            }
            let tables = (store.mode?.tables ?? []).filter(store.tableVisible)
            ForEach(tables, id: \.key) { t in
                if spec.figures == t.key {
                    FigureList(tableKey: t.key)          // 拼版：每一格放哪張圖
                } else if let k = t.toggle {
                    // 可以加入／移除的部分（標準卡片、峰位標記、內插小圖）：加入了才有表格、圖上才畫；
                    // 移除後只剩下面一顆「＋」，數據留著，再加入就回來
                    if store.tableOn(k) {
                        TableEditor(spec: t, onRemove: {
                            withAnimation(.snappy(duration: 0.3)) { store.setOption(k, .bool(false)) }
                        })
                        .id(doc.template + ":" + store.storeKey(t.key))
                        .transition(.opacity.combined(with: .move(edge: .top)))
                        // 跟著這張表的設定（例如區域的「交界虛線」）：放在表格下面，不另外一個區塊
                        ForEach(store.visibleOptions(spec.options.filter { (t.options ?? []).contains($0.key) })) { OptionRow(opt: $0) }
                    }
                } else {
                    // 用「存在哪張表」當 id：開關誤差棒時表格不會重建（目前的標籤頁不會跳掉）
                    TableEditor(spec: t, showTitle: tables.count > 1).id(doc.template + ":" + store.storeKey(t.key))
                    if let opt = t.hideOption { ColumnChips(tableKey: t.key, option: opt) }
                }
            }
            if let ps = spec.photo, store.photoPath != nil {
                if ps.role == "micrograph" {
                    MicroBlock(spec: ps)                 // 照片＋比例尺：裁切框、比例從哪裡來
                } else {
                    PhotoBlock(spec: ps)                 // 線掃：縮圖上看得到掃描線，點了在畫布上調整
                }
            }
            // 還沒加進來的部分（區域、照片…）：一排「＋」小膠囊，點一下就加入
            let chips = tables.filter { t in t.toggle.map { !store.tableOn($0) } ?? false }.map { t in
                AddChips.Item(id: t.key, title: t.title) {
                    if let k = t.toggle { withAnimation(.snappy(duration: 0.3)) { store.setOption(k, .bool(true)) } }
                    // 自動判斷的表（線掃的區域）：還是空的就直接照數據填好
                    if t.auto == true && !store.hasData(t.key) { Task { await store.autofill(t.key) } }
                }
            } + (spec.photo.flatMap { ps in store.photoPath == nil ? [AddChips.Item(id: "photo", title: ps.title) {
                Store.pickPhoto { ps.role == "micrograph" ? store.addMicrograph($0) : store.addPhoto($0) }
            }] : nil } ?? [])
            if !chips.isEmpty {
                AddChips(items: chips).transition(.opacity)
            }
        }
    }
}

/// 一個接一個排，放不下就換到下一行
struct FlowRow: Layout {
    var spacing: CGFloat = 5

    private func place(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, right: CGFloat = 0, out: [CGPoint] = []
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += row + spacing; row = 0 }
            out.append(CGPoint(x: x, y: y))
            x += s.width + spacing; row = max(row, s.height); right = max(right, x - spacing)
        }
        return (out, CGSize(width: right, height: y + row))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(proposal.width ?? .infinity, subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, place(bounds.width, subviews).points) {
            v.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }
}

// ── 要畫哪些欄（線掃的元素）：點一下關掉／打開，數據還在表格裡 ─────────────────────
struct ColumnChips: View {
    let tableKey: String
    let option: String
    @EnvironmentObject var store: Store

    var body: some View {
        let cols = Array(store.table(tableKey).columns.dropFirst())
        let hidden: [String] = {
            if case .array(let a)? = store.doc?.options[option] { return a.compactMap(\.string) }
            return []
        }()
        if cols.count > 1 {
            FlowRow(spacing: 5) {                                   // 元素多的時候自動換行（EDS 常有十幾個）
                Text(T("要畫")).font(.callout).foregroundStyle(.secondary).padding(.vertical, 2).padding(.trailing, 2)
                ForEach(cols, id: \.self) { c in
                    let on = !hidden.contains(c)
                    Button {
                        var h = hidden
                        if on { h.append(c) } else { h.removeAll { $0 == c } }
                        if h.count >= cols.count { return }           // 至少留一個
                        store.setOption(option, h.isEmpty ? .null : .array(h.map { .string($0) }))
                    } label: {
                        Text(RichCodec.display(c)).font(.callout)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .foregroundStyle(on ? Color.white : Color.secondary)
                            .background(Capsule().fill(on ? Theme.accent : Color.secondary.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .help(on ? T("點一下不畫 \(c)（數據還在）") : T("點一下畫 \(c)"))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// ── 「加入」：還沒加進來的部分排成一排虛線小膠囊，點一下就加入（表格滑進來）───────────
struct AddChips: View {
    struct Item: Identifiable { let id: String; let title: String; let action: () -> Void }
    let items: [Item]

    var body: some View {
        HStack(spacing: 6) {
            Text(T("加入")).font(.callout).foregroundStyle(.secondary)
            ForEach(items) { it in
                AddChip(title: it.title, action: it.action)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
            Spacer(minLength: 0)
        }
    }
}

struct AddChip: View {
    let title: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "plus").font(.caption.weight(.bold))
                Text(title)
            }
            .font(.callout)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .foregroundStyle(hover ? Theme.accent : Color.primary)
            .background(Capsule().fill(hover ? Theme.accent.opacity(0.12) : Color.secondary.opacity(0.06)))
            .overlay(Capsule().strokeBorder(hover ? Theme.accent.opacity(0.7) : Color.secondary.opacity(0.4),
                                            style: StrokeStyle(lineWidth: 1, dash: hover ? [] : [3, 2.5])))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .help(T("加入\(title)"))
    }
}

// ── 拼版：子圖清單（每一格放哪張圖；可以換、打開來改、上下移、拿掉）──────────────
enum SlotPane: Equatable { case types, figures, library }

struct FigureList: View {
    let tableKey: String
    @EnvironmentObject var store: Store
    @State private var openRow: Int?              // 哪一格下面展開（種類格、選圖格）
    @State private var openPane: SlotPane?
    @State private var libRows: Set<Int> = []     // 哪幾格在選「圖庫文件」（後面多一個選圖）

    var body: some View {
        let refs = FigureList.refs(store.table(tableKey))
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(refs.indices), id: \.self) { i in
                let pane = Binding<SlotPane?>(get: { openRow == i ? openPane : nil },
                                              set: { v in withAnimation(.snappy(duration: 0.22)) { openRow = v == nil ? nil : i; openPane = v } })
                let lib = Binding(get: { libRows.contains(i) }, set: { if $0 { libRows.insert(i) } else { libRows.remove(i) } })
                HStack(spacing: 8) {
                    Text(FigureList.letter(i)).font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(width: 26, alignment: .leading)
                    FigureSlot(tableKey: tableKey, row: i, pane: pane, library: lib)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if store.url(forRef: refs[i]) != nil {
                        Button { store.openFigure(refs[i]) } label: { Image(systemName: "arrow.up.forward.square") }
                            .buttonStyle(.borderless).foregroundStyle(.secondary).help(T("打開這張圖來改（改完存檔，拼版會跟著更新）"))
                    }
                    Button { FigureList.edit(store, tableKey) { $0.remove(at: i) } } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless).foregroundStyle(.tertiary).help(T("拿掉這一格"))
                }
                .padding(.vertical, 1)
                .contextMenu {
                    Button(T("往前移")) { FigureList.edit(store, tableKey) { $0.swapAt(i, i - 1) } }.disabled(i == 0)
                    Button(T("往後移")) { FigureList.edit(store, tableKey) { $0.swapAt(i, i + 1) } }.disabled(i == refs.count - 1)
                }
                if openRow == i, let p = openPane {
                    SlotPanel(tableKey: tableKey, row: i, pane: pane, library: lib, kind: p)
                        .padding(.leading, 34)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            Button(T("＋ 新增子圖")) {
                FigureList.edit(store, tableKey) { $0.append("tpl:photo") }
            }
            .buttonStyle(.tintLink).font(.caption)
            .help(T("沒選圖的格子先畫範例；也可以從圖庫或 Finder 把圖拖到畫布上，右鍵調整順序"))
        }
    }

    static func letter(_ i: Int) -> String { "(\(Character(UnicodeScalar(97 + i % 26)!)))" }

    static func refs(_ t: TableData) -> [String] {
        let ci = t.columns.firstIndex(of: "fig") ?? 0
        return t.rows.map { ci < $0.count ? $0[ci] : "" }
    }

    /// 改子圖清單（換圖、增刪、換順序）
    static func edit(_ store: Store, _ key: String, _ change: (inout [String]) -> Void) {
        var refs = refs(store.table(key))
        change(&refs)
        store.setTable(key, TableData(columns: ["fig"], rows: refs.map { [$0] }))
    }
}

/// 一格放哪張圖，全部是一樣的小卡（沒有上下箭頭）：
/// ① 種類（圖示＋名稱）② 選圖（專案／圖庫的圖示＋圖的名字；還沒選＝淡淡寫專案名稱或「圖庫」）
/// 選了「圖庫文件…」：①② 縮成只剩圖示，後面多一個 ③ 從整個圖庫選（還沒選＝空的）。點小卡在下面展開選擇。
struct FigureSlot: View {
    let tableKey: String
    let row: Int
    @Binding var pane: SlotPane?
    @Binding var library: Bool
    @EnvironmentObject var store: Store

    var body: some View {
        let c = SlotContext(store: store, tableKey: tableKey, row: row, library: library)
        HStack(spacing: 6) {
            SlotChip(active: pane == .types, help: T("種類（點一下換）")) {
                pane = pane == .types ? nil : .types
            } label: {
                FigureSlot.icon(store, c.cur).frame(width: 16, height: 16)
                if !c.libMode { Text(FigureSlot.typeName(store, c.cur)).foregroundStyle(.secondary) }
            }
            SlotChip(active: pane == .figures, help: c.libMode ? T("換回專案的圖") : (c.empty ? T("選圖") : T("換一張圖"))) {
                pane = pane == .figures ? nil : .figures
            } label: {
                Image(systemName: c.proj == nil ? "rectangle.stack" : c.projIcon)        // 選了圖庫文件時只剩這個：點它回專案的圖
                    .foregroundStyle(c.empty && !c.libMode ? .tertiary : .secondary).frame(width: 16, height: 16)
                if !c.libMode {
                    if c.empty { Text(c.proj?.name ?? T("圖庫")).foregroundStyle(.tertiary) }
                    else { Text(c.curName).foregroundStyle(c.missing ? Color.red : .primary) }
                }
            }
            if c.libMode {
                SlotChip(active: pane == .library, help: T("從整個圖庫選")) {
                    pane = pane == .library ? nil : .library
                } label: {
                    if c.isDoc {
                        Image(systemName: "rectangle.stack").foregroundStyle(.secondary).frame(width: 16, height: 16)
                        Text(c.curName).foregroundStyle(c.missing ? Color.red : .primary)
                    } else {
                        Image(systemName: "square.dashed").foregroundStyle(.tertiary).frame(width: 16, height: 16)
                        Text(" ").frame(width: 28)
                    }
                }
            }
        }
    }

    /// 圖示：選了圖庫的圖＝那張圖的範本圖示；還沒選＝那一種的圖示（淡）；本機圖片＝照片／圖表
    @ViewBuilder static func icon(_ store: Store, _ ref: String) -> some View {
        if ref.hasPrefix("filec:") { Image(systemName: "chart.bar.doc.horizontal").foregroundStyle(.secondary) }
        else if ref.hasPrefix("file:") { Image(systemName: "photo").foregroundStyle(.secondary) }
        else {
            Image(nsImage: TemplateIcon.image(store.refTemplate(ref) ?? "photo")).resizable().scaledToFit()
                .opacity(ref.hasPrefix("tpl:") || ref.isEmpty ? 0.45 : 1)
        }
    }

    static func typeName(_ store: Store, _ ref: String) -> String {
        if ref.hasPrefix("filec:") { return T("圖表") }
        let t = store.refTemplate(ref) ?? "photo"
        return store.specs.first { $0.id == t }?.name ?? t
    }
}

/// 一格的選圖資料（小卡和下面展開的選擇共用）
struct SlotContext {
    let cur: String, t: String?, chartType: Bool, chartLocal: Bool
    let all: [(name: String, ref: String)], projDocs: [(name: String, ref: String)]
    let proj: Project?, isDoc: Bool, libMode: Bool, empty: Bool, missing: Bool
    let folder: [FolderItem]
    let curName: String
    var projIcon: String { proj?.kind == "collection" ? "books.vertical" : "doc.text" }

    @MainActor init(store: Store, tableKey: String, row: Int, library: Bool) {
        let refs = FigureList.refs(store.table(tableKey))
        cur = row < refs.count ? refs[row] : ""
        chartLocal = cur.hasPrefix("filec:")
        t = chartLocal ? nil : store.refTemplate(cur)
        chartType = chartLocal || !(t == "photo" || t == "linescan")
        all = chartLocal ? store.figureKinds.charts.flatMap { store.docs(ofTemplate: $0.id) } : store.docs(ofTemplate: t ?? "photo")
        proj = store.contextProject()
        let projSet: Set<String> = proj.map { store.scope(of: $0) } ?? []
        let pd = proj == nil ? all : all.filter { projSet.contains($0.ref) }
        projDocs = pd
        isDoc = cur.hasPrefix("id:") || cur.hasPrefix("doc:")
        let c = cur
        libMode = proj != nil && (library || (isDoc && !pd.contains { $0.ref == c }))
        empty = cur.isEmpty || cur.hasPrefix("tpl:")
        missing = isDoc && store.url(forRef: cur) == nil
        folder = chartType ? [] : (proj?.folder.map { store.folderPhotos($0) } ?? [])
        curName = missing ? T("找不到：\(store.figureName(cur))") : store.figureName(cur)
    }
}

/// 小卡（種類、選圖都用這個樣子：圓角底、圖示＋字，沒有箭頭）
struct SlotChip<L: View>: View {
    let active: Bool
    let help: String
    let action: () -> Void
    @ViewBuilder let label: () -> L

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) { label() }
                .font(.caption).lineLimit(1).truncationMode(.middle)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(Capsule().fill(Color.primary.opacity(active ? 0.12 : 0.06)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// 小卡下面展開的：種類格，或選圖（縮圖格／名稱清單）
struct SlotPanel: View {
    let tableKey: String
    let row: Int
    @Binding var pane: SlotPane?
    @Binding var library: Bool
    let kind: SlotPane

    var body: some View {
        switch kind {
        case .types: TypeGrid(tableKey: tableKey, row: row) { pane = nil }
        case .figures, .library: FigurePicker(tableKey: tableKey, row: row, pane: $pane, library: $library, fromLibrary: kind == .library)
        }
    }
}

/// 種類（幾欄排開，不用往下捲）
struct TypeGrid: View {
    let tableKey: String
    let row: Int
    let done: () -> Void
    @EnvironmentObject var store: Store

    var body: some View {
        let refs = FigureList.refs(store.table(tableKey))
        let cur = row < refs.count ? refs[row] : ""
        let curT = cur.hasPrefix("filec:") ? "" : (store.refTemplate(cur) ?? "")
        let kinds = store.figureKinds
        let all = kinds.photos.sorted { $0.id == "photo" && $1.id != "photo" } + kinds.charts   // 照片在線掃前面
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)],
                  alignment: .leading, spacing: 4) {
            ForEach(all) { s in
                Button {
                    if s.id != curT { FigureList.edit(store, tableKey) { r in if row < r.count { r[row] = "tpl:" + s.id } } }
                    done()
                } label: {
                    HStack(spacing: 5) {
                        Image(nsImage: TemplateIcon.image(s.id))
                        Text(s.name).font(.callout).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 6).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: Theme.radiusSmall).fill(s.id == curT ? Theme.selectFill : Color.primary.opacity(0.04)))
                    .overlay(RoundedRectangle(cornerRadius: Theme.radiusSmall).strokeBorder(s.id == curT ? Theme.accent : .clear, lineWidth: Theme.selectLine))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// 一張圖的小縮圖：照片圖直接讀照片檔（快、不用畫）；圖表請引擎畫一張小的（畫過就記住）
struct SlotThumb: View {
    let ref: String
    var size: CGFloat = 16
    var height: CGFloat? = nil
    @EnvironmentObject var store: Store
    @State private var img: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size > 20 ? 5 : 3).fill(Color.white.opacity(size > 20 ? 1 : 0))
            if let img { Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: size > 20 ? .fit : .fill) }
            else if size > 20 { ProgressView().controlSize(.small) }
        }
        .frame(width: height == nil ? size : nil, height: height ?? size)
        .frame(maxWidth: height == nil ? nil : .infinity)
        .clipShape(RoundedRectangle(cornerRadius: size > 20 ? 5 : 3))
        .task(id: ref) { img = await store.figureThumb(ref) }
    }
}

/// 選圖：縮圖（幾欄）或名稱（一列捲動），可以切換；第一個是「範例」（空白）。
/// 專案的圖 →（素材資料夾的照片）→ 分隔線「圖庫文件…」→ 分隔線「本機圖片…」；從圖庫選時只列整個圖庫
struct FigurePicker: View {
    let tableKey: String
    let row: Int
    @Binding var pane: SlotPane?
    @Binding var library: Bool
    let fromLibrary: Bool
    @EnvironmentObject var store: Store
    @AppStorage("figurePickerMode") private var mode = "grid"

    private let cols = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    var body: some View {
        let c = SlotContext(store: store, tableKey: tableKey, row: row, library: library)
        let items = fromLibrary || c.proj == nil ? c.all : c.projDocs
        let set = { (v: String) in FigureList.edit(store, tableKey) { r in if row < r.count { r[row] = v } } }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(fromLibrary ? T("圖庫裡的\(FigureSlot.typeName(store, c.cur))") : (c.proj.map { T("「\(L10n.display($0.name))」的\(FigureSlot.typeName(store, c.cur))") } ?? T("圖庫裡的\(FigureSlot.typeName(store, c.cur))")))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Picker("", selection: $mode) {
                    Image(systemName: "square.grid.3x2").tag("grid").help(T("看縮圖"))
                    Image(systemName: "list.bullet").tag("list").help(T("看名稱"))
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize().controlSize(.small)
            }
            if mode == "grid" {
                LazyVGrid(columns: cols, alignment: .leading, spacing: 6) {
                    if !fromLibrary { exampleTile(c, set) }
                    ForEach(items, id: \.ref) { it in
                        tile(selected: it.ref == c.cur, name: it.name) { SlotThumb(ref: it.ref, size: 46, height: 46) } action: {
                            library = fromLibrary; set(it.ref); pane = nil
                        }
                    }
                    if !fromLibrary {
                        ForEach(c.folder) { f in
                            tile(selected: false, name: f.rel) { FileThumb(url: f.url, height: 46) } action: {
                                if let rel = store.importPhoto(f.url) { library = false; set("file:" + rel); pane = nil }
                            }
                        }
                    }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        if !fromLibrary { listRow(T("範例（空白）"), selected: c.empty, dim: true) { library = false; set("tpl:" + (c.t ?? "photo")); pane = nil } }
                        ForEach(items, id: \.ref) { it in
                            listRow(it.name, selected: it.ref == c.cur) { library = fromLibrary; set(it.ref); pane = nil }
                        }
                        if !fromLibrary && !c.folder.isEmpty {
                            Text(T("素材：") + URL(fileURLWithPath: c.proj?.folder ?? "").lastPathComponent).font(.caption2).foregroundStyle(.tertiary).padding(.top, 4)
                            ForEach(c.folder) { f in
                                listRow(f.rel, selected: false) { if let rel = store.importPhoto(f.url) { library = false; set("file:" + rel); pane = nil } }
                            }
                        }
                    }
                }
                .frame(maxHeight: 180)
            }
            if items.isEmpty && (fromLibrary || c.folder.isEmpty) {
                Text(fromLibrary ? T("圖庫裡還沒有這一種的圖") : T("這裡還沒有這一種的圖")).font(.caption).foregroundStyle(.tertiary)
            }
            if !fromLibrary {
                if c.proj != nil {
                    Divider()
                    Button { library = true; pane = .library } label: { Label(T("圖庫文件…"), systemImage: "rectangle.stack") }
                        .buttonStyle(.plain).font(.callout)
                }
                Divider()
                Button { pane = nil; DispatchQueue.main.async { pickFile(c.chartType ? "filec:" : "file:", set) } } label: {
                    Label(T("本機圖片…"), systemImage: "folder")
                }
                .buttonStyle(.plain).font(.callout)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: Theme.radiusCard).fill(Color.primary.opacity(0.035)))
    }

    private func exampleTile(_ c: SlotContext, _ set: @escaping (String) -> Void) -> some View {
        tile(selected: c.empty, name: T("範例"), showName: false) {
            RoundedRectangle(cornerRadius: Theme.radiusSmall).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3, 3])).foregroundStyle(.tertiary)
                .frame(height: 46).frame(maxWidth: .infinity)
        } action: { library = false; set("tpl:" + (c.t ?? "photo")); pane = nil }
    }

    private func tile<T: View>(selected: Bool, name: String, showName: Bool = true, @ViewBuilder thumb: () -> T,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                thumb()
                Text(name).font(.caption2).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity)
                    .opacity(showName ? 1 : 0)                     // 範例那格不寫字（高度照樣留著，格子才對齊）
            }
            .padding(4)
            .background(RoundedRectangle(cornerRadius: Theme.radiusCard).fill(selected ? Theme.selectFill : Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: Theme.radiusCard).strokeBorder(selected ? Theme.accent : .clear, lineWidth: Theme.selectLine))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
    }

    private func listRow(_ name: String, selected: Bool, dim: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(name).lineLimit(1).truncationMode(.middle).foregroundStyle(dim ? .secondary : .primary)
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark").foregroundStyle(.secondary) }
            }
            .font(.callout)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: Theme.radiusSmall).fill(selected ? Theme.selectFill : .clear))
            .overlay(RoundedRectangle(cornerRadius: Theme.radiusSmall).strokeBorder(selected ? Theme.accent : .clear, lineWidth: Theme.selectLine))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 本機圖片：複製一份到 Pearlite 的 images 資料夾（原檔搬走也不會壞）；照片類不加比例尺、不裁，圖表類標號放外面。
    /// 檔案視窗從上次的資料夾（或專案的素材資料夾）開始
    private func pickFile(_ prefix: String, _ set: @escaping (String) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .pdf, .svg]      // PDF、SVG（例如 draw.io 匯出的）會轉成高解析度圖片
        panel.allowsMultipleSelection = false
        if let d = UserDefaults.standard.string(forKey: "lastImageDir") ?? store.contextProject()?.folder {
            panel.directoryURL = URL(fileURLWithPath: d)
        }
        panel.message = prefix == "filec:" ? T("選一張圖（其他軟體做好的圖表、示意圖），原樣放進拼版") : T("選一張圖片（不加比例尺、不裁，原樣放進拼版）")
        guard panel.runModal() == .OK, let url = panel.url, let rel = store.importPhoto(url) else { return }
        UserDefaults.standard.set(url.deletingLastPathComponent().path, forKey: "lastImageDir")
        set(prefix + rel)
    }
}

/// 誤差棒：開關＋數據格式（輸入誤差值／輸入重複值）
struct ErrorBarControl: View {
    @EnvironmentObject var store: Store
    var inForm = true           // 設定面板（Form）用系統標準的列；畫布小卡自己排

    var body: some View {
        let on = Binding(get: { store.errorBarsOn }, set: { store.setErrorBars($0) })
        if inForm {
            Toggle(T("誤差棒"), isOn: on).toggleStyle(.switch)
        } else {
            HStack {
                Text(T("誤差棒"))
                Spacer(minLength: 12)
                Toggle("", isOn: on).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
        }
        if store.errorBarsOn, let spec = store.spec {
            // 關掉誤差棒的那一瞬間，這排按鈕還在、會把選取值寫回來：只有誤差棒開著時才接受
            Picker(T("輸入"), selection: Binding(get: {
                let m = store.doc?.mode ?? "mean"
                return m == "plain" ? store.lastErrMode : m
            }, set: { v in if store.errorBarsOn { store.setMode(v) } })) {
                ForEach(spec.modes.filter { $0.id != "plain" }) { Text($0.name).tag($0.id) }
            }
            .pickerStyle(.segmented)
            .help(T("誤差值：已算好的平均值與誤差；重複值：每次量測的數據，自動計算誤差"))
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }
}

// ── 一個設定項目 ─────────────────────────────────────────────────────
struct OptionRow: View {
    let opt: OptionSpec
    @EnvironmentObject var store: Store

    private var value: JSONValue { store.doc?.options[opt.key] ?? store.spec?.defaults.options[opt.key] ?? .null }   // 沒存過（舊檔案、後來才加的選項）＝範本預設

    var body: some View {
        Group {
            switch opt.kind {
            case "text":
                LabeledContent(opt.title) { RichBox(text: store.optionText(opt.key)).frame(minWidth: 150) }
            case "number":
                LabeledContent(opt.title) {
                    NumberField(value: value.number, prompt: opt.placeholder ?? "") { store.setOption(opt.key, $0.map { .number($0) } ?? .null) }
                }
            case "toggle":
                Toggle(opt.title, isOn: Binding(get: { value.bool ?? false }, set: { store.setOption(opt.key, .bool($0)) }))
            case "choice":
                Picker(opt.title, selection: Binding(get: { value.string ?? opt.choices?.first?.first ?? "" }, set: { store.setOption(opt.key, .string($0)) })) {
                    ForEach(opt.choices ?? [], id: \.self) { c in Text(c.count > 1 ? c[1] : c[0]).tag(c[0]) }
                }
            case "range":
                RangeRow(title: opt.title, value: value.range) { r in
                    store.setOption(opt.key, r.map { .array([.number($0.0), .number($0.1)]) } ?? .null)
                }
            case "palette":
                VStack(alignment: .leading, spacing: 6) {
                    Text(opt.title)
                    PaletteGrid(selected: value.string ?? "okabe") { store.setOption(opt.key, .string($0)) }
                }
            case "mosaic":
                VStack(alignment: .leading, spacing: 6) {
                    if opt.title != opt.section { Text(opt.title) }      // 區塊就叫「版式」時不重複寫
                    MosaicPicker(opt: opt)
                }
            case "marks":
                MarkStyleRow(title: opt.title, weightOnly: opt.placeholder == "lw")
            case "unify":
                UnifyBlock()
            case "chips":
                ChipToggles(title: opt.title, items: opt.choices ?? [], sep: opt.sep)
            case "cmap":
                CmapGrid(opt: opt)
            case "colormode":
                ColorModeRow(opt: opt)
            case "sbstyle":
                VStack(alignment: .leading, spacing: 7) {
                    Text(opt.title)
                    ScaleBarStylePicker()
                }
            case "panellabel":
                PanelLabelRow(styles: opt.choices ?? [])
            default:
                Text(opt.title)
            }
        }
        .help(opt.help ?? "")
    }
}

/// 拼版的版式：每一種畫成小格子（同一個字母連在一起＝跨格），點一下就換
struct MosaicPicker: View {
    let opt: OptionSpec
    @EnvironmentObject var store: Store

    var body: some View {
        let cur = store.currentChoice(opt.key)
        let t = store.table("panels")
        let fi = t.columns.firstIndex(of: "fig") ?? 0
        let n = t.rows.filter { $0.indices.contains(fi) && !$0[fi].trimmingCharacters(in: .whitespaces).isEmpty }.count
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(opt.choices ?? [], id: \.self) { c in
                let id = c.first ?? "", name = c.count > 1 ? c[1] : id, mosaic = c.count > 2 ? c[2] : ""
                let dyn = id == "maps_r" || id == "maps_b"
                let shown = dyn ? MosaicPicker.mapsLayout(max(1, n - 1), id == "maps_b" ? "b" : "r") : mosaic
                let cells = Set(shown.filter { $0 != ";" && $0 != "." }).count
                let fits = (mosaic.isEmpty && !dyn) || n == 0 || (dyn ? n >= 2 : cells >= n)
                Button { store.setOption(opt.key, .string(id)) } label: {
                    VStack(spacing: 3) {
                        MosaicThumb(mosaic: shown, label: shown.isEmpty ? (id == "auto" ? T("自動") : T("網格")) : nil)
                            .frame(width: 52, height: 34)
                            .overlay(RoundedRectangle(cornerRadius: Theme.radiusSmall).strokeBorder(cur == id ? Theme.accent : .clear, lineWidth: Theme.selectLine))
                            .opacity(fits ? 1 : 0.35)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!fits && cur != id)
                .help(!fits ? T("\(name)：放 \(cells) 張圖（現在有 \(n) 張）")
                      : (!dyn && !mosaic.isEmpty && cells > n ? T("\(name)：空 \(cells - n) 格") : name))
            }
        }
    }
}

extension MosaicPicker {
    /// 一張大圖＋k 張面掃（和引擎 maps_layout 一樣）
    static func mapsLayout(_ k: Int, _ side: String) -> String {
        let k = max(1, k)
        let L = (0..<k).map { i in String(UnicodeScalar(UInt8(i < 25 ? 66 + i : 97 + i - 25))) }
        if side == "b" {
            let per = k <= 5 ? k : (k + 1) / 2
            var rows = Array(repeating: String(repeating: "A", count: per), count: max(1, per / 2))
            for i in stride(from: 0, to: k, by: per) {
                let cells = L[i..<min(k, i + per)].joined()
                rows.append(cells + String(repeating: ".", count: per - cells.count))
            }
            return rows.joined(separator: ";")
        }
        let r = [1: 1, 2: 2, 3: 3, 4: 2][k] ?? (k <= 6 ? 3 : 4)
        let c = (k + r - 1) / r
        var rows: [String] = []
        for i in 0..<r {
            let cells = L[min(k, i * c)..<min(k, (i + 1) * c)].joined()
            rows.append(String(repeating: "A", count: r) + cells + String(repeating: ".", count: c - cells.count))
        }
        return rows.joined(separator: ";")
    }
}

/// 版式的小圖：「AAB;AAC」→ 格子
struct MosaicThumb: View {
    let mosaic: String
    var label: String? = nil

    var body: some View {
        Canvas { ctx, sz in
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: sz), cornerRadius: Theme.radiusSmall), with: .color(Color.secondary.opacity(0.10)))
            let rows = mosaic.split(separator: ";").map { Array($0) }
            guard !rows.isEmpty, let C = rows.map(\.count).max(), C > 0 else {
                if let label {
                    ctx.draw(Text(label).font(.caption2).foregroundStyle(.secondary), at: CGPoint(x: sz.width / 2, y: sz.height / 2))
                }
                return
            }
            let R = rows.count, pad: CGFloat = 4, g: CGFloat = 2
            let cw = (sz.width - 2 * pad - g * CGFloat(C - 1)) / CGFloat(C)
            let ch = (sz.height - 2 * pad - g * CGFloat(R - 1)) / CGFloat(R)
            var span: [Character: (Int, Int, Int, Int)] = [:]
            for (i, r) in rows.enumerated() {
                for (j, chr) in r.enumerated() where chr != "." {
                    if let s = span[chr] { span[chr] = (min(s.0, i), max(s.1, i), min(s.2, j), max(s.3, j)) } else { span[chr] = (i, i, j, j) }
                }
            }
            for (_, s) in span {
                let rect = CGRect(x: pad + CGFloat(s.2) * (cw + g), y: pad + CGFloat(s.0) * (ch + g),
                                  width: CGFloat(s.3 - s.2 + 1) * cw + CGFloat(s.3 - s.2) * g,
                                  height: CGFloat(s.1 - s.0 + 1) * ch + CGFloat(s.1 - s.0) * g)
                ctx.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(Color.secondary.opacity(0.45)))
            }
        }
    }
}

/// 數字輸入：打字時先放在草稿，能解析成數字才寫回去（不會打到一半被改掉）。灰底小格，和表格、範圍一致
struct NumberField: View {
    let value: Double?
    var prompt = ""
    var width: CGFloat = 72
    let commit: (Double?) -> Void
    @State private var draft = ""

    var body: some View {
        AccentField(text: $draft, prompt: prompt, align: .right, width: width, number: true)
            .onAppear { draft = value.map { String(format: "%g", $0) } ?? "" }
            .onChange(of: value) { _, v in
                if Double(draft) != v { draft = v.map { String(format: "%g", $0) } ?? "" }
            }
            .onChange(of: draft) { _, s in
                let t = s.trimmingCharacters(in: .whitespaces)
                if t.isEmpty { commit(nil) } else if let d = Double(t) { commit(d) }
            }
    }
}

/// 軸範圍：「[ 最小 ] – [ 最大 ]」，兩格都空白＝自動（和雷達圖維度表的範圍一樣）
struct RangeFields: View {
    let value: (Double, Double)?
    let commit: ((Double, Double)?) -> Void
    @State private var lo = ""
    @State private var hi = ""

    private var key: String { value.map { "\($0.0)|\($0.1)" } ?? "" }

    var body: some View {
        HStack(spacing: 5) {
            field($lo)
            Text("–").foregroundStyle(.secondary)
            field($hi)
        }
        .help(T("空白時自動"))
        .onAppear(perform: load)
        .onChange(of: key) { _, _ in load() }
        .onChange(of: lo) { _, _ in push() }
        .onChange(of: hi) { _, _ in push() }
    }

    private func field(_ b: Binding<String>) -> some View {
        AccentField(text: b, prompt: T("自動"), align: .right, width: 64, number: true)
    }

    private func parsed() -> (Double, Double)? {
        guard let a = Double(lo.trimmingCharacters(in: .whitespaces)), let b = Double(hi.trimmingCharacters(in: .whitespaces)) else { return nil }
        return (a, b)
    }

    /// 外面改了（例如匯入後改回自動）才更新格子；和格子裡一樣就不動，打字不會被打斷
    private func load() {
        if let v = value {
            if let p = parsed(), p == v { return }
            lo = String(format: "%g", v.0); hi = String(format: "%g", v.1)
        } else if parsed() != nil {
            lo = ""; hi = ""
        }
    }

    /// 兩格都空白＝自動；兩格都是數字才寫回去；只填一半先不動
    private func push() {
        let a = lo.trimmingCharacters(in: .whitespaces), b = hi.trimmingCharacters(in: .whitespaces)
        if a.isEmpty && b.isEmpty { if value != nil { commit(nil) }; return }
        guard let p = parsed() else { return }
        if let v = value, v == p { return }
        commit(p)
    }
}

struct RangeRow: View {
    let title: String
    let value: (Double, Double)?
    let commit: ((Double, Double)?) -> Void

    var body: some View {
        LabeledContent(title) { RangeFields(value: value, commit: commit) }
    }
}

struct Swatches: View {
    let colors: [String]
    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(colors.prefix(7).enumerated()), id: \.offset) { _, hex in
                RoundedRectangle(cornerRadius: 2).fill(Color(hex: hex)).frame(width: 14, height: 12)
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(.black.opacity(0.15), lineWidth: 0.5))
            }
        }
    }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        let v = UInt64(s, radix: 16) ?? 0
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}


/// 拼版的子圖標號：樣式（跟著期刊…）、位置、大小同一列
struct PanelLabelRow: View {
    let styles: [[String]]
    @EnvironmentObject var store: Store

    private func val(_ k: String, _ d: String) -> String { store.doc?.options[k]?.string ?? d }

    var body: some View {
        let none = val("panel_style", "auto") == "none"
        VStack(alignment: .leading, spacing: 8) {
            Picker(T("樣式"), selection: Binding(get: { val("panel_style", "auto") }, set: { store.setOption("panel_style", .string($0)) })) {
                ForEach(styles, id: \.self) { c in Text(c.count > 1 ? c[1] : c[0]).tag(c[0]) }
            }
            if !none {
                HStack {
                    Text(T("位置"))
                    Spacer()
                    Picker("", selection: Binding(get: { val("label_pos", "auto") }, set: { store.setOption("label_pos", .string($0)) })) {
                        Text(T("自動")).tag("auto"); Text(T("裡面")).tag("inside"); Text(T("外面")).tag("outside")
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                    .help(T("自動：照片的標號放在照片左上角裡面、圖表的放在格子外面"))
                }
                HStack {
                    Text(T("大小"))
                    Spacer()
                    Picker("", selection: Binding(get: { val("label_size", "normal") }, set: { store.setOption("label_size", $0 == "normal" ? .null : .string($0)) })) {
                        Text(T("小")).tag("small"); Text(T("中")).tag("normal"); Text(T("大")).tag("large")
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                    .help(T("子圖標號的大小"))
                }
            }
        }
    }
}

/// 幾個開關排成一排按鈕：選中＝強調色的底和字，沒選＝淡灰（曲面的網格線、數據點、等高線、色條）
struct ChipToggles: View {
    let title: String
    let items: [[String]]
    var sep: String? = nil              // 按鈕中間的分隔字（不在按鈕裡），例如「X 軸 / Y 軸」
    @EnvironmentObject var store: Store

    // 和其他設定一樣：標題在左、按鈕靠右，同一行；放不下（英文）時按鈕換到第二行
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { Text(title).fixedSize(); Spacer(minLength: 8); chips }
            VStack(alignment: .leading, spacing: 6) { Text(title); chips }
        }
    }

    private var chips: some View {
            HStack(spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, c in
                    if i > 0, let sep { Text(sep).foregroundStyle(.secondary) }
                    let key = c[0], on = store.currentChoice(key) == "true"
                    Button { store.setOption(key, .bool(!on)) } label: {
                        Text(c.count > 1 ? c[1] : key)
                            .font(.callout).fixedSize()
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                            .background(Capsule().fill(on ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(Color.primary.opacity(0.06))))
                            .overlay(Capsule().strokeBorder(on ? AnyShapeStyle(.tint.opacity(0.35)) : AnyShapeStyle(Color.clear), lineWidth: 0.5))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
    }
}

/// 色帶：每個色帶畫成一顆小漸層按鈕，點一下就選（和外觀的配色一樣，不用下拉選單）；選中的名字寫在標題右邊
/// 「顏色」：配色／黑色／色帶三顆按鈕（同一行靠右）；選了色帶，下面才出現色帶的漸層按鈕。
/// 存的還是同一個設定：palette、black，或色帶的名字（舊檔不用轉）
struct ColorModeRow: View {
    let opt: OptionSpec
    @EnvironmentObject var store: Store

    var body: some View {
        let v = store.currentChoice(opt.key)
        let mode = v == "palette" || v == "black" ? v : "cmap"
        let modes = opt.colorModes ?? ["palette", "black", "cmap"]
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(opt.title).fixedSize()
                Spacer(minLength: 8)
                Picker("", selection: Binding(get: { mode }, set: { m in
                    if mode == "cmap" { UserDefaults.standard.set(v, forKey: "lastCmap." + opt.key) }   // 記住用過的色帶，換回來還是它
                    let back = UserDefaults.standard.string(forKey: "lastCmap." + opt.key)
                        .flatMap { b in (opt.choices ?? []).contains { $0[0] == b } ? b : nil }
                    store.setOption(opt.key, .string(m == "cmap" ? (back ?? opt.choices?.first?.first ?? "viridis") : m))
                })) {
                    ForEach(modes, id: \.self) { m in Text(m == "palette" ? T("配色") : m == "black" ? T("黑色") : T("色帶")).tag(m) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            if mode == "cmap" {
                CmapGrid(opt: opt, header: false)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.snappy(duration: 0.2), value: mode)
    }
}

struct CmapGrid: View {
    let opt: OptionSpec
    var header = true                   // false：放在「顏色」那一排下面，名稱改寫在格子下面（和配色一樣）
    @EnvironmentObject var store: Store

    var body: some View {
        let sel = store.currentChoice(opt.key)
        let choices = opt.choices ?? []
        let name = choices.first { $0[0] == sel }.map { $0.count > 1 ? $0[1] : $0[0] } ?? ""
        VStack(alignment: .leading, spacing: 7) {
            if header {
                HStack {
                    Text(opt.title).fixedSize()
                    Spacer(minLength: 8)
                    Text(name).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 5)], alignment: .leading, spacing: 5) {
                ForEach(choices, id: \.self) { c in
                    let id = c[0], on = id == sel
                    Button { store.setOption(opt.key, .string(id)) } label: {
                        swatch(id)
                            .frame(height: 16)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .padding(3)
                            .background(RoundedRectangle(cornerRadius: Theme.radiusSmall).fill(on ? Theme.selectFill : .clear))
                            .overlay(RoundedRectangle(cornerRadius: Theme.radiusSmall).strokeBorder(on ? Theme.accent : .clear, lineWidth: Theme.selectLine))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(c.count > 1 ? c[1] : id)
                    .accessibilityLabel(c.count > 1 ? c[1] : id)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            if !header { Text(name).font(.caption).foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder private func swatch(_ id: String) -> some View {
        if let m = store.cmaps.first(where: { $0.id == id }) {
            LinearGradient(colors: m.colors.map { Color(hex: $0) }, startPoint: .leading, endPoint: .trailing)
        } else {                                        // 「不用色帶（照配色）」：畫目前配色的前幾個顏色
            let pal = store.palettes.first { $0.id == store.currentChoice("palette") } ?? store.palettes.first
            HStack(spacing: 0) {
                ForEach(Array((pal?.colors ?? ["#888888"]).prefix(6).enumerated()), id: \.offset) { _, h in Color(hex: h) }
            }
        }
    }
}
