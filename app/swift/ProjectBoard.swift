// Pearlite 2：專案頁——中間是專案的圖（照編號排的卡片牆：點選、點兩下打開、拖動排順序、從圖庫或 Finder 拖進來），
// 右邊欄是設定（匯出、選取的圖、統一樣式、編號、素材資料夾）。和畫圖時一樣：內容在中間、設定在右邊。
import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension Store {
    enum FileKind { case photo, edax, data, other }

    static func fileKind(_ u: URL) -> FileKind {
        let ext = u.pathExtension.lowercased()
        if photoExts.contains(ext) { return .photo }
        if ext == "csv" && isEDAX(u) { return .edax }
        if dataExts.contains(ext) || ext == "xy" { return .data }
        return .other
    }

    /// 拖進來（或選進來）的檔案：照片→照片圖、EDAX→線掃圖，做好加進專案；數據檔回傳（等他選範本）；不能用的說一聲
    func importIntoProject(_ urls: [URL], before: Int? = nil) async -> [URL] {
        guard let pu = projectURL else { return [] }
        var data: [URL] = [], bad: [String] = [], made = 0
        for u in urls {
            switch Store.fileKind(u) {
            case .photo:
                if let d = await makePhotoDoc(FolderItem(url: u, rel: u.lastPathComponent, kind: .photo)) {
                    reloadMyDocs(); addToProject(ref(for: d), pu, before: before); made += 1
                }
            case .edax:
                if let d = await makeLinescanDoc(FolderItem(url: u, rel: u.lastPathComponent, kind: .edax)) {
                    reloadMyDocs(); addToProject(ref(for: d), pu, before: before); made += 1
                }
            case .data: data.append(u)
            case .other: bad.append(u.lastPathComponent)
            }
        }
        if !bad.isEmpty { message = T("放不進來：\(bad.joined(separator: L10n.comma))（只收照片、EDAX 線掃和數據檔）") }
        else if made > 0 { message = T("加進了 \(made) 張圖（照片自動加了比例尺）") }
        return data
    }

    /// 數據檔做成圖：用選的範本開一張新圖、把數據匯入（對好欄位），存檔（⌘S）時自動加進專案
    func makeDataDoc(_ u: URL, spec: Spec) {
        let back = projectURL
        newDoc(from: spec)
        doc?.name = u.pearliteName
        doc?.options["source"] = .string(u.path)
        doc?.options["source_mtime"] = .number(Store.mtime(u))
        pendingProjectAdd = back
        backToProject = back
        importFile(u)
    }

    /// 匯入某個檔案到這張圖的數據表（和「匯入…」一樣，會先問欄位對應）
    func importFile(_ u: URL) {
        guard canUseTable else { message = T("這種圖沒有數據表可以匯入"); return }
        showPanel = true
        tableCommand = TableCommand(action: .importFile, url: u)
    }

    /// 拖到中間畫布的檔案（只有畫布收；右邊欄的表格自己會匯入）：只有線掃要分照片還是數據，
    /// 照片範本收照片、拼版收圖片（加一格）、圖表收數據檔
    func handleCanvasDrop(_ urls: [URL]) {
        guard let d = doc, let u = urls.first else { return }
        let isImage = Store.photoExts.contains(u.pathExtension.lowercased())
        switch d.template {
        case "photo":
            if isImage { addMicrograph(u) } else { message = T("照片這裡放照片（TIFF、PNG、JPG、BMP）") }
        case "linescan":
            if isImage { addPhoto(u) } else { importFile(u) }
        case "multi":
            let imgs = urls.filter { Store.fileKind($0) == .photo || Store.vectorExts.contains($0.pathExtension.lowercased()) }
            guard !imgs.isEmpty else { message = T("拼版這裡可以放圖片、PDF、SVG（加成一格）；其他的圖先做好存進圖庫再選"); return }
            let key = spec?.figures ?? "panels"
            // PDF、SVG 多半是示意圖、流程圖：當圖表類（標號放外面）
            let refs = imgs.compactMap { u in importPhoto(u).map { (Store.vectorExts.contains(u.pathExtension.lowercased()) ? "filec:" : "file:") + $0 } }
            FigureList.edit(self, key) { $0 += refs }
        default:                                          // 圖表：數據檔匯入
            if isImage { message = T("這裡放數據檔（CSV、Excel、TXT）") } else { importFile(u) }
        }
    }

    /// 把專案裡第 i 列移到第 j 列前面（j＝nil：最後）
    func moveProjectItem(_ i: Int, before j: Int?) {
        updateProject { p in
            guard p.items.indices.contains(i) else { return }
            let x = p.items.remove(at: i)
            var k = j ?? p.items.count
            if let j, j > i { k = j - 1 }
            p.items.insert(x, at: max(0, min(k, p.items.count)))
        }
    }

    /// 論文：一張圖移到補充資料（或移回正文）
    func moveToSI(_ i: Int, _ toSI: Bool) {
        updateProject { p in
            guard p.items.indices.contains(i) else { return }
            let x = p.items.remove(at: i)
            if toSI {
                if !p.items.contains(where: { $0.t == "si" }) { p.items.append(ProjectItem(t: "si")) }
                p.items.append(x)
            } else {
                let si = p.items.firstIndex { $0.t == "si" } ?? p.items.count
                p.items.insert(x, at: si)
            }
        }
    }

    /// 素材：做成圖（一個或全部），做的時候顯示進度
    func makeFromFolder(_ list: [FolderItem]) async {
        var n = 0, noScale = 0
        for (i, it) in list.enumerated() {
            folderWorking = "\(i + 1)／\(list.count)"
            if it.kind == .edax {
                if await makeLinescanDoc(it) != nil { n += 1 }
            } else if let u = await makePhotoDoc(it) {
                n += 1
                if loadDoc(u)?.options["scalebar"]?.bool == false { noScale += 1 }
            }
        }
        folderWorking = ""
        reloadMyDocs()
        message = T("做好 \(n) 張圖，在圖庫裡") + (noScale > 0 ? T("（\(noScale) 張照片找不到比例，先不加比例尺：打開按「量比例尺」）") : "")
    }
}

// ── 專案頁 ─────────────────────────────────────────────────────────
struct ProjectView: View {
    @EnvironmentObject var store: Store
    @State private var name = ""
    @State private var selected: Int?
    @State private var adding = false
    @State private var dropOn = false
    @State private var pendingData: [URL] = []
    private let width: CGFloat = 360

    var body: some View {
        if let p = store.project {
            ZStack(alignment: .trailing) {
                ScrollView {
                    content(p)
                        .padding(.horizontal, 28).padding(.top, 18).padding(.bottom, 60)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)       // 工具列底下淡出
                .scrollEdgeEffectHidden(Theme.window != nil, for: .top)   // 外部風格：不畫系統白色的那一條
                .onDrop(of: [.fileURL, .plainText], isTargeted: $dropOn) { handleDrop($0, before: nil) }
                .overlay {
                    if dropOn {
                        RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                            .padding(10).allowsHitTesting(false)
                    }
                }
                .padding(.trailing, store.showPanel ? width + 16 : 40)
                Group {
                    if store.showPanel {
                        ProjectInspector(p: p, selected: $selected, width: width)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    } else {
                        PanelHandle().transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .frame(maxHeight: .infinity, alignment: .trailing)
            }
            .animation(.snappy(duration: 0.32), value: store.showPanel)
            .overlay(alignment: .bottom) { ToastBar().padding(.bottom, 18) }
            .animation(.snappy(duration: 0.25), value: store.toast?.id)
            .onAppear { name = L10n.display(p.name) }
            .onChange(of: store.projectURL) { name = L10n.display(store.project?.name ?? ""); selected = nil; adding = false; pendingData = [] }
        }
    }

    // ── 中間 ─────────────────────────────────────────────────────────
    @ViewBuilder private func content(_ p: Project) -> some View {
        let nums = store.numbered(p)
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    TextField(T("專案名稱"), text: $name)
                        .textFieldStyle(.plain).font(Theme.titleFont(22)).frame(maxWidth: 460)
                        .onSubmit { store.renameProject(name) }
                        .onDisappear { store.renameProject(name) }
                    Text(p.kind == "paper" ? T("論文，\(nums.count) 張圖") : T("彙整，\(nums.count) 張圖"))
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button { withAnimation(.snappy(duration: 0.25)) { adding.toggle() } } label: {
                    Label(adding ? T("收起") : T("加入圖"), systemImage: adding ? "chevron.up" : "plus")
                }
                .buttonStyle(.glass)
            }
            if adding { AddDrawer(p: p, pickFiles: pickFiles) }
            if let u = pendingData.first { dataBanner(u) }
            if p.items.isEmpty && !adding { emptyHint }
            if p.kind == "paper" { paperBoard(p, nums) } else { collectionBoard(p, nums) }
            if p.folder != nil { MaterialsSection(p: p) }
        }
    }

    private var emptyHint: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.and.arrow.down.on.square").font(.system(size: 30)).foregroundStyle(.tertiary)
            Text(T("把圖拖進來")).font(.headline)
            Text(T("從圖庫或 Finder 拖進來，或按「加入圖」"))
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 40)
        .background(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.primary.opacity(0.12), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
    }

    private let grid = [GridItem(.adaptive(minimum: 168, maximum: 230), spacing: 14, alignment: .top)]

    @ViewBuilder private func paperBoard(_ p: Project, _ nums: [Store.NumberedFigure]) -> some View {
        let si = p.items.firstIndex { $0.t == "si" }
        let main = p.items.indices.filter { p.items[$0].t == "fig" && (si == nil || $0 < si!) }
        let sup = si.map { s in p.items.indices.filter { p.items[$0].t == "fig" && $0 > s } } ?? []
        if !main.isEmpty {
            sectionTitle(T("正文"))
            cards(main, p, nums)
        }
        if !p.items.isEmpty {
            sectionTitle(T("補充資料（Supporting Information）"))
            if sup.isEmpty {
                Text(T("把圖拖到這裡，加入補充資料"))
                    .font(.callout).foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity).padding(.vertical, 18)
                    .background(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.1), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                    .onDrop(of: [.plainText], isTargeted: nil) { pr in dropToSI(pr) }
            } else {
                cards(sup, p, nums)
            }
        }
    }

    @ViewBuilder private func collectionBoard(_ p: Project, _ nums: [Store.NumberedFigure]) -> some View {
        // 連續的圖排成一片；章節標題、整篇論文各自一塊
        let blocks: [[Int]] = {
            var out: [[Int]] = [], run: [Int] = []
            for (i, it) in p.items.enumerated() {
                if it.t == "fig" { run.append(i) } else { if !run.isEmpty { out.append(run); run = [] }; out.append([i]) }
            }
            if !run.isEmpty { out.append(run) }
            return out
        }()
        ForEach(blocks, id: \.self) { b in
            if let i = b.first, p.items[i].t == "head" {
                HStack {
                    TextField(T("章節標題"), text: Binding(get: { p.items[i].s ?? "" }, set: { v in store.updateProject { $0.items[i].s = v } }))
                        .textFieldStyle(.plain).font(.title3.weight(.semibold))
                    Button { store.updateProject { _ = $0.items.remove(at: i) } } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless).foregroundStyle(.tertiary).help(T("拿掉這個章節標題"))
                }
                .padding(.top, 6)
                .onDrag { NSItemProvider(object: "pearlite-item:\(i)" as NSString) }
                .onDrop(of: [.plainText, .fileURL], isTargeted: nil) { handleDrop($0, before: i) }
            } else if let i = b.first, p.items[i].t == "proj" {
                projBlock(i, p, nums)
            } else {
                cards(b, p, nums)
            }
        }
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t).font(.headline).foregroundStyle(.secondary).padding(.top, 4)
    }

    private func cards(_ idx: [Int], _ p: Project, _ nums: [Store.NumberedFigure]) -> some View {
        LazyVGrid(columns: grid, alignment: .leading, spacing: 14) {
            ForEach(idx, id: \.self) { i in
                let ref = p.items[i].ref ?? ""
                FigCard(label: nums.first { $0.item == i && $0.sub == nil }?.label ?? "", ref: ref,
                        signature: store.styleSignature(p), selected: selected == i)
                    .onTapGesture(count: 2) { store.openFromProject(ref) }
                    .onTapGesture { selected = (selected == i ? nil : i) }
                    .onDrag { NSItemProvider(object: "pearlite-item:\(i)" as NSString) }
                    .onDrop(of: [.plainText, .fileURL], isTargeted: nil) { handleDrop($0, before: i) }
                    .contextMenu {
                        Button(T("打開")) { store.openFromProject(ref) }
                        Button(T("複製一份給這個專案用")) { store.forkFigure(item: i) }
                        Divider()
                        Button(T("從專案拿掉（原圖不刪）"), role: .destructive) { selected = nil; store.updateProject { _ = $0.items.remove(at: i) } }
                    }
            }
        }
    }

    @ViewBuilder private func projBlock(_ i: Int, _ p: Project, _ nums: [Store.NumberedFigure]) -> some View {
        let u = p.items[i].ref.flatMap { store.url(forProject: $0) }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "doc.text").foregroundStyle(.secondary)
                Text(u.map { T("論文：\($0.pearliteName)") } ?? T("（找不到這個專案）")).font(.headline)
                Text(T("順序跟著原論文")).font(.caption).foregroundStyle(.tertiary)
                Spacer()
                if let u { Button(T("打開那篇")) { store.openProject(u) }.controlSize(.small) }
                Button { store.updateProject { _ = $0.items.remove(at: i) } } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.borderless).foregroundStyle(.tertiary).help(T("拿掉這篇（那篇論文不受影響）"))
            }
            LazyVGrid(columns: grid, alignment: .leading, spacing: 14) {
                ForEach(nums.filter { $0.item == i }, id: \.label) { f in
                    FigCard(label: f.label, ref: f.ref, signature: store.styleSignature(p), selected: false)
                        .onTapGesture(count: 2) { store.openFromProject(f.ref) }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.primary.opacity(0.03)))
        .onDrag { NSItemProvider(object: "pearlite-item:\(i)" as NSString) }
        .onDrop(of: [.plainText, .fileURL], isTargeted: nil) { handleDrop($0, before: i) }
    }

    // ── 拖進來的東西：專案裡的圖（排順序）、圖庫的圖、Finder 的檔案 ─────────────────
    private func handleDrop(_ providers: [NSItemProvider], before: Int?) -> Bool {
        var used = false
        for pr in providers {
            if pr.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                used = true
                _ = pr.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async {
                        Task {
                            let data = await store.importIntoProject([url], before: before)
                            pendingData += data
                        }
                    }
                }
            } else if pr.canLoadObject(ofClass: NSString.self) {
                used = true
                _ = pr.loadObject(ofClass: NSString.self) { s, _ in
                    guard let s = s as? String else { return }
                    DispatchQueue.main.async {
                        if s.hasPrefix("pearlite-item:"), let i = Int(s.dropFirst(11)) {
                            store.moveProjectItem(i, before: before)
                            selected = nil
                        } else if s.hasPrefix("pearlite-ref:"), let pu = store.projectURL {
                            store.addToProject(String(s.dropFirst(10)), pu, before: before)
                        }
                    }
                }
            }
        }
        return used
    }

    private func dropToSI(_ providers: [NSItemProvider]) -> Bool {
        guard let pr = providers.first, pr.canLoadObject(ofClass: NSString.self) else { return false }
        _ = pr.loadObject(ofClass: NSString.self) { s, _ in
            guard let s = s as? String, s.hasPrefix("pearlite-item:"), let i = Int(s.dropFirst(11)) else { return }
            DispatchQueue.main.async { store.moveToSI(i, true); selected = nil }
        }
        return true
    }

    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image, .commaSeparatedText, .plainText, .data]
        panel.message = T("選照片、EDAX 線掃（.csv）或數據檔：照片自動加比例尺，做好加進專案")
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        Task { pendingData += await store.importIntoProject(urls) }
    }

    /// 數據檔：選範本
    private func dataBanner(_ u: URL) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "tablecells").foregroundStyle(.secondary)
                Text(T("「\(u.lastPathComponent)」要做成哪一種圖？")).font(.headline)
                Spacer()
                Button(T("略過")) { pendingData.removeFirst() }.controlSize(.small)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(store.figureKinds.charts + store.figureKinds.photos.filter { $0.id == "linescan" }) { s in
                    Button { pendingData.removeFirst(); store.makeDataDoc(u, spec: s) } label: {
                        HStack(spacing: 6) { Image(nsImage: TemplateIcon.image(s.id)); Text(s.name) }
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                }
            }
            Text(T("用選擇的範本開新圖並匯入數據，存檔後加入專案。"))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.accent.opacity(0.08)))
    }
}

/// 專案裡的一張圖：縮圖、編號、名字
struct FigCard: View {
    let label: String
    let ref: String
    let signature: String
    let selected: Bool
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ProjectThumb(ref: ref, signature: signature, width: nil, height: 128)
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit()
            Text(store.url(forRef: ref).map { $0.pearliteName } ?? T("（找不到這張圖）"))
                .font(.callout).lineLimit(1).truncationMode(.middle)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12).fill(selected ? Theme.selectFill : Color.primary.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? Theme.accent : .clear, lineWidth: Theme.selectLine))
        .contentShape(Rectangle())
    }
}

struct ProjectThumb: View {
    let ref: String
    let signature: String
    var width: CGFloat? = 92
    var height: CGFloat = 62
    @EnvironmentObject var store: Store
    @State private var img: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).fill(Color.white)
            if let img { Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit).padding(3) }
            else { ProgressView().controlSize(.small) }
        }
        .frame(maxWidth: width ?? .infinity)
        .frame(width: width, height: height)
        .task(id: ref + "|" + signature) {
            guard let p = store.project else { return }
            img = await store.thumbnail(ref: ref, project: p)
        }
    }
}

// ── 加入：圖庫、其他專案、本機檔案 ──────────────────────────────────────
struct AddDrawer: View {
    let p: Project
    let pickFiles: () -> Void
    @EnvironmentObject var store: Store
    @State private var source = "library"
    @State private var kind = "all"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("", selection: $source) {
                    Text(T("圖庫")).tag("library")
                    Text(T("其他專案")).tag("projects")
                    Text(T("本機檔案")).tag("files")
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                if source == "library" {
                    Picker("", selection: $kind) {
                        Text(T("全部")).tag("all")
                        ForEach(SidebarView.kinds, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                Spacer()
            }
            switch source {
            case "library": library
            case "projects": projects
            default: files
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.primary.opacity(0.04)))
    }

    private var inProject: Set<String> { Set(p.items.compactMap { $0.t == "fig" ? $0.ref : nil }) }

    private var library: some View {
        let docs = store.myDocs.filter { kind == "all" || Store.kind(ofTemplate: store.docTemplates[$0]) == kind }
        return Group {
            if docs.isEmpty { Text(T("圖庫裡還沒有這一種的圖")).foregroundStyle(.secondary) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120, maximum: 150), spacing: 10)], alignment: .leading, spacing: 10) {
                ForEach(docs, id: \.self) { u in tile(store.ref(for: u), u.pearliteName) }
            }
            Text(T("點一下加入，再點一下移除。")).font(.caption).foregroundStyle(.tertiary)
        }
    }

    private func tile(_ ref: String, _ name: String) -> some View {
        let on = inProject.contains(ref)
        return VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topTrailing) {
                ProjectThumb(ref: ref, signature: store.styleSignature(p), width: nil, height: 78)
                Image(systemName: on ? "checkmark.circle.fill" : "plus.circle.fill")
                    .foregroundStyle(on ? Color.green : Theme.accent).background(Circle().fill(.white)).padding(4)
            }
            Text(name).font(.caption).lineLimit(1).truncationMode(.middle)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard let pu = store.projectURL else { return }
            if on { store.updateProject { $0.items.removeAll { $0.t == "fig" && $0.ref == ref } } } else { store.addToProject(ref, pu) }
        }
    }

    private var projects: some View {
        let others = store.projects.filter { $0 != store.projectURL }
        return VStack(alignment: .leading, spacing: 12) {
            if others.isEmpty { Text(T("還沒有其他專案")).foregroundStyle(.secondary) }
            ForEach(others, id: \.self) { u in
                if let op = store.loadProject(u) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: op.kind == "paper" ? "doc.text" : "books.vertical").foregroundStyle(.secondary)
                            Text(op.name).font(.headline)
                            Spacer()
                            if p.kind == "collection", op.kind == "paper", let r = store.projectRef(u) {
                                Button(T("整篇加入（當一章）")) {
                                    store.updateProject { pr in
                                        if (pr.numbering ?? "chapter") == "chapter" { pr.items.append(ProjectItem(t: "head", s: op.name)) }
                                        pr.items.append(ProjectItem(t: "proj", ref: r))
                                    }
                                }
                                .controlSize(.small)
                            }
                        }
                        let refs = store.numbered(op).map(\.ref)
                        if refs.isEmpty { Text(T("沒有圖")).font(.caption).foregroundStyle(.tertiary) }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120, maximum: 150), spacing: 10)], alignment: .leading, spacing: 10) {
                            ForEach(Array(Set(refs)).sorted(), id: \.self) { r in
                                tile(r, store.url(forRef: r).map { $0.pearliteName } ?? T("（找不到）"))
                            }
                        }
                    }
                }
            }
        }
    }

    private var files: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { pickFiles() } label: { Label(T("選擇檔案…"), systemImage: "folder") }
            Text(T("照片會做成照片圖，EDAX 線掃做成線掃圖；其他數據檔會詢問要用哪個範本。"))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// ── 右邊欄：專案的設定 ─────────────────────────────────────────────────
struct ProjectInspector: View {
    let p: Project
    @Binding var selected: Int?
    let width: CGFloat
    @EnvironmentObject var store: Store

    var body: some View {
        Form {
            ExportSection(p: p)
            CheckSection(p: p)
            if let i = selected, p.items.indices.contains(i), p.items[i].t == "fig", let ref = p.items[i].ref {
                Section(T("選取的圖")) { selectedRows(i, ref) }
            }
            Section {
                picker(T("期刊"), "journal")
                picker(T("字體"), "typeface")
                picker(T("子圖標號"), "panel_style")
            } header: { Text(T("統一樣式")) } footer: {
                Text(T("只套用在這個專案的匯出，原圖不變。")).font(.caption).foregroundStyle(.secondary)
            }
            Section(T("編號")) {
                Picker(T("寫法"), selection: Binding(get: { p.label ?? "Figure" }, set: { v in store.updateProject { $0.label = v == "Figure" ? nil : v } })) {
                    Text(p.kind == "paper" ? "Figure 1" : "Figure 2.1").tag("Figure")
                    Text(p.kind == "paper" ? "Fig. 1" : "Fig. 2.1").tag("Fig.")
                    // 中文編號：簡體介面給「图」，其他給「圖」；已經選了另一種的照樣列出來
                    if L10n.lang != "zh-Hans" || p.label == "圖" { Text(verbatim: p.kind == "paper" ? "圖 1" : "圖 2-1").tag("圖") }
                    if L10n.lang == "zh-Hans" || p.label == "图" { Text(verbatim: p.kind == "paper" ? "图 1" : "图 2-1").tag("图") }
                }
                if p.kind == "collection" {
                    Picker(T("方式"), selection: Binding(get: { p.numbering ?? "chapter" }, set: { v in store.updateProject { $0.numbering = v } })) {
                        Text(T("按章節")).tag("chapter")
                        Text(T("連續")).tag("flat")
                    }
                    Button(T("加入章節標題")) { store.updateProject { $0.items.append(ProjectItem(t: "head", s: T("新的章節"))) } }
                }
            }
            Section {
                folderRows
            } header: { Text(T("素材資料夾")) }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .safeAreaBar(edge: .top, spacing: 0) { PanelHeader() }
        .clipShape(.rect(cornerRadius: Theme.panelRadius))
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .panelSurface()
        .padding(12)
    }

    @ViewBuilder private func selectedRows(_ i: Int, _ ref: String) -> some View {
        Text(store.url(forRef: ref).map { $0.pearliteName } ?? T("（找不到這張圖）")).font(.headline)
        HStack {
            Button(T("打開來改")) { store.openFromProject(ref) }
            if p.kind == "paper" {
                let si = p.items.firstIndex { $0.t == "si" }
                let inSI = si.map { i > $0 } ?? false
                Button(inSI ? T("移回正文") : T("移到補充資料")) { store.moveToSI(i, !inSI); selected = nil }
            }
        }
        Button(T("複製一份給這個專案用")) { store.forkFigure(item: i) }
            .help(T("之後在專案裡改它不影響原圖（例如申報書要中文標籤）"))
        Button(T("從專案拿掉（原圖不刪）"), role: .destructive) { selected = nil; store.updateProject { _ = $0.items.remove(at: i) } }
    }

    private func picker(_ title: String, _ key: String) -> some View {
        Picker(title, selection: Binding(get: { p.style?[key]?.string ?? "" }, set: { v in
            store.updateProject { pr in
                var st = pr.style ?? [:]
                st[key] = v.isEmpty ? nil : .string(v)
                pr.style = st.isEmpty ? nil : st
            }
        })) {
            Text(T("照每張圖")).tag("")
            Divider()
            ForEach(store.optionChoices(key), id: \.self) { c in Text(c.count > 1 ? c[1] : c[0]).tag(c[0]) }
        }
    }

    @ViewBuilder private var folderRows: some View {
        if let path = p.folder {
            HStack(spacing: 6) {
                Image(systemName: "folder").foregroundStyle(.secondary)
                Text((path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
            }
            HStack {
                Button(T("在 Finder 中顯示")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
                Button(T("換…")) { Store.pickFolder { store.linkFolder($0) } }.help(T("資料夾搬了地方：選新的位置，用它做的圖會改記新位置"))
                Button(T("取消連結")) { store.updateProject { $0.folder = nil } }.help(T("只是不在專案裡列出，資料夾和做好的圖都不動"))
            }
            .controlSize(.small)
            Text(T("照片和數據會列在下方的「素材」。")).font(.caption).foregroundStyle(.secondary)
        } else {
            Button { Store.pickFolder { store.linkFolder($0) } } label: { Label(T("連結資料夾…"), systemImage: "folder.badge.plus") }
            Text(T("連結一次實驗的資料夾，裡面的照片和數據會列在「素材」，點一下就能做成圖。不會改動原檔。"))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 右邊欄上面的「設定」標題列（和畫圖時一樣：可以收起來）
struct PanelHeader: View {
    @EnvironmentObject var store: Store
    var body: some View {
        HStack {
            Text(T("設定")).font(.headline)
            Spacer()
            Button { store.showPanel = false } label: { Image(systemName: "chevron.right.2").fontWeight(.semibold) }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help(T("隱藏設定面板 ⌥⌘I")).accessibilityLabel(T("隱藏設定面板"))
        }
        .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 6)
    }
}

/// 收起來時貼在右邊的小把手
struct PanelHandle: View {
    @EnvironmentObject var store: Store
    var body: some View {
        Button { store.showPanel = true } label: {
            VStack(spacing: 6) {
                Image(systemName: "chevron.left.2").font(.caption.weight(.bold))
                Text(T("設")).font(.caption)
                Text(T("定")).font(.caption)
            }
            .foregroundStyle(.secondary).frame(width: 28, height: 104).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 14))
        .help(T("顯示設定面板 ⌥⌘I"))
        .padding(.trailing, 8)
    }
}

// ── 素材：連結的資料夾裡的照片、線掃、數據 ─────────────────────────────────
struct MaterialsSection: View {
    let p: Project
    @EnvironmentObject var store: Store
    @State private var items: [FolderItem] = []

    var body: some View {
        let root = URL(fileURLWithPath: p.folder ?? "")
        let unused = items.filter { $0.kind != .data && store.docs(fromSource: $0.url).isEmpty }
        let made = items.flatMap { store.docs(fromSource: $0.url) }.filter { store.docTemplates[$0] == "photo" }
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(T("素材：") + root.lastPathComponent).font(.headline).foregroundStyle(.secondary)
                    Spacer()
                    if !store.folderWorking.isEmpty { ProgressView().controlSize(.small); Text(store.folderWorking).font(.caption) }
                }
                Text(summary).font(.caption).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button(T("全部做成圖（\(unused.count)）")) { Task { await store.makeFromFolder(unused) } }
                        .disabled(unused.isEmpty || !store.folderWorking.isEmpty)
                        .help(T("照片做成照片圖（自動找比例、加比例尺），EDAX 做成線掃圖，存進圖庫"))
                    Menu(T("套用樣式…")) {
                        if made.isEmpty { Text(T("還沒有用這個資料夾做的照片圖")) }
                        ForEach(made, id: \.self) { u in Button(u.pearliteName) { store.applyPhotoStyle(from: u, to: made) } }
                    }
                    .fixedSize()
                    .help(T("挑一張調好的照片圖當範本，比例尺樣式、裁切比例、期刊、標註大小套到這個資料夾做的全部照片圖（照片、裁切範圍、標註本身不動）"))
                    Spacer(minLength: 0)
                }
                .controlSize(.small)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 12)], alignment: .leading, spacing: 12) {
                ForEach(items) { it in tile(it) }
            }
            if items.isEmpty { Text(T("這個資料夾裡沒有照片或數據")).foregroundStyle(.secondary) }
        }
        .padding(.top, 10)
        .task(id: (p.folder ?? "") + "|\(store.myDocs.count)|\(store.docSourceMtime.count)") { items = store.scanFolder(root) }
    }

    private var summary: String {
        let c = (items.filter { $0.kind == .photo }.count, items.filter { $0.kind == .edax }.count, items.filter { $0.kind == .data }.count)
        return T("照片 \(c.0) 張、EDAX 線掃 \(c.1) 個、其他數據 \(c.2) 個。Pearlite 只讀取，不會搬動或修改原本的檔案。")
    }

    @ViewBuilder private func tile(_ it: FolderItem) -> some View {
        let made = store.docs(fromSource: it.url)
        VStack(alignment: .leading, spacing: 5) {
            ZStack(alignment: .topTrailing) {
                if it.kind == .data {
                    RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)).frame(height: 84)
                        .overlay(Image(systemName: "tablecells").font(.title2).foregroundStyle(.tertiary))
                } else {
                    FileThumb(url: it.image ?? it.url, height: 84)
                }
                if !made.isEmpty {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).background(Circle().fill(.white)).padding(4)
                }
            }
            Text(it.rel).font(.caption).lineLimit(1).truncationMode(.middle)
            HStack(spacing: 6) {
                if let d = made.first {
                    if store.sourceChanged(it.url, d) {
                        Button(T("重新讀取")) { Task { await store.rereadSource(it, doc: d) } }.help(T("原檔改過了"))
                    }
                    Button(T("打開")) { store.openFromProject(store.ref(for: d)) }
                    if let pu = store.projectURL, !p.items.contains(where: { $0.ref == store.ref(for: d) }) {
                        Button { store.addToProject(store.ref(for: d), pu) } label: { Image(systemName: "plus") }.help(T("加進專案"))
                    }
                } else if it.kind == .data {
                    Menu(T("做成…")) {
                        ForEach(store.figureKinds.charts) { s in Button(s.name) { store.makeDataDoc(it.url, spec: s) } }
                    }
                    .fixedSize()
                } else {
                    Button(it.kind == .edax ? T("做成線掃圖") : T("做成圖")) { Task { await store.makeFromFolder([it]) } }
                        .disabled(!store.folderWorking.isEmpty)
                }
            }
            .controlSize(.mini)
            if let d = made.first {
                Text(store.sourceChanged(it.url, d) ? T("原檔改過了") : T("已做成「\(d.pearliteName)」"))
                    .font(.caption2).foregroundStyle(store.sourceChanged(it.url, d) ? .orange : .secondary).lineLimit(1)
            }
        }
        .padding(7)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.03)))
    }
}
