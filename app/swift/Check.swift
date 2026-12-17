import SwiftUI
import AppKit

// ── 投稿前檢查、存檔自動更新匯出 ───────────────────────────────────────
// 兩個都只看專案「正文、補充資料」裡編了號的圖——也就是會匯出、放進論文的那些。
// 同一張圖做了幾個版本，沒放進專案（或只留在素材做的圖裡）的不算，不會被當成重複。

struct CheckFinding: Identifiable, Hashable {
    let level: String          // error、warn
    let key: String            // 忽略用（font|id:…、dup|id:…#0|id:…#1）
    let place: String          // Figure 2（b）、Figure 1 ↔ Figure 3（a）
    let text: String
    var id: String { key + "|" + place }
    /// 這一項牽涉到的圖（打開用）
    var refs: [String] {
        let parts = key.components(separatedBy: "|").dropFirst()
        return parts.map { $0.components(separatedBy: "#")[0] }.filter { !$0.isEmpty }
    }
}

struct CheckResult {
    let project: URL
    let findings: [CheckFinding]
    let figures: Int
    let photos: Int
    let date: Date
}

extension Store {
    /// 投稿前檢查：每張編了號的圖照最後的大小檢查字、線、照片解析度、尺寸、範例數據，再把所有照片兩兩比對找重複
    func checkProject() async {
        guard let p = project, let pu = projectURL else { return }
        let list = numbered(p)
        guard !list.isEmpty else { message = T("專案裡還沒有圖"); return }
        var figs: [[String: Any]] = [], found: [CheckFinding] = [], seen: Set<String> = []
        for f in list where !seen.contains(f.ref) {
            seen.insert(f.ref)
            guard let u = url(forRef: f.ref), let d = loadDoc(u), let plain = try? Engine.plain(styled(d, p)) else {
                found.append(CheckFinding(level: "error", key: "missing|\(f.ref)", place: f.label, text: T("找不到這張圖（被刪掉或改了位置）")))
                continue
            }
            figs.append(["label": f.label, "ref": f.ref, "doc": plain])
        }
        checking = true
        defer { checking = false }
        do {
            let reply = try await engine.request(["cmd": "check", "figs": figs])
            for x in reply["findings"] as? [[String: Any]] ?? [] {
                found.append(CheckFinding(level: x["level"] as? String ?? "warn", key: x["key"] as? String ?? "",
                                          place: x["where"] as? String ?? "", text: x["text"] as? String ?? ""))
            }
            found.sort { ($0.level == "error" ? 0 : 1, $0.place) < ($1.level == "error" ? 0 : 1, $1.place) }
            checkResult = CheckResult(project: pu, findings: found, figures: seen.count, photos: reply["photos"] as? Int ?? 0, date: Date())
        } catch {
            message = T("檢查失敗：\(error.localizedDescription)")
        }
    }

    /// 某一項標成「沒問題」（例如故意用同一張照片、已經在圖說寫明）：之後檢查不再列出
    func setIgnored(_ key: String, _ on: Bool) {
        updateProject { p in
            var a = p.ignore ?? []
            a.removeAll { $0 == key }
            if on { a.append(key) }
            p.ignore = a.isEmpty ? nil : a
        }
    }

    // ── 自動更新匯出 ────────────────────────────────────────────────
    /// 存了一張圖：開了自動更新的專案裡，用到它的編號圖（直接放的、或拼版裡的一格）重新匯出，檔名不變
    func autoExportAfterSave(_ saved: URL) { autoExportAfterSave([saved]) }

    /// 一次改了好幾張（例如「套用樣子自…」）：每個專案只匯一次
    func autoExportAfterSave(_ saved: [URL]) {
        let set = Set(saved)
        guard !set.isEmpty else { return }
        for pu in projects {
            guard let p = (projectURL == pu ? project : nil) ?? loadProject(pu), p.autoExport == true else { continue }
            var hit: Set<String> = []
            for f in numbered(p) {
                guard let u = url(forRef: f.ref) else { continue }
                if set.contains(u) { hit.insert(f.ref); continue }
                if docTemplates[u] == "multi", let d = loadDoc(u), panelRefs(of: d).contains(where: { url(forRef: $0).map(set.contains) ?? false }) {
                    hit.insert(f.ref)
                }
            }
            guard !hit.isEmpty else { continue }
            let refs = hit
            Task { await exportFigures(p, pu, formats: p.formats ?? ["pdf", "png"], only: refs, auto: true) }
        }
    }

    /// 專案的編號、圖、樣式改了：1.5 秒後整份重新匯出（連續改好幾下只匯一次）
    func scheduleAutoExport(_ pu: URL) {
        autoExportTasks[pu]?.cancel()
        autoExportTasks[pu] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let self, let p = self.loadProject(pu), p.autoExport == true else { return }
            await self.exportFigures(p, pu, formats: p.formats ?? ["pdf", "png"], only: nil, auto: true)
        }
    }
}

// ── 右邊欄：匯出（含自動更新）──────────────────────────────────────────
struct ExportSection: View {
    let p: Project
    @EnvironmentObject var store: Store

    private var formats: Set<String> { Set(p.formats ?? ["pdf", "png"]) }

    var body: some View {
        Section {
            HStack(spacing: 10) {
                ForEach([("pdf", "PDF"), ("png", "PNG"), ("tiff", "TIFF"), ("svg", "SVG")], id: \.0) { f in
                    Toggle(f.1, isOn: Binding(get: { formats.contains(f.0) }, set: { on in
                        var s = formats
                        if on { s.insert(f.0) } else { s.remove(f.0) }
                        guard !s.isEmpty else { return }
                        store.updateProject { $0.formats = s == ["pdf", "png"] ? nil : s.sorted() }
                    }))
                    .toggleStyle(.checkbox).fixedSize()
                }
            }
            // 全部匯出＋右邊一個勾選框：勾了就選資料夾，選好的位置用 Finder 的樣子顯示（點它可以換）；不勾＝預設的 Exports
            HStack(spacing: 8) {
                Button {
                    Task { await store.exportProject(formats: formats.sorted()) }
                } label: { Label(T("全部匯出"), systemImage: "square.and.arrow.up") }
                    .disabled(store.numbered(p).isEmpty || store.busy)
                    .fixedSize()
                if store.busy { ProgressView().controlSize(.small) }
                Toggle(isOn: Binding(get: { p.exportDir != nil }, set: { v in
                    if v { store.pickProjectExportDir() } else { store.updateProject { $0.exportDir = nil } }
                })) {
                    if p.exportDir == nil { Text(T("指定資料夾")) }
                }
                .toggleStyle(.checkbox).fixedSize()
                .help(T("勾選後選一個資料夾，全部匯出就放在那裡"))
                if let d = p.exportDir {
                    PathBar(url: URL(fileURLWithPath: d)) { store.pickProjectExportDir() }
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        .help(T("點一下換資料夾"))
                }
            }
            Toggle(isOn: Binding(get: { p.autoExport == true }, set: { v in store.updateProject { $0.autoExport = v ? true : nil } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(T("存檔時自動更新"))
                    Text(T("存檔後自動更新匯出的圖。Word 用「連結至檔案」插入，就會跟著更新。"))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        } header: { Text(T("匯出")) } footer: {
            let place = p.exportDir.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Exports › " + L10n.display(p.name)
            Text(T("依編號存成 \(p.label ?? "Figure") 1、\(p.label ?? "Figure") 2…，放在 \(place)"))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

// ── 右邊欄：投稿前檢查 ─────────────────────────────────────────────────
struct CheckSection: View {
    let p: Project
    @EnvironmentObject var store: Store
    @State private var showIgnored = false

    var body: some View {
        Section {
            HStack {
                Button {
                    Task { await store.checkProject() }
                } label: { Label(result == nil ? T("檢查") : T("重新檢查"), systemImage: "checkmark.seal") }
                    .disabled(store.numbered(p).isEmpty || store.checking)
                if store.checking { ProgressView().controlSize(.small); Text(T("檢查中…")).font(.caption).foregroundStyle(.secondary) }
                Spacer()
                if let r = result, !store.checking {
                    Text(r.date.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.tertiary)
                }
            }
            if let r = result {
                let ignored = Set(p.ignore ?? [])
                let open = r.findings.filter { !ignored.contains($0.key) }
                let hidden = r.findings.filter { ignored.contains($0.key) }
                if open.isEmpty {
                    Label(T("\(r.figures) 張圖都沒有問題"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Text(T("\(open.filter { $0.level == "error" }.count) 項需要修改、\(open.filter { $0.level != "error" }.count) 項建議確認"))
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(open) { row($0, ignored: false) }
                }
                if !hidden.isEmpty {
                    Button(showIgnored ? T("收起已略過的 \(hidden.count) 項") : T("已略過 \(hidden.count) 項")) { showIgnored.toggle() }
                        .buttonStyle(.tintLink).font(.caption)
                    if showIgnored { ForEach(hidden) { row($0, ignored: true) } }
                }
            }
        } header: { Text(T("投稿前檢查")) } footer: {
            Text(T("檢查正文和補充資料的圖：字級、線寬、照片解析度、尺寸、範例數據和重複的照片。"))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var result: CheckResult? {
        guard let r = store.checkResult, r.project == store.projectURL else { return nil }
        return r
    }

    private func row(_ f: CheckFinding, ignored: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: f.level == "error" ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(ignored ? Color.secondary : (f.level == "error" ? Color.red : Color.orange))
                Text(f.place).font(.callout.weight(.semibold))
            }
            Text(f.text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                let refs = Array(NSOrderedSet(array: f.refs)) as? [String] ?? f.refs
                ForEach(Array(refs.prefix(2).enumerated()), id: \.offset) { i, r in
                    if store.url(forRef: r) != nil {
                        Button(refs.count > 1 ? (i == 0 ? T("打開第一張") : T("打開第二張")) : T("打開")) { store.openFromProject(r) }
                    }
                }
                Button(ignored ? T("恢復") : T("略過")) { store.setIgnored(f.key, !ignored) }
                    .help(ignored ? T("之後檢查再列出來") : T("例如故意用同一張照片、已經在圖說寫明：之後不再列出"))
            }
            .controlSize(.small)
        }
        .padding(.vertical, 2)
    }
}

/// 資料夾位置用 Finder 的樣子顯示（資料夾圖示＋名稱，用 › 連起來；放不下時中間自動省略），點一下呼叫 onClick
struct PathBar: NSViewRepresentable {
    let url: URL
    var onClick: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSPathControl {
        let pc = NSPathControl()
        pc.pathStyle = .standard
        pc.isEditable = false
        pc.controlSize = .small
        pc.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        pc.focusRingType = .none
        pc.backgroundColor = .clear
        pc.target = context.coordinator
        pc.action = #selector(Coordinator.clicked)
        pc.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        pc.url = url
        return pc
    }

    func updateNSView(_ pc: NSPathControl, context: Context) {
        context.coordinator.parent = self
        if pc.url != url { pc.url = url }
    }

    final class Coordinator: NSObject {
        var parent: PathBar
        init(_ p: PathBar) { parent = p }
        @objc func clicked() { parent.onClick() }
    }
}
