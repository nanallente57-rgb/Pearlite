// Pearlite 2：像 Excel 的表格編輯。
// ・多組數據（每種材料、每條線、每篇文獻）用標籤頁分開：點標籤切換、再點一下改名、＋ 新增一組
// ・匯入／貼上時的欄位對應就在表格原位完成，也可以直接把檔案拖進來
import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct TableEditor: View {
    let spec: TableSpec
    var showTitle = false           // 同一頁有好幾張表時才顯示表名（只有一張就和區塊標題「數據」重複）
    var onRemove: (() -> Void)? = nil   // 可以移除的部分（標準卡片、內插小圖）：標題右邊有 ⓧ
    @EnvironmentObject var store: Store
    @State private var incoming: TableData?
    @State private var dropping = false
    @State private var tab: String?             // 目前的標籤頁
    @State private var renaming: String?        // 正在改名的標籤
    @State private var draft = ""
    @State private var confirmDelete: String?   // 要刪除的標籤（先在原地問一次）
    @FocusState private var renameFocused: Bool
    @State private var renameFrame: CGRect = .zero   // 改名框在視窗裡的位置：點到框外就完成改名
    @State private var clickMonitor: Any?
    @State private var confirmAuto = false      // 「自動判斷」要取代已經打好的內容：先在原地問
    @State private var nav = GridNav()          // 方向鍵只在這張表的數據格之間移動

    private var data: TableData { store.table(spec.key) }
    private var specKeys: [String] { spec.columns.map { $0.key ?? "" } }
    private var hiddenKeys: [String] { spec.hidden ?? [] }

    /// 欄位的內部名稱；表格還是空的時候用範本預設的
    private var keys: [String] {
        if !data.columns.isEmpty { return data.columns }
        return store.spec?.defaults.tables[store.storeKey(spec.key)]?.columns ?? specKeys
    }

    // ── 要顯示的欄（分組欄變成標籤頁；誤差欄在「無誤差棒」時藏起來）──────────────
    private struct Col {
        let index: Int; let title: String; let number: Bool; let editableHeader: Bool; let extra: Bool; var rich = false; var width: CGFloat? = nil
        var format: String? = nil; var key: String = ""; var pick: String? = nil
        var hkl = false                 // 晶面：平常灰底加括號，點進去打數字
        var w: CGFloat { width ?? (number || hkl ? 68 : rich ? 170 : 100) }
        var data: Bool { !rich && pick == nil }     // 白色的數據格（方向鍵在這些格子之間移動）
    }

    private var groupIndex: Int? { spec.group.flatMap { g in keys.firstIndex(of: g.key) } }

    private var cols: [Col] {
        var out: [Col] = []
        for c in spec.columns {
            guard let k = c.key, let i = keys.firstIndex(of: k), i != groupIndex else { continue }
            out.append(Col(index: i, title: resolve(c.title), number: c.kind == "number", editableHeader: false, extra: false, rich: c.kind == "rich",
                           width: c.width.map { CGFloat($0) }, format: c.format, key: k, pick: c.kind == "pick" ? c.source : nil,
                           hkl: c.kind == "hkl"))
        }
        if let ex = spec.extra {
            for (i, k) in keys.enumerated() where !specKeys.contains(k) && !hiddenKeys.contains(k) && i != groupIndex {
                out.append(Col(index: i, title: k, number: ex.kind == "number", editableHeader: ex.editableHeader, extra: true))
            }
        }
        return out
    }

    // ── 標籤頁 ───────────────────────────────────────────────────────
    private var groups: [String] {
        guard let gi = groupIndex else { return [] }
        var seen: [String] = []
        for r in data.rows where gi < r.count && !r[gi].isEmpty && !seen.contains(r[gi]) { seen.append(r[gi]) }
        return seen
    }

    private var current: String? {
        let g = groups
        if let t = tab, g.contains(t) { return t }
        return g.first
    }

    private var rowIndices: [Int] {
        guard let gi = groupIndex else { return Array(data.rows.indices) }
        let cur = current ?? ""
        return data.rows.indices.filter { r in (gi < data.rows[r].count ? data.rows[r][gi] : "") == cur }
    }

    /// 光譜這種上千列的表：只顯示前幾列（逐格顯示會讓面板卡住），其餘用摘要說明
    private static let bulkPreview = 8
    private var truncated: Bool { spec.bulk == true && rowIndices.count > Self.bulkPreview + 4 }

    /// 「共 3,501 列，X 軸 10–80」
    private func summary(_ rows: [Int]) -> String {
        let n = rows.count.formatted()
        if let xi = keys.firstIndex(of: "x") {
            let d = data.rows
            let xs = rows.compactMap { r in r < d.count && xi < d[r].count ? Double(d[r][xi]) : nil }
            if let lo = xs.min(), let hi = xs.max() {
                return T("共 \(n) 列，X 軸 \(String(format: "%g", lo)) – \(String(format: "%g", hi))")
            }
        }
        return T("共 \(n) 列")
    }

    // ── 畫面 ─────────────────────────────────────────────────────────
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let raw = incoming {
                ImportPanel(raw: raw, spec: spec, titles: spec.columns.map { resolve($0.title) }, group: current) { result, only in
                    if let result { apply(result, onlyGroup: only) }
                    incoming = nil
                }
            } else {
                editor
            }
        }
        #if UITEST
        .onAppear { if store.mode?.tables.first?.key == spec.key { UITest.offer = { incoming = $0 } } }
        #endif
        // 選單／快捷鍵的匯入、貼上、識圖：交給這一頁的第一張表（XRD 的光譜、XPS 的分峰數據…）
        .task(id: store.tableCommand?.id) {
            guard store.mode?.tables.first?.key == spec.key, let c = store.tableCommand else { return }
            store.tableCommand = nil
            switch c.action {
            case .importFile:
                if let u = c.url { Task { if let t = await store.readTable(file: u) { incoming = t } } }
                else { DispatchQueue.main.async { pickFile() } }
            case .paste: paste()
            case .snap: snap()
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            Task { if let t = await store.readTable(file: url) { incoming = t } }
            return true
        } isTargeted: { dropping = $0 }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                    .background(Theme.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder private var editor: some View {
        HStack {
            if showTitle || onRemove != nil { Text(spec.title).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.85) }
            Spacer()
            if spec.auto == true {
                // 照上面的數據自動填（線掃的區域）：不匯入、不貼上；已經有東西就先在原地問一次
                if confirmAuto {
                    Text(T("取代目前的\(spec.title)？")).font(.callout)
                    Button(T("取消")) { confirmAuto = false }
                    Button(T("取代")) { confirmAuto = false; Task { await store.autofill(spec.key) } }.buttonStyle(.borderedProminent)
                } else {
                    Button(T("自動判斷")) {
                        if store.hasData(spec.key) { confirmAuto = true } else { Task { await store.autofill(spec.key) } }
                    }
                    .help(T("照上面的線掃數據，在成分變化明顯的地方分區；之後可以自己改名稱和邊界"))
                }
            } else {
                Button(T("匯入…")) { pickFile() }.help(T("CSV、Excel、.xy、.txt（也可以直接拖進表格）　⇧⌘I"))
                Button(T("貼上")) { paste() }.help(T("在 Excel、Origin 選好儲存格按 ⌘C，再按這裡；剪貼簿裡是表格截圖也可以　⇧⌘V"))
                Button(T("識圖")) { snap() }.help(T("框選螢幕上的表格（例如 Excel），自動識別數據　⇧⌘O"))
            }
            if let onRemove {
                Button(action: onRemove) { Image(systemName: "xmark.circle.fill").font(.body) }
                    .buttonStyle(.borderless).foregroundStyle(.secondary)
                    .help(T("移除\(spec.title)（數據會留著，再加入就回來）"))
            }
        }
        .controlSize(.small)
        .disabled(store.ocrBusy)

        if store.ocrBusy {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(store.ocrSlow ? T("識圖中…第一次使用需要準備，約半分鐘") : T("識圖中…")).font(.callout).foregroundStyle(.secondary)
            }
        }

        if let g = spec.group { tabBar(g) }
        if let name = confirmDelete { deleteConfirm(name) }

        let all = rowIndices
        let cut = truncated
        let shown = cut ? Array(all.prefix(Self.bulkPreview)) : all
        let _ = configureNav(shown, cut)
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 4, verticalSpacing: 3) {
                GridRow {
                    ForEach(cols, id: \.index) { c in header(c) }
                    Color.clear.frame(width: 16, height: 1)
                }
                ForEach(shown, id: \.self) { r in
                    GridRow {
                        ForEach(cols, id: \.index) { c in cell(r, c) }
                        Button { removeRow(r) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).foregroundStyle(.secondary).help(T("刪除這一列"))
                    }
                }
            }
            .padding(.vertical, 2)
        }

        if cut {
            // 數據太長：不逐格顯示，說明有多少、範圍多大；整批更換用上面的匯入、貼上
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "ellipsis").foregroundStyle(.tertiary)
                Text(T("\(summary(all))。要更換數據，請用匯入或貼上。"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        HStack(spacing: 12) {
            if !cut { Button(T("＋ 新增一列")) { addRow() } }
            if let ex = spec.extra { Button(ex.addTitle) { addColumn(ex) } }
        }
        .buttonStyle(.tintLink).font(.caption)
    }

    private func tabBar(_ g: GroupSpec) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(groups, id: \.self) { name in tabItem(name, g) }
                Button { addGroup(g) } label: { Image(systemName: "plus").fontWeight(.semibold) }
                    .buttonStyle(.borderless).help(T("新增"))
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder private func tabItem(_ name: String, _ g: GroupSpec) -> some View {
        let on = name == current
        if renaming == name {
            // 表單會把輸入框的標題顯示在旁邊（多一個「名稱」）：藏起來；點框外任何地方（畫布、空白處）就完成改名
            TextField(T("名稱"), text: $draft, prompt: Text(T("名稱")))
                .labelsHidden()
                .textFieldStyle(.roundedBorder).font(.callout)
                .frame(width: 130)
                .focused($renameFocused)
                .onSubmit { commitRename(name) }
                .onExitCommand { renaming = nil }
                .onChange(of: renameFocused) { _, f in if !f { commitRename(name) } }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { renameFrame = $0 }
                .onAppear {
                    renameFocused = true
                    clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { e in
                        if let h = e.window?.contentView?.bounds.height {
                            let p = CGPoint(x: e.locationInWindow.x, y: h - e.locationInWindow.y)
                            if !renameFrame.insetBy(dx: -2, dy: -2).contains(p) {
                                DispatchQueue.main.async { if renaming == name { commitRename(name) } }
                            }
                        }
                        return e
                    }
                }
                .onDisappear {
                    if let m = clickMonitor { NSEvent.removeMonitor(m) }
                    clickMonitor = nil
                }
        } else {
            Button {
                if on { draft = name; renaming = name } else { tab = name; renaming = nil }
            } label: {
                // 自己選過符號的組，名字前面顯示那個符號
                let mk = spec.markers.flatMap { m in m.by == "group" ? store.marker(m.option, name) : nil }
                let glyph = mk.flatMap { c in Store.symbols.first { $0.code == c }?.name.prefix(1) }
                Text(glyph.map { "\($0) \(name)" } ?? name).font(.callout).lineLimit(1)
                    .padding(.horizontal, 11).padding(.vertical, 4)
                    .background(Capsule().fill(on ? Theme.selectFill : Color.secondary.opacity(0.10)))
                    .overlay(Capsule().strokeBorder(on ? Theme.accent : .clear, lineWidth: Theme.selectLine))
                    .foregroundStyle(on ? Theme.accent : Color.primary)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(on ? T("再點一下可改名") : name)
            .contextMenu {
                Button(T("改名")) { draft = name; renaming = name }
                if let m = spec.markers, m.by == "group" { symbolMenu(m.option, name) }
                Divider()
                Button(T("刪除…"), role: .destructive) { confirmDelete = name }
            }
        }
    }

    private func deleteConfirm(_ name: String) -> some View {
        let n = groupIndex.map { gi in data.rows.filter { gi < $0.count && $0[gi] == name }.count } ?? 0
        return HStack(spacing: 8) {
            Text(T("刪除「\(name)」（\(n) 列）？")).font(.callout)
            Spacer()
            Button(T("取消")) { confirmDelete = nil }
            Button(T("刪除"), role: .destructive) { deleteGroup(name) }
                .buttonStyle(.borderedProminent).tint(.red)
        }
        .controlSize(.small)
        .padding(8)
        .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    /// 「$ylabel|平均值」→ 有填 Y 軸標題就用它，沒有就用「平均值」
    private func resolve(_ t: String) -> String {
        guard t.hasPrefix("$") else { return t }
        let parts = t.dropFirst().split(separator: "|", maxSplits: 1).map(String.init)
        let v = store.doc?.options[parts[0]]?.string ?? ""
        if v.isEmpty { return parts.count > 1 ? parts[1] : parts[0] }
        return v.replacingOccurrences(of: "\n", with: " ")
    }

    @ViewBuilder private func header(_ c: Col) -> some View {
        let w = c.w
        if c.editableHeader {
            // 表單會把輸入框的標題顯示在左邊（多出一個「名稱」），藏起來，只留提示字
            GridCellBox(text: Binding(get: { c.title }, set: { renameColumn(c.index, $0) }), nav: nav, id: .init(row: -1, col: c.index),
                        width: w, align: c.number ? .right : .left,
                        font: .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium), prompt: T("名稱"))
                .contextMenu { Button(T("刪除這一欄"), role: .destructive) { removeColumn(c.index) } }
        } else {
            // 數字欄靠右、文字欄靠左，和下面格子裡的字對齊
            ColumnHeader(title: c.title, align: c.hkl ? .center : (c.number ? .trailing : .leading), width: w)
                .contextMenu { if c.extra { Button(T("刪除這一欄"), role: .destructive) { removeColumn(c.index) } } }
        }
    }

    @ViewBuilder private func cell(_ r: Int, _ c: Col) -> some View {
        Group {
            if c.rich {
                RichBox(text: cellBinding(r, c), cell: true, formats: c.format).frame(width: c.w)
            } else if let src = c.pick {
                pickCell(r, c, src)
            } else {
                plainCell(r, c)
            }
        }
        .contextMenu {
            // 峰位標記：右鍵那一列可以自己選符號（同一個名稱共用）
            if let m = spec.markers, m.by == c.key {
                let name = cellBinding(r, c).wrappedValue
                if !name.isEmpty { symbolMenu(m.option, name) }
            }
        }
    }

    /// 選單格：選項是另一張表的標籤頁（差熱的箭頭標在哪條曲線；不選＝最上面那條）
    private func pickCell(_ r: Int, _ c: Col, _ src: String) -> some View {
        let b = cellBinding(r, c)
        let names = groupNames(src)
        return Picker("", selection: b) {
            Text(T("最上面那條")).tag("")
            ForEach(names, id: \.self) { Text($0).tag($0) }
            if !b.wrappedValue.isEmpty && !names.contains(b.wrappedValue) {
                Text(T("找不到：") + b.wrappedValue).tag(b.wrappedValue)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .font(.callout)
        .frame(width: c.w)
    }

    /// 某張有標籤頁的表目前有哪幾頁（照順序）
    private func groupNames(_ key: String) -> [String] {
        guard let ts = store.mode?.tables.first(where: { $0.key == key }), let gk = ts.group?.key else { return [] }
        let t = store.table(key)
        guard let gi = t.columns.firstIndex(of: gk) else { return [] }
        var seen: [String] = []
        for row in t.rows where gi < row.count && !row[gi].isEmpty && !seen.contains(row[gi]) { seen.append(row[gi]) }
        return seen
    }

    /// 「符號」選單：自動（照順序）或自己選；選過的打勾
    @ViewBuilder private func symbolMenu(_ option: String, _ name: String) -> some View {
        let cur = store.marker(option, name)
        Menu(T("符號")) {
            Button { store.setMarker(option, name, nil) } label: {
                if cur == nil { Label(T("自動"), systemImage: "checkmark") } else { Text(T("自動")) }
            }
            Divider()
            ForEach(Store.symbols, id: \.code) { s in
                Button { store.setMarker(option, name, s.code) } label: {
                    if cur == s.code { Label(s.name, systemImage: "checkmark") } else { Text(s.name) }
                }
            }
        }
    }

    private func cellBinding(_ r: Int, _ c: Col) -> Binding<String> {
        Binding(get: {
            let rows = data.rows
            guard r < rows.count, c.index < rows[r].count else { return "" }
            return rows[r][c.index]
        }, set: { v in
            var t = data; ensureKeys(&t)
            guard r < t.rows.count else { return }
            while t.rows[r].count <= c.index { t.rows[r].append("") }
            t.rows[r][c.index] = v
            store.setTable(spec.key, t)
        })
    }

    private func plainCell(_ r: Int, _ c: Col) -> some View {
        GridCellBox(text: Binding(get: {
            // 換範本或刪列時，舊的格子可能先被讀一次：超出範圍就當空白
            let rows = data.rows
            guard r < rows.count, c.index < rows[r].count else { return "" }
            return rows[r][c.index]
        }, set: { v in
            var t = data; ensureKeys(&t)
            guard r < t.rows.count else { return }
            while t.rows[r].count <= c.index { t.rows[r].append("") }
            t.rows[r][c.index] = v
            store.setTable(spec.key, t)
        }), nav: nav, id: .init(row: r, col: c.index), width: c.w,
           align: c.hkl ? .center : (c.number ? .right : .left), hkl: c.hkl)
    }

    /// 方向鍵的範圍：這一頁顯示的列 × 白色的數據格；可以改的表頭（曲面的 X 值）算在最上面一列
    private func configureNav(_ shown: [Int], _ cut: Bool) {
        let cs = cols
        nav.cols = cs.filter(\.data).map(\.index)
        nav.rows = (cs.contains { $0.editableHeader } ? [-1] : []) + shown
        nav.grow = cut ? nil : { addRow() }
    }

    // ── 增刪 ─────────────────────────────────────────────────────────
    /// 表格是空的就先放上欄名；範本後來多了欄位也補上
    private func ensureKeys(_ t: inout TableData) {
        if t.columns.isEmpty { t.columns = keys }
        for k in specKeys where !k.isEmpty && !t.columns.contains(k) {
            t.columns.append(k)
            for i in t.rows.indices { t.rows[i].append("") }
        }
    }

    /// 新增一列；回傳新列在表裡的位置（最後一列按 Return 時，游標移到新的那一列）
    @discardableResult private func addRow() -> Int? {
        var t = data; ensureKeys(&t)
        var row = Array(repeating: "", count: t.columns.count)
        var at = t.rows.count
        if let g = spec.group, let gi = t.columns.firstIndex(of: g.key) {
            let cur = current ?? nextName(g)
            row[gi] = cur
            if let last = t.rows.lastIndex(where: { gi < $0.count && $0[gi] == cur }) { at = last + 1 }
            tab = cur
        }
        t.rows.insert(row, at: at)
        store.setTable(spec.key, t)
        return at
    }

    private func removeRow(_ r: Int) {
        var t = data
        guard r < t.rows.count else { return }
        t.rows.remove(at: r)
        store.setTable(spec.key, t)
    }

    private func addColumn(_ ex: ExtraSpec) {
        var t = data; ensureKeys(&t)
        var n = t.columns.filter { !specKeys.contains($0) && !hiddenKeys.contains($0) }.count + 1, name = "\(ex.prefix)\(n)"
        while t.columns.contains(name) { n += 1; name = "\(ex.prefix)\(n)" }
        t.columns.append(name); for i in t.rows.indices { t.rows[i].append("") }
        store.setTable(spec.key, t)
    }

    private func removeColumn(_ c: Int) {
        var t = data
        guard c < t.columns.count, !specKeys.contains(t.columns[c]), !hiddenKeys.contains(t.columns[c]) else { return }
        t.columns.remove(at: c); for i in t.rows.indices where c < t.rows[i].count { t.rows[i].remove(at: c) }
        store.setTable(spec.key, t)
    }

    private func renameColumn(_ c: Int, _ name: String) {
        var t = data
        guard c < t.columns.count else { return }
        t.columns[c] = name; store.setTable(spec.key, t)
    }

    // ── 標籤頁：新增、改名、刪除 ─────────────────────────────────────────
    /// 下一個名稱：Sample A → Sample D；Ref. 33 → Ref. 34
    private func nextName(_ g: GroupSpec) -> String {
        let have = Set(groups)
        if g.next == "number" {
            let nums = groups.compactMap { Int($0.replacingOccurrences(of: g.prefix, with: "").trimmingCharacters(in: .whitespaces)) }
            var n = (nums.max() ?? 0) + 1
            while have.contains("\(g.prefix)\(n)") { n += 1 }
            return "\(g.prefix)\(n)"
        }
        for s in "ABCDEFGHIJKLMNOPQRSTUVWXYZ" where !have.contains("\(g.prefix)\(s)") { return "\(g.prefix)\(s)" }
        var n = groups.count + 1
        while have.contains("\(g.prefix)\(n)") { n += 1 }
        return "\(g.prefix)\(n)"
    }

    /// 新增一組：名稱自動編號；x、條件這類欄位從目前這一組複製過去（只要填 y）
    private func addGroup(_ g: GroupSpec) {
        var t = data; ensureKeys(&t)
        guard let gi = t.columns.firstIndex(of: g.key) else { return }
        let name = nextName(g)
        let copy = g.copy.compactMap { t.columns.firstIndex(of: $0) }
        var rows: [[String]] = copy.isEmpty ? [] : rowIndices.map { r in
            var row = Array(repeating: "", count: t.columns.count)
            for i in copy where r < t.rows.count && i < t.rows[r].count { row[i] = t.rows[r][i] }
            row[gi] = name
            return row
        }
        if rows.isEmpty {
            var row = Array(repeating: "", count: t.columns.count); row[gi] = name; rows = [row]
        }
        t.rows += rows
        store.setTable(spec.key, t)
        tab = name
    }

    private func commitRename(_ old: String) {
        defer { renaming = nil }
        let new = draft.trimmingCharacters(in: .whitespaces)
        guard !new.isEmpty, new != old, !groups.contains(new), let gi = groupIndex else { return }
        var t = data
        for i in t.rows.indices where gi < t.rows[i].count && t.rows[i][gi] == old { t.rows[i][gi] = new }
        store.setTable(spec.key, t)
        tab = new
    }

    private func deleteGroup(_ name: String) {
        confirmDelete = nil
        guard let gi = groupIndex else { return }
        var t = data
        t.rows.removeAll { gi < $0.count && $0[gi] == name }
        store.setTable(spec.key, t)
        tab = nil
    }

    // ── 匯入、貼上 ────────────────────────────────────────────────────
    private func pickFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText, .data]
        panel.allowsMultipleSelection = false
        panel.message = T("選擇 CSV、Excel、.xy 或 .txt")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { if let t = await store.readTable(file: url) { incoming = t } }
    }

    /// 剪貼簿是文字（Excel 複製的儲存格）就直接讀；是圖片（⌃⇧⌘4 的截圖）就辨識
    private func paste() {
        if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty {
            Task { if let t = await store.readTable(text: text) { incoming = t } }
        } else if let img = store.clipboardImageFile() {
            Task { if let t = await store.recognize(img) { incoming = t } }
        } else {
            store.message = T("剪貼簿是空的")
        }
    }

    private func snap() {
        Task {
            guard let img = await store.captureScreen() else { return }
            if let t = await store.recognize(img) { incoming = t }
        }
    }

    /// 匯入的結果：整張換掉，或（沒有對應分組欄時）只換掉目前這一組
    private func apply(_ new: TableData, onlyGroup g: String?) {
        store.autoRanges()
        var t = data; ensureKeys(&t)
        // 合併欄位：目前表格藏起來的欄（例如誤差）也留著
        var cols = new.columns
        for c in t.columns where !cols.contains(c) && (spec.extra == nil || specKeys.contains(c) || hiddenKeys.contains(c)) { cols.append(c) }
        func remap(_ row: [String], _ from: [String]) -> [String] {
            cols.map { c in from.firstIndex(of: c).flatMap { $0 < row.count ? row[$0] : nil } ?? "" }
        }
        var add = new.rows.map { remap($0, new.columns) }
        // 雷達圖：同名的維度保留原本的顯示名稱、範圍、越小越好
        if !hiddenKeys.isEmpty, let k = specKeys.first, let ki = cols.firstIndex(of: k), let oki = t.columns.firstIndex(of: k) {
            for (i, row) in add.enumerated() {
                guard let old = t.rows.first(where: { oki < $0.count && $0[oki] == row[ki] }) else { continue }
                for h in hiddenKeys {
                    if let hi = cols.firstIndex(of: h), let ohi = t.columns.firstIndex(of: h), ohi < old.count, add[i][hi].isEmpty {
                        add[i][hi] = old[ohi]
                    }
                }
            }
        }
        guard let g, let key = spec.group?.key, let gi = cols.firstIndex(of: key) else {
            store.setTable(spec.key, TableData(columns: cols, rows: add)); store.applyPendingLinescan(); return
        }
        for c in t.columns where !cols.contains(c) { cols.append(c) }
        let old = t.rows.map { remap($0, t.columns) }
        let addFull = new.rows.map { remap($0, new.columns) }
        let first = old.firstIndex { $0[gi] == g } ?? old.count
        var rows = old.filter { $0[gi] != g }
        rows.insert(contentsOf: addFull, at: min(first, rows.count))
        store.setTable(spec.key, TableData(columns: cols, rows: rows))
        store.applyPendingLinescan()
        tab = g
    }
}

// ── 匯入時：看前幾列、指定每一欄對應到哪（就在表格原本的位置，不另開視窗）─────
// 兩種排列：
//   一列一筆：每一列是一筆數據（組名、x、數值…各一欄），照欄位對應
//   每欄一組：Excel 常見的寬表，第一欄是 x，後面每一欄是一組（Sample A、Sample B…），各自變成一個標籤頁
struct ImportPanel: View {
    let raw: TableData
    let spec: TableSpec
    let titles: [String]
    let group: String?          // 目前的標籤頁（分組欄不選時，全部放進這一組）
    let done: (TableData?, String?) -> Void
    @State private var hasHeader = false
    @State private var mapping: [Int] = []
    @State private var wide = false
    @State private var xCol = 0
    @State private var series: Set<Int> = []
    @State private var errOf: [Int: Int] = [:]

    private var fixed: Int { spec.columns.count }
    private var srcCount: Int { raw.rows.map(\.count).max() ?? 0 }
    private var body_: [[String]] { hasHeader ? Array(raw.rows.dropFirst()) : raw.rows }
    private var groupCol: Int? { spec.group.flatMap { g in spec.columns.firstIndex { $0.key == g.key } } }
    private var valueIdx: Int? { spec.columns.firstIndex { ["value", "y"].contains($0.key ?? "") } }
    private var errorIdx: Int? { spec.columns.firstIndex { $0.key == "error" } }
    private var xIdx: Int? {
        guard let g = groupCol else { return nil }
        return spec.columns.indices.first { $0 != g && $0 != valueIdx && $0 != errorIdx }
    }
    /// 有標籤頁、只有一個數值欄的表（柱狀圖、折線圖、散點圖、文獻）才能用「每欄一組」
    private var wideAvailable: Bool { groupCol != nil && spec.extra == nil && valueIdx != nil && xIdx != nil }

    private func header(_ i: Int) -> String {
        guard hasHeader, let h = raw.rows.first, i < h.count else { return "" }
        return h[i]
    }
    private func srcName(_ i: Int) -> String {
        let letter = i < 26 ? String(UnicodeScalar(65 + i)!) : "\(i + 1)"
        let h = header(i)
        return h.isEmpty ? T("\(letter) 欄") : T("\(letter) 欄：\(h)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(T("匯入")).font(.subheadline.weight(.medium))
                Spacer()
                Text(T("\(raw.rows.count) 列 × \(srcCount) 欄")).font(.callout).foregroundStyle(.secondary)
            }
            ScrollView([.horizontal, .vertical]) {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 3) {
                    ForEach(Array(raw.rows.prefix(6).enumerated()), id: \.offset) { i, row in
                        GridRow { ForEach(Array(row.enumerated()), id: \.offset) { _, v in
                            Text(v).font(.caption.monospacedDigit()).foregroundStyle(i == 0 && hasHeader ? .secondary : .primary)
                        } }
                    }
                }.padding(8)
            }
            .frame(height: 110).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))

            Toggle(T("第一列是欄名"), isOn: $hasHeader)
            if wideAvailable {
                Picker(T("排列"), selection: $wide) {
                    Text(T("一列一筆")).tag(false)
                    Text(T("每欄一組")).tag(true)
                }
                .pickerStyle(.segmented)
                .help(T("每欄一組：第一欄是 x，後面每一欄是一組數據（例如 Sample A、Sample B），各自成為一個標籤頁"))
            }
            if wide { wideMapping } else { longMapping }

            HStack {
                Spacer()
                Button(T("取消")) { done(nil, nil) }
                Button(T("匯入")) { commit() }
                .buttonStyle(.borderedProminent)
                .disabled(wide && series.isEmpty)
            }
        }
        .onAppear(perform: guess)
        #if UITEST
        .onAppear { UITest.pressImport = commit }
        #endif
    }

    private func commit() {
        if wide { done(buildWide(), nil); return }
        let onlyGroup = groupCol.map { mapped($0) < 0 } == true ? (group ?? "Sample A") : nil
        done(build(), onlyGroup)
    }

    // ── 一列一筆 ──
    private var longMapping: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
            ForEach(0..<fixed, id: \.self) { c in
                GridRow {
                    Text(RichCodec.display(titles[c], size: 13))
                        .gridColumnAlignment(.trailing)
                    Picker("", selection: Binding(get: { mapped(c) }, set: { v in
                        while mapping.count <= c { mapping.append(-1) }; mapping[c] = v
                    })) {
                        Text(c == groupCol ? T("目前這組（\(group ?? T("新的一組"))）") : "—").tag(-1)
                        ForEach(0..<srcCount, id: \.self) { i in Text(srcName(i)).tag(i) }
                    }.labelsHidden().frame(maxWidth: 220)
                }
            }
        }
    }

    // ── 每欄一組 ──
    private var wideMapping: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let xi = xIdx {
                HStack {
                    Text(RichCodec.display(titles[xi], size: 13))
                    Picker("", selection: $xCol) {
                        ForEach(0..<srcCount, id: \.self) { i in Text(srcName(i)).tag(i) }
                    }.labelsHidden().frame(maxWidth: 220)
                }
            }
            Text(T("每一欄是一組：")).font(.callout).foregroundStyle(.secondary)
            ForEach(0..<srcCount, id: \.self) { i in
                if i != xCol {
                    HStack(spacing: 8) {
                        Toggle(srcName(i), isOn: Binding(get: { series.contains(i) }, set: { on in
                            if on { series.insert(i) } else { series.remove(i) }
                        }))
                        .toggleStyle(.checkbox)
                        if errorIdx != nil && series.contains(i) {
                            Spacer(minLength: 8)
                            Picker(T("誤差"), selection: Binding(get: { errOf[i] ?? -1 }, set: { errOf[i] = $0 < 0 ? nil : $0 })) {
                                Text(T("無")).tag(-1)
                                ForEach(0..<srcCount, id: \.self) { j in
                                    if j != i && j != xCol { Text(srcName(j)).tag(j) }
                                }
                            }
                            .frame(maxWidth: 200)
                        }
                    }
                }
            }
        }
    }

    private func mapped(_ c: Int) -> Int { c < mapping.count ? mapping[c] : -1 }

    private static func isNumber(_ s: String) -> Bool {
        Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "%", with: "")) != nil
    }
    /// 欄名看起來是誤差（SD、SEM、Error、±、誤差…）
    private static func isErrorHeader(_ h: String) -> Bool {
        let l = h.lowercased()
        if ["誤差", "误差", "標準差", "标准差", "±", "偏差"].contains(where: { l.contains($0) }) { return true }
        return l.range(of: #"(^|[^a-z])(sd|s\.d\.|std|stdev|sem|se|err|error)([^a-z]|$)"#, options: .regularExpression) != nil
    }

    /// 預設：第一列文字比第二列多 → 當作欄名；能判斷是寬表就選「每欄一組」
    private func guess() {
        func textCount(_ r: [String]) -> Int { r.filter { !$0.isEmpty && !Self.isNumber($0) }.count }
        if raw.rows.count >= 2 { hasHeader = textCount(raw.rows[0]) > textCount(raw.rows[1]) }
        let first = body_.first ?? []
        mapping = Array(repeating: -1, count: fixed)
        var next = 0
        for c in 0..<fixed {
            if c == groupCol {
                if let v = first.first, !v.isEmpty, !Self.isNumber(v) {
                    // 第一欄是文字：如果下一欄也是文字（例如「材料、條件」），第一欄才是組名
                    if !wideAvailable || (first.count > 1 && !Self.isNumber(first[1])) { mapping[c] = 0; next = 1 }
                }
                continue
            }
            mapping[c] = next < srcCount ? next : -1
            next += 1
        }
        guard wideAvailable else { return }
        // 寬表：x 之後的數字欄，欄名像誤差的配給左邊最近的數值欄
        xCol = 0
        let numeric = (0..<srcCount).filter { i in
            let cells = body_.compactMap { i < $0.count && !$0[i].isEmpty ? $0[i] : nil }
            return !cells.isEmpty && cells.filter(Self.isNumber).count * 10 >= cells.count * 7
        }.filter { $0 != xCol }
        let errs = numeric.filter { Self.isErrorHeader(header($0)) }
        let vals = numeric.filter { !errs.contains($0) }
        series = Set(vals)
        errOf = [:]
        if errorIdx != nil {
            for e in errs { if let v = vals.last(where: { $0 < e }), errOf[v] == nil { errOf[v] = e } }
        }
        // 沒有欄名、又剛好是「數值、誤差」兩欄 → 是一列一筆
        let plainPair = !hasHeader && errorIdx != nil && numeric.count == 2
        wide = vals.count >= 2 && !plainPair
    }

    private func build() -> TableData {
        let used = Set(mapping.filter { $0 >= 0 })
        let rest = spec.extra == nil ? [] : (0..<srcCount).filter { !used.contains($0) }
        var cols = spec.columns.map { $0.key ?? "" }
        for (n, i) in rest.enumerated() {
            if spec.extra!.editableHeader, hasHeader, let h = raw.rows.first, i < h.count, !h[i].isEmpty { cols.append(h[i]) }
            else { cols.append("\(spec.extra!.prefix)\(n + 1)") }
        }
        let rows = body_.compactMap { row -> [String]? in
            let pick = { (i: Int) -> String in i >= 0 && i < row.count ? row[i] : "" }
            var out = (0..<fixed).map { pick(mapped($0)) } + rest.map(pick)
            guard out.enumerated().contains(where: { $0.offset != groupCol && !$0.element.isEmpty }) else { return nil }
            if let gc = groupCol, mapped(gc) < 0 { out[gc] = group ?? "Sample A" }
            return out
        }
        return TableData(columns: cols, rows: rows)
    }

    /// 每欄一組 → 一列一筆：每一欄的每個數值變成一列（組名＝欄名）
    private func buildWide() -> TableData {
        let keys = spec.columns.map { $0.key ?? "" }
        guard let gi = groupCol, let xi = xIdx, let vi = valueIdx else { return TableData(columns: keys, rows: []) }
        let prefix = spec.group?.prefix ?? "Sample "
        var rows: [[String]] = []
        var names: Set<String> = []
        for (n, s) in series.sorted().enumerated() {
            var name = header(s).trimmingCharacters(in: .whitespaces)
            if name.isEmpty || names.contains(name) {
                name = prefix + (n < 26 ? String(UnicodeScalar(65 + n)!) : "\(n + 1)")
            }
            names.insert(name)
            for row in body_ {
                let pick = { (i: Int) -> String in i >= 0 && i < row.count ? row[i] : "" }
                let v = pick(s)
                guard !v.isEmpty else { continue }
                var out = Array(repeating: "", count: keys.count)
                out[gi] = name; out[xi] = pick(xCol); out[vi] = v
                if let ei = errorIdx, let e = errOf[s] { out[ei] = pick(e) }
                rows.append(out)
            }
        }
        return TableData(columns: keys, rows: rows)
    }
}
